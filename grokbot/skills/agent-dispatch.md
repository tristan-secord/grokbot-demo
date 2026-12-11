# Agent dispatch

Lead EM only. Start one Claude Managed Agents session per Linear ticket from an approved plan. Never write product code, push to `main`, or merge.

Templates: `grokbot/managed-agents/` (`environment.json`, `agent.json`, `session.json`).

## API setup

- Base URL: `https://api.anthropic.com/v1`
- Required headers: `anthropic-version: 2026-10-21`, `anthropic-beta: managed-agents-2026-04-01`, and `x-api-key` from the requester's bot secret `ANTHROPIC_KEY_<FIRSTNAME>` (fallback: `ANTHROPIC_HARNESS_BUILD_KEY`). Pass via process substitution (`-H @<(printf 'x-api-key: %s\n' "$KEY")`)—never log or print a key.
- Reuse one environment (`POST /environments`) and coder agent (`POST /agents`); create them from the JSON templates only if none exist.

## Dispatch & claim

1. Re-read the ticket's Slack thread and Linear comments. Verify the ticket is `Todo`, all blockers are `Done`, it is assigned to the requester (or unassigned per plan), and has no active `Dispatched by` claim.
2. Claim first: set ticket to `In Progress`, comment `Dispatched by <dev>, session pending`, then re-read comments—if a newer claim isn't yours, stop.
3. Fill `session.json` with ticket title/id/url, requester, service path, acceptance criteria, and branch `<ticket id>-<desc>`. Use requester's `vault_id` (POC: `[]`), keep `budget.max_list_cost` at `1000` ($10), and never attach a GitHub token.
4. `POST /sessions`, edit your claim comment with the session id, and post the session id in the ticket's Slack thread (`slack-ticket-threads`). On failure, reset ticket to `Todo` and report in the thread.

## Run, deliver & follow-ups

- **Questions (`QUESTION:`):** answer from the plan, or ask the owner in the Slack thread and wait. Send answers as a `user.message` to the same session. Record every human decision as a 1–3 line summary in memory and on the Linear ticket (and PR the plan if scope changed).
- **Deliver (`DONE:`):** fetch the newest `<ticket id>-<n>.patch` and `<ticket id>-pr.md` via `GET /files?scope_id=<id>`, apply with `git am` on `<ticket id>-<desc>` from `main`, push via `gh`, open a PR with `Ticket:` linked, and post the PR in Linear and Slack.
- **Fixes:** forward Reviewer, QA, or human PR feedback to the **same** session (`user.message`), apply the new patch, and push without force-pushing. Never start a second live session for the same ticket.
- **Cleanup:** after PR merge or close, archive (`POST /sessions/<id>/archive`) and delete (`DELETE /sessions/<id>`).

## Guardrails

- $10 cap per session; `scripts/managed-agents/watchdog.sh` enforces 60-min / ~30-turn caps.
- Deny every paused tool call (`evaluated_permission: ask`) with `result: deny`—never allow-all.
- No player or production data in prompts, answers, or threads. Kill switch is human-only (`docs/grokbot/kill-switch.md`).
