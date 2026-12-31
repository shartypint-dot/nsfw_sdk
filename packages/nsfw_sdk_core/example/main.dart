// A command line tour of the package, so printing is the point.
// ignore_for_file: avoid_print
//
// dart run example/main.dart
// dart run example/main.dart "your own text"
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

void main(List<String> args) {
  // 1. Create a guard once and reuse it.
  //    Policy.moderate() is the default; strict() suits younger audiences.
  final guard = TextGuard(
    policy: Policy.strict(),
    // Your own terms are always reported.
    blockList: {
      Category.harassment: ['get lost loser'],
    },
  );

  // 2. Check some text.
  final samples = args.isEmpty
      ? [
          'Good morning, how are you?',
          'Please send me your nudes',
          'get lost loser',
        ]
      : [args.join(' ')];

  for (final text in samples) {
    final result = guard.check(text);

    // 3. Only `allow` should pass. Hold `review` and `block`.
    print('"$text" -> ${result.verdict.name}');

    // 4. A message for the person. It never repeats what they wrote.
    print(result.explain());

    // 5. Details for your own code: category, score and position.
    for (final finding in result.findings) {
      final span = finding.textSpan;
      print(
        '  ${finding.category.name} ${finding.score}'
        '${span == null ? '' : ' at ${span.start}..${span.end}'}',
      );
    }
    print('');
  }

  // 6. Zero tolerance also blocks everyday words about the body and children.
  final locked = TextGuard.zeroTolerance(allowList: ['chest pain']);
  print('zero tolerance: ${locked.check('dance video').verdict.name}');
  print('allow list:     ${locked.check('chest pain').verdict.name}');
}
