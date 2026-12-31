@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';
import 'package:test/test.dart';

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

void main() {
  final cases = (jsonDecode(File('test/fixtures/cases.json').readAsStringSync())
          as List<Object?>)
      .cast<Map<String, Object?>>();

  group('matches Python', () {
    for (final c in cases) {
      final name = c['file']! as String;
      final lossy = c['lossy']! as bool;
      test(name, () {
        final ours = resizeForModel(decodeImage(fixture(name)).frames.single);
        final theirs = toRgb(
          decodeImage(fixture('$name.expected.png')).frames.single,
        );
        expect(ours.length, theirs.length);
        var total = 0;
        var worst = 0;
        for (var i = 0; i < ours.length; i++) {
          final d = (ours[i] - theirs[i]).abs();
          total += d;
          worst = math.max(worst, d);
        }
        final mean = total / ours.length;
        if (lossy) {
          // JPEG decoders round differently and fill in subsampled color
          // differently (measured mean 1.24 of 255 for 4:2:0 at 384 px).
          printOnFailure('mean $mean, worst $worst');
          if (Platform.environment['SHOW_DIFF'] == '1') {
            // ignore: avoid_print
            print('$name mean ${mean.toStringAsFixed(3)} worst $worst');
          }
          expect(mean, lessThan(1.5));
        } else {
          expect(worst, 0);
        }
      });
    }
  });

  test('tensor is channel first and normalized', () {
    final rgb = Uint8List(384 * 384 * 3)
      ..[0] = 255
      ..[2] = 51;
    final tensor = toTensor(rgb);
    expect(tensor.length, 3 * 384 * 384);
    expect(tensor[0], 1);
    expect(tensor[384 * 384], -1);
    expect(tensor[2 * 384 * 384], closeTo(-0.6, 1e-6));
  });

  test('transparent areas become white', () {
    final image = decodeImage(fixture('transparent.png')).frames.single;
    expect(toRgb(image).every((v) => v == 255), isTrue);
  });

  for (final (name, count) in [
    ('animated.gif', 16),
    ('animated.png', 4),
    ('animated.webp', 4),
  ]) {
    test('reads the frames of $name', () {
      final prepared = prepareImage(fixture(name));
      expect(prepared.frames.length, count);
      expect(prepared.complete, name != 'animated.gif');
      // The first and the last frame differ, so both were really decoded.
      expect(prepared.frames.first[0], isNot(prepared.frames.last[0]));
    });
  }

  test('an animation over the pixel limit is not complete', () {
    final prepared = prepareImage(
      fixture('animated.gif'),
      limits: const ImageLimits(maxPixels: 40 * 40 * 5),
    );
    expect(prepared.frames.length, 1);
    expect(prepared.complete, isFalse);
  });

  group('rejects', () {
    void rejects(String what, Uint8List bytes, [ImageLimits? limits]) {
      test(what, () {
        expect(
          () => prepareImage(bytes, limits: limits ?? const ImageLimits()),
          throwsA(isA<ImageException>()),
        );
      });
    }

    rejects('empty input', Uint8List(0));
    rejects('text', Uint8List.fromList(utf8.encode('not an image at all')));
    rejects('a cut PNG', Uint8List.sublistView(fixture('large.png'), 0, 500));
    rejects('a cut JPEG header',
        Uint8List.sublistView(fixture('photo_420.jpg'), 0, 100));
    rejects('too many bytes', fixture('large.png'),
        const ImageLimits(maxBytes: 100));
    rejects('too many pixels', fixture('large.png'),
        const ImageLimits(maxPixels: 100));
  });

  test('censored copies are small PNGs without EXIF', () {
    for (final out in [
      blurImage(fixture('orient6.jpg'), maxSide: 48),
      pixelateImage(fixture('orient6.jpg'), maxSide: 48),
    ]) {
      expect(out.sublist(1, 4), 'PNG'.codeUnits);
      final image = decodeImage(out).frames.single;
      // Orientation 6 turns the stored 96 x 64 picture upright as 64 x 96.
      expect((image.width, image.height), (32, 48));
      expect(image.exif.imageIfd.hasOrientation, isFalse);
    }
  });
}
