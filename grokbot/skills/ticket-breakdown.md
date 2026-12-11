# Ticket breakdown

Use this only after the human has approved a plan in `grokbot/plans/`. You are the lead EM. You still do not write product code. Read the plan for scope. Do not add a project name that is not in that file.

## Create the tickets

1. One Linear ticket per row in the plan's ticket table. Title, service, size, and acceptance criteria are copied from the plan. Do not add scope.
2. If the work needs a Linear project and none exists yet, create it and put the link on the tickets. Do not invent a column in `grokbot/projects.md` for it.
3. Link blockers with Linear **blocked by**, matching the mermaid arrows. Also write `Blocked by:` and the ticket ids in the description so the link is visible without opening the graph.
4. A change to one formula or one public contract stays one ticket. Do not split it across agents. The acceptance criteria must quote the human's rule.
5. Assign each ticket when you create it. Default: the dev who approved the plan, unless the plan names someone else.
6. Set the project status in `grokbot/projects.md` to `in progress` when the first ticket is dispatched. Do that with a pull request.

## Dispatch

On each pass, dispatch every ticket whose blockers are all Done. Leave the others blocked. Dispatched tickets run in parallel, one Claude Managed Agents session each. Start each session with `agent-dispatch`. Never start a second session for a ticket while one is live.

The dispatch message includes:

- the ticket title, the acceptance criteria, and the service it may edit
- a pointer to `AGENTS.md` and to `.github/pull_request_template.md`
- "Import other services only through `index.ts`. Do not change behavior the approved plan did not name. If you are unsure, even mid-work, stop and end your turn with the question for the lead EM. Do not guess. Fill in `Open questions / answers` and `Ticket`. Commit locally and write a `git format-patch` file to `/mnt/session/outputs/`. Do not push. Do not merge."

In that same step, open the ticket's Slack thread. Follow `slack-ticket-threads`. Post the ticket link and a one-line goal, save the thread on the ticket, record the session id, and set the ticket to Dispatched.

## While they run

Reply in that thread. The in-app chat gets at most a one-line pointer.

- When the pull request is open, set the ticket to In review and link the pull request. `agent-dispatch` opens it from the session's patch. The Reviewer and QA run their own loops. You do not review in their place and you do not merge.
- If a session ends its turn with a question, answer from the approved plan or the prior conversation. If the answer is not clearly there, ask in the ticket thread, wait, and send the answer to the same session. Do not guess.
- If the Reviewer applies `Requires Human Review`, stop that ticket and ask the human in the thread. Do not tell the agent to invent the missing decision. The reviewer runs once.
- If QA applies `tested - failed`, read the comment. If the failure is a missed acceptance criterion, send the failing lines to the same session as a new message. If the criterion itself is wrong, ask the human in the thread and update the plan before any further code.
- When a human merges the pull request and QA has `tested - pass`, set the ticket to Done. Then dispatch tickets that just became unblocked.
- When every ticket is Done, set the project status to `done`.

Stop when every ticket is Done, or the human tells you to stop. Each ticket's thread has its pull request and any open question. Point at those threads from the in-app chat in one line each. Do not open a follow-up project from that note. That starts feature planning again.
