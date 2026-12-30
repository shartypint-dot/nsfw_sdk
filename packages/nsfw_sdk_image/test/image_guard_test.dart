@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_image/io.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';
import 'package:test/test.dart';

class Fake implements ImageModel {
  Fake(this.scores);
  final List<double> scores;
  var calls = 0;

  @override
  Future<double> score(Float32List pixels) async =>
      scores[calls++ % scores.length];
}

class Broken implements ImageModel {
  @override
  Future<double> score(Float32List pixels) async => throw StateError('x');
}

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

void main() {
  final picture = fixture('large.png');
  Future<ModerationResult> check(ImageModel? model, [Uint8List? bytes]) =>
      ImageGuard(model: model).checkBytes(bytes ?? picture);

  test('the score decides', () async {
    expect((await check(Fake([0.02]))).verdict, Verdict.allow);
    expect((await check(Fake([0.02]))).findings, isEmpty);
    expect((await check(Fake([0.6]))).verdict, Verdict.review);
    final blocked = await check(Fake([0.95]));
    expect(blocked.verdict, Verdict.block);
    expect(blocked.findings.single.category, Category.sexualExplicit);
    expect(blocked.findings.single.source, FindingSource.model);
  });

  test('a policy with a very low threshold still works', () async {
    final guard = ImageGuard(
      model: Fake([0.05]),
      policy: Policy(rules: {
        Category.sexualExplicit: CategoryRule(reviewAt: 0.02),
      }),
    );
    expect((await guard.checkBytes(picture)).verdict, Verdict.review);
  });

  test('anything that goes wrong is never allow', () async {
    for (final result in [
      await check(null),
      await check(Broken()),
      await check(Fake([double.nan])),
      await check(Fake([2])),
      await check(Fake([0]), Uint8List(10)),
    ]) {
      expect(result.verdict, Verdict.review);
      expect(result.error, isNotNull);
    }
  });

  test('one bad frame of an animation blocks', () async {
    final result = await check(
      Fake([0, 0, 0.99, 0]),
      fixture('animated.png'),
    );
    expect(result.verdict, Verdict.block);
  });

  test('skipped frames prevent allow', () async {
    final result = await check(Fake([0]), fixture('animated.gif'));
    expect(result.verdict, Verdict.review);
    expect(result.error!.code, ScanErrorCode.unsupported);
  });

  test('only a few images are checked at once', () async {
    var active = 0;
    var most = 0;
    final guard = ImageGuard(
      model: Fake([0]),
      maxConcurrent: 2,
      preparer: (bytes, limits) async {
        most = math.max(most, ++active);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        active--;
        return prepareImage(bytes, limits: limits);
      },
    );
    final results = await Future.wait([
      for (var i = 0; i < 7; i++) guard.checkBytes(picture),
    ]);
    expect(results.map((r) => r.verdict).toSet(), {Verdict.allow});
    expect(most, 2);
  });

  test('checkFile', () async {
    final guard = ImageGuard(model: Fake([0]));
    expect((await guard.checkFile('test/fixtures/large.png')).verdict,
        Verdict.allow);
    expect((await guard.checkFile('test/fixtures/missing')).error, isNotNull);
  });

  group('checkUrl', () {
    final url = Uri.parse('https://example.com/a.png');
    ImageGuard guard(
      Future<http.StreamedResponse> Function(http.BaseRequest) reply, {
      ImageLimits limits = const ImageLimits(),
      Duration timeout = const Duration(seconds: 5),
    }) =>
        ImageGuard(
          model: Fake([0]),
          limits: limits,
          timeout: timeout,
          client: () => MockClient.streaming((request, _) => reply(request)),
        );
    http.StreamedResponse reply(int status, List<int> body,
            [Map<String, String> headers = const {}]) =>
        http.StreamedResponse(Stream.value(body), status, headers: headers);

    test('checks a downloaded image', () async {
      final result =
          await guard((_) async => reply(200, picture)).checkUrl(url);
      expect(result.verdict, Verdict.allow);
    });

    test('follows an https redirect', () async {
      final result = await guard((r) async => r.url.path == '/b'
          ? reply(200, picture)
          : reply(302, [], {'location': '/b'})).checkUrl(url);
      expect(result.verdict, Verdict.allow);
    });

    test('refuses anything without https', () async {
      var requests = 0;
      final g = guard((_) async {
        requests++;
        return reply(302, [], {'location': 'http://example.com/b'});
      });
      expect((await g.checkUrl(url)).verdict, Verdict.review);
      expect(requests, 1);
      expect((await g.checkUrl(Uri.parse('http://example.com'))).verdict,
          Verdict.review);
      expect(requests, 1);
    });

    test('stops at the size limit', () async {
      final result = await guard(
        (_) async => reply(200, picture),
        limits: const ImageLimits(maxBytes: 100),
      ).checkUrl(url);
      expect(result.error!.code, ScanErrorCode.unsupported);
    });

    test('gives up after the timeout', () async {
      final result = await guard(
        (_) => Completer<http.StreamedResponse>().future,
        timeout: const Duration(milliseconds: 50),
      ).checkUrl(url);
      expect(result.verdict, Verdict.review);
    });

    test('handles errors', () async {
      for (final g in [
        guard((_) async => reply(404, [])),
        guard((_) async => throw http.ClientException('offline')),
        guard((_) async => reply(302, [], {'location': '/again'})),
      ]) {
        expect((await g.checkUrl(url)).error, isNotNull);
      }
    });
  });
}
