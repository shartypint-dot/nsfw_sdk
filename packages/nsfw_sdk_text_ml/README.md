# nsfw_sdk_text_ml

Work in progress, not published. It combines the `nsfw_sdk_core` rules with a classifier.

**There is no trained model and no ONNX runner yet.** You can plug in your own `TextModel`.

| Part | State |
|---|---|
| Rules + model combination, fallback to rules | done |
| Model download with SHA-256 check (not on web) | done |
| Training notebook (`tools/text_model/`) | done, not yet run on real data |
| Tokenizer and ONNX Runtime adapter for Flutter | waits for the trained model |
| Accuracy, size and speed numbers | not measured |

```dart
final guard = HybridTextGuard(model: myModel);
final result = await guard.check(text);
```

Without a working model the verdict is at least `review` and `result.error` says why.
