# ENG-65: Retire the Scout VM (plan)

Ticket: https://linear.app/tristan-secord/issue/ENG-65/retire-the-scout-vm

This is a plan only. It removes nothing. The removal pull request comes later, after the gate in "Gate" is met, and may edit only `infra/scout/`, `images/scout/` and `infra/scout/README.md`. The owner runs every `terraform apply`.

## Why

Research is moving to a small Cloud Run service in `spaces-poc-513618` (decided 2026-12-10 after the ENG-62 spike; replaces the Scout VM design of ENG-31/ENG-37). The service calls the Anthropic Messages API with hosted `web_search`/`web_fetch`, holds only the Anthropic key, has no shell or local tools, and its egress is limited to `api.anthropic.com` (Direct VPC egress plus a firewall policy). Callers authenticate with Google ID tokens (`roles/run.invoker`), so pairing, the internal load balancer and the VPC peering are no longer needed.

## Gate

Do not open the removal pull request until all of these are true:

1. ENG-64 (the Cloud Run service) is merged into `main`.
2. The owner has applied it in `spaces-poc-513618`.
3. The checks in "Confirm Cloud Run works first" pass.
4. The owner confirms on ENG-65 that the VM can go.

Today none of these holds: ENG-64 is in Backlog, and PR #56 (`docs/eng-62.md`) was closed without merging.

## Confirm Cloud Run works first

Run these from a caller that should have access (an `orca-poc-vpc` dev VM) and record the output on ENG-65. Exact service name and URL come from ENG-64's outputs.

1. **Authenticated call works.** With an ID token for the caller's identity (`gcloud auth print-identity-token --audiences=<service URL>`), a research request returns a reply with citations.
2. **Unauthenticated call fails.** The same request without a token, or with a token for an identity that lacks `roles/run.invoker`, returns 401 or 403.
3. **Egress is limited.** The service reaches `api.anthropic.com` only. The firewall log for its egress policy shows no allowed traffic to any other host and `DENIED` entries if anything else was tried.
4. **No VM traffic.** Over a working day, `scout-orca` (backend service) shows no client connections, and nothing in the repo or bot configs still points at `scout-ilb:16768`. Check with `git grep -n 'scout-ilb\|16768'` outside `infra/scout` and `images/scout`.
5. **Callers switched.** The bots and apps that used Scout call the Cloud Run service instead (ENG-64 or its follow-up names them).

## What is removed

From `infra/scout` (names from `infra/scout/README.md`, "What it creates"):

| File | Resources removed | Notes |
| --- | --- | --- |
| `compute.tf` | `google_compute_instance_template.this` (`scout-*`), `google_compute_region_instance_group_manager.this` (`scout-mig`), `google_compute_region_health_check.orca`, `google_compute_region_backend_service.orca`, `google_compute_forwarding_rule.orca` (`scout-orca`), `google_compute_address.ilb` (`scout-ilb`) | The whole VM, its health check and the internal load balancer. |
| `peering.tf` | `google_compute_network_peering.scout_to_client`, `google_compute_network_peering.client_to_scout`, `google_compute_network_firewall_policy_rule.client_allow_scout_egress`, `data.google_compute_network.client` | Removes both peering halves and the rule `scout-allow-egress-to-scout` (priority 1300) in `orca-poc-fw-policy`. |
| `firewall.tf` | Rules `allow_clients_ingress`, `allow_health_check_ingress`, `allow_iap_ssh_ingress`, `allow_fqdn_os_packages_egress` | VM-only rules: client ingress on the Orca port, health checker ingress, IAP SSH, and apt hosts. |
| `outputs.tf` | `instance_group`, `ilb_address`, `orca_port`, `client_source_ranges`, `peered_client_vpcs`, `list_instances_command` | Outputs for removed resources. |
| `variables.tf` | Variables used only by the removed resources (`zones`, `instance_count`, `machine_type`, `boot_disk_size_gb`, `boot_image`, `client_source_ranges`, `client_vpcs`, `allow_iap_ssh`, `orca_version`, `orca_port`, `node_version`, `claude_code_version`) | Remove each only if nothing kept still reads it. |
| `test/scout.tftest.hcl` | Assertions on removed resources | Keep the file only for what stays. |

And the whole of `images/scout/` (`orca.service`, `startup.sh`, `scout-load-secrets.sh`, `scout-block-metadata.sh`, `scout-pair.sh`), which only the instance template uses.

`infra/scout/README.md` is rewritten to describe only what stays, with a short note that the VM was retired in ENG-65 and research now runs on Cloud Run (ENG-64).

## What is kept, pending an answer

The ticket names the MIG, the ILB, the VPC peering and the VM firewall rules. It does not name these, so the removal pull request keeps them unless the owner says otherwise:

- `scout-vpc`, `scout-subnet`, `scout-router`, `scout-nat`, the private DNS zone `scout-googleapis`, the firewall policy itself and its `deny_all_*`, `allow_google_apis_egress` and `allow_fqdn_https_egress` rules. Cloud Run's Direct VPC egress may reuse this network and the `api.anthropic.com` egress rule. If ENG-64 builds its own network, these can go in a later ticket.
- Service account `scout-vm` and its role bindings, and the secret `scout-anthropic-api-key`. ENG-64 may reuse the secret. Disabling or deleting the key is a separate owner decision.
- `google_project_service` entries (APIs). Disabling APIs can break other stacks.

Open question for the owner, to answer before the removal pull request: does ENG-64 reuse `scout-vpc`, its egress rules and `scout-anthropic-api-key`, or should those be removed too?

## Order

1. Meet the gate above.
2. Scale the VM to zero first, without code changes, and leave it there for at least one working day to catch any caller that was missed:
   `gcloud compute instance-groups managed resize scout-mig --size 0 --project spaces-poc-513618 --region us-central1`
3. Open the removal pull request (one pull request, edits limited to `infra/scout/`, `images/scout/` and `infra/scout/README.md`). CI does not run Terraform, so the author runs `terraform -chdir=infra/scout init -backend=false`, `validate` and `test` and puts the output in the test plan.
4. After a human merges it, the owner runs the apply step below.
5. The owner records the plan summary and the post-apply checks on ENG-65.

Within one apply, Terraform orders the deletions from the dependency graph: forwarding rule, backend service, MIG, health check, instance template and address; then the peering and the client egress rule. No manual ordering is needed.

## Owner apply step

```bash
terraform -chdir=infra/scout init -backend-config=backend.hcl
terraform -chdir=infra/scout plan -out=retire.tfplan
```

Read the plan before applying. It must show only **destroy** actions, only for the resources in "What is removed", and nothing in "What is kept". Stop if it shows a change to `scout-vpc`, the secret, the service account or any Cloud Run resource.

```bash
terraform -chdir=infra/scout apply retire.tfplan
```

After apply:

- `gcloud compute instance-groups managed list --project spaces-poc-513618` no longer lists `scout-mig`.
- `gcloud compute networks peerings list --network orca-poc-vpc --project spaces-poc-513618` no longer lists `orca-poc-vpc-to-scout`.
- `orca-poc-fw-policy` no longer has `scout-allow-egress-to-scout`.
- A second `terraform plan` shows no changes.
- The Cloud Run checks 1 to 3 still pass.

## Rollback

- **Before the removal pull request merges** (VM only scaled to zero): resize `scout-mig` back to 1, or run `terraform apply` from `main`, which sets it back to `instance_count`.
- **After apply:** revert the removal pull request on a branch, have a human merge the revert, and have the owner run `terraform apply`. That recreates the instance template, MIG, health check, ILB, address, peering and the `orca-poc-fw-policy` rule from code. The startup script in `images/scout/` comes back with the revert. The VM needs the same setup as a first install: the secret version must still be enabled, and pairing and the checks in the old `infra/scout/README.md` "Verify" section must be run again. Rollback is therefore only possible while `scout-anthropic-api-key` and `scout-vpc` still exist, which is one more reason to keep them until Cloud Run has run cleanly for a while.
