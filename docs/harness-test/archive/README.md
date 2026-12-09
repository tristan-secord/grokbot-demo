# Archive: POC scripts (reference only)

Copies of the throwaway scripts used for the two Dec 7, 2026 VM POCs. They were never part of `infra/`, are not run by CI, and are kept only so the POC can be rebuilt. Not maintained. No secret values are in them; they read tokens from VM metadata or Secret Manager.

| Folder | What it was | Used by |
| --- | --- | --- |
| `vm-poc/` | `harness-test-vm`: Claude Code on one VM, driven over MCP-on-ssh. Boot script, run/status/kill scripts, a prepared (never applied) egress-deny firewall. | `../README.md`, "Recreate" |
| `cma-worker-poc/` | `cma-worker-vm`: self-hosted Managed Agents sandbox worker (Docker, per-session containers, poller service). | `../README.md`, "Recreate" |
