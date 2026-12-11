# Agent dispatch

You are the lead EM. You start one Claude Managed Agents session per Linear ticket. A session is a coding agent, not a bot. You do not write product code. You never merge and never push to `main`.

Templates are in `grokbot/managed-agents/`. Use this only for tickets from an approved plan.

## Before you dispatch

1. Re-read the ticket's Slack thread and its Linear comments.
2. Check the ticket is ready. It is Todo. Every blocker is Done. It is assigned to the developer who asked, or unassigned when the plan says so. It has no live session and no `Dispatched by` comment that is still current. If any check fails, stop and say why in the thread.

## Claim

3. Set the ticket to In Progress. Comment `Dispatched by <dev>, session pending`.
4. Read the comments back. If the newest `Dispatched by` comment is not yours, stop. Someone else has it.

## Start the session

5. Pick the key and the vault. The key is the bot secret `ANTHROPIC_KEY_<FIRSTNAME>` of the developer who asked. The vault is that developer's vault id. Until those exist, use `ANTHROPIC_HARNESS_BUILD_KEY` and `"vault_ids": []`. Never paste a key into a chat, a comment, a prompt or a file.
6. Fill `grokbot/managed-agents/session.json`: title, ticket id, requester, service, acceptance criteria and branch name `<ticket id>-<description>`. Copy the acceptance criteria from the ticket. Do not add scope. Do not change the budget.
7. Create the session with `POST /v1/sessions`. Edit your claim comment to `Dispatched by <dev>, session <id>`. If the create fails, set the ticket back to Todo and say so in the thread.
8. Follow `slack-ticket-threads`. Open the ticket's thread, or reuse it if it exists. Post the session id.

## While it runs

9. The session ends a turn with `QUESTION:` or `DONE:`. Answer a question from the approved plan. If the plan does not answer it, ask the owner in the ticket's thread and wait. Send the answer to the same session as a `user.message`.
10. After any human answer or decision in the thread, write a 1 to 3 line summary to your memory and as a Linear comment. If scope changed, update the plan file with a pull request.

## Deliver

11. When the session is idle and says `DONE:`, list its files with `GET /v1/files?scope_id=<session id>`. Download the newest `<ticket id>-<n>.patch` and `<ticket id>-pr.md`.
12. Create branch `<ticket id>-<description>` from `main`. Apply the patch with `git am`. If it does not apply, send the error to the same session and wait.
13. Push that branch with `gh`. Open the PR against `main` with `.github/pull_request_template.md`, the body from `<ticket id>-pr.md`, and a `Ticket:` line with the Linear link.
14. Link the PR on the Linear ticket and in the thread.

## Follow-ups

15. Fix requests from the Reviewer, QA, or a human PR comment go to the same session as a `user.message`. Quote the lines to fix.
16. Apply the next `<ticket id>-<n>.patch` on the same branch and push. Do not force-push.
17. Never start a second session for a ticket while one is live. If the session was stopped or archived, ask the owner in the thread before you start a new one.

## Guardrails

- Budget is $10 per session (`max_list_cost` 1000 USD minor units), set at create.
- The watchdog stops a session after 60 minutes or about 30 agent turns.
- Deny every paused tool call (`evaluated_permission` `ask`) with `user.tool_confirmation` result `deny`. Never allow one. Never set allow-all.
- No player data or production data in a prompt, an answer or a thread.
- The kill switch is human-only. See `docs/grokbot/kill-switch.md`.

## After merge or close

18. Archive the session (`POST /v1/sessions/<id>/archive`), then delete it (`DELETE /v1/sessions/<id>`).
19. Update the ticket as `ticket-breakdown.md` says. You never merge. You never push to `main`.
