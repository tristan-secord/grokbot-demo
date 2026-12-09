#!/usr/bin/env bash
# Fake `orca` for test/run-tests.sh: answers `linear list` and `linear issue` from test/fixtures.
set -euo pipefail
fx="${FAKE_FIXTURES:?}"
case "$1 $2" in
  "linear list") cat "$fx/list.json" ;;
  "linear issue") f="$fx/issue-$3.json"; [[ -f "$f" ]] && cat "$f" || { echo '{"ok":false}'; exit 1; } ;;
  *) echo "fake-orca: unsupported $*" >&2; exit 3 ;;
esac
