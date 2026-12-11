#!/usr/bin/env bash
# Shared helpers for watchdog.sh and stop-all-agents.sh. Source this file; do not run it.
# The key comes from MA_API_KEY, or ANTHROPIC_API_KEY. It is never printed and never put on a command line.

shopt -s inherit_errexit

MA_API_BASE="${MA_API_BASE:-https://api.anthropic.com/v1}"
MA_API_VERSION="2026-10-21"
MA_API_BETA="managed-agents-2026-04-01"

ma_require_key() {
  if [[ -z "${MA_API_KEY:-}" && -z "${ANTHROPIC_API_KEY:-}" ]]; then
    echo "error: set MA_API_KEY (or ANTHROPIC_API_KEY) in the environment" >&2
    return 1
  fi
}

# ma_api METHOD PATH [JSON_BODY]. Prints the response body.
# printf is a shell builtin, so the key reaches curl through a file descriptor, not argv.
ma_api() {
  local method="$1" path="$2" body="${3:-}"
  local args=(-sS --fail-with-body -X "$method"
    -H "anthropic-version: $MA_API_VERSION"
    -H "anthropic-beta: $MA_API_BETA")
  if [[ -n "$body" ]]; then
    args+=(-H "content-type: application/json" --data-binary "$body")
  fi
  curl "${args[@]}" -H @<(printf 'x-api-key: %s\n' "${MA_API_KEY:-${ANTHROPIC_API_KEY:-}}") "$MA_API_BASE$path"
}

# ma_list PATH. Prints each item of .data as one compact JSON line. Follows next_page with the page param.
ma_list() {
  local path="$1" sep="?" page="" resp pages=0
  if [[ "$path" == *"?"* ]]; then
    sep="&"
  fi
  while true; do
    if [[ -n "$page" ]]; then
      resp=$(ma_api GET "$path${sep}page=$(jq -rn --arg p "$page" '$p | @uri')")
    else
      resp=$(ma_api GET "$path")
    fi
    jq -c '(.data // [])[]' <<<"$resp"
    page=$(jq -r '.next_page // empty' <<<"$resp")
    pages=$((pages + 1))
    if [[ -z "$page" || $pages -ge 1000 ]]; then
      break
    fi
  done
}

# Session ids go into URL paths, so accept only plain ids.
ma_valid_id() {
  [[ "$1" =~ ^[A-Za-z0-9_-]+$ ]]
}

# jq filter: true when a session is archived.
# shellcheck disable=SC2034
MA_JQ_ARCHIVED='((.archived_at // null) != null) or ((.archived // false) == true) or (.status == "archived")'
