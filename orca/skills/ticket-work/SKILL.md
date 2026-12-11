---
name: ticket-work
description: >-
  Use when a handoff for a Linear ticket arrives from the Alerts EM (a new chat
  titled "<ENG-n> <title>"), or when its worker reports: accept it, get a worker
  to build it on branch dev/<id>, open a pull request, and reply to the EM.
---
# Ticket work

You are in a chat opened by a handoff from the Alerts EM for one ticket. Run commands from your home folder. `orca` means `"${ORCA_CLI_COMMAND:-orca}"`; plain `orca` is not on PATH here. Rare cases (repo refused, worker start fails, permission prompt, bad PR body, worker fails) are in `skills/ticket-work/reference.md`; read it only when one happens.

From the handoff, take: the **ticket id** (`ENG-n`, also the start of the chat title), the **handoff message id** (the `msg_…` id in the `orca orchestration reply --id <msg>` line Orca printed beside the handoff), and the ticket text.

## 1. Accept (wakes the EM once; it stays quiet)

```bash
orca orchestration reply --id <msg> --body 'Accepted <ID>. Branch dev/<id lower-case>. I am working in this chat; any questions will come to you in one message.'
```

The acceptance keeps the EM from being told "no answer" while you wait; the result comes later as a second reply to the same `<msg>`.

Then optionally make an item for the ticket so it shows under **In progress** (skip it if refused): `orca bot item add --title '<ID>: <title>' --done-means 'The pull request for <ID> is merged or closed.' --link '<ticket url>'`, then `orca bot item comment <n> --text 'Handoff message id: <msg>'` so a later turn can still find the id to reply to.

## 2. Check the ticket is workable

Read it. If anything needed is missing or ambiguous (acceptance criteria, which service, a formula, a schema or contract change, an unclear scope), do `ticket-questions` **before** starting the worker. If the ticket has an `alerts-em` blocker comment or says blocked, tell the EM in the reply you send and stop.

## 3. Start the worker

```bash
bash bin/worker-spec.sh <ID> > /tmp/dev-<ID>-spec.md
orca orchestration worker-start --worktree new-child --repo grokbot-demo --agent claude \
  --name dev-<id lower-case> --display-name '<ID>: <title>' --task-title '<ID>: <title>' \
  --comment 'Linear <ID>' --spec-file /tmp/dev-<ID>-spec.md [--item <n>]
```

Use the spec exactly as `bin/worker-spec.sh` wrote it and add nothing (owner extras go in a follow-up message to the worker). Drop `--item <n>` if you made no item. Repo refused or start failed: reference.md, A or B.

From the receipt take the dispatch id and the `workspace`. Say in this chat, one line: "Working on <ID> in worktree <name> (dispatch <id>)." Then end your turn. Orca wakes you when the worker asks, reports, or stops.

## 4. When the worker asks

It sends a question by mail (`orchestration ask`). Follow `ticket-questions`. A permission prompt is for your owner, never you (reference.md, C).

## 5. When the worker reports `worker_done`

- **Succeeded with a PR URL:** verify it:
  ```bash
  gh pr view <url> --json number,state,isDraft,headRefName,baseRefName,body,statusCheckRollup
  ```
  The head must be `dev/<id lower-case>`, the base `main`, and the body must have the Linear link under `Ticket` and an `Open questions / answers` section (if not: reference.md, D). CI may still be running: say so. Then the final reply to the EM:
  ```bash
  orca orchestration reply --id <msg> --body 'PR for <ID>: <PR URL> (branch dev/<id>, into main). Tests: <one line>. Checks: <passing/pending/failing>. Open questions: <None. | summary>.'
  ```
  Save it on the item if you made one (`orca bot item comment <n> --text '...'`, then `orca bot item set <n> --status waiting --note 'PR open; waits for merge'`), say it in one line here, and end your turn. Do not mark the item done and do not end this chat: it stays open until the PR is merged or closed.
- **Succeeded without a PR, or failed:** reference.md, E. No second worker unless your owner says so.

## 6. Follow-ups after the PR exists

This chat stays the ticket's room until the PR is merged or closed. Never end, close or replace it, and never `orca bot item done` (with or without `--force`) while the PR is open. Review comments, fix requests and later requests (from the EM, the Reviewer or your owner) arrive in this same chat. Send them to the same worker: `orca orchestration send --to dispatch:<dispatchId> --subject 'Fix request' --body '<their words>'`. When it pushes the fix to `dev/<id>`, reply to the EM again on the same `<msg>` with a one-line update (same PR URL). Never merge, and do not tell anyone the PR is approved.

## Never

Never edit Linear. Never `gh pr merge` or approve. Never push (the worker pushes `dev/<id>` only). Never guess an answer about the ticket.
