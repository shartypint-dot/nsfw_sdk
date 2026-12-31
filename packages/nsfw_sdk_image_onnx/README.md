# nsfw_sdk_image_onnx

ONNX Runtime runner and `SafeImage` widget for `nsfw_sdk_image`. **Not published, not yet run on a device.**

```dart
// Downloads the model on first use, verifies it, then works offline.
final model = await OnnxImageModel.download(
  onProgress: (received, total) => print('$received / $total'),
);
final guard = ImageGuard(model: model, preparer: prepareInBackground);

SafeImage.network(Uri.parse(url), guard: guard, placeholder: const Spinner());
```

The model is about 90 MB, downloaded once from this project's GitHub Releases and checked against a SHA-256
pinned in the package. If the download fails, `download` throws and nothing has been scanned.

Android release builds need `<uses-permission android:name="android.permission.INTERNET"/>`; sandboxed macOS
apps need the `com.apple.security.network.client` entitlement.

To ship your own model file instead, use `OnnxImageModel.load(file, sha256: pinnedSha256)`.

`SafeImage` shows the placeholder while checking, the image only on `allow`, and otherwise a blurred copy
(or your `censoredBuilder`). Keep one `ImageGuard` for the app; do not create it inside `build`.

The plugin needs iOS 16 or macOS 14 at least. Web is not supported yet. The package asks for no camera or
gallery permission.

## Known build problems

- iOS and macOS: keep Swift Package Manager on. With CocoaPods, `pod install`
  fails because `download.onnxruntime.ai` has been broken since November 2026
  ([microsoft/onnxruntime#34408](https://github.com/microsoft/onnxruntime/issues/34408)).
- Android: this package cannot yet be used in the same app as
  `nsfw_sdk_audio_flutter`. Both bring their own `libonnxruntime.so`, in
  versions that do not match.
