---
name: review-tests
description: >-
  Use during a review pass to check that tests and typecheck pass and existing
  assertions kept their meaning.
---
# Review tests

`npm test` and `npm run typecheck` are the bar. You do not run them on this server. CI runs them, so read the result with `gh pr checks <n>` (and `gh run view <id> --log-failed` for a failure). Existing tests keep their meaning: same figures, same rejections, same digest signals.

## Blocking

- An existing assertion changed meaning and the PR does not say why the old expectation was wrong.
- Behavior changed and no test fails if the new behavior is removed.
- A money-math change does not add a test that would fail on the old formula.
- `test/invariants.test.ts` or `test/averageCost.test.ts` lost a case.
- CI is red, still running, or missing, so the PR has no test result at its head commit. Say which in the summary. Do not guess that it passes.
- A test imports a service internal. Point it at `index.ts`.

## Non-blocking

- A clearer test name with the same expectation.
- Extra cases that do not loosen an old one.
- The order of cases inside a file.
