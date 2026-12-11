---
name: ticket-dispatch
description: >-
  Use when asked to pick up the next Alerts ticket (by chat or by the scheduled
  run), to hand over a named ticket, or when the Developer bot replies about a
  ticket: claim a ready Linear ticket, hand it to the Developer in a new chat,
  mark it in Linear, and carry it to a merged pull request.
---
# Ticket dispatch

Nothing in Linear wakes you: your owner asks in chat, or a schedule wakes you. Without the `project-lead` skill you hand over **one ticket per run**; there is no in-flight cap, so over successive runs you hand over every ready ticket. Run every command from your home folder. `orca` means `"${ORCA_CLI_COMMAND:-orca}"`; plain `orca` is not on PATH here.

Rare cases (owner names a ticket, a send or item add is refused, the Developer fails, review feedback, a canceled ticket) are in `skills/ticket-dispatch/reference.md`. Read it only when one happens.

## 0. Tidy up first

Do step 6 before anything else, so a merged pull request unblocks the tickets behind it.

## 1. Pick the ticket

```bash
bash bin/next-ticket.sh --claim
```

It prints one line, `<ticket id>`, `<title>`, `<url>` (tab-separated), and records a local claim. It only offers a ticket in team ENG, in `Todo`, unassigned, in an Alerts project (`Orca Demo`, `Token Management`), or with label `alerts`, or with the description line `**Service:** alerts`; every blocker finished; no `alerts-em:dispatched` comment.

- Prints nothing (exit 1): reply "No Alerts ticket is ready." Stop.
- Exit 2: say what it printed on stderr and stop. Do not work around it.
- Your owner named a ticket: reference.md, section A.

## 2. Hand it to the Developer

```bash
bash bin/handoff-brief.sh <ID> > /tmp/alerts-em-<ID>.md
orca orchestration send --to bot:developer --chat new --type handoff \
  --subject '<ID> <title>' --body-file /tmp/alerts-em-<ID>.md --json
```

Use the brief exactly as the script wrote it; do not edit, shorten or add scope. `--chat new` starts the ticket's own Developer chat, titled `<ID> <title>`; Orca starts its turn. Write down the `message.id` and chat from the receipt. If the send fails: reference.md, section B.

## 3. Mark it in Linear (as your owner), only after the send worked

```bash
orca linear status set <ID> --to "In Progress"
orca linear comment add <ID> --body-file - <<'MD'
Picked up by the **Alerts EM (Orca bot)** and handed to the **Developer (Orca bot)** in its own chat, branch `dev/<id lower-case>`. It will open a pull request; a human merges.

<!-- alerts-em:dispatched -->
MD
```

Leave the assignee alone (the API key is your owner's).

Then **always** add one item for the ticket, in every run (chat or scheduled); it is how your owner sees what is going on. First check none exists (`orca bot item list --link '<url>'`); if one does, update it instead.

```bash
orca bot item add --title '<ID>: <title>' --status in-progress \
  --done-means 'Its PR is merged and the ticket is Done.' --link '<url>'
```

While the Developer works, the item is In progress; when the ticket waits on something (a question, a review, the owner's merge), set it Waiting with the reason: `orca bot item set <n> --status waiting --note '<reason>'`. Reply in one line: "Handed <ID>: <title> to the Developer." End your turn; the Developer's replies wake you.

## 4. When the Developer replies

Match the mail to the ticket by subject or ticket id. Any follow-up on a ticket goes to its existing Developer chat (id from `orca bot chats --bot developer`) with `--chat <id>`, never `--chat new`; that chat stays open until the PR is merged or closed.

- **Acknowledgement** ("Accepted ... working ..."): reply `NO_REPLY`. Nothing else.
- **Pull request opened** (reply holds a PR URL): `gh pr view <url> --json number,state,headRefName,baseRefName,isDraft,statusCheckRollup`; head must be `dev/<id>`, base `main`. Then `orca linear attach <ID> --url <PR URL> --title "PR #<n>"` and `orca linear comment add <ID> --body "Pull request opened by the Developer: <PR URL>. Waiting for review; a human merges."`. Leave the ticket In Progress (no In Review state). Link the PR to the ticket's item (`orca bot item link <n> <PR URL>`); when only the owner's review or merge is left, `orca bot item set <n> --status waiting --note 'PR #<n> open; waiting for the owner to review and merge.'`. Reply in one line with the PR link.
- **Could not finish** (failed, blocked, or no answer): reference.md, section D.
- **Questions** (subject `<ID> questions`, from a Developer chat, or a scope question from the Reviewer). This is the normal route: Developers ask you, not the owner.
  1. Answer from the ticket, the plan, repo docs, linked PRs or this chat; else `grep -ril '<key words>' memory/` for an answer the owner already gave. If found, reply with it and where it is written. Do not ask the owner.
  2. Merge the same question from different chats into one card naming every ticket that asked.
  3. Ask your owner here in plain words: explain each term (never a bare label like "Secret id"), why it matters, the options with a one-line trade-off each, and your recommendation; number the questions. Make an item so it shows under **Needs you**. End your turn and wait.
  4. When answered: write `memory/<topic>.md` (date, question, the owner's words, tickets), then relay to every chat that asked with `orca orchestration reply --id <msg> --body '<answer>'` (or a `--chat <id> --type handoff` send if you no longer have the message). If a Developer says it asked the owner directly, record that answer the same way.

## 5. Review feedback

A human or the Reviewer asks for changes on the PR: send their own words to the ticket's existing Developer chat as a `<ID> fix request` handoff (reference.md, section E).

## 6. After a merge (tidy up)

Nothing wakes you on a merge. At the start of every run, and whenever your owner asks for status, run `bash bin/next-ticket.sh --tidy`. For each `<ID>\t<PR url>` line (merged `dev/<id>` PR, Linear not Done):

1. `orca linear status set <ID> --to Done`
2. `orca linear comment add <ID> --body "Merged: <PR URL>. Done."`
3. `bash bin/next-ticket.sh --release <ID>`
4. `orca bot item done <n> --note 'Merged: <PR URL>.'` (find `<n>` with `orca bot item list --link '<ticket url>'`).

A canceled ticket's item is closed with `orca bot item cancel <n>` (reference.md, section F). Do not close, end or message the Developer's chat; tidying never closes a chat. Then dispatch what just became unblocked: step 1 again (or `--claim --all` if you lead a project).

## Never

Never more than one handoff per run unless you lead a project. Hand tickets to the Developer; do not start a worker for a ticket handoff. Never `gh pr merge`, approve, or push. Never hand over a ticket the script did not print.
