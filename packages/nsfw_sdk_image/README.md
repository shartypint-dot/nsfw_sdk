# nsfw_sdk_image

On-device image checks. Images are not sent anywhere. **Not published yet.**

```dart
final guard = ImageGuard(model: model);        // model: see nsfw_sdk_image_onnx
final result = await guard.checkBytes(bytes);  // also checkUrl, and checkFile from io.dart
if (result.verdict != Verdict.allow) show(blurImage(bytes));
```

## What it can and cannot detect

The model (Falconsai/nsfw_image_detection) only answers "normal" or "nsfw". The score is reported as
`sexualExplicit`.

- It **cannot** tell suggestive from explicit.
- It does **not** detect minors, violence, weapons, drugs or hate symbols. Do not rely on it for child safety.
- Accuracy: **not measured** by this project.
- It makes mistakes in both directions. Keep a way for people to report and review.

## Behaviour

- A check that fails, has no model, or cannot read the image gives `review`, never `allow`.
- JPEG, PNG, GIF, WebP and BMP. **HEIC and AVIF are not supported** and give `review`.
- Limits: 20 MB, 40 million pixels, two checks at a time. Animations: up to 16 frames are scored; if
  frames were skipped the result is at least `review`.
- `checkUrl` uses HTTPS only, with a size limit and timeout. On a server, validate hosts yourself first.
- Transparent areas are checked as if on white.

## Preprocessing

One Dart implementation for all platforms, following the model's `preprocessor_config.json`: 224 x 224
bilinear resize as Pillow 13 does it, RGB, values from -1 to 1, EXIF rotation applied. Tests compare it
with Python: PNG, lossless WebP and BMP inputs give identical bytes. JPEG decoders differ slightly (mean
difference below 1 of 255 per value in our test pictures; single values up to 30 with 4:2:0 color).
The effect on scores is **not measured**.

`checkUrl` and the checks work in pure Dart. The ONNX runner does not support web yet.
