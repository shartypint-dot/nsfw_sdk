// ignore_for_file: avoid_print
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

void main() {
  const sentence = 'The doctor explained the results to the patient calmly. ';
  final text = (sentence * 20).substring(0, 1000);
  final guard = TextGuard();

  final first = Stopwatch()..start();
  guard.check(text);
  print('first check (builds word indexes): ${first.elapsedMilliseconds} ms');

  for (var i = 0; i < 200; i++) {
    guard.check(text);
  }
  final watch = Stopwatch()..start();
  const runs = 1000;
  for (var i = 0; i < runs; i++) {
    guard.check(text);
  }
  print('1000 characters: '
      '${(watch.elapsedMicroseconds / runs / 1000).toStringAsFixed(2)} ms');
}
