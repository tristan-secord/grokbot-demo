#!/usr/bin/env bash
# Runs ON the Orca server, as root (install.sh calls it with sudo). Installs or updates the
# Alerts EM bot's files, makes sure grokbot-demo is checked out and registered as an Orca project
# (workers need it for their worktrees), makes sure Orca's own Linear connection exists, and
# creates the "Pick up next Alerts ticket" schedule DISABLED. Safe to re-run: it never touches
# MEMORY.md, chats, .state/ (dispatch claims), or whether you enabled the schedule.
#
# The bot record itself (name, agent, permission mode) is created in the Orca app first;
# Orca has no headless "create bot", and it will not reuse a folder that already exists.
#
# Usage: sudo bash remote-install.sh <dir holding SOUL.md, skills/, bin/, claude/>
# Env:   SKIP_AUTOMATION=1  do not create/edit the automation   (tests)
#        SKIP_REPO=1        do not clone/register grokbot-demo   (tests)
#        SKIP_LINEAR=1      do not connect Linear                (tests)
#        BOTS_ROOTS         folders to search for bot homes      (tests)
#        OWNER              user that owns the bot files (default orca)
#        ALERTS_TEAM, ALERTS_PROJECTS, ALERTS_LABELS, READY_STATES, MAX_IN_FLIGHT
#                           written to bin/next-ticket.conf when set (else defaults in the script)
set -euo pipefail

src="${1:?usage: remote-install.sh <source dir>}"
BOT_NAME="${BOT_NAME:-Alerts EM}"
AUTOMATION_NAME="Pick up next Alerts ticket"
SCHEDULE="${ALERTS_SCHEDULE:-*/30 * * * *}"
ROOTS="${BOTS_ROOTS:-/var/lib/orca/profile/bots /var/lib/orca/home/.orca/bots}"
OWNER="${OWNER:-orca}"
REPO_URL="https://github.com/tristan-secord/grokbot-demo.git"
REPO_DIR="${REPO_DIR:-/var/lib/orca/workspace/grokbot-demo}"
SECRETS=/etc/orca/secrets.env

[[ -f "$src/SOUL.md" && -d "$src/skills" && -f "$src/bin/next-ticket.sh" && -f "$src/bin/ticket-brief.sh" && -f "$src/claude/settings.json" ]] \
  || { echo "install: $src is missing SOUL.md, skills/, bin/ or claude/settings.json" >&2; exit 1; }

as_owner() { runuser -u "$OWNER" -- env HOME=/var/lib/orca/home "$@"; }
orca() {
  runuser -u "$OWNER" -- env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH=/var/lib/orca/profile \
    ORCA_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1 /opt/orca/bin/orca-ide "$@"
}

# 1. Find the bot's home by the name in its bot.json.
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

# 2. Files. SOUL.md: keep the first original once, then replace.
if [[ -f "$home/SOUL.md" && ! -f "$home/SOUL.md.orig" ]] && ! cmp -s "$src/SOUL.md" "$home/SOUL.md"; then
  cp "$home/SOUL.md" "$home/SOUL.md.orig"
fi
install -m 0644 "$src/SOUL.md" "$home/SOUL.md"
mkdir -p "$home/skills" "$home/bin" "$home/.claude" "$home/.state"
for skill in "$src"/skills/*/; do
  s="$(basename "$skill")"
  rm -rf "${home:?}/skills/$s"
  cp -r "$skill" "$home/skills/$s"
done
install -m 0755 "$src/bin/next-ticket.sh" "$home/bin/next-ticket.sh"
install -m 0755 "$src/bin/ticket-brief.sh" "$home/bin/ticket-brief.sh"
install -m 0644 "$src/claude/settings.json" "$home/.claude/settings.json"
conf_vars=(ALERTS_TEAM ALERTS_PROJECTS ALERTS_LABELS READY_STATES MAX_IN_FLIGHT)
if [[ -n "${ALERTS_TEAM:-}${ALERTS_PROJECTS:-}${ALERTS_LABELS:-}${READY_STATES:-}${MAX_IN_FLIGHT:-}" ]]; then
  : >"$home/bin/next-ticket.conf"
  for v in "${conf_vars[@]}"; do
    [[ -n "${!v:-}" ]] && printf '%s=%q\n' "$v" "${!v}" >>"$home/bin/next-ticket.conf"
  done
  echo "install: wrote bin/next-ticket.conf"
fi
chown -R "$OWNER:$(id -gn "$OWNER")" "$home/SOUL.md" "$home/skills" "$home/bin" "$home/.state" "$home/.claude"
echo "install: files copied"

# 3. grokbot-demo checkout, registered as an Orca project (workers make their worktrees from it).
if [[ "${SKIP_REPO:-0}" != 1 ]]; then
  if [[ ! -d "$REPO_DIR/.git" ]]; then
    install -d -o "$OWNER" -g "$(id -gn "$OWNER")" "$(dirname "$REPO_DIR")"
    as_owner git clone --quiet "$REPO_URL" "$REPO_DIR"
    echo "install: cloned grokbot-demo into $REPO_DIR"
  fi
  # Repo-local git settings, shared by every worktree made from this checkout.
  as_owner git -C "$REPO_DIR" config user.name "Orca worker (orca-poc)"
  as_owner git -C "$REPO_DIR" config user.email "10170100+tristan-secord@users.noreply.github.com"
  # gh reads GH_TOKEN from the Orca service environment at push time; nothing is stored on disk.
  as_owner git -C "$REPO_DIR" config --unset-all credential.https://github.com.helper || true
  as_owner git -C "$REPO_DIR" config --add credential.https://github.com.helper ""
  as_owner git -C "$REPO_DIR" config --add credential.https://github.com.helper "!/usr/local/bin/gh auth git-credential"
  # Guard: refuse any push to main/master from this checkout or its worktrees.
  hook="$REPO_DIR/.git/hooks/pre-push"
  cat >"$hook" <<'HOOK'
#!/bin/sh
# Installed by grokbot/orca/alerts-em/remote-install.sh: Orca workers never push to main.
while read -r local_ref local_sha remote_ref remote_sha; do
  case "$remote_ref" in
    refs/heads/main|refs/heads/master)
      echo "pre-push: pushing to ${remote_ref#refs/heads/} is not allowed from the Orca server. Push your own branch and open a pull request." >&2
      exit 1 ;;
  esac
done
exit 0
HOOK
  chmod 0755 "$hook"; chown "$OWNER:$(id -gn "$OWNER")" "$hook"
  if orca repo list --json | jq -e --arg p "$REPO_DIR" '[.. | strings] | index($p) != null' >/dev/null; then
    echo "install: grokbot-demo already registered in Orca"
  else
    orca repo add --path "$REPO_DIR" --kind git >/dev/null
    echo "install: registered grokbot-demo in Orca"
  fi
  orca repo list
fi

# 4. Orca's own Linear connection (orca linear does not read LINEAR_API_KEY from the environment).
if [[ "${SKIP_LINEAR:-0}" != 1 ]]; then
  if orca linear team list --json 2>/dev/null | jq -e '.ok == true' >/dev/null; then
    echo "install: Linear already connected in Orca"
  elif [[ -r "$SECRETS" ]] && grep -q '^LINEAR_API_KEY=' "$SECRETS"; then
    # shellcheck disable=SC1090
    ( set -a; . "$SECRETS"; set +a; printf %s "$LINEAR_API_KEY" ) | orca linear connect --json | jq -c '{ok}'
  else
    echo "install: Linear is not connected and $SECRETS has no LINEAR_API_KEY; connect it in the app (Settings > Integrations > Linear, Host = this server)." >&2
  fi
fi

[[ "${SKIP_AUTOMATION:-0}" == 1 ]] && { echo "install: SKIP_AUTOMATION=1, not touching automations"; exit 0; }

# 5. The schedule. Created DISABLED; re-running never enables or disables it.
# shellcheck disable=SC2016  # backticks are literal prompt text
prompt='Pick up the next Alerts ticket. Follow your ticket-dispatch skill: tidy up merged work first, then run `bash bin/next-ticket.sh --claim` from your home folder and dispatch the one ticket it prints to a worker. If it prints nothing, reply "No Alerts ticket is ready." One ticket per run. Never merge, approve or push.'
precheck="bash $home/bin/next-ticket.sh"
id="$(orca automations list --json | jq -r --arg n "$AUTOMATION_NAME" '.result.automations[]? | select(.name==$n) | .id' | head -n1)"
if [[ -n "$id" ]]; then
  echo "install: updating automation $id (enabled/disabled state left as it is)"
  orca automations edit "$id" --trigger "$SCHEDULE" --prompt "$prompt" --precheck "$precheck" --precheck-timeout 120 --results-to chat >/dev/null
else
  orca automations create --name "$AUTOMATION_NAME" --bot "$BOT_NAME" --trigger "$SCHEDULE" --disabled \
    --runs-in new --results-to chat --precheck "$precheck" --precheck-timeout 120 --prompt "$prompt" >/dev/null
  id="$(orca automations list --json | jq -r --arg n "$AUTOMATION_NAME" '.result.automations[]? | select(.name==$n) | .id' | head -n1)"
  echo "install: created automation $id (DISABLED; enable it in the bot's panel when you want it)"
fi
orca automations list
