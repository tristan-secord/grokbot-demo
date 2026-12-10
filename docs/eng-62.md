# ENG-62: Spike: Cloud Run instead of the Scout VM

Ticket: https://linear.app/tristan-secord/issue/ENG-62/spike-cloud-run-instead-of-the-scout-vm

This is a spike. It gives findings and commands only. No code, `infra/` or `images/` change is made, and nothing was left running.

**Starting point.** ENG-37 (PR #55, `docs/eng-37.md`) designed an HTTPS job service on the Scout Spot VM. Anthropic runs `web_search` and `web_fetch` on its own side, so Scout only needs to hold the Anthropic key, make one Messages API call and return text and citations. This spike checks whether Cloud Run can do that job with no VM, no Spot recreation and no install egress. PR #51 (ENG-30) is the source for the pairing loss on recreation.

## Results measured on 2026-12-10 (live run)

The owner ran §5 steps 1 to 7 in `spaces-poc-513618`, `us-central1`. The service is `scout-spike-svc`, revision `scout-spike-svc-00001-cbb`, Dockerfile build. Its URLs are `https://scout-spike-svc-549752650942.us-central1.run.app` and `https://scout-spike-svc-csuhjhxelq-uc.a.run.app`. The worker then ran step 8 from `orca-poc-vm`, through the owner's private `run.app.` zone and with no `--resolve`. Spend was **one** Messages API request, about **$0.12** of the $0.50 cap.

| Q | Check | Result |
| --- | --- | --- |
| Q2 | VM, before deploy (polled every 30 s with an ID token) | `404` (no such service) |
| Q2 | VM, after deploy, before `run.invoker` had propagated | `403` (5 polls, about 2.5 min) |
| Q2 | VM, valid ID token (`aud` = service URL), after step 6 | **`200 {"ok":true}`** in 0.17 s, via `199.36.153.8` (private VIP) |
| Q2 | Same through the `…-uc.a.run.app` URL | `200`, via `199.36.153.11` |
| Q2 | No token / garbage token / token with `aud=https://example.com` | `403` / `401` / `401` |
| Q2 | Owner's laptop, valid ID token, `GET /` (step 5) | `404`. This is the internal-ingress rejection, not the probe: the probe answers `200` on **every** path (any unknown path returns `{"ok":true}`), so a `404` can only come from Cloud Run's front end. Cloud Run returns 404 for requests that an `internal` ingress setting blocks. |
| Q1 | `/egress` from inside the service | `api.anthropic.com/v1/models` → **`401`** in 131 ms (reached; no key sent). `example.com` → `ETIMEDOUT`, `github.com` → timeout (5 s), `registry.npmjs.org` → `ETIMEDOUT`, `www.google.com` → `ETIMEDOUT`, `storage.googleapis.com` → timeout (5 s). |
| Q3 | `/ask?q=What changed in the latest Node.js LTS release? Cite sources.` | `200` in **17.4 s** (17.5 s at the caller). 1 API call (no `pause_turn`), `claude-sonnet-5-5`, `stop_reason: end_turn`. **43,785 input + 1,795 output tokens, 1 web search, 2 web fetches.** It returned a 2,073-character answer with inline markdown links, and **0 structured citations** (see below). |
| Q3 | `/sleep?s=420` (7 minutes with no bytes sent) | **`200` after 420.2 s.** The connection through the private VIP and the Cloud Run front end held. |

**Cost of that one request:** 43,785 × $2/M + 1,795 × $10/M + 1 search × $0.01 = $0.0876 + $0.0180 + $0.0100 ≈ **$0.116**. That uses Sonnet 5.5 list prices of $2 per million input tokens and $10 per million output tokens. Web fetch adds tokens only. Nearly all the cost is the fetched and searched content counted as input tokens. Lower `max_content_tokens` and `max_uses` to cap it. Cloud Run time was 17 s at 1 vCPU, a fraction of a cent.

**Citations finding:** the model cited its sources as inline markdown links, not as `citations` arrays on text blocks, so the probe's citation extraction found 0. The real service (ENG-37 follow-up 2) must not rely only on `text[].citations`. It should also collect the URLs from the `web_search_tool_result` and `web_fetch_tool_result` blocks, or ask for cited output explicitly, and test that.

**Not measured:** a cold start. The poll kept the instance warm, `min-instances` was 0, and the first measured call took 0.17 s. Multi-call `pause_turn` was not measured either; it did not occur.

## 0. What could and could not be run from `orca-poc-vm` (before the owner's run)

The worker VM's service account (`orca-poc-vm@spaces-poc-513618.iam.gserviceaccount.com`) cannot create anything this spike needs. The checks below were run on that VM. Everything else in this document is either from Google and Anthropic documentation (marked **docs**) or is a command for the owner to run (§5). Live results are in the section above.

| Check (run on `orca-poc-vm`, 2026-12-10) | Result |
| --- | --- |
| `testIamPermissions` on the project for `run.services.create`, `run.services.setIamPolicy`, `run.jobs.create`, `iam.serviceAccounts.create`, `iam.serviceAccounts.actAs`, `secretmanager.secrets.create`, `compute.networks.create`, `compute.subnetworks.use`, `compute.firewallPolicies.create`, `compute.routers.create`, `artifactregistry.repositories.create`, `serviceusage.services.enable`, `serviceusage.services.list`, `run.services.list`, `cloudbuild.builds.create`, `compute.instances.list` | `{}`: the VM's service account holds **none** of them. `gcloud services list --enabled` fails with `serviceusage.services.list` denied. |
| `getent hosts foo-uc.a.run.app` | Resolves to **public** Google IPv6 addresses. The VM has no private DNS zone for `run.app`. |
| `curl https://x-uc.a.run.app/` (public path) | Times out. `orca-poc-fw-policy` rule 65000 (deny all egress) blocks it. |
| `curl --resolve x-uc.a.run.app:443:199.36.153.8 https://x-uc.a.run.app/` | `HTTP/2 404` from Google's front end. So `*.run.app` **is** reachable through the `private.googleapis.com` VIP. Rule 1050 already allows that VIP on tcp:443, and `orca-poc-subnet` has Private Google Access on (`infra/orca-poc/network.tf`). |

The exact commands were:

```sh
P=spaces-poc-513618
T=$(gcloud auth print-access-token)
curl -s -X POST -H "Authorization: Bearer $T" -H 'Content-Type: application/json' \
  "https://cloudresourcemanager.googleapis.com/v1/projects/$P:testIamPermissions" \
  -d '{"permissions":["run.services.create","run.services.setIamPolicy","run.jobs.create","iam.serviceAccounts.create","iam.serviceAccounts.actAs","secretmanager.secrets.create","compute.networks.create","compute.subnetworks.use","compute.firewallPolicies.create","networksecurity.firewallEndpoints.create","compute.routers.create","artifactregistry.repositories.create","serviceusage.services.enable","serviceusage.services.list","run.services.list","cloudbuild.builds.create","compute.instances.list"]}'
# -> {}
gcloud services list --enabled          # -> PERMISSION_DENIED serviceusage.services.list
getent hosts foo-uc.a.run.app           # -> 2600:1900:4244:200:: ... (public)
timeout 8 curl -sS -o /dev/null -w '%{http_code}\n' https://x-uc.a.run.app/                                   # -> timeout
timeout 8 curl -sS -D - -o /dev/null --resolve x-uc.a.run.app:443:199.36.153.8 https://x-uc.a.run.app/ | head -1  # -> HTTP/2 404
```

**Before the owner's run:** The owner approved using the existing secret `orca-anthropic-api-key` (read into a shell variable only, never on disk) with a total spend cap of 0.50 USD. On 2026-12-10 the read failed:

```sh
gcloud secrets versions access latest --secret=orca-anthropic-api-key --project=spaces-poc-513618 >/dev/null
# ERROR: FAILED_PRECONDITION: Secret Version [projects/549752650942/secrets/orca-anthropic-api-key/versions/2] is in DISABLED state.
```

The worker did not try older versions, because a disabled latest version looks deliberate (for example a revoked key). **Owner action:** enable a valid version, or add a new one (`gcloud secrets versions add orca-anthropic-api-key --data-file=-`), before §5. Otherwise `--set-secrets=ANTHROPIC_API_KEY=orca-anthropic-api-key:latest` in step 4 fails the same way. The measured Q1 to Q3 results will be added here when the owner's §5 output comes back.

## 1. Q1: Can Cloud Run reach only `api.anthropic.com` (plus Secret Manager)?

**Answer: yes for traffic the container sends, and this is now measured (see Results).** From inside the service only `api.anthropic.com` answered; `example.com`, `github.com`, `registry.npmjs.org`, `www.google.com` and `storage.googleapis.com` all timed out. The secret reached the container through `--set-secrets` with no Secret Manager egress rule. The shape is: Direct VPC egress with `--vpc-egress=all-traffic` into a dedicated subnet, a global network firewall policy on that VPC with one FQDN allow rule and a deny-all, and Cloud NAT for the one allowed internet destination.

- **Secret Manager needs no egress rule.** With `--set-secrets ANTHROPIC_API_KEY=<secret>:latest`, Cloud Run reads the secret when the instance starts, outside the instance's network path (**docs**). The container never calls `secretmanager.googleapis.com`. So the firewall policy needs only `api.anthropic.com`.
- **The firewall policy applies to Direct VPC egress (docs).** Instances send traffic from IPs in the chosen subnet, and the VPC's network firewall policies filter it. That includes Cloud NGFW Standard FQDN objects, which already work in `orca-poc-fw-policy`. With `all-traffic`, internet-bound traffic also enters the VPC, and it needs Cloud NAT to leave. Without VPC egress, Cloud Run has open internet egress that cannot be restricted at all.
- **A Serverless VPC Access connector** also works with firewall rules, but it adds always-on connector VMs. Direct VPC egress is cheaper and is what Google recommends. The connector was not evaluated further.
- **Cloud NAT alone does not restrict anything.** It only gives an exit. The restriction is the firewall policy.

What **can** be restricted:
- All TCP and UDP traffic the container sends, by destination. Allow `api.anthropic.com:443` and deny everything else.
- Which egress settings developers may pick, through the org policy `run.allowedVPCEgress` = `all-traffic` (optional).

What **cannot** be restricted, or is weaker than on the VM:
- **Platform traffic**: image pulls, secret mounts, logging and metrics. These go through Google's control plane, not the instance's VPC path. They are not a channel the code inside the container controls.
- **The metadata server and DNS.** Container code can always reach the metadata server, which serves DNS and tokens for the runtime service account. DNS queries are a possible exfiltration channel. A Cloud DNS response policy on the egress VPC can narrow which names resolve. That was not tested.
- **FQDN rules match resolved IPs, not SNI.** Any other host that shares `api.anthropic.com`'s IPs is reachable too. TLS inspection (NGFW Enterprise) is not supported for Direct VPC egress (**docs**). The VM has the same limit today.
- **No firewall logging for Direct VPC egress (docs).** Only the probe in §5 can show a deny. Firewall Rules Logging cannot.
- **Firewall rules cannot target the service with secure (Resource Manager) tags (docs).** Scope rules by the dedicated subnet's range, which is why §5 creates its own VPC and subnet.
- **The model's own web access is not covered by any of this.** `web_search` and `web_fetch` run on Anthropic's side. Locking down Cloud Run egress keeps compromised container code from reaching the internet. It does not stop the model from fetching a URL. Use the tool parameters `allowed_domains`, `blocked_domains` and `max_uses` for that, along with ENG-34.

## 2. Q2: Can a VM in `orca-poc-vpc` call it privately with a Google ID token?

**Answer: yes, measured (see Results).** `orca-poc-vm` got `200` with its own ID token through the `private.googleapis.com` VIP, with no new firewall rule, once `roles/run.invoker` was granted and the private `run.app.` zone existed. Without a token it got `403`, and with a bad token `401`. From outside the VPC, the owner's laptop got `404` even with a valid token.

IAM took about 2.5 minutes to propagate after the binding (5 polls at `403`). The table below is what was required. It is all now in place for the spike.

What the docs require, and the state of each piece for `orca-poc-vm`:

| Requirement | State |
| --- | --- |
| `--ingress=internal`. Requests from VPC networks **in the same project** count as internal when they arrive through Private Google Access. | `orca-poc-vpc` is in `spaces-poc-513618`, so the service must be in that project too. A Scout project of its own would need Shared VPC or VPC Service Controls. |
| Private Google Access on the caller subnet | Already on (`orca-poc-subnet`). |
| Caller resolves `*.run.app` to `199.36.153.8/30` | **Missing.** Use `curl --resolve` for the test. For real use, add a Cloud DNS private zone `run.app.` on `orca-poc-vpc`, with `*.run.app` pointing to the `private.googleapis.com` A records (§5 step 7). |
| Firewall egress to the VIP on tcp:443 | Already allowed (`orca-poc-fw-policy` rule 1050). The `HTTP/2 404` above confirms it. No new firewall rule is needed. |
| `roles/run.invoker` for `orca-poc-vm@…` on the service only | Missing. Only the owner can grant it (§5 step 6). |
| ID token with `aud` = service URL, from the metadata server | Works on this VM (tested in PR #51). Cloud Run checks the token itself, so the service code needs no JWT check and no allowlist. |

## 3. Q3: Messages API with `web_search` and `web_fetch` from Cloud Run: latency, cost, long requests

**Answer: works, measured (see Results).** One request with `web_search` and `web_fetch` took 17.4 s, used 43,785 input and 1,795 output tokens, 1 search and 2 fetches, and cost about $0.116. A request held open for 7 minutes with no data returned `200`. The notes below are the general limits.

- **Works.** The call is an ordinary HTTPS POST to `api.anthropic.com`, which the §1 policy allows. The tools are `web_search_20260209` and `web_fetch_20260209`. A `pause_turn` stop reason means the call must be continued. The §5 probe does this and sums `usage` across the calls.
- **Latency.** This is mostly model time and search time, not Cloud Run time. Expect tens of seconds for a question that needs a few searches and fetches. Add a cold start of a few seconds when `min-instances=0`. The probe reports the wall-clock `ms`.
- **Cost of one request** = Anthropic tokens + searches + Cloud Run time.
  - Web search costs **$10 per 1,000 searches**, so $0.01 per search. Web fetch has **no extra charge**, only the tokens of the fetched content (about 2,500 tokens for a 10 kB page). Search results also count as input tokens (**docs**, Anthropic pricing page).
  - The probe returns `usage` (`input_tokens`, `output_tokens`, `server_tool_use.web_search_requests`). Cost = input × model input price + output × model output price + searches × $0.01. The spike uses the existing `orca-anthropic-api-key` with an owner-approved cap of 0.50 USD in total, so the probe limits each call to 2 searches, 2 fetches and 4,000 tokens per fetched page.
  - Cloud Run with request-based billing at 1 vCPU and 512 MiB costs a fraction of a cent per minute of request time. Idle time costs nothing. Cloud NAT and Cloud NGFW FQDN rules add small hourly and per-GB charges. Check current GCP pricing; it was not measured.
- **Long requests (several minutes).**
  - A Cloud Run **service** allows up to **60 minutes** per request (`--timeout=3600`). The default is 5 minutes. When a request runs past the timeout, the caller gets `504`.
  - A Cloud Run **job** task allows up to **7 days** (`--task-timeout`). A job has no HTTP response, so it would need a results store (ENG-37 option B).
  - **Not verified:** whether the private VIP path keeps a connection with no traffic open for 5+ minutes. The probe's `/sleep?s=420` tests exactly that. If it fails, switch to streaming (bytes keep flowing) or to submit-and-poll.
  - The caller also has a 1-hour ID token. It is checked only at request start, so it is not a limit.

## 4. Q4: What replaces the Scout VM tickets

### ENG-31 infra (Done: Scout VPC, peering, ILB, firewall policy, Spot MIG)

| Piece | With Cloud Run |
| --- | --- |
| Scout VM, Spot MIG, instance template, boot image (`images/scout/`) | **Not needed.** No Spot recreation and no install egress (GitHub, npm, nodejs.org). |
| ILB `10.61.0.2` and its health check | **Not needed.** Callers use the `run.app` URL through Private Google Access. |
| VPC peering `scout-vpc` ↔ client VPCs | **Not needed** for callers. Ingress no longer goes over peering. |
| `scout-fw-policy` ingress rules, and the client egress rules to the ILB (for example `orca-poc-fw-policy` rule 1300) | **Not needed.** Callers use the existing rule 1050 (private Google APIs). |
| `scout-vpc` / a subnet, plus a firewall policy with FQDN egress | **Still needed, but smaller**: one subnet for Direct VPC egress, one rule allowing `api.anthropic.com:443` (no GitHub, npm or nodejs.org), and a deny-all. `scout-vpc` and `scout-fw-policy` can be reused once their VM rules are removed. |
| Cloud NAT | **Needed** on the Direct VPC egress subnet so `api.anthropic.com` can be reached with `all-traffic` (reuse Scout's if `scout-vpc` already has one). |
| Service account and key secret | **Still needed.** A runtime SA with `secretmanager.secretAccessor` on the Scout key secret only. Unlike the VM, it does not need logging roles granted by hand. |
| New pieces | The Cloud Run service, an Artifact Registry repo, `roles/run.invoker` per caller SA (this is the caller allowlist), and a private `run.app.` DNS zone on each caller VPC. |

### ENG-33..36

- **ENG-33, Researcher bot definition and job contract: rescope.** No Orca or Researcher bot runs on Scout. The "bot definition" becomes the service's system prompt and config (model, effort, tool limits). The contract becomes HTTP, `{question}` → `{text, citations[]}`, as in ENG-37 §2.
- **ENG-34, prompt-injection defense and tests: keep, but narrower.**
  - The model has no local tools and no shell, and the container cannot reach anything but `api.anthropic.com`.
  - What is left: caller-side handling of output as untrusted, `web_fetch` / `web_search` domain limits and `max_uses`, and no secrets or caller data in prompts beyond the question.
- **ENG-35, Scout client skill for other bots: keep, and the transport changes.**
  - The skill mints an ID token from metadata and calls the `run.app` URL. There is no pairing.
  - It needs the `run.app.` DNS zone, or the `--resolve` workaround.
  - This is ENG-37 follow-up 4.
- **ENG-36, request logging and per-caller rate limit: rescope.**
  - Cloud Run request logs already record each request and its latency.
  - The service should log the caller `email` from the already-verified token. It can decode the token without verifying it again, because Cloud Run checked it.
  - A global cap is `--max-instances` × `--concurrency`. A per-caller limit needs a counter in the service (per instance) or a shared store.

### `docs/eng-37.md` follow-ups and decisions

| ENG-37 item | Change |
| --- | --- |
| Follow-up 1: ID-token verification spike, Cloud Tasks reachability | **Drop.** Cloud Run IAM checks tokens. Cloud Tasks and Pub/Sub push can reach an `internal` service in the same project (**docs**), so option D is open again if it is ever needed. |
| Follow-up 2: Scout job service (code) | **Keep, simpler.** No token check, allowlist or `/healthz` is needed. Start synchronous (`POST /ask` returns the answer) if §5 shows that long requests survive. Otherwise use submit-and-poll with a GCS store (option B). |
| Follow-up 3: Scout infra for v2 | **Replace** with a "Scout on Cloud Run" Terraform ticket (the table above). |
| Follow-up 4: caller helper | **Keep.** Add DNS and drop the `404`-resubmit logic if the service stays synchronous. |
| Follow-up 5: preemption test | **Replace** with a long-request and cold-start test (§5 step 8 is the prototype). |
| Follow-up 6: retire v1 on Scout | **Becomes "retire the Scout VM"**: remove the MIG, the ILB, the peering and the VM firewall rules from `infra/scout`, plus `images/scout/`. |
| Decision 1: TLS on the private VPC | **Moot.** `run.app` is Google-managed HTTPS. |
| Decision 2: job state | Usually A (none, synchronous) if requests finish well under 60 minutes. Otherwise B. |
| Decision 3: keep Orca on Scout | **Moot.** There is no Scout VM. |
| Decision 5: caller allowlist source | Becomes the list of `roles/run.invoker` members in Terraform. |

### Owner decisions

1. **Decided (owner, via the Orca EM, 2026-12-10):** the Cloud Run service lives in project `spaces-poc-513618`, the callers' project, so `ingress=internal` accepts `orca-poc-vpc` callers with no Shared VPC or VPC-SC. Every command in §5 pins that project.

Still open (not decided here):

2. Run synchronously (60-minute cap) or submit-and-poll with a store?
3. Reuse `scout-vpc` and `scout-fw-policy` for egress, or create new ones when `infra/scout` is cut down?

## 5. Commands for the owner

The worker VM cannot run any of this (§0). All names start with `scout-spike-`. The egress test uses its own throwaway VPC, so `orca-poc-vpc` and its policy are not touched; only steps 6 and 7 touch the caller side. Region is `us-central1`.

```sh
P=spaces-poc-513618; R=us-central1
export CLOUDSDK_CORE_PROJECT=$P   # every gcloud command below runs in spaces-poc-513618, without changing your gcloud config

# 1. APIs (no-op for any already on)
gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com \
  secretmanager.googleapis.com compute.googleapis.com networksecurity.googleapis.com dns.googleapis.com

# 2. Egress network: VPC, subnet, NAT, firewall policy (allow api.anthropic.com only)
gcloud compute networks create scout-spike-vpc --subnet-mode=custom
gcloud compute networks subnets create scout-spike-subnet --network=scout-spike-vpc --region=$R \
  --range=10.62.0.0/26 --enable-private-ip-google-access
gcloud compute routers create scout-spike-router --network=scout-spike-vpc --region=$R
gcloud compute routers nats create scout-spike-nat --router=scout-spike-router --region=$R \
  --auto-allocate-nat-external-ips --nat-all-subnet-ip-ranges
gcloud compute network-firewall-policies create scout-spike-fw-policy --global
gcloud compute network-firewall-policies rules create 1000 --firewall-policy=scout-spike-fw-policy --global-firewall-policy \
  --direction=EGRESS --action=allow --layer4-configs=tcp:443 --dest-fqdns=api.anthropic.com \
  --src-ip-ranges=10.62.0.0/26
gcloud compute network-firewall-policies rules create 65000 --firewall-policy=scout-spike-fw-policy --global-firewall-policy \
  --direction=EGRESS --action=deny --layer4-configs=all --dest-ip-ranges=0.0.0.0/0
gcloud compute network-firewall-policies associations create --firewall-policy=scout-spike-fw-policy \
  --network=scout-spike-vpc --name=scout-spike-assoc --global-firewall-policy

# 0. Check the key secret's latest version is ENABLED (on 2026-12-10 version 2 was DISABLED; see §0)
gcloud secrets versions describe latest --secret=orca-anthropic-api-key --format='value(name,state)'

# 3. Runtime SA, with read access to the existing key secret orca-anthropic-api-key (owner-approved
#    for this spike; spend cap 0.50 USD in total). No new secret and no key copy; the binding is removed in cleanup.
gcloud iam service-accounts create scout-spike-run
SA=scout-spike-run@$P.iam.gserviceaccount.com
gcloud secrets add-iam-policy-binding orca-anthropic-api-key --member=serviceAccount:$SA \
  --role=roles/secretmanager.secretAccessor

# 4. Write, verify and deploy the probe: paste the whole §6 block into this same shell. It writes the
#    files to $HOME/scout-spike-probe, checks them, deploys with --source="$D" only if they are there,
#    and prints URL=... It uses a Dockerfile, so this is a Docker build, not a buildpack.
#    (--source creates the Artifact Registry repo "cloud-run-source-deploy" if missing; see cleanup)
#   If it prints "Build failed; check build logs", read the failure (latest build, or put in the id it printed):
#     B=$(gcloud builds list --region=$R --limit=1 --format='value(id)')
#     gcloud builds log $B --region=$R | tail -30
#   If the log shows PERMISSION_DENIED for <number>-compute@developer.gserviceaccount.com (the default build
#   SA on newer projects: it cannot write logs or push to Artifact Registry), grant it the Cloud Run Builder role
#   (removed in cleanup), then paste the §6 block again:
#     PN=$(gcloud projects describe $P --format='value(projectNumber)')
#     gcloud projects add-iam-policy-binding $P --member=serviceAccount:$PN-compute@developer.gserviceaccount.com \
#       --role=roles/run.builder --condition=None

# 5. Expect 404 from your workstation: ingress=internal rejects the internet (measured: 404; the probe itself never returns 404)
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $(gcloud auth print-identity-token)" $URL/

# 6. Let orca-poc-vm invoke this one service only
gcloud run services add-iam-policy-binding scout-spike-svc --region=$R \
  --member=serviceAccount:orca-poc-vm@$P.iam.gserviceaccount.com --role=roles/run.invoker

# 7. (Optional; the test works without it via --resolve) private DNS for run.app on the caller VPC
gcloud dns managed-zones create scout-spike-run-app --dns-name=run.app. --visibility=private \
  --networks=orca-poc-vpc --description="ENG-62 spike"
gcloud dns record-sets create '*.run.app.' --zone=scout-spike-run-app --type=A --ttl=300 \
  --rrdatas=199.36.153.8,199.36.153.9,199.36.153.10,199.36.153.11
```

**Step 8: on `orca-poc-vm`.** Send the worker the `$URL`, and it can run this itself:

```sh
URL=<from step 4>; H=${URL#https://}
TOK=$(curl -s -H 'Metadata-Flavor: Google' \
  "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity?audience=$URL")
c() { curl -sS --resolve "$H:443:199.36.153.8" -H "Authorization: Bearer $TOK" "$@"; }   # drop --resolve if step 7 was done
c -w '\n%{http_code}\n' "$URL/"                     # Q2: expect {"ok":true} 200 (without the header: 403)
c "$URL/egress"                                      # Q1: only api.anthropic.com may answer; others time out
c -w '\n%{time_total}s\n' "$URL/ask?q=What+changed+in+the+latest+Node.js+LTS+release%3F+Cite+sources."   # Q3
c -w '\n%{time_total}s\n' "$URL/sleep?s=420"        # Q3: does a 7-minute idle request survive?
```

**Cleanup (owner):**

```sh
P=spaces-poc-513618; R=us-central1; export CLOUDSDK_CORE_PROJECT=$P
gcloud run services delete scout-spike-svc --region=$R -q
gcloud artifacts docker images list $R-docker.pkg.dev/$P/cloud-run-source-deploy --filter='package~scout-spike-svc'  # delete those
#   (delete the repo cloud-run-source-deploy only if step 4 created it)
gcloud dns record-sets delete '*.run.app.' --zone=scout-spike-run-app --type=A -q
gcloud dns managed-zones delete scout-spike-run-app -q
gcloud secrets remove-iam-policy-binding orca-anthropic-api-key --member=serviceAccount:scout-spike-run@$P.iam.gserviceaccount.com \
  --role=roles/secretmanager.secretAccessor
# only if you granted run.builder in step 4:
#   gcloud projects remove-iam-policy-binding $P --member=serviceAccount:$(gcloud projects describe $P --format='value(projectNumber)')-compute@developer.gserviceaccount.com --role=roles/run.builder
gcloud iam service-accounts delete scout-spike-run@$P.iam.gserviceaccount.com -q
gcloud compute network-firewall-policies associations delete --firewall-policy=scout-spike-fw-policy --name=scout-spike-assoc --global-firewall-policy
gcloud compute network-firewall-policies delete scout-spike-fw-policy --global -q
gcloud compute routers nats delete scout-spike-nat --router=scout-spike-router --region=$R -q
gcloud compute routers delete scout-spike-router --region=$R -q
gcloud compute networks subnets delete scout-spike-subnet --region=$R -q   # may need ~1h after the service is deleted (Direct VPC IPs are released lazily)
gcloud compute networks delete scout-spike-vpc -q
rm -rf "$HOME/scout-spike-probe"
```

The APIs enabled in step 1 can stay on, since they cost nothing idle. The worker created nothing in GCP.

**What the owner must delete after the 2026-12-10 run** (all made by the owner in steps 1 to 7; run the cleanup block above):
- the Cloud Run service `scout-spike-svc` and its images in Artifact Registry `cloud-run-source-deploy` (`us-central1`), plus that repo if step 4 created it;
- the DNS record `*.run.app.` and the private zone `scout-spike-run-app` on `orca-poc-vpc`. **Delete these first:** while they exist, every `*.run.app` name resolves to the private VIP for all VMs in `orca-poc-vpc`;
- the `secretAccessor` binding for `scout-spike-run` on `orca-anthropic-api-key`, then the service account `scout-spike-run`;
- the firewall policy association `scout-spike-assoc` and the policy `scout-spike-fw-policy`;
- the NAT `scout-spike-nat`, the router `scout-spike-router`, the subnet `scout-spike-subnet` (Direct VPC IPs can take up to about an hour to be released) and the VPC `scout-spike-vpc`;
- `$HOME/scout-spike-probe` on the machine where §6 was pasted.

The `roles/run.builder` grant was not made, so there is nothing to remove for it.

## 6. Probe service: write, verify and deploy in one paste (not committed as code)

This block is §5 step 4. Paste all of it into one shell, in one go. It does five things:

1. sets its own variables;
2. writes four files into the **absolute** directory `$HOME/scout-spike-probe`;
3. checks that they are there and not empty;
4. deploys with `--source="$D"`, **only if** the check passed;
5. prints the service URL.

A `Dockerfile` is included, so the build uses Docker (`node:22-slim`) and not a buildpack. If the check prints `MISSING`, nothing is deployed; send the `ls -l` output instead.

```sh
P=spaces-poc-513618; R=us-central1; export CLOUDSDK_CORE_PROJECT=$P
SA=scout-spike-run@$P.iam.gserviceaccount.com
D="$HOME/scout-spike-probe"; rm -rf "$D"; mkdir -p "$D"
cat > "$D/Dockerfile" <<'SPIKE_EOF'
FROM node:22-slim
WORKDIR /app
COPY package.json server.mjs ./
ENV NODE_ENV=production
USER node
CMD ["node", "server.mjs"]
SPIKE_EOF
cat > "$D/.gcloudignore" <<'SPIKE_EOF'
.gcloudignore
SPIKE_EOF
cat > "$D/package.json" <<'SPIKE_EOF'
{ "name": "scout-spike-probe", "version": "1.0.0", "private": true, "type": "module", "main": "server.mjs", "engines": { "node": ">=22" }, "scripts": { "start": "node server.mjs" } }
SPIKE_EOF
cat > "$D/package-lock.json" <<'SPIKE_EOF'
{
  "name": "scout-spike-probe",
  "version": "1.0.0",
  "lockfileVersion": 3,
  "requires": true,
  "packages": {
    "": {
      "name": "scout-spike-probe",
      "version": "1.0.0",
      "engines": {
        "node": ">=22"
      }
    }
  }
}
SPIKE_EOF
cat > "$D/server.mjs" <<'SPIKE_EOF'
import http from 'node:http';
const KEY = process.env.ANTHROPIC_API_KEY;
const MODEL = process.env.MODEL ?? 'claude-sonnet-5-5';
const TOOLS = [
  { type: 'web_search_20260209', name: 'web_search', max_uses: 2 },
  { type: 'web_fetch_20260209', name: 'web_fetch', max_uses: 2, max_content_tokens: 4000 },
];
async function probe(url) {
  const t = Date.now();
  try { const r = await fetch(url, { signal: AbortSignal.timeout(5000) }); return { url, status: r.status, ms: Date.now() - t }; }
  catch (e) { return { url, error: String(e.cause?.code ?? e.name), ms: Date.now() - t }; }
}
async function ask(q) {
  const t = Date.now(); const messages = [{ role: 'user', content: q }];
  const usage = { input_tokens: 0, output_tokens: 0, web_search_requests: 0, web_fetch_requests: 0 };
  let msg, calls = 0;
  while (calls < 5) {
    const r = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: { 'x-api-key': KEY, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
      body: JSON.stringify({ model: MODEL, max_tokens: 4096, messages, tools: TOOLS }),
    });
    msg = await r.json(); calls++;
    if (!r.ok) return { ms: Date.now() - t, status: r.status, error: msg.error };
    usage.input_tokens += msg.usage?.input_tokens ?? 0; usage.output_tokens += msg.usage?.output_tokens ?? 0;
    usage.web_search_requests += msg.usage?.server_tool_use?.web_search_requests ?? 0;
    usage.web_fetch_requests += msg.usage?.server_tool_use?.web_fetch_requests ?? 0;
    if (msg.stop_reason !== 'pause_turn') break;
    messages.push({ role: 'assistant', content: msg.content });
  }
  const text = msg.content.filter((b) => b.type === 'text');
  return { ms: Date.now() - t, calls, model: MODEL, stop_reason: msg.stop_reason, usage,
    text: text.map((b) => b.text).join(''),
    citations: [...new Set(text.flatMap((b) => b.citations ?? []).map((c) => c.url))] };
}
http.createServer(async (req, res) => {
  const u = new URL(req.url, 'http://x'); let out;
  if (u.pathname === '/egress') out = await Promise.all(['https://api.anthropic.com/v1/models', 'https://example.com/',
    'https://github.com/', 'https://registry.npmjs.org/', 'https://www.google.com/', 'https://storage.googleapis.com/'].map(probe));
  else if (u.pathname === '/ask') out = await ask(u.searchParams.get('q') ?? 'Say hi.');
  else if (u.pathname === '/sleep') { const s = Number(u.searchParams.get('s') ?? 300); await new Promise((r) => setTimeout(r, s * 1000)); out = { slept: s }; }
  else out = { ok: true };
  res.writeHead(200, { 'content-type': 'application/json' }); res.end(JSON.stringify(out));
}).listen(process.env.PORT ?? 8080);
SPIKE_EOF
ls -l "$D"
if test -s "$D/Dockerfile" && test -s "$D/package.json" && test -s "$D/server.mjs"; then
  echo "OK: probe files present in $D"
  gcloud run deploy scout-spike-svc --source="$D" --region=$R --service-account=$SA \
    --ingress=internal --no-allow-unauthenticated \
    --network=scout-spike-vpc --subnet=scout-spike-subnet --vpc-egress=all-traffic \
    --set-secrets=ANTHROPIC_API_KEY=orca-anthropic-api-key:latest \
    --timeout=3600 --cpu=1 --memory=512Mi --max-instances=1 \
  && URL=$(gcloud run services describe scout-spike-svc --region=$R --format='value(status.url)') \
  && echo "URL=$URL"
else
  echo "MISSING: probe files not written; nothing deployed"
fi
```

The service listens on `$PORT` (Cloud Run sets 8080). The model is set by the `MODEL` env var, default `claude-sonnet-5-5`. Each `/ask` is capped at 2 searches, 2 fetches and 4,000 tokens per fetched page.

What to expect from `/egress`:
- `api.anthropic.com/v1/models` returns `401`. That is the pass: it was reached without a key.
- Every other URL returns `error` (a timeout or `ECONNREFUSED`).
- If `storage.googleapis.com` answers, the instance reaches Google APIs over the VIP, which the subnet's Private Google Access allows. Add a deny for `199.36.153.8/30` and `199.36.153.4/30` if that should be closed too.

## 7. Sources (docs)

- Cloud Run Direct VPC egress (firewall rules apply; network tags; no firewall logging; no secure tags): https://docs.cloud.google.com/run/docs/configuring/vpc-direct-vpc
- Cloud NGFW policies on the Direct VPC egress subnet, default-deny pattern: https://docs.cloud.google.com/architecture/multi-agent-private-networking-patterns
- FQDN objects: https://docs.cloud.google.com/firewall/docs/fqdn-objects-overview
- Ingress `internal`, Private Google Access, `run.app` DNS: https://docs.cloud.google.com/run/docs/securing/ingress and https://docs.cloud.google.com/run/docs/securing/private-networking
- Request timeout (60 min) and job task timeout (168 h): https://docs.cloud.google.com/run/quotas and https://docs.cloud.google.com/run/docs/configuring/task-timeout
- Anthropic pricing (web search $10 per 1,000; web fetch has no extra charge): https://platform.claude.com/docs/en/about-claude/pricing
