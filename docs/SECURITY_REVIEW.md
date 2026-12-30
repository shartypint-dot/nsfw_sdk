# Security and privacy review (30 December 2026)

A review of the source by its author, not an independent audit.

## Network

Only two places use the network, both on request: `ImageGuard.fetch/checkUrl`
and `ModelStore`. No telemetry, no content is sent anywhere.

- Both accept `https` only and check every redirect.
- Downloads have size limits and time limits.
- `ImageGuard` does not block internal addresses. A server must check the host
  of untrusted URLs itself.

## Model files

- `ModelStore`, `OnnxImageModel`, `ModelBundle` and `SherpaTranscriber` check a
  pinned SHA-256 before loading. (`ModelBundle` did not pin until this review.)
- The check and the load are two reads: keep models in a folder that only the
  app can write.

## Temporary files

- The Android and Apple audio decoders write the decoded sound (the user's
  content) to the app's cache. It is deleted on `close`, and files older than a
  day are deleted at the next start. A killed app leaves it until then.
- FFmpeg decoding and video frames use no temporary files.

## Logs and results

- The Dart, Kotlin and Swift code prints nothing. Error messages hold no paths,
  text or transcripts. Results hold positions and times, not content.
- The sherpa-onnx library prints its own warnings (lengths and token counts) to
  the error output.

## Programs and input

- FFmpeg is started with an argument list, not through a shell, and may only
  read local files.
- Image and text sizes are limited.

## Open

- License notices of code inside the sherpa-onnx and ONNX Runtime binaries are
  not collected yet.
- No fuzz testing of image or media decoding.
