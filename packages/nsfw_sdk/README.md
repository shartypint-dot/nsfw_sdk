# nsfw_sdk

On-device content moderation for Dart and Flutter: text, images, video and
spoken audio through one API. Content stays on the device; there is no
telemetry.

```dart
final guard = NsfwGuard(policy: Policy.strict());
final report = await guard.check(const ModerationInput.text('hello'));
print(report.verdict); // allow, review or block
report.notes.forEach(print);
```

`review` and `block` both mean: do not show without a person looking. A check
that could not be done is `review`, never `allow`.

## Adding engines

Text works alone. Create only the engines you need; code that is not used is
left out of a compiled app.

```dart
final guard = NsfwGuard(
  images: ImageSupport(imageModel),
  video: VideoSupport(openVideo),
  speech: SpeechSupport(transcriber, openAudio),
);
await guard.check(ModerationInput.image(bytes));
await guard.check(const ModerationInput.video('/path/clip.mp4'));
await guard.check(const ModerationInput.audio('/path/voice.m4a'));
```

| You want | Add |
| --- | --- |
| Images on Android, iOS, macOS | `nsfw_sdk_image_onnx` (`OnnxImageModel`) |
| Video frames on Android, iOS, macOS | `nsfw_sdk_video_flutter` (`openVideo`) |
| Speech on Android, iOS, macOS | `nsfw_sdk_audio_flutter` (`openAudio`, `SherpaTranscriber`) |
| Video and audio on desktop or servers | `ffmpeg.dart` here (FFmpeg installed) |
| A text classifier | `nsfw_sdk_text_onnx` (no trained model yet) |

A video is checked as pictures and as speech in one report. Without a speech
engine it is `review`; `checkSound: false` leaves the sound out on purpose.

## What has been tried

| Platform | Text | Image | Video | Audio |
| --- | --- | --- | --- | --- |
| Dart on Linux | tested | tested with a stand-in model | tested with FFmpeg | tested with FFmpeg and Whisper (English) |
| Web | tests run under Node | compiles; no model runner | compiles; not run in a browser | no engine |
| Android, iOS | not run on a device | not run | native code not compiled | native code not compiled |
| macOS, Windows | not run | not run | not run | not run |

## Limits

No accuracy is claimed. Word lists have not been reviewed by native speakers.
The image model only knows normal and nsfw. Sounds other than speech are not
detected. Short moments in video can be missed. Combine the results with human
review and a way to report content.

Moving from the single packages: see [MIGRATION.md](MIGRATION.md).
