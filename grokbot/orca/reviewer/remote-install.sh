#!/usr/bin/env bash
# Runs ON the Orca server, as root (install.sh calls it with sudo). Copies this folder's
# SOUL.md, skills and bin/ into the Reviewer bot's home, then creates or updates the
# "Review new PRs (sweep)" automation. Safe to re-run: it never touches MEMORY.md, the
# bot's chats, or the claim locks, and it edits the automation in place if it exists.
#
# The bot record itself (name, agent, permission mode) is created in the Orca app first;
# Orca has no headless "create bot", and it will not reuse a folder that already exists.
#
# Usage: sudo bash remote-install.sh <dir holding SOUL.md, skills/, bin/>
# Env:   REVIEW_SINCE      ISO time; PRs opened before it are never swept (default: now,
#                          kept from the first install unless you set it)
#        SKIP_AUTOMATION=1 copy files only (used for tests)
#        BOTS_ROOTS        folders to search for bot homes (tests only)
set -euo pipefail

src="${1:?usage: remote-install.sh <source dir>}"
BOT_NAME="${BOT_NAME:-Reviewer}"
AUTOMATION_NAME="Review new PRs (sweep)"
SCHEDULE='*/15 * * * *'
ROOTS="${BOTS_ROOTS:-/var/lib/orca/profile/bots /var/lib/orca/home/.orca/bots}"
OWNER=orca

[[ -f "$src/SOUL.md" && -d "$src/skills" && -f "$src/bin/pending-prs.sh" && -f "$src/claude/settings.json" ]] || { echo "install: $src is missing SOUL.md, skills/ or bin/pending-prs.sh" >&2; exit 1; }

orca() {
  runuser -u "$OWNER" -- env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH=/var/lib/orca/profile \
    ORCA_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1 /opt/orca/bin/orca-ide "$@"
}

# Find the bot's home by the name in its bot.json.
home=""
for root in $ROOTS; do
  [[ -d "$root" ]] || continue
  for dir in "$root"/*/; do
    [[ -f "$dir/bot.json" ]] || continue
    name="$(jq -r '.name // ""' "$dir/bot.json" 2>/dev/null || true)"
    if [[ "${name,,}" == "${BOT_NAME,,}" ]]; then home="${dir%/}"; break 2; fi
  done
done
if [[ -z "$home" ]]; then
  echo "install: no bot named '$BOT_NAME' found. Create it in the Orca app first (see README step 1)." >&2
  exit 1
fi
echo "install: bot home is $home"

# SOUL.md: keep the first original once, then replace.
if [[ -f "$home/SOUL.md" && ! -f "$home/SOUL.md.orig" ]] && ! cmp -s "$src/SOUL.md" "$home/SOUL.md"; then
  cp "$home/SOUL.md" "$home/SOUL.md.orig"
fi
install -m 0644 "$src/SOUL.md" "$home/SOUL.md"

# Skills: replace the ones this folder owns.
mkdir -p "$home/skills" "$home/bin"
for skill in "$src"/skills/*/; do
  s="$(basename "$skill")"
  rm -rf "${home:?}/skills/$s"
  cp -r "$skill" "$home/skills/$s"
done
install -m 0755 "$src/bin/pending-prs.sh" "$home/bin/pending-prs.sh"
# Claude Code project settings: deny rules for merge/approve/push (defence in depth).
mkdir -p "$home/.claude"
install -m 0644 "$src/claude/settings.json" "$home/.claude/settings.json"

# Sweep start date: set once, so old PRs are never swept by surprise.
conf="$home/bin/pending-prs.conf"
if [[ -n "${REVIEW_SINCE:-}" || ! -f "$conf" ]]; then
  since="${REVIEW_SINCE:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  printf 'REVIEW_SINCE=%q\n' "$since" >"$conf"
fi
mkdir -p "$home/.state"
chown -R "$OWNER:$(id -gn "$OWNER")" "$home/SOUL.md" "$home/skills" "$home/bin" "$home/.state" "$home/.claude"
echo "install: files copied; sweep start date: $(grep -o "[0-9T:Z-]*" "$conf" | tail -1)"

[[ "${SKIP_AUTOMATION:-0}" == 1 ]] && { echo "install: SKIP_AUTOMATION=1, not touching automations"; exit 0; }

# shellcheck disable=SC2016  # backticks are literal prompt text
prompt='Run the review sweep. Follow your review-sweep skill: run `bash bin/pending-prs.sh --claim` from your home folder, review the one pull request it prints with review-loop, and stop. If it prints nothing, reply "Nothing to review." Never merge, approve or push.'
precheck="bash $home/bin/pending-prs.sh"

id="$(orca automations list --json | jq -r --arg n "$AUTOMATION_NAME" '.result.automations[]? | select(.name==$n) | .id' | head -n1)"
if [[ -n "$id" ]]; then
  echo "install: updating automation $id"
  orca automations edit "$id" --trigger "$SCHEDULE" --prompt "$prompt" --precheck "$precheck" --precheck-timeout 90 --results-to chat >/dev/null
else
  orca automations create --name "$AUTOMATION_NAME" --bot "$BOT_NAME" --trigger "$SCHEDULE" \
    --runs-in new --results-to chat --precheck "$precheck" --precheck-timeout 90 --prompt "$prompt" >/dev/null
  id="$(orca automations list --json | jq -r --arg n "$AUTOMATION_NAME" '.result.automations[]? | select(.name==$n) | .id' | head -n1)"
  echo "install: created automation $id"
fi
orca automations list
