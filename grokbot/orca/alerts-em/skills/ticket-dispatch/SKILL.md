---
name: ticket-dispatch
description: >-
  Use when asked to pick up the next Alerts ticket (by chat or by the scheduled
  run), to hand over a named ticket, or when the Developer bot replies about a
  ticket: claim a ready Linear ticket, hand it to the Developer in a new chat,
  mark it in Linear, and carry it to a merged pull request.
---
# Ticket dispatch

Orca Cloud is not connected here, so a Linear ticket moving to Todo cannot wake you. Your owner asks in chat, or a schedule wakes you. Without the `project-lead` skill you hand over **one ticket per run**; never more than 3 in flight.

Run every command from your home folder. `orca` below means the Orca CLI exactly as your Orca rules write it (`"${ORCA_CLI_COMMAND:-orca}"`); on this server plain `orca` is not on PATH.

## 0. Tidy up first

Do step 6 below before anything else, so a merged pull request frees its slot and unblocks the tickets behind it.

## 1. Pick the ticket

```bash
bash bin/next-ticket.sh --claim
```

It prints one line, `<ticket id>`, `<title>`, `<url>` (tab-separated), and records a local claim so the next run does not take the same ticket. It only offers a ticket in team ENG, in `Todo`, unassigned, in an Alerts project (`Position Alerts`, `Orca Demo`), or with label `alerts`, or with the description line `**Service:** alerts`; every blocker finished; no `alerts-em:dispatched` comment. It refuses when 3 tickets are already in flight.

- Prints nothing (exit 1): reply "No Alerts ticket is ready." plus, if stderr named the in-flight cap, which tickets are in flight. Stop.
- Exit 2: say what it printed on stderr and stop. Do not work around it.
- Your owner named a ticket ("Hand ENG-42 over"): run `bash bin/next-ticket.sh` (check only) and hand over the named ticket only if it is the one printed. If it is not, say which rule it fails (not Todo, assigned, blocked, other project, already handed over once) and ask before going further. If your owner then says to hand it over anyway (for example to redo a ticket that is already In Progress), and it is not assigned, blocked or finished, use `bash bin/next-ticket.sh --only <ID> --claim` instead of step 1's command; it prints the same line. Do not use `--only` on your own initiative.

## 2. Hand it to the Developer

```bash
bash bin/handoff-brief.sh <ID> > /tmp/alerts-em-<ID>.md
orca orchestration send --to bot:developer --chat new --type handoff \
  --subject '<ID> <title>' --body-file /tmp/alerts-em-<ID>.md --json
```

Use the brief exactly as the script wrote it; do not edit, shorten or add scope. `--chat new` starts a new chat on the Developer for this ticket, titled from the subject (you will see it as `<ID> <title>` in the Developer's tab bar); Orca starts its turn by itself. Write down the `message.id` and chat from the receipt.

If the send is refused or fails (for example no bot named Developer, or it is paused): run `bash bin/next-ticket.sh --release <ID>`, tell your owner in one line what Orca said, and stop. Linear has not been touched yet, so there is nothing to undo.

## 3. Mark it in Linear (as your owner), only after the send worked

```bash
orca linear status set <ID> --to "In Progress"
orca linear comment add <ID> --body-file - <<'MD'
Picked up by the **Alerts EM (Orca bot)** and handed to the **Developer (Orca bot)** in its own chat, branch `dev/<id lower-case>`. It will open a pull request; a human merges.

<!-- alerts-em:dispatched -->
MD
```

Leave the assignee alone (the API key is your owner's). Optionally add an item for the ticket (`orca bot item add --title '<ID>: <title>' --done-means 'Its PR is merged and the ticket is Done.' --link '<url>'`); skip it if refused. Reply in this chat in one line: "Handed <ID>: <title> to the Developer." Then end your turn. The Developer's replies wake you.

## 4. When the Developer replies

The reply arrives as mail with the answer view. Match it to the ticket by the subject or ticket id.

- **Acknowledgement** ("Accepted ... working ..."): reply `NO_REPLY`. Nothing else.
- **Pull request opened** (reply holds a PR URL): check it with `gh pr view <url> --json number,state,headRefName,baseRefName,isDraft,statusCheckRollup`. The head must be `dev/<id>` and the base `main`. Then:
  ```bash
  orca linear attach <ID> --url <PR URL> --title "PR #<n>"
  orca linear comment add <ID> --body "Pull request opened by the Developer: <PR URL>. Waiting for review; a human merges."
  ```
  Leave the ticket In Progress (this team has no In Review state). Reply in one line with the PR link.
- **Developer could not finish** (reply says failed/blocked, or the request ended with no answer): comment once on the ticket with the one-line reason, leave it In Progress, tell your owner, and do not hand it over again unless they say so (then use `orca orchestration send --to bot:developer --chat <id> --type handoff` into the same chat if it is still open, so the earlier work is kept).
- **A question from the Developer** (rare; it normally asks your owner in its own chat): answer only from the ticket, the plan or this chat. If it is not clearly there, ask your owner here, wait, and relay with `orca orchestration reply --id <msg> --body '<answer>'`.

## 5. Review feedback

If a human or the Reviewer asks for changes on the PR, send the Developer a handoff into that ticket's chat (`orca bot chats --bot developer` gives its id): `orca orchestration send --to bot:developer --chat <id> --type handoff --subject '<ID> fix request' --body '<the review comments>'`. Do not paraphrase beyond the reviewer's own words.

## 6. After a merge (tidy up)

Nothing wakes you when a pull request is merged (that needs Orca Cloud). So at the start of every run (chat or scheduled), and whenever your owner asks for status:

```bash
bash bin/next-ticket.sh --tidy
```

For each `<ID>\t<PR url>` line (a ticket whose `dev/<id>` pull request is merged, but Linear is not Done):

1. `orca linear status set <ID> --to Done`
2. `orca linear comment add <ID> --body "Merged: <PR URL>. Done."`
3. `bash bin/next-ticket.sh --release <ID>` (frees the claim) and close its item if you made one.

Then dispatch what just became unblocked: run step 1 again (or `--claim --all` if you lead a project).

## Never

Never more than one handoff per run unless you lead a project. Never `worker-start`. Never `gh pr merge`, approve, or push. Never hand over a ticket the script did not print.
