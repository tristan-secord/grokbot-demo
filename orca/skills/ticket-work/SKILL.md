---
name: ticket-work
description: >-
  Use when a handoff for a Linear ticket arrives from the Alerts EM (a new chat
  titled "<ENG-n> <title>"), or when its worker reports: accept it, get a worker
  to build it on branch dev/<id>, open a pull request, and reply to the EM.
---
# Ticket work

You are in a chat that was opened by a handoff from the Alerts EM for one ticket. Run commands from your home folder. `orca` means the Orca CLI exactly as your Orca rules write it (`"${ORCA_CLI_COMMAND:-orca}"`); on this server plain `orca` is not on PATH.

From the handoff, take: the **ticket id** (`ENG-n`, also the start of the chat title), the **handoff message id** (the `msg_…` id in the `orca orchestration reply --id <msg>` line Orca printed beside the handoff), and the ticket text.

## 1. Accept (wakes the EM once; it stays quiet)

```bash
orca orchestration reply --id <msg> --body 'Accepted <ID>. Branch dev/<id lower-case>. I am working in this chat; any questions will come to you in one message.'
```

An acceptance is a reply too: it keeps the EM from being told "no answer" when you end a turn to wait for the worker or for an answer. The result comes later as a second reply to the same `<msg>`.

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

The spec is written from the live Linear ticket by `bin/worker-spec.sh`; use it exactly as written and add nothing to it (put extra instructions from your owner in a follow-up message to the worker instead). If `--repo grokbot-demo` is refused, run `orca repo list` and use the selector it prints for grokbot-demo. Drop `--item <n>` if you made no item.

If the start fails (state `failed`): reply to the EM with the one-line reason (`orca orchestration reply --id <msg> --body 'Failed <ID>: could not start a worker: <reason>'`), tell your owner here, and stop.

From the receipt take the dispatch id and the `workspace`. Say in this chat, one line: "Working on <ID> in worktree <name> (dispatch <id>)." Then end your turn. Orca wakes you when the worker asks, reports, or stops.

## 4. When the worker asks

It sends a question by mail (`orchestration ask`). Follow `ticket-questions`.

If it stops at a permission prompt, that prompt is for your owner (it shows under **Needs you**). Do not approve it yourself.

## 5. When the worker reports `worker_done`

- **Succeeded with a PR URL:** verify it:
  ```bash
  gh pr view <url> --json number,state,isDraft,headRefName,baseRefName,body,statusCheckRollup
  ```
  The head must be `dev/<id lower-case>`, the base `main`, and the body must contain the Linear link under `Ticket` and an `Open questions / answers` section. If the body lacks them, send the worker one follow-up (`orca orchestration send --to dispatch:<dispatchId> --subject 'PR body' --body 'Add the Ticket link and Open questions / answers.'`) and wait. CI may still be running: that is fine, say so. Then reply to the EM, the final reply:
  ```bash
  orca orchestration reply --id <msg> --body 'PR for <ID>: <PR URL> (branch dev/<id>, into main). Tests: <one line>. Checks: <passing/pending/failing>. Open questions: <None. | summary>.'
  ```
  Save it on the item if you made one (`orca bot item comment <n> --text '...'`, then `orca bot item set <n> --status waiting --note 'PR open; waits for merge'`), say it in one line here, and end your turn. Do not mark the item done and do not end this chat: it stays open until the PR is merged or closed.
- **Succeeded without a PR, or failed:** reply to the EM with `Failed <ID>: <one-line reason>` and the worker's last output summary, tell your owner here what is needed, and set the item to Needs you (`orca bot item set <n> --status needs-you --note '<reason>'`). Do not start a second worker for the same ticket unless your owner says so (then `worker-start --task <taskId> --retry-of <dispatchId>`).

## 6. Follow-ups after the PR exists

This chat stays the ticket's room until the PR is merged or closed. Never end, close or replace it, and never `orca bot item done` (with or without `--force`) while the PR is open. The one exception is a context handoff past about 150K tokens (SOUL, Context hygiene): the EM opens the ticket's new chat and this one stays open. Review comments, fix requests and later requests (from the EM, the Reviewer or your owner) arrive in this same chat. Send them to the same worker: `orca orchestration send --to dispatch:<dispatchId> --subject 'Fix request' --body '<their words>'`. When it pushes the fix to `dev/<id>`, reply to the EM again on the same `<msg>` with a one-line update (same PR URL). Never merge, and do not tell anyone the PR is approved.

## Never

Never edit Linear. Never `gh pr merge` or approve. Never push (the worker pushes `dev/<id>` only). Never guess an answer about the ticket.
