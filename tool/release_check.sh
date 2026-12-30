#!/bin/bash
# Analyze, tests, publish dry runs and example builds. Publishes nothing.
# Writes release_log.txt in the project folder.
cd "$(dirname "$0")/.."
root="$PWD"
log="$root/release_log.txt"
: > "$log"

step() {
  name="$1"; shift
  echo "... $name"
  echo "===== $name =====" >> "$log"
  if "$@" >> "$log" 2>&1; then result=PASS; else result=FAIL; fi
  echo "$name: $result" | tee -a "$log"
}

pure="nsfw_sdk_core nsfw_sdk_text_ml nsfw_sdk_image nsfw_sdk_video nsfw_sdk_audio nsfw_sdk"
native="nsfw_sdk_text_onnx nsfw_sdk_image_onnx nsfw_sdk_video_flutter nsfw_sdk_audio_flutter"

step "pub get" flutter pub get
step "analyze" dart analyze
for p in $pure; do
  step "test $p" bash -c "cd packages/$p && dart test"
done
for p in $native; do
  step "test $p" bash -c "cd packages/$p && flutter pub get && flutter analyze && flutter test"
done

# Dry runs use a copy without "publish_to: none"; the real files stay as they are.
copy="$(mktemp -d)"
cp -R pubspec.yaml analysis_options.yaml packages "$copy"
find "$copy" -name pubspec.yaml -exec sed -i '' '/^publish_to: none/d' {} \; 2>/dev/null ||
  find "$copy" -name pubspec.yaml -exec sed -i '/^publish_to: none/d' {} \;
(cd "$copy" && flutter pub get) >> "$log" 2>&1
for p in $pure $native; do
  step "dry run $p" bash -c "cd '$copy/packages/$p' && flutter pub publish --dry-run --ignore-warnings"
done

step "example builds" example_app/check_build.sh
cat example_app/build_log.txt >> "$log"

echo
grep -E '^(pub get|analyze|test |dry run |example builds|setup|macos|android|ios).*: (PASS|FAIL)$' "$log"
