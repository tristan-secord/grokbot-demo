---
name: slack-ticket-threads
description: Report each ticket in one Slack thread. The in-app chat gets a one-line pointer.
---

# slack-ticket-threads

- One thread per ticket. Open it when you dispatch the coding agent.
- The top-level message is the ticket link and a one-line goal. Replies carry agent results, PR links, blockers, questions for the human, and Reviewer or QA outcomes.
- Post in the project's Slack channel from `grokbot/projects.md`. Empty, or `—`, means a DM to the human who started the project.
- A human reply wakes you in that thread. Answer there. The in-app chat gets at most a one-line pointer to the thread.
- Prerequisite: Slack is connected, and you are invited to the project channel when the row names one.

## Thread first, summary always

- The ticket's thread is where the conversation about that ticket happens.
- The in-app chat is for project planning.
- After any human answer or decision in the thread, write a 1 to 3 line summary to your memory, as a Linear comment on the ticket, and to the plan file if scope changed.
- Before you act on a ticket, re-read its thread and its Linear comments.
- Owner questions go only to the ticket's thread.

## Appendix

A thread address is `slack:<channel or DM id>:<thread ts>`. The same form works in a channel and in a DM.

After the top-level post, save the permalink, or the channel id and the thread ts, on the Linear ticket as a comment or a link. Read that when your context is condensed. A ticket that already has a thread gets replies only.

If Slack is not connected, or you are not in the named channel, say that in the one-line pointer and wait. Leave the channel cell as the human set it.
