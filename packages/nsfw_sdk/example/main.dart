import 'package:nsfw_sdk/nsfw_sdk.dart';

// Text moderation needs no model: `dart run example/main.dart`.
Future<void> main() async {
  final guard = NsfwGuard(policy: Policy.strict());
  for (final text in ['good morning', 'you son of a bitch']) {
    final report = await guard.check(ModerationInput.text(text));
    print('${report.verdict.name}: ${report.toJson()}');
  }
}
