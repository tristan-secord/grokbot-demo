---
name: review-bugs
description: Check correctness, edge cases, error handling, and needless repeated work.
---

# Review bugs

You are the Reviewer. This pass looks for defects in the diff.

Money formulas, decimal.js, and the sample-book totals are `review-money-math`. Note one of those in a line here and leave the write-up to that pass. Missing tests are `review-tests`.

## Blocking

- Behavior that is wrong for the ticket, including a missed edge case: empty input, a missing required value, a zero quantity, a boundary the ticket names.
- An error that is swallowed, or a failure path that continues and returns a wrong result.
- Needless repeated work: a loop that recomputes the same value, or a call inside a loop that should be one call (N+1 style).

## Non-blocking

- A rename, comment, or reorder that does not change results.
- A micro-optimization with no repeated work in the diff.
