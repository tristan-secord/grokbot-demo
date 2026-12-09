# ENG-24: Create Orca Bots from Code

Ticket: https://linear.app/tristan-secord/issue/ENG-24/create-orca-bots-from-code

> Check if there is any way with a self hosted Orca server to create orca bots from code. Ideally, all the bots definitions, skills they use are in a repo, it can be cloned and applied, and when a new person joins the org, they're running on a separate VM, their own orca bot spin-up, but they have the same definitions.

Status: research and proposal. This is a design document only, as the owner decided (see the PR). It changes no code, no bot file and no infrastructure. Facts are marked **Verified** with how they were checked. Everything else is **Proposed** and needs a human decision. Gaps are listed under [Open questions](#7-open-questions).

## 1. Short answer

**Partly.** Orca 1.4.299 (the CLI on this host) has no command that creates or updates a bot from a definition file. There is no `orca bot apply`, `orca bot export` or `orca bot edit`. Creating a bot always ends with a person pressing **Create bot** on a card.

Everything after creation can be scripted:

- the bot's instructions and skills are plain files in the bot's folder on the Orca host;
- its MCP tools (`orca bot tools add`) and automations (`orca automations create --bot`) are CLI commands;
- a headless Orca can run on a VM (`orca serve`).

So "clone and apply" works today as **one click per bot per new VM, then a script**. A fully hands-off apply needs either a feature from Orca or writing to undocumented internal files. Section 5 proposes the first, safer option, and section 6 lists what to ask Orca for.

## 2. What the CLI offers (Verified)

Checked against `orca --help`, `orca <command> --help` and `orca agent-context --json` on Orca 1.4.299, on 2026-12-08.

| Need | Command | What it does | Fit |
| --- | --- | --- | --- |
| Create a bot | `orca bot create --offer --name --purpose [--on <server>] [--template] [--agent]` | Puts a card in the calling bot's chat. "It is created only when they accept." `--purpose` becomes the first line of the new bot's `SOUL.md`. `--on` proposes the bot on a saved remote Orca server. | Not declarative. It needs a person and an existing bot chat to run from. |
| Import a bot | `orca bot import sources / read / plan / done` | Brings bots over from OpenClaw, Hermes or OpenBot, through plan and summary cards the owner ticks. | Only those three apps. Also needs a person. |
| List bots | `orca bot list` | Name, agent, id address, purpose, chat count. | Usable for idempotent checks ("does this bot exist?"). |
| Bot tools | `orca bot tools add <url\|command> --bot <name>`, `tools rm`, `tools connect` | Gives one bot its own MCP server. Browser sign-in needs `tools connect` once. | Scriptable. |
| Automations | `orca automations create --bot <name> (--trigger <cron> \| --on "<source>.<event> ...")`, plus `list`, `edit`, `remove` | Schedules (cron, presets, RRULE) or events. GitHub events include `github.pr_opened`, `github.pr_merged`, `github.comment` and `github.ci_failed`. Slack and Linear events exist too. `--precheck <command>` can skip a run. | Scriptable. It covers both the bots' `triggers:` and a sync job. |
| Skills (Orca's own) | `orca skills install / update / list / get` | Installs **only the skill guides bundled with this Orca build**. | Not a way to install our skills from a repo. |
| Skills (sharing) | `orca skills share --skill ... --bundle-name` | Publishes installed skills behind an unlisted link. It needs a default-off permission in Settings → Share Skills. | One-way publish. Not a repo-driven apply. |
| Plugins | `orca plugin install <owner/repo[@ref]\|git-url\|dir> [--approve <fingerprint>]` | Installs from a Git repo, pinned to a commit. A plugin that runs code needs an approval fingerprint. | Installs from Git, but plugins are UI and hook extensions, not bot definitions. |
| Headless host | `orca serve [--project-root <path>] [--recipe-json]` | Runs Orca without a window. `--recipe-json` is "from VM recipes". | Fits the one-VM-per-person setup. |
| Pair a VM | `orca environment add --name --pairing-code`, `orca pair` | Saves a remote runtime, so a laptop (or `bot create --on`) can target the VM. | Fits. |

Corrections to earlier research passed on by the EM:

- "Skills can be installed from a Git repo" is **not right for skills**. `orca skills install` only installs Orca's bundled skills. Plugins install from Git; skills do not.
- "orca bot create --offer only proposes a bot as a card the owner must accept" is **right**.
- "Automations can be scheduled" is **right**, and they can also start on GitHub events such as `github.pr_merged`.

## 3. How a bot is stored on the host (Verified, undocumented)

Read on this host under `/var/lib/orca/profile/` (the Orca profile directory). Orca does not document this layout. It is the current behaviour of 1.4.299, not an API.

```
<profile>/bots/<slug>/
  bot.json        id, name, agent, avatar, members   — "Orca writes this file … edits to them are replaced"
  AGENTS.md       Orca's standing preamble             — Orca-owned, replaced on edit
  CLAUDE.md       "@AGENTS.md"                         — Orca-owned, replaced on edit
  SOUL.md         who the bot is and how it works     — editable; the alerts-em copy differs from its SOUL.md.orig template
  MEMORY.md, memory/   the bot's memory               — state; lines removed outside `orca bot memory forget` are put back
  skills/<name>/SKILL.md   the bot's own skills, with YAML frontmatter (name, description)
  bin/            helper scripts the bot runs
  .claude/settings.json
<profile>/bot-linked-skills/<bot-id>/   linked skills per bot id
<profile>/bot-items.sqlite, bot-work.sqlite, …   registry and work state (not inspected)
```

What this means:

- `SOUL.md` and `skills/<name>/SKILL.md` are the parts a definition repo can own. Writing them is a plain file copy.
- `bot.json`, `AGENTS.md` and `CLAUDE.md` belong to Orca and are rewritten. The bot's existence is recorded in Orca's own databases. Creating a bot by writing a folder is **not** supported, and this design does not do it.
- The layout can change in any Orca release. An apply script must check the Orca version and stop on a version it does not know (Proposed).

## 4. The repo today (Verified)

- `grokbot/bots/*.md` holds seven bots: chief-of-staff, alerts-em, market-data-em, portfolio-em, reviewer, qa, investigator. Each has YAML frontmatter (`name`, `title`, `role`, `services`, `skills`, `triggers`) and a Markdown body.
- `grokbot/skills/*.md` holds flat skill files. Their names match the `skills:` lists, and `test/grokbot.test.ts` checks that.
- `AGENTS.md`, `README.md` and `grokbot/README.md` say a sync routine overwrites the live bots from these files on every merge to `main`, and a nightly drift check restores the repo version. **Neither exists in the repo.** `.github/workflows/` has only `ci.yml` (typecheck and test). No script or Orca automation on this host does a sync. The only automation here is "Pick up next Alerts ticket", which is disabled.
- The bots live on this host are "Alerts EM" and "Developer". Developer is not in `grokbot/bots/`. The repo's seven bots are not all live here, and the live Alerts EM's `SOUL.md` and skills (`project-lead`, `ticket-breakdown`, `ticket-dispatch`) differ from `grokbot/bots/alerts-em.md`. Repo and host have already drifted.

Fixing the wording in `AGENTS.md` and the READMEs is outside this ticket. It is open question 1.

## 5. Proposed design: clone, create once, apply

### 5.1 Mapping from repo to Orca (Proposed)

| Repo | Orca | How |
| --- | --- | --- |
| `grokbot/bots/<slug>.md` `title` | bot name | Used in `bot create --offer --name` and as the `--bot` selector. |
| frontmatter `role` | first line of `SOUL.md` | `bot create --purpose`. Rewritten by apply. |
| Markdown body | `SOUL.md` | Apply writes `# <title>`, the role line, then the body. |
| `skills:` list | `bots/<slug>/skills/<skill>/SKILL.md` | Apply copies `grokbot/skills/<skill>.md` and adds `name:` and `description:` frontmatter. Each repo skill would need a one-line description, which is a repo change. |
| `triggers:` (`pull_request.opened`, `comment:/review`, …) | `orca automations create --bot <title> --on "github.pr_opened …"` | Apply maps each trigger to an `--on` event. The mapping table lives in the apply script. |
| (new, optional) `tools:` | `orca bot tools add` | Only if a bot needs its own MCP server. Not in the repo today. |
| `services:` | none | Documentation only. |

Memory (`MEMORY.md`, `memory/`) is never written by apply. It is state, as `AGENTS.md` already says.

### 5.2 New-person flow (Proposed)

```
 1. Provision VM ──► 2. Install Orca, `orca serve --project-root …` (headless)
                         │
 3. Pair the person's laptop to it (`orca environment add`) and sign agents in (`orca account add`)
                         │
 4. Clone grokbot-demo on the VM
                         │
 5. `grokbot/scripts/apply --plan`   reads grokbot/bots + skills, runs `orca bot list`,
                                     prints which bots are missing
                         │
 6. For each missing bot: one `orca bot create --offer --on <vm>` card ──► person presses Create bot
                         │          (one click per bot, only the first time on that VM)
 7. `grokbot/scripts/apply`          writes SOUL.md and skills/ per bot, creates or edits
                                     automations and tools, records the commit applied
                         │
 8. Sign in connectors per bot (GitHub, Linear, Slack) — browser, once
```

Steps 1 to 4 and 7 can be one VM recipe (`orca serve --recipe-json`). Steps 6 and 8 need the person. Everyone gets the same definitions, because every VM applies the same commit of `grokbot/`.

### 5.3 The apply script (Proposed)

Where: `grokbot/scripts/apply` (or `scripts/grokbot-apply.ts`, to be decided). Properties:

- **Idempotent.** It compares file hashes and skips unchanged files. It finds automations by a fixed name prefix (`grokbot:<slug>:<trigger>`) and edits them instead of making duplicates.
- **Repo wins for owned files only.** It owns `SOUL.md`, `skills/<skill>/` for listed skills, and `grokbot:`-prefixed automations. It removes skills and automations it created that the repo no longer lists. It never touches memory, chats, connectors, `bot.json`, `AGENTS.md` or `CLAUDE.md`.
- **Dry run.** `--plan` prints the diff and changes nothing. A nightly run in this mode is the drift report.
- **Version guard.** It stops on an Orca version it was not tested against, because section 3 is undocumented.
- **Never creates a bot.** It reports missing bots and prints the `bot create --offer` command for them.

### 5.4 Keeping hosts in sync (Proposed)

This would make the "sync on merge" and "nightly drift check" in `AGENTS.md` real:

- **On merge.** An Orca bot automation on each host, `--on "github.pr_merged …"` scoped to this repo (how `in=` names a GitHub repo is not shown in `trigger-options`, so this needs checking), with a `--precheck` that exits non-zero unless the merge touched `grokbot/bots` or `grokbot/skills`. The run does `git pull` and then `apply`. Each person's VM syncs itself, so no central job needs access to every VM.
- **Nightly.** `--trigger daily` runs `apply --plan`, then `apply`. It reports what it restored to the owner's chat or a Slack channel.

Both automations need a bot to run as. That is open question 4.

### 5.5 Alternatives considered

| Option | Why not (now) |
| --- | --- |
| Write the bot folder and Orca's sqlite directly, with no card | Undocumented, could break on any release, and risks corrupting Orca state. Rejected. |
| Make each repo bot an Orca plugin installed from Git | Plugins extend Orca's UI and hooks. They do not define bots, and code plugins need approval. Does not fit. |
| `orca skills share` bundles | One-way publish of installed skills behind an unlisted link. No bot definitions, and default-off. Could share skills, not apply bots. |
| One shared Orca host for everyone | Contradicts "their own VM". It is also an ENG-25 question (per-developer runtime). |
| Ask Orca for a declarative `orca bot apply` | The best long-term answer. See section 6. Does not block 5.2. |

## 6. What to ask Orca for

A feature request, if the team wants a hands-off apply (Proposed wording):

1. `orca bot apply <dir>` or `orca bot create --from <file>` that creates or updates a bot without a card, for a host owner or admin, with `--dry-run`.
2. A supported way to set a bot's `SOUL.md` and skills (for example `orca bot skills add <dir> --bot`), instead of writing to the profile folder.
3. `orca bot export <bot>` to the same format, to seed the repo from bots that exist today.
4. A stable, documented bot folder layout, or a version number for it.

## 7. Open questions

1. **Docs that describe a sync that does not exist.** `AGENTS.md`, `README.md` and `grokbot/README.md` describe a sync and a drift check that are not built. Do we correct them now, or build 5.4? Either is a separate PR for human review.
2. **Is the one-click create acceptable?** Is one click per bot per new VM acceptable, or is fully hands-off a must, which would mean waiting on Orca (section 6)?
3. **Which bots go on a new person's VM?** All seven, or a subset? Reviewer and QA may stay shared, which is the same as ENG-25 open question 5. Developer is live but not in `grokbot/bots/`. Should it be added?
4. **Which bot runs the sync automations?** Options: each person's Chief of Staff, or a small dedicated "Grokbot Sync" bot.
5. **Where the apply script lives and its language.** `grokbot/scripts/` would sit under `grokbot/`, which is human-reviewed. `scripts/` at the root would not.
6. **Skill frontmatter.** Orca skills need a `description:`. Do we add it to each `grokbot/skills/*.md`, or derive it from the first line?
7. **Trigger mapping.** How do the repo's trigger names map to Orca events (`pull_request.opened` to `github.pr_opened`, `comment:/review` to `github.comment contains="/review"`)? Do we rename them in the repo to match Orca?
8. **VM provisioning.** Is the per-person VM part of `infra/` Terraform (GCP, like the harness) or set up by hand? Who owns the VM recipe?
9. **The first bot on a fresh VM.** `bot create --offer` runs "from a bot's chat". It is not verified whether a fresh Orca install has a bot to run it from, or whether the person creates the first bot in the app. Either way, the person can create bots from their laptop with `--on <vm>`.
10. **Relationship to ENG-25.** ENG-25 open question 4 asks how the sync reaches per-developer bot instances. This design answers it: each VM applies to itself. Confirm that this is the intended direction.
