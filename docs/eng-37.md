# ENG-37: HTTPS job service for Scout transport

Ticket: https://linear.app/tristan-secord/issue/ENG-37/investigate-https-job-service-for-scout-transport (plan item S8)

This is an investigation only. No code, `infra/` or `images/` change is made here.

**Starting point.** The owner chose an HTTPS job service on Scout, with Google ID-token caller auth and no Orca pairing, as the Scout transport (decision relayed by the Orca EM on 2026-12-10). The reasons came from ENG-30 (PR #51, "transport v1"). Pairing broke about 17 hours after an in-place restart. A pairing also gives full shell access to Scout. This document compares the new transport with v1, then sets out a design, the open decisions and follow-up tickets. The facts about v1 come from PR #51. "S1" in the ticket means that spike.

## 1. Comparison with transport v1

| | v1: Orca messaging (ENG-30) | v2: HTTPS job service |
| --- | --- | --- |
| **Caller auth** | Orca E2EE pairing. The owner creates an offer on Scout with `sudo scout-pair` (this needs a shell) and adds it on each client by hand. | Each caller VM gets a Google-signed ID token from its own metadata server. Scout checks the signature, `aud`, and `email` against an allowlist of caller service accounts. There is no shared secret and no human step. ID-token minting was tested on `orca-poc-vm` in PR #51. |
| **What a caller can do** | Everything a paired device can do, including `orca terminal create`. That is a shell as user `orca`, which can also create new pairing offers. | It can only use the endpoints the service exposes: submit a job, read a job. |
| **Survives in-place stop/start** | Yes. Tested: the pairing, the workspace and the chat survived. Orca restarted the in-flight turn from scratch. | Yes, as long as job state is on disk or in a store (see §3). |
| **Survives group recreation (new boot disk)** | No. The server identity is new, every client must be re-paired by hand, and the workspace, chats and in-flight work are lost. Seen in practice: pairing broke overnight with `unexpected E2EE handshake frame`. | Auth does not change, because tokens are minted per request. Jobs survive only if their state is in an external store (GCS, Firestore or Pub/Sub). Otherwise callers see `unknown job` and resubmit. |
| **Failure signal to caller** | A handshake error after recreation. During an in-place restart the caller sees no error, only a longer wait. | HTTP status codes: connection refused while Scout is down, `404 unknown job`, and a job `status: failed` with a reason. All are easy to handle with retry and backoff. |
| **Long jobs** | `agent wait` is capped at 600 s, so callers loop or poll `agent read`. | Submit returns an id at once. Callers poll `GET /jobs/{id}`, with no cap. |
| **Output** | Free-form chat text. Citations are not tested. | `{status, text, citations[]}`, built from the Messages API `web_search` / `web_fetch` result blocks. All of it is still untrusted data. |
| **What runs on Scout** | Orca, Claude Code and a Researcher bot. Locally the model has a full agent with shell tools. | A small Node service that calls the Messages API with hosted server tools only. The model has no local tools, so a prompt injection cannot run code on Scout. Orca and Claude Code are not needed. |
| **Network** | ILB `10.61.0.2:16768`. This already exists. | A new port on the ILB (or a new forwarding rule), an ingress rule in `scout-fw-policy`, and an egress rule in each client policy (`orca-poc-fw-policy` rule 1300 allows only tcp:16768 today). |
| **New IAM** | None, but the owner pairs every client by hand. | None for the basic version. With a durable store: `scout-vm` gets a role on one bucket or one database. With a queue: publisher and subscriber roles. |
| **Effort** | Already working (before the break). Making it robust needs a stateful disk or a key restore from Secret Manager (PR #51 (a)), plus an automated offer channel ((b)), which goes against D4. | About 3 to 5 engineer-days for the basic version (service, auth, client helper, tests), plus about 1 to 2 days of Terraform and image changes. A durable store adds about 1 to 2 days, and a queue about 2 to 3 more. These are estimates; nothing is built. |

**Summary.** v2 is better on every axis that failed in ENG-30: the human pairing step, recreation, and the shell-level blast radius. The cost is a small new service and a network and IAM change. Reliability across recreation depends on where job state lives, and that is the main design choice (§3).

## 2. Proposed shape (v2)

```
caller VM (Dev / Org)                             Scout (Spot, MIG, behind ILB)
  metadata -> ID token (aud = scout URL)
  POST /jobs  {question, caller_ref}   ───────►  verify token (sig, iss, aud, exp, email allowlist)
            <─ 202 {id}                           write job record (pending)
  GET /jobs/{id}                       ───────►  worker: Messages API + web_search / web_fetch
            <─ {status, text, citations[]}        write result (done | failed)
```

- **Service.** Node and TypeScript, like the rest of the repo. It runs as its own system user, not `orca`. Endpoints:
  - `POST /jobs` takes `{question, caller_ref?}` and returns `202 {id}`. `caller_ref` is an idempotency key: a resubmit with the same key returns the same job.
  - `GET /jobs/{id}` returns `{status: pending|running|done|failed, text?, citations?, error?}`. A caller can read only its own jobs: the record stores the caller's `email` from the token.
  - `GET /healthz` is for the ILB health check and autohealing.
- **Model call.** One `messages.create` (streaming, `finalMessage()`) with tools `web_search_20260209` and `web_fetch_20260209`. If the result is `pause_turn`, continue the call. Citations are taken from the `citations` arrays on text blocks (`url`, `title`, `cited_text`). The model ID and effort are configuration. Picking them belongs to the Researcher setup, not to this ticket.
- **Auth details.**
  - Verify with Google's public certs (`https://www.googleapis.com/oauth2/v3/certs`) and a JWT library such as `google-auth-library`'s `verifyIdToken`.
  - Check `iss`, `aud` (the exact Scout URL), `exp`, `email_verified`, and `email` in an allowlist held in config (the caller service accounts).
  - Callers mint tokens with `?audience=<scout-url>&format=full`. A token lasts 1 hour; mint a new one per request, or cache it for less than an hour.
- **Metadata block stays.** `scout-block-metadata` blocks user `orca` only. The service user needs metadata only if it writes to a GCP store. Without a local agent, that service account token is not exposed to model output.
- **Network.** Reuse `scout-ilb` with a second port, for example 8443. Add ingress in `scout-fw-policy` from `client_source_ranges`, a health-checker rule, and an egress rule per client policy. If Orca is removed from Scout later, tcp:16768 and its rules go too.

## 3. Surviving Spot preemption: where job state lives

| Option | Survives recreation | Submit while Scout is down | New pieces | Notes |
| --- | --- | --- | --- | --- |
| **A. In memory or on the boot disk; callers resubmit** | No. The job is lost, and the caller sees `404` and resubmits with the same `caller_ref`. | No (connection refused, so retry with backoff). | None. | Simplest. The work is redone, so searches are repeated. |
| **B. GCS bucket, one object per job** | Yes. A new Scout lists `pending` and `running` jobs at boot and runs them again. | No. | A bucket, plus `roles/storage.objectUser` on that bucket only, for `scout-vm`. | Reached through the existing `private.googleapis.com` VIP (rule 1050). A job can be claimed with a generation precondition. A job cut off mid-run is re-run from scratch. |
| **C. Pub/Sub, pull (queue in front)** | Yes. An unacked message is redelivered after its ack deadline. A dead-letter topic catches jobs that keep failing. | **Yes.** Callers publish straight to the topic. | Topic, subscription, dead-letter topic, a results store (B, or a results topic per caller), publisher IAM per caller SA, and subscriber IAM for `scout-vm`. | Submit auth becomes IAM (`pubsub.publisher`), not Scout checking an ID token. The `POST /jobs` endpoint is then not needed, but `GET /jobs/{id}` (or a results store) still is. Callers need `pubsub.googleapis.com` egress. |
| **D. Cloud Tasks with an HTTP target and OIDC token** | Yes. Cloud Tasks retries with backoff until the target accepts. | Yes. | A queue, `cloudtasks.enqueuer` per caller, and `iam.serviceAccountUser` on the token SA. | **Not verified:** Cloud Tasks HTTP targets have to be reachable from Google. Scout is only on a private ILB with no public IP. This needs a check against current GCP docs before it is considered. Pub/Sub *push* has the same problem. |

**Recommendation: B first, C later if needed.**

- B keeps the owner's chosen shape, with ID-token auth on an HTTPS endpoint. It survives recreation, and it adds only one bucket and one bucket-scoped role.
- A queue (C) mainly adds "submit while Scout is down". That matters only if Spot downtime turns out to be long or frequent. Measure that first, as part of follow-up 5.
- D is not recommended until the private-target question is answered.

## 4. Open decisions (for the owner, through the EM)

None of these is decided here. Each one has a lean, to save a round trip.

1. **TLS on the private VPC.** The ID token is a 1-hour bearer token, and the traffic stays inside peered private VPCs. Options:
   - (a) plain HTTP inside the VPCs;
   - (b) a self-signed or private-CA cert on Scout, pinned by clients and stored in Secret Manager;
   - (c) Google-managed internal certs on an internal Application Load Balancer instead of the passthrough ILB.

   Lean: (b). It is cheap, and it keeps a stolen token from being sniffable.
2. **Job state.** A, B or C from §3. Lean: B.
3. **Keep Orca on Scout?** The v2 service does not need Orca or Claude Code. Removing them takes away the local agent and its shell tools, the GitHub, npm and nodejs.org egress (that egress is needed only for installs), and port 16768. Lean: remove them once v2 works. Until then, keep v1 as a fallback.
4. **Status of ENG-33 to ENG-36.** They are on hold. Once this is reviewed, the EM should check which of them assume Orca pairing and rescope or close them.
5. **Caller allowlist source.** Options: a Terraform variable rendered into Scout's config, or a Secret Manager entry. Lean: a Terraform variable. It is not a secret, and it is reviewed in a PR.

## 5. Proposed follow-up tickets

These are only suggestions; the EM creates and plans them. Each depends on the one before it unless stated.

1. **Spike: ID-token verification from Scout.** Confirm that `www.googleapis.com/oauth2/v3/certs` is served through the `private.googleapis.com` VIP under the current `scout-fw-policy`. Confirm that Cloud Tasks HTTP targets cannot reach a private ILB (closes option D). Docs only, no infra change.
2. **Scout job service (code).** Build the service from §2, with option-B persistence behind an interface: endpoints, token verification, the allowlist, the Messages API call with web tools, citation extraction, idempotency, and unit tests with a mocked token verifier and a mocked Anthropic client. Location and package to be decided by the EM; `services/` is for the portfolio app, so it is likely `images/scout/` or a new top-level package.
3. **Scout infra for v2.** Terraform in `infra/scout`: the service port on the ILB, health check, firewall rules (Scout ingress, client egress), the job bucket and its bucket-scoped IAM, the service user and systemd unit in `images/scout/`, and offline plan tests. Depends on decision 1 (TLS) and decision 2.
4. **Caller helper.** A small CLI or script for Dev and Org VMs: mint an ID token, submit, poll with backoff, resubmit on `404` with the same `caller_ref`, and print the text and citations clearly marked as untrusted.
5. **Preemption test for v2.** Recreate the Scout VM (not stop and start) with a job in flight. Show that the job finishes after the new VM boots, that no human step is needed, and that the caller sees only a longer wait. Record how long Scout was down. That figure decides whether a queue (option C) is needed.
6. **Retire v1 on Scout** (after decision 3): remove Orca and Claude Code from the Scout image and port 16768 from the ILB and firewall. Update `infra/scout/README.md`, including the wrong pairing command that PR #51 noted.

## 6. What was and was not checked

- **Used:** the PR #51 findings (round trip, in-place stop and start, the 17-hour pairing break, and the ID-token claims minted on `orca-poc-vm`), `infra/scout/README.md` (network, firewall, metadata block), and the current Anthropic hosted tool names (`web_search_20260209`, `web_fetch_20260209`).
- **Not tested in this ticket:**
  - the cert fetch through the VIP;
  - Cloud Tasks or Pub/Sub reachability;
  - a group recreation;
  - any build.

  The GCP queue behaviour in §3 (redelivery, dead-letter topics, push needing a public endpoint) is from general GCP knowledge. Follow-up 1 checks it before anything is built on it.
