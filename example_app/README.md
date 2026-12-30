# nsfw_sdk example

```sh
./check_build.sh        # builds macOS, Android and iOS, writes build_log.txt
flutter run -d macos    # or an Android / iOS device
```

In the app:

- **Check text** works at once.
- **Test decoders** opens a video or audio file with the native decoders; no
  model needed.
- **Load speech model**: choose `tiny-encoder.int8.onnx`,
  `tiny-decoder.int8.onnx` and `tiny-tokens.txt` together, then check audio.
- **Load image model**: paste the SHA-256 and choose `image_int8.onnx` made by
  `tools/image_model/convert.py`.

Without a model the answer is `review`, not `allow`. The web is not a target of
this app: see `packages/nsfw_sdk/example` for text on the web.
