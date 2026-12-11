#!/usr/bin/env bash
# Offline tests for every bot's tool settings (ENG-67): no web tools except the Researcher's WebSearch,
# no claude.ai connectors, no credential files, no other bot's home, and the commands each bot's job needs.
# Checks every folder under orca/bots, so a new bot without settings or web denies fails here.
# No model or network calls.
#   bash orca/tests/least-privilege/run-tests.sh
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; bots="$t/../../bots"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }

deny_has() { jq -e --arg r "$2" '.permissions.deny // [] | index($r)' "$1" >/dev/null; }
# True when a deny rule blocks this Bash command: the whole Bash tool, an exact rule, a `prefix:*` rule
# or a glob rule where `*` matches any text (Claude Code 2.1 matches `*` anywhere in a Bash rule).
bash_denied() {
  jq -e --arg c "$2" '.permissions.deny // [] | any(. as $r | $r == "Bash" or $r == "Bash(\($c))"
    or (($r | test("^Bash\\(.*:\\*\\)$")) and ($c | startswith($r[5:-3])))
    or (($r | test("^Bash\\(.*\\*.*\\)$")) and ($r | test(":\\*\\)$") | not)
        and ($c | test("^" + ($r[5:-1] | gsub("(?<x>[.+?^${}()|\\[\\]\\\\])"; "\\\(.x)") | gsub("\\*"; ".*")) + "$"))))' "$1" >/dev/null
}

# Credential and key files no bot reads with its file tools (the CLIs that need them read them themselves).
secret_paths=(
  "//var/lib/orca/home/.claude/.credentials.json" "//var/lib/orca/home/.claude.json"
  "//var/lib/orca/home/.config/gh/**" "//var/lib/orca/home/.config/gcloud/**" "//var/lib/orca/home/.orca/**" "//etc/orca/**"
  "//var/lib/orca/profile/agent-session-authority.key" "//var/lib/orca/profile/orca-e2ee-keypair.json"
  "//var/lib/orca/profile/orca-secret-protection.json"
)
folders=()
for dir in "$bots"/*/; do folders+=("$(jq -r .serverFolder "$dir/definition.json")"); done

for dir in "$bots"/*/; do
  bot="$(basename "$dir")"; s="$dir/.claude/settings.json"
  if ! [[ -f "$s" ]] || ! jq -e . "$s" >/dev/null 2>&1; then bad "$bot: .claude/settings.json missing or invalid"; continue; fi

  # Web tools: denied everywhere, except that the Researcher keeps WebSearch (ENG-66).
  deny_has "$s" WebFetch && ok "$bot: denies WebFetch" || bad "$bot: does not deny WebFetch"
  if [[ $bot == researcher ]]; then
    deny_has "$s" WebSearch && bad "researcher: denies WebSearch, its only tool" || ok "researcher: keeps WebSearch"
  else
    deny_has "$s" WebSearch && ok "$bot: denies WebSearch" || bad "$bot: does not deny WebSearch"
    jq -e '.permissions.allow // [] | any(startswith("WebSearch") or startswith("WebFetch")) | not' "$s" >/dev/null \
      && ok "$bot: allows no web tool" || bad "$bot: allow list has a web tool"
  fi

  # Bots with a shell: everything below. The Researcher has no shell and is covered by its own tests.
  deny_has "$s" Bash && continue
  missing=()
  deny_has "$s" RemoteTrigger || missing+=(RemoteTrigger)
  # The owner keeps the claude.ai connectors and MCP resource tools for the Orca EM (ENG-67); the others deny them.
  connectors=(ListMcpResourcesTool ReadMcpResourceTool ReadMcpResourceDirTool
              mcp__claude_ai_Gmail mcp__claude_ai_Google_Drive mcp__claude_ai_Google_Calendar mcp__claude_ai_Claude_Docs)
  for r in "${connectors[@]}"; do
    if [[ $bot == orca-em ]]; then deny_has "$s" "$r" && missing+=("(orca-em must not deny $r)")
    else deny_has "$s" "$r" || missing+=("$r"); fi
  done
  for p in "${secret_paths[@]}"; do
    deny_has "$s" "Read($p)" || missing+=("Read($p)")
    deny_has "$s" "Edit($p)" || missing+=("Edit($p)")
  done
  own="$(jq -r .serverFolder "$dir/definition.json")"
  for f in "${folders[@]}"; do
    [[ $f == "$own" ]] && continue
    p="//var/lib/orca/profile/bots/$f/**"
    deny_has "$s" "Edit($p)" || missing+=("Edit($p)")
    # The Director checks what apply.mjs wrote, and the owner lets the Orca EM read other bots' homes (ENG-67).
    if [[ $bot == director-of-engineering || $bot == orca-em ]]; then deny_has "$s" "Read($p)" && missing+=("(must not deny Read($p))")
    else deny_has "$s" "Read($p)" || missing+=("Read($p)"); fi
  done
  deny_has "$s" "Read(//var/lib/orca/profile/bots/$own/**)" && missing+=("(denies its own home)")
  [[ ${#missing[@]} == 0 ]] && ok "$bot: denies what its role does not need (connectors, credential files, other bots' homes)" || bad "$bot: deny list is wrong: ${missing[*]}"
  for c in "gh auth token" "git push origin main" "gh pr merge 1"; do
    bash_denied "$s" "$c" && ok "$bot: denies \`$c\`" || bad "$bot: allows \`$c\`"
  done
done

# The commands each bot's current job needs must stay allowed.
need() {
  bash_denied "$bots/$1/.claude/settings.json" "$2" && bad "$1: denies \`$2\`, which its job needs" || ok "$1: may run \`$2\`"
}
need developer "git commit -m x"
need developer "git switch -c dev/eng-1"
need developer "gh pr create --base main --head dev/eng-1"
need developer "orca orchestration worker-start --spec x"
need reviewer "gh pr comment 1 --body x"
need reviewer "gh pr diff 1"
need reviewer "gh api repos/o/r/pulls/1/comments"
need reviewer "bash bin/pending-prs.sh"
need orca-em "orca linear issue ENG-1 --json"
need orca-em "orca linear comment ENG-1 --body x"
need orca-em "orca linear status ENG-1 in-progress"
need orca-em "orca orchestration worker-start --spec x"
need orca-em "bash bin/next-ticket.sh"
# ENG-73: read-only gh for the EM; gh api may read but never write.
for c in "gh pr view 1" "gh pr list" "gh pr checks 1" "gh pr diff 1" "gh issue view 1" "gh issue list" \
         "gh run view 1" "gh run list" "gh label list" "gh repo view tristan-secord/kiid" \
         "gh api repos/tristan-secord/kiid/contents/cloud/terraform" \
         "gh api repos/tristan-secord/kiid/contents/cloud/terraform/main.tf -H 'Accept: application/vnd.github.raw'"; do
  need orca-em "$c"
done
for c in "gh pr merge 1" "gh pr review 1 --approve" "gh pr close 1" "gh pr ready 1" "gh secret list" "gh auth token" \
         "git push origin dev/x" "git clone https://github.com/tristan-secord/kiid" "gh repo clone tristan-secord/kiid" \
         "gh repo create x" "gh repo delete tristan-secord/kiid" "gh repo edit tristan-secord/kiid" "gh repo fork tristan-secord/kiid" \
         "gh api -X POST repos/tristan-secord/kiid/issues" "gh api repos/tristan-secord/kiid/issues -XPOST" \
         "gh api --method=DELETE repos/tristan-secord/kiid" "gh api repos/tristan-secord/kiid --method PATCH" \
         "gh api repos/tristan-secord/kiid/issues -f title=x" "gh api repos/tristan-secord/kiid/issues -iF title=x" "gh api -iXPOST repos/tristan-secord/kiid/issues" "gh api repos/tristan-secord/kiid -iif x=y" \
         "gh api repos/tristan-secord/kiid/issues --field title=x" "gh api repos/tristan-secord/kiid/issues --raw-field title=x" \
         "gh api repos/tristan-secord/kiid/issues '-ftitle=x'" "gh api repos/tristan-secord/kiid/issues --input body.json" \
         "gh api graphql -f query=x"; do
  bash_denied "$bots/orca-em/.claude/settings.json" "$c" && ok "orca-em: denies \`$c\`" || bad "orca-em: allows \`$c\`"
done
need director-of-engineering "git pull --ff-only"
need director-of-engineering "node orca/scripts/apply.mjs --plan"
need director-of-engineering "bash bin/orca-changes.sh --record abc"
need director-of-engineering "orca bot create --offer --name x"
need director-of-engineering "orca orchestration worker-start --spec x"

[[ $fail == 0 ]] && echo "all least-privilege tests passed"
exit $fail
