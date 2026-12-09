---
name: review-assumptions
description: >-
  Use during a review pass to check Open questions / answers and the Ticket link
  for guesses or missing decisions.
---
# Review open questions

The pull request template has `Open questions / answers` and `Ticket`. Read both. A guess is blocking. An unanswered question belongs in that section, not in the code as a silent choice.

If you cannot tell the ticket's scope or intent, and the ticket, plan, docs and linked PRs do not say, send all your questions in one message to the EM (`orca orchestration send --to "bot:Orca EM" --type question --subject '<ticket id> questions'`) and wait for its answer. Do not guess and do not ask the owner first.

## Blocking

- `Open questions / answers` is missing.
- The section states a money formula, a product rule, a threshold, an order size, or a schema as if it were decided, and the approved plan or the human did not say it.
- The worker continued past a gap instead of asking the lead EM (questions go Developer → EM → owner).
- The change implements a Linear ticket and `Ticket` has no link.
- Product code was written by an engineering manager. EMs plan and delegate. Send it back.
- The ticket's acceptance criteria are not what the PR does.

## Non-blocking

- The section says `None.` and the diff matches the approved plan.
- A listed question is still open and the diff does not depend on a guessed answer.
- An answer in the section quotes the plan or the human, and names who answered.
- A plan pull request uses `Ticket: none` because tickets are not created yet.
