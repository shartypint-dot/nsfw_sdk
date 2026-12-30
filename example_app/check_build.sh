#!/bin/bash
# Builds the example for macOS, Android and iOS and writes build_log.txt.
cd "$(dirname "$0")"
log=build_log.txt
: > "$log"

step() {
  name="$1"; shift
  echo "... $name"
  echo "===== $name =====" >> "$log"
  if "$@" >> "$log" 2>&1; then result=PASS; else result=FAIL; fi
  echo "$name: $result" | tee -a "$log"
}

step setup ./setup.sh
step analyze flutter analyze
step macos flutter build macos --debug
step android flutter build apk --debug
step ios flutter build ios --debug --no-codesign
echo
grep -E '^(setup|analyze|macos|android|ios): ' "$log"

# Fail if any step failed.
! grep -qE "^(setup|analyze|macos|android|ios): FAIL$" "$log"
