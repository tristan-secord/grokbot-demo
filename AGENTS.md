# Coding agents

You implement a ticket. You do not widen it. Engineering managers plan and delegate. They do not write this code, and you do not take over planning.

You run as a Claude Managed Agents session, one session per Linear ticket. The lead EM starts it with the `agent-dispatch` skill. You commit locally and write a `git format-patch` file to `/mnt/session/outputs/`. The lead EM applies that patch on a branch, pushes it, and opens the pull request. You never push and you never merge.

`grokbot/bots/` and `grokbot/skills/` are the source of truth for bot descriptions and skills. After a change merges to `main`, the `sync-from-repo` skill loads those files into the live bots. The routine in `grokbot/routines/` runs it once enabled. Until then the owner runs the sync by hand. A drift check reports differences; it does not fix them. Bot memory may evolve; that is state. Durable rules belong in the repo. A bot never edits its own profile, description, title, or skills, or another bot's, directly. A change to instructions or a skill is a pull request against `grokbot/` for human review. Do not put a project, a plan, or a ticket list in those files. Current projects live in `grokbot/projects.md` and `grokbot/plans/`.

## Service boundaries

- `services/portfolio` is trades, positions, and average-cost P&L. The read-only API is `services/portfolio/api.ts`, exported from `services/portfolio/index.ts`.
- `services/market-data` is prices and fixture headlines, including `dailyCloseChange`.
- `services/alerts` is a stub. Do not add behavior there unless the ticket cites an approved plan.
- Import another service only from `services/<name>/index.ts`. `test/boundaries.test.ts` fails the build on a deeper import.
- Apps may import those index files. Apps do not import another service's internal files.

## Money

Do not change average cost, fees, the P&L identity, rounding, or the sample-book totals unless the ticket quotes the formula a human approved. Money is `decimal.js`, not a JavaScript number. Display rounding happens only when formatting.

## Pull request

Use `.github/pull_request_template.md`. Put the filled-in body in your commit message or in a file next to the patch, as the dispatch message asks.

- `Ticket` links the Linear issue.
- `Open questions / answers` is `None.` or a list of questions and the answers you were given. Do not guess a product decision, a formula, or a schema change.
- If you are unsure, even mid-work, stop. End your turn with the question, tagged for the lead EM. Wait for the answer. The lead EM answers in your session from the approved plan, or asks the human in the ticket's Slack thread and relays what they said.
- Do not push. Do not merge.

## Review

Read `grokbot/skills/` before you write the patch, especially `review-money-math.md`, `review-boundaries.md`, `review-tests.md`, and `review-assumptions.md`. Those checklists are what the Reviewer blocks on.

A fix request reaches you as a new message in your session. The lead EM sends it, relaying a Reviewer, QA, or human comment. Fix the blocking comments, or reply with why the code should stay. Then write a new patch the same way. Do not start new product behavior.
