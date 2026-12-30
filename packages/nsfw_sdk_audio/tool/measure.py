"""Speech recognition speed and word error rate, per language.

    pip install sherpa-onnx==2.0.4 numpy      (ffmpeg must be installed)
    python measure.py MODEL_DIR SIZE RECORDINGS

MODEL_DIR is an unpacked sherpa-onnx Whisper model, SIZE is tiny, base or
small. RECORDINGS has one folder per language code (ur, hi, en, ...), each with
audio files of at most 30 seconds and, next to each, a .txt file with the same
name holding the exact words, written in that language's script.
"""

import pathlib
import subprocess
import sys
import time
import unicodedata

import numpy as np
import sherpa_onnx


def words(text):
    text = unicodedata.normalize("NFC", text).lower()
    # Letters, marks and digits; everything else separates words.
    return "".join(
        c if unicodedata.category(c)[0] in "LMN" else " " for c in text
    ).split()


def units(text, language):
    # Chinese has no spaces: count characters.
    return list("".join(words(text))) if language == "zh" else words(text)


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        new = [i]
        for j, y in enumerate(b, 1):
            new.append(min(row[j] + 1, new[j - 1] + 1, row[j - 1] + (x != y)))
        row = new
    return row[-1]


def samples(path):
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", "16000",
         "-f", "f32le", "pipe:1"],
        check=True, capture_output=True,
    ).stdout
    return np.frombuffer(raw, np.float32)


def main(model_dir, size, recordings):
    model = pathlib.Path(model_dir)
    for folder in sorted(p for p in pathlib.Path(recordings).iterdir() if p.is_dir()):
        language = folder.name
        recognizer = sherpa_onnx.OfflineRecognizer.from_whisper(
            encoder=str(model / f"{size}-encoder.int8.onnx"),
            decoder=str(model / f"{size}-decoder.int8.onnx"),
            tokens=str(model / f"{size}-tokens.txt"),
            language=language,
            num_threads=2,
        )
        errors = total = count = 0
        audio_seconds = used = 0.0
        for path in sorted(folder.iterdir()):
            text = path.with_suffix(".txt")
            if path.suffix == ".txt" or not text.exists():
                continue
            audio = samples(path)
            stream = recognizer.create_stream()
            stream.set_option("max_tokens_per_second", "30")
            stream.set_option("max_context_tokens", "-1")
            stream.accept_waveform(16000, audio)
            start = time.time()
            recognizer.decode_stream(stream)
            used += time.time() - start
            audio_seconds += len(audio) / 16000
            expected = units(text.read_text(encoding="utf-8"), language)
            errors += distance(expected, units(stream.result.text, language))
            total += len(expected)
            count += 1
        if total:
            print(f"{language}: {count} files, {audio_seconds:.0f} s, "
                  f"WER {100 * errors / total:.1f}%, "
                  f"{audio_seconds / used:.1f} audio seconds per second")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
