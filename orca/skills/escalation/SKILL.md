---
name: escalation
description: >-
  Use whenever a question needs the owner, or the owner answers a ticket
  question: where the question is raised (always the EM chat that triggered the
  job), who sets Needs you (only the EM), how the Developer and Reviewer reach
  that chat, and what to do when the owner answers in the wrong chat.
---
# Owner escalation

Rule approved by the owner on 2026-12-10 (ENG-70): a question for the owner always shows up in one predictable place, the **EM trigger chat**.

## The EM trigger chat

The trigger chat of a ticket is the Orca EM chat where the ticket was handed over or the work was requested. For a ticket a scheduled or precheck automation dispatched, it is the chat that automation started. The EM writes its id into:

- the handoff body (`EM chat for <ID>: <id>`, written by `bin/handoff-brief.sh`), and
- the `alerts-em:dispatched` comment on the Linear ticket (`EM chat: <id>`).

## Who does what

1. **Where.** A question for the owner is raised only in the EM trigger chat. Never in a Developer chat, the Developer Home Chat, the EM Home Chat or a Reviewer chat.
2. **Needs you.** Only the EM sets Needs you for an owner question, on the ticket's item (`orca bot item set <n> --status needs-you --comment '<context>' --ask '<question>' --option ...`). The EM always does this, also in a chat an automation started, so the question is visible even if nobody reads that chat. The Developer and the Reviewer never set Needs you for an owner question.
3. **Developer and Reviewer send to the EM chat id.** All open questions go in one message, as a question, into the trigger chat, never a new chat:
   ```bash
   orca orchestration send --to "bot:Orca EM" --type question --chat <EM chat id> \
     --subject '<ticket id> questions' --body '<numbered questions>'
   ```
   The Developer takes the id from the handoff. The Reviewer takes it from the ticket's `alerts-em:dispatched` comment (`orca linear issue <ID> --comments --json`). If there is no id (an older ticket), send without `--chat` and start the body with `No trigger chat id for <ID>.`; the EM moves it to the ticket's trigger chat (rule 4) or, if the ticket has none, raises it in the chat that received it.
4. **Answer in the wrong chat.** If the owner answers a ticket question somewhere else (a Developer or Reviewer chat, the EM Home Chat, another EM chat), the bot that got it forwards it to the EM trigger chat in one line, and does not act on it first:
   ```bash
   orca orchestration send --to "bot:Orca EM" --type handoff --chat <EM chat id> \
     --subject '<ticket id> owner answer' --body 'Owner answered in <where>: <their words>'
   ```
   The EM itself forwards to its own trigger chat the same way. In the trigger chat, the EM records the answer in `memory/<topic>.md` (date, question, the owner's words, tickets that asked) and relays it to every chat that asked.
5. **EM unreachable.** Only if the send to the EM is refused, the EM bot is missing or paused, or the EM says it cannot take questions: the Developer or Reviewer asks the owner once in its own chat, in the same one-message format, waits, and tells the EM afterwards (`--type handoff`, subject `<ticket id> answered by owner`, question and answer) so it is recorded in `memory/`. This is the only case in which a Developer or Reviewer asks the owner.

## Never

- Never ask the owner first from a Developer or Reviewer chat (rule 5 is the only exception).
- Never raise an owner question in a Home Chat or a new chat; never answer it from your own judgement.
- Never set Needs you for an owner question unless you are the EM.
