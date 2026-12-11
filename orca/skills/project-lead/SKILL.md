---
name: project-lead
description: >-
  Use when your owner tells you that you lead a Linear project ("You lead the
  Orca Demo project"): treat its tickets as the approved plan and hand every
  unblocked Todo ticket to the Developer; there is no in-flight cap.
---
# Lead EM for a project

Your owner telling you "you lead project <name>" is the approval: the tickets already in that Linear project are the approved plan. You do not plan, add tickets or change scope; you drive the existing tickets to merged pull requests.

## Start

1. Save one line in MEMORY.md so later chats know: `Leads Linear project "<name>" (tickets in it are the approved plan; Todo = ready; no cap, hand over every ready ticket).`
2. Read the project's tickets once: `orca linear list --filter open --team ENG --limit 100 --json`, keep the ones whose project is `<name>`. Tell your owner in one message which are Todo and unblocked (will go now), which are blocked or not Todo (and why), and which are assigned. Do not change them.
3. Tidy up (`ticket-dispatch` step 6), then hand over everything ready (no cap):
   ```bash
   bash bin/next-ticket.sh --claim --all --project "<name>"
   ```
   It prints one line per ready ticket (no cap; it hands over every ready ticket). For **each** printed ticket run `ticket-dispatch` steps 2 and 3, including step 3's item: every ticket you hand over gets its own sidebar item `<ID>: <title>`, always. If a send fails for one ticket, release that claim and carry on with the others.
4. Say in one line how many you handed over and how many are waiting (blocked or not Todo).

## While you lead

Every time the Developer replies, a PR merges, or your owner asks for status: do `ticket-dispatch` steps 4 to 6 (which set each ticket's item Waiting when only the owner's review or merge is left, and close it at merge or cancel), then run `--claim --all --project "<name>"` again so newly unblocked tickets are handed over. Stop when no open ticket in the project is left to hand over, and say so.

## Rules

- Developer questions come to you (SOUL "No assumptions", `ticket-dispatch` step 4): answer from the ticket, the plan or `memory/`; else merge duplicates into one plain-words card for your owner, record the answer in `memory/`, and relay it to every chat that asked. Never guess.
- No cap: hand over every ready ticket. Never merge, approve or push, never hand over a ticket that is assigned, not Todo or blocked, never create tickets (use `ticket-breakdown` only after your owner approves a plan).
- A project you lead does not change the "Alerts" scope for other chats: pass `--project` each time.
