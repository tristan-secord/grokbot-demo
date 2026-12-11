# ENG-57: Model choice per bot and per automation

Ticket: https://linear.app/tristan-secord/issue/ENG-57/model-choice-per-bot-and-per-automation-use-the-smallest-that-works

Goal: cut model cost without hurting quality. Use the smallest model that does the job, or no model when a script can decide.

This file is the one place that records the model for each bot chat and each automation. It changes no code or config. Applying the choices is a separate config pull request against `orca/` (see "Applying this" below).

## Models

| Tier | Model ID | Use for |
| --- | --- | --- |
| Large | `claude-opus-5-5` | Writing and changing code for a ticket. |
| Medium | `claude-sonnet-5-5` | Judgment on existing text: review, chat, planning help, applying config. |
| Small | `claude-haiku-5-5` | Mechanical runs that follow a fixed script: tidy, claim, hand over, report. |
| None | (precheck only) | Deciding whether there is anything to do. A shell precheck exits non-zero and no model runs. |

## How a model is set today

- A bot's own model comes from its launch setup when the bot is created (`agentSetup.launch.model`, read by `orca/scripts/apply.mjs`). None of the `orca/bots/*/definition.json` files sets one, so every bot chat runs on the agent's default model.
- An automation can set `"model"` in its `orca/automations/*.json` file (it needs `"runsIn": "new"`). Without it the run uses the bot's model. Only "GitHub: PR merged in grokbot-demo (apply bots)" sets one today (`claude-sonnet-5-5`).
- A precheck runs only before scheduled runs, never before event (`on`) runs (Orca 1.4.299, see `orca/README.md`).

## Choice per bot (chat)

| Bot | Chat | Model | Notes |
| --- | --- | --- | --- |
| Developer | Home chat (questions, status) | Sonnet (trial) | Per the acceptance criteria. |
| Developer | Ticket coding chats (dispatched workers) | Opus | Keep Opus. Code quality is where the cost pays off. See the docs-only and config-only rule below. |
| Reviewer | Home chat and reviews | Sonnet (trial) | Per the acceptance criteria. Reviews follow fixed checklists (`grokbot/skills/review-*.md`). |
| Orca EM | Home chat | Sonnet | Planning and answering questions from the approved plan. |
| Director of Engineering | Home chat | Sonnet | Owner chat and config apply. |
| Researcher | Home chat | Sonnet | Raise to Opus for one task only when a research answer needs deep reasoning. |

## Choice per automation

| Automation | Bot | Kind | Precheck | Model |
| --- | --- | --- | --- | --- |
| Pick up next Alerts ticket | orca-em | Mechanical: is there anything to do, tidy, claim, hand over | `bin/next-ticket.sh` | None when there is nothing to do; Haiku when the precheck passes. |
| GitHub: PR merged in grokbot-demo (precheck) | orca-em | Mechanical: PR-merged check, tidy, hand over | `bin/next-ticket.sh --project "Orca Demo"` | None when there is nothing to do; Haiku when the precheck passes. |
| Linear: new or moved Orca Demo ticket | orca-em | Mechanical: tidy, claim, hand over | None (event runs get no precheck) | Haiku. |
| GitHub: PR merged in grokbot-demo (apply bots) | director-of-engineering | Mechanical with a plan check: pull, `apply.mjs --plan`, apply, report | `bin/orca-changes.sh` | None when `orca/` did not change; Sonnet when it did (unchanged; it reads an apply plan before writing live bots). |
| Review new PRs (sweep) | reviewer | Review | `bin/pending-prs.sh` | None when no PR waits; Sonnet when one does. |
| GitHub: Developer PR open or ready | reviewer | Review | None (event run) | Sonnet. |

Trials: if a Haiku run fails to follow its steps (for example, it skips the sidebar item or hands over the wrong ticket), move that automation to Sonnet and note it here. If Sonnet reviews miss blocking issues that Opus would catch, move the Reviewer back to Opus and note it here.

## Rule for docs-only and config-only tickets

A ticket is docs-only when its deliverable is Markdown only (for example `docs/<id>.md`, a README) and it changes no code. A ticket is config-only when it changes only JSON or config files (for example `orca/automations/*.json`) and no TypeScript or shell logic.

- Docs-only and config-only ticket coding chats run on Sonnet, not Opus.
- The worker still runs `npm test` and `npm run typecheck` and says so in the test plan.
- If the work turns out to need code (a script, a test, a service change), stop and hand the ticket back for an Opus worker. Do not keep going on Sonnet.
- Every other ticket coding chat runs on Opus.

## Applying this

The live settings come from `orca/` (bots and automations) and from each bot's launch setup. This ticket only records the choices. To apply them, a config pull request against `orca/` adds `"model"` to the automation files listed above, and the owner sets each bot's chat model and the dispatch model for ticket workers. Neither is part of ENG-57's change.
