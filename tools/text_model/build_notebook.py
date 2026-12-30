"""Builds train_text_classifier.ipynb from train.py: python3 build_notebook.py"""
import json, pathlib, re

here = pathlib.Path(__file__).parent
cells = [{"cell_type": "code", "execution_count": None, "metadata": {}, "outputs": [],
          "source": "!pip install -q -U transformers datasets onnx onnxruntime"}]
for block in re.split(r"^# %%", (here / "train.py").read_text(encoding="utf-8"), flags=re.M)[1:]:
    head, _, body = block.partition("\n")
    if "[markdown]" in head:
        text = "\n".join(line[2:] if line.startswith("# ") else line.lstrip("#") for line in body.strip().split("\n"))
        cells.append({"cell_type": "markdown", "metadata": {}, "source": text})
    else:
        cells.append({"cell_type": "code", "execution_count": None, "metadata": {}, "outputs": [],
                      "source": body.strip("\n")})
notebook = {"cells": cells, "nbformat": 4, "nbformat_minor": 5,
            "metadata": {"accelerator": "GPU", "kernelspec": {"name": "python3", "display_name": "Python 3"}}}
for i, cell in enumerate(cells):
    cell["id"] = f"cell{i}"
(here / "train_text_classifier.ipynb").write_text(json.dumps(notebook, ensure_ascii=False, indent=1), encoding="utf-8")
print(len(cells), "cells")
