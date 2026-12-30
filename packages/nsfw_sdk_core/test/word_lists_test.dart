@TestOn('vm')
library;

import 'dart:io';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_core/src/text/word_lists.g.dart';
import 'package:test/test.dart';

import '../tool/generate.dart';

void main() {
  final root = Directory('data').existsSync() ? '' : 'packages/nsfw_sdk_core/';

  test('generated lists match data/', () {
    final source = File('${root}lib/src/text/word_lists.g.dart');
    String squash(String s) => s.replaceAll(RegExp(r'\s|,'), '');
    expect(
      squash(source.readAsStringSync()).replaceAll('"', "'"),
      squash(generate(Directory('${root}data'))).replaceAll('"', "'"),
      reason: 'run: dart run tool/generate.dart',
    );
  });

  test('every listed term is found', () {
    const categories = {
      'sexualExplicit',
      'sexualSuggestive',
      'profanity',
      'harassment',
    };
    for (final language in TextGuard.supportedLanguages) {
      final guard = TextGuard();
      for (final group in wordLists[language]!.entries) {
        if (!categories.contains(group.key)) continue;
        for (final term in group.value) {
          if (term.runes.every((int r) => r > 0x2fff && r < 0x1f000) ||
              RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(term)) {
            expect(
              guard.check(term, languages: [language]).findings,
              isNotEmpty,
              reason:
                  '$language: ${group.key} entry ${group.value.indexOf(term)}',
            );
          }
        }
      }
    }
  });
}
