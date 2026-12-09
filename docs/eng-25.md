# ENG-25: Define Auth

Ticket: https://linear.app/tristan-secord/issue/ENG-25/define-auth

> Using Orca Cloud, come up with an architecture such that we have eight developers using Orca, each with their own bots, running their own scoped work, their own conversations. We can use Orca Cloud to manage logins and single sign-on.

Status: proposal. This is a design document only, as the owner decided (see the PR). It changes no code, no bot file and no infrastructure. Choices the owner has answered are marked **Decided (owner)**. Every other choice that is not already in an approved plan is marked **Proposed** and needs a human decision before work starts. Gaps are listed under [Open questions](#open-questions).

## 1. Goals

1. Each of the eight developers signs in to Orca with their own identity, through single sign-on managed by Orca Cloud. No shared logins.
2. Each developer has their own bots. A developer's bots act for that developer and are not visible to, or drivable by, another developer unless shared on purpose.
3. Each developer's work is scoped: their bots and agents only see and change the tickets, worktrees, branches and tasks that belong to that developer.
4. Each developer's conversations (bot chats, agent sessions, Slack threads) are their own.
5. Offboarding one developer removes all of their access in one place.

Non-goals: changing the Folio services, changing the AI Agent Harness decisions in `grokbot/plans/ai-agent-harness.md`, and choosing an identity provider (open question).

## 2. What exists today

These are facts from the repo and the Orca CLI, not proposals.

- **Bots are defined in the repo.** `grokbot/bots/*.md` (Chief of Staff, three service EMs, Reviewer, QA, Investigator) and `grokbot/skills/*.md` are the source of truth. On every merge to `main` a sync routine overwrites the live bots, and a nightly drift check restores the repo version. A bot never edits its own or another bot's definition; changes are pull requests for human review.
- **Changing state lives in `grokbot/projects.md` and `grokbot/plans/`.** A project's Slack channel, when empty, means "DM the human who started the project".
- **Orca concepts available today** (from `orca --help`):
  - *Hosts and environments*: an Orca runtime runs on a machine; `orca environment add` pairs a remote runtime with a pairing code; `orca serve` runs a headless runtime.
  - *Accounts*: `orca account add` registers a managed agent account (Claude, Codex, ...) on a host; `orca account select` picks the one new agent launches use.
  - *Bots*: each bot has an owner (`botOwner` on worktrees it creates), its own chats (`orca bot chats`), its own connectors (`orca bot connectors` shows, per service, who the bot acts as and whether it is signed in) and its own tools (`orca bot tools`).
  - *Worktrees*: each worktree records its linked Linear issue, PR, status and the bot that created it.
  - *Orchestration*: runs, tasks and dispatches, each with a coordinator and workers identified by Orca session ids.
- **AI Agent Harness (approved decisions, plan in progress).** Only EM bots start agent tasks; an EM bot can stop only a task it started (T12); stop-all and key revocation are human-only (Tristan); agent credentials (GitHub App, Anthropic API key from a ZDR org, Linear key) are held by a proxy and never by the task VM; humans merge, `main` is protected.

What Orca Cloud provides for SSO (protocol, supported identity providers, directory sync, roles) is not documented in this repo or in the CLI. Section 4 states the capabilities this design needs; confirming them is open question 1.

## 3. Architecture overview

```
                      Company identity provider (open question 2)
                                   │  SSO (SAML / OIDC)
                                   ▼
                    ┌──────────────────────────────────┐
                    │ Orca Cloud organization           │
                    │  - users: 8 developers + admins   │
                    │  - roles: Admin, Developer        │
                    │  - session / device management    │
                    └──────────────┬───────────────────┘
          signed-in identity       │       one per developer
       ┌───────────────────────────┼───────────────────────────┐
       ▼                           ▼                           ▼
 ┌──────────────┐           ┌──────────────┐            ┌──────────────┐
 │ Dev A        │           │ Dev B        │    ...     │ Dev H        │
 │ Orca runtime │           │ Orca runtime │            │ Orca runtime │
 │ headless on  │           │ headless on  │            │ headless on  │
 │ a server,24/7│           │ a server,24/7│            │ a server,24/7│
 │  bots owned  │           │  bots owned  │            │  bots owned  │
 │  by Dev A    │           │  by Dev B    │            │  by Dev H    │
 │  chats, runs,│           │  chats, runs,│            │  chats, runs,│
 │  worktrees   │           │  worktrees   │            │  worktrees   │
 └──────┬───────┘           └──────┬───────┘            └──────┬───────┘
        │ connectors act as the developer or as a shared app (§6)
        ▼                           ▼                           ▼
   GitHub · Linear · Slack · AI Agent Harness MCP (EM-bot identity → owner)

 Each developer's Mac runs only the Orca client, paired to that developer's
 server runtime (`orca environment add`), for chatting and reviewing.
```

Three layers, each with one owner:

| Layer | Holds | Owner of truth |
| --- | --- | --- |
| Identity | Who a person is, whether they may sign in, their role | Identity provider, synced into Orca Cloud |
| Runtime | A developer's bots, chats, agent sessions, worktrees, orchestration runs | That developer's Orca runtime |
| Definition | What each bot role does and its skills | `grokbot/bots/`, `grokbot/skills/` in this repo |

## 4. Identity and single sign-on

**Proposed.**

1. **One Orca Cloud organization** for the team. Sign-in is SSO only; password and personal-account sign-in are disabled for the organization.
2. **The identity provider is the source of truth for membership.** A group in the identity provider (for example `orca-developers`) grants the Developer role; a second group (for example `orca-admins`) grants Admin. Directory sync (SCIM or equivalent) is used if Orca Cloud supports it, so that removing a person from the group removes their Orca access without a manual step.
3. **Roles.**
   - *Developer*: owns their runtime, their bots, chats and runs. Cannot see or drive another developer's bots or chats.
   - *Admin* (Tristan, plus a backup to be named): manages organization membership and settings, and is the only role that runs the harness stop-all and key revocation (already decided in the harness plan).
4. **Sessions.** SSO sessions expire on the identity provider's policy; MFA is enforced at the identity provider. Pairing a new device or remote runtime (`orca environment add`) requires a signed-in session of the same user.

Capabilities this needs from Orca Cloud, to confirm (open question 1): SSO enforcement per organization, group-to-role mapping, directory sync or a deprovisioning hook, and an admin view of members and paired runtimes.

## 5. Per-developer runtime, bots and conversations

### 5.1 Runtime

**Decided (owner): each developer's runtime runs on a server, always on, for 24/7 automation; not on the developer's Mac.**

- **One Orca runtime per developer.** A runtime belongs to exactly one signed-in user. Bots, chats, agent sessions, worktrees and orchestration runs live in that runtime, so separation of conversations follows from separation of runtimes rather than from per-record access checks.
- **Headless on a server.** Each runtime runs headless with `orca serve` and stays up around the clock. It does not depend on anyone being signed in on a laptop.
- **The Mac is only a client.** A developer's Mac pairs to their own server runtime with `orca environment add` and is used to chat with their bots and review work. Closing the laptop, or the laptop being offline, does not stop the runtime or its bots.
- **24/7 automation.** EM and Developer bots keep picking up tickets and handing them off to developers through the night with nobody signed in on a laptop. A developer who opens their Mac in the morning sees the overnight chats, runs, worktrees and pull requests in their paired runtime.

Not decided: whether the eight runtimes share one server or each gets its own host (open question 3). Either way there is still one runtime per developer.

### 5.2 Bots

The bot *roles* stay defined once, in `grokbot/bots/` and `grokbot/skills/`. What changes is that each developer gets their own *instances* of the roles they use.

**Proposed.**

- Each developer's runtime runs its own instances of the bot roles, owned by that developer (the existing `botOwner` field). Instance names carry the owner, for example `portfolio-em@dev-a`.
- Each instance has its own memory, chats, connectors and tools. Memory is state, as `AGENTS.md` already says; it is per instance and is never merged across developers.
- Definitions are not forked per developer. A developer who wants a different rule opens a pull request against `grokbot/`, as today.
- The sync routine and nightly drift check today overwrite "the live bots" from the repo. With eight copies, the sync must update every developer's instances of a role from the same file. How the sync addresses per-developer instances is open question 4; this design does not change the sync.
- Shared, team-wide roles: whether the Reviewer and QA stay as single shared bots (one verdict per PR, as `review-loop` expects) or are also per developer is open question 5. **Proposed:** keep Reviewer and QA shared, because they act on pull requests, not on a developer's conversation.

### 5.3 Conversations

- A bot chat belongs to the bot instance, and so to its owner. Another developer cannot list or open it (`orca bot chats` only shows the caller's bots).
- Agent sessions started by a developer's bot are linked to that developer's worktree and orchestration run. Full-text session search (`orca search`) runs against one runtime, so it only searches that developer's sessions.
- Slack: a bot instance DMs its own owner. A project with a channel in `projects.md` posts ticket threads in that channel and tags the owning developer; it does not post into another developer's DMs.
- Harness sessions (`ask_em`, `resume`): the question goes to the EM bot instance that started the task, which is the owner's instance. Only that instance, or its owner, resumes the session.

## 6. Scoped work

Work is scoped by the developer who owns the bot instance.

| Resource | Scope rule (Proposed unless noted) |
| --- | --- |
| Linear tickets | A developer's bots act on tickets assigned to that developer, or on projects in `projects.md` where that developer is named. A bot asked to work on another developer's ticket asks its owner first. |
| Worktrees | Each worktree records its owner (`botOwner`) and its Linear issue. One worktree per ticket. A bot only works in worktrees its owner owns. |
| Branches | Branch names come from the ticket (harness decision: `<ticket id>-<description>`, set by the harness). Bots push only their task's branch. `main` is protected; humans merge (existing). |
| Orchestration | A run is created and coordinated by one developer's bot. Workers report only to that coordinator (existing behaviour). |
| Harness tasks | Only EM bots start tasks; an EM bot stops only tasks it started (decided, T12). With per-developer EM instances, each EM instance is a distinct identity at the harness MCP server, mapped to its owner, so "tasks it started" also means "tasks its owner's bot started". Stop-all is Admin only (decided). |

### 6.1 Who the bots act as

Each connector (GitHub, Linear, Slack, Google) either signs in as the developer or acts as a shared app. **Proposed:**

- **GitHub:** bots push branches and open PRs through the GitHub App (as the harness already does), with the owning developer named in the PR body. Developers review and merge with their own GitHub accounts. A bot never holds a developer's personal token.
- **Linear and Slack:** one shared bot app per service, with the owner recorded on each comment or message. Per-developer sign-in is the alternative; which one is open question 6. This overlaps with harness open question 6 (Linear identity).
- **Model provider accounts:** the harness requires API keys from the Commercial org with ZDR, held only by the proxy. Agents that a developer's bots start on that developer's server runtime (accounts registered there with `orca account add`) would use whatever account is registered on the runtime, for example the developer's own Claude login, unless we require otherwise. Whether agents on the server runtimes must also use the ZDR org is open question 7.

## 7. Lifecycle

**Onboarding** (Admin, then developer):

1. Admin adds the person to the identity provider group. Directory sync creates the Orca Cloud user with the Developer role.
2. The developer's headless runtime is started on the server (`orca serve`; who operates the servers is open question 3). The developer signs in to Orca with SSO and pairs their Mac to it as a client (`orca environment add`).
3. Developer's runtime receives instances of the shared bot roles from the repo definitions (mechanism: open question 4).
4. Developer signs in each connector that is per developer (if any, per open question 6).
5. Admin adds the developer to the GitHub organization and Linear team.

**Offboarding** (Admin):

1. Remove from the identity provider group. SSO sign-in stops; directory sync deactivates the Orca Cloud user and revokes their paired clients. That developer's server runtime is shut down, so their bots stop picking up work overnight.
2. Stop that developer's running harness tasks (an Admin action; the harness has no per-owner stop today, see open question 8).
3. Reassign open tickets and PRs. Decide whether the developer's bot memory and chats are archived or deleted (open question 9).
4. Remove from GitHub and Linear.

## 8. Security notes

- No shared login exists anywhere in the design; every human action traces to one SSO identity, and every bot action traces to one bot instance and its owner.
- Bot definitions cannot be changed from a runtime; they change by reviewed pull request (existing rule), so one developer cannot change another developer's bots' instructions.
- Secrets for agents stay in the harness proxy (existing). Per-developer runtimes hold only that developer's connector sign-ins.
- Admin is two people at most; the stop-all and key revocation stay human-only.

## 9. Open questions

Each needs an answer from the owner before implementation tickets are written. Nothing here is decided by this document.

1. **Orca Cloud capabilities.** Does Orca Cloud support SSO enforcement per organization, group-to-role mapping, directory sync (SCIM) or a deprovisioning hook, and an admin view of members and paired runtimes? Which protocol (SAML, OIDC)?
2. **Identity provider.** Which provider (for example Google Workspace, Okta, Microsoft Entra), and is MFA already enforced there?
3. **Server layout.** Runtimes run headless on a server, always on (decided by the owner). Do the eight per-developer runtimes share one server, or does each get its own host? Where do the servers live and who operates them?
4. **Bot sync with per-developer instances.** How the merge-to-`main` sync and the nightly drift check address eight instances of each role, and how instances are named.
5. **Shared or per-developer Reviewer and QA.** Proposed shared; needs confirmation.
6. **Connector identity.** For Linear and Slack, a shared bot app with the owner recorded, or each developer's own sign-in?
7. **Model accounts for agents on the server runtimes.** Must agents started from a developer's server runtime use the ZDR Commercial org, as harness tasks do, or may they use the developer's personal Claude login registered on that runtime?
8. **Per-owner stop.** Should Admin (or the owner) be able to stop all harness tasks of one developer, between "one task" and "stop-all"?
9. **Data on offboarding.** Are a departing developer's bot memory, chats and saved sessions archived (and for how long) or deleted?
10. **Visibility between developers.** Should a lead or Admin be able to read other developers' bot chats or sessions (for example for incident review), or are they strictly private?
11. **Admins.** Who besides Tristan holds the Admin role?
