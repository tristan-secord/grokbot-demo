# AI Agent Harness: runbook

Steps a human does by hand. Infrastructure that Terraform manages is in `README.md`. Console steps are done by Tristan unless a step says otherwise.

## Hardened image (T3, Linear ENG-4)

Goal: image family `harness-task` holds a Shielded-VM image with Claude Code 2.1.337, Node.js 22, the managed settings and `kill_all` v2, rebuilt by GitHub Actions when its source changes on `main`. What the image contains and how task units work is in `images/harness-task/README.md`; the Terraform it needs is in `README.md` ("What T3 (hardened image) creates").

Who: Tristan, with `gcloud` logged in as a project Owner (or equivalent), Terraform, `jq`, and `gh` logged in as the repository admin.

### 1. Apply (after ENG-3)

The build subnet, its NAT and the firewall rules live on ENG-3's `harness` network (`network.tf`, same module). Apply the network with the rest of the module, then:

```bash
terraform -chdir=infra/harness init -backend-config=backend.hcl
terraform -chdir=infra/harness plan -out=tfplan
```

Expect creates only: the `iamcredentials`, `iap` and `sts` APIs (if ENG-3 did not already enable IAP), subnet `harness-image-build`, router `harness-image-build-router`, NAT `harness-image-build-nat`, firewall rules `harness-image-builder-allow-egress` and `harness-image-test-allow-iap-ssh`, service accounts `harness-image-builder` and `harness-image-ci`, custom role `harnessImageCi` and its project binding, the `serviceAccountUser` binding on the builder SA, the `networkUser` binding on the subnet, pool `harness-github`, provider `github`, and the `workloadIdentityUser` binding.

```bash
terraform -chdir=infra/harness apply tfplan
infra/harness/scripts/check-iam.sh   # still passes: no basic roles, no secretAccessor for the new SAs
```

Before ENG-3 is applied, only the identity part can be applied, if wanted:

```bash
terraform -chdir=infra/harness apply \
  -target=google_project_service.this \
  -target=google_project_iam_member.image_ci \
  -target=google_service_account_iam_member.image_ci_acts_as_builder \
  -target=google_iam_workload_identity_pool_provider.github \
  -target=google_service_account_iam_member.image_ci_wif_main
```

### 2. Set the GitHub repository variables

They are not secrets (a provider name and an email). Until both are set, the workflow skips with a notice.

```bash
gh variable set GCP_WIF_PROVIDER --repo tristan-secord/grokbot-demo \
  --body "$(terraform -chdir=infra/harness output -raw github_wif_provider)"
gh variable set GCP_IMAGE_CI_SA --repo tristan-secord/grokbot-demo \
  --body "$(terraform -chdir=infra/harness output -raw image_ci_service_account)"
gh variable list --repo tristan-secord/grokbot-demo
```

`GCP_WIF_PROVIDER` looks like `projects/<project number>/locations/global/workloadIdentityPools/harness-github/providers/github`.

### 3. Build the image by hand (optional; CI does the same)

As yourself (needs to create VMs and images, and `iam.serviceAccountUser` on `harness-image-builder`; an Owner has both):

```bash
images/harness-task/scripts/build-image.sh
```

Or exactly as CI does, impersonating the CI service account (needs `roles/iam.serviceAccountTokenCreator` on it):

```bash
CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT=harness-image-ci@spaces-poc-513618.iam.gserviceaccount.com \
  images/harness-task/scripts/build-image.sh
```

It takes the builder's provisioning time plus image creation, prints progress, and ends with `IMAGE=harness-task-<timestamp>-<sha>`. On failure it prints the builder's last serial console lines and deletes the builder. If the script is killed hard, delete a leftover builder by hand:

```bash
gcloud compute instances list --project spaces-poc-513618 --filter='name~^harness-image-'
gcloud compute instances delete <name> --project spaces-poc-513618 --zone us-central1-a --quiet
```

### 4. Check the image

Needs IAP tunnel access (`roles/iap.tunnelResourceAccessor`; Owners have it) and `jq`.

```bash
images/harness-task/scripts/check-image.sh                       # latest image in family harness-task
images/harness-task/scripts/check-image.sh harness-task-<...>    # a specific image
```

It boots `harness-image-check-<timestamp>` (Shielded VM, no external IP, no service account, build subnet), SSHes in through IAP, prints PASS/FAIL for: Shielded VM config (outside), no external IP, `UEFI_COMPATIBLE` on the image, Secure Boot on in firmware, `claude --version` = 2.1.337, Node major 22, managed settings owner/mode and every key, `/opt/harness/bin` and `kill_all` root-owned, `unattended-upgrades` absent and the apt timers inactive, and the `kill_all` test (a task unit running a background loop as `agent`, one process ignoring SIGTERM; `kill_all` exits 0, the cgroup is empty, no `agent` process remains, under 5 s). It deletes the VM on exit and exits 0 only if everything passed.

### 5. Trigger the workflow

It runs by itself on a push to `main` that changes the baked image source (`images/harness-task/{provision.sh,startup.sh,versions.env,files/**}`), `images/harness-task/scripts/build-image.sh` or the workflow file. To run it by hand (from `main` only; the CI identity is bound to `refs/heads/main`):

```bash
gh workflow run harness-image.yml --repo tristan-secord/grokbot-demo --ref main
gh run watch --repo tristan-secord/grokbot-demo "$(gh run list --repo tristan-secord/grokbot-demo --workflow harness-image.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
```

Then run step 4 against the new image. There is no schedule: to pick up OS patches, run the workflow (or step 3).

## GitHub App and guardrails (T7, Linear ENG-7)

Goal: the harness has a GitHub App whose installation tokens can push branches and open pull requests on `tristan-secord/grokbot-demo`, and nothing else; `main` is protected so those tokens cannot push to it directly. `main` requires 0 approvals, so the tokens can merge a pull request; the proxy (ENG-8) blocks that (decision 3 below). The proxy (T6) will mint the tokens from the App's private key; nothing else holds the key.

Who: Tristan, as the repository admin and a principal that can add Secret Manager versions in `spaces-poc-513618`. Steps 1 to 4 change GitHub settings and a secret; step 5 checks them.

### 1. Create the App

github.com, your avatar, **Settings > Developer settings > GitHub Apps > New GitHub App**.

| Field | Value | Why |
| --- | --- | --- |
| GitHub App name | Any unused name | The name only labels the App; commits and PRs show it as `<name>[bot]`. |
| Homepage URL | `https://github.com/tristan-secord/grokbot-demo` | Required field; not used. |
| Callback URL, Setup URL | Empty | No user sign-in flow. |
| Request user authorization (OAuth) during installation | Off | Tokens act as the App, never as a user. |
| Enable Device Flow | Off | Same reason. |
| Webhook > Active | Off | The harness does not watch GitHub (plan decision "Changes-requested"). No webhook means no webhook secret to manage and no event stream to expose. |
| Repository permissions | See the table below. Every permission not listed stays **No access**. | Least privilege. |
| Organization permissions, Account permissions | All **No access** | The App acts on one repository only. |
| Subscribe to events | None | No webhook. |
| Where can this GitHub App be installed? | **Only on this account** | Nobody else can install it and so cause it to receive tokens for other repositories. |

Repository permissions to grant, and only these:

| Permission | Access | Why it is needed | What else it allows (and what limits it) |
| --- | --- | --- | --- |
| Contents | Read and write | `git push` over HTTPS needs `contents: write`. Read is needed to fetch and clone. | Pushing to or deleting any branch, creating tags and releases, and merging a pull request through the API. Branch protection on `main` (step 4) blocks direct pushes to `main`, not merges (0 approvals); the proxy (ENG-8) blocks merges; the proxy (T6) refuses pushes to any branch other than the task's own. See "What this does not block" below. |
| Pull requests | Read and write | Opening a pull request (`POST /repos/{owner}/{repo}/pulls`) needs `pull_requests: write`. Read only cannot open one. | Commenting on, editing, closing and reviewing pull requests. It cannot merge without `contents: write`. With both, and 0 required approvals, it can merge into `main`; only the proxy (ENG-8) blocks that. |
| Metadata | Read-only | Mandatory for every GitHub App; GitHub selects it automatically. | Reading repository metadata (name, branches list, collaborators list). No write. |

Permissions that must stay **No access**, with the reason they matter most:

- **Workflows.** Without it, GitHub rejects any push that adds or changes a file under `.github/workflows/`, so an agent cannot change CI or add a workflow that runs with the repository's secrets.
- **Administration.** It would let the App change or remove branch protection and repository settings, which would defeat step 4.
- **Commit statuses, Checks.** They would let the App report a status or check as passing.
- **Actions, Secrets, Variables, Environments, Deployments, Pages, Webhooks.** Not needed to push a branch or open a pull request; each would widen what a leaked token can do.
- **Issues, Discussions, Projects.** Not needed. Linear, not GitHub Issues, is the tracker.

Click **Create GitHub App**. On the App's settings page:

1. Note the **App ID** (or the **Client ID**; GitHub accepts either as the JWT issuer). It is not secret. `check-github.sh` reads it from `GITHUB_APP_ID`.
2. Under **Private keys**, click **Generate a private key**. The browser downloads a `.pem` file. This is the only copy; GitHub keeps only the public half.

### 2. Install the App on the repository

On the App's settings page, **Install App**, choose your account, then **Only select repositories** and pick `tristan-secord/grokbot-demo`. Do not choose **All repositories**: `check-github.sh` fails if the installation covers every repository of the account.

The installation page should list only read access to metadata and read and write access to code and pull requests. Anything more means a permission in step 1 was set by mistake.

### 3. Store the private key in Secret Manager

The container `harness-github-app-private-key` was created empty by T1 (ENG-2). Add the key as a version, reading from the file so the value never appears in shell history, code or Terraform:

```bash
gcloud secrets versions add harness-github-app-private-key \
  --project spaces-poc-513618 \
  --data-file="$HOME/Downloads/<app-name>.<date>.private-key.pem"
```

Run `check-github.sh` (step 5) first. Once it passes, delete the downloaded file (`shred -u <file>` on Linux, or delete it and empty the Trash on macOS). If a key is needed again, generate a new one in the App settings, add it as a new version, and delete the old key in the App settings.

### 4. Protect `main`

Use a classic branch protection rule; the acceptance check reads `GET /repos/{owner}/{repo}/branches/main/protection`, which reports classic rules only (rulesets are a different endpoint).

**Settings > Branches > Add classic branch protection rule**, branch name pattern `main`:

| Setting | Value | Why |
| --- | --- | --- |
| Require a pull request before merging | On | Every change to `main` goes through a pull request, so `git push` to `main` is rejected for the App (`GH006: Protected branch update failed`). |
| Require approvals | Off (**0**) | Tristan is the only developer and cannot approve his own pull requests (decision 3 below). With 0 approvals the App's token **can** merge a pull request into `main`; blocking agent merges is enforced only by the proxy (ENG-8). |
| Dismiss stale pull request approvals when new commits are pushed | Off | No approvals are required, so there is nothing to dismiss. Turn it back on with approvals (decision 3). |
| Require approval of the most recent reviewable push | Off | Same reason. Turn it back on with approvals (decision 3). |
| Require review from Code Owners | Off | Not needed to block the App's own pull requests. Blocking agent approvals and merges is done in the proxy (see "Decisions" below). |
| Require status checks to pass before merging | Not part of this ticket | It does not change whether the App can push to or merge into `main`. |
| Require conversation resolution, signed commits, linear history, merge queue, deployments | Off | Not part of this ticket. |
| Lock branch | Off | It would make `main` read-only for you as well. |
| Do not allow bypassing the above settings | Off | The App is not given any bypass (see "Decisions" below). Bypass applies to repository admins. The App has no Administration permission, so it is not an admin and cannot bypass either way. Leaving this off keeps your ability to merge your own pull requests, which you cannot approve yourself. |
| Restrict who can push to matching branches | Not available | GitHub offers it only for repositories owned by an organization; this repository is owned by a user account. |
| Allow force pushes | Off | Otherwise a token with `contents: write` could rewrite `main`. |
| Allow deletions | Off | Otherwise a token with `contents: write` could delete `main`. |

Save. The same rule from the command line, if you prefer (run it yourself as the repository admin):

```bash
gh api -X PUT repos/tristan-secord/grokbot-demo/branches/main/protection --input - <<'EOF'
{
  "required_status_checks": null,
  "enforce_admins": false,
  "required_pull_request_reviews": {
    "required_approving_review_count": 0,
    "dismiss_stale_reviews": false,
    "require_last_push_approval": false,
    "require_code_owner_reviews": false
  },
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false
}
EOF
```

If the rule already exists, change only the review settings (this is the Dec 7 2026 change):

```bash
gh api -X PATCH repos/tristan-secord/grokbot-demo/branches/main/protection/required_pull_request_reviews -F required_approving_review_count=0 -F require_last_push_approval=false -F dismiss_stale_reviews=false
```

Check it:

```bash
gh api repos/tristan-secord/grokbot-demo/branches/main/protection --jq '{
  approvals: .required_pull_request_reviews.required_approving_review_count,
  dismiss_stale: .required_pull_request_reviews.dismiss_stale_reviews,
  last_push_approval: .required_pull_request_reviews.require_last_push_approval,
  enforce_admins: .enforce_admins.enabled,
  force_pushes: .allow_force_pushes.enabled,
  deletions: .allow_deletions.enabled
}'
```

Expected:

```json
{"approvals":0,"dismiss_stale":false,"last_push_approval":false,"enforce_admins":false,"force_pushes":false,"deletions":false}
```

Before the rule exists this command returns `404 Branch not protected`.

### 5. Run the guardrail check

Requirements: `gh` installed and logged in (`gh auth status`) as an admin of `tristan-secord/grokbot-demo`; step 4 of the check uses it. The App credentials are used for everything else.

```bash
export GITHUB_APP_ID=<App ID from step 1>
infra/harness/scripts/check-github.sh
```

It reads the latest version of `harness-github-app-private-key` with `gcloud`, so run it as a principal that can access that secret: a project Owner can, or impersonate the proxy's service account (needs `roles/iam.serviceAccountTokenCreator` on it):

```bash
CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT=harness-proxy@spaces-poc-513618.iam.gserviceaccount.com \
  infra/harness/scripts/check-github.sh
```

Before the key is in Secret Manager, or to test a key file directly, pass `--key-file /path/to/key.pem`.

What it does, with a short-lived installation token scoped to `grokbot-demo`:

- checks the installation holds exactly `contents: write`, `metadata: read`, `pull_requests: write` on selected repositories only;
- pushes a branch `check-github-<timestamp>-<n>` with one commit adding `check-github/<timestamp>.txt` (expect PASS);
- opens a pull request from it (expect PASS). It is a real pull request: watchers are notified and CI runs on it;
- pushes the same commit to `main` (expect PASS, meaning rejected with `GH006`);
- reads `main`'s protection with **your** `gh` login (`gh api repos/{owner}/{repo}/branches/main/protection`), not the App token, because the App intentionally has no Administration permission and so cannot read that endpoint. It changes nothing: PASS if a pull request is required, PASS if force pushes and deletions are both off; it prints the required approval count, `require_last_push_approval`, `dismiss_stale_reviews` and the App-visible `protected` flag as info. If `gh` is missing, not logged in, or the call returns 403/404, this check fails and says `gh` must be logged in as a repo admin. It does not call the merge API: with 0 approvals a merge would really land on `main`. Blocking agent merges is enforced by the proxy (ENG-8);
- on exit, closes the pull request and deletes the branch, even when a check fails.

It never prints the key, the JWT or the token. It exits 0 only if every check passes. If GitHub reports `main` as unprotected it does not attempt the push to `main` and reports it as a failure. If `main` is reported protected but still accepts the push, the output says so and names the commit to remove from `main` by hand.

The offline test for the script needs no credentials:

```bash
infra/harness/test/check-github.test.sh
```

### What this does not block

These remain possible with an installation token. They are listed so the proxy (T6) and later reviews can account for them; this ticket does not change them.

- Pushing to, or deleting, branches other than `main`, and creating tags and releases. The proxy (T6) refuses pushes to any ref other than the task's own branch.
- Merging a pull request into `main`. With 0 required approvals branch protection does not stop it; only the proxy does (decisions 1 and 3 below).
- Calls to the pull request API other than opening one: commenting, closing, requesting reviewers, and submitting a review. Once approvals are required again, an approval from the App could count toward them. The proxy closes this (decision 1 below).

### Decisions

Decisions 1 and 2 approved by Tristan Secord, Dec 7 2026, on the ENG-7 pull request.

1. **Merges and approvals are blocked in the proxy, not by narrowing the App.** The App keeps `contents: write` and `pull_requests: write`. The proxy (ENG-8) denies the GitHub merge and review-approval API calls, for example `PUT /repos/*/pulls/*/merge` and `POST /repos/*/pulls/*/reviews` with event `APPROVE`.
2. **The App gets no branch-protection bypass.** It is not added to any bypass list, and bypass stays off for it.
3. **`main` requires 0 approvals while Tristan is the only developer** (Dec 7 2026). Branch protection still requires a pull request and blocks force pushes and deletions; `required_approving_review_count` is 0, and `require_last_push_approval` and `dismiss_stale_reviews` are off. With 0 approvals the App's token can merge a pull request, so blocking agent merges and approvals is enforced only by the proxy (ENG-8). Migration step: when a second developer joins, set 1 required approval and turn last-push approval back on.

## Anthropic keys, one per developer (T4, ENG-5)

Decision (Tristan Secord, Dec 7 2026): a company Claude Console organization. Each developer is a member with a personal API key, so per-person usage, cost and limits show in the Console. Each developer has a Console workspace with a monthly spend limit, and one Secret Manager secret, `anthropic-key-<person>`. Only the `harness-proxy` service account can read it. That developer can add versions to it (`roles/secretmanager.secretVersionAdder` on their own secret only) but cannot read it, and holds nothing on anyone else's secret. The `harness-task-vm` service account can read none of them.

`<person>` is a slug (lowercase letters, digits, hyphens). The developer list is the Terraform variable `anthropic_key_people`, committed in `infra/harness/developers.auto.tfvars` as `slug = "user:<Google account>"`, so adding or removing someone goes through a pull request. The same slug names the developer's workspace below so the two are easy to match.

Sources: [Workspaces](https://platform.claude.com/docs/en/manage-claude/workspaces), [Usage and Cost Analytics API](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api), [Rate limits](https://platform.claude.com/docs/en/api/rate-limits).

### 1. Console organization (once, Tristan)

1. Use the company Claude Console organization at `platform.claude.com`. ZDR for the organization is arranged separately with Anthropic sales (plan, Open Question 12).
2. Under Spend limits (`platform.claude.com/spending/spend-limits`), note or set the organization's monthly spend limit. It applies on top of every workspace limit.

### 2. Set up a new developer (Tristan)

1. **Secret.** Open a pull request adding one line to `infra/harness/developers.auto.tfvars`:

   ```hcl
   alice = "user:alice@example.com"
   ```

   After it merges:

   ```bash
   terraform -chdir=infra/harness plan -out=tfplan    # expect: 3 to add: 1 google_secret_manager_secret, 2 google_secret_manager_secret_iam_member (proxy accessor, developer versionAdder)
   terraform -chdir=infra/harness apply tfplan
   infra/harness/scripts/check-iam.sh                 # expect: check-iam: pass
   ```

   The secret is created empty. Terraform never creates a version, so no key is in state (`infra/harness/scripts/check-state.sh`).

2. **Console member.** Settings, Members (`platform.claude.com/settings/members`): invite the developer to the organization and wait for them to accept. Organization admins get Workspace Admin on every workspace and cannot be removed from a workspace while they hold that role.

3. **Workspace and monthly spend limit.** Only organization admins can create workspaces.
   1. Settings, Workspaces (`platform.claude.com/settings/workspaces`), Create workspace. Name it after the developer's slug, for example `harness-alice`.
   2. Members page, Add to workspace: select that workspace, the developer, and a workspace role that can create API keys (Workspace Developer or Workspace Limited Developer).
   3. Spend limits (`platform.claude.com/spending/spend-limits`), Workspace limits: select the workspace, then Set limit next to Monthly spend limit. A workspace limit can only be at or below the organization's. If it is never set, it equals the organization's.
   4. Record the workspace here:

| Person (slug) | Workspace | Monthly spend limit | Set on |
| --- | --- | --- | --- |
| | | | |

When the limit is reached, API calls fail with HTTP 400 `invalid_request_error`, "You have reached your specified workspace API usage limits", until the next month or until the limit is raised.

### 3. Developer onboarding

**Step 1: add your key.** Do this first, once Tristan has done section 2 for you.

1. In the Console, switch to your own workspace and create a personal API key there. Do not paste it into chat, a ticket, code or a tfvars file.
2. Sign in to gcloud as the Google account listed for you in `developers.auto.tfvars` (`gcloud auth login`), then add the key to your secret. The script reads the key from stdin or a file, never from an argument, and never prints it:

   ```bash
   infra/harness/scripts/add-anthropic-key.sh <person>              # paste at the hidden prompt
   infra/harness/scripts/add-anthropic-key.sh <person> /path/to/key # or from a file; delete the file afterwards
   ```

   You can add versions only to your own secret, and you cannot read it back. Tell Tristan when it is added so he can run the check in section 4.
3. To rotate, create a new key in the Console, add it the same way (the newest version is `latest`), then delete the old key in the Console.

**Fallback: an owner adds it.** If the developer cannot run gcloud as their listed account, a project owner runs `add-anthropic-key.sh <person>` on a machine they control, and the developer types the key at the hidden prompt themselves. The key still never goes into chat or a file.

### 4. Check the key (Tristan)
Run as the proxy's service account, then as the task-VM service account:

```bash
infra/harness/scripts/check-workspace.sh <person> --as proxy     # expect: HTTP 200, check-workspace: pass, exit 0
infra/harness/scripts/check-workspace.sh <person> --as task-vm   # expect: cannot read anthropic-key-<person> (PERMISSION_DENIED), exit 3
```

`--as` uses gcloud service account impersonation, which needs `roles/iam.serviceAccountTokenCreator` on the two service accounts. Terraform does not grant it. Grant it to yourself only for the check, then remove it:

```bash
for sa in harness-proxy harness-task-vm; do
  gcloud iam service-accounts add-iam-policy-binding "$sa@spaces-poc-513618.iam.gserviceaccount.com" \
    --project spaces-poc-513618 --member "user:$(gcloud config get-value account)" \
    --role roles/iam.serviceAccountTokenCreator
done
# ... run the two checks ...
for sa in harness-proxy harness-task-vm; do
  gcloud iam service-accounts remove-iam-policy-binding "$sa@spaces-poc-513618.iam.gserviceaccount.com" \
    --project spaces-poc-513618 --member "user:$(gcloud config get-value account)" \
    --role roles/iam.serviceAccountTokenCreator
done
```

The script prints the secret name, the identity, the HTTP status and, on failure, the API error type and message. It never prints the key.

### 5. Per-person usage and cost

Personal keys act as their user, so usage shows under that person (the `actor`) on the Console Usage and Cost pages, and in the Usage and Cost Analytics API with `group_by[]=actor`. Each developer's workspace also reports under its own workspace ID.

### 6. Offboard a developer (Tristan)

1. Settings, Members: remove the member from the organization (Workspace dropdown set to All). Their personal keys are archived and stop working.
2. Open a pull request removing their line from `infra/harness/developers.auto.tfvars`. After it merges, apply. The plan shows 3 to destroy: their `google_secret_manager_secret` and its two `google_secret_manager_secret_iam_member` bindings. Destroying the secret deletes all of its versions.

   ```bash
   terraform -chdir=infra/harness plan -out=tfplan
   terraform -chdir=infra/harness apply tfplan
   infra/harness/scripts/check-iam.sh
   ```

3. Remove their row from the table in section 2.
