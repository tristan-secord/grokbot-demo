#!/usr/bin/env bash
# Runs ON the Orca server, as root (install.sh calls it with sudo). Installs or updates the
# Developer bot's files, makes sure grokbot-demo is checked out and registered as an Orca project
# (the Developer's workers make their worktrees from it), and makes sure Orca's own Linear
# connection exists (read-only use by the Developer). It creates no automation: the Developer is
# woken by handoffs from the Alerts EM. Safe to re-run: it never touches MEMORY.md or chats.
#
# The bot record itself (name, agent, permission mode) is created in the Orca app first;
# Orca has no headless "create bot", and it will not reuse a folder that already exists.
#
# Usage: sudo bash remote-install.sh <dir holding SOUL.md, skills/, bin/, claude/>
# Env:   SKIP_REPO=1        do not clone/register grokbot-demo   (tests)
#        SKIP_LINEAR=1      do not connect Linear                (tests)
#        BOTS_ROOTS         folders to search for bot homes      (tests)
#        OWNER              user that owns the bot files (default orca)
set -euo pipefail

src="${1:?usage: remote-install.sh <source dir>}"
BOT_NAME="${BOT_NAME:-Developer}"
ROOTS="${BOTS_ROOTS:-/var/lib/orca/profile/bots /var/lib/orca/home/.orca/bots}"
OWNER="${OWNER:-orca}"
REPO_URL="https://github.com/tristan-secord/grokbot-demo.git"
REPO_DIR="${REPO_DIR:-/var/lib/orca/workspace/grokbot-demo}"
SECRETS=/etc/orca/secrets.env

[[ -f "$src/SOUL.md" && -d "$src/skills" && -f "$src/bin/worker-spec.sh" && -f "$src/claude/settings.json" ]] \
  || { echo "install: $src is missing SOUL.md, skills/, bin/worker-spec.sh or claude/settings.json" >&2; exit 1; }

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
mkdir -p "$home/skills" "$home/bin" "$home/.claude"
for skill in "$src"/skills/*/; do
  s="$(basename "$skill")"
  rm -rf "${home:?}/skills/$s"
  cp -r "$skill" "$home/skills/$s"
done
install -m 0755 "$src/bin/worker-spec.sh" "$home/bin/worker-spec.sh"
install -m 0644 "$src/claude/settings.json" "$home/.claude/settings.json"
chown -R "$OWNER:$(id -gn "$OWNER")" "$home/SOUL.md" "$home/skills" "$home/bin" "$home/.claude"
echo "install: files copied"

# 3. grokbot-demo checkout, registered as an Orca project (workers make their worktrees from it).
if [[ "${SKIP_REPO:-0}" != 1 ]]; then
  if [[ ! -d "$REPO_DIR/.git" ]]; then
    install -d -o "$OWNER" -g "$(id -gn "$OWNER")" "$(dirname "$REPO_DIR")"
    as_owner git clone --quiet "$REPO_URL" "$REPO_DIR"
    echo "install: cloned grokbot-demo into $REPO_DIR"
  fi
  # Repo-local git settings, shared by every worktree made from this checkout.
  as_owner git -C "$REPO_DIR" config user.name "Orca Developer (orca-poc)"
  as_owner git -C "$REPO_DIR" config user.email "10170100+tristan-secord@users.noreply.github.com"
  # gh reads GH_TOKEN from the Orca service environment at push time; nothing is stored on disk.
  as_owner git -C "$REPO_DIR" config --unset-all credential.https://github.com.helper || true
  as_owner git -C "$REPO_DIR" config --add credential.https://github.com.helper ""
  as_owner git -C "$REPO_DIR" config --add credential.https://github.com.helper "!/usr/local/bin/gh auth git-credential"
  # Guard: refuse any push to main/master from this checkout or its worktrees.
  hook="$REPO_DIR/.git/hooks/pre-push"
  cat >"$hook" <<'HOOK'
#!/bin/sh
# Installed by grokbot/orca/developer/remote-install.sh: Orca workers never push to main.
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
echo "install: done. The Developer has no schedule; it wakes on handoffs from the Alerts EM."
