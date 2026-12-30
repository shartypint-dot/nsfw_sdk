# nsfw_sdk

Open-source content moderation for Dart and Flutter. Work in progress: nothing is published yet.

| Package | What it does | Status |
|---|---|---|
| `nsfw_sdk_core` | result types, policy, text rules | Phase 1A (not published) |
| `nsfw_sdk_text_ml` | ML text classifier | Phase 1B in progress, no model yet |
| `nsfw_sdk_text_onnx` | Flutter runner for that classifier | Phase 1B in progress, untested on devices |
| `nsfw_sdk_image` | image checks, blur and pixelate | Phase 2 in progress, no model converted yet |
| `nsfw_sdk_image_onnx` | Flutter model runner and `SafeImage` widget | Phase 2 in progress, untested on devices |
| `nsfw_sdk_video` | video scanning | Phase 3 in progress, tested with real files on Linux (FFmpeg) |
| `nsfw_sdk_video_flutter` | frames on Android, iOS, macOS | Phase 3 in progress, native code not compiled yet |
| `nsfw_sdk_audio` | checks what is said in audio and video | Phase 4 in progress, tested with English speech on Linux |
| `nsfw_sdk_audio_flutter` | audio decoding and Whisper (sherpa_onnx) | Phase 4 in progress, native code not compiled yet |
| `nsfw_sdk` | one API over all of the above | Phase 5 in progress (not published) |

## Who can use it

pub.dev serves Dart and Flutter developers (including Flutter web). React, React Native,
native Android (Kotlin/Java) and native iOS (Swift) projects cannot add a pub.dev package.
Reaching them needs separate distributions (npm, Maven, Swift Package Manager), which are
not built yet.

## Develop

```sh
dart pub get
dart format .
dart analyze --fatal-infos
dart test packages/nsfw_sdk_core packages/nsfw_sdk_text_ml
(cd packages/nsfw_sdk_image && dart test)   # its test files are relative to the package
(cd packages/nsfw_sdk_video && dart test)
(cd packages/nsfw_sdk_audio && dart test)
(cd packages/nsfw_sdk && dart test)
```

## Check and release

`tool/release_check.sh` runs analyze, tests, publish dry runs and the example builds. It publishes
nothing. Steps for a release: [docs/RELEASE.md](docs/RELEASE.md). Security and privacy:
[docs/SECURITY_REVIEW.md](docs/SECURITY_REVIEW.md).
