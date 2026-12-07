# AI Agent Harness: runbook

Human steps for the harness. Console steps are done by Tristan unless a step says otherwise.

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
