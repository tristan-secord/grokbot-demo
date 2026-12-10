#!/usr/bin/env bash
# Writes the worker spec (the --spec-file for `orca orchestration worker-start`) for one Linear
# ticket to stdout. Read-only: it only reads the ticket through `orca linear issue`.
#
#   worker-spec.sh ENG-42 > /tmp/dev-ENG-42-spec.md
#
# Env: PR_BASE (default main). The worker pushes only branch dev/<ticket id lower-case>.
set -euo pipefail
id="${1:?usage: worker-spec.sh <ticket id>}"
REPO="${DEV_REPO:-tristan-secord/grokbot-demo}"
PR_BASE="${PR_BASE:-main}"
if [[ -n "${ORCA_CLI:-}" ]]; then read -r -a ORCA <<<"$ORCA_CLI"
elif [[ -n "${ORCA_CLI_COMMAND:-}" ]]; then ORCA=("$ORCA_CLI_COMMAND")
elif command -v orca >/dev/null 2>&1; then ORCA=(orca)
elif command -v orca-ide >/dev/null 2>&1; then ORCA=(orca-ide)
else ORCA=(/opt/orca/bin/orca-ide); fi

j="$("${ORCA[@]}" linear issue "$id" --json 2>/dev/null)" || { echo "worker-spec: could not read $id" >&2; exit 2; }
[[ "$(jq -r '.ok // false' <<<"$j")" == true ]] || { echo "worker-spec: Linear returned an error for $id" >&2; exit 2; }
title="$(jq -r '.result.issue.title' <<<"$j")"
url="$(jq -r '.result.issue.url' <<<"$j")"
desc="$(jq -r '.result.issue.description // "(no description)"' <<<"$j")"
branch="dev/${id,,}"

cat <<BRIEF
# ${id}: ${title}

Linear ticket: ${url}
Repository: ${REPO} (you are in your own git worktree of it).
Orca CLI: \`"\${ORCA_CLI_COMMAND:-orca}"\`, written \`orca\` below.

## Ticket (copied from Linear; this is the whole scope)

${desc}

## Scope

The ticket decides. If it names a service, edit only that service (\`services/<name>\`) and its tests. If it is a research, design or architecture ticket with no code named, deliver the answer as one Markdown file \`docs/${id,,}.md\` and change no code. If you cannot tell which it is, ask (below) before you start.

## How to work

1. First, link this workspace to the ticket in Orca: \`orca worktree set --worktree "path:\$PWD" --linear-issue ${id} --workspace-status in-progress\`. This only labels the Orca workspace; it does not touch Linear.
2. Read \`AGENTS.md\`, the service's README and \`index.ts\`, and \`.github/pull_request_template.md\`. Read \`grokbot/skills/review-*.md\`: they are what the Reviewer blocks on.
3. Work on a branch named \`${branch}\` (\`git switch -c ${branch}\`). Commit in small steps with clear messages that start with \`${id}:\`.
4. Run \`npm ci\` once if \`node_modules\` is missing, then \`npm test\` and \`npm run typecheck\` before you push, and fix what fails. For a docs-only change still run both and say so in the test plan.
5. Push only your branch: \`git push -u origin ${branch}\`. Open the pull request into \`${PR_BASE}\`: \`gh pr create --repo ${REPO} --base ${PR_BASE} --head ${branch}\`, using \`.github/pull_request_template.md\`. \`Ticket\` is ${url}. \`Summary\` says what changed and why. \`Open questions / answers\` is \`None.\` or each question, who was asked (the owner, via the Orca EM) and the answer. \`Test plan\` lists the commands you ran and what you saw. End the body with \`Opened by an Orca worker for the Developer bot.\`
6. Record the pull request in Orca: \`orca worktree set --worktree "path:\$PWD" --pr <number> --workspace-status in-review\`.
7. You own the pull request you open until it is ready to merge: if CI fails, fix it and push again to the same branch. Then report.

## Rules

- Import other services only through their \`index.ts\`. Do not change behavior the ticket did not name. Do not change average cost, fees, the P&L identity, rounding or sample-book totals unless the ticket quotes the approved formula.
- If you are unsure, even mid-work, stop and ask with \`orca orchestration ask --question "..."\` (give options when you can), then end your turn. Do not guess a product decision, a formula, a schema change or the scope.
- Never push to \`${PR_BASE}\` or any branch but \`${branch}\`, never force-push, never run \`gh pr merge\`, never approve a pull request, never change branch protection, labels or other pull requests. A human merges.
- Do not edit \`grokbot/\` (bot files) or \`infra/\`.
- Do not comment on or change the Linear ticket; the Alerts EM does that.

## Token saving

Every turn re-reads the whole chat, so a large output costs tokens for the rest of it.

1. Never let a command print more than about 50 lines into the chat. Redirect output to a temp file outside the repo and your home (\`f="\$(mktemp)"; <command> >"\$f" 2>&1\`), then read only what you need (\`grep\`, \`tail -n 30\`, \`jq\` with a field filter). On failure (for example \`npm test\`), show only the last 30 lines or the failing lines.
2. Filter \`orca linear\`, \`orca bot\`, \`gh\` and \`terraform\` output to the fields you need (\`--json | jq '<fields>'\`, \`gh ... --json <fields> --jq '<filter>'\`). Do not dump whole issues, PRs, plans or logs.
3. Do not re-read a file or re-run a command whose result you already have.
4. Send no acknowledgement-only messages; send a message only when it carries new information.
5. Keep messages to other agents short: the ticket id, the link and the ask. Point to the ticket or PR instead of pasting its content.

## When you finish

Send \`worker_done\` exactly once with the injected task and dispatch ids, \`--outcome succeeded\` (or \`failed\` only if you could not do the work at all), and a body with: the PR URL, what changed, the test result, and anything left open.
BRIEF
