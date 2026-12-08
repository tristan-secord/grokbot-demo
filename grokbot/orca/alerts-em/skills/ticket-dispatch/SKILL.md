---
name: ticket-dispatch
description: >-
  Use when asked to pick up the next Alerts ticket (by chat or by the scheduled
  run), or to dispatch a named Alerts ticket: claim one ready Linear ticket,
  start one Orca worker for it in a new worktree, and track it to a pull request.
---
# Ticket dispatch

Orca Cloud is not connected here, so a Linear ticket moving to Todo cannot wake you. Your owner asks in chat, or a schedule wakes you. One ticket per run, never more.

Run every command from your home folder. `orca` below means the Orca CLI exactly as your Orca rules write it (`"${ORCA_CLI_COMMAND:-orca}"`); on this server plain `orca` is not on PATH.

## 0. Tidy up first

Do step 6 below before anything else, so a merged pull request frees its slot.

## 1. Pick the ticket

```bash
bash bin/next-ticket.sh --claim
```

It prints one line, `<ticket id> <title> <url>` (tab-separated), and records a local claim so the next run does not take the same ticket. It only offers a ticket that is in team ENG, in `Todo`, unassigned, belongs to Alerts (Linear project `Position Alerts`, label `alerts`, or the description line `**Service:** alerts`), has every blocker finished, and has no `alerts-em:dispatched` comment. It refuses when a ticket you dispatched earlier is still unfinished (cap: 1 in flight).

- Prints nothing (exit 1): reply "No Alerts ticket is ready." plus, if stderr named the in-flight cap, which ticket is still in flight. Stop.
- Exit 2: say what it printed on stderr and stop. Do not work around it.
- Your owner named a ticket ("Dispatch ENG-42"): still run `bash bin/next-ticket.sh` (check only) and dispatch the named ticket only if it is the one printed. If it is not, say which rule it fails and ask before going further.

## 2. Mark it in Linear (as your owner)

```bash
orca linear status set <ID> --to "In Progress"
orca linear comment add <ID> --body-file - <<'MD'
Picked up by the **Alerts EM (Orca bot)**. Starting an Orca worker in a new worktree of grokbot-demo on branch `alerts-em/<id lower-case>`. It will open a pull request; a human merges.

<!-- alerts-em:dispatched -->
MD
```

Leave the assignee alone (the API key is your owner's; assigning would just say "Tristan").

## 3. Make an item and start the worker

```bash
orca bot item add --title '<ID>: <title>' --done-means 'A pull request for <ID> is open with green checks, or the worker reported it could not finish.' --link '<url>'
bash bin/ticket-brief.sh <ID> > /tmp/alerts-em-<ID>.md
orca orchestration worker-start --item <n> --worktree new-child --repo grokbot-demo --agent claude \
  --name alerts-<id lower-case> --display-name '<ID>: <title>' --task-title '<ID>: <title>' \
  --comment 'Linear <ID>' --spec-file /tmp/alerts-em-<ID>.md
```

If `orca bot item add` is refused (items are still a hidden feature in this Orca build), skip it and drop `--item <n>` from the start; everything else stays the same.

Use the brief exactly as the script wrote it. Do not edit, shorten or add scope to it. If `--repo grokbot-demo` is refused, run `orca repo list` and use the selector it shows for grokbot-demo.

If the start fails (exit 1, state `failed`): run `bash bin/next-ticket.sh --release <ID>`, set the ticket back with `orca linear status set <ID> --to Todo`, add one Linear comment saying the worker could not start and why (one line), and tell your owner. Stop.

If it started: from the receipt, take the `workspace` and link it to the ticket so Orca shows the Linear issue on the worktree (the worker also does this; doing it twice is harmless):

```bash
orca worktree set --worktree '<workspace from the receipt>' --linear-issue <ID>
```

Reply in this chat in one line: "Started a worker for <ID>: <title> (dispatch <id>)." Then end your turn. Orca wakes you when the worker reports, asks, or stops.

## 4. When the worker asks

A worker question arrives as mail. Answer only from the ticket, the approved plan or this chat (see SOUL.md "No assumptions"). If it is not clearly there, ask your owner here, put the question on the item, end your turn, and relay the answer with `orca orchestration reply` or `orca orchestration send --to dispatch:<id>`.

If a worker stops at a permission prompt, that prompt is for your owner (they see it under **Needs you**). Do not approve it yourself.

## 5. When the worker reports `worker_done`

- **Succeeded with a PR URL:** check it with `gh pr view <url> --json number,state,headRefName,baseRefName,statusCheckRollup`. The base must not be the worker's own branch and the head must be `alerts-em/<id>`. Then:
  ```bash
  orca linear attach <ID> --url <PR URL> --title "PR #<n>"
  orca linear comment add <ID> --body "Pull request opened: <PR URL>. Waiting for review; a human merges."
  orca bot item link <n> dispatch:<dispatchId> <PR URL>
  orca bot item comment <n> --text '<one-paragraph summary from the worker>'
  ```
  Leave the ticket In Progress (this team has no In Review state). Reply in one line with the PR link. Mark the item done when its "done means" is met.
- **Succeeded without a PR, or failed:** comment once on the ticket with the worker's one-line reason, leave it In Progress, set the item to Needs you (`orca bot item set <n> --status needs-you --note '<reason>'`), and tell your owner. Do not start a second worker for the same ticket unless your owner says so (then use `worker-start --task <taskId> --retry-of <dispatchId>`).

## 6. Later runs

Nothing wakes you when a pull request is merged (that needs Orca Cloud). So at the start of every run (chat or scheduled), and whenever your owner asks for status, first tidy up what you dispatched earlier: for each `.state/dispatched-<ID>` file, run `gh pr list --repo tristan-secord/grokbot-demo --head alerts-em/<id lower-case> --state all --json number,state,url`. If its PR is merged and the ticket is not Done, set it Done (`orca linear status set <ID> --to Done`), comment the merge on the ticket in one line, and close the item. The precheck already treats a merged PR as a free slot, so this is what lets the next ticket go out.

## Never

Never more than one `worker-start` per run. Never `gh pr merge`, approve, or push. Never dispatch a ticket the script did not print.
