import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nsfw_sdk_text_onnx/src/encoder.dart';

/// Compares Dart token ids with ids written by the Python tokenizer.
int mismatches(String tokenizerJson, List<Object?> cases, String prefix) {
  final encoder = TextEncoder(tokenizerJson, prefix: prefix, maxLength: 128);
  var bad = 0;
  for (final c in cases.cast<Map<String, Object?>>()) {
    final ids = encoder.encode(c['text']! as String).ids;
    if (ids.join(',') != (c['ids']! as List<Object?>).join(',')) bad++;
  }
  return bad;
}

List<Object?> readCases(String path) =>
    jsonDecode(File(path).readAsStringSync()) as List<Object?>;

void main() {
  final tokenizer = File('test/fixtures/tokenizer.json').readAsStringSync();

  test('same ids as Python on the fixture', () {
    final cases = readCases('test/fixtures/cases.json');
    expect(mismatches(tokenizer, cases, 'query: '), 0);
  });

  test('long text is cut and keeps the closing token', () {
    final encoder = TextEncoder(tokenizer, prefix: 'query: ', maxLength: 16);
    final short = encoder.encode('hello');
    final long = encoder.encode('hello world ' * 50);
    expect(short.truncated, isFalse);
    expect(long.truncated, isTrue);
    expect(long.ids.length, 16);
    expect(long.ids.last, short.ids.last);
  });

  // Set NSFW_MODEL_DIR to the unzipped notebook output to run this.
  final dir = Platform.environment['NSFW_MODEL_DIR'];
  test('same ids as Python on the trained tokenizer', () {
    final cases = readCases('$dir/golden.json');
    final json = File('$dir/tokenizer.json').readAsStringSync();
    expect(mismatches(json, cases, 'query: '), 0);
  }, skip: dir == null ? 'NSFW_MODEL_DIR is not set' : null);
}
