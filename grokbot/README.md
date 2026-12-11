# Grok Bot

Bots are defined in code in this folder.

The roster is the files in `bots/`.
Every bot title ends in `BOT`. Anyone in a chat, thread, or pull request without that suffix is a human.

## Stable role, changing state

`bots/` and `skills/` are the stable role and process. They describe how a bot works. They do not name a current project, a plan, or a ticket list. An engineering manager owns a service and can lead any number of projects. The project steps live in the skills, not in a named project inside the bot file.

This repo is the source of truth for bot descriptions and skills. After a change merges to `main`, the `sync-from-repo` skill loads `grokbot/bots/` and `grokbot/skills/` into the live bots, and its drift check reports any differences. The routines in `routines/` do that once enabled. Until then the owner runs the sync by hand. An open pull request is not live. Bot memory may evolve; that is state. Durable rules belong here. A bot never edits its own profile, description, title, or skills, or another bot's, in place. It opens a pull request against `grokbot/` for a human to review. Do not edit a bot file to record that a project started.

`projects.md` and `plans/` are the changing state: which project exists, the lead EM, the consulted EMs, the status, the plan link, and an optional Slack channel. Update them with a pull request. Copy `plans/_template.md` when a lead EM writes a plan.

| Path | What it is |
| --- | --- |
| `bots/` | One markdown file per bot. YAML frontmatter, then the stable instructions. |
| `skills/` | Checklists and procedures those bots follow. |
| `routines/` | Routine specs: what wakes a bot and what it does. One YAML file per routine. |
| `plans/` | Feature plans, one file per project. A plan is a pull request until a human approves it. |
| `projects.md` | Active projects. |
| `labels.json` | Pull-request labels the Reviewer and QA apply. |

Engineering managers plan work, file Linear tickets after a plan is approved, and dispatch Claude Managed Agents sessions with the `agent-dispatch` skill. They do not write product code, and they do not guess. If the approved plan and the conversation with the human do not answer a question, the EM asks the human on Slack and waits. A ticket question goes in that ticket's Slack thread. A coding agent that is unsure stops and asks the lead EM. The Reviewer runs once. No bot merges. A human merges.
