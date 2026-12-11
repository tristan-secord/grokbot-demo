# ENG-56: Set the auto-compact threshold at bot onboarding

Ticket: https://linear.app/tristan-secord/issue/ENG-56/spike-set-the-auto-compact-threshold-at-bot-onboarding

Status: spike finding plus the approved change. On 2026-12-11 the owner, through the Orca EM, approved a 150K window for all bots on the server. This PR adds `CLAUDE_CODE_AUTO_COMPACT_WINDOW=150000` to `/etc/orca/orca.env` (section 4). **Verified** facts say how they were checked.

## 1. Short answer

**Yes, a supported setting exists, but only per host.** Orca 1.4.299 has no per-bot setting.

- The supported setting is the auto-compact **window**, which is a token count. You can set it as `autoCompactWindow` in a Claude Code settings file or as the `CLAUDE_CODE_AUTO_COMPACT_WINDOW` environment variable. The minimum is 100000, so 150K is a valid value.
- The ticket's candidate, `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE`, also exists. It is a percentage (1 to 100) of the window, not a token count, so it is the indirect setting. Use the window instead.
- Every Orca bot on a host runs Claude Code as the same OS user, with the same `HOME` and the same user settings file. So a window you set there applies to **all bots on that host**, not to one bot.
- A per-bot threshold set from Orca needs Orca support. Two open Orca PRs add it: stablyai/orca#59702 and stablyai/orca#62246 (section 5).

## 2. What Claude Code supports (Verified)

The binary was checked on this host. Claude Code `2.1.332` is at `/usr/local/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe`. The binary contains `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE`, `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, `DISABLE_AUTO_COMPACT`, `DISABLE_COMPACT`, `autoCompactEnabled` and `autoCompactWindow`. `process.env.CLAUDE_AUTOCOMPACT_PCT_OVERRIDE` is read in the function that computes the compaction threshold.

The docs were checked on 2026-12-11 (code.claude.com `model-config#set-the-auto-compact-window`, `env-vars`, `settings-reference`).

| Setting | Where | Meaning |
| --- | --- | --- |
| `modelSettings.<model>.autoCompactWindow` | any settings file | Window for one model. `/autocompact <size>` saves it to user settings. In the same file, it takes precedence over the top-level key. |
| `autoCompactWindow` | any settings file (user, project, local, managed) | Window for every model. A token count of `100000` or more, or `"auto"`. |
| `--autocompact <size>` | CLI flag | Window for one launch. Overrides every settings scope. |
| `CLAUDE_CODE_AUTO_COMPACT_WINDOW` | environment | Window in tokens. Takes precedence over the command, the flag and the settings. |
| `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE` | environment | Percentage (1 to 100) of the window at which compaction triggers. |
| `autoCompactEnabled` / `DISABLE_AUTO_COMPACT` | settings / environment | Turns auto-compaction on or off. |

The docs also say:

- Claude Code caps the window at the model's context window.
- Without a setting, current 1M models (Sonnet 5 and later, Opus 4.7 and later, Fable, Haiku 5.5) use `auto`, which is 400K. They compact at about 367K.
- An idle conversation can compact below the window (`idleCompaction`).

## 3. How Orca bots run Claude Code today (Verified)

These checks ran on the Orca host on 2026-12-11, from inside an Orca worker.

- Orca starts each agent as `/usr/local/bin/claude ... --setting-sources=user,project,local ... --settings {"fastMode":false}`. The `--settings` JSON comes from Orca. Orca does not pass `--autocompact`.
- All bots run as the `orca` user with `HOME=/var/lib/orca/home`. So they share the user settings file `/var/lib/orca/home/.claude/settings.json`.
- That file already holds `"modelSettings": {"claude-sonnet-5-5": {"autoCompactWindow": 200000}}`, saved there by an earlier `/autocompact`. It sets no top-level `autoCompactWindow` and no `autoCompactEnabled`, and `~/.claude.json` sets neither. Today, Sonnet 5.5 bots compact at a 200K window, and every other model uses `auto` (400K).
- No compaction variable is set in the service environment (`/etc/orca/orca.env`, from `infra/orca-poc`). There is no managed settings file (`/etc/claude-code/managed-settings.json`).
- `orca bot --help` (1.4.299) has no option for compaction, environment or Claude Code settings.

The bots' SOUL files say "nothing compacts it automatically". By the settings above, that is not true of Claude Code's own auto-compaction, which is on by default. This spike did not check whether Orca's native chat suppresses it some other way (open question 2).

## 4. Where to set about 150K (Decided: option 1, 150000)

The owner approved option 1 with a value of 150000 for all bots. The change:

- `images/orca-poc/startup.sh` writes `/etc/orca/orca.env`, and `infra/orca-poc/compute.tf` loads that script as VM metadata. The script now adds the line `CLAUDE_CODE_AUTO_COMPACT_WINDOW=150000`.
- `infra/orca-poc/README.md` lists the variable in the `/etc/orca/orca.env` row.
- `orca.service` loads `orca.env`, and Orca passes its environment to the Claude Code sessions it starts. **Verified:** `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, which comes from the same file, is set inside an Orca worker's Claude Code session.
- To roll it out, run `terraform apply` in `infra/orca-poc`, which updates the metadata in place. Then run `sudo google_metadata_script_runner startup` on the VM, which rewrites `orca.env` and restarts `orca.service`, or restart the VM. Running chats keep the old environment until they are restarted.

These were the options considered, from the most to the least recommended. Each one applies to every bot on the host.

1. **The service environment, through `infra/orca-poc`.** Add `CLAUDE_CODE_AUTO_COMPACT_WINDOW=150000` to `/etc/orca/orca.env`. It has the highest precedence, it is under Terraform, and every new VM gets it at onboarding. It also overrides the saved 200K Sonnet entry and any `/autocompact` a person runs. This change belongs to whoever owns `infra/`.
2. **Managed settings** (`/etc/claude-code/managed-settings.json`): `{"autoCompactWindow": 150000}`. This is policy-level and survives edits to user settings. `--autocompact` and the environment variable can still override it.
3. **User settings** (`/var/lib/orca/home/.claude/settings.json`): set a top-level `autoCompactWindow: 150000` and remove the `claude-sonnet-5-5` entry, or set that entry to 150000. This is the smallest change, but the file is not in the repo, and Orca rewrites its hooks in the same file. It would need an onboarding script step.

A project `.claude/settings.json` in a repo also loads, because the project scope is enabled, but it would follow the repo rather than the bot, so it is not recommended.

Before choosing 150K, two side effects need a decision:

- 150K is under the 200K that Sonnet 5.5 bots use today and well under the 400K `auto` default. Compaction will run more often and drop more detail from long EM and Reviewer chats.
- If a bot's system prompt, tools and instruction files are a large share of 150K, the window can refill right after each compaction. The docs warn about this.

## 5. Per-bot setting from Orca

Orca 1.4.299 cannot set a threshold per bot or from chat. These open PRs would add it:

- stablyai/orca#59702: "feat(native-chat): add configurable auto-compact thresholds for all agents" (OPEN, checked 2026-12-11).
- stablyai/orca#62246: "feat(chat): configurable minimum size for idle compaction" (OPEN, checked 2026-12-11).

Until one of them ships, use a host-level setting from section 4.

## 6. Open questions

1. ~~Which option in section 4 should onboarding use, and is 150K the approved value?~~ Answered on 2026-12-11. The owner, through the Orca EM, approved 150K for all bots on the server, set in the Orca env (option 1).
2. Does Orca's native chat stop Claude Code's auto-compaction in bot chats? This is still unknown. The SOUL files say "nothing compacts it automatically". Check it after apply (section 7).

## 7. After apply: check that bot chats compact

Do this on the VM, after the rollout steps in section 4.

1. Check the file: `grep AUTO_COMPACT /etc/orca/orca.env` should print `CLAUDE_CODE_AUTO_COMPACT_WINDOW=150000`.
2. Check the service: `sudo cat /proc/$(systemctl show -p MainPID --value orca.service)/environ | tr '\0' '\n' | grep AUTO_COMPACT` should print the same line.
3. Check a bot session. Start a **new** chat with any bot and ask it to run `env | grep AUTO_COMPACT`. Seeing the variable means the bot's Claude Code got it.
4. Check whether compaction actually happens. In that chat, run `/autocompact` with no value. Claude Code should report a 150K window set by the environment variable. If Orca's chat does not pass slash commands through, skip this step.
5. Final test: keep one bot chat going (for example, have it read several large files) past about 150K tokens of context. Then look at the chat or its Claude Code transcript under `/var/lib/orca/home/.claude/projects/` for a compaction summary or compact boundary.
   - If one appears, Orca chat does not suppress auto-compaction. Then fix the SOUL line "nothing compacts it automatically" in a separate `grokbot/` PR.
   - If the context grows past 150K with no compaction, Orca suppresses it, and the per-bot Orca PRs in section 5 are the only route.
