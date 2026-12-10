---
name: ticket-dispatch
description: >-
  Use when asked to pick up the next Alerts ticket (by chat or by the scheduled
  run), to hand over a named ticket, or when the Developer bot replies about a
  ticket: claim a ready Linear ticket, hand it to the Developer in a new chat,
  mark it in Linear, and carry it to a merged pull request.
---
# Ticket dispatch

Orca Cloud is not connected here, so a Linear ticket moving to Todo cannot wake you. Your owner asks in chat, or a schedule wakes you. Without the `project-lead` skill you hand over **one ticket per run**; never more than 3 in flight. Run every command from your home folder. `orca` below means the Orca CLI exactly as your Orca rules write it (`"${ORCA_CLI_COMMAND:-orca}"`); on this server plain `orca` is not on PATH.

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

This chat is the ticket's **EM trigger chat** (the `escalation` skill): owner questions for the ticket are raised here, also when an automation started this chat. Get its id first: it is the row `orca bot chats` marks as this chat.

```bash
bash bin/handoff-brief.sh <ID> <this chat's id> > /tmp/alerts-em-<ID>.md
orca orchestration send --to bot:developer --chat new --type handoff \
  --subject '<ID> <title>' --body-file /tmp/alerts-em-<ID>.md --json
```

The brief carries the EM chat id, so the Developer sends questions and forwards owner answers to this chat. Use the brief exactly as the script wrote it; do not edit, shorten or add scope. `--chat new` starts a new chat on the Developer for this ticket, titled from the subject (you will see it as `<ID> <title>` in the Developer's tab bar); Orca starts its turn by itself. Write down the `message.id` and chat from the receipt.

If the send is refused or fails (for example no bot named Developer, or it is paused): run `bash bin/next-ticket.sh --release <ID>`, tell your owner in one line what Orca said, and stop. Linear has not been touched yet, so there is nothing to undo.

## 3. Mark it in Linear (as your owner), only after the send worked

```bash
orca linear status set <ID> --to "In Progress"
orca linear comment add <ID> --body-file - <<'MD'
Picked up by the **Alerts EM (Orca bot)** and handed to the **Developer (Orca bot)** in its own chat, branch `dev/<id lower-case>`. It will open a pull request; a human merges.

EM chat: `<this chat's id>` (questions for the owner about this ticket are raised there)

<!-- alerts-em:dispatched -->
MD
```

Leave the assignee alone (the API key is your owner's).

Then **always** add one item for the ticket, in every run (chat or scheduled); it is how your owner sees what is going on in the sidebar. First check none exists (`orca bot item list --link '<url>'`); if one does, update it instead of adding a second.

```bash
orca bot item add --title '<ID>: <title>' --status in-progress \
  --done-means 'Its PR is merged and the ticket is Done.' --link '<url>'
```

If the add is refused, tell your owner in one line what Orca said. While the Developer works, the item is In progress; when the ticket waits on something (a question, a review, the owner's merge), set it Waiting with the reason: `orca bot item set <n> --status waiting --note '<reason>'`. Reply in this chat in one line: "Handed <ID>: <title> to the Developer." Then end your turn. The Developer's replies wake you.

## 4. When the Developer replies

The reply arrives as mail with the answer view. Match it to the ticket by the subject or ticket id. Any follow-up on a ticket (fix request, owner answer, new instruction) goes to that ticket's existing Developer chat (id from `orca bot chats --bot developer`) with `--chat <id>`, never `--chat new`; that chat stays open until the PR is merged or closed.

- **Acknowledgement** ("Accepted ... working ..."): reply `NO_REPLY`. Nothing else.
- **Pull request opened** (reply holds a PR URL): check it with `gh pr view <url> --json number,state,headRefName,baseRefName,isDraft,statusCheckRollup`. The head must be `dev/<id>` and the base `main`. Then `orca linear attach <ID> --url <PR URL> --title "PR #<n>"` and `orca linear comment add <ID> --body "Pull request opened by the Developer: <PR URL>. Waiting for review; a human merges."`. Leave the ticket In Progress (this team has no In Review state). Link the PR to the ticket's item (`orca bot item link <n> <PR URL>`, item found with `orca bot item list --link '<ticket url>'`); when the only thing left is the owner's review or merge, set it Waiting with a note: `orca bot item set <n> --status waiting --note 'PR #<n> open; waiting for the owner to review and merge.'`. Reply in one line with the PR link.
- **Developer could not finish** (reply says failed/blocked, or the request ended with no answer): comment once on the ticket with the one-line reason, leave it In Progress, tell your owner, and do not hand it over again unless they say so (then use `orca orchestration send --to bot:developer --chat <id> --type handoff` into the ticket's existing chat, so the earlier work is kept).
- **Questions** (subject `<ID> questions`, from a Developer chat, or a scope question from the Reviewer). This is the normal route: Developers ask you, not the owner. They arrive in the ticket's EM trigger chat (the `escalation` skill); if one reaches another of your chats, forward it there in one line (`orca orchestration send --to "bot:Orca EM" --type handoff --chat <trigger chat id>`) and handle it there. Follow SOUL "No assumptions":
  1. Answer from the ticket, the plan, repo docs, linked PRs or this chat; else search `memory/` for an answer the owner already gave. If found, reply with it and where it is written. Do not ask the owner.
  2. Merge the same question from different Developer chats into one card naming every ticket that asked.
  3. Ask your owner in the ticket's EM trigger chat, never in your Home Chat, in plain words: explain each term (never a bare jargon label like "Secret id"), give the options with a one-line trade-off each and your recommendation. Always set the ticket's item to Needs you (`orca bot item set <n> --status needs-you --comment '<context>' --ask '<question>' --option ...`), also in a chat an automation started, so the question is visible even if nobody reads the chat. End your turn and wait.
  4. When answered (here, or forwarded here from a chat where the owner answered by mistake): write it to `memory/<topic>.md` (date, question, the owner's words, tickets), then relay it to every chat that asked with `orca orchestration reply --id <msg> --body '<answer>'`.

## 5. Review feedback

If a human or the Reviewer asks for changes on the PR, send the Developer a handoff into that ticket's existing chat (`orca bot chats --bot developer` gives its id; never `--chat new`): `orca orchestration send --to bot:developer --chat <id> --type handoff --subject '<ID> fix request' --body '<the review comments>'`. Do not paraphrase beyond the reviewer's own words.

## 6. After a merge (tidy up)

Nothing wakes you when a pull request is merged (that needs Orca Cloud). So at the start of every run (chat or scheduled), and whenever your owner asks for status, run `bash bin/next-ticket.sh --tidy`. For each `<ID>\t<PR url>` line (a ticket whose `dev/<id>` pull request is merged, but Linear is not Done): `orca linear status set <ID> --to Done`, then `orca linear comment add <ID> --body "Merged: <PR URL>. Done."`, then `bash bin/next-ticket.sh --release <ID>` (frees the claim), then close the ticket's item: find it with `orca bot item list --link '<ticket url>'` (the run may be in a new chat) and run `orca bot item done <n> --note 'Merged: <PR URL>.'`. If a ticket was canceled instead (Linear Canceled, or its PR closed without merging and your owner dropped it), close its item with `orca bot item cancel <n> --reason '<why>'`. Every ticket's item is closed at merge or cancel; none is left open. Do not close, end or message the Developer's chat for it; tidying never closes a chat. Then dispatch what just became unblocked: run step 1 again (or `--claim --all` if you lead a project).

## Never

Never more than one handoff per run unless you lead a project. Hand tickets to the Developer; do not start a worker for a ticket handoff. Never `gh pr merge`, approve, or push. Never hand over a ticket the script did not print.
