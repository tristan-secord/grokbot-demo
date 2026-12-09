# Developer bot for Orca (POC)

Does the coding work for Linear tickets that the Alerts EM hands over. One ticket = one chat on this bot. In that chat it starts a Claude Code worker in a new git worktree of the server's grokbot-demo copy, on branch `dev/<ticket id>`, opens a pull request into `main`, and replies to the EM with the PR URL. Questions about the ticket go to the Orca EM in one message; the EM asks you once and relays the answer. It never merges, approves, pushes to main, or edits Linear. Self-hosted Orca 1.4.299 on `orca-poc-vm`.

## How a ticket goes through the Developer

1. **Handoff arrives.** The EM's `orchestration send --to bot:developer --chat new --type handoff` opens a new chat titled `<ENG-n> <title>` on the Developer and starts its turn (the Developer wakes by itself; see the EM README for the source check). The chat shows in the Developer's tab bar.
2. **Accept.** It replies to the handoff: "Accepted ENG-n. Branch dev/eng-n…". That wakes the EM, which stays quiet, and keeps Orca from reporting "no answer" while the Developer waits.
3. **Check, then work.** It reads the ticket. If something needed is unclear it asks the EM first (step 5). Otherwise `bin/worker-spec.sh ENG-n` builds the worker spec from the live Linear ticket and the Developer runs `orca orchestration worker-start --worktree new-child --repo grokbot-demo --agent claude …`. The worker appears as a child workspace of this chat, linked to the Linear issue.
4. **Worker builds.** Branch `dev/eng-n`, small commits, `npm test` and `npm run typecheck`, push only that branch, `gh pr create --base main` with our template: `Ticket` link, `Summary`, `Open questions / answers` (`None.` or each question/asker/answer), `Test plan`. A research or design ticket with no code named becomes one Markdown file `docs/eng-n.md`.
5. **Questions go to the EM, then to you.** For a worker question (`orchestration ask`) or its own doubt, the Developer first checks the ticket, plan, docs and linked PRs, then sends every open question in one message to the Orca EM (`orchestration send --to "bot:Orca EM" --type question`) and waits. The EM checks its `memory/`, merges duplicates from other Developer chats, asks you one plain-words card, and relays your answer to every chat that asked; the worker records it in `Open questions / answers`. Only if the EM cannot be reached does the Developer ask you in its chat, and it tells the EM afterwards. Nothing is guessed.
6. **Done.** On `worker_done` the Developer verifies the PR (`gh pr view`: head `dev/eng-n`, base `main`, body has the Ticket link) and replies to the EM's handoff with the PR URL, test result and check status. The EM links it on the ticket. Follow-ups (review comments) come to this chat and go to the same worker.

## Files

| File | What it is | Lands in the bot's home as |
| --- | --- | --- |
| `SOUL.md` | Persona, PR conventions, the hard rules | `SOUL.md` |
| `skills/ticket-work` | Accept → check → worker → verify PR → reply to the EM | `skills/ticket-work/SKILL.md` |
| `skills/ticket-questions` | Raise questions in the ticket chat; relay answers; never guess | `skills/ticket-questions/SKILL.md` |
| `bin/worker-spec.sh` | Writes the worker spec from the Linear ticket (read only) | `bin/worker-spec.sh` |
| `claude/settings.json` | Claude Code deny rules for the bot chat (merge, review, push, clone, Linear writes) | `.claude/settings.json` |
| `remote-install.sh`, `install.sh` | Copy the above; clone grokbot-demo to `/var/lib/orca/workspace/grokbot-demo`, register it as an Orca project, add a `pre-push` hook refusing `main`, set git credentials via `gh`; connect Orca's Linear if needed | not copied |
| `test/` | Offline tests (`bash test/run-tests.sh`; `sudo` adds installer tests) | not copied |

There is no schedule: the Developer only wakes on handoffs (and on its worker's reports).

## Install

1. **Create the bot in the Orca app**, connected to the POC server: **Bots** → **+** → **New bot** → **Start from scratch**.
   - Name: `Developer` (exactly; the EM sends to `bot:developer`, the installer finds it by name)
   - Who it is and what it does: `Implements Linear tickets handed over by the Alerts EM: one chat per ticket, a Claude worker on branch dev/<ticket>, a PR into main. Never merges or edits Linear.`
   - Where it runs: **Change** → server `orca-poc-vm`, agent **Claude**. **Create**. If it greets you, ignore it.
2. **Settings** (UI only): permission **Ask for approval**; **Who can ask**: only you; no connectors. Note: each handoff chat and each worker then waits for you to approve its commands under **Needs you** (workers inherit this mode).
3. **Run the installer** on your laptop: `git pull && ./grokbot/orca/developer/install.sh`. Re-running is safe; it never touches MEMORY.md or chats.

## Limits and unknowns

- "Never merge / push main / edit Linear" are SOUL rules, the worker spec, deny rules for the bot chat, and the server checkout's `pre-push` hook (which also covers every worker's worktree). The worker runs Claude Code under Orca's permission mode, not the deny file; the token is the owner's. See the EM README on branch protection.
- Workers cannot hand off to bots (Orca refuses it), which is why the Developer, not the worker, replies to the EM.
- The Developer must remember the handoff message id (`msg_…`) across turns; it stores it in its item comment, and it is also in the chat history.
- Orca items are a hidden feature in 1.4.299; the skills fall back to working without an item.
- The first live run is the test of: new chat opens and wakes; `worker-start` from a bot chat with `--repo grokbot-demo`; the worker's `gh pr create`; the second `orchestration reply` waking the EM.
