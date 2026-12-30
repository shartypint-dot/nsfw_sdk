import 'dart:math' as math;
import 'dart:typed_data';

// Bilinear resampling as Pillow does it: when shrinking, every source pixel
// under the filter counts. Same fixed-point arithmetic, so the bytes match.
const _bits = 22;

final class _Coefficients {
  _Coefficients(int from, int to) {
    final scale = from / to;
    final filterScale = math.max(scale, 1.0);
    final support = filterScale;
    final inverse = 1 / filterScale;
    size = support.ceil() * 2 + 1;
    weights = Int32List(to * size);
    start = Int32List(to);
    count = Int32List(to);
    final raw = Float64List(size);
    for (var out = 0; out < to; out++) {
      final center = (out + 0.5) * scale;
      final first = math.max((center - support + 0.5).toInt(), 0);
      final length = math.min((center + support + 0.5).toInt(), from) - first;
      var sum = 0.0;
      for (var i = 0; i < length; i++) {
        final x = ((i + first - center + 0.5) * inverse).abs();
        raw[i] = x < 1 ? 1 - x : 0;
        sum += raw[i];
      }
      for (var i = 0; i < length; i++) {
        final weight = sum == 0 ? 0.0 : raw[i] / sum;
        weights[out * size + i] = (0.5 + weight * (1 << _bits)).toInt();
      }
      start[out] = first;
      count[out] = length;
    }
  }

  late final int size;
  late final Int32List weights;
  late final Int32List start;
  late final Int32List count;
}

Uint8List _pass(
  Uint8List source,
  int width,
  int height,
  int target, {
  required bool horizontal,
}) {
  final c = _Coefficients(horizontal ? width : height, target);
  final outWidth = horizontal ? target : width;
  final outHeight = horizontal ? height : target;
  final out = Uint8List(outWidth * outHeight * 3);
  final step = horizontal ? 3 : width * 3;
  var o = 0;
  for (var y = 0; y < outHeight; y++) {
    for (var x = 0; x < outWidth; x++) {
      final at = horizontal ? x : y;
      final base = horizontal
          ? (y * width + c.start[at]) * 3
          : (c.start[at] * width + x) * 3;
      final offset = at * c.size;
      for (var channel = 0; channel < 3; channel++) {
        var sum = 1 << (_bits - 1);
        var p = base + channel;
        for (var i = 0; i < c.count[at]; i++) {
          sum += source[p] * c.weights[offset + i];
          p += step;
        }
        final value = sum >> _bits;
        out[o++] = value > 255 ? 255 : value;
      }
    }
  }
  return out;
}

/// Resizes packed RGB bytes like Pillow 13: horizontally first, except when
/// the height shrinks by more than twice as many pixels as the width. Older
/// Pillow versions can differ by one step in some channels.
Uint8List resizeRgb(
  Uint8List rgb,
  int width,
  int height,
  int toWidth,
  int toHeight,
) {
  final shrunk = height - toHeight;
  final horizontalFirst = !(shrunk > 0 && shrunk > (width - toWidth) * 2);
  var out = rgb;
  var w = width;
  var h = height;
  for (final horizontal in [horizontalFirst, !horizontalFirst]) {
    if (horizontal && w != toWidth) {
      out = _pass(out, w, h, toWidth, horizontal: true);
      w = toWidth;
    } else if (!horizontal && h != toHeight) {
      out = _pass(out, w, h, toHeight, horizontal: false);
      h = toHeight;
    }
  }
  return out;
}
