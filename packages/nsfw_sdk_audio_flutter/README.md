# nsfw_sdk_audio_flutter

For [nsfw_sdk_audio](../nsfw_sdk_audio): `openAudio` (decoders of Android, iOS
and macOS) and `SherpaTranscriber` (Whisper with sherpa_onnx, on the device).

The app downloads a multilingual Whisper model in sherpa-onnx form and gives
the SHA-256 of each file, which is checked before loading:

```dart
final transcriber = await SherpaTranscriber.load(
  const WhisperModelFiles(
    encoder: '.../tiny-encoder.int8.onnx',
    encoderSha256: 'd24fb083ae3b1041fc24e97971d60e280c9342201fbb67b0ab428a8b4a51a434',
    decoder: '.../tiny-decoder.int8.onnx',
    decoderSha256: 'd2fece8dd42771f1df975c6c0445770d0c292bf7547c2cae04a6c0cc57540925',
    tokens: '.../tiny-tokens.txt',
    tokensSha256: 'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126',
  ),
);
```

Models: the `asr-models` release of
https://github.com/k2-fsa/sherpa-onnx (`sherpa-onnx-whisper-tiny.tar.bz2`,
`-base`, `-small`). Do not use `.en` models: they only know English.

Keep `sherpa_onnx` at 2.0.4 or later: versions before 2.0.0 linked espeak-ng
(GPL-3.0).

**Not yet tested on any device**: the Android and Apple decoding code has not
been compiled. Web is not supported.

## Known build problems

- Android: this package cannot yet be used in the same app as
  `nsfw_sdk_image_onnx` or `nsfw_sdk_text_onnx`. `sherpa_onnx` ships ONNX
  Runtime 1.28.2 and `flutter_onnxruntime` needs 1.28.0.
