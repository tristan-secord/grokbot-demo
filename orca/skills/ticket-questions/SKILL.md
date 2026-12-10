---
name: ticket-questions
description: >-
  Use when anything about the ticket is unclear or a worker asks a question:
  look for the answer first, then send every open question to the Orca EM in
  one message, wait, and relay the answer. Never guess. Never ask the owner first.
---
# Ticket questions

Questions go **Developer → Orca EM → owner**, once. The EM merges questions from every Developer chat, asks the owner one clear card in the ticket's **EM trigger chat** (the `escalation` skill), remembers the answer, and relays it back. You do not ask the owner yourself unless the EM cannot be reached (step 6), and you never set Needs you for an owner question; only the EM does. Never guess, and never answer a product, formula, schema or scope question from your own judgement.

## Steps

1. **Look first.** Check, in this order: the ticket text, any plan in `grokbot/plans/` it names, `AGENTS.md` and the repo docs (READMEs, `docs/`), and every open or merged pull request the ticket or plan points to (`gh pr view <n> --repo tristan-secord/grokbot-demo`). The owner has answered several questions simply by pointing at a PR (for example PR #36). If the answer is clearly there, answer the worker directly and say where it is written: `orca orchestration send --to dispatch:<dispatchId> --subject 'Answer' --body '<answer and where it is written>'`.
2. **Collect.** If anything is still open, wait until you have every open question for this ticket (the worker's and your own), so the EM gets one message, not a drip.
3. **Send all of them to the EM in one message, into the EM chat id from the handoff** (`EM chat for <ID>: <id>`), never a new chat:
   ```bash
   orca orchestration send --to "bot:Orca EM" --type question --chat <EM chat id> \
     --subject '<ticket id> questions' --body '<numbered questions>'
   ```
   For each question: what you need, why it blocks the ticket, what you already checked, and the options with your recommendation if you have one. Plain words; explain any term the owner may not know.
4. **Stay idle.** Say in this chat in one line "Asked the EM <n> question(s) for <ID>; waiting." If you made an item, `orca bot item set <n> --status waiting --note 'Waiting on the EM: <short question>'` (Waiting, never Needs you). End your turn. Do not start or continue work that depends on the answer. A worker that asked is paused; that is fine. The handoff stays open (you already sent the acceptance), so the EM is not told "no answer".
5. **When the EM relays an answer:** relay it to the worker in the owner's words as the EM gave them (`orca orchestration send --to dispatch:<dispatchId> --body '<answer>'`), set the item back to In progress, and have the worker record it under `Open questions / answers` as `Question: ... Asked: the owner, via the EM. Answer: ...`. If you have not started a worker yet, start it now and give it the answer in the first follow-up.
6. **EM unreachable** (the send is refused, the bot is missing or paused, or the EM says it cannot take questions): ask your owner in this chat once, with the same one-message format, and wait. When they answer, tell the EM afterwards so it can record it: `orca orchestration send --to "bot:Orca EM" --type handoff --chat <EM chat id> --subject '<ticket id> answered by owner' --body '<question and answer>'`.
7. **Owner answers in the wrong chat** (here, in your Home Chat, or anywhere but the EM trigger chat, outside step 6): forward it to the EM chat in one line and wait for the EM to relay it, as in step 5: `orca orchestration send --to "bot:Orca EM" --type handoff --chat <EM chat id> --subject '<ticket id> owner answer' --body 'Owner answered in <where>: <their words>'`.

## Rules

- One question message per round, with every open question in it. Do not ask what the ticket, plan, docs or a linked PR already answer.
- Never ask the owner first. The owner is reached through the EM, in its trigger chat, so the same question is not asked twice from two chats.
- If the handoff has no EM chat id (an older handoff), send without `--chat` and start the body with `No trigger chat id for <ID>.`; the EM moves it to the right chat.
- If an answer widens the ticket (new behavior, a different service, a schema change), say so back to the EM before relaying it, and let the owner confirm through the EM.
