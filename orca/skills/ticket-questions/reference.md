# Ticket questions: the EM cannot be reached

Read this only when the send to the EM is refused, the bot is missing or paused, or the EM says it cannot take questions.

Ask your owner in this chat instead, with the same one-message format as step 3, and wait. When they answer, tell the EM afterwards so it can record it:

```bash
orca orchestration send --to "bot:Orca EM" --type handoff --subject '<ticket id> answered by owner' --body '<question and answer>'
```
