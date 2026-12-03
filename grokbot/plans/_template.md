# <Feature name>

Slug: `<feature-slug>`
Lead EM:
Status: draft

## Summary

What this feature is, in a few sentences a human can correct. No unstated product choices.

## Decisions log

| Decision | Choice | Who decided |
| --- | --- | --- |
|  |  |  |

`Who decided` is the human's name for a product, money, or schema choice. Another EM may be listed only when they described their service's current contract. An empty choice stays an open question. It is not an assumption.

## Open questions

- 

## Per-service changes

### Portfolio

### Market data

### Alerts

### Apps

Write "no change" when a service is untouched. Do not leave a section blank.

## Interfaces and contracts

Public exports, request and response shapes, and what other services may call. Paths are `services/<name>/index.ts` only.

## Ticket breakdown

| ID | Title | Service | Depends on | Size | Acceptance criteria |
| --- | --- | --- | --- | --- | --- |
| T1 |  |  |  | S |  |

Size is `S`, `M`, or `L`. It is not a count of days. Acceptance criteria are checks a person can run with `npm test`, `npm start`, or `npm run serve`.

## Dependency graph

```mermaid
flowchart LR
  T1[T1 title]
```

An arrow `T1 --> T2` means T2 is blocked by T1.

## Risks

Include money-math risk, schema risk, and anything a human still has to decide.

## Test plan

Commands and the figures or labels that must show up. Name the existing tests that must stay green.
