"""Offline checks of the loaders and the whole pipeline on a tiny model.

python3 test_train.py [RUHSOLD clone] [COLDataset clone]
"""
import json, os, sys, tempfile
import contextlib, io
os.environ["CKPT"] = tempfile.mkdtemp()
os.environ["SMOKE"] = "1"
os.environ["OUT"] = os.path.join(tempfile.mkdtemp(), "bundle")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import train as t

# Safety filter.
assert t.example("zorble with a child", "en", "x", sexual=1) is None
assert t.example("zorble aged 12", "en", "x", sexual=1) is None
assert t.example("zorble", "en", "x", sexual=1) is not None
row = {"prompt": "p", "prompt_harm_label": "yes", "metadata": {"language": "Arabic"}}
for code in ("S4", "S3", "S12 S4"):
    assert t.poly_row(dict(row, prompt_safety_categories=code)) is None
assert t.poly_row(dict(row, prompt_safety_categories="S12", response_safety_categories="S4")) is None
x = t.poly_row(dict(row, prompt_safety_categories="S12 S10"))
assert x["y"] == [1.0, -1.0, 1.0] and x["lang"] == "ar" and x["translated"]
y = t.poly_row({"prompt": "q", "prompt_harm_label": "unharmful", "language": "French"})
assert y["y"] == [0.0, -1.0, 0.0] and y["lang"] == "fr"
civil = dict(text="hi", sexual_explicit=0.6, obscene=0.1, insult=0.0, threat=0.9, identity_attack=0.0)
assert t.civil_row(civil)["y"] == [1.0, 0.0, 1.0]
assert t.parse_ruhsold("a\t4\nb\t1\nc\t9\n")[0]["y"] == [-1.0, 1.0, -1.0]

# Real files, counts only.
if len(sys.argv) > 2:
    read = lambda p: open(p, encoding="utf-8-sig").read()
    print("RUHSOLD train/test", len(t.parse_ruhsold(read(sys.argv[1] + "/task_2_train.tsv"))),
          len(t.parse_ruhsold(read(sys.argv[1] + "/task_2_test.tsv"))))
    print("COLD", [len(t.parse_cold(read(f"{sys.argv[2]}/COLDataset/{s}.csv"))) for s in ("train", "dev", "test")])

# Stop in the middle of training, as a disconnect would, then run again.
real_save, calls = t.save_checkpoint, []
def stop_after_three(name, state):
    real_save(name, state)
    calls.append(name)
    if len(calls) == 3:
        raise KeyboardInterrupt
t.save_checkpoint = stop_after_three
try:
    t.main()
    raise AssertionError("was not interrupted")
except KeyboardInterrupt:
    pass
t.save_checkpoint = real_save
log = io.StringIO()
with contextlib.redirect_stdout(log):
    t.main()
assert "continuing from the checkpoint: epoch 0 step 6/8" in log.getvalue(), log.getvalue()
# A damaged newest file falls back to the other one; a finished run skips training.
log = io.StringIO()
with contextlib.redirect_stdout(log):
    t.main()
assert "continuing from the checkpoint: epoch 1 step 0/8" in log.getvalue(), log.getvalue()
assert "loss" not in log.getvalue().split("continuing")[1].split("#")[0]
newest = max(("state_a.pt", "state_b.pt"),
             key=lambda n: os.path.getmtime(os.path.join(t.CKPT, n)))
open(os.path.join(t.CKPT, newest), "wb").write(b"broken")
log = io.StringIO()
with contextlib.redirect_stdout(log):
    t.main()
assert "continuing from the checkpoint: epoch 0 step" in log.getvalue(), log.getvalue()
assert os.path.exists(os.path.join(t.CKPT, "bundle.zip"))
for name in ("model_int8.onnx", "tokenizer.json", "manifest.json", "golden.json", "REPORT.md"):
    assert os.path.getsize(os.path.join(t.OUT, name)) > 0, name
assert json.load(open(os.path.join(t.OUT, "manifest.json")))["labels"] == t.LABELS
print("ALL CHECKS PASSED")
