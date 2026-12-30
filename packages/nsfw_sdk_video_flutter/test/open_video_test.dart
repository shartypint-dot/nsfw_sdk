import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nsfw_sdk_video_flutter/nsfw_sdk_video_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('nsfw_sdk_video');

  test('talks to the platform code', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'open' => {'id': 7, 'durationMs': 2500},
        'frame' => {
            'rgba': Uint8List(16),
            'width': 2,
            'height': 2,
            'timeMs': 1000,
          },
        _ => null,
      };
    });

    final video = await openVideo('a.mp4');
    expect(video.duration, const Duration(milliseconds: 2500));
    final frame = await video.frameAt(const Duration(seconds: 1));
    expect((frame.width, frame.height, frame.rgba.length), (2, 2, 16));
    await video.close();
    expect(calls, ['open', 'frame', 'close']);
  });
}
