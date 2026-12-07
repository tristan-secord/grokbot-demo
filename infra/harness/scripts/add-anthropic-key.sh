#!/usr/bin/env bash
# Adds a developer's personal Anthropic API key as a new version of their
# anthropic-key-<person> Secret Manager secret.
#
# The key is read from FILE, or from stdin when FILE is omitted or "-". On a terminal
# the prompt does not echo. The key never goes on a command line: it is passed to
# gcloud on stdin, and this script never prints it.
#
# Usage: scripts/add-anthropic-key.sh PERSON [FILE]
#   e.g. scripts/add-anthropic-key.sh alice              # paste at the hidden prompt
#        scripts/add-anthropic-key.sh alice ~/key.txt
#        pbpaste | scripts/add-anthropic-key.sh alice
# Env:   PROJECT_ID (default spaces-poc-513618)
# Requires: gcloud, signed in as the developer's account from developers.auto.tfvars
#   (secretVersionAdder on their own secret only) or, as a fallback, a project owner.
# Exit codes: 0 added; 1 gcloud failed; 2 bad usage or bad input.

set -euo pipefail

PROJECT_ID="${PROJECT_ID:-spaces-poc-513618}"

usage() {
  echo "usage: $0 PERSON [FILE]   (the key is read from FILE or stdin, never from an argument)" >&2
  exit 2
}

[[ $# -ge 1 && $# -le 2 ]] || usage
person="$1"
source_path="${2:--}"

# Error messages below never echo source_path, in case a key was passed there by mistake.
if [[ "$source_path" == sk-ant-* ]]; then
  echo "error: the second argument looks like a key. Pass the key on stdin or in a file instead." >&2
  echo "       Treat that key as exposed (shell history, process list) and rotate it in the Console." >&2
  exit 2
fi
if [[ ! "$person" =~ ^[a-z0-9]([a-z0-9-]{0,48}[a-z0-9])?$ ]]; then
  echo "error: PERSON must be a slug of lowercase letters, digits and hyphens (as in anthropic_key_people)" >&2
  exit 2
fi
secret="anthropic-key-${person}"

if [[ "$source_path" == "-" ]]; then
  if [[ -t 0 ]]; then
    read -r -s -p "Anthropic API key for ${person} (input hidden): " key
    echo >&2
  else
    key="$(cat)"
  fi
else
  if [[ ! -f "$source_path" || ! -r "$source_path" ]]; then
    echo "error: FILE is not a readable file" >&2
    exit 2
  fi
  key="$(<"$source_path")"
fi

key="${key%$'\r'}"
if [[ -z "$key" ]]; then
  echo "error: no key read" >&2
  exit 2
fi
if [[ "$key" =~ [[:space:]] ]]; then
  echo "error: the key contains whitespace or more than one line" >&2
  exit 2
fi

echo "Adding a version to ${secret} in ${PROJECT_ID}"
if ! version="$(printf '%s' "$key" | gcloud secrets versions add "$secret" \
  --project "$PROJECT_ID" --data-file=- --format='value(name)')"; then
  unset key
  echo "add-anthropic-key: FAIL (gcloud could not add the version; does ${secret} exist and can you add versions to it?)" >&2
  exit 1
fi
unset key
echo "add-anthropic-key: added ${version##*/versions/} to ${secret}"
