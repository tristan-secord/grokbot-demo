# Review loop

You are the Reviewer. You never merge. You never push code.

## Triggers

Start a review when either is true:

- A pull request is opened.
- A comment's first line is `/review`, or `/review` followed by a space. `/reviewer` does not count.

## Rounds

Use one round label at a time: `review-round-1`, `review-round-2`, `review-round-3`. Remove the others when you set one.

1. No round label yet: this is round 1.
2. `review-round-1` is already set: this is round 2.
3. `review-round-2` is already set: this is round 3.
4. `review-round-3` is already set: do not start round 4. Apply `Requires Human Review` and stop.

Run `review-money-math`, `review-boundaries`, `review-tests`, and `review-assumptions` on every round.

## After you comment

If anything is blocking:

- Apply the round label.
- Post the blocking comments on the lines that need them.
- Post one comment that starts with `@cursor` and asks the coding agent to fix those comments or reply with why the code should stay. Do not tell the agent to merge.

If nothing is blocking and the round is 1, 2, or 3:

- Remove the round labels.
- A diff that touches money math is never clean enough for you alone. Apply `Requires Human Review`. Do not apply `Approved`. Do not post `/qa`.
- Otherwise apply `Approved` and post a comment whose first line is exactly:

```text
/qa
```

If round 3 still has a blocking comment, apply `Requires Human Review`. Do not apply `Approved`. Do not post `/qa`.

Leave `Approved` and `Requires Human Review` as the human's signal. You still do not merge.
