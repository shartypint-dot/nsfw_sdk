// A command line example, so printing is the point.
// ignore_for_file: avoid_print
import 'package:nsfw_sdk_text_ml/nsfw_sdk_text_ml.dart';

Future<void> main() async {
  // No model is loaded here, so the result says "rules only".
  final result = await HybridTextGuard().check('hello');
  print(result.toJson());
}
