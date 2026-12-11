# Routines

A routine is what wakes a bot and what it does then.
One YAML file per routine.
These files are the spec. The live routine is a copy.

## Format

| Field | What it is |
| --- | --- |
| `name` | The file name without `.yaml`. |
| `bots` | The bot titles that run it. Empty means the owner runs it in their own chat. |
| `enabled` | `false` in the repo until the routine is verified. Each dev turns on their own copy. |
| `trigger` | `type` is `github`, `linear`, `slack`, or `schedule`. Then `event`, `repo`, and any other fields the type needs. `event` may be a list. |
| `filter` | Conditions that must all hold. Otherwise the run stops silently. |
| `limits` | Caps on what one run may do. |
| `prompt` | What the bot does. |

Placeholders:

- `{{dev.*}}` is filled in by the dev's own setup, once, when they create their copy. Example: `{{dev.github_login}}`, `{{dev.linear_user}}`.
- `{{bot.*}}` is read from the bot's profile on each run. Example: `{{bot.title}}`, `{{bot.linear_projects}}`.

## Routines are personal

Each dev creates their own copy.
A bot proposes the routine in the dev's own chat, and the dev confirms it there.
A bot never creates a routine for someone else.

## Scoping

A routine acts only for tickets that are both:

- in this EM's Linear projects (`{{bot.linear_projects}}`), and
- assigned to this dev (`{{dev.linear_user}}`).

Reviewer and QA routines have no Linear projects. They use the second rule only.
Find the project by looking up the ticket in Linear. Never filter on a ticket id prefix such as `ENG-`.

## Filters live in the prompt

Native routine filters are not verified yet.
Until they are, every prompt starts with its filters as plain checks.
If a check fails, the bot stops silently: no comment, no message.
The `filter` field records the same checks for when native filters work.

## Files

| File | Bot | Wakes on |
| --- | --- | --- |
| `reviewer-on-new-pr.yaml` | Reviewer BOT | PR opened, or a `/review` comment |
| `qa-on-qa-comment.yaml` | QA BOT | A `/qa` comment |
| `next-ticket-on-merge.yaml` | Lead EM | PR merged |
| `pr-comment-resume-session.yaml` | Lead EM | PR comment or review comment |
| `plan-merged-ticket-breakdown.yaml` | Lead EM named in the plan | PR merged touching `grokbot/plans/**` |
| `managed-agents-watchdog.yaml` | Platform EM BOT | Every 15 minutes |
| `sync-on-grokbot-merge.yaml` | Owner | PR merged touching `grokbot/**` |
