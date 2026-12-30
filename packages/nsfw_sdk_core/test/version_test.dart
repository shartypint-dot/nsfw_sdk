@TestOn('vm')
library;

import 'dart:io';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:test/test.dart';

void main() {
  test('engineVersion matches pubspec.yaml', () {
    // Works from the workspace root and from the package folder.
    var file = File('packages/nsfw_sdk_core/pubspec.yaml');
    if (!file.existsSync()) file = File('pubspec.yaml');
    expect(file.readAsStringSync(), contains('version: $engineVersion\n'));
  });
}
