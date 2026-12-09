---
name: ticket-questions
description: >-
  Use when anything about the ticket is unclear or a worker asks a question:
  raise it with your owner in this ticket's chat, wait, and relay the answer.
  Never guess.
---
# Ticket questions

A question about a ticket is raised **in that ticket's own chat** on you, so your owner answers it where the context is. Never guess, and never answer a product, formula, schema or scope question from your own judgement. The answer must come from the ticket text, `AGENTS.md`, the approved plan in `grokbot/plans/` (a worker can read it), or your owner.

## Steps

1. Decide whether the answer is already in the ticket or the plan. If it clearly is, answer the worker directly: `orca orchestration send --to dispatch:<dispatchId> --subject 'Answer' --body '<answer and where it is written>'`.
2. If not, ask your owner here. Your final message for this turn is the question: short, lead with what you need, give the options and your recommendation if you have one, and name the ticket (`<ID>: <title>`). If you made an item, also `orca bot item set <n> --status needs-you --note '<question>'` so it shows under **Needs you**.
3. End your turn. A worker that asked is paused waiting for its answer, which is fine. The request to the EM stays open (you already sent the acceptance), so the EM is not told "no answer".
4. When your owner answers in this chat: relay it to the worker (`orca orchestration send --to dispatch:<dispatchId> --body '<the answer, in the owner's words>'`), set the item back to In progress, and record it for the pull request: the worker puts it under `Open questions / answers` as `Question: ... Asked: <owner>. Answer: ...`. Tell the worker to do that if its spec has not already.
5. If you have not started a worker yet (the question came from reading the ticket), start it after the answer, and tell it the answer in the first follow-up message.

## Rules

- One question message at a time, in plain words. Do not ask what the ticket already answers.
- Do not ask the EM unless your owner tells you to. The EM answers only from the ticket or its own chat with the owner, so asking it first only adds a hop.
- If the owner's answer widens the ticket (new behavior, a different service, a schema change), say so back before relaying it, and let them confirm.
