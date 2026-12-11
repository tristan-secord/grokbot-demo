#!/usr/bin/env bash
# Fake `orca` for run-tests.sh: `bot list --json` answers from $FAKE_BOTS (one bot name per line).
set -euo pipefail
case "$1 $2" in
  "bot list")
    [[ -n "${FAKE_ORCA_FAIL:-}" ]] && { echo "fake-orca: down" >&2; exit 1; }
    jq -Rn '{ok: true, result: {bots: [inputs | select(length > 0) | {name: .}]}}' <"${FAKE_BOTS:?}" ;;
  *) echo "fake-orca: unsupported $*" >&2; exit 3 ;;
esac
