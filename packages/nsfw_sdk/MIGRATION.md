# Migration

Nothing has been published yet, so this is for code written against the
packages during development.

## From the single guards to NsfwGuard

The single guards still work. `NsfwGuard` is a front for them.

| Before | After |
| --- | --- |
| `TextGuard(policy: p).check(s)` | `NsfwGuard(policy: p).check(ModerationInput.text(s))` |
| `ImageGuard(model: m).checkBytes(b)` | `images: ImageSupport(m)`, `ModerationInput.image(b)` |
| `ImageGuard(model: m).checkPixels(..)` | `ModerationInput.pixels(..)` |
| `ImageGuard(model: m).checkUrl(u)` | `ModerationInput.imageUrl(u)` |
| `VideoGuard(..).check(path)` | `video: VideoSupport(open)`, `ModerationInput.video(path)` |
| `AudioGuard(..).check(path)` | `speech: SpeechSupport(t, open)`, `ModerationInput.audio(path)` |

The result is a `ModerationReport`: `result` is the old `ModerationResult`, and
`notes` says what was and was not checked. `NsfwGuard` gives progress through a
callback and is stopped by completing a `cancel` future; for a stream of video
findings use `VideoGuard` directly.

## Breaking changes

- `ModelBundle.open` (nsfw_sdk_text_onnx) now requires `manifestSha256`.
- An `AudioOpener` should throw `NoSoundException` for a file without a sound
  track (`openAudio` and `openFfmpegAudio` do).
