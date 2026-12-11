# Kill switch: stop every coding agent

Human-only.
Use it when an agent session does something it should not, or when in doubt.
Steps are ordered fastest first. Do them in order and do not skip one.

This replaces ENG-15 and ENG-21 for the Managed Agents setup.
Those tickets described the kill switch for the VM harness, which is retired.

## Steps

| # | Who | Do this | Done when |
| --- | --- | --- | --- |
| 1 | Any human with the key | `scripts/managed-agents/stop-all-agents.sh --yes` | It prints `Failed: 0.` |
| 2 | Tristan, in the Grok Bot app | Pause every Grok Bot routine. | No routine is active. |
| 3 | Tristan | Revoke the Anthropic key at platform.claude.com/settings/keys. Rotate the bot secret that held it. | The old key returns 401. |
| 4 | Tristan | Revoke the GitHub tokens the bots use. Archive or delete vault credentials. | Each token is gone from GitHub settings. |
| 5 | Any human | `scripts/managed-agents/watchdog.sh` (dry run) with the new key. | It lists no live session. |

### 1. Stop all sessions

The script takes the key from the environment.
Never paste the key into a chat, a ticket or a command line.

```bash
export MA_API_KEY   # already set from the bot secret, for example ANTHROPIC_HARNESS_BUILD_KEY
scripts/managed-agents/stop-all-agents.sh --yes
```

It sends `user.interrupt` to every session that is not archived, then archives it.
Add `--delete` to also delete each session.
Without `--yes` it only lists what it would stop.
Exit 2 means at least one call failed. Run it again.

Run it once for each key in use (`ANTHROPIC_KEY_<FIRSTNAME>` per developer, and `ANTHROPIC_HARNESS_BUILD_KEY`).

### 2. Pause the routines

This stops the bots from starting new sessions.
Only Tristan can do it, in the Grok Bot app.

### 3. Revoke the Anthropic key

Console: platform.claude.com/settings/keys.
Match the key by name and last-used date.
Put the new key in the bot secret. Do not paste it anywhere else.

### 4. Revoke GitHub tokens and vault credentials

Classic tokens: github.com/settings/tokens.
Fine-grained tokens: github.com/settings/personal-access-tokens.
Vault credential values are write-only. Archive the credential and create a new one later.

### 5. Check nothing is running

```bash
scripts/managed-agents/watchdog.sh
```

No lines means no live session.
If a session shows up, go back to step 1.

## Drill

Run the drill monthly against one throwaway session.
Stop-all stops every session the key can see, so drill only when the dry run lists no real session.

1. Run `scripts/managed-agents/stop-all-agents.sh` without `--yes`. If it lists a real session, wait.
2. Create a session from `grokbot/managed-agents/session.json` with a harmless prompt, for example "List the files in the repo."
3. Start a timer. Run steps 1 and 5.
4. Stop the timer when step 5 shows no live session.
5. Delete the throwaway session.
6. Record the result below.

| Date | Who | Seconds to all-stopped | Notes |
| --- | --- | --- | --- |
|  |  |  |  |
