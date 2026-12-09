# Harness task image (T3, Linear ENG-4)

Source of the hardened Debian 13 image that harness task VMs boot from, published to GCE image family `harness-task` in project `spaces-poc-513618`. The image is built with a gcloud script (no Packer). Its GCP resources (build subnet and NAT, firewall rules, service accounts, Workload Identity Federation) are Terraform in [`infra/harness/image.tf`](../../infra/harness/image.tf); the commands Tristan runs with credentials are in [`infra/harness/RUNBOOK.md`](../../infra/harness/RUNBOOK.md) ("Hardened image").

## Layout

| Path | What it is |
| --- | --- |
| `versions.env` | Pinned versions: Node.js (with tarball SHA-256) and Claude Code. Changing one means a new image. |
| `startup.sh` | Startup script of the builder VM: unpacks the image source from metadata, runs `provision.sh`, reports `done`/`failed` in a guest attribute. |
| `provision.sh` | Runs once, as root, on the builder: everything that goes into the image. |
| `files/` | Files copied into the image: `/opt/harness/bin/kill_all` (kill_all v2), `/etc/claude-code/managed-settings.json`, `/etc/apt/apt.conf.d/99harness-no-auto-upgrades`. |
| `scripts/build-image.sh` | Builds the image and publishes it to family `harness-task`. Run by `.github/workflows/harness-image.yml` or by hand. |
| `scripts/check-image.sh` | Acceptance check from a workstation: boots a throwaway test VM from the image, checks it over IAP SSH (`scripts/check-image-vm.sh` is the part that runs on the VM), deletes it, exits 0 only if everything passed. |
| `test/kill-all.test.sh` | Offline test for `kill_all` (stand-in `systemctl`, fake cgroup directories, real background processes; no systemd needed). |

Only `versions.env`, `startup.sh`, `provision.sh` and `files/` are sent to the builder; `scripts/`, `test/` and this README are not baked.

## How the build works

`scripts/build-image.sh` boots a builder VM (`e2-standard-4`, `us-central1-a`, Debian 13 from `debian-cloud`, Shielded VM, no external IP, build subnet, tag `harness-image-builder`). Its startup script (`startup.sh`) unpacks the image source (`provision.sh`, `startup.sh`, `versions.env`, `files/`) from instance metadata and runs `provision.sh`, then sets guest attribute `harness-build/status` to `done` or `failed`. The script waits for it, stops the VM, creates image `harness-task-<UTC timestamp>-<git sha>` in family `harness-task` from the boot disk with guest OS features `UEFI_COMPATIBLE` (Shielded VM), `VIRTIO_SCSI_MULTIQUEUE` and `GVNIC`, and deletes the VM (also on failure). No SSH.

## What the image contains

What `provision.sh` bakes:

- `apt-get update && apt-get upgrade -y`, once, at build time. **No automatic or scheduled patching** (Tristan's decision for ENG-4): `unattended-upgrades` is purged, `apt-daily` and `apt-daily-upgrade` timers are disabled and masked, and `/etc/apt/apt.conf.d/99harness-no-auto-upgrades` sets the APT periodic options to 0. Patches arrive only by rebuilding the image.
- `git`, `curl`, `ca-certificates`, `xz-utils`.
- Node.js `22.23.5` from the official tarball, SHA-256 checked (`versions.env`), in `/opt/node-v22.23.5`, linked into `/usr/local/bin`.
- Claude Code `@anthropic-ai/claude-code@2.1.337` (npm global, `/usr/local/bin/claude`); the build fails if `claude --version` reports another version.
- `/etc/claude-code/managed-settings.json` (root, 0644; directory 0755) with `env`: `CLAUDE_CODE_ENABLE_TELEMETRY=0`, `DISABLE_TELEMETRY=1`, `DISABLE_ERROR_REPORTING=1`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, `DISABLE_AUTOUPDATER=1`, `DISABLE_UPDATES=1`. Managed settings cannot be overridden by user or project settings, so metrics logging and auto-update stay off. `CLAUDE_CODE_ENABLE_TELEMETRY=0` is the default and is set to be explicit.
- User `agent` (non-root, no sudo).
- `/opt/harness/bin` (root, 0755) containing only `kill_all` (root, 0755). Later tickets add their harness scripts there.
- The machine id is cleared so each VM gets its own.

## Task units (contract for later tickets)

Every task runs as `agent` in its own transient systemd service, so the service's cgroup holds every process the task starts, including background and double-forked ones:

```bash
systemd-run --unit=harness-task-<id> --uid=agent --gid=agent \
  --property=KillMode=control-group --working-directory=/home/agent \
  -- <command> [args...]
```

`<id>` is `[A-Za-z0-9_-]+` (for example the ticket id plus a run counter). The unit is `harness-task-<id>.service`. Do not start agent processes any other way (no `--user` units, no lingering, no SSH sessions as `agent`): `kill_all` only sees task units.

`/opt/harness/bin/kill_all [<id>...]` (root; no arguments means every `harness-task-*` unit): stops each unit and SIGTERMs every process in its cgroup, SIGKILLs whatever is left after 2 s (`cgroup.kill` plus per-process), then verifies the cgroup is empty. It prints per unit how many processes it found, whether they needed SIGKILL, and any survivors by PID, then a summary line. Exit 0 only if nothing remains, 1 if anything survived, 2 on a usage or environment error. There is no sudoers rule: `agent` cannot run it; the harness calls it as root.

## Rebuilds

No automatic or scheduled patching. `.github/workflows/harness-image.yml` runs `scripts/build-image.sh` on a push to `main` that changes the baked source (`provision.sh`, `startup.sh`, `versions.env`, `files/**`), `scripts/build-image.sh` or the workflow file (README, test and check-script edits don't trigger a rebuild), and on manual dispatch. It authenticates with Workload Identity Federation (no stored keys).

## Checks without GCP credentials

```bash
shellcheck -x images/harness-task/*.sh images/harness-task/scripts/*.sh images/harness-task/test/*.sh images/harness-task/files/opt/harness/bin/kill_all
images/harness-task/test/kill-all.test.sh        # also as root: sudo images/harness-task/test/kill-all.test.sh
```

`check-image.sh` runs `kill_all` for real (systemd, cgroup v2) on a VM booted from the image.
