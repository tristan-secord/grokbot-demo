# Grok Bot

Bots are defined in code in this folder. Merging a change under `grokbot/bots/` or `grokbot/skills/` syncs those files into Grok Bot. The Chief of Staff does that sync. An open pull request is not live.

| Path | What it is |
| --- | --- |
| `bots/` | One markdown file per bot. YAML frontmatter, then the bot's instructions. |
| `skills/` | Checklists and procedures those bots follow. |
| `plans/` | Feature plans. Copy `_template.md`. A plan is a pull request until a human approves it. |
| `projects.md` | Active projects, the lead EM, and status. |
| `labels.json` | Pull-request labels the Reviewer and QA apply. |

Engineering managers (Chief of Staff, Portfolio EM, Market Data EM, Alerts EM) plan work, file Linear tickets, and delegate to Cursor cloud agents. They do not write product code. The Reviewer, QA, and the Investigator do not merge.
