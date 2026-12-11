#!/usr/bin/env bash
# Fake `orca` for run-tests.sh. Reads fixtures/ and appends every write (item add/set) to $FAKE_LOG.
set -euo pipefail
fx="${FAKE_FIXTURES:?}"
case "$1 $2" in
  "bot chats") cat "$fx/chats.json" ;;
  "agent read") id="${3#orca_session_id:}"; f="$fx/read-$id.json"; [[ -f "$f" ]] && cat "$f" || { echo '{"ok":false}'; exit 1; } ;;
  "bot item")
    case "$3" in
      list) cat "$fx/items.json" ;;
      add) echo "item add ${*:4}" >>"$FAKE_LOG"; echo '{"ok":true,"result":{"item":{"number":900}}}' ;;
      set) echo "item set ${*:4}" >>"$FAKE_LOG"; echo '{"ok":true}' ;;
      *) echo "fake-orca: unsupported $*" >&2; exit 3 ;;
    esac ;;
  *) echo "fake-orca: unsupported $*" >&2; exit 3 ;;
esac
