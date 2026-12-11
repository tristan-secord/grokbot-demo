#!/usr/bin/env bash
# One-time (and safe to re-run) server setup that apply.mjs does not do, because it is not bot files
# or automations. Ported from the old grokbot/orca/<bot>/remote-install.sh scripts (ENG-45).
# Run ON the Orca server as root, from the repo checkout:
#   sudo bash orca/scripts/server-setup.sh
#
# 1. grokbot-demo checkout for the Developer's workers: clone it if missing, set the repo-local git
#    identity and the gh credential helper, install a pre-push hook that refuses main/master, and
#    register it as an Orca project.
# 2. Orca's own Linear connection, from LINEAR_API_KEY in /etc/orca/secrets.env, if not connected.
# 3. The Reviewer sweep start date: write bin/pending-prs.conf (REVIEW_SINCE) in the Reviewer's
#    folder once, so the sweep never reviews old pull requests. REVIEW_SINCE=<ISO time> overrides.
#
# It never touches bot files (apply.mjs owns them), MEMORY.md, chats or .state/. No secret is printed.
# Order on a new VM (orca/README.md, Bootstrap): create the Director of Engineering by hand, run
# node orca/scripts/apply.mjs, run this, accept the Director's Create bot cards, then run this again
# for the Reviewer's sweep date.
#
# Env: SKIP_REPO=1, SKIP_LINEAR=1, SKIP_REVIEWER=1   skip a step
#      OWNER (default orca), ORCA_PROFILE_DIR (default /var/lib/orca/profile),
#      REPO_DIR (default /var/lib/orca/workspace/grokbot-demo), REVIEW_SINCE
set -euo pipefail

OWNER="${OWNER:-orca}"
PROFILE="${ORCA_PROFILE_DIR:-/var/lib/orca/profile}"
REPO_URL="https://github.com/tristan-secord/grokbot-demo.git"
REPO_DIR="${REPO_DIR:-/var/lib/orca/workspace/grokbot-demo}"
SECRETS=/etc/orca/secrets.env
group="$(id -gn "$OWNER")"

as_owner() { runuser -u "$OWNER" -- env HOME=/var/lib/orca/home "$@"; }
orca() {
  runuser -u "$OWNER" -- env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH="$PROFILE" \
    ORCA_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1 "${ORCA_BIN:-/opt/orca/bin/orca-ide}" "$@"
}

# 1. grokbot-demo checkout, registered as an Orca project (workers make their worktrees from it).
if [[ "${SKIP_REPO:-0}" != 1 ]]; then
  if [[ ! -d "$REPO_DIR/.git" ]]; then
    install -d -o "$OWNER" -g "$group" "$(dirname "$REPO_DIR")"
    as_owner git clone --quiet "$REPO_URL" "$REPO_DIR"
    echo "setup: cloned grokbot-demo into $REPO_DIR"
  fi
  as_owner git -C "$REPO_DIR" config user.name "Orca Developer (orca-poc)"
  as_owner git -C "$REPO_DIR" config user.email "10170100+tristan-secord@users.noreply.github.com"
  # gh reads GH_TOKEN from the Orca service environment at push time; nothing is stored on disk.
  as_owner git -C "$REPO_DIR" config --unset-all credential.https://github.com.helper || true
  as_owner git -C "$REPO_DIR" config --add credential.https://github.com.helper ""
  as_owner git -C "$REPO_DIR" config --add credential.https://github.com.helper "!/usr/local/bin/gh auth git-credential"
  hook="$REPO_DIR/.git/hooks/pre-push"
  cat >"$hook" <<'HOOK'
#!/bin/sh
# Installed by orca/scripts/server-setup.sh: Orca workers never push to main.
while read -r local_ref local_sha remote_ref remote_sha; do
  case "$remote_ref" in
    refs/heads/main|refs/heads/master)
      echo "pre-push: pushing to ${remote_ref#refs/heads/} is not allowed from the Orca server. Push your own branch and open a pull request." >&2
      exit 1 ;;
  esac
done
exit 0
HOOK
  chmod 0755 "$hook"; chown "$OWNER:$group" "$hook"
  if orca repo list --json | jq -e --arg p "$REPO_DIR" '[.. | strings] | index($p) != null' >/dev/null; then
    echo "setup: grokbot-demo already registered in Orca"
  else
    orca repo add --path "$REPO_DIR" --kind git >/dev/null
    echo "setup: registered grokbot-demo in Orca"
  fi
fi

# 2. Orca's own Linear connection (orca linear does not read LINEAR_API_KEY from the environment).
if [[ "${SKIP_LINEAR:-0}" != 1 ]]; then
  if orca linear team list --json 2>/dev/null | jq -e '.ok == true' >/dev/null; then
    echo "setup: Linear already connected in Orca"
  elif [[ -r "$SECRETS" ]] && grep -q '^LINEAR_API_KEY=' "$SECRETS"; then
    # shellcheck disable=SC1090
    ( set -a; . "$SECRETS"; set +a; printf %s "$LINEAR_API_KEY" ) | orca linear connect --json | jq -c '{ok}'
  else
    echo "setup: Linear is not connected and $SECRETS has no LINEAR_API_KEY; connect it in the app (Settings > Integrations > Linear, Host = this server)." >&2
  fi
fi

# 3. Reviewer sweep start date, set once.
if [[ "${SKIP_REVIEWER:-0}" != 1 ]]; then
  home=""
  for dir in "$PROFILE"/bots/*/; do
    [[ -f "$dir/bot.json" ]] || continue
    if [[ "$(jq -r '.name // "" | ascii_downcase' "$dir/bot.json" 2>/dev/null || true)" == reviewer ]]; then home="${dir%/}"; break; fi
  done
  if [[ -z "$home" ]]; then
    echo "setup: no Reviewer bot yet; the Director of Engineering offers its Create bot card (orca/README.md, Bootstrap). Accept it, then run this again." >&2
  else
    conf="$home/bin/pending-prs.conf"
    if [[ -n "${REVIEW_SINCE:-}" || ! -f "$conf" ]]; then
      install -d -o "$OWNER" -g "$group" "$home/bin"
      printf 'REVIEW_SINCE=%q\n' "${REVIEW_SINCE:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}" >"$conf"
      chown "$OWNER:$group" "$conf"
    fi
    echo "setup: Reviewer sweep start date: $(cat "$conf")"
  fi
fi
echo "setup: done"
