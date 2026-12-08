#!/usr/bin/env bash
# Writes the worker brief (the --spec-file for `orca orchestration worker-start`) for one Linear
# ticket to stdout. Read-only: it only reads the ticket through `orca linear issue`.
#
#   ticket-brief.sh ENG-42 > /tmp/alerts-em-ENG-42.md
#
# Env: PR_BASE (default main) is the branch the pull request targets. The worker always pushes
# its own branch alerts-em/<ticket id lower-case>; it never pushes to or merges PR_BASE.
set -euo pipefail
id="${1:?usage: ticket-brief.sh <ticket id>}"
REPO="${ALERTS_REPO:-tristan-secord/grokbot-demo}"
PR_BASE="${PR_BASE:-main}"
if [[ -n "${ORCA_CLI:-}" ]]; then read -r -a ORCA <<<"$ORCA_CLI"
elif [[ -n "${ORCA_CLI_COMMAND:-}" ]]; then ORCA=("$ORCA_CLI_COMMAND")
elif command -v orca >/dev/null 2>&1; then ORCA=(orca)
elif command -v orca-ide >/dev/null 2>&1; then ORCA=(orca-ide)
else ORCA=(/opt/orca/bin/orca-ide); fi

j="$("${ORCA[@]}" linear issue "$id" --json 2>/dev/null)" || { echo "ticket-brief: could not read $id" >&2; exit 2; }
[[ "$(jq -r '.ok // false' <<<"$j")" == true ]] || { echo "ticket-brief: Linear returned an error for $id" >&2; exit 2; }
title="$(jq -r '.result.issue.title' <<<"$j")"
url="$(jq -r '.result.issue.url' <<<"$j")"
desc="$(jq -r '.result.issue.description // "(no description)"' <<<"$j")"
branch="alerts-em/${id,,}"

cat <<BRIEF
# ${id}: ${title}

Linear ticket: ${url}
Repository: ${REPO} (you are in your own git worktree of it).
Orca CLI: \`"\${ORCA_CLI_COMMAND:-orca}"\`, written \`orca\` below.
Service you may edit: services/alerts, plus its tests, unless the ticket says otherwise.

## Ticket (copied from Linear; this is the whole scope)

${desc}

## How to work

1. First, link this workspace to the ticket in Orca: \`orca worktree set --worktree "path:\$PWD" --linear-issue ${id} --workspace-status in-progress\`.
2. Read \`AGENTS.md\`, the service's README and \`index.ts\`, and \`.github/pull_request_template.md\`. Read \`grokbot/skills/review-*.md\`: they are what the Reviewer blocks on.
3. Work on a branch named \`${branch}\` (\`git switch -c ${branch}\` if you are not on it). Commit in small steps.
4. Run \`npm ci\` once if \`node_modules\` is missing, then \`npm test\` and \`npm run typecheck\` (if the script exists) before you push.
5. Push only your branch: \`git push -u origin ${branch}\`. Open a pull request into \`${PR_BASE}\` with \`gh pr create --repo ${REPO} --base ${PR_BASE} --head ${branch}\`, using the template. \`Ticket\` links ${url}. \`Open questions / answers\` is \`None.\` or the questions and the answers you got. Start the body with \`Opened by an Orca worker for the Alerts EM.\`
6. Then record the PR in Orca: \`orca worktree set --worktree "path:\$PWD" --pr <number> --workspace-status in-review\`.
7. You own the pull request you open until it is ready to merge: if CI fails, fix it and push again to the same branch. Then report.

## Rules

- Import other services only through their \`index.ts\`. Do not change behavior the ticket did not name. Do not change average cost, fees, the P&L identity, rounding or sample-book totals.
- If you are unsure, even mid-work, stop and ask with \`orca orchestration ask --question "..."\`, then end your turn. Do not guess a product decision, a formula or a schema change.
- Never push to \`main\` or \`${PR_BASE}\`, never force-push, never run \`gh pr merge\`, never approve a pull request, never change branch protection, labels or other pull requests. A human merges.
- Do not edit \`grokbot/\` (bot files) or \`infra/\`.
- Do not comment on or change the Linear ticket; the Alerts EM does that.

## When you finish

Send \`worker_done\` exactly once with the injected task and dispatch ids, \`--outcome succeeded\` (or \`failed\` only if you could not do the work at all), and a body with: the PR URL, what changed, the test result, and anything left open.
BRIEF
