# Review assumptions

The pull request template has `Assumptions made` and `Ticket`. Read both.

## Blocking

- `Assumptions made` is missing.
- An assumption chooses a money formula, a product rule, a threshold, an order size, or a schema. That is a decision for the human. Apply `Requires Human Review` and do not apply `Approved`.
- The change implements a Linear ticket and `Ticket` has no link.
- Product code was written by an engineering manager. EMs plan and delegate. Send it back.
- The ticket's acceptance criteria are not what the PR does.

## Non-blocking

- The section says `None.`
- A listed assumption is a small implementation choice (a file name, a private helper) and does not change a contract.
- A plan pull request uses `Ticket: none` because tickets are not created yet.
