# nsfw_sdk_audio

Checks what is **said** in audio and video files, on the device:
file → 16 kHz mono → speech to text → text check → findings with times.

It does **not** detect other sounds (moans, noises, music).

```dart
final guard = AudioGuard(transcriber: transcriber, open: openAudio);
final session = guard.check(path);
session.progress.listen(print);
final result = await session.result;
print(result.verdict);
for (final f in result.moderation.findings) {
  print('${f.category.name} ${f.timeRange!.start} - ${f.timeRange!.end}');
}
result.notes.forEach(print);
```

| Platform | `open` | `transcriber` |
| --- | --- | --- |
| Android, iOS, macOS | `openAudio` (nsfw_sdk_audio_flutter) | `SherpaTranscriber` (same package) |
| Windows, Linux, servers | `openFfmpegAudio` (`ffmpeg.dart`, FFmpeg installed) | `SherpaTranscriber`, or your own |
| Web | `PcmAudioSource` with samples you decode | your own `Transcriber` |

## Rules

- A file that is silent, has no recognised words, has no sound, or could not be
  fully read or transcribed is never `allow`.
- A spoken language without a word list is never `allow`.
- Hindi and Urdu speech is written as Hindi, turned into Latin letters and
  checked with the Roman Urdu and Roman Hindi lists.
- Sexual words and a child word anywhere in the same file give `minorSafety`.
- Transcripts are not stored in the result.

## Limits

- Times are those of the piece the words were heard in (up to 20 seconds, more
  if the same thing is found in neighbouring pieces).
- Speech recognition makes mistakes, so unsafe words can be missed. Recognition
  of Urdu with small Whisper models is known to be weak.
- English words spoken inside Hindi or Urdu speech may be written in Hindi
  letters, and are then missed by the English lists.

## Measured

Whisper int8 models, 2 CPU threads, Linux x86-64 server. **Only 3 English test
recordings (28 s)**: far too little to say how accurate any model is.

| Model | English word error rate | Audio seconds per second | Peak memory, 5 min file |
| --- | --- | --- | --- |
| tiny | 6.5 % | 12 | about 520 to 750 MB |
| base | 5.2 % | 7 | about 1.0 GB |
| small | 3.9 % | 2.5 | about 1.6 GB |

Speed and memory are from 5 to 10 minute files (the memory of the whole Dart
process, run from source; the lower tiny figure is compiled). No other language
has been measured. Use `tool/measure.py` with your own recordings.
