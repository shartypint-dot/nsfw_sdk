@TestOn('vm')
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:nsfw_sdk_text_ml/io.dart';
import 'package:test/test.dart';

void main() {
  const data = [1, 2, 3, 4, 5, 6];
  final url = Uri.parse('https://example.com/model.onnx');
  ModelFile file({String? hash, int? bytes}) => ModelFile(
        name: 'model.onnx',
        url: url,
        sha256: hash ?? sha256.convert(data).toString(),
        bytes: bytes ?? data.length,
      );

  late Directory dir;
  var downloads = 0;
  Stream<List<int>> fetch(Uri _) {
    downloads++;
    return Stream.fromIterable([data.sublist(0, 3), data.sublist(3)]);
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('nsfw_store');
    downloads = 0;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('downloads once, reports progress and caches', () async {
    final store = ModelStore(dir, fetch: fetch);
    final seen = <int>[];
    final first = await store.ensure(file(), onProgress: (r, _) => seen.add(r));
    await store.ensure(file());
    expect(first.readAsBytesSync(), data);
    expect(seen, [3, 6]);
    expect(downloads, 1);
  });

  test('a changed cached file is downloaded again', () async {
    final store = ModelStore(dir, fetch: fetch);
    (await store.ensure(file())).writeAsBytesSync([9]);
    expect((await store.ensure(file())).readAsBytesSync(), data);
    expect(downloads, 2);
  });

  test('wrong checksum or size leaves nothing behind', () async {
    final store = ModelStore(dir, fetch: fetch);
    for (final bad in [file(hash: 'a' * 64), file(bytes: 4), file(bytes: 9)]) {
      await expectLater(store.ensure(bad), throwsA(isA<ModelException>()));
      expect(dir.listSync(), isEmpty);
    }
  });

  test('only https and plain names are accepted', () {
    expect(
      () => ModelFile(
        name: 'm',
        url: Uri.parse('http://example.com/m'),
        sha256: 'a' * 64,
        bytes: 1,
      ),
      throwsArgumentError,
    );
    for (final name in ['../m', '..', 'a/b']) {
      expect(
        () => ModelFile(name: name, url: url, sha256: 'a' * 64, bytes: 1),
        throwsArgumentError,
      );
    }
  });
}
