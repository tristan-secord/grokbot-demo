---
name: review-structure
description: Check that code sits where docs/code-structure.md says, including service boundaries.
---

# Review structure

Read `docs/code-structure.md`. Code and files belong where that doc says: which service, which app, where tests, types, and helpers live, and how they are named. The boundary checks below are part of this pass.

## Blocking

- A file is in the wrong place for what it does. Ledger math belongs in `services/portfolio`. Digest signal rules belong in `apps/cli/signals`. A new test belongs in `test/<topic>.test.ts`. Types belong with their owner, as the doc describes.
- A new shared helper is a new top-level package or a new `utils` folder. Helpers live in the owning service, or in `test/helpers.ts` when only tests use them.
- A file outside `services/<name>/` imports any file under that service other than `index.ts`.
- `services/portfolio` imports market-data or alerts. Portfolio takes quotes in. It does not fetch them.
- `services/alerts` gains behavior that an approved plan in `grokbot/plans/` does not describe.
- A new service has no README, or the README omits the owner bot and the public exports.
- An app or a test reaches into `averageCost.ts`, `fixture/`, or another internal file.

## Non-blocking

- A file inside a service importing another file in the same service.
- An app importing `services/<name>/index.ts`.
- A README typo that does not change the public export list.
- A name that matches the surrounding files (`camelCase.ts`, PascalCase types).
