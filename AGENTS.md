# Coding agents

You implement a ticket. You do not widen it. If you notice other work the ticket does not name, stop and report it to the lead EM. That work is a separate ticket and a separate pull request. Engineering managers plan and delegate. They do not write this code, and you do not take over planning.

`grokbot/bots/` and `grokbot/skills/` are the source of truth for bot descriptions and skills. On every merge to `main`, a sync routine overwrites the live bots from those files. A nightly drift check restores the repo version and reports any differences. Bot memory may evolve; that is state. Durable rules belong in the repo. A bot never edits its own profile, description, title, or skills, or another bot's, directly. A change to instructions or a skill is a pull request against `grokbot/` for human review. Do not put a project, a plan, or a ticket list in those files. Current projects live in `grokbot/projects.md` and `grokbot/plans/`.

## Service boundaries

- `services/portfolio` is trades, positions, and average-cost P&L. The read-only API is `services/portfolio/api.ts`, exported from `services/portfolio/index.ts`.
- `services/market-data` is prices and fixture headlines, including `dailyCloseChange`.
- `services/alerts` is a stub. Do not add behavior there unless the ticket cites an approved plan.
- Import another service only from `services/<name>/index.ts`. `test/boundaries.test.ts` fails the build on a deeper import.
- Apps may import those index files. Apps do not import another service's internal files.

## Money

Do not change average cost, fees, the P&L identity, rounding, or the sample-book totals unless the ticket quotes the formula a human approved. Money is `decimal.js`, not a JavaScript number. Display rounding happens only when formatting.

## Pull request

Use `.github/pull_request_template.md`.

- `Ticket` links the Linear issue.
- `Open questions / answers` is `None.` or a list of questions and the answers you were given. Do not guess a product decision, a formula, or a schema change.
- If you are unsure, even mid-work, stop. Post the question on the pull request or the ticket, tagged for the lead EM, or message the EM. Wait for the answer. The EM answers from the approved plan, or asks the human in a Slack DM when they are not in the Grok Bot chat, and relays what they said.
- Change only the files and behavior the ticket names. One ticket is one pull request.
- Do not merge.

## Review

Read `grokbot/skills/` before you push, especially `review-structure.md`, `review-simplicity.md`, `review-bugs.md`, `review-architecture.md`, `review-money-math.md`, `review-tests.md`, and `review-assumptions.md`. Those checklists are what the Reviewer blocks on.

When a comment starts with `@cursor`, fix the blocking comments or reply on the PR with why the code should stay. Do not start a new product behavior in that reply.
