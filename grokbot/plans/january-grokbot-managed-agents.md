# January setup: Grok Bot and Claude Managed Agents

Slug: `january-grokbot-managed-agents`
Lead EM: Platform EM BOT
Status: draft

This is a decision record. Every row in the decisions log was decided by Tristan Secord on Dec 11, 2026. It replaces `ai-agent-harness.md` for January.

## Summary

January runs on two things.
Grok Bot hosts the planning bots defined in `grokbot/`.
Claude Managed Agents runs all coding work.
Cursor cloud agents are no longer used.
Orca is a side exploration and is not part of this plan.

A lead EM starts one Managed Agents session per Linear ticket.
The session commits locally and writes a patch file.
The EM applies the patch on a branch, pushes it and opens the pull request.
A human merges.

## Decisions log

| Decision | Choice | Who decided |
| --- | --- | --- |
| Platform | Grok Bot for the planning bots (hosted, defined in `grokbot/`) plus Claude Managed Agents for all coding work. Cursor cloud agents are no longer used. Orca is a side exploration only. | Tristan Secord, Dec 11 2026 |
| ZDR | Waived for January. Managed Agents is not ZDR-eligible. Rule: no player data or production data in agent sessions or bot chats. Archive or delete each session after its PR merges or closes. | Tristan Secord, Dec 11 2026 |
| Required approvals on `main` | Disabled for now (0 approvals). Turn on 1 required approval when the MarketSt repo exists and a second developer joins. Agents still never merge or push to `main`. A human merges. | Tristan Secord, Dec 11 2026 |
| Coding agents | Managed Agents sessions, one per Linear ticket. Not Cursor, not a VM harness. Sessions are not bots. Follow-ups go to the same session; never a second live session for one ticket. | Tristan Secord, Dec 11 2026 |
| Keys and vaults | Target: the requesting developer's key (bot secret `ANTHROPIC_KEY_<FIRSTNAME>`) and that developer's vault (`vault_ids`). Until those exist, the POC uses bot secret `ANTHROPIC_HARNESS_BUILD_KEY` with the patch-and-push flow: the session has no GitHub token, writes a `git format-patch` file to `/mnt/session/outputs/`, and the bot downloads, applies, pushes with `gh` and opens the PR. | Tristan Secord, Dec 11 2026 |
| Guardrails | Session budget `max_list_cost` 1000 USD minor units ($10), set at session create. 60-minute wall-clock cap and about 30 agent turns, enforced by a watchdog. Paused tool calls (`evaluated_permission` `ask`) are denied, never allowed. A human-only stop-all interrupts and archives every live session. | Tristan Secord, Dec 11 2026 |
| Bot roster | MarketSt POC: Chief of Staff BOT, Platform EM BOT (owns the AI Harness and platform work), Trading Core EM BOT (top-priority team, money math), Reviewer BOT, QA BOT. Every bot title ends in "BOT". Retired: Alerts EM, Market Data EM, Portfolio EM, AI Harness EM, Investigator. | Tristan Secord, Dec 11 2026 |
| Ticket threads | Slack-first. Each ticket's conversation lives in its own Slack thread (Grok Bot chats have no threads). The Grok Bot EM chat is for project planning. After any human answer or decision in a ticket thread, the EM writes a 1 to 3 line summary to its memory, as a Linear comment on the ticket, and to the plan file if scope changed. Before acting on a ticket, the EM re-reads its thread and Linear comments. Owner questions go only to the ticket's thread; the in-app chat gets at most a one-line pointer. | Tristan Secord, Dec 11 2026 |

## How a ticket flows

1. A human approves the plan: the plan pull request merges, or the human replies that it is approved.
2. The lead EM files the Linear tickets with `ticket-breakdown.md`.
3. A developer asks the lead EM to dispatch a ticket.
4. The EM follows `agent-dispatch.md`: checks the ticket is ready, claims it on Linear, and reads it back.
5. The EM creates the session from `grokbot/managed-agents/session.json` with the developer's key and vault (POC: `ANTHROPIC_HARNESS_BUILD_KEY`, no vault).
6. The EM opens or reuses the ticket's Slack thread and posts the session id.
7. The agent works, commits locally and writes a patch to `/mnt/session/outputs/`. It does not push.
8. The watchdog checks every live session for the time and turn caps and denies paused tool calls.
9. If the agent asks a question, the EM answers from the plan, or asks the owner in the ticket's thread. The answer goes to the same session as a `user.message`. The EM writes the summary.
10. When the session is idle and done, the EM downloads the patch, applies it on branch `<ticket id>-<description>`, pushes with `gh` and opens the PR with the template and a `Ticket:` line.
11. The Reviewer BOT runs once. QA BOT runs on `/qa`.
12. Fix requests from the Reviewer, QA or a human go to the same session. The EM applies the new patch on the same branch and pushes.
13. A human merges, or closes the PR.
14. The EM archives, then deletes the session, and updates the ticket.

## Out of scope for January

- The VM harness in `infra/harness` and `images/harness-task`.
- Orca.
- A launcher MCP server and Workload Identity Federation.
- Automated merging.
- An Eng Director layer above the EMs.
- More team EMs until their developers start.

## Open Questions

- Does the `github_repository` session resource keep working without an `authorization_token` when the repo is private?
- Where and how often does the watchdog run (a Grok Bot routine, a cron, or by hand)? Nothing is decided.
- Who creates the per-developer keys (`ANTHROPIC_KEY_<FIRSTNAME>`) and vaults, and what each vault holds while the session still has no GitHub token.
- The bot files, `ticket-breakdown.md`, `review-loop.md` (`@cursor`), `AGENTS.md` and `projects.md` still describe the Folio roster and Cursor. They change in separate pull requests.

## Rollout

The templates, the `agent-dispatch` skill, the watchdog and the kill switch ship in this pull request.
Nothing runs until a human creates the environment and the agent (`grokbot/managed-agents/README.md`).
To turn it off, follow `docs/grokbot/kill-switch.md`.
