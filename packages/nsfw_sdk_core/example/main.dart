// A command line example, so printing is the point.
// ignore_for_file: avoid_print
//
// dart run packages/nsfw_sdk_core/example/main.dart "text to check"
import 'dart:convert';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

void main(List<String> args) {
  final text = args.isEmpty ? 'Please send me your nudes' : args.join(' ');
  final result = TextGuard(policy: Policy.strict()).check(text);
  print(const JsonEncoder.withIndent('  ').convert(result.toJson()));
}
