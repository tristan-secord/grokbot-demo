---
name: review-money-math
description: Check average cost, fees, the P&L identity, rounding, and sample-book totals.
---

# Review money math

General logic bugs are `review-bugs`. This pass is the money rules. The Reviewer does not approve a money-math diff alone.

Compare the diff to the cost-basis rules in the root README. The identity for each account and symbol is:

```text
realized P&L + unrealized P&L = market value + sell proceeds - buy cost
```

Buy fees add to basis. Sell fees reduce proceeds. A partial sell does not change average cost. A full exit clears the remaining basis. The sample book on 2026-12-01 is market value $63,180.00, cost $56,600.00, realized $200.00, unrealized $6,580.00.

## Blocking

- Average cost, fees, the identity above, allocation, or display rounding changed, and the PR does not quote a human decision that names the new rule.
- Money or share counts use a JavaScript number instead of `decimal.js`.
- A signal threshold or a comparison uses a cent-rounded figure instead of the unrounded decimal.
- The sample-book totals move and the PR does not show the arithmetic that produces the new totals.
- An oversell is accepted, or a failed oversell changes a later valuation.
- A full exit leaves a leftover cost basis.
- You are the Reviewer and the diff touches this math. Do not apply `Approved`. Apply `Requires Human Review`, even when the tests pass. You do not approve money math alone.

## Non-blocking

- Comments, names, or markdown that do not change a figure.
- A new test that locks the current identity.
- Formatting of a decimal that still round-trips the same value.
