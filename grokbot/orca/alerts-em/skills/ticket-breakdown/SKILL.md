---
name: ticket-breakdown
description: >-
  Use after a human has approved an Alerts plan, when the Alerts EM creates the
  Linear tickets and links blockers. Dispatching them is the ticket-dispatch skill.
---
# Ticket breakdown (Orca port)

Same rules as the Grok Bot `ticket-breakdown` skill, with Orca's tools. Use this only after the human has approved a plan in `grokbot/plans/` (merged, or the human says in this chat that it is approved). You still do not write product code. Read the plan for scope. Do not add a project name that is not in that file.

## Create the tickets

1. One Linear ticket per row in the plan's ticket table, in team ENG and project `Position Alerts` (create nothing else). Title, service, size and acceptance criteria are copied from the plan. Do not add scope. Put the line `**Service:** alerts` in each description, so `bin/next-ticket.sh` recognises it.
   ```bash
   orca linear create --team ENG --project "Position Alerts" --state Backlog --title '<title>' --body-file - <<'MD'
   **Plan id:** <Tn>
   **Service:** alerts
   **Size:** <S|M|L>
   **Blocked by:** <ids or None>
   **Plan:** <link to grokbot/plans/<project>.md>

   ## Acceptance criteria
   - ...
   MD
   ```
2. If the Linear project `Position Alerts` does not exist yet, ask your owner to create it in Linear (the Orca CLI cannot create projects). Do not invent a column in `grokbot/projects.md` for it.
3. Blockers: the Orca CLI cannot create Linear "blocked by" relations. Write `**Blocked by:**` with the ticket ids in each description, and ask your owner to add the relations in Linear (list them for them in one message). `bin/next-ticket.sh` reads the relations, so a ticket with a missing relation could be dispatched early: do not move a ticket to Todo until its relations exist.
4. A change to one formula or one public contract stays one ticket. Do not split it across workers. The acceptance criteria must quote the human's rule.
5. Leave every ticket unassigned, in Backlog. Your owner moves a ticket to **Todo** when it may be dispatched; Todo is the "ready" signal `ticket-dispatch` looks for.
6. Set the project status in `grokbot/projects.md` to `in progress` when the first ticket is dispatched. You cannot push: ask a worker to open that one-line pull request, or ask your owner.

## Dispatch

Follow `ticket-dispatch`. One ticket per run; one worker per ticket, in its own worktree; the worker opens the pull request, a human merges.

## What changed from the Grok Bot version

- Cursor cloud agents became Orca workers (`orca orchestration worker-start --worktree new-child --repo grokbot-demo --agent claude`), each in its own git worktree on this server, running Claude Code.
- No Slack ticket threads (Slack is not connected here). Updates go to the Linear ticket (one comment per event) and one line in the Orca chat.
- No `Dispatched` / `In review` Linear states exist in team ENG. Dispatch sets **In Progress** plus a comment holding `alerts-em:dispatched`; the PR link is attached to the ticket.
- No `@cursor` fix requests. Follow-ups go to the worker with `orca orchestration send --to dispatch:<id>`.
