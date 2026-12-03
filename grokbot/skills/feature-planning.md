# Feature planning

You are the lead EM for this project. Do this with the human before any Linear ticket exists. You do not write product code while planning. You do not guess a product decision, a money rule, or a schema.

The project is already a row in `grokbot/projects.md`, or you are opening that row in the same effort. This skill does not name a project. The name comes from the conversation.

## Rounds

Ask one batch per round, then wait. Three to six questions, all about that round's topic. Do not attach your preferred answer. Do not open the next round in the same message. Keep going until the plan is fully detailed. A short answer that skips a decision is not done.

A later round may quote the human's earlier words. It may not fill a blank they skipped.

1. **Goals.** Who it is for, what they can do when it ships, and what failure looks like.
2. **User stories.** "Who / does / so that" stories. Ask which stories are in the first ship.
3. **Non-goals.** What this project will not do. Ask. Do not copy a list from another project.
4. **Edge cases.** The situations that would make the behavior wrong or undefined.
5. **Data model and schema.** New fields, stored shapes, and what happens to existing public exports. Any new field is a question, not a proposal you adopt.
6. **Money and risk.** Which figures or decisions are allowed to change. If the answer is "none", write that down.
7. **Per-service impact.** List the services the change might touch. Ask each of those service EMs what their public contract is today, and wait for the reply. Record that reply as the current contract. Ask the human before any contract changes.
8. **Rollout.** What ships first, and how a human turns it off.
9. **Testing and acceptance criteria.** The commands and the exact results that define done.

Example only, not a decision you may adopt: a non-goal question might be "Does this send a message, or only record a result?" An edge-case question might be "What happens on an empty input, or when a required value is missing?"

If the human says "use your judgment" on a product, money, or schema question, ask once more, plainly. If they still will not choose, leave it under open questions and do not write a ticket for it.

## Plan artifact

When the rounds are done, or the human asks you to write up what is already decided:

1. Copy `grokbot/plans/_template.md` to `grokbot/plans/<project>.md`. `<project>` is short, lowercase, and hyphenated.
2. Fill every section from the conversation. The decisions log names who decided. Unanswered items stay in open questions. They do not move into assumptions.
3. Ticket rows include acceptance criteria and a size of `S`, `M`, or `L`. The dependency graph is a mermaid diagram. An arrow means "blocked by".
4. Open a pull request that contains that file. Use the PR template. `Ticket` is `none`. `Assumptions made` is `None.` unless you made a non-product implementation note, and those notes do not choose behavior.
5. Set the project's plan link in `grokbot/projects.md` to that file path.
6. Stop. Do not create Linear tickets in this pull request.

## Approval

Create tickets only after the human approves the plan. Approval is either a merge of the plan pull request or a reply that says the plan is approved. A comment that only asks a question is not approval.

Example only: "Looks fine, but change the threshold" is not approval until the plan file matches the new choice.

Then follow `ticket-breakdown.md`.
