# nsfw_sdk_video_flutter

`openVideo` for `nsfw_sdk_video` on Android, iOS 16+ and macOS 13+, using the decoders of the system.
It takes a file path (not a `content://` URI) and asks for no permission. **Not published; the native code
has not been compiled or run yet.**

On Android the time of a returned frame is not reported by the system, so it cannot be verified there.
