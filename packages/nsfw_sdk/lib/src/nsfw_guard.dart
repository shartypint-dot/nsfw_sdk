import 'dart:async';

import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_text_ml/nsfw_sdk_text_ml.dart';

import 'input.dart';
import 'report.dart';
import 'support.dart';

/// One entry point for checking text, images, video and audio on the device.
///
/// Text works without anything else. The other kinds need an engine; without
/// it the answer is `review`, never `allow`.
///
/// ```dart
/// final guard = NsfwGuard(policy: Policy.strict());
/// final report = await guard.check(const ModerationInput.text('hello'));
/// ```
final class NsfwGuard {
  /// Creates a guard. One [policy] decides every verdict.
  ///
  /// - [textModel] adds a classifier to the word rules.
  /// - [images] is needed for images and video frames.
  /// - [video] reads video frames.
  /// - [speech] is needed for what is said in audio and video.
  NsfwGuard({
    Policy? policy,
    Map<Category, List<String>> blockList = const {},
    List<String> allowList = const [],
    this.textModel,
    this.images,
    this.video,
    this.speech,
    bool restrictedWords = false,
  }) : text = TextGuard(
          policy: policy,
          blockList: blockList,
          allowList: allowList,
          restrictedWords: restrictedWords,
        );

  /// The word rules. Its policy is used everywhere.
  final TextGuard text;

  /// The text classifier, if any.
  final TextModel? textModel;

  /// Image checks, if set up.
  final ImageSupport? images;

  /// Video frames, if set up.
  final VideoSupport? video;

  /// Speech checks, if set up.
  final SpeechSupport? speech;

  /// The policy of this guard.
  Policy get policy => text.policy;

  static const _rulesOnly =
      'text was checked with word rules only; no text model is in use';

  /// Checks [input]. Never throws.
  ///
  /// For video and audio, [onProgress] gets values from 0 to 1, and completing
  /// [cancel] stops the check.
  Future<ModerationReport> check(
    ModerationInput input, {
    void Function(double progress)? onProgress,
    Future<void>? cancel,
  }) async {
    final stop = _Stop(cancel);
    try {
      return switch (input) {
        TextInput() => await _text(input),
        ImageInput(:final bytes) =>
          await _image((images) => images.bytes(bytes, policy)),
        PixelInput(:final rgba, :final width, :final height) => await _image(
            (images) => images.pixels(rgba, width, height, policy),
          ),
        ImageUrlInput(:final url) =>
          await _image((images) => images.url(url, policy)),
        VideoInput() => await _video(input, onProgress, stop),
        AudioInput() => await _audioFile(input, onProgress, stop),
      };
    } catch (_) {
      // The exception is not included: it could quote the content.
      return ModerationReport(ModerationResult.failure('the check failed'));
    } finally {
      stop.done();
    }
  }

  static const _noImageEngine = ScanError(
    ScanErrorCode.unsupported,
    'the picture was not checked: no image engine is set up',
  );

  Future<ModerationReport> _image(
    Future<ModerationResult> Function(ImageSupport images) check,
  ) async {
    final support = images;
    return ModerationReport(
      support == null
          ? policy.evaluate(const [], error: _noImageEngine)
          : await check(support),
    );
  }

  Future<ModerationResult> _checkText(String value, List<String>? languages) {
    final model = textModel;
    if (model == null) {
      return Future.value(text.check(value, languages: languages));
    }
    return HybridTextGuard(rules: text, model: model)
        .check(value, languages: languages);
  }

  Future<ModerationReport> _text(TextInput input) async => ModerationReport(
        await _checkText(input.value, input.languages),
        notes: [if (textModel == null) _rulesOnly],
      );

  AudioSession? _sound(String path, AudioOptions options) => speech?.start(
        path,
        options,
        text,
        textModel == null ? null : _checkText,
      );

  static const _noSoundEngine = ScanError(
    ScanErrorCode.unsupported,
    'the sound was not checked: no speech engine is set up',
  );

  Future<ModerationReport> _audioFile(
    AudioInput input,
    void Function(double)? onProgress,
    _Stop stop,
  ) async {
    final session = _sound(input.path, input.options);
    if (session == null) {
      return ModerationReport(policy.evaluate(const [], error: _noSoundEngine));
    }
    if (onProgress != null) session.progress.listen(onProgress);
    stop.on(session.cancel);
    final result = await session.result;
    return ModerationReport(result.moderation, notes: result.notes);
  }

  Future<ModerationReport> _video(
    VideoInput input,
    void Function(double)? onProgress,
    _Stop stop,
  ) async {
    final findings = <Finding>[];
    final notes = <String>[];
    ScanError? error;
    final share = input.checkSound ? 0.5 : 1.0;

    final frames = video;
    final pictures = images;
    if (pictures == null) {
      error = _noImageEngine;
    } else if (frames == null) {
      error = const ScanError(
        ScanErrorCode.unsupported,
        'the picture was not checked: no video decoder is set up',
      );
    } else {
      final session = frames.start(input.path, input.options, pictures, policy);
      if (onProgress != null) {
        session.progress.listen((p) => onProgress(p * share));
      }
      stop.on(session.cancel);
      final result = await session.result;
      findings.addAll(result.findings);
      error = result.error;
    }

    if (!input.checkSound) {
      notes.add('the sound was not checked, as asked');
    } else if (stop.cancelled) {
      error ??= const ScanError(ScanErrorCode.failed, 'the scan was cancelled');
    } else {
      final session = _sound(input.path, input.soundOptions);
      if (session == null) {
        error ??= _noSoundEngine;
      } else {
        if (onProgress != null) {
          session.progress.listen((p) => onProgress(share + p * (1 - share)));
        }
        stop.on(session.cancel);
        final result = await session.result;
        findings.addAll(result.moderation.findings);
        if (result.noSoundTrack) {
          notes.add('the video has no sound track');
        } else if (result.noSpeech) {
          // Music or silence: the picture was checked, so this is not a
          // failure.
          notes.add('no speech was recognised in the sound');
          notes.add('only speech is checked; other sounds are not detected');
        } else {
          error ??= result.moderation.error;
          notes.addAll(result.notes);
        }
      }
    }
    return ModerationReport(
      policy.evaluate(findings, error: error),
      notes: notes,
    );
  }
}

// Turns the caller's cancel future into calls on the running session.
final class _Stop {
  _Stop(Future<void>? cancel) {
    cancel?.then<void>(
      (_) => _fire(),
      onError: (Object _) => _fire(),
    );
  }

  var cancelled = false;
  var _finished = false;
  void Function()? _action;

  void on(void Function() action) {
    _action = action;
    if (cancelled) action();
  }

  void _fire() {
    if (_finished) return;
    cancelled = true;
    _action?.call();
  }

  // A cancel future may live for long: it must not keep the session alive.
  void done() {
    _finished = true;
    _action = null;
  }
}
