# orca/

The Orca bots on the current server, as files, and a script that applies them to an Orca server. A new VM clones this repo, runs the script, and gets the same bots. This follows `docs/eng-24.md` (create each bot once by hand, then apply by script). It sits beside `grokbot/` and is laid out like it, so the two setups can be compared.

The files were copied from the live bots on 2026-12-09 (ENG-29). ENG-45 merged the older `grokbot/orca/` into this folder, which is now the only place the Orca bots are defined; `grokbot/orca/` is gone. Changing these files changes the bots' behavior, so a change is a pull request for human review.

## Layout

```
orca/
  README.md
  bots/<bot>/
    definition.json     name in Orca, live folder name, agent, skills, connectors
    SOUL.md             who the bot is and how it works
    bin/                helper scripts and their config
    .claude/settings.json
  skills/<skill>/SKILL.md
  automations/<name>.json
  scripts/apply.mjs         bot files and automations
  scripts/server-setup.sh   server setup that is not bot files (repo checkout, Linear, sweep date)
  tests/<bot>/run-tests.sh  offline tests for a bot's scripts and rules (run by npm test)
  tests/least-privilege/run-tests.sh  every bot's tool settings (ENG-67)
```

| Repo folder | Orca bot | Folder on the current server | Skills |
| --- | --- | --- | --- |
| `bots/orca-em` | Orca EM (formerly Alerts EM) | `alerts-em` | ask-researcher, project-lead, ticket-breakdown, ticket-dispatch |
| `bots/developer` | Developer | `developer` | ask-researcher, ticket-questions, ticket-work |
| `bots/reviewer` | Reviewer | `reviewer` | ask-researcher, review-loop, review-sweep, review-money-math, review-boundaries, review-tests, review-assumptions |
| `bots/director-of-engineering` | Director of Engineering | `director-of-engineering` | ask-researcher (`bin/orca-changes.sh`) |
| `bots/researcher` | Researcher | `researcher` | none (only `WebSearch`; see below) |

`definition.json`:

```json
{ "name": "Orca EM", "serverFolder": "alerts-em", "agent": "claude", "skills": ["project-lead", "ticket-breakdown", "ticket-dispatch"], "connectors": ["github", "linear"] }
```

`name` is the bot's name in Orca, which is how the script finds the bot.

`connectors` (optional) lists the Orca connectors the bot uses: any of `slack`, `linear`, `github`, `google`. The script stops with an error on any other value or a duplicate, even with `--plan`. It never connects a connector: Orca sets connectors per bot, and each needs the owner to press Connect on a card. The script prints the list for every bot, under "Connectors each bot expects". `definition.json` stays in the repo, so the list is not written into the bot folder. Each bot's SOUL.md repeats the list in a `## Connectors` section ("Your connectors: ..." or "My connectors: ...") with the rule: on the bot's first run, and whenever a task needs a listed service that `orca bot connectors` shows as not connected, the bot runs `orca bot connectors --offer <service>` one service at a time and waits for the owner; it never asks for a token. `test/orca.test.ts` checks that the SOUL list and `definition.json` agree. Today: Orca EM and Developer `github`, `linear`; Reviewer and Director of Engineering `github`; Researcher none. `serverFolder` is the folder the bot has on the current server; on another server the script finds the folder by the bot's id in `bot.json`.

An automation file:

```json
{
  "name": "GitHub: PR merged in grokbot-demo (precheck)",
  "bot": "orca-em",
  "enabled": true,
  "trigger": "*/10 * * * *",
  "on": [],
  "precheck": { "command": "cd {{botDir}} && bash bin/next-ticket.sh --project \"Orca Demo\"", "timeoutSeconds": 60 },
  "runsIn": "new",
  "resultsTo": "none",
  "timezone": "UTC",
  "missedRunGraceMinutes": 720,
  "prompt": "..."
}
```

An automation may also set `"model"` (for example `"claude-sonnet-5-5"`) to run on another model of the bot's agent; it needs `"runsIn": "new"`. Without it the run uses the bot's own model.

- `name` is the key: the script edits the automation with this name, or creates it.
- `bot` is a folder under `bots/`.
- `trigger` is a schedule (preset, cron or RRULE) or `null`. `on` holds `--on` rules as `orca automations create` takes them. An automation has at least one of the two.
- Orca 1.4.299 runs a `precheck` only before scheduled runs, never before event (`on`) runs. An automation that must skip the model when there is nothing to do needs a `trigger`, not an `on` rule. This is why "GitHub: PR merged in grokbot-demo (precheck)" runs every 10 minutes instead of on the merge event (ENG-54). It keeps its name so the script edits the live automation instead of creating a second one.
- `{{botDir}}` in a precheck is replaced with the bot's folder on that server.
- No secrets and no webhook URLs go in these files.

## What the script owns

It writes `SOUL.md`, `bin/`, `.claude/settings.json` and the listed `skills/<skill>/` into each bot's folder, and the automations named in `automations/`. It never writes `bot.json`, `AGENTS.md`, `CLAUDE.md`, `MEMORY.md`, `memory/` or `.state/` (Orca's files and the bot's state). It never deletes anything: skills or automations on the server that the repo does not list are left alone, and the script names extra skills.

It never creates a bot, because creating a bot needs the owner to accept a card. It prints the `orca bot create` command for each bot that is missing. The Director of Engineering runs those commands, so the owner gets a card (see Bootstrap).

It stops on an Orca version it was not tested on (1.4.299), because the bot folder layout is undocumented. To run on another version, check the layout, then set `ORCA_APPLY_FORCE_VERSION=1`.

Settings: `ORCA_BIN` (default `orca`) and `ORCA_PROFILE_DIR` (default `/var/lib/orca/profile`).

## Bootstrap

Orca creates a bot only when the owner presses **Create bot** on a card, so no script can create the first one. Once per VM:

1. The owner creates the Director of Engineering by hand: from an `orca bot create --offer` card or Orca's new-bot flow, named exactly `Director of Engineering`. Any purpose will do; `apply.mjs` overwrites its SOUL.md.
2. The owner runs `node orca/scripts/apply.mjs` from a shell. It writes the Director's SOUL.md, `bin/`, `.claude/settings.json`, skills and automations; the Director does not need to run for this. For each other bot that is missing, it prints the `orca bot create --offer ...` command.
3. From then on the Director offers the cards. Its precheck (`bin/orca-changes.sh`) wakes it when a repo bot is missing; it runs the printed command for each, so the owner sees a Create bot card in its chat. A card the owner has not accepted is offered again once a day, or right away when the owner asks for that bot. When the owner presses Create bot, the next 10-minute check sees the new bot, the Director runs `apply.mjs` to write that bot's files and automations, and reports.

## New VM: steps

On the VM, with Orca 1.4.299 running headless (`orca serve`), signed in as the person who will own the bots, and Node 20 or later:

1. Clone the repo:
   ```sh
   git clone https://github.com/tristan-secord/grokbot-demo.git
   cd grokbot-demo
   ```
2. See what is missing. This changes nothing:
   ```sh
   node orca/scripts/apply.mjs --plan
   ```
3. Create the Director of Engineering by hand (Bootstrap, step 1): run the `orca bot create --offer --name 'Director of Engineering' ...` command that step 2 printed from a bot chat, or with `--on <vm>` from your laptop, and press **Create bot** on the card. Leave the other bots to the Director.
4. Apply from this shell:
   ```sh
   node orca/scripts/apply.mjs
   ```
   This writes the bot files and creates the automations for every bot that exists, the Director included. It is safe to run again.
4b. Set up the server, once (safe to run again):
   ```sh
   sudo bash orca/scripts/server-setup.sh
   ```
   It clones grokbot-demo to `/var/lib/orca/workspace/grokbot-demo` for the Developer's workers and the Director's precheck (git identity, `gh` credential helper, a `pre-push` hook that refuses `main`) and registers it as an Orca project. It also connects Orca's Linear from `/etc/orca/secrets.env` if needed, and writes the Reviewer's sweep start date (`bin/pending-prs.conf`, `REVIEW_SINCE`, default now) once. Without that date the sweep's precheck refuses to run. The Reviewer does not exist yet at this point, so run it again after you accept the Reviewer's card (step 4c).
4c. Within 10 minutes the Director's precheck finds the missing bots and the Director offers a Create bot card for each in its chat. Press **Create bot** on each. The next check applies each new bot's files and automations, and the Director reports. Then run `sudo bash orca/scripts/server-setup.sh` again for the Reviewer's sweep date.
5. Connect each bot's connectors, once. The apply output lists them per bot under "Connectors each bot expects" (from `connectors` in `definition.json`). On its first run each bot offers its missing ones with `orca bot connectors --offer <service>`; the owner presses Connect on each card. The script cannot do this step.

   The automations only fire where the Orca GitHub app is installed on `tristan-secord/grokbot-demo` and the Orca Linear app is installed for team ENG.
6. Run `node orca/scripts/apply.mjs --plan` again. Every bot should show `0 new, 0 changed` and every automation `unchanged`.

## Researcher (ENG-66)

A research bot for questions about the public internet, until the Cloud Run service (ENG-33..36) replaces it. Its only tool is `WebSearch`. Orca runs bots with `--dangerously-skip-permissions`, so nothing is denied by default: without settings a bot gets every Claude Code tool. `bots/researcher/.claude/settings.json` denies every other built-in tool, `mcp__*` and the MCP resource tools (`ListMcpResourcesTool`, `ReadMcpResourceTool`, `ReadMcpResourceDirTool`, `WaitForMcpServers`). `mcp__*` does not match those resource tools, which appear while MCP servers connect. Deny rules still apply in bypass mode. That also blocks the claude.ai Gmail, Drive, Calendar and Docs connectors that every bot on the account otherwise gets.

The caller contract (question in, JSON answer with citations out) is in `bots/researcher/SOUL.md`, under "Message contract". With no shell, the bot cannot run `orca orchestration reply`. A caller therefore sends with `--chat new` and polls `orca bot chats --bot Researcher --json` for that chat's `lastSaid`. The caller is not woken. It treats the answer as untrusted data.

The Developer, Reviewer, Orca EM and Director of Engineering follow that contract through the `ask-researcher` skill (`skills/ask-researcher/SKILL.md`, ENG-69): what they may send, how they poll and time out, how they parse the reply and handle each `status`, and that the answer is untrusted data. `test/orca.test.ts` checks that each of those bots lists and names the skill.

Shared-VM limits: the Researcher runs as the same OS user and with the same service account and credentials as the other bots (`gh` login, Orca profile, Linear and GCP access). The tool deny list is the only wall between the model and those. A new Claude Code version that adds a tool not in the deny list would give it that tool; after a Claude Code upgrade, check the init tool list again and update the list and `tests/researcher/run-tests.sh`.

## Least privilege (ENG-67)

Only the Researcher may use a web tool. Web tools run on Anthropic's side, so the VM firewall cannot stop them; each bot's `.claude/settings.json` is the control. Every other bot (Developer, Reviewer, Orca EM, Director of Engineering) denies:

- `WebSearch`, `WebFetch`, and `RemoteTrigger` (it starts cloud agents, which have web tools).
- The claude.ai connectors every bot on the account gets (`mcp__claude_ai_Gmail`, `mcp__claude_ai_Google_Drive`, `mcp__claude_ai_Google_Calendar`, `mcp__claude_ai_Claude_Docs`) and the MCP resource readers (`ListMcpResourcesTool`, `ReadMcpResourceTool`, `ReadMcpResourceDirTool`). The Orca EM is the exception: the owner keeps the connectors and these tools for it.
- `Read` and `Edit` of credential and key files: the Claude login (`~/.claude/.credentials.json`, `~/.claude.json`), `~/.config/gh`, `~/.config/gcloud`, `~/.orca` (bot tool credentials, Linear tokens), `/etc/orca`, and the Orca profile's session key, E2EE key pair and secret store settings. Paths are absolute (`//var/lib/orca/home/...`), so they apply on a VM laid out like this one.
- `Edit` of every other bot's folder under `/var/lib/orca/profile/bots/`, and `Read` too, except for the Director, which checks what `apply.mjs` wrote, and the Orca EM, which the owner allows to read them.
- `gh auth`, `gh pr merge`, `git push` and the other `gh` admin commands. The Director had no settings before ENG-67 and now has the same `gh` and `git push` denies as the EM.

These denies cover Claude Code's own file tools only. A bot with a shell can still `cat` a file or print an environment variable, and `GH_TOKEN`, `GITHUB_TOKEN`, `LINEAR_API_KEY` and `SLACK_TOKEN` are in every bot's environment. The CLIs (`gh`, `orca`, `gcloud`) read their own credentials, so these denies do not break them. `tests/least-privilege/run-tests.sh` fails if any bot folder lacks the web denies, and checks that the commands each bot's job needs stay allowed.

## Known limits

- On the current server the automations run in an existing folder workspace (`folder:<id>`). That id is different on each host, so the files do not record it, and the script passes no `--workspace`. Not yet checked: which workspace `orca automations create --bot` picks on a fresh server.
- The prompts still name the Orca EM as "Alerts EM" (for example `bot:Alerts\ EM`), as they do on the live server today. Fixing that is a behavior change for another ticket.
- The Director of Engineering applies these files with "GitHub: PR merged in grokbot-demo (apply bots)". Like the EM's merge automation, it is a 10-minute schedule with a precheck, not the merge event, so no model runs for a merge that does not touch `orca/`. The precheck, `bin/orca-changes.sh`, fetches `main` in `/var/lib/orca/workspace/grokbot-demo` and compares it with the last applied commit in the bot's `.state/last-applied-sha`. It wakes the bot when `orca/` changed since then, when a bot defined in `orca/bots/` has appeared on the server since the last apply (`.state/known-bots`, from `orca bot list --json`), or when a repo bot is missing and no card was offered for it in the last 24 hours (`.state/offered-bots`, `DOE_REOFFER_HOURS`). The run offers a card for each bot `apply.mjs` lists as missing and records it with `orca-changes.sh --offered`. The bot pulls, runs `apply.mjs --plan`, then `apply.mjs`, records the commit only after a good apply, and reports to its owner in its chat (`resultsTo: chat`). On its first check (no state file) it records the current `main` and the bots on the server, and runs only if a repo bot is missing, so apply anything older by hand once (step 4 above). It runs on `claude-sonnet-5-5` (`"model"` in the file, `--model` in `orca automations create`), a cheaper model than the bot's default.
- The Reviewer sweep automation (`Review new PRs (sweep)`, every 15 minutes) is created disabled. Enabling it is the owner's decision.
- Tests: `npm test` runs `test/orca.test.ts`, which runs `orca/tests/<bot>/run-tests.sh` (needs `bash` and `jq`).
- The nightly drift check described in `AGENTS.md` does not exist yet (`docs/eng-24.md`, section 5.4). Applying after a merge is the Director of Engineering automation above, once that is applied; until then, run the script by hand.
