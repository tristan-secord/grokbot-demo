# Folio

A small personal-investment sandbox. It turns a book of trades into positions, average-cost profit and loss, allocation, and a daily markdown digest. Prices and news come from fixtures, so the app runs with no API keys.

This is the foundation for a later app that watches positions, history, and headlines, then suggests what to review, trim, or add to. The rules and the accounting below are deterministic. A language-model summary can be plugged in later without changing those figures.

## Quick start

Requires Node.js 20 or newer.

```bash
npm install
npm test
npm start
npm run serve
```

`npm start` prints the sample digest as of 2026-12-01. The summary should report a portfolio value of $63,180.00 and three signals: take profit in AAPL, review MSFT, and concentration in VTI. `npm test` runs the unit tests, the invariant checks, and the service-boundary check. `npm run typecheck` runs the TypeScript compiler. `npm run serve` starts a local API on port 3000 (`PORT` overrides it) with `GET /health` and `GET /positions`.

## Commands

```bash
npm start                         # daily digest
npm start -- positions            # open positions by account
npm start -- pnl                  # realized and unrealized P&L by symbol
npm start -- pnl --as-of 2026-08-01
npm start -- help
npm run serve                     # GET /health and GET /positions
```

`--as-of` values the sample book on that calendar date. Trades after the date are ignored. Each price is the latest fixture close on or before the date. The default date is `2026-12-01`, so a local run does not change from one day to the next.

Service entry points are `services/portfolio/index.ts` and `services/market-data/index.ts`. `buildSnapshot` and `buildDailyDigest` in `apps/cli/service.ts` take a book plus a `PriceProvider` and a `NewsProvider`. Import another service only through its `index.ts`. `test/boundaries.test.ts` fails the build on a deep import.

## Cost basis

The book uses **average cost**, tracked separately for each account and symbol.

- A buy increases quantity and adds `quantity * price + fee` to cost basis. Average cost is `cost basis / quantity`.
- A sell that exceeds the shares held in that account is rejected. Shares in another account are not available to it.
- A partial sell leaves the average cost of the remaining shares unchanged. Remaining cost is `cost basis * remaining quantity / previous quantity`. The removed cost is the complement, so removed cost plus remaining cost equals the previous cost. Proceeds are `quantity * price - fee`. Realized P&L increases by `proceeds - cost removed`.
- Selling the full remaining quantity removes the entire remaining cost basis, including any fraction a division would leave behind. A later buy starts a new basis. Realized P&L already booked stays on the position.
- Unrealized P&L is `quantity * market price - remaining cost basis`. A flat position has zero unrealized P&L.
- Portfolio value is the market value of open positions. It does not include cash. Allocation is that position's market value divided by portfolio value.
- Symbol rows in the digest blend every account. Blended average cost is the sum of remaining cost bases divided by the sum of quantities.

For each account and symbol this identity holds:

```text
realized P&L + unrealized P&L = market value + sell proceeds - buy cost
```

Buy cost includes buy fees. Sell proceeds are net of sell fees. Division is carried at 40 significant digits. The examples above match exactly. Across a long chain of partial sales the residual stays far below a cent, and the digest still rounds half-up to cents.

Same-day trades run in ascending trade id order. `executedAt` is a `YYYY-MM-DD` calendar date.

Worked example (also asserted in `test/averageCost.test.ts`):

1. Buy 10 @ $100 with a $5 fee. Quantity 10, cost basis $1,005.00, average cost $100.50.
2. Buy 10 @ $120 with no fee. Quantity 20, cost basis $2,205.00, average cost $110.25.
3. Sell 5 @ $130 with a $2 fee. Cost removed $551.25. Proceeds $648.00. Realized P&L $96.75. Quantity 15, cost basis $1,653.75, average cost still $110.25.
4. At a $130 mark, market value is $1,950.00 and unrealized P&L is $296.25. Realized plus unrealized is $393.00, which equals market value plus proceeds minus the $2,205.00 spent on buys.

Money and share counts are decimal strings, computed with `decimal.js`. Display rounding to cents is half-up and happens only when formatting. Signal thresholds are compared on the unrounded figures.

## Signals and the digest

`generateSignals` looks at blended open positions.

| Rule | Default | Meaning |
| --- | --- | --- |
| Take profit | +20% | Unrealized return at or above 20% of remaining cost basis |
| Review loss | -15% | Unrealized return at or below -15% of remaining cost basis |
| Concentration | 40% | Symbol market value at or above 40% of portfolio value |

Pass a `ThresholdInput` to `buildDailyDigest` or `resolveThresholds` to change them. On the sample book as of 2026-12-01 the signals are: take profit in AAPL (+30%), review MSFT (-20%), and concentration in VTI (about 43.5%).

The digest is markdown. `TemplateSummarizer` writes the Summary paragraph. Every other section (signals, the position table, realized P&L, headlines, and the notes) is rendered from the snapshot. To add a model later, implement `DigestSummarizer` and pass it to `buildDigest` or `buildDailyDigest`. The model receives a `DigestContext` of figures that are already computed. It does not choose which signals fire.

Headlines come from the news provider for symbols still held, from 30 days before the valuation date through that date.

## Architecture

```text
accounts + trades -----> average-cost engine -----> positions and P&L
quotes (PriceProvider) -------------------------^
                                                     |
                                                     v
news (NewsProvider) -----> signal rules ---------> digest
                                                     |
                                                     v
                                              DigestSummarizer
                                         (template now, model later)
```

| Path | Owner | Role |
| --- | --- | --- |
| `services/portfolio/` | Portfolio EM | Trades, average cost, positions, and the read-only cost-basis API |
| `services/market-data/` | Market Data EM | Fixture prices, headlines, and `dailyCloseChange` |
| `services/alerts/` | Alerts EM | Empty Position Alerts stub |
| `apps/cli/signals/rules.ts` |  | Threshold rules |
| `apps/cli/signals/digest.ts` |  | Markdown digest |
| `apps/cli/signals/summarizer.ts` |  | Summary seam |
| `apps/cli/service.ts` |  | Wires a book to providers, signals, and the digest |
| `apps/cli/cli.ts` |  | `digest`, `positions`, and `pnl` |
| `apps/api/server.ts` |  | `GET /health` and `GET /positions` |

A live price or news feed is a new class that implements the provider interface. Pass it to `buildSnapshot` or `buildDailyDigest`. Keep fixture data free of secrets.

## Sample book

Two USD accounts, Brokerage and IRA.

| Symbol | Account | What the sample is for |
| --- | --- | --- |
| VTI | IRA | Large weight. Bought 2026-01-15 at $250. Mark $275 on 2026-12-01. |
| MSFT | Brokerage | Loser. 20 shares at $450, mark $360. |
| AAPL | Brokerage | Winner. 50 shares at $180 and 50 at $200, mark $247. Average cost $190. |
| NVDA | Brokerage | Trim. Bought 10 at $100 on 2026-04-01, sold 4 at $150 on 2026-09-03. Mark $110. |
| JNJ | IRA | Quiet. 20 shares at $150, mark $156. |

Fees in the sample are zero so the round numbers stay readable. Fee handling is covered in the tests. Trades are in `services/portfolio/demoBook.ts`. Closes and headlines are in `services/market-data/fixture/data.ts`.

December totals: market value $63,180.00, remaining cost $56,600.00, realized P&L $200.00, unrealized P&L $6,580.00.

## Tests

```bash
npm test
npx vitest run test/averageCost.test.ts
```

`test/averageCost.test.ts` covers the worked example, fees, full exits, reopening a flat position, same-day ordering, fractional shares, and rejected oversells.

`test/invariants.test.ts` builds 40 seeded books and checks, for each one:

- Quantity equals shares bought minus shares sold, per account and symbol.
- Realized plus unrealized P&L equals market value plus sell proceeds minus buy cost.
- A partial sale does not move average cost. A full sale zeroes quantity, cost basis, and unrealized P&L.
- Input order does not change the result.
- Selling more than the shares held is rejected, and a failed call leaves a later successful valuation unchanged.

`test/signals.test.ts` checks the threshold boundaries, including exact 20%, 15%, and 40% cases. `test/demoBook.test.ts` locks the sample book's hand-computed totals on 2026-08-01, 2026-09-03, and 2026-12-01.

GitHub Actions (`.github/workflows/ci.yml`) runs `npm run typecheck` and `npm test` on pull requests and on pushes to `main`.

## Layout

```text
services/portfolio/     trades, positions, average-cost P&L (Portfolio EM)
services/market-data/   fixture prices and headlines (Market Data EM)
services/alerts/        Position Alerts stub (Alerts EM)
apps/cli/               digest, positions, and pnl commands
apps/api/               GET /health and GET /positions
test/                   unit tests, invariant checks, and the boundary check
```

Each service README names its owner and its public exports. A service may import another service only from that service's `index.ts`. Apps follow the same rule. The ledger in `services/portfolio/averageCost.ts` is internal.

## Grok Bot

Bot definitions and skills live in `grokbot/bots/` and `grokbot/skills/`. That repo copy is the source of truth. A sync routine overwrites live bot descriptions and skills from it on every merge to `main`, and a nightly drift check restores the repo version. Current projects live in `grokbot/projects.md` and `grokbot/plans/`. Coding agents follow `AGENTS.md`. The pull request template is `.github/pull_request_template.md`.

## Outside this version

Cash balances, deposits, dividends, splits, multiple currencies, tax lots other than average cost, broker imports, notifications, and live market data are not implemented. Portfolio value is mark-to-market value of open equity positions only.
