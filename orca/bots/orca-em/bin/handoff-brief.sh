#!/usr/bin/env bash
# Writes the handoff body for the Developer bot (the --body-file of
# `orca orchestration send --to bot:developer --chat new --type handoff`) for one Linear ticket,
# to stdout. Read-only: it only reads the ticket through `orca linear issue`.
#
#   handoff-brief.sh ENG-42 > /tmp/alerts-em-ENG-42.md
#
# Env: PR_BASE (default main). The Developer works on branch dev/<ticket id lower-case> and
# opens a pull request into PR_BASE; it never pushes to or merges PR_BASE, and never edits Linear.
set -euo pipefail
id="${1:?usage: handoff-brief.sh <ticket id>}"
REPO="${ALERTS_REPO:-tristan-secord/grokbot-demo}"
PR_BASE="${PR_BASE:-main}"
if [[ -n "${ORCA_CLI:-}" ]]; then read -r -a ORCA <<<"$ORCA_CLI"
elif [[ -n "${ORCA_CLI_COMMAND:-}" ]]; then ORCA=("$ORCA_CLI_COMMAND")
elif command -v orca >/dev/null 2>&1; then ORCA=(orca)
elif command -v orca-ide >/dev/null 2>&1; then ORCA=(orca-ide)
else ORCA=(/opt/orca/bin/orca-ide); fi

j="$("${ORCA[@]}" linear issue "$id" --json 2>/dev/null)" || { echo "handoff-brief: could not read $id" >&2; exit 2; }
[[ "$(jq -r '.ok // false' <<<"$j")" == true ]] || { echo "handoff-brief: Linear returned an error for $id" >&2; exit 2; }
title="$(jq -r '.result.issue.title' <<<"$j")"
url="$(jq -r '.result.issue.url' <<<"$j")"
project="$(jq -r '.result.issue.project.name // "none"' <<<"$j")"
desc="$(jq -r '.result.issue.description // "(no description)"' <<<"$j")"

cat <<BRIEF
# ${id}: ${title}

Handoff from the Alerts EM. The job is yours now: follow your \`ticket-work\` skill.

- Linear ticket: ${url} (project: ${project})
- Repository: ${REPO}, the copy registered in Orca on this server
- Branch: \`dev/${id,,}\`
- Open the pull request into: \`${PR_BASE}\`
- Report back to me when the pull request is open (\`orca orchestration reply\` on this handoff), with the PR URL.

## Ticket (copied from Linear; this is the whole scope)

${desc}

## Rules that come with this handoff

- Do not widen the ticket. Do not guess a product decision, a formula or a schema change.
- Questions: send all open questions about this ticket to me in one message (\`orca orchestration send --to "bot:Orca EM" --type question --subject '${id} questions'\`), not to the owner, then wait for my answer.
- Never merge, never approve, never push to \`${PR_BASE}\`. A human merges.
- Never change the Linear ticket (status, comments, assignee, labels). I own Linear.
- Fill in \`Ticket\` and \`Open questions / answers\` in the pull request body.
- This chat is the ticket's room until its pull request is merged or closed. Do not end, close or replace it, and do not mark its item done, after the PR opens. Fix requests, answers and new instructions for ${id} come to this chat (its existing chat id), never to a new chat.
BRIEF
