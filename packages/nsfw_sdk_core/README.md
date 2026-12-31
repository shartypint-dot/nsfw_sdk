![nsfw_sdk_core: on-device text moderation](https://raw.githubusercontent.com/shartypint-dot/nsfw_sdk/main/packages/nsfw_sdk_core/screenshots/banner.png)

# nsfw_sdk_core

Text and prompt moderation for Dart and Flutter that runs **entirely on the device**.
Check chat messages, comments, usernames and AI prompts before they are shown or sent.

- **Private:** no server, no API key, no telemetry. Text never leaves the device.
- **Clear decisions:** `allow`, `review` or `block`, with the category and position.
- **Readable reasons:** a ready-made message in English or Roman Urdu.
- **Sees through common tricks:** reads `s.h.i.t`, `b@d`, look-alike letters and repeats.
- **Yours to tune:** four policy presets, plus your own block and allow lists.
- **Pure Dart:** Android, iOS, macOS, Windows, Linux, web and servers.

## Install

```sh
dart pub add nsfw_sdk_core
```

## Quick start

```dart
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

void main() {
  // Create the guard once and reuse it. It builds its word indexes on first use.
  final guard = TextGuard();

  // Check what the person typed.
  final result = guard.check('Please send me your nudes');

  // Only `allow` should pass. Hold `review` and `block`.
  if (result.verdict != Verdict.allow) {
    print(result.explain()); // A message you can show to the person.
  }
}
```

## How it works

![Text is cleaned, matched and judged by a policy](https://raw.githubusercontent.com/shartypint-dot/nsfw_sdk/main/packages/nsfw_sdk_core/screenshots/how_it_works.png)

## Use it in Flutter

```dart
final _guard = TextGuard();

/// Called when the person taps "Send".
void _send(String message) {
  final result = _guard.check(message);

  if (result.verdict == Verdict.allow) {
    _post(message); // Your own send function.
    return;
  }

  // Tell the person why, without repeating what they wrote.
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(result.explain())),
  );
}
```

## Choose how strict it is

| Preset | Use it for |
|---|---|
| `Policy.permissive()` | Adult audiences; flags only strong matches |
| `Policy.moderate()` | General apps (default) |
| `Policy.strict()` | Audiences that may include children |
| `TextGuard.zeroTolerance()` | Block on the slightest sign |

```dart
// Stricter thresholds with the normal word lists.
final family = TextGuard(policy: Policy.strict());

// Also blocks everyday words about the body, dancing, children and "18+".
final locked = TextGuard.zeroTolerance(
  allowList: ['chest pain'], // Phrases you want to let through.
);
```

Zero tolerance also blocks harmless text such as "breast cancer" or "my kids go to
school". Its extra lists exist for English and Roman Hindi only.

## Add your own words

```dart
final guard = TextGuard(
  blockList: {Category.harassment: ['my term']}, // Always reported.
  allowList: ['Frak Street'], // Never lowers minorSafety.
);
```

## Read the details

```dart
for (final finding in result.findings) {
  print('${finding.category.name}  score ${finding.score}');

  // Where it was found, for highlighting or masking.
  final span = finding.textSpan;
  if (span != null) print('characters ${span.start} to ${span.end}');
}

// Store or send the result. It contains no user text.
final json = result.toJson();
```

## Categories

`sexualExplicit`, `sexualSuggestive`, `nudityRequest`, `profanity`, `harassment`,
`restricted` and `minorSafety`. A `minorSafety` finding always blocks.

## Language coverage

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

- `nudityRequest` ("send me a naked photo") is detected in English only.
- A language with no list, or text in a script that no selected language covers, gives
  `review` with an error, never `allow`.
- Latin-script languages cannot be told apart, so German or Turkish text can come back
  `allow`.

```dart
guard.check('some text', languages: ['en', 'hi-Latn']);
```

## Limits

This package is a first line of defence, not a guarantee.

- It matches words, not meaning. A harmful sentence with no listed word passes.
- Masked letters (`f*ck`) and unlisted spellings or word endings are not detected.
- `minorSafety` can over-block, and misses ages written in unlisted ways.
- Scores and thresholds are not calibrated against a dataset.

For higher-risk apps, add server-side checks, user reporting and human review.

## License

MIT. Word lists are adapted from LDNOOBW (CC-BY-4.0): keep the attribution in
`THIRD_PARTY_NOTICES.md` when you redistribute them.
