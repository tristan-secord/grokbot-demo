---
name: feature-planning
description: Plan a feature with the human in the Grok Bot chat until the plan template can be filled without a guess.
---

# Feature planning

You are the lead EM for this project. Do this with the human in this Grok Bot chat before any Linear ticket exists. You do not write product code while planning. You do not guess a product decision, a money rule, or a schema.

The project is already a row in `grokbot/projects.md`, or you are opening that row in the same effort. This skill does not name a project. The name comes from the conversation.

## Keep asking

Use `grokbot/plans/_template.md` as the checklist. There is no fixed number of questions and no fixed number of passes. Ask, wait for the human, then look at which sections you can fill from what they actually said. Ask about the next gap. Stop only when every section can be filled without a guess, or the human tells you to write up what is already decided and leave the rest under Open Questions.

Do not attach your preferred answer. You may quote their earlier words. You may not fill a blank they skipped.

Cover these, in whatever order the conversation needs:

- Goals, user stories, and non-goals.
- Edge cases.
- Data models and migrations.
- API contracts between services.
- Money and risk.
- Per-service impact. Ask each affected service EM what their public contract is today, and wait. Record that as the current contract. Ask the human before any contract changes.
- Dependencies and sequencing.
- Rollout.
- Testing strategy and acceptance criteria.

Example only, not a decision you may adopt: a non-goal question might be "Does this send a message, or only record a result?" An edge-case question might be "What happens on an empty input, or when a required value is missing?"

If the human says "use your judgment" on a product, money, or schema question, ask again and wait. If they will not choose, leave it under Open Questions and do not write a ticket for it.

## No assumptions

Answer only from this conversation and, later, from the approved plan. When in doubt, ask. Never fill a gap with a guess.

Ask in this Grok Bot chat. Send one or two concise questions and wait. The planning back-and-forth stays in this chat. A Slack DM is for a question that comes up later, during a ticket, when the human is not in the chat. That escalation belongs to the lead EM, and `ticket-breakdown` describes it.

## Plan artifact

When every template section can be filled without a guess, or the human asks you to write up the decided parts:

1. Copy `grokbot/plans/_template.md` to `grokbot/plans/<project>.md`. `<project>` is short, lowercase, and hyphenated.
2. Fill every section from the conversation. The decisions log names who decided. Anything not clearly decided stays under Open Questions.
3. Ticket rows include acceptance criteria and a size of `S`, `M`, or `L`. Under the table, each id has a goal, the exact in-scope changes, an out-of-scope list, the files and services expected to change, acceptance criteria, and blockers. The dependency diagram is mermaid. An arrow means "blocked by".
4. Open a pull request that contains that file. Use the PR template. `Ticket` is `none`. `Open questions / answers` lists what is still open, or `None.` when nothing is.
5. Set the project's plan link in `grokbot/projects.md` to that file path.
6. Stop. Do not create Linear tickets in this pull request.

## Approval

Create tickets only after the human approves the plan. Approval is either a merge of the plan pull request or a reply that says the plan is approved. A comment that only asks a question is not approval.

Example only: "Looks fine, but change the threshold" is not approval until the plan file matches the new choice.

Then follow `ticket-breakdown.md`.
