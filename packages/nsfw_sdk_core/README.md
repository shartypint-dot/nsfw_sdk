# nsfw_sdk_core

Rule-based text and prompt moderation for Dart and Flutter. Pure Dart, runs on device,
no telemetry.

```dart
final guard = TextGuard(policy: Policy.strict());
final result = guard.check('some text', languages: ['en', 'hi-Latn']);
print(result.verdict); // allow, review or block
for (final f in result.findings) {
  print('${f.category.name} at ${f.textSpan!.start}..${f.textSpan!.end}');
}
```

## Coverage

Number of terms per category. **No list has been reviewed by a native speaker**, and no
precision or recall has been measured.

| Language | Code | Explicit | Suggestive | Profanity | Harassment | Covered |
|---|---|---|---|---|---|---|
| English | `en` | 227 | 29 | 32 | 38 | yes |
| Chinese | `zh` | 44 | 0 | 195 | 14 | yes |
| Hindi (Devanagari) | `hi` | 0 | 0 | 0 | 0 | **not covered** |
| Spanish | `es` | 15 | 3 | 8 | 20 | yes |
| Arabic | `ar` | 11 | 0 | 0 | 8 | yes |
| French | `fr` | 23 | 0 | 25 | 21 | yes |
| Bengali | `bn` | 0 | 0 | 0 | 0 | **not covered** |
| Portuguese | `pt` | 12 | 0 | 20 | 7 | yes |
| Russian | `ru` | 9 | 0 | 113 | 10 | yes |
| Urdu | `ur` | 0 | 0 | 0 | 0 | **not covered** |
| Roman Urdu | `ur-Latn` | 0 | 0 | 0 | 0 | **not covered** |
| Roman Hindi | `hi-Latn` | 27 | 4 | 41 | 40 | yes |

- English is the only language with combination rules, so `nudityRequest` ("send me a
  naked photo") is detected in English only.
- Selecting a language with no list gives `review` with an error, never `allow`.
- So does text in a script that no selected language covers (for example Bengali or
  Urdu script).
- Latin-script languages cannot be told apart. German, Turkish or Roman Urdu text is
  checked against the selected lists only and can come back `allow`.

## What it undoes

Full-width and styled letters, accents, invisible characters, Cyrillic or Greek
look-alikes inside Latin words, leetspeak (`b@d`, `3`), separated letters (`s.e.x`,
`s e x`) and letters repeated three or more times (`seeex`).

## Limits

- It matches words, not meaning. "The cock crowed" is flagged as profanity, and a
  harmful sentence with no listed word passes.
- Masked letters (`f*ck`), spelling mistakes, word endings not in the list and attached
  Arabic prefixes are not detected.
- Chinese matches character sequences and can match across word boundaries.
- `minorSafety` blocks when a sexual finding and a minor indicator (a child or school
  word, or an age under 18) appear anywhere in the same text. It can over-block, and it
  misses ages written in ways not listed here (for example Chinese numerals).

## Custom lists

```dart
TextGuard(
  blockList: {Category.harassment: ['my term']},
  allowList: ['Frak Street'], // never lowers minorSafety
);
```

## Speed

About 0.7 ms for a 1,000 character English text after a first check that builds the
indexes (measured on a Linux x86-64 cloud machine, not on a phone).
Run `dart run benchmark/benchmark.dart` to measure yours.

## Policy presets

A category triggers `review` or `block` when the score reaches the threshold. Listed
words score 0.9 (suggestive ones 0.75), the English body/action rule 0.7 and your
`blockList` 1.0. These values are **not** calibrated against any dataset.

| Category | strict (review / block) | moderate | permissive |
|---|---|---|---|
| sexualExplicit | 0.3 / 0.6 | 0.5 / 0.8 | 0.7 / 0.9 |
| sexualSuggestive | 0.4 / 0.7 | 0.6 / - | 0.85 / - |
| nudityRequest | 0.3 / 0.6 | 0.5 / 0.8 | 0.7 / 0.9 |
| profanity | 0.4 / 0.8 | 0.7 / - | - / - |
| harassment | 0.3 / 0.6 | 0.5 / 0.85 | 0.75 / 0.95 |
| minorSafety | always block | always block | always block |

## Licenses

MIT. Word lists are adapted from LDNOOBW (CC-BY-4.0): keep the attribution in
`THIRD_PARTY_NOTICES.md` when you redistribute them.
