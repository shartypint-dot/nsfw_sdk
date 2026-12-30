# Tools

| File | Purpose |
|---|---|
| `import_ldnoobw.py` | seeds the word lists |
| `gen_fold_table.py` | builds the Unicode folding table |
| `text_model/train_text_classifier.ipynb` | open in Google Colab to train the text model |
| `text_model/train.py` | source of the notebook; after editing run `python3 build_notebook.py` |
| `text_model/test_train.py` | offline self-test on a tiny model |

## Running the training

1. Open <https://colab.research.google.com>, **File > Upload notebook**, pick
   `train_text_classifier.ipynb`.
2. **Runtime > Change runtime type > T4 GPU**.
3. **Runtime > Run all**, keep the tab open. Allow access to Google Drive when asked: checkpoints
   go to `nsfw_sdk_checkpoint` there. After a disconnect, **Run all** again and training continues.
4. Put the downloaded `nsfw_text_model.zip` in the project folder.

The list of minor words is copied into `train.py`; update it there if the word lists change.

## Training data

| Dataset | License |
|---|---|
| [Civil Comments](https://huggingface.co/datasets/google/civil_comments) | CC0-1.0 |
| [RUHSOLD](https://github.com/haroonshakeel/roman_urdu_hate_speech) | MIT |
| [COLDataset](https://github.com/thu-coai/COLDataset) | Apache-2.0 |
| [PolyGuardMix](https://huggingface.co/datasets/ToxicityPrompts/PolyGuardMix) | CC-BY-4.0 |
| [PolyGuardPrompts](https://huggingface.co/datasets/ToxicityPrompts/PolyGuardPrompts) (test only) | CC-BY-4.0 |

Base model: [multilingual-e5-small](https://huggingface.co/intfloat/multilingual-e5-small), MIT.
A released model must credit these.
