import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';

import 'video_source.dart';

/// How a video is scanned.
final class VideoOptions {
  /// Creates options.
  const VideoOptions({
    this.interval = const Duration(seconds: 1),
    this.sceneProbe = const Duration(milliseconds: 500),
    this.sceneThreshold = 0.12,
    this.stopAtFirstHit = false,
    this.maxProcessingTime,
    this.frameTimeout = const Duration(seconds: 20),
  });

  /// A frame is checked at least this often. Content shown for less time can
  /// be missed.
  final Duration interval;

  /// How often the video is looked at for scene changes, so that a new scene
  /// is checked between two intervals. Null turns this off.
  final Duration? sceneProbe;

  /// Mean brightness change, from 0 to 1, that counts as a new scene.
  final double sceneThreshold;

  /// Stop as soon as a frame is not allowed. The result is then partial.
  final bool stopAtFirstHit;

  /// Longest time the whole scan may take. Null means no limit.
  final Duration? maxProcessingTime;

  /// Longest wait for one frame.
  final Duration frameTimeout;
}

/// A running scan.
final class VideoSession {
  VideoSession._(this._guard, String path, VideoOptions options) {
    result = _guard._scan(path, options, this);
  }

  final VideoGuard _guard;
  final _progress = StreamController<double>();
  final _findings = StreamController<Finding>();
  var _cancelled = false;
  // Stops the step that is being waited for.
  void Function()? _interrupt;

  /// Part of the video that has been covered, from 0 to 1. It only reaches 1
  /// if the whole video was checked. Can be listened to once.
  Stream<double> get progress => _progress.stream;

  /// Unsafe time ranges, each sent when it is complete. Can be listened to
  /// once.
  Stream<Finding> get findings => _findings.stream;

  /// The result of the scan. Never fails; a partial scan is never `allow`.
  late final Future<ModerationResult> result;

  /// Stops the scan.
  void cancel() {
    _cancelled = true;
    _interrupt?.call();
  }
}

/// Checks videos on the device, frame by frame, with an [ImageGuard].
///
/// Only the picture is checked, not the sound. The limits of the image model
/// apply to every frame.
final class VideoGuard {
  /// Creates a guard. [open] decodes videos, for example `openVideo` from
  /// nsfw_sdk_video_flutter.
  VideoGuard({required this.images, required this.open});

  /// Checks the single frames; its policy decides the verdict.
  final ImageGuard images;

  /// Opens a video.
  final VideoOpener open;

  /// Starts checking the video at [path].
  VideoSession check(String path,
      [VideoOptions options = const VideoOptions()]) {
    if (options.interval <= Duration.zero) {
      throw ArgumentError.value(options.interval, 'interval');
    }
    final probe = options.sceneProbe;
    if (probe != null && probe <= Duration.zero) {
      throw ArgumentError.value(probe, 'sceneProbe');
    }
    return VideoSession._(this, path, options);
  }

  Future<ModerationResult> _scan(
    String path,
    VideoOptions options,
    VideoSession session,
  ) async {
    final found = <Finding>[];
    _Range? range;
    ScanError? error;
    VideoSource? source;
    final clock = Stopwatch()..start();

    void problem(String message, [ScanErrorCode code = ScanErrorCode.failed]) {
      error ??= ScanError(code, message);
    }

    void closeRange(Duration end) {
      final open = range;
      if (open == null) return;
      final finding = Finding(
        category: open.category,
        score: open.score,
        source: FindingSource.model,
        timeRange: TimeRange(open.start, end < open.start ? open.start : end),
      );
      found.add(finding);
      session._findings.add(finding);
      range = null;
    }

    // Waits for [work], but not past a cancel or a time limit. Nothing may
    // keep a reference to a finished step, or every frame would stay in memory.
    Future<T> guarded<T>(Future<T> work, {void Function(T)? late}) {
      var limit = options.frameTimeout;
      final total = options.maxProcessingTime;
      if (total != null) {
        final left = total - clock.elapsed;
        if (left < limit) limit = left.isNegative ? Duration.zero : left;
      }
      final done = Completer<T>();
      Timer? timer;
      void fail(Object e) {
        if (done.isCompleted) return;
        timer?.cancel();
        session._interrupt = null;
        done.completeError(e);
      }

      work.then<void>(
        (value) {
          if (done.isCompleted) {
            late?.call(value);
          } else {
            timer?.cancel();
            session._interrupt = null;
            done.complete(value);
          }
        },
        onError: (Object e) => fail(e),
      );
      if (session._cancelled) {
        fail(const _Cancelled());
      } else {
        timer = Timer(limit, () => fail(TimeoutException(null)));
        session._interrupt = () => fail(const _Cancelled());
      }
      return done.future;
    }

    bool outOfTime() =>
        options.maxProcessingTime != null &&
        clock.elapsed >= options.maxProcessingTime!;

    var end = Duration.zero;
    try {
      final video = await guarded(
        open(path),
        late: (s) => unawaited(s.close()),
      );
      source = video;
      final duration = video.duration;
      if (duration <= Duration.zero) {
        problem('the video has no known length');
        return images.policy.evaluate(found, error: error);
      }

      // Step so that a whole number of steps fits in one interval.
      final interval = options.interval.inMicroseconds;
      final probe = options.sceneProbe?.inMicroseconds ?? interval;
      final perInterval = math.max(1, (interval / probe).ceil());
      final step = math.max(1, interval ~/ perInterval);
      // Decoders often have no frame at the very end.
      final margin = math.min(100000, duration.inMicroseconds ~/ 2);
      final last = duration.inMicroseconds - margin;

      Uint8List? previous;
      var lastChecked = -interval;
      var failures = 0;
      var failuresInARow = 0;
      for (var at = 0;; at = math.min(at + step, last)) {
        if (session._cancelled) throw const _Cancelled();
        if (outOfTime()) throw TimeoutException(null);
        final time = Duration(microseconds: at);
        try {
          final frame = await guarded(video.frameAt(time));
          final thumbnail = _thumbnail(frame);
          final newScene = options.sceneProbe != null &&
              previous != null &&
              _change(previous, thumbnail) > options.sceneThreshold;
          previous = thumbnail;
          if ((frame.time - time).abs() > const Duration(milliseconds: 500)) {
            problem('frames were not at the requested times');
          }
          if (at - lastChecked >= interval || newScene || at == last) {
            final result = await guarded(
              images.checkPixels(frame.rgba, frame.width, frame.height),
            );
            lastChecked = at;
            if (result.error != null) {
              throw StateError(result.error!.message);
            }
            failuresInARow = 0;
            final hits = result.findings.where(
              (f) => images.policy.verdictFor(f) != Verdict.allow,
            );
            if (hits.isEmpty) {
              closeRange(time);
            } else {
              final hit = hits.reduce((a, b) => a.score >= b.score ? a : b);
              final current = range ??= _Range(hit.category, time);
              current.score = math.max(current.score, hit.score);
              if (options.stopAtFirstHit) {
                closeRange(time);
                if (at != last) {
                  problem(
                    'stopped at the first hit',
                    ScanErrorCode.unsupported,
                  );
                }
                break;
              }
            }
          } else {
            failuresInARow = 0;
          }
        } on _Cancelled {
          rethrow;
        } catch (e) {
          if (e is TimeoutException && outOfTime()) rethrow;
          problem('some frames could not be checked');
          previous = null;
          failures++;
          if (++failuresInARow >= 5 || failures >= 100) break;
        }
        session._progress.add(at / duration.inMicroseconds);
        end = time;
        if (at >= last) {
          end = duration;
          break;
        }
      }
    } on _Cancelled {
      problem('the scan was cancelled');
    } on TimeoutException {
      problem('the scan ran out of time');
    } catch (_) {
      problem('the video could not be read');
    } finally {
      // A range that is still open lasts as far as the scan got.
      closeRange(end);
      if (error == null) session._progress.add(1);
      // Not awaited: without a listener a stream never finishes closing.
      unawaited(session._progress.close());
      unawaited(session._findings.close());
      try {
        await source?.close().timeout(options.frameTimeout);
      } catch (_) {
        // The result does not depend on closing.
      }
    }
    return images.policy.evaluate(found, error: error);
  }
}

final class _Cancelled implements Exception {
  const _Cancelled();
}

final class _Range {
  _Range(this.category, this.start);

  final Category category;
  final Duration start;
  double score = 0;
}

const _side = 16;

// A small grey copy, used only to notice scene changes.
Uint8List _thumbnail(VideoFrame f) {
  if (f.width <= 0 ||
      f.height <= 0 ||
      f.rgba.length != f.width * f.height * 4) {
    throw StateError('bad frame');
  }
  final out = Uint8List(_side * _side);
  for (var y = 0; y < _side; y++) {
    for (var x = 0; x < _side; x++) {
      // Four points in each cell, so that noise matters less.
      var sum = 0;
      for (var dy = 1; dy <= 3; dy += 2) {
        for (var dx = 1; dx <= 3; dx += 2) {
          final px = (x * 4 + dx) * f.width ~/ (_side * 4);
          final py = (y * 4 + dy) * f.height ~/ (_side * 4);
          final i = (py * f.width + px) * 4;
          sum += (f.rgba[i] * 3 + f.rgba[i + 1] * 6 + f.rgba[i + 2]) ~/ 10;
        }
      }
      out[y * _side + x] = sum ~/ 4;
    }
  }
  return out;
}

double _change(Uint8List a, Uint8List b) {
  var total = 0;
  for (var i = 0; i < a.length; i++) {
    total += (a[i] - b[i]).abs();
  }
  return total / a.length / 255;
}
