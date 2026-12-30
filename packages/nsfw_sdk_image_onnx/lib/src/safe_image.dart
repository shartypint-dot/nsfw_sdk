import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';

/// Builds what is shown for an image that was not allowed. [censored] is a
/// blurred PNG, or null if none could be made. The original is never passed.
typedef CensoredBuilder = Widget Function(
  BuildContext context,
  ModerationResult result,
  Uint8List? censored,
);

/// Shows an image only after [guard] allowed it.
///
/// While checking, [placeholder] is shown. A `review` or `block` result shows a
/// blurred copy. The bytes that are shown are the bytes that were checked.
class SafeImage extends StatefulWidget {
  /// An image in memory.
  SafeImage.memory(
    Uint8List bytes, {
    required this.guard,
    super.key,
    this.width,
    this.height,
    this.fit,
    this.placeholder,
    this.censoredBuilder,
    this.onResult,
    this.semanticLabel,
  })  : source = bytes,
        _load = (() async => bytes);

  /// An image file.
  SafeImage.file(
    File file, {
    required this.guard,
    super.key,
    this.width,
    this.height,
    this.fit,
    this.placeholder,
    this.censoredBuilder,
    this.onResult,
    this.semanticLabel,
  })  : source = file.path,
        _load = (() async {
          if (await file.length() > guard.limits.maxBytes) {
            throw ImageException('image file is too large', unsupported: true);
          }
          return file.readAsBytes();
        });

  /// An image on the web. Only HTTPS is used.
  SafeImage.network(
    Uri url, {
    required this.guard,
    super.key,
    this.width,
    this.height,
    this.fit,
    this.placeholder,
    this.censoredBuilder,
    this.onResult,
    this.semanticLabel,
  })  : source = url,
        _load = (() => guard.fetch(url));

  /// The checker.
  final ImageGuard guard;

  /// Identifies the image: the bytes, path or URL.
  final Object source;

  final Future<Uint8List> Function() _load;

  /// Width of the widget.
  final double? width;

  /// Height of the widget.
  final double? height;

  /// How the image fills the space.
  final BoxFit? fit;

  /// Shown while checking, and when there is nothing safe to show.
  final Widget? placeholder;

  /// Replaces the blurred copy.
  final CensoredBuilder? censoredBuilder;

  /// Called once per check.
  final ValueChanged<ModerationResult>? onResult;

  /// Read by screen readers for an allowed image.
  final String? semanticLabel;

  @override
  State<SafeImage> createState() => _SafeImageState();
}

Future<Uint8List> _blur(Uint8List bytes, ImageLimits limits) =>
    Isolate.run(() => blurImage(bytes, limits: limits));

class _SafeImageState extends State<SafeImage> {
  ModerationResult? _result;
  Uint8List? _shown;
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  @override
  void didUpdateWidget(SafeImage old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || old.guard != widget.guard) {
      // Nothing of the previous image may stay visible.
      _result = null;
      _shown = null;
      unawaited(_check());
    }
  }

  Future<void> _check() async {
    final generation = ++_generation;
    final guard = widget.guard;
    ModerationResult result;
    Uint8List? shown;
    try {
      final bytes = await widget._load();
      result = await guard.checkBytes(bytes);
      if (result.verdict == Verdict.allow) {
        shown = bytes;
      } else {
        try {
          shown = await _blur(bytes, guard.limits);
        } catch (_) {
          shown = null;
        }
      }
    } catch (_) {
      result = ModerationResult.failure('the image could not be loaded');
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _result = result;
      _shown = shown;
    });
    widget.onResult?.call(result);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final shown = _shown;
    final empty = widget.placeholder ??
        SizedBox(width: widget.width, height: widget.height);
    if (result == null) return empty;
    final allowed = result.verdict == Verdict.allow;
    if (!allowed && widget.censoredBuilder != null) {
      return widget.censoredBuilder!(context, result, shown);
    }
    if (shown == null) return empty;
    return Image.memory(
      shown,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      semanticLabel: allowed ? widget.semanticLabel : null,
      errorBuilder: (_, __, ___) => empty,
    );
  }
}
