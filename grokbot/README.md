# Grok Bot

Bots are defined in code in this folder.

## Stable role, changing state

`bots/` and `skills/` are the stable role and process. They describe how a bot works. They do not name a current project, a plan, or a ticket list. An engineering manager owns a service and can lead any number of projects. The project steps live in the skills, not in a named project inside the bot file.

This repo is the source of truth for bot descriptions and skills. On every merge to `main`, a sync routine overwrites the live bots from `grokbot/bots/` and `grokbot/skills/`. A nightly drift check restores the repo version and reports any differences. An open pull request is not live. Bot memory may evolve; that is state. Durable rules belong here. A bot never edits its own profile, description, title, or skills, or another bot's, in place. It opens a pull request against `grokbot/` for a human to review. Do not edit a bot file to record that a project started.

`projects.md` and `plans/` are the changing state: which project exists, the lead EM, the consulted EMs, the status, the plan link, and an optional Slack channel. Update them with a pull request. Copy `plans/_template.md` when a lead EM writes a plan.

| Path | What it is |
| --- | --- |
| `bots/` | One markdown file per bot. YAML frontmatter, then the stable instructions. |
| `skills/` | Checklists and procedures those bots follow. |
| `plans/` | Feature plans, one file per project. A plan is a pull request until a human approves it. |
| `projects.md` | Active projects. |
| `labels.json` | Pull-request labels the Reviewer and QA apply. |

Engineering managers plan work, file Linear tickets after a plan is approved, and delegate to Cursor cloud agents. They do not write product code, and they do not guess. If the approved plan and the conversation with the human do not answer a question, the EM asks the human in a Slack DM and waits. A dev worker who is unsure stops and asks the lead EM. The Reviewer runs once. The Reviewer, QA, and the Investigator do not merge.
