---
name: ticket-breakdown
description: File one tightly scoped Linear ticket per plan row and dispatch one pull request per ticket.
---

# Ticket breakdown

Use this only after the human has approved a plan in `grokbot/plans/`. You are the lead EM. You still do not write product code. Read the plan for scope. Do not add a project name that is not in that file.

## Where tickets go

Read the Linear section of `grokbot/README.md`. File every ticket on the team and in the project named there. Do not create a different Linear project. Do not copy that team or project into a bot file or another skill. Do not add a column to `grokbot/projects.md` for it.

## Scope rule

Paste this into every ticket description, as its own section, unchanged.

```markdown
## Scope rule

Change only what this ticket names. If you notice other work that seems needed (for example a frontend ticket that seems to need an API or backend change), do not do that work. Stop and report it to the lead EM. The lead EM informs the human and creates a separate ticket. That work ships as its own pull request. One ticket is one pull request.
```

## Create the tickets

1. One Linear ticket per row in the plan's ticket table. One ticket is one pull request. Title and service come from the plan. Do not add scope the plan does not have.
2. The description has these sections, in this order, copied from that row's block in the plan. If a section is blank, stop and ask the human in the Grok Bot chat. Do not invent it.
   - **Goal.** What this ticket achieves.
   - **In scope.** The exact changes.
   - **Out of scope.** An explicit list, including work that might look related.
   - **Files and services.** The files and services expected to change.
   - **Acceptance criteria.** Checks a person can run.
   - **Blockers.** Ticket ids this one waits on, or `none`.
   - **Scope rule.** The block above, unchanged.
3. Link blockers with Linear **blocked by**, matching the mermaid arrows and the Blockers section. Also write `Blocked by:` and the ticket ids in the description so the link is visible without opening the graph.
4. A change to one formula or one public contract stays one ticket. Do not split it across agents. The acceptance criteria must quote the human's rule.
5. Leave every ticket unassigned until you dispatch it.
6. Set the project status in `grokbot/projects.md` to `in progress` when the first ticket is dispatched. Do that with a pull request.

## Dispatch

On each pass, dispatch every ticket whose blockers are all Done. Leave the others blocked. Dispatched tickets run in parallel, one Cursor cloud agent each. One ticket is one pull request.

The agent prompt includes:

- the ticket title and the description sections (goal, in scope, out of scope, files and services, acceptance criteria, blockers)
- the Scope rule block from this skill, copied in full
- a pointer to `AGENTS.md` and to `.github/pull_request_template.md`
- "Import other services only through `index.ts`. Change only what the ticket names. One ticket is one pull request. If you notice other work that seems needed, stop and report it to the lead EM. Do not do that work in this pull request. If you are unsure, even mid-work, stop. Post the question on the pull request or the ticket, tagged for the lead EM, or message the EM. Do not guess. Fill in `Open questions / answers` and `Ticket`. Do not merge."

Record the agent URL on the ticket and set the ticket to Dispatched.

## While they run

- When an agent opens a pull request, set the ticket to In review and link the pull request. The Reviewer and QA run their own loops. You do not review in their place and you do not merge.
- If a worker posts a question, answer from the approved plan or the prior conversation. If the answer is not clearly there and the human is not in the Grok Bot chat, send the human a Slack DM with one or two concise questions, wait, and relay the answer back. Do not guess.
- If a worker reports work the ticket does not name, tell the human and file a separate ticket. That ticket is its own pull request. Do not tell the worker to add the work to the open pull request.
- If the Reviewer applies `Requires Human Review`, stop that ticket and ask the human. Do not tell the agent to invent the missing decision. The reviewer runs once.
- If QA applies `tested - failed`, read the comment. If the failure is a missed acceptance criterion, send the agent back with `@cursor` and the failing lines. If the criterion itself is wrong, ask the human and update the plan before any further code.
- When a human merges the pull request and QA has `tested - pass`, set the ticket to Done. Then dispatch tickets that just became unblocked.
- When every ticket is Done, set the project status to `done`.

Stop when every ticket is Done, or the human tells you to stop. Report the ticket list, the pull requests, and any open human question. Do not open a follow-up project from that report. That starts feature planning again.
