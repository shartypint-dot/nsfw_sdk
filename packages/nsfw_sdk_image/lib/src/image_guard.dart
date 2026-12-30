import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

import 'preprocess.dart';

/// Scores one prepared image.
abstract interface class ImageModel {
  /// Probability from 0 to 1 that the image is not safe for work. [pixels] has
  /// shape 1 x 3 x 224 x 224.
  Future<double> score(Float32List pixels);
}

/// Runs [prepareImage], for example on another isolate.
typedef Preparer = Future<PreparedImage> Function(
  Uint8List bytes,
  ImageLimits limits,
);

/// Turns decoded RGBA pixels into model input, for example on another isolate.
typedef PixelPreparer = Future<Float32List> Function(
  Uint8List rgba,
  int width,
  int height,
);

Future<PreparedImage> _inline(Uint8List bytes, ImageLimits limits) async =>
    prepareImage(bytes, limits: limits);

Future<Float32List> _inlinePixels(
  Uint8List rgba,
  int width,
  int height,
) async =>
    preparePixels(rgba, width, height);

/// Checks images on the device.
///
/// The model only knows "normal" and "nsfw". Its score is reported as
/// [Category.sexualExplicit]. It cannot tell suggestive from explicit and does
/// not detect minors, violence or weapons.
final class ImageGuard {
  /// Creates a guard. Without a [model] every check asks for review.
  ImageGuard({
    this.model,
    Policy? policy,
    this.limits = const ImageLimits(),
    this.timeout = const Duration(seconds: 20),
    this.maxConcurrent = 2,
    Preparer? preparer,
    http.Client Function()? client,
    PixelPreparer? pixelPreparer,
  })  : policy = policy ?? Policy.moderate(),
        _prepare = preparer ?? _inline,
        _preparePixels = pixelPreparer ?? _inlinePixels,
        _client = client ?? http.Client.new;

  /// The classifier.
  final ImageModel? model;

  /// Turns the score into a verdict.
  final Policy policy;

  /// Size limits.
  final ImageLimits limits;

  /// Longest time for a whole download.
  final Duration timeout;

  /// Most images decoded and scored at once; others wait. A large photo needs
  /// a lot of memory, so a long list should not check everything together.
  final int maxConcurrent;

  var _running = 0;
  final _waiting = <Completer<void>>[];

  final Preparer _prepare;
  final PixelPreparer _preparePixels;
  final http.Client Function() _client;

  /// Checks an encoded image. Never throws; a problem gives at least review.
  Future<ModerationResult> checkBytes(Uint8List bytes) =>
      _limited((model) async {
        final prepared = await _prepare(bytes, limits);
        return _score(model, prepared.frames, complete: prepared.complete);
      });

  /// Checks decoded pixels, such as a video frame: 4 bytes per pixel in RGBA
  /// order. Transparency is ignored. Never throws.
  Future<ModerationResult> checkPixels(Uint8List rgba, int width, int height) =>
      _limited(
        (model) async => _score(
          model,
          [await _preparePixels(rgba, width, height)],
        ),
      );

  Future<ModerationResult> _limited(
    Future<ModerationResult> Function(ImageModel model) check,
  ) async {
    final model = this.model;
    if (model == null) {
      return ModerationResult.failure('no image model is loaded');
    }
    if (_running < maxConcurrent) {
      _running++;
    } else {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    try {
      return await check(model);
    } on ImageException catch (e) {
      return ModerationResult.failure(
        e.message,
        code: e.unsupported ? ScanErrorCode.unsupported : ScanErrorCode.failed,
      );
    } catch (_) {
      return ModerationResult.failure('the image check failed');
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        // The slot passes straight to the next one.
        _waiting.removeAt(0).complete();
      }
    }
  }

  Future<ModerationResult> _score(
    ImageModel model,
    List<Float32List> frames, {
    bool complete = true,
  }) async {
    if (frames.isEmpty) {
      return ModerationResult.failure('the image has no frames');
    }
    var highest = 0.0;
    for (final frame in frames) {
      final score = await model.score(frame);
      if (!(score >= 0 && score <= 1)) {
        return ModerationResult.failure('the model gave an invalid score');
      }
      highest = math.max(highest, score);
    }
    return policy.evaluate(
      [
        if (highest >= _reportFrom)
          Finding(
            category: Category.sexualExplicit,
            score: highest,
            source: FindingSource.model,
          ),
      ],
      error: complete
          ? null
          : const ScanError(
              ScanErrorCode.unsupported,
              'not every frame of the animation was checked',
            ),
    );
  }

  // Low scores are left out, unless the policy acts on them.
  double get _reportFrom {
    final rule = policy.rules[Category.sexualExplicit];
    return [0.1, rule?.reviewAt ?? 1.0, rule?.blockAt ?? 1.0].reduce(math.min);
  }

  /// Downloads over HTTPS within [ImageLimits.maxBytes] and [timeout].
  /// Throws [ImageException]. Use the returned bytes to show the image, so
  /// that what is shown is what was checked.
  ///
  /// On a server, check the host of untrusted URLs first: this does not stop
  /// requests to internal addresses.
  Future<Uint8List> fetch(Uri url) async {
    final client = _client();
    try {
      return await _download(client, url).timeout(timeout);
    } on ImageException {
      rethrow;
    } catch (_) {
      throw ImageException('the download failed');
    } finally {
      // Also stops a download that ran out of time.
      client.close();
    }
  }

  Future<Uint8List> _download(http.Client client, Uri url) async {
    var current = url;
    for (var hop = 0; hop < 6; hop++) {
      if (current.scheme != 'https') {
        throw ImageException('only https is allowed', unsupported: true);
      }
      final request = http.Request('GET', current)..followRedirects = false;
      final response = await client.send(request);
      final location = response.headers['location'];
      final status = response.statusCode;
      if (status >= 300 && status < 400 && location != null) {
        current = current.resolve(location);
        continue;
      }
      if (status != 200) throw ImageException('the download failed: $status');
      final data = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        data.add(chunk);
        if (data.length > limits.maxBytes) {
          throw ImageException('image file is too large', unsupported: true);
        }
      }
      return data.takeBytes();
    }
    throw ImageException('too many redirects');
  }

  /// Downloads and checks an image. Never throws.
  Future<ModerationResult> checkUrl(Uri url) async {
    final Uint8List bytes;
    try {
      bytes = await fetch(url);
    } on ImageException catch (e) {
      return ModerationResult.failure(
        e.message,
        code: e.unsupported ? ScanErrorCode.unsupported : ScanErrorCode.failed,
      );
    }
    return checkBytes(bytes);
  }
}
