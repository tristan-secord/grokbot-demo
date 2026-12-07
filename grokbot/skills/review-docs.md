# Review docs

Shape check on the one pass from `review-loop`. You do not apply a label. Money math still follows `review-money-math`.

- Labels stay the ones in `grokbot/labels.json`. `review-loop` applies them.
- Scope is a changed file under `grokbot/plans/` or `grokbot/skills/`. Any other diff is not blocking.
- A plan's first `##` is `## Read this first`. Under it, before the next `##`, 10 lines or fewer. Blank lines count.
- Those lines name Building, Decisions, Open questions, and Needed from you.
- A skill is 80 lines or fewer, counting every line.

## Blocking

- A changed plan's first `##` is not `## Read this first`, the lines under it run past 10, or they omit Building, Decisions, Open questions, or Needed from you.
- A changed skill is more than 80 lines.
- The diff adds a bullet list of more than 5, a preamble before the summary, or a recap after the answer.
- A skill this diff adds does not lead with the summary and the decisions.

## Non-blocking

- The diff does not touch `grokbot/plans/` or `grokbot/skills/`. Do not comment on format.
- A list or a section the diff did not change.
- YAML frontmatter and the title.
- A plan or skill that meets the checks above.
