# Grok Bot

Bots are defined in code in this folder.

## Stable role, changing state

`bots/` and `skills/` are the stable role and process. They describe how a bot works. They do not name a current project, a plan, or a ticket list. An engineering manager owns a service and can lead any number of projects. The project steps live in the skills, not in a named project inside the bot file.

This repo is the source of truth for bot descriptions and skills. On every merge to `main`, a sync routine overwrites the live bots from `grokbot/bots/` and `grokbot/skills/`. A nightly drift check restores the repo version and reports any differences. An open pull request is not live. Bot memory may evolve; that is state. Durable rules belong here. A bot never edits its own profile, description, title, or skills, or another bot's, in place. It opens a pull request against `grokbot/` for a human to review. Do not edit a bot file to record that a project started.

`projects.md` and `plans/` are the changing state: which project exists, the lead EM, the consulted EMs, the status, and the plan link. Update them with a pull request. Copy `plans/_template.md` when a lead EM writes a plan.

| Path | What it is |
| --- | --- |
| `bots/` | One markdown file per bot. YAML frontmatter, then the stable instructions. |
| `skills/` | Checklists and procedures those bots follow. YAML frontmatter (`name`, `description`), then the steps. |
| `plans/` | Feature plans, one file per project. A plan is a pull request until a human approves it. |
| `projects.md` | Active projects. |
| `labels.json` | Pull-request labels the Reviewer and QA apply. |

Engineering managers plan work, file Linear tickets after a plan is approved, and delegate to Cursor cloud agents. They do not write product code, and they do not guess. Planning with the human happens in the Grok Bot chat. Ask there and wait. When a question comes up later and the human is not in that chat, the EM asks in a Slack DM and waits. A dev worker who is unsure stops and asks the lead EM. One ticket is one pull request. The Reviewer runs once, in the passes listed on `reviewer.md`, and posts one comment. The Reviewer, QA, and the Investigator do not merge.

`docs/code-structure.md` is the layout `review-structure` checks.

## Linear

All tickets go in the Linear team TRI, project [GrokBot Testing](https://linear.app/tristan-secord/project/grokbot-testing-c9ad091dc44d).

`ticket-breakdown` reads this section for the team and the project. Do not copy them into a bot file or another skill.

## Architecture doc

Architecture doc: https://app.notion.com/p/42ca3f8ee73f816e880be0da7db93f17

`review-architecture` reads this line and fetches that page with the Notion connector. It checks the pull request against the page's "Architecture rules a reviewer should check" list. If this line is `TBD (Notion URL)`, or the page cannot be read, that pass says so and skips.
