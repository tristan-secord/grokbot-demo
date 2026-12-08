# Reviewer bot for Orca (POC)

The Grok Bot Reviewer (`grokbot/bots/reviewer.md` plus its five review skills), rebuilt as files for a self-hosted Orca server (stablyai/orca 1.4.299 on `orca-poc-vm`). Same one-pass review and the same labels. Different triggers, because Orca Cloud is not connected.

| File | What it is | Lands in the bot's home as |
| --- | --- | --- |
| `SOUL.md` | Persona, rules, the hard "never merge / approve / push" rules | `SOUL.md` |
| `skills/review-loop`, `review-money-math`, `review-boundaries`, `review-tests`, `review-assumptions` | Our review skills, ported (see "What changed") | `skills/<name>/SKILL.md` |
| `skills/review-sweep` | How a scheduled run picks its one pull request | `skills/review-sweep/SKILL.md` |
| `bin/pending-prs.sh` | Lists open PRs with no verdict. Precheck and claim step for the schedule | `bin/pending-prs.sh` |
| `claude/settings.json` | Claude Code deny rules for merge, review, close, push, PUT/PATCH/DELETE | `.claude/settings.json` |
| `remote-install.sh`, `install.sh` | Copy the above onto the server and create or update the automation | not copied |

## Install

Orca has no headless "create bot" command (`orca-ide bot create --offer` only works from inside an existing bot's chat, and Orca will not reuse a folder that already exists). So the bot record is made once in the app, then a script fills it in.

1. **Create the bot in the Orca app**, connected to the POC server:
   Sidebar **Bots** → **+** → **New bot** → **Start from scratch**.
   - Name: `Reviewer` (exactly; the installer finds the bot by this name)
   - Who it is and what it does: `Reviews every pull request on tristan-secord/grokbot-demo once, labels a verdict, and never merges, approves or pushes.`
   - Where it runs: **Change** → pick the server (`orca-poc-vm`) and agent **Claude**.
   - **Create**.
2. **Set the permission mode** (UI only, no CLI for it): open the bot's settings and set the permission to **Ask for approval**. Leave **Who can ask** on you only. Do not add connectors; none work without Orca Cloud.
3. **Run the installer** from this repo on your laptop (needs `gcloud` signed in with IAP access):
   ```
   ./grokbot/orca/reviewer/install.sh
   ```
   It copies the files into the bot's home on the server and creates the automation `Review new PRs (sweep)`: cron `*/15 * * * *`, runs as `reviewer`, new chat per run, results to the bot's chat. Re-running is safe: it replaces SOUL.md and the skills, edits the automation in place, and never touches `MEMORY.md`, chats or claim locks. The sweep only looks at PRs created after the first install time. To change that: `REVIEW_SINCE=2026-12-01T00:00:00Z ./grokbot/orca/reviewer/install.sh`.
4. **Check it**: `gcloud compute ssh orca-poc-vm --project spaces-poc-513618 --zone us-central1-a --tunnel-through-iap --command 'sudo runuser -u orca -- env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH=/var/lib/orca/profile /opt/orca/bin/orca-ide automations list'`

## Try it

In the app, open **Reviewer** and say:

> Review PR 22 in tristan-secord/grokbot-demo.

Or run the sweep by hand: open the automation in the bot's panel and use Run now, or in chat say `Run the review sweep.` Expect: one pull request review (inline findings plus a summary that starts `**Reviewer (Orca bot)**`), the labels `review-round-1` plus `Approved` or `Requires Human Review`, and a `/qa` comment when approved. It never approves on GitHub and never merges. In **Ask for approval** mode each command waits under **Needs you** until you approve it.

## How the sweep stays idempotent

The automation has a precheck, `bash bin/pending-prs.sh`, which runs before every scheduled run. Exit 0 starts a run; anything else skips it (shown as `skipped_precheck`), so an idle repo costs nothing. A PR is skipped when it is a draft, was created before the sweep start date, has `review-round-1`, `Approved` or `Requires Human Review`, already has a review or comment holding `reviewer-bot sha=<its current head SHA>`, or has a claim lock for that number and head SHA younger than 45 minutes. The run claims one PR (`--claim`) before it starts, so the next tick cannot pick the same one. One PR per run.

## What changed from the Grok Bot Reviewer

- **Trigger.** Pull request opened and `/review` comments need Orca Cloud. Replaced by the 15-minute sweep and by asking in chat.
- **`@cursor`.** There is no `@cursor` here. The fix request is one comment that starts `Fix request:`.
- **Inline notes.** `orca bot reply --note` only works for runs woken by a GitHub event. Findings go in one `gh api` pull request review with event `COMMENT`.
- **QA handoff.** After `/qa`, it sends `orca-ide orchestration send --to bot:qa` only if a bot named `qa` exists.
- **Tests.** The bot does not run `npm`; `review-tests` reads CI with `gh pr checks`.
- **Identity.** Comments post as the token owner's GitHub login (`tristan-secord`), not as a separate bot account. Every review body starts `**Reviewer (Orca bot)**`.
- **Re-review.** Grok Bot never re-reviews. Here the owner can say "re-review" in chat to run it again on the current head.

## Limits

- "Never merge" is a prompt rule plus the deny rules in `claude/settings.json`. The GitHub token is the owner's, so the token's own scopes are the real limit.
- Claude Code ignores project `allow` entries until the folder is trusted, but the `deny` entries apply regardless. If commands still prompt for approval in Ask for approval mode, that is expected.
- `remote-install.sh` finds the bot by the `name` in its `bot.json`, searching `/var/lib/orca/profile/bots` and `/var/lib/orca/home/.orca/bots`.
