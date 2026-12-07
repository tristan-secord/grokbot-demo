---
name: review-tests
description: Check that tests still mean the same thing and that the change is covered.
---

# Review tests

A wrong result is `review-bugs`. This pass is whether the tests still mean what they meant, and whether the new behavior has a test.

`npm test` and `npm run typecheck` are the bar. Existing tests keep their meaning: same figures, same rejections, same digest signals.

## Blocking

- An existing assertion changed meaning and the PR does not say why the old expectation was wrong.
- Behavior changed and no test fails if the new behavior is removed.
- A money-math change does not add a test that would fail on the old formula.
- `test/invariants.test.ts` or `test/averageCost.test.ts` lost a case.
- CI is red, or the PR did not run the tests.
- A test imports a service internal. Point it at `index.ts`.

## Non-blocking

- A clearer test name with the same expectation.
- Extra cases that do not loosen an old one.
- The order of cases inside a file.
