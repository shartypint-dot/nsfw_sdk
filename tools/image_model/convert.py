"""Converts Falconsai/nsfw_image_detection (Apache-2.0) to a quantized ONNX file.

    pip install torch transformers onnx onnxruntime pillow
    python convert.py --out image_model [--images FOLDER_OF_SAFE_IMAGES]

Input "pixel_values": 1 x 3 x 224 x 224. Output "score": probability of "nsfw".
"""
import argparse
import hashlib
import json
import pathlib

import numpy as np
import onnxruntime
import torch
from onnxruntime.quantization import QuantType, quantize_dynamic
from PIL import Image, ImageOps
from transformers import AutoImageProcessor, AutoModelForImageClassification

MODEL = "Falconsai/nsfw_image_detection"
REVISION = "96cb0d0342c7afb80cab76ecc58b265fa44da256"


class Score(torch.nn.Module):
    def __init__(self, model, index):
        super().__init__()
        self.model, self.index = model, index

    def forward(self, pixel_values):
        logits = self.model(pixel_values=pixel_values).logits
        return torch.softmax(logits, dim=-1)[:, self.index : self.index + 1]


def check_preprocessing(processor):
    """The Dart code has these values built in; stop if the model differs."""
    expected = {
        "size": {"height": 224, "width": 224},
        "image_mean": [0.5, 0.5, 0.5],
        "image_std": [0.5, 0.5, 0.5],
        "resample": 2,
    }
    for name, value in expected.items():
        actual = getattr(processor, name)
        if name == "size":
            actual = {key: actual[key] for key in value}
        elif name == "resample":
            actual = int(actual)
        else:
            actual = list(actual)
        if actual != value:
            raise SystemExit(f"{name} is {actual}, but the SDK expects {value}")
    if abs(processor.rescale_factor - 1 / 255) > 1e-9:
        raise SystemExit("unexpected rescale factor")


def prepare(image):
    image = ImageOps.exif_transpose(image).convert("RGB")
    image = image.resize((224, 224), Image.Resampling.BILINEAR)
    array = (np.asarray(image, np.float32) / 255 - 0.5) / 0.5
    return array.transpose(2, 0, 1)[None]


def samples(folder):
    if folder:
        for path in sorted(pathlib.Path(folder).iterdir()):
            if path.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp", ".bmp"}:
                yield prepare(Image.open(path))
    else:
        rng = np.random.default_rng(0)
        for _ in range(8):
            yield prepare(Image.fromarray(rng.integers(0, 256, (240, 320, 3), np.uint8)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", default=MODEL)
    parser.add_argument("--revision", default=REVISION)
    parser.add_argument("--out", default="image_model")
    parser.add_argument("--images", help="your own safe images, for the comparison")
    args = parser.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    revision = None if pathlib.Path(args.model).is_dir() else args.revision

    model = AutoModelForImageClassification.from_pretrained(args.model, revision=revision)
    check_preprocessing(AutoImageProcessor.from_pretrained(args.model, revision=revision))
    labels = {name.lower(): int(i) for i, name in model.config.id2label.items()}
    if set(labels) != {"normal", "nsfw"}:
        raise SystemExit(f"unexpected labels: {labels}")
    wrapped = Score(model, labels["nsfw"]).eval()

    full = out / "image_fp32.onnx"
    small = out / "image_int8.onnx"
    torch.onnx.export(
        wrapped,
        (torch.zeros(1, 3, 224, 224),),
        str(full),
        input_names=["pixel_values"],
        output_names=["score"],
        opset_version=17,
        dynamo=False,
    )
    # Only matrix products: quantized convolutions are missing on some devices.
    quantize_dynamic(str(full), str(small), weight_type=QuantType.QInt8,
                     op_types_to_quantize=["MatMul", "Gemm"])

    sessions = [onnxruntime.InferenceSession(str(p), providers=["CPUExecutionProvider"])
                for p in (full, small)]
    export_error = quantize_error = 0.0
    count = 0
    for pixels in samples(args.images):
        with torch.no_grad():
            original = wrapped(torch.from_numpy(pixels)).item()
        a, b = (s.run(None, {"pixel_values": pixels})[0].item() for s in sessions)
        export_error = max(export_error, abs(original - a))
        quantize_error = max(quantize_error, abs(a - b))
        count += 1
    if count == 0:
        raise SystemExit("no images found")
    if export_error > 1e-3:
        raise SystemExit(f"the export changed scores by {export_error}")

    data = small.read_bytes()
    manifest = {
        "source": args.model,
        "revision": revision,
        "file": small.name,
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "compared_images": count,
        "images": "given folder" if args.images else "random noise",
        "max_score_change_from_export": export_error,
        "max_score_change_from_quantization": quantize_error,
        "accuracy": "not measured",
    }
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2))
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
