---
name: review-boundaries
description: >-
  Use during a review pass to check that services are imported only through
  index.ts and stay inside their contracts.
---
# Review service boundaries

Each service is imported only through `services/<name>/index.ts`. The check is `test/boundaries.test.ts`.

## Blocking

- A file outside `services/<name>/` imports any file under that service other than `index.ts`.
- `services/portfolio` imports market-data or alerts. Portfolio takes quotes in. It does not fetch them.
- `services/alerts` gains behavior that an approved plan in `grokbot/plans/` does not describe.
- A new service has no README, or the README omits the owner bot and the public exports.
- An app or a test reaches into `averageCost.ts`, `fixture/`, or another internal file.

## Non-blocking

- A file inside a service importing another file in the same service.
- An app importing `services/<name>/index.ts`.
- A README typo that does not change the public export list.
