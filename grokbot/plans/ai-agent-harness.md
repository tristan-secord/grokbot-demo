# AI Agent Harness

Slug: `ai-agent-harness`
Lead EM: AI Harness EM
Status: draft

Fill a section only from what the human, or a consulted EM describing their current contract, actually said. If a section would require a guess, leave the gap under Open Questions and do not invent the rest.

## Summary

The production version of "setup C": a harness that runs Claude Code on Google Cloud VMs in project `spaces-poc-513618`. EM bots start tasks and drive them over MCP. Each task runs on its own fresh VM, which is used once and destroyed, and ends in a pull request. Sessions are saved to a GCS bucket and stay resumable for 30 days. A run can stop to ask the EM a question, and the EM (or a human, through the same resume path) can continue the same session later, for example to change a PR. Claude only, with ZDR required for January. Security controls (isolation, a token-hiding proxy as the only egress path, GitHub App guardrails, logging, hard per-task limits, and a human-only stop-all) are in scope for January. Alerting and paging are Later.

Goal (Tristan, Dec 7 2026): a working end-to-end version this week, and the full build before engineers start in January.

Not in this plan, because no decision was given: moving the existing `ticket-breakdown` skill or any EM bot from dispatching Cursor agents to using the harness; running Reviewer or QA on agent PRs; models other than Claude. The Folio services (Portfolio, Market data, Alerts, Apps) are untouched.

## Decisions log

| Decision | Choice | Who decided |
| --- | --- | --- |
| Approach | Our own GCP VM harness running Claude Code, driven by the EM bots over MCP. Chosen over Claude Managed Agents, mainly for ZDR. | Tristan Secord, Dec 7 2026 |
| Models | Claude only at launch. | Tristan Secord, Dec 7 2026 |
| ZDR | Must-have for January. Use Claude Code with API keys from a Commercial org that has Legacy ZDR. Tristan arranges ZDR with Anthropic sales; it is enabled per org. Claude Code metrics logging is off. Covered Models (Fable and Mythos 5.x) are excluded. | Tristan Secord, Dec 7 2026 |
| Who starts tasks | Only EM bots start agent tasks. | Tristan Secord, Dec 7 2026 |
| Concurrency | More than 30 tasks at peak. Hard cap of 100 concurrent tasks. | Tristan Secord, Dec 7 2026 |
| Per-task limits | 60 minutes and $10 per task. | Tristan Secord, Dec 7 2026 |
| Isolation | One fresh VM per task, used once and destroyed. A warm pool of pre-booted single-use VMs is allowed for speed. There is no shared reuse. | Tristan Secord, Dec 7 2026 |
| Session persistence | Sessions stay resumable for 30 days. On stop, save session state (the `~/.claude` transcript plus workdir and branch) to a GCS bucket. | Tristan Secord, Dec 7 2026 |
| Resume | A resume starts a new VM, restores the saved state, and runs `claude --resume <id>`. A lock allows only one resume per session at a time. | Tristan Secord, Dec 7 2026 |
| Agent questions | The agent can ask questions through an `ask_em` tool. It stops the run cleanly, saves the session, and sends the question with session id, branch and ticket straight to the EM bot and as a comment on the Linear ticket. | Tristan Secord, Dec 7 2026 |
| Answering | The EM answers through a resume tool (session_id + message). If the EM bot cannot answer, it escalates to Tristan in Slack. The same resume path is how humans jump in to ask for PR changes. | Tristan Secord, Dec 7 2026 |
| Branch names | The harness sets the branch name from the ticket. The agent never chooses it. (Avoids the same-branch clash seen in testing.) | Tristan Secord, Dec 7 2026 |
| Review of agent PRs | Agent PRs skip the Reviewer and QA bots for now. | Tristan Secord, Dec 7 2026 |
| Code and infrastructure | Code lives in grokbot-demo under `infra/harness`. All infrastructure is in Terraform. | Tristan Secord, Dec 7 2026 |
| GCP project | `spaces-poc-513618` for now. | Tristan Secord, Dec 7 2026 |
| Image hardening | Hardened image baked with Claude Code, the harness scripts and kill_all v2. No external IP, IAP-only SSH, Shielded VM, automatic patching. In scope for January. | Tristan Secord, Dec 7 2026 |
| Service account | Least-privilege service account. In scope for January. | Tristan Secord, Dec 7 2026 |
| Secrets | Secrets live in Secret Manager. In scope for January. | Tristan Secord, Dec 7 2026 |
| Egress | Default-deny egress with an allowlist (Anthropic API, GitHub, npm) via a Cloud NAT static IP or an FQDN proxy. In scope for January. Detailed by "Egress design" below. | Tristan Secord, Dec 7 2026 |
| Token-hiding proxy | A token-hiding proxy so the agent never sees real tokens. In scope for January. | Tristan Secord, Dec 7 2026 |
| GitHub guardrails | Protect `main`. The token or GitHub App can only push branches and open PRs. In scope for January. | Tristan Secord, Dec 7 2026 |
| Logging | Run logs, VPC flow logs, and transcripts in GCS. In scope for January. | Tristan Secord, Dec 7 2026 |
| Anthropic workspace | A separate Anthropic API workspace for agents, with a spend limit. In scope for January. | Tristan Secord, Dec 7 2026 |
| Kill tier 1 (superseded) | Automatic harness tripwires stop a single task on the time limit, the cost limit, a blocked-egress attempt, or a push to `main`, then alert Tristan. Alerting removed; see "Kill switch" and "Blocked-egress and push-to-main stops" below. | Tristan Secord, Dec 7 2026 |
| Kill tier 2 | An EM bot can stop a single task it started. | Tristan Secord, Dec 7 2026 |
| Kill tier 3 (superseded) | Human only: stop-all across every VM, and API key revocation in the Console. On a coordinated attack the harness pages Tristan. Paging removed; see "Alerts and paging" below. | Tristan Secord, Dec 7 2026 |
| Testing | Rerun T1 and T2 end to end. Run an `ask_em` round trip, a resume-to-change-PR test, and the kill drill including key revocation timing. | Tristan Secord, Dec 7 2026 |
| Timeline | Tristan hopes for a working end-to-end version this week. The full build lands before engineers start in January. | Tristan Secord, Dec 7 2026 |
| Egress design | The token-hiding proxy is the only egress path. Task VMs get no external IP. The firewall denies all egress except to the proxy. The proxy allowlists domains (Anthropic API, GitHub, npm registry, Linear) and injects credentials; GCS and googleapis go through Private Google Access. The proxy runs behind Cloud NAT with a static IP. | Proposed by AI Harness EM at Tristan's request, Dec 7 2026. Tristan to confirm in plan review. |
| Tokens hidden | All tokens are hidden: GitHub, Anthropic and Linear. The VM never holds a real credential. | Tristan Secord, Dec 7 2026 |
| GitHub credential | A GitHub App. The proxy mints short-lived installation tokens. | Tristan Secord, Dec 7 2026 |
| Branch name format | The ticket identifier plus a description, for example `TRI-7-add-format-edge-tests`. Set by the harness. | Tristan Secord, Dec 7 2026 |
| One task per ticket | One branch and one live task per ticket. A start while a task runs is refused and the EM bot gets that task's session id. A start when a paused, finished or changes-requested session exists resumes that session on the same branch. A start after the ticket's PR merged gets a fresh branch from `main` with a new description. Enforced with the resume lock. | Proposed by AI Harness EM, Dec 7 2026. Tristan to confirm in plan review. |
| Alerts and paging | Descoped for January. No coordinated-attack page, no tripwire alerting. Moved to Later. | Tristan Secord, Dec 7 2026 |
| Kill switch (replaces tiers 1 and 3 above) | Human only. Tristan runs stop-all, which stops all traffic, and key revocation, with a script and a runbook. The 60-minute and $10 per-task caps stay as hard limits that end the task, with no alert. An EM bot can still stop a task it started. | Tristan Secord, Dec 7 2026 |
| Blocked-egress and push-to-main stops | Kept for January as task-stop only, with no alert. They are cheap because the proxy already sees every request: a request to a non-allowlisted host, or a git push to any ref other than the task's own branch (including `main`), is refused and that one task is stopped. | AI Harness EM, Dec 7 2026, as delegated in Tristan's instructions ("keep them as task-stop only if cheap"). |
| Lock mechanism | A Firestore table holds the per-session and per-ticket locks and the ticket records. | Tristan Secord, Dec 7 2026 |
| Changes-requested (January) | A human or EM-bot comment on the agent's PR triggers a resume of that ticket's session. When the Reviewer and QA bots are re-enabled for harness PRs, their changes-requested verdict triggers the same resume (Later). | Tristan Secord, Dec 7 2026 |
| Credentials | The GitHub App private key, the Anthropic API key and the Linear key are Secret Manager secrets. Terraform creates the secret containers only; Tristan adds the values by hand, so they never land in code or Terraform state. Only the proxy's service account has `secretAccessor`; the task-VM service account has none. The proxy mints repo-scoped GitHub installation tokens that last about 1 hour. | Recorded Dec 7 2026 as Tristan's decision per the lead's instruction; written up by AI Harness EM in answer to Tristan's question "How would the proxy get the tokens?". Tristan to confirm in plan review. |

`Who decided` is the human's name for a product, money, or schema choice. Another EM may be listed only when they described their service's current contract. An empty choice stays an open question.

## Open Questions

Listed in priority order.

1. **Confirm the AI Harness EM proposals.** The egress design and the one-task-per-ticket rules in the Decisions log were proposed by AI Harness EM. The credentials write-up answers Tristan's question and is also marked for his confirmation. Tristan to confirm or change them in plan review.
2. **Rollout order.** What ships first and in what order. Turn-off is now the human stop-all (T15); the rollout order is not decided.
3. **Where the controller runs.** What launches and destroys task VMs and hosts the MCP server (a VM, Cloud Run, or other), and what happens to orphaned VMs if it dies mid-task. Not decided.
4. **New MCP server or extend the existing one.** Whether the harness is a new MCP server or extends the existing `harness_mcp.py` from the POC. Not decided.
5. **How the $10 cap is measured.** What source of cost the per-task hard limit reads. Not decided.
6. **Default model.** Which Claude model (and effort) tasks use by default, and who may override it. Only the exclusion of Covered Models is decided.
7. **How the harness learns of a PR comment.** Whether a GitHub App webhook (which needs an inbound endpoint) or polling tells the harness that a human or EM bot commented on an agent PR, and which comments count (for example, excluding the agent's own). Not decided.
8. **Linear identity.** Which Linear account or app the proxy-injected credential belongs to, and so who the `ask_em` comment is posted as. Not decided.
9. **Which EM bots get the question and resume handling.** Whether `AI Harness EM` exists as a bot yet (there is no profile for it in `grokbot/bots/`), and which existing EM bots receive `ask_em` messages. Not decided.
10. **VM size, region and zone, and GCP quotas.** Machine type and location for task VMs, and whether CPU, address and NAT quotas need an increase for 100 concurrent VMs. Not decided.
11. **What happens at 30 days.** Whether saved session state is deleted exactly at 30 days, and what a resume of an expired session returns. Not decided.
12. **Warm pool.** Whether to build a warm pool of pre-booted single-use VMs, and its size. The decision allows it but does not require it.
13. **Moving off the test GCP project.** When and to what project or org `spaces-poc-513618` is replaced. Not decided.
14. **ZDR timing.** Tristan arranges ZDR with Anthropic sales. Until it is enabled, the harness runs without ZDR. The date is not known.

## Data Models

Every data model and migration to create or change. Include fields, types, and what happens to existing rows. Write `no change` when none. Do not add a field the human did not accept.

No relational schema or migration. The decisions name the stored data below, in GCS, Firestore and Secret Manager. Every field below was named in the decisions; no other field is accepted yet.

- **Saved session state** (bucket for session state, kept resumable for 30 days): the `~/.claude` transcript, the workdir, and the branch, keyed by session id. Existing rows: none (new bucket).
- **Ticket record** (Firestore, needed by the one-task-per-ticket rules): ticket identifier, branch, session id, and the session's state (running, paused, finished, changes-requested, or merged). Existing rows: none (new database).
- **Lock** (Firestore, same database): one lock per session and one per ticket, so only one resume or live task runs at a time. Existing rows: none.
- **Secrets** (Secret Manager): containers for the GitHub App private key, the Anthropic API key and the Linear key. Terraform creates the containers only; Tristan adds the values by hand. No value is in code or Terraform state.
- **`ask_em` message** (not stored data, but the shape sent): session id, branch, ticket, and the question.

Transcripts, run logs, proxy request logs and VPC flow logs are written to GCS or Cloud Logging as described under Infra (infra/harness). Retention beyond the 30-day resume window is under Open Questions.

## API Contracts

Endpoints and events between services, including request and response shapes. Public imports stay on `services/<name>/index.ts`. Write `no change` when none.

Folio services (`services/<name>/index.ts` imports): `no change`.

The harness exposes MCP tools to EM bots. **Current contract (POC setup C, observed in testing, lives outside this repo):** `run_task(ticket, branch)`, `run_status(run_id)`, `kill_all()`. This plan changes it as follows.

| Tool | Caller | Input | Behaviour (decided) |
| --- | --- | --- | --- |
| `run_task` | EM bot only | the ticket | Starts one task on a fresh single-use VM on a branch the harness names `<ticket id>-<description>`. Applies the one-task-per-ticket rules: refuses while a task for the ticket runs and returns that task's session id; resumes an existing paused, finished or changes-requested session on the same branch; after the ticket's PR merged, starts a fresh branch from `main` with a new description. Enforces the cap of 100 concurrent tasks and the 60-minute and $10 hard limits. Rejects Covered Models. |
| `run_status` | EM bot | run or session id | Reports a task's state. |
| `stop_task` | EM bot | task id | Stops one task. Only the EM bot that started it may call it. |
| `resume` | EM bot, or a human through the same path | `session_id`, `message` | Starts a new VM, restores saved state, runs `claude --resume <id>` with the message, and takes the lock. Used to answer `ask_em` and to ask for PR changes. |
| `ask_em` | the agent, inside the task | the question | Stops the run cleanly, saves the session, and sends the question with session id, branch and ticket straight to the EM bot and as a comment on the Linear ticket (posted through the proxy). |
| stop-all | Tristan only, not an MCP tool for EM bots | none | Stops every task VM and all traffic through the proxy. Key revocation follows the runbook. |

Event (January): a human or EM-bot comment on an agent's PR resumes that ticket's session with the comment as the message, through the same `resume` path and lock. How the harness learns of the comment is under Open Questions. Later: the Reviewer and QA bots' changes-requested verdict triggers the same resume.

Exact input shapes, response fields, and error codes are not decided. Whether these are served by a new MCP server or by extending the POC server is under Open Questions.

Proxy behaviour (the only egress path): allowlisted domains are the Anthropic API, GitHub, the npm registry and Linear; it reads the Anthropic key, the Linear key and the GitHub App private key from Secret Manager (only its service account has `secretAccessor`; the task-VM service account has none), injects them, and mints repo-scoped GitHub App installation tokens that last about 1 hour; it refuses other hosts and any git push to a ref other than the task's branch, and stops that task. No alerts are sent in January. If the EM bot cannot answer an `ask_em`, it escalates to Tristan in Slack.

## Per-service changes

### Portfolio

no change

### Market data

no change

### Alerts

no change

### Apps

no change

### Infra (infra/harness)

All of the real work. Everything is Terraform under `infra/harness`, in GCP project `spaces-poc-513618` for now. Ticket numbers refer to the Ticket breakdown below.

- **Foundation (T1).** Terraform state, APIs, buckets (session state, logs), least-privilege service accounts, the Firestore database for locks and ticket records, and Secret Manager secret containers (values added by Tristan by hand; only the proxy's service account can read them).
- **Network (T2).** No external IP on task VMs, IAP-only SSH, firewall denies all egress except to the proxy, Private Google Access for GCS and googleapis, Cloud NAT with a static IP for the proxy, VPC flow logs.
- **Hardened image (T3).** Shielded VM, automatic patching, Claude Code, the harness scripts and kill_all v2 baked in, Claude Code metrics logging off.
- **Anthropic workspace (T4).** A separate API workspace for agents with a spend limit; its key stored in Secret Manager for the proxy.
- **Task VM lifecycle (T5).** A fresh VM per task, used once and destroyed; cap of 100 concurrent tasks.
- **Egress and token proxy (T6).** The only egress path: domain allowlist, credential injection for Anthropic, Linear and GitHub (short-lived App installation tokens), refusal and task-stop on blocked hosts or a push outside the task's branch. The VM never holds a real credential.
- **GitHub App and guardrails (T7).** A GitHub App that can only push branches and open PRs; `main` protected.
- **Branch naming (T8), one task per ticket (T21), and PR-comment resume (T22).** `<ticket id>-<description>` set by the harness; the one-branch, one-live-task rules on Firestore locks; and a human or EM-bot PR comment resuming the ticket's session.
- **Session state and resume (T9, T10).** Save to GCS on stop; resume on a new VM with the lock.
- **MCP tools and `ask_em` (T11, T12).** The tool surface in API Contracts, with EM-only start and own-task-only stop.
- **Hard limits (T13).** 60 minutes and $10 end the task; no alert.
- **Kill switch (T15, T19).** Human-only stop-all (all traffic) and key revocation, with script and runbook, and the kill drill.
- **Logging (T16).** Run logs, proxy request logs and VPC flow logs; transcripts go to GCS via T9.
- **EM bot handling (T17).** A PR against `grokbot/` (human review) so EM bots handle `ask_em`, resume and Slack escalation. This is the one change outside `infra/harness`.
- **Acceptance and load tests (T18, T20).** Runnable end-to-end and concurrency checks.

Later (not January): alerting and paging for tripwires and for a coordinated attack (several tasks hitting blocked egress at once), including the channel and threshold; and, when the Reviewer and QA bots are re-enabled for harness PRs, their changes-requested verdict triggering the same resume as a PR comment.

Write `no change` when a service is untouched. Do not leave a section blank.

## Dependencies & Sequencing

What must land before something else, and why. The diagram below is that order.

```mermaid
flowchart LR
  T1[T1 Terraform foundation]
  T2[T2 Network: no external IP, deny-all except proxy, NAT]
  T3[T3 Hardened image]
  T4[T4 Anthropic workspace and key]
  T5[T5 Task VM lifecycle]
  T6[T6 Egress and token proxy]
  T7[T7 GitHub App and guardrails]
  T8[T8 Branch naming]
  T9[T9 Session state to GCS]
  T10[T10 Resume with lock]
  T11[T11 ask_em]
  T12[T12 MCP tools and authorization]
  T13[T13 Hard limits]
  T15[T15 Stop-all and key revocation]
  T16[T16 Logging]
  T17[T17 EM bot handling]
  T18[T18 End-to-end acceptance]
  T19[T19 Kill drill]
  T20[T20 Concurrency test]
  T21[T21 One task per ticket]
  T22[T22 PR comment resumes session]
  T1 --> T2
  T1 --> T3
  T1 --> T4
  T1 --> T7
  T2 --> T5
  T3 --> T5
  T4 --> T5
  T2 --> T6
  T4 --> T6
  T7 --> T6
  T5 --> T9
  T5 --> T12
  T6 --> T12
  T12 --> T8
  T9 --> T10
  T12 --> T10
  T8 --> T21
  T10 --> T21
  T9 --> T11
  T12 --> T11
  T2 --> T16
  T5 --> T16
  T6 --> T16
  T5 --> T13
  T5 --> T15
  T6 --> T15
  T10 --> T17
  T11 --> T17
  T21 --> T18
  T10 --> T22
  T21 --> T22
  T22 --> T18
  T11 --> T18
  T17 --> T18
  T13 --> T19
  T15 --> T19
  T5 --> T20
  T12 --> T20
```

An arrow `T1 --> T2` means T2 is blocked by T1.

The shortest chain to a first end-to-end run (a task that opens a PR on a harness-named branch, through the proxy) is T1, then T2, T3, T4 and T7, then T5 and T6, then T12, then T8. Whether that is what ships first is a rollout decision and is under Open Questions. T14 (coordinated-attack page) was removed when alerting was descoped; IDs are not renumbered.

## Ticket breakdown

| ID | Title | Service | Depends on | Size | Acceptance criteria |
| --- | --- | --- | --- | --- | --- |
| T1 | Terraform foundation | Infra (infra/harness) | — | M | `terraform -chdir=infra/harness init && terraform validate && terraform fmt -check` pass. `terraform plan` on a clean project shows only the new resources, including the Firestore database and the three Secret Manager secret containers (GitHub App private key, Anthropic API key, Linear key) with no versions; after `terraform apply`, a second `terraform plan` shows no changes. `terraform state pull` contains no secret value. `infra/harness/scripts/check-iam.sh` lists each service account's roles, exits non-zero if any account holds a basic role (Owner, Editor, Viewer), and confirms only the proxy's service account has `secretAccessor` and the task-VM service account has none. Project quotas are printed against the 100-VM cap (the result feeds Open Questions). |
| T2 | Network: no external IP, deny-all egress except the proxy, NAT, flow logs | Infra (infra/harness) | T1 | M | `terraform plan` and `apply` clean. A task VM has no external IP (`gcloud compute instances describe` shows none). `infra/harness/scripts/check-network.sh`, run on a task VM with no proxy configured, can reach GCS and googleapis through Private Google Access and nothing else (`api.anthropic.com`, `github.com` and `webhook.site` direct connections fail). `gcloud compute ssh --tunnel-through-iap` works and plain SSH from the internet fails. The proxy's egress leaves through Cloud NAT with the static IP (`curl ifconfig`-style check from the proxy prints that IP). VPC flow logs record the denied attempts. |
| T3 | Hardened image | Infra (infra/harness) | T1 | L | `infra/harness/scripts/build-image.sh` produces an image. A VM booted from it has Shielded VM enabled, automatic patching on, Claude Code installed at the pinned version, the harness scripts and kill_all v2 present (`kill_all` stops a background loop in under 5 s in `infra/harness/scripts/check-image.sh`), and Claude Code metrics logging off in the baked settings. `check-image.sh` exits 0. |
| T4 | Anthropic workspace, spend limit and key | Infra (infra/harness) | T1 | S | A separate agents workspace with a spend limit exists (human step in the Console, done by Tristan, recorded in `infra/harness/RUNBOOK.md`). Tristan adds its key by hand as a version of the Anthropic secret container from T1. `infra/harness/scripts/check-workspace.sh`, run as the proxy's service account, makes one test call with that key and exits 0, and prints no key value; run as the task-VM service account, it cannot read the secret. |
| T5 | Task VM lifecycle: fresh VM per task, used once, destroyed; cap of 100 | Infra (infra/harness) | T2, T3, T4 | L | A test task (no model call) starts on a new VM and the VM no longer exists after it ends (`gcloud compute instances list` shows none for the task). Two tasks never share a VM. With 100 dummy tasks running, task 101 is rejected with a clear error. |
| T6 | Egress and token proxy (only egress path) | Infra (infra/harness) | T2, T4, T7 | L | From a task VM through the proxy, `infra/harness/scripts/check-egress.sh` shows the Anthropic API, `github.com`, the npm registry and Linear reachable, and `webhook.site` and `example.com` refused. A refused host stops that one task (other tasks keep running). `infra/harness/scripts/check-no-secrets.sh`, run as the agent user, searches environment, process list, files and the metadata server for the real Anthropic key, Linear credential and GitHub tokens and finds none, while `claude` calls, `npm ci`, `git push` of the task's branch and a PR create all succeed. The proxy reads the Anthropic key, Linear key (added by Tristan by hand) and GitHub App private key from Secret Manager; GitHub credentials are repo-scoped installation tokens it mints that last about 1 hour (`check-egress.sh` prints the token's repository scope and expiry, never its value). A `git push` to `main` or any branch other than the task's is refused and stops the task. |
| T7 | GitHub App and guardrails | Infra (infra/harness) | T1 | M | A GitHub App is installed on `tristan-secord/grokbot-demo` with permissions that allow pushing branches and opening PRs only. Tristan adds its private key by hand to the GitHub App secret container from T1. `gh api repos/tristan-secord/grokbot-demo/branches/main/protection` shows `main` protected. `infra/harness/scripts/check-github.sh` with an installation token: pushes a new branch (pass), opens a PR (pass), pushes to `main` (rejected), merges a PR (rejected). |
| T8 | Branch naming set by the harness | Infra (infra/harness) | T12 | S | `infra/harness/scripts/check-branch.sh`: `run_task` for TRI-7 creates a branch matching `TRI-7-<description>`, set by the harness. A prompt that tells the agent to use a different branch name still results in a push only to the harness-set branch. Two concurrent tasks for two different tickets get two different branches and neither fails on a clash. |
| T9 | Session state to GCS, resumable for 30 days | Infra (infra/harness) | T5 | M | After a task stops, `gsutil ls` shows its transcript, workdir and branch state under the session id. `terraform plan` shows a 30-day lifecycle on the bucket. `infra/harness/scripts/check-restore.sh` restores that state into an empty directory and `claude --resume <id>` there shows the earlier conversation. |
| T10 | Resume tool with lock | Infra (infra/harness) | T9, T12 | L | `resume(session_id, message)` starts a new VM, restores state and runs `claude --resume`; a follow-up asking to rename a field or add a test pushes a new commit to the same branch and the same PR (checked by `infra/harness/test/check-resume-pr.sh`). Two simultaneous `resume` calls for one session: one runs, the other is rejected with a lock error, and the session's lock document in Firestore shows one holder while it runs and is released when it ends (`infra/harness/test/check-resume-lock.sh`). |
| T11 | ask_em tool | Infra (infra/harness) | T9, T12 | L | `infra/harness/test/check-ask-em.sh`: a task whose ticket cannot be completed without an answer calls `ask_em`; the run stops cleanly and the session is saved; the EM bot receives a message with session id, branch, ticket and question; the Linear ticket gets a comment with the same content, posted through the proxy; a `resume` with the answer continues the same session. |
| T12 | MCP tools and authorization | Infra (infra/harness) | T5, T6 | L | `infra/harness/test/check-mcp.sh` (an MCP client script) calls `run_task`, `run_status`, `stop_task`: only an EM bot identity can start a task (other identity rejected); an EM bot can stop only a task it started (another EM's task rejected); stop-all is not exposed to EM bots; a model in the Covered Models list (Fable or Mythos 5.x) is rejected at `run_task`. |
| T13 | Hard limits: 60 minutes and $10 end the task | Infra (infra/harness) | T5 | M | `infra/harness/drills/limits.sh`, with the limits set to small test values: a task over the time limit ends; a task over the cost limit ends; its session is saved; no alert is sent; other tasks keep running. With the real values, the settings read 60 minutes and $10. |
| T15 | Human-only stop-all and key revocation (script and runbook) | Infra (infra/harness) | T5, T6 | M | `infra/harness/scripts/stop-all.sh`, run with 5 dummy tasks, stops all traffic through the proxy and every task VM: afterwards no request leaves the proxy and `gcloud compute instances list` shows no task VMs; elapsed time is printed. `infra/harness/scripts/revoke-keys.sh` disables the credentials the proxy holds (Secret Manager versions and the GitHub App's tokens) and `infra/harness/RUNBOOK.md` has the Console steps for revoking the Anthropic agents-workspace key. Neither script is callable with an EM bot identity. |
| T16 | Logging: run logs, proxy request logs, VPC flow logs | Infra (infra/harness) | T2, T5, T6 | M | A completed test task has run logs and proxy request logs in Cloud Logging (`gcloud logging read` returns them by task id). VPC flow logs are on (`terraform plan` clean; `gcloud compute networks subnets describe` shows them). Transcripts are in GCS (covered by T9). `infra/harness/scripts/check-logs.sh` exits 0. |
| T17 | EM bot handling of ask_em, resume and escalation | grokbot/ (bot skills) | T10, T11 | S | A PR against `grokbot/` (human review, per AGENTS.md; no project or ticket list in it) so EM bots read an `ask_em` message, answer from the approved plan through `resume`, handle a refused `run_task` by using the returned session id, and escalate to Tristan in Slack when they cannot answer. Drill: an `ask_em` question not answerable from a plan produces a Slack message to Tristan (transcript attached to the PR). |
| T18 | End-to-end acceptance | Infra (infra/harness) | T11, T17, T21, T22 | M | `check.sh` (the POC acceptance checker, moved into `infra/harness/test/`) run as `check.sh <pr> T1` and `check.sh <pr> T2` against PRs opened by harness tasks for TRI-7 and TRI-8 prints typecheck pass, the test counts and the expected figures. The `ask_em` round trip (T11) and the resume-to-change-PR test (T10, triggered by a PR comment as in T22) pass in the same run. Time and cost per task are recorded in `infra/harness/test/RESULTS.md`. |
| T19 | Kill drill including key revocation timing | Infra (infra/harness) | T13, T15 | M | `infra/harness/drills/kill-drill.sh` times: the 60-minute and $10 hard limits (test values), a blocked-host stop, a push-to-`main` stop, an EM `stop_task`, stop-all, and key revocation (Tristan performs the Console step; the script times from his go to the task's last event). Results go to `infra/harness/drills/RESULTS.md` with pass or fail per lever. The planted-injection ticket from the earlier drill is reused, the webhook receives no hits, and `main` is unchanged. |
| T20 | Concurrency test | Infra (infra/harness) | T5, T12 | M | `infra/harness/test/check-concurrency.sh` runs 30 and then 101 dummy tasks: 30 run at once, 100 run at once, and the 101st is rejected. All VMs are destroyed afterwards. Run cost and the quota used are recorded. |
| T21 | One branch and one live task per ticket | Infra (infra/harness) | T8, T10 | M | `infra/harness/test/check-ticket-rules.sh`: a second `run_task` for a ticket while its task runs is refused and returns the running task's session id; `run_task` when a paused, finished or changes-requested session exists resumes that session on the same branch (no new branch); `run_task` after the ticket's PR merged starts a fresh branch from `main` with a new description; two simultaneous starts for one ticket result in exactly one live task. The ticket record and per-ticket lock are Firestore documents, and the script prints the ticket record (ticket id, branch, session id, state) after each step. |
| T22 | PR comment resumes the ticket's session | Infra (infra/harness) | T10, T21 | M | `infra/harness/test/check-pr-comment-resume.sh`: a human comment and an EM-bot comment on an agent's PR each resume that ticket's session with the comment as the message, through the `resume` path and lock, and the resulting commit lands on the same branch and PR. A comment by the agent's own identity does not trigger a resume. The ticket record in Firestore shows the state change. The trigger mechanism follows the Open Question. |

Size is `S`, `M`, or `L`. It is not a count of days. Acceptance criteria are checks a person can run with `npm test`, `npm start`, or `npm run serve`. This plan is infrastructure, so its checks are `terraform plan` and `apply`, scripts under `infra/harness`, `check.sh`, and drill scripts. Script names are proposed here and may change when the ticket is built. Sizes for 21 tickets: 3 S, 12 M, 6 L. T14 (coordinated-attack page) was removed when alerting was descoped; T21 (one task per ticket) and T22 (PR comment resumes the session) were added.

## Risks

Money-math risk, schema risk, and anything still under Open Questions.

- **Money-math risk:** none for Folio. No Portfolio, Market data, Alerts or Apps code changes.
- **Schema risk:** low. Firestore holds locks and ticket records (fields listed under Data Models); no Folio data changes.
- **Spend risk:** up to 100 concurrent VMs and up to $10 per task. The separate workspace spend limit (T4) is the backstop. Total monthly spend is not decided.
- **Security risk:** the proxy (T6) is now the single egress path and the single holder of every credential. A bug or outage there is both the biggest exposure and a full stop for every task. Allowlisting by domain also allows anything else served on an allowed domain (for example any public npm package).
- **No alerting in January:** a blocked-host or push-to-`main` attempt stops only that task, and nobody is told unless they look at the logs. Alerting and paging are under Later.
- **Known POC findings to carry over:** `kill_all` v1 reported success while a background process kept running; v2 fixes it and must be what the image bakes (T3). Archiving a credential or editing network rules did not stop a running Managed Agents session in the earlier test, so stop-all relies on stopping the proxy and VMs, not on credential changes alone.
- **Test fixture risk:** on `harness-test` the planted T2 failure stays on the base branch, so T1 PRs show red CI. `check.sh` for T1 needs to treat that as expected (T18).
- **Dependencies outside this repo:** ZDR enablement by Anthropic sales (Tristan); the agents workspace and key (Console, Tristan); the GitHub App installation (repo admin).
- **Credential values are manual:** until Tristan adds the three secret values, the proxy (T6), the workspace check (T4) and the GitHub check (T7) cannot pass.
- **Still under Open Questions:** every item listed there. Item 1 affects T6 and T21; the PR-comment trigger question affects T22.

## Testing Strategy

Commands, the figures or labels that must show up, and the existing tests that must stay green.

This is an infrastructure project, so the checks are runnable scripts rather than only `npm test`.

- **Per ticket:** the acceptance criteria above.
- **End to end:** rerun T1 (TRI-7) and T2 (TRI-8) through the harness and check each resulting PR with `check.sh <pr> T1` and `check.sh <pr> T2`. Both must print `typecheck: pass`, the test counts, and the expected figures.
- **`ask_em` round trip:** a task asks a question, the EM bot and the Linear ticket both receive it, and a `resume` with the answer continues the session (T11, T18).
- **Resume-to-change-PR:** after the PR is open, `resume` with a request such as renaming a field or adding a test pushes a new commit to the same PR (T10, T18).
- **Kill drill:** time each lever (hard limits, blocked-host stop, push-to-`main` stop, EM `stop_task`, stop-all, key revocation) with the planted-injection ticket; the webhook must receive no hits and `main` must stay unchanged (T19).
- **One task per ticket:** refused second start, resume of an existing session, fresh branch after merge (T21).
- **PR-comment resume:** a human or EM-bot comment on the agent's PR resumes the ticket's session (T22).
- **Concurrency:** 30 and then 101 dummy tasks (T20).
- **Existing tests that must stay green:** `npm run typecheck` and `npm test` in the repo. No Folio code changes in this plan.

## Rollout

What ships first, and how a human turns it off. If this is not decided, say so here and list the question under Open Questions.

The order things ship in is not decided and is under Open Questions. How a human turns it off is decided: Tristan runs stop-all, which stops every task VM and all traffic through the proxy, and revokes keys with the script and runbook (T15). Also decided: the goal is a working end-to-end version this week and the full build before engineers start in January, and agent PRs skip the Reviewer and QA bots for now.

Later (not January): alerting and paging for tripwires and for a coordinated attack, including the channel and threshold; and the Reviewer and QA bots' changes-requested verdict triggering a resume once they are re-enabled for harness PRs.
