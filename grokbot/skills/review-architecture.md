---
name: review-architecture
description: Check the diff against the architecture page named in grokbot/README.md.
---

# Review architecture

You are the Reviewer. This pass checks the diff against the high-level architecture. It does not invent an architecture the page does not state.

## Read the setting

In `grokbot/README.md`, find the line that starts with `Architecture doc:`. The value is the rest of that line, trimmed.

- If the value is `TBD (Notion URL)`, or it does not start with `http://` or `https://`, write `Architecture doc is TBD. Skipped this pass.` Do not infer rules from the repo or from memory.
- Otherwise fetch that URL with the Notion connector.

If the page cannot be read (missing, unauthorized, empty, or the connector returns an error), write `Architecture doc could not be read. Skipped this pass.` Quote the error in one line. Do not invent the rules.

If the page loads and it has no section titled `Architecture rules a reviewer should check`, write `Architecture doc has no reviewer rule list. Skipped this pass.` Do not treat the rest of the page as a checklist you make up.

## What to check

Read that section on the page you fetched. Check the diff against each numbered rule. Use the list on the page, not a copy from an earlier read.

A skipped pass is not a pass and not a failure. Do not apply `Approved` or `Requires Human Review` from this pass alone. The other passes still run.

## Blocking

- The diff breaks a rule in that list.
- A money rule (decimal.js, display rounding, average cost, the P&L identity, sample-book totals) overlaps `review-money-math`. Note the broken rule in one line. Leave the formula write-up to that pass.
- An import path or file-placement rule overlaps `review-structure`. Note the broken rule in one line. Leave the placement write-up to that pass.

## Non-blocking

- A rule that does not apply to this diff. Say `n/a`.
- Prose on the page that describes current behavior the diff does not touch.
