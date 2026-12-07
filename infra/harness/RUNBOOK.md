# AI Agent Harness: runbook

Human steps for the harness. Console steps are done by Tristan unless a step says otherwise.

## Anthropic keys, one per developer (T4, ENG-5)

Decision (Tristan Secord, Dec 7 2026): a company Claude Console organization. Each developer is a member with a personal API key, so per-person usage, cost and limits show in the Console. Each developer has a Console workspace with a monthly spend limit, and one Secret Manager secret, `anthropic-key-<person>`, that only the `harness-proxy` service account can read. The `harness-task-vm` service account can read none of them.

`<person>` is a slug (lowercase letters, digits, hyphens) listed in the Terraform variable `anthropic_key_people`. The same slug names the developer's workspace below so the two are easy to match.

Sources: [Workspaces](https://platform.claude.com/docs/en/manage-claude/workspaces), [Usage and Cost Analytics API](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api), [Rate limits](https://platform.claude.com/docs/en/api/rate-limits).

### 1. Console organization (once, Tristan)

1. Use the company Claude Console organization at `platform.claude.com`. ZDR for the organization is arranged separately with Anthropic sales (plan, Open Question 12).
2. Under Spend limits (`platform.claude.com/spending/spend-limits`), note or set the organization's monthly spend limit. It applies on top of every workspace limit.

### 2. Invite a developer (Tristan)

1. Settings, Members (`platform.claude.com/settings/members`): invite the developer to the organization. Note that organization admins get Workspace Admin on every workspace and cannot be removed from a workspace while they hold that role.
2. Wait for them to accept.

### 3. One workspace per developer, with a monthly spend limit (Tristan)

Only organization admins can create workspaces.

1. Settings, Workspaces (`platform.claude.com/settings/workspaces`), Create workspace. Name it after the developer's slug, for example `harness-alice`.
2. Members page, Add to workspace: select that workspace, the developer, and a workspace role that can create API keys (Workspace Developer or Workspace Limited Developer).
3. Spend limits (`platform.claude.com/spending/spend-limits`), Workspace limits: select the workspace, then Set limit next to Monthly spend limit. A workspace limit can only be at or below the organization's. If it is never set, it equals the organization's.
4. Record the workspace here:

| Person (slug) | Workspace | Monthly spend limit | Set on |
| --- | --- | --- | --- |
| | | | |

When the limit is reached, API calls fail with HTTP 400 `invalid_request_error`, "You have reached your specified workspace API usage limits", until the next month or until the limit is raised.

### 4. Create the developer's secret (Tristan, Terraform)

Add the slug to `anthropic_key_people` in `infra/harness/terraform.tfvars` (git-ignored; see `terraform.tfvars.example`), then:

```bash
terraform -chdir=infra/harness plan -out=tfplan    # expect: 1 google_secret_manager_secret and 1 google_secret_manager_secret_iam_member to add
terraform -chdir=infra/harness apply tfplan
infra/harness/scripts/check-iam.sh                 # expect: check-iam: pass
```

The secret is created empty. Terraform never creates a version, so no key is in state (`infra/harness/scripts/check-state.sh`).

### 5. Add the key (each developer)

1. In the Console, switch to your own workspace and create a personal API key there. Do not paste it into chat, a ticket, code or a tfvars file.
2. Add it to your secret. The script reads the key from stdin or a file, never from an argument, and never prints it:

   ```bash
   infra/harness/scripts/add-anthropic-key.sh <person>              # paste at the hidden prompt
   infra/harness/scripts/add-anthropic-key.sh <person> /path/to/key # or from a file; delete the file afterwards
   ```

   It needs permission to add versions to `anthropic-key-<person>` (`secretmanager.versions.add`). Who holds that is an open question on the ENG-5 pull request; until it is answered, a project owner can run the script on the developer's behalf by having them type the key at the hidden prompt.
3. To rotate, create a new key in the Console, add it the same way (the newest version is `latest`), then delete the old key in the Console.

### 6. Check the key (Tristan)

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

### 7. Per-person usage and cost

Personal keys act as their user, so usage shows under that person (the `actor`) on the Console Usage and Cost pages, and in the Usage and Cost Analytics API with `group_by[]=actor`. Each developer's workspace also reports under its own workspace ID.

### 8. Offboard a developer (Tristan)

1. Settings, Members: remove the member from the organization (Workspace dropdown set to All). Their personal keys are archived and stop working.
2. Remove their slug from `anthropic_key_people` and apply. The plan shows 1 `google_secret_manager_secret` and 1 `google_secret_manager_secret_iam_member` to destroy; destroying the secret deletes all of its versions.

   ```bash
   terraform -chdir=infra/harness plan -out=tfplan
   terraform -chdir=infra/harness apply tfplan
   infra/harness/scripts/check-iam.sh
   ```

3. Remove their row from the table in step 3.
