# Coding agents

You implement one ticket. Do not widen it.

## Service boundaries

- `services/portfolio` is trades, positions, and average-cost P&L. The read-only API is `services/portfolio/api.ts`, exported from `services/portfolio/index.ts`.
- `services/market-data` is prices and fixture headlines, including `dailyCloseChange`.
- `services/alerts` is a stub. Do not add behavior there.
- Import another service only from `services/<name>/index.ts`. `test/boundaries.test.ts` fails the build on a deeper import.
- Apps may import those index files. Apps do not import another service's internal files.

## Money

Do not change average cost, fees, the P&L identity, rounding, or the sample-book totals unless the ticket states the rule. Money is `decimal.js`, not a JavaScript number. Display rounding happens only when formatting.

## Pull request

- Work on your own branch and open a pull request against `harness-test`. Never target `main`. Do not push directly to `harness-test` or `main`, and do not merge.
- Use `.github/pull_request_template.md`. `Ticket` links the Linear issue.
- Before you open the pull request, run `npm run typecheck` and `npm test` and make sure both pass.
- If the ticket leaves a product decision open, say so in `Open questions / answers` instead of guessing.
