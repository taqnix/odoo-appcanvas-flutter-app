#!/bin/sh
# Runs an integration test on a simulator and saves a screenshot for every E2E-SHOT marker it prints.
#   tool/e2e/capture.sh <simulator-udid> <output-dir> [test-file] [extra flutter test args, e.g. --dart-define=SITE_URL=…]
# The app talks to the Odoo dev site at SITE_URL (default http://localhost:8071; the iOS simulator reaches the Mac at localhost).
# Check it first: curl http://localhost:8071/appcanvas/v1/bootstrap. Never run this against a real store (the walks place test orders).
set -u
DEV="$1"
OUT="$2"
TEST="${3:-integration_test/sim_e2e_test.dart}"
[ $# -ge 3 ] && shift 3 || shift $#
mkdir -p "$OUT"
flutter test "$TEST" -d "$DEV" "$@" 2>&1 | while IFS= read -r line; do
  printf '%s\n' "$line"
  case "$line" in
    *E2E-SHOT:*)
      name="${line##*E2E-SHOT:}"
      xcrun simctl io "$DEV" screenshot "$OUT/$name.png" >/dev/null 2>&1
      ;;
    *E2E-APPEARANCE:*)
      # the app follows the phone (features.darkMode=system): the test asks for dark/light
      mode="${line##*E2E-APPEARANCE:}"
      xcrun simctl ui "$DEV" appearance "$mode" >/dev/null 2>&1
      ;;
  esac
done
