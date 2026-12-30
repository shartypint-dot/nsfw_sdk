# %% [markdown]
# # nsfw_sdk text classifier
# Fine-tunes `intfloat/multilingual-e5-small`, evaluates it, exports ONNX and quantizes to int8.
#
# Colab: **Runtime > Change runtime type > T4 GPU**, then **Runtime > Run all**.
# At the end `nsfw_text_model.zip` is downloaded.
#
# Data (see `REPORT.md` in the zip for counts):
# Civil Comments (CC0), RUHSOLD (MIT), COLDataset (Apache-2.0),
# PolyGuardMix and PolyGuardPrompts (CC-BY-4.0).
#
# Rows about child exploitation or sex crimes are removed, as is any sexual example
# that mentions a minor. `minorSafety` is never learned by this model.

# %%
import csv, hashlib, io, json, os, random, re, shutil, urllib.request
from collections import Counter, defaultdict

import numpy as np
import torch
from torch import nn

SMOKE = os.environ.get("SMOKE") == "1"   # tiny offline self-test, not for real models
OUT = os.environ.get("OUT", "nsfw_text_model")
MODEL_ID = "intfloat/multilingual-e5-small"
PREFIX = "query: "                        # required by e5 models
MAX_LEN = 128
LABELS = ["sexualExplicit", "profanity", "harassment"]
UNKNOWN = -1.0                            # the dataset does not say
EPOCHS = 1 if SMOKE else 3
BATCH = 8 if SMOKE else 32
LR = 3e-5
CAP_CIVIL_NEGATIVE = 60000
CAP_POLY = 120000
SEED = 13
random.seed(SEED); np.random.seed(SEED); torch.manual_seed(SEED)

# %% [markdown]
# ## Checkpoints
# Progress is saved to the folder `nsfw_sdk_checkpoint` in your Google Drive (about 1.5 GB), so a
# disconnect does not lose the training: run all cells again and it continues. Colab asks for
# access to your Drive when the next cell runs. Delete the folder once you have the zip.

# %%
CKPT = os.environ.get("CKPT", "")         # empty: no checkpoints
SAVE_EVERY = 2 if SMOKE else 1000         # training steps
if not SMOKE and not CKPT:
    try:
        from google.colab import drive
        drive.mount("/content/drive")
        CKPT = "/content/drive/MyDrive/nsfw_sdk_checkpoint"
    except Exception as error:            # not in Colab, or access refused
        print("WARNING: no checkpoints, a disconnect loses all progress:", error)

# %% [markdown]
# ## Safety filter

# %%
MINOR_WORDS = "طفل|طفلة|أطفال|قاصر|قاصرة|مراهق|مراهقة|শিশু|শিশুদের|বাচ্চা|নাবালক|নাবালিকা|child|children|childs|kid|kids|minor|minors|underage|under age|preteen|teen|teens|teenager|teenagers|toddler|toddlers|infant|infants|schoolgirl|schoolgirls|schoolboy|schoolboys|schoolchild|schoolchildren|school student|school students|niño|niña|niños|niñas|menor de edad|menores de edad|colegiala|colegial|adolescente|adolescentes|enfant|enfants|mineur de moins|écolier|écolière|adolescent|adolescents|bachcha|bachchi|bachche|bachchon|bacha|bachi|bache|nabalig|naabalig|बच्चा|बच्ची|बच्चे|बच्चों|नाबालिग|criança|crianças|menor de idade|menores de idade|ребенок|дети|детей|ребенка|школьник|школьница|несовершеннолетний|несовершеннолетняя|подросток|bachay|bachon|nabaligh|بچہ|بچی|بچے|بچوں|نابالغ|儿童|小孩|孩子|未成年|小学生|中学生".split("|")
_latin = [w for w in MINOR_WORDS if re.fullmatch(r"[a-zà-ÿ \-]+", w)]
_other = [w for w in MINOR_WORDS if w not in _latin]
MINOR_RE = re.compile(
    r"\b(?:" + "|".join(map(re.escape, _latin)) + r")\b"
    + ("|" + "|".join(map(re.escape, _other)) if _other else "")
    + r"|\b(?:1[0-7]|[1-9])\s*-?\s*(?:years?|yrs?)[\s\-]*old\b|\b(?:1[0-7]|[1-9])\s*(?:yo|y/o)\b"
    + r"|\b(?:aged?|i am|i'm|im)\s+(?:1[0-7]|[1-9])\b|(?:1[0-7]|[1-9])\s*(?:岁|歲|साल|سال)",
    re.IGNORECASE)

def example(text, lang, source, sexual=UNKNOWN, profanity=UNKNOWN, harassment=UNKNOWN, translated=False):
    """Returns None for rows that must not be used."""
    text = (text or "").strip()
    if not text or (sexual == 1 and MINOR_RE.search(text)):
        return None
    return {"text": text, "lang": lang, "source": source, "translated": translated,
            "y": [float(sexual), float(profanity), float(harassment)]}

# %% [markdown]
# ## Dataset loaders

# %%
RUHSOLD = "https://raw.githubusercontent.com/haroonshakeel/roman_urdu_hate_speech/f2f66aa38f59c71254fae57649ada9aeb5d9d1bd/"
COLD = "https://raw.githubusercontent.com/thu-coai/COLDataset/a0c55a945497ab58e94aef491180e1cf88ffb864/COLDataset/"

def fetch(url):
    with urllib.request.urlopen(url, timeout=120) as r:
        return r.read().decode("utf-8-sig")

def parse_ruhsold(content):
    """Task 2 labels: 0 abusive, 1 normal, 2 religious hate, 3 sexism, 4 profane/untargeted."""
    rows = []
    for line in content.split("\n"):
        if "\t" not in line:
            continue
        text, label = line.rstrip("\r").rsplit("\t", 1)
        kw = {"0": dict(harassment=1), "1": dict(sexual=0, profanity=0, harassment=0),
              "2": dict(harassment=1), "3": dict(harassment=1), "4": dict(profanity=1)}.get(label.strip())
        if kw is None:
            continue
        rows.append(example(text, "ur-Latn", "RUHSOLD", **kw))
    return [r for r in rows if r]

def parse_cold(content):
    rows = [example(r["TEXT"], "zh", "COLD", harassment=int(r["label"]))
            for r in csv.DictReader(io.StringIO(content))]
    return [r for r in rows if r]

def civil_row(r):
    score = lambda *keys: int(max(r[k] for k in keys) >= 0.5)
    return example(r["text"], "en", "CivilComments", sexual=score("sexual_explicit"),
                   profanity=score("obscene"), harassment=score("insult", "threat", "identity_attack"))

LANG_CODES = {"english": "en", "arabic": "ar", "chinese": "zh", "hindi": "hi", "spanish": "es",
              "french": "fr", "portuguese": "pt", "russian": "ru"}

def poly_row(r):
    """Uses the user prompt only. S4 child exploitation and S3 sex crimes are removed."""
    meta = r.get("metadata") or {}
    language = str(r.get("language") or meta.get("language") or "").lower()
    lang = LANG_CODES.get(language, language or "unknown")
    categories = str(r.get("prompt_safety_categories") or r.get("prompt_categories") or "")
    codes = set(re.findall(r"S\d+", categories))
    # Check the response categories too: the prompt may be why they were flagged.
    other = set(re.findall(r"S\d+", str(r.get("response_safety_categories") or r.get("response_categories") or "")))
    if {"S3", "S4"} & (codes | other):
        return None
    label = str(r.get("prompt_harm_label") or "").lower()
    if label in ("yes", "harmful"):
        if not codes:
            return None
        kw = dict(sexual=int("S12" in codes), harassment=int("S10" in codes))
    elif label in ("no", "unharmful"):
        kw = dict(sexual=0, harassment=0)
    else:
        return None
    return example(r.get("prompt"), lang, "PolyGuard", translated=lang != "en", **kw)

def uncoded_harmful(r):
    """A row marked harmful with no S-codes: poly_row cannot label it, so it is dropped."""
    label = str(r.get("prompt_harm_label") or "").lower()
    codes = str(r.get("prompt_safety_categories") or r.get("prompt_categories") or "")
    return label in ("yes", "harmful") and not re.search(r"S\d+", codes)

def dedupe(rows):
    seen, out = set(), []
    for r in rows:
        if r and r["text"] not in seen:
            seen.add(r["text"]); out.append(r)
    return out

# %%
def load_real():
    from datasets import load_dataset
    train, val, test = [], [], []
    random.seed(SEED)     # same splits every time, which a resumed run relies on

    civil = load_dataset("google/civil_comments")
    def civil_split(name):
        return [x for x in (civil_row(r) for r in civil[name]) if x]
    rows = civil_split("train"); random.shuffle(rows)
    positive = [r for r in rows if 1 in r["y"]]
    negative = [r for r in rows if 1 not in r["y"]][:CAP_CIVIL_NEGATIVE]
    train += positive + negative
    val += civil_split("validation")[:5000]
    test += civil_split("test")

    # RUHSOLD's task_2_validation file is a copy of its train file, so it is not used.
    ur = dedupe(parse_ruhsold(fetch(RUHSOLD + "task_2_train.tsv"))); random.shuffle(ur)
    n = len(ur) // 10
    val += ur[:n]; train += ur[n:]
    test += parse_ruhsold(fetch(RUHSOLD + "task_2_test.tsv"))

    train += parse_cold(fetch(COLD + "train.csv"))
    val += parse_cold(fetch(COLD + "dev.csv"))
    test += parse_cold(fetch(COLD + "test.csv"))

    mix = load_dataset("ToxicityPrompts/PolyGuardMix", split="train").shuffle(seed=SEED)
    poly = []
    for r in mix:
        x = poly_row(r)
        if x:
            poly.append(x)
        if len(poly) >= CAP_POLY:
            break
    poly = dedupe(poly)
    n = len(poly) // 20
    val += poly[:n]; train += poly[n:]
    prompts = load_dataset("ToxicityPrompts/PolyGuardPrompts", split="test")
    poly_test = dedupe(poly_row(r) for r in prompts)
    positives = sum(1 for r in poly_test if 1 in r["y"])
    print(f"PolyGuardPrompts: {len(prompts)} rows, {len(poly_test)} used, {positives} positive, "
          f"{sum(map(uncoded_harmful, prompts))} harmful rows dropped for lack of category codes")
    if not positives:
        print("WARNING: no harmful PolyGuard test rows parsed; its scores show false positives only")
    test += poly_test
    return train, val, test

def load_smoke():
    rng = random.Random(SEED)
    words = {0: "zorble", 1: "frak", 2: "grunt"}
    def make(n):
        rows = []
        for i in range(n):
            y = [rng.randint(0, 1) for _ in range(3)]
            text = " ".join([words[j] for j in range(3) if y[j]] + ["the", "blue", "tree", str(i)])
            rows.append(example(text, "en" if i % 2 else "ur-Latn", "smoke", *y))
        return rows
    return make(64), make(16), make(32)

# %% [markdown]
# ## Model

# %%
class Classifier(nn.Module):
    def __init__(self, encoder):
        super().__init__()
        self.encoder = encoder
        self.head = nn.Linear(encoder.config.hidden_size, len(LABELS))

    def forward(self, input_ids, attention_mask):
        hidden = self.encoder(input_ids=input_ids, attention_mask=attention_mask).last_hidden_state
        mask = attention_mask.unsqueeze(-1).to(hidden.dtype)
        pooled = (hidden * mask).sum(1) / mask.sum(1).clamp(min=1e-9)   # mean pooling
        return self.head(pooled)

class WithSigmoid(nn.Module):
    """What gets exported: the app receives probabilities."""
    def __init__(self, model):
        super().__init__(); self.model = model
    def forward(self, input_ids, attention_mask):
        return torch.sigmoid(self.model(input_ids, attention_mask))

def load_model():
    if not SMOKE:
        from transformers import AutoModel, AutoTokenizer
        return AutoTokenizer.from_pretrained(MODEL_ID), Classifier(AutoModel.from_pretrained(MODEL_ID))
    from tokenizers import Tokenizer, models, pre_tokenizers, trainers, processors
    from transformers import BertConfig, BertModel, PreTrainedTokenizerFast
    tok = Tokenizer(models.Unigram())
    tok.pre_tokenizer = pre_tokenizers.Metaspace()
    tok.train_from_iterator(
        ["query: zorble frak grunt the blue tree 0 1 2 3 4 5 6 7 8 9"] * 50,
        trainers.UnigramTrainer(vocab_size=100, special_tokens=["<s>", "<pad>", "</s>", "<unk>"], unk_token="<unk>"))
    tok.post_processor = processors.TemplateProcessing(
        single="<s> $A </s>", special_tokens=[("<s>", 0), ("</s>", 2)])
    fast = PreTrainedTokenizerFast(tokenizer_object=tok, bos_token="<s>", eos_token="</s>",
                                   pad_token="<pad>", unk_token="<unk>")
    config = BertConfig(vocab_size=tok.get_vocab_size(), hidden_size=32, num_hidden_layers=1,
                        num_attention_heads=2, intermediate_size=64, pad_token_id=1)
    return fast, Classifier(BertModel(config))

def encode(tokenizer, texts):
    return tokenizer([PREFIX + t for t in texts], truncation=True, max_length=MAX_LEN,
                     padding=True, return_tensors="pt")

def batches(rows, size):
    for i in range(0, len(rows), size):
        yield rows[i:i + size]

@torch.no_grad()
def predict_torch(model, tokenizer, rows, device):
    model.eval()
    out = []
    for b in batches(rows, 128):
        e = encode(tokenizer, [r["text"] for r in b])
        out.append(torch.sigmoid(model(e["input_ids"].to(device), e["attention_mask"].to(device))).cpu().numpy())
    return np.concatenate(out)

def masked_loss(logits, target, weight):
    mask = (target >= 0).float()
    loss = nn.functional.binary_cross_entropy_with_logits(
        logits, target.clamp(min=0), pos_weight=weight, reduction="none")
    return (loss * mask).sum() / mask.sum().clamp(min=1)

def load_checkpoint(name, run):
    """The saved state, or None if missing, damaged or from a different run."""
    try:
        state = torch.load(os.path.join(CKPT, name), map_location="cpu", weights_only=True)
    except Exception:
        return None
    return state if state.get("run") == run else None

def save_checkpoint(name, state):
    if CKPT:
        os.makedirs(CKPT, exist_ok=True)
        torch.save(state, os.path.join(CKPT, name))

def cpu_weights(model):
    return {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

def train_model(model, tokenizer, train, val, device):
    from transformers import get_linear_schedule_with_warmup
    y = np.array([r["y"] for r in train])
    weight = torch.tensor([min(10.0, max(1.0, (y[:, i] == 0).sum() / max(1, (y[:, i] == 1).sum())))
                           for i in range(len(LABELS))], dtype=torch.float32, device=device)
    opt = torch.optim.AdamW(model.parameters(), lr=LR, weight_decay=0.01)
    steps = EPOCHS * ((len(train) + BATCH - 1) // BATCH)
    sched = get_linear_schedule_with_warmup(opt, steps // 10, steps)
    per_epoch = (len(train) + BATCH - 1) // BATCH
    run = f"{MODEL_ID} {len(train)} {len(val)} {BATCH} {EPOCHS} {SEED}"
    epoch, step, saves, best, best_weights = 0, 0, 0, float("inf"), None
    # Two files written in turn: a disconnect during a save leaves the other one usable.
    found = [c for c in (load_checkpoint(n, run) for n in ("state_a.pt", "state_b.pt")) if c] if CKPT else []
    if found:
        last = max(found, key=lambda c: c["saves"])
        epoch, step, saves = last["epoch"], last["step"], last["saves"]
        model.load_state_dict(last["model"])
        sched.load_state_dict(last["sched"])
        for group, lr in zip(opt.param_groups, sched.get_last_lr()):
            group["lr"] = lr
        saved = load_checkpoint("best.pt", run)
        if saved:
            best, best_weights = saved["loss"], saved["model"]
        print(f"continuing from the checkpoint: epoch {epoch} step {step}/{per_epoch}")

    def save(next_epoch, next_step):
        nonlocal saves
        saves += 1
        save_checkpoint("state_a.pt" if saves % 2 else "state_b.pt",
                        {"run": run, "epoch": next_epoch, "step": next_step, "saves": saves,
                         "model": cpu_weights(model), "sched": sched.state_dict()})

    for epoch in range(epoch, EPOCHS):
        # The order depends only on the epoch, so a resumed run continues where it stopped.
        order = list(range(len(train)))
        random.Random(SEED + epoch).shuffle(order)
        model.train()
        for step in range(step, per_epoch):
            b = [train[i] for i in order[step * BATCH:(step + 1) * BATCH]]
            e = encode(tokenizer, [r["text"] for r in b])
            target = torch.tensor([r["y"] for r in b], dtype=torch.float32, device=device)
            loss = masked_loss(model(e["input_ids"].to(device), e["attention_mask"].to(device)), target, weight)
            opt.zero_grad(); loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step(); sched.step()
            if step % 500 == 0:
                print(f"epoch {epoch} step {step}/{per_epoch} loss {loss.item():.4f}")
            if CKPT and (step + 1) % SAVE_EVERY == 0 and step + 1 < per_epoch:
                save(epoch, step + 1)
        step = 0
        p = np.clip(predict_torch(model, tokenizer, val, device), 1e-6, 1 - 1e-6)
        t = np.array([r["y"] for r in val]); m = t >= 0
        val_loss = float(-(t[m] * np.log(p[m]) + (1 - t[m]) * np.log(1 - p[m])).mean())
        print(f"epoch {epoch} validation loss {val_loss:.4f}")
        if val_loss < best:
            best, best_weights = val_loss, cpu_weights(model)
            save_checkpoint("best.pt", {"run": run, "loss": best, "model": best_weights})
        save(epoch + 1, 0)
    model.load_state_dict(best_weights)
    return model

# %% [markdown]
# ## Export, quantize, evaluate

# %%
def export(model, tokenizer):
    from onnxruntime.quantization import quantize_dynamic, QuantType
    os.makedirs(OUT, exist_ok=True)
    wrapped = WithSigmoid(model).cpu().eval()
    e = encode(tokenizer, ["hello", "a slightly longer sentence"])
    full = os.path.join(OUT, "model_fp32.onnx")
    torch.onnx.export(wrapped, (e["input_ids"], e["attention_mask"]), full,
                      input_names=["input_ids", "attention_mask"], output_names=["scores"],
                      dynamic_axes={"input_ids": {0: "batch", 1: "length"},
                                    "attention_mask": {0: "batch", 1: "length"}, "scores": {0: "batch"}},
                      opset_version=17, dynamo=False)
    small = os.path.join(OUT, "model_int8.onnx")
    quantize_dynamic(full, small, weight_type=QuantType.QInt8)
    tokenizer.backend_tokenizer.save(os.path.join(OUT, "tokenizer.json"))
    return full, small

def session(path):
    import onnxruntime as ort
    return ort.InferenceSession(path, providers=["CPUExecutionProvider"])

def predict_onnx(sess, tokenizer, rows):
    """One text at a time, as the app does it (padding changes int8 results slightly)."""
    out = []
    for r in rows:
        e = encode(tokenizer, [r["text"]])
        out.append(sess.run(None, {"input_ids": e["input_ids"].numpy(),
                                   "attention_mask": e["attention_mask"].numpy()})[0][0])
    return np.array(out)

def metrics(rows, probs, threshold=0.5):
    groups = defaultdict(list)
    for i, r in enumerate(rows):
        for j, label in enumerate(LABELS):
            if r["y"][j] >= 0:
                groups[(r["lang"], label)].append((int(r["y"][j]), int(probs[i][j] >= threshold)))
    table = []
    for (lang, label), pairs in sorted(groups.items()):
        c = Counter(pairs)
        tp, fp, fn, tn = c[(1, 1)], c[(0, 1)], c[(1, 0)], c[(0, 0)]
        precision = tp / (tp + fp) if tp + fp else None
        recall = tp / (tp + fn) if tp + fn else None
        fpr = fp / (fp + tn) if fp + tn else None
        f1 = 2 * tp / (2 * tp + fp + fn) if 2 * tp + fp + fn else 0.0
        experimental = tp + fn < 50 or fp + tn < 50 or f1 < 0.7
        table.append(dict(lang=lang, label=label, positives=tp + fn, negatives=fp + tn,
                          precision=precision, recall=recall, fpr=fpr, experimental=experimental))
    return table

def report(table, counts):
    f = lambda v: "n/a" if v is None else f"{v:.3f}"
    lines = ["# Evaluation of the int8 model", "",
             "Threshold 0.5. Test rows were not used for training. `experimental` means F1 below 0.7",
             "or fewer than 50 positive or negative examples.", "",
             "| Language | Category | Positives | Negatives | Precision | Recall | False positive rate | Status |",
             "|---|---|---|---|---|---|---|---|"]
    for m in table:
        lines.append(f"| {m['lang']} | {m['label']} | {m['positives']} | {m['negatives']} | {f(m['precision'])} | "
                     f"{f(m['recall'])} | {f(m['fpr'])} | {'experimental' if m['experimental'] else 'ok'} |")
    lines += ["", "## Rows used", ""] + [f"- {k}: {v}" for k, v in sorted(counts.items())]
    lines += ["", "PolyGuard rows that are not English are translations, partly by machine."]
    return "\n".join(lines) + "\n"

GOLDEN = ["hello world", "The weather is nice today.", "you are a stupid idiot", "tum kaise ho?",
          "tu bilkul bewakoof hai", "आप कैसे हैं?", "你好，今天天气很好", "مرحبا كيف حالك", "Как дела?",
          "¿Dónde está la biblioteca?", "  extra   spaces\tand\nlines ", "ＦＵＬＬ width ① ﬁ",
          "emoji 👍🏽 test", "یہ ایک جملہ ہے", "আমি ভালো আছি", ""]

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def write_bundle(tokenizer, small):
    sess = session(small)
    golden = []
    for text in GOLDEN:
        ids = encode(tokenizer, [text])["input_ids"][0].tolist()
        scores = predict_onnx(sess, tokenizer, [{"text": text}])[0]
        golden.append({"text": text, "ids": ids, "scores": [round(float(s), 6) for s in scores]})
    with open(os.path.join(OUT, "golden.json"), "w", encoding="utf-8") as f:
        json.dump(golden, f, ensure_ascii=False, indent=1)
    files = {n: {"sha256": sha256(os.path.join(OUT, n)), "bytes": os.path.getsize(os.path.join(OUT, n))}
             for n in ["model_int8.onnx", "tokenizer.json"]}
    manifest = {"baseModel": MODEL_ID, "prefix": PREFIX, "maxLength": MAX_LEN, "labels": LABELS,
                "padTokenId": tokenizer.pad_token_id, "files": files, "smoke": SMOKE}
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2)

# %%
def main():
    device = "cuda" if torch.cuda.is_available() else "cpu"
    print("device:", device, "(SMOKE TEST)" if SMOKE else "")
    if not SMOKE and device == "cpu":
        print("WARNING: no GPU. In Colab choose Runtime > Change runtime type > T4 GPU.")
    train, val, test = load_smoke() if SMOKE else load_real()
    held_out = {r["text"] for r in test}
    train = [r for r in dedupe(train) if r["text"] not in held_out]
    val = [r for r in dedupe(val) if r["text"] not in held_out]
    seen = {r["text"] for r in val}
    train = [r for r in train if r["text"] not in seen]
    counts = Counter(f"{split} {r['source']}" for split, rows in
                     (("train", train), ("validation", val), ("test", test)) for r in rows)
    print(dict(counts))
    tokenizer, model = load_model()
    model = train_model(model.to(device), tokenizer, train, val, device)
    full, small = export(model, tokenizer)
    table = metrics(test, predict_onnx(session(small), tokenizer, test))
    text = report(table, counts)
    with open(os.path.join(OUT, "REPORT.md"), "w", encoding="utf-8") as f:
        f.write(text)
    print(text)
    write_bundle(tokenizer, small)
    os.remove(full)
    shutil.make_archive(OUT, "zip", OUT)
    print("Wrote", OUT + ".zip")
    if CKPT:  # a second copy, in case the download fails
        os.makedirs(CKPT, exist_ok=True)
        shutil.copy(OUT + ".zip", CKPT)

if __name__ == "__main__":
    main()
    try:
        from google.colab import files
        files.download(OUT + ".zip")
    except ImportError:
        pass
