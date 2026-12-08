# Alerts EM bot for Orca (POC)

The Grok Bot Alerts EM (`grokbot/bots/alerts-em.md` plus `ticket-breakdown`), rebuilt for the self-hosted Orca server (stablyai/orca 1.4.299 on `orca-poc-vm`). It picks up a ready Alerts ticket in Linear, starts **one Orca worker for it in a new git worktree of grokbot-demo**, and tracks the worker until its pull request is open. One ticket per run, at most one in flight. A human merges.

## How the flow works in Orca

1. **Trigger.** You type "Pick up the next Alerts ticket" in the bot's chat, or the (disabled by default) schedule fires every 30 minutes. The schedule's precheck, `bin/next-ticket.sh`, skips the run at no cost when nothing is ready.
2. **Pick.** `bin/next-ticket.sh --claim` reads Linear through `orca linear` (Orca's own Linear connection on the server) and prints one ticket: team ENG, state **Todo**, unassigned, belongs to Alerts (project `Position Alerts`, label `alerts`, or the description line `**Service:** alerts`), every blocker finished, no `alerts-em:dispatched` comment, and fewer than 1 ticket already in flight. It writes a local claim so the next run can't take the same ticket.
3. **Mark.** The bot sets the ticket to **In Progress** and comments "Picked up by the Alerts EM (Orca bot)…" with a hidden `alerts-em:dispatched` marker (as your Linear account).
4. **Dispatch.** It adds an Orca item for the ticket, writes the brief with `bin/ticket-brief.sh` (ticket text + AGENTS.md rules + branch `alerts-em/<id>` + "never push main, never merge" + report with `worker_done`), and runs `orca orchestration worker-start --item <n> --worktree new-child --repo grokbot-demo --agent claude --spec-file …`. Orca creates a new worktree from the server's grokbot-demo checkout and starts Claude Code in it.
5. **Watch it in the app.** The worker appears in the sidebar as a child workspace under the Alerts EM (named `alerts-<id>`, linked to the Linear issue), with its own chat/terminal. The bot's item shows it under **In progress**; any permission prompt from the worker lands under **Needs you** (the worker inherits the bot's Ask for approval mode).
6. **Work.** The worker links its worktree to the ticket (`orca worktree set --linear-issue`), implements, runs `npm test` / `npm run typecheck`, pushes only `alerts-em/<id>`, opens a PR into `main` with `gh pr create`, and records the PR on the worktree. Questions go to the bot with `orca orchestration ask`; the bot answers from the ticket/plan or asks you.
7. **Done.** The worker sends `worker_done` with the PR URL. Orca wakes the bot, which attaches the PR to the Linear ticket, comments once, links the PR on the item, and posts one line in chat.
8. **After merge.** Nothing wakes the bot on a merge (no Orca Cloud). At the start of its next run it sees the merged PR, sets the ticket **Done**, closes the item, and the in-flight slot is free for the next ticket.

## Files

| File | What it is | Lands in the bot's home as |
| --- | --- | --- |
| `SOUL.md` | Persona, where it reports, hard rules (one per run, never code / push / merge) | `SOUL.md` |
| `skills/ticket-dispatch` | The pick → mark → dispatch → track procedure | `skills/ticket-dispatch/SKILL.md` |
| `skills/ticket-breakdown` | Our ticket-breakdown, ported to `orca linear` (creating tickets from an approved plan) | `skills/ticket-breakdown/SKILL.md` |
| `bin/next-ticket.sh` | Picks the next ticket; precheck and claim step; in-flight cap | `bin/next-ticket.sh` |
| `bin/ticket-brief.sh` | Writes the worker brief from the Linear ticket | `bin/ticket-brief.sh` |
| `claude/settings.json` | Claude Code deny rules for the bot (merge, review, push, `gh api`, clone) | `.claude/settings.json` |
| `remote-install.sh`, `install.sh` | Copy the above, set up the grokbot-demo project, connect Linear if needed, create the disabled schedule | not copied |
| `test/` | Offline tests with a fake `orca` (`bash test/run-tests.sh`; `sudo` adds installer tests) | not copied |

## Install

1. **Create the bot in the Orca app**, connected to the POC server: sidebar **Bots** → **+** → **New bot** → **Start from scratch**.
   - Name: `Alerts EM` (exactly; the installer finds the bot by this name)
   - Who it is and what it does: `Picks up ready Alerts tickets in Linear and starts one Orca worker per ticket to open a pull request. Never writes code or merges.`
   - Where it runs: **Change** → server `orca-poc-vm`, agent **Claude**. **Create**.
   - If it greets you, don't answer yet; run the installer first.
2. **Bot settings** (UI only): permission **Ask for approval**; **Who can ask**: only you; no connectors.
3. **Run the installer** from this repo on your laptop:
   ```
   git pull && ./grokbot/orca/alerts-em/install.sh
   ```
   It copies the files, clones grokbot-demo to `/var/lib/orca/workspace/grokbot-demo` and registers it as an Orca project (workers need it), adds a `pre-push` hook there that refuses pushes to `main`, sets git to get credentials from `gh` (which uses the service's `GH_TOKEN`; nothing written to disk), connects Orca's Linear integration from `/etc/orca/secrets.env` if it isn't already, and creates the automation **Pick up next Alerts ticket** (`*/30 * * * *`, new chat per run, results to the bot's chat) **disabled**. Re-running never changes whether you enabled it.
   Scope overrides (written to `bin/next-ticket.conf`): `ALERTS_PROJECTS`, `ALERTS_LABELS`, `READY_STATES`, `ALERTS_TEAM`, `MAX_IN_FLIGHT`, e.g. `ALERTS_LABELS=alerts,orca-demo ./grokbot/orca/alerts-em/install.sh`.
4. In the app you should now see the **grokbot-demo** project on the server.

## Try it

You need one ticket the bot is allowed to take. Today there is none: no `Position Alerts` project exists in Linear and no ENG ticket says `**Service:** alerts`, so the precheck answers "nothing ready". Create a small one in Linear (team Engineering, state **Todo**, unassigned, label `alerts` or the `**Service:** alerts` line), for example a docs-only change to `services/alerts/README.md`. Then open **Alerts EM** and type:

> Pick up the next Alerts ticket.

Expect a run of approvals under **Needs you** (Ask for approval mode), then one line "Started a worker for ENG-…", a new child workspace under the bot, and later a PR from `alerts-em/eng-…` and a Linear comment with its link. To turn on the schedule: the bot's automations panel → **Pick up next Alerts ticket** → enable.

## What changed from the Grok Bot Alerts EM

- **Trigger.** No Linear webhooks (Orca Cloud). Chat, plus an optional 30-minute schedule with a precheck. Moving a ticket to Todo is the "ready" signal it polls for.
- **Workers.** Orca workers (Claude Code on this server, in git worktrees, on the server's `ANTHROPIC_API_KEY`), not Claude Managed Agents or Cursor cloud agents.
- **Linear states.** ENG has no `Dispatched` / `In review`. Dispatch = In Progress + marker comment; PR = attachment + comment; merge = Done on the next run.
- **Slack threads.** Not set up. Updates go to the Linear ticket and one line in the Orca chat.
- **Identity.** Linear comments and status changes are made as Tristan (the API key's owner); GitHub pushes and PRs as `tristan-secord` (the `GH_TOKEN`). Comments say "Alerts EM (Orca bot)" and the PR body says it was opened by an Orca worker.
- **Cost caps.** One dispatch per run and one ticket in flight, enforced by the script; schedule off by default. Orca itself has no per-bot spend cap: limit spend on the Anthropic key/workspace.

## Limits

- "Never push main / never merge" is: the worker brief, the bot's SOUL.md and deny rules, the server checkout's `pre-push` hook, and GitHub branch protection on `main` (PR required). Protection has `enforce_admins` **off**, and the token is the owner's, so the token itself could still push or merge. Turning on "Do not allow bypassing" for `main` is the real guard.
- The bot's Claude deny rules match literal command prefixes; Orca writes its CLI as `"${ORCA_CLI_COMMAND:-orca}"`, so `orca …` deny entries are best effort.
- Orca items (`orca bot item …`) are a hidden feature in 1.4.299; the skill falls back to plain `worker-start` if they are refused.
- `orca linear` cannot create projects or blocker relations; ticket-breakdown asks you to add those in Linear.
