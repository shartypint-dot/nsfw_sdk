import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nsfw_sdk_audio_flutter/nsfw_sdk_audio_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads samples through the platform channel', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('nsfw_sdk_audio'), (
      call,
    ) async {
      calls.add(call.method);
      return switch (call.method) {
        'open' => {'id': 1, 'samples': 32000},
        // 16384 and -16384, little endian.
        'read' => Uint8List.fromList([0, 64, 0, 192]),
        _ => null,
      };
    });

    final audio = await openAudio('a.m4a');
    expect(audio.duration, const Duration(seconds: 2));
    final samples = await audio.read(Duration.zero, const Duration(seconds: 1));
    expect(samples, [0.5, -0.5]);
    await audio.close();
    expect(calls, ['open', 'read', 'close']);
  });
}
