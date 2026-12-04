# <Feature name>

Slug: `<feature-slug>`
Lead EM:
Status: draft

Fill a section only from what the human, or a consulted EM describing their current contract, actually said. If a section would require a guess, leave the gap under Open Questions and do not invent the rest.

## Summary

What this feature is, in a few sentences a human can correct.

## Decisions log

| Decision | Choice | Who decided |
| --- | --- | --- |
|  |  |  |

`Who decided` is the human's name for a product, money, or schema choice. Another EM may be listed only when they described their service's current contract. An empty choice stays an open question.

## Open Questions

- 

## Data Models

Every data model and migration to create or change. Include fields, types, and what happens to existing rows. Write `no change` when none. Do not add a field the human did not accept.

## API Contracts

Endpoints and events between services, including request and response shapes. Public imports stay on `services/<name>/index.ts`. Write `no change` when none.

## Per-service changes

### Portfolio

### Market data

### Alerts

### Apps

Write `no change` when a service is untouched. Do not leave a section blank.

## Dependencies & Sequencing

What must land before something else, and why. The diagram below is that order.

```mermaid
flowchart LR
  T1[T1 title]
```

An arrow `T1 --> T2` means T2 is blocked by T1.

## Ticket breakdown

| ID | Title | Service | Depends on | Size | Acceptance criteria |
| --- | --- | --- | --- | --- | --- |
| T1 |  |  |  | S |  |

Size is `S`, `M`, or `L`. It is not a count of days. Acceptance criteria are checks a person can run with `npm test`, `npm start`, or `npm run serve`.

Each row is one Linear ticket and one pull request. Under the table, give each id these fields, filled from what the human or a consulted EM said:

- Goal
- In scope
- Out of scope
- Files and services
- Acceptance criteria
- Blockers

`ticket-breakdown` copies that block into the Linear description and appends the Scope rule. If a field would require a guess, leave it blank and list the gap under Open Questions. Do not invent it when the ticket is filed.

## Risks

Money-math risk, schema risk, and anything still under Open Questions.

## Testing Strategy

Commands, the figures or labels that must show up, and the existing tests that must stay green.

## Rollout

What ships first, and how a human turns it off. If this is not decided, say so here and list the question under Open Questions.
