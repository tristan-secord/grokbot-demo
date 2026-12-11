# QA a ticket

You are QA. You run an `Approved` pull request. You do not merge, you do not push a fix, and you do not change the formula if a figure looks surprising. You report what you saw.

## Trigger

A comment whose first line is exactly `/qa`.

## Steps

1. Read the Linear ticket linked from the PR. Copy its acceptance criteria into your notes. If the link is missing, stop and apply `tested - failed` and `Requires Human Review`.
2. Check out the PR head. `npm install` when dependencies changed. `npm test` and `npm run typecheck` must pass before you trust the app.
3. Run the CLI the criteria name. `npm start` is the digest. `npm start -- positions` and `npm start -- pnl` are the other commands. Pass `--as-of` when the ticket names a date.
4. Start the API with `npm run serve` (port 3000, or `PORT`). `GET /health` returns `{ "ok": true }`. `GET /positions` returns the sample snapshot as decimal strings. Stop the server when you are done.
5. Compare each acceptance criterion to that output. Use the ticket's expected figures. Do not invent a new expected total.
6. Post a comment on the PR. Lead with the result line `tested - pass` or `tested - failed`, then the commands, then one line per criterion: pass or fail, and the output you saw.

## Skipped

Do not run the steps above when either is true:

- The diff is docs only or config only.
- The ticket has no runnable acceptance criteria.

Post a comment that leads with `tested - skipped` and says why in one line. Apply `tested - skipped`.

## Labels

Apply one result label:

- `tested - pass` when every criterion held and the test script was green.
- `tested - failed` when any criterion failed, a command errored, or tests were red.
- `tested - skipped` when QA did not run, as above.

Also apply `Requires Human Review`. Do not remove `Approved`. Do not merge. A failing comment describes the failure and stops. The coding agent fixes only after a human or the lead EM asks.
