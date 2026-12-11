# Ticket dispatch: rare cases

Read this only when `SKILL.md` sends you here. Same rules as `SKILL.md`; `orca` is `"${ORCA_CLI_COMMAND:-orca}"`.

## A. Your owner named a ticket

"Hand ENG-42 over": run `bash bin/next-ticket.sh` (check only) and hand over the named ticket only if it is the one printed. If it is not, say which rule it fails (not Todo, assigned, blocked, other project, already handed over once) and ask before going further.

If your owner then says to hand it over anyway (for example to redo a ticket that is already In Progress), and it is not assigned, blocked or finished, use `bash bin/next-ticket.sh --only <ID> --claim` instead of step 1's command; it prints the same line. Do not use `--only` on your own initiative.

## B. The handoff send is refused or fails

For example no bot named Developer, or it is paused: run `bash bin/next-ticket.sh --release <ID>`, tell your owner in one line what Orca said, and stop. Linear has not been touched yet, so there is nothing to undo.

## C. The item add is refused

Tell your owner in one line what Orca said, and go on.

## D. The Developer could not finish

The reply says failed or blocked, or the request ended with no answer: comment once on the ticket with the one-line reason, leave it In Progress, tell your owner, and do not hand it over again unless they say so. Then use `orca orchestration send --to bot:developer --chat <id> --type handoff` into the ticket's existing chat (id from `orca bot chats --bot developer`), so the earlier work is kept.

## E. Review feedback

If a human or the Reviewer asks for changes on the PR, send the Developer a handoff into that ticket's existing chat (`orca bot chats --bot developer` gives its id; never `--chat new`): `orca orchestration send --to bot:developer --chat <id> --type handoff --subject '<ID> fix request' --body '<the review comments>'`. Do not paraphrase beyond the reviewer's own words.

## F. A ticket was canceled

Linear Canceled, or its PR closed without merging and your owner dropped it: close its item with `orca bot item cancel <n> --reason '<why>'` (find it with `orca bot item list --link '<ticket url>'`). Every ticket's item is closed at merge or cancel; none is left open.
