---
name: review-assumptions
description: Check the pull request for guessed decisions and a filled-in template.
---

# Review open questions

The pull request template has `Open questions / answers` and `Ticket`. Read both. A guess is blocking. An unanswered question belongs in that section, not in the code as a silent choice.

Work the ticket does not name is `review-simplicity`. This pass is guesses, the template, and whether the named acceptance criteria hold.

## Blocking

- `Open questions / answers` is missing.
- The section states a money formula, a product rule, a threshold, an order size, or a schema as if it were decided, and the approved plan or the human did not say it.
- The worker continued past a gap instead of asking the lead EM.
- The change implements a Linear ticket and `Ticket` has no link.
- Product code was written by an engineering manager. EMs plan and delegate. Send it back.
- The pull request misses an acceptance criterion the ticket names.

## Non-blocking

- The section says `None.` and the diff matches the approved plan.
- A listed question is still open and the diff does not depend on a guessed answer.
- An answer in the section quotes the plan or the human, and names who answered.
- A plan pull request uses `Ticket: none` because tickets are not created yet.
