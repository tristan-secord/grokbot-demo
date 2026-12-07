# Harness test sandbox

The `harness-test` branch is a sandbox copy of the Folio app, used to compare coding-agent setups on the same tickets. It holds only sample data. Do not add real credentials or customer data.

## Setup

Requires Node.js 20 or newer (`.nvmrc` pins 22).

```bash
npm ci
```

## Checks

```bash
npm run typecheck   # TypeScript compiler, no emit
npm test            # vitest: unit tests, invariants, service-boundary check
```

Baseline on `harness-test`: typecheck passes. One test fails; it is tracked by an open ticket.

## Running the app

```bash
npm start                              # daily digest as of 2026-12-01
npm start -- positions                 # open positions by account
npm start -- positions --as-of 2026-11-29
npm start -- pnl
npm run serve                          # GET /health, GET /positions (PORT, default 3000)
```

## Rules for agents

Follow `AGENTS.md`. Work on your own branch, open a pull request against `harness-test` (never `main`), link the Linear ticket, and do not merge. `harness-test` is protected.
