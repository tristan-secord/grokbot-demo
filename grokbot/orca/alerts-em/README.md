# Alerts EM bot for Orca (POC)

The Grok Bot Alerts EM (`grokbot/bots/alerts-em.md` plus `ticket-breakdown`), rebuilt for the self-hosted Orca server (stablyai/orca 1.4.299 on `orca-poc-vm`). It picks up ready tickets in Linear, **hands each one to the Developer bot in a new chat** (`grokbot/orca/developer/`), keeps Linear up to date, and tracks the ticket to a merged pull request. It never writes code, never starts workers itself, and a human merges. Default: one ticket per run, at most 3 in flight.

## How the flow works in Orca

1. **Trigger.** You type "Pick up the next Alerts ticket" in the bot's chat, or the (disabled by default) schedule fires every 30 minutes. The schedule's precheck, `bin/next-ticket.sh`, skips the run at no cost when there is nothing to hand over and nothing to tidy.
2. **Pick.** `bin/next-ticket.sh --claim` reads Linear through `orca linear` and prints one ticket: team ENG, state **Todo**, unassigned, in an Alerts project (`Position Alerts` or `Orca Demo`), or labeled `alerts`, or with the description line `**Service:** alerts`; every blocker finished; no `alerts-em:dispatched` comment; fewer than 3 already in flight. It writes a local claim so the next run can't take the same ticket.
3. **Hand over.** `bin/handoff-brief.sh` writes the brief from the ticket; the bot runs
   `orca orchestration send --to bot:developer --chat new --type handoff --subject '<ENG-n> <title>' --body-file <brief> --json`.
   Orca opens a new chat on the Developer (shown in its tab bar, titled with the subject) and starts its turn.
4. **Mark.** Only after the send worked: set the ticket **In Progress** and comment "Picked up … handed to the Developer …" with the hidden `alerts-em:dispatched` marker (as your Linear account). (If the send fails, nothing in Linear changed and the claim is released.)
5. **Developer works.** In that chat the Developer accepts, starts a Claude Code worker in a new worktree on branch `dev/<id>`, sends any question to the EM in one message (the EM asks you once), and opens the PR (see `grokbot/orca/developer/README.md`).
6. **PR comes back.** The Developer replies to the handoff with the PR URL. That reply wakes the EM, which checks the PR (`gh pr view`), attaches it to the ticket and comments once.
7. **After merge.** A merge wakes nothing (no Orca Cloud). At the start of its next run the EM runs `next-ticket.sh --tidy`: for a merged `dev/<id>` PR it sets the ticket **Done**, comments, releases the claim, and hands over what just became unblocked. The schedule's precheck also passes when only tidying is left, so a scheduled run does this on its own.

### Lead EM for a project

Tell the bot "You lead the Orca Demo project." (skill `project-lead`). It treats the tickets already in that Linear project as the approved plan, saves one line to MEMORY.md, tells you which are ready/blocked/assigned, and hands over **every unblocked Todo ticket up to the cap of 3** (`next-ticket.sh --claim --all --project "Orca Demo"`). Each Developer reply, merge or status request makes it tidy up and hand over what became free. It answers Developer questions from the ticket, the plan or its `memory/`, otherwise asks you one merged, plain-words card in its own chat and records your answer (never guesses), never creates tickets, and never merges.

## Does a handoff wake the Developer? Does the reply wake the EM? (from the Orca source, not yet seen live)

- **Handoff → Developer: yes, automatically.** `orchestration send --to bot:<name> --chat new --type handoff` goes through `sendToBot` → `admitInNewChat` (`src/main/runtime/rpc/methods/orchestration/messaging/bot-request-send.ts`, `bot-request-conversation.ts`): Orca starts a new background chat on the Developer, titles it from `--subject`, stores the mail in it, and the post-commit `notifyMessageArrived` delivers it as that chat's first turn. Nothing is needed from you beyond the bot not being paused and bots being enabled on the server. Refused (nothing sent, receipt says why): bot missing or paused, the type is not `handoff|question|status`, or a worker (not a bot chat) is the sender. A repeat of the same send from the same turn is de-duplicated.
- **Developer reply → EM: yes.** `orca orchestration reply --id <msg>` on a handoff is an *answer*: it is stored as mail to the sending chat and wakes it (`bot-request-view.ts`: "its answer comes back to you by mail … you pass it on"; `bot-request-send.ts` notes: "A question or handoff can take more than one reply (an acceptance, then the result), and each wakes the asker"). So the Developer sends an acceptance, then the PR result as a second reply to the same message. If a Developer turn ends with no answer at all and no work running for it, Orca wakes the EM to say so; the acceptance reply prevents a false "no answer" while the Developer waits for its worker or for you.
- **Reply goes to the chat that sent the handoff.** If the EM run was a scheduled run (new chat per run), the reply wakes that run's chat, which is still the EM's. Use the chat or the Orca Demo scheduled chat, not a one-off terminal.
- **Unknown until the first live run:** that Orca's turn limits or usage limits don't delay a wake; whether a reply to an EM chat that was closed (Home Chat replaced) is routed to the new Home Chat (the source says it falls back to the Home Chat for mail "about an item", not for plain replies). Keep the EM's chat open while tickets are in flight.

## Files

| File | What it is | Lands in the bot's home as |
| --- | --- | --- |
| `SOUL.md` | Persona, where it reports, hard rules (hand over, never code / start workers / push / merge, cap 3) | `SOUL.md` |
| `skills/ticket-dispatch` | The pick → hand over → mark → track → tidy procedure | `skills/ticket-dispatch/SKILL.md` |
| `skills/project-lead` | "You lead project X": hand over every unblocked Todo ticket up to the cap | `skills/project-lead/SKILL.md` |
| `skills/ticket-breakdown` | Our ticket-breakdown, ported to `orca linear` (creating tickets from an approved plan) | `skills/ticket-breakdown/SKILL.md` |
| `bin/next-ticket.sh` | Picks tickets; precheck, claim, in-flight cap, `--tidy`, `--only` | `bin/next-ticket.sh` |
| `bin/handoff-brief.sh` | Writes the Developer handoff from the Linear ticket | `bin/handoff-brief.sh` |
| `claude/settings.json` | Claude Code deny rules for the bot (merge, review, push, `worker-start`, `gh api`, clone) | `.claude/settings.json` |
| `remote-install.sh`, `install.sh` | Copy the above, connect Orca's Linear if needed, create the disabled schedule | not copied |
| `test/` | Offline tests with a fake `orca` and `gh` (`bash test/run-tests.sh`; `sudo` adds installer tests) | not copied |

## Install

1. **Create the bot in the Orca app** (skip if it exists): **Bots** → **+** → **New bot** → **Start from scratch**. Name `Alerts EM` exactly; purpose `Hands ready Alerts tickets in Linear to the Developer bot, tracks them to a merged PR. Never writes code or merges.`; **Change** → server `orca-poc-vm`, agent **Claude**; **Create**.
2. **Settings** (UI only): permission **Ask for approval**; **Who can ask**: only you; no connectors.
3. **Create the Developer bot too** and install it (`grokbot/orca/developer/README.md`), before the first handoff.
4. **Run the installer** on your laptop: `git pull && ./grokbot/orca/alerts-em/install.sh`. It copies the files (removing the old `ticket-brief.sh`), writes `bin/next-ticket.sh`'s config on first install (`ALERTS_PROJECTS=Position Alerts,Orca Demo`, `MAX_IN_FLIGHT=3`; override with `ALERTS_PROJECTS=… MAX_IN_FLIGHT=… ./install.sh`), connects Orca's Linear from `/etc/orca/secrets.env` if needed, and updates the automation **Pick up next Alerts ticket** (`*/30 * * * *`, new chat per run, results to the bot's chat), created **disabled**; re-running never changes whether you enabled it, and never touches MEMORY.md, chats or `.state/` (claims).

## Try it

Open **Alerts EM** and type: `You lead the Orca Demo project.` (or `Pick up the next Alerts ticket.` for one). Expect "Handed ENG-25: Define Auth to the Developer.", a new chat `ENG-25 Define Auth` on the Developer, and later a Linear comment with the PR link.

## What changed from the Grok Bot Alerts EM

- **Trigger.** No Linear webhooks (Orca Cloud). Chat, plus an optional 30-minute schedule with a precheck. Todo is the "ready" signal it polls for.
- **Coding.** The Developer bot (Claude Code workers in worktrees on this server, on the server's `ANTHROPIC_API_KEY`), not Claude Managed Agents or Cursor cloud agents.
- **Linear states.** ENG has no `Dispatched` / `In review`. Hand-over = In Progress + marker comment; PR = attachment + comment; merge = Done on the next run.
- **Slack threads.** Not set up. Updates go to the Linear ticket and one line in the Orca chat.
- **Identity.** Linear comments and status changes are made as Tristan (the API key's owner); GitHub pushes and PRs as `tristan-secord` (the `GH_TOKEN`). Comments say "Alerts EM (Orca bot)" / "Developer (Orca bot)".
- **Questions.** Developer → EM → you, once (owner decision 2026-12-09, after duplicate prompts from two Developer chats). The Developer checks the ticket, plan, docs and linked PRs, then sends all its questions to the EM in one message. The EM checks `memory/`, merges duplicates across Developer chats, asks you one card in plain words with a recommendation, saves your answer to a `memory/` topic note, and relays it to every chat that asked. The Reviewer sends scope questions the same way. Only if the EM is unreachable does the Developer ask you directly, then tells the EM.
- **Cost caps.** At most 3 tickets in flight, one handoff per run unless leading a project; schedule off by default. Orca has no per-bot spend cap: limit spend on the Anthropic key.

## Limits

- "Never merge / never push main" is: the briefs, both bots' SOUL.md and deny rules, the server checkout's `pre-push` hook (installed by the Developer installer), and GitHub branch protection on `main` (PR required). Protection has `enforce_admins` **off**, and the token is the owner's, so the token could still push or merge. Turning on "Do not allow bypassing" for `main` is the real guard.
- Deny rules match literal command prefixes; Orca writes its CLI as `"${ORCA_CLI_COMMAND:-orca}"`, so `orca …` deny entries are best effort.
- A claim lives in `.state/` in the bot's home. If it is lost, the marker comment in Linear still stops a re-pick of a ticket handed over before.
- To redo a ticket already handed over once (the marker blocks it), tell the EM to hand it over anyway; it uses `next-ticket.sh --only <ID>`.
- `orca linear` cannot create projects or blocker relations; ticket-breakdown asks you to add those in Linear.
