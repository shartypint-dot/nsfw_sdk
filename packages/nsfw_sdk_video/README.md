# nsfw_sdk_video

On-device video checks, frame by frame. **Not published yet.**

```dart
final guard = VideoGuard(images: imageGuard, open: openVideo); // openVideo: nsfw_sdk_video_flutter
final session = guard.check(path);
session.progress.listen(showProgress);
session.findings.listen((f) => print(f.timeRange));
final result = await session.result; // session.cancel() stops it
```

## How it samples

- A frame is checked at least once per `interval` (1 s) over the whole length, including the end. There is
  no limit on the number of frames.
- Every `sceneProbe` (0.5 s) the picture is compared; a new scene is checked at once.
- **Anything shown for less than the interval can be missed.** A shorter interval costs more time.
- Scores are never averaged. Unsafe neighbouring samples become one time range, with the highest score.

## Behaviour

- A scan that is cancelled, out of time, stopped at the first hit, or has frames that failed is never `allow`.
- Only the picture is checked, **not the sound**.
- The limits of the image model apply (see `nsfw_sdk_image`). Accuracy: not measured.

## Platforms

| Platform | Frames | Tested |
|---|---|---|
| Android | `nsfw_sdk_video_flutter` | no |
| iOS 16+, macOS 14+ | `nsfw_sdk_video_flutter` | no |
| Web | `openWebVideo` from `web.dart`; needs your own `ImageModel`, the ONNX runner has no web support yet | compiles only |
| Windows, Linux, macOS command line and servers | `openFfmpegVideo` from `ffmpeg.dart`; needs FFmpeg installed | Linux only (FFmpeg 6.1) |

## FFmpeg (desktop and servers)

```dart
import 'package:nsfw_sdk_video/ffmpeg.dart';

final guard = VideoGuard(images: imageGuard, open: openFfmpegVideo);
```

The `ffmpeg` and `ffprobe` programs are run as separate processes. They are **not included**: install them
(`sudo apt install ffmpeg`, `winget install ffmpeg`, `brew install ffmpeg`) or pass their paths. FFmpeg is
LGPL or GPL depending on the build; an app that ships it must follow that license. Only local files are
read, with network protocols switched off. A sandboxed macOS app cannot start them; use
`nsfw_sdk_video_flutter` there.

Note that the image model runner is Flutter only, so a pure Dart server needs its own `ImageModel`.

## Measured

A 10 minute 720p H.264 test pattern (key frame every 10 s), stand-in model, 2-core Linux machine:
about 220 s, memory 25 to 30 MB (peak 56 MB). Time with the real model: not measured.
