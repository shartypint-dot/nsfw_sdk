import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_image_onnx/nsfw_sdk_image_onnx.dart';

class Fake implements ImageModel {
  Fake(this.value);
  final double value;

  @override
  Future<double> score(Float32List pixels) async => value;
}

// A 1 x 1 PNG.
final png = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 2, 0, 0, 0, 144, 119, 83, 222, 0, 0, 0, 12, 73, 68, 65, 84,
  120, 156, 99, 248, 207, 192, 0, 0, 3, 1, 1, 0, 201, 254, 146, 239, 0, 0, 0,
  0, 73, 69, 78, 68, 174, 66, 96, 130,
]);

void main() {
  Future<ModerationResult> show(WidgetTester tester, ImageModel model) async {
    ModerationResult? result;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SafeImage.memory(
            png,
            guard: ImageGuard(model: model),
            placeholder: const Text('checking'),
            semanticLabel: 'photo',
            onResult: (r) => result = r,
          ),
        ),
      );
      expect(find.text('checking'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      while (result == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
    return result!;
  }

  Uint8List shownBytes(WidgetTester tester) =>
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes;

  testWidgets('shows an allowed image', (tester) async {
    expect((await show(tester, Fake(0))).verdict, Verdict.allow);
    expect(shownBytes(tester), png);
  });

  testWidgets('never shows the original of a blocked image', (tester) async {
    expect((await show(tester, Fake(1))).verdict, Verdict.block);
    expect(shownBytes(tester), isNot(png));
  });
}
