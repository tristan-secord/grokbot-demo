# Code structure

This is the layout of the repo as it is. `review-structure` checks a diff against it. A new kind of file follows the nearest existing pattern.

## Tree

```text
services/portfolio/       trades, positions, average-cost P&L
services/market-data/     fixture prices, headlines, dailyCloseChange
services/alerts/          stub. ALERTS_STATUS only
apps/cli/                 digest, positions, and pnl
apps/cli/signals/         threshold rules, digest markdown, summary seam
apps/api/                 GET /health and GET /positions
test/                     vitest tests and shared test helpers
grokbot/                  bot descriptions, skills, plans, projects
docs/                     this file
```

There is no `src/`, `lib/`, or shared package. Product code is `services/` and `apps/`.

## Services and `index.ts`

Each service is a directory under `services/<name>/`. The public entry is `services/<name>/index.ts`. Another service, an app, or a test imports that file and nothing deeper. `test/boundaries.test.ts` fails the build on a deeper import. A file inside a service may import its siblings.

A service README names the owner bot and the public exports. A new service needs both.

| Service | Public entry | What stays inside |
| --- | --- | --- |
| `portfolio` | `services/portfolio/index.ts` | `averageCost.ts` (`applyTrade` is not exported). `sumDecimal` stays in `decimal.ts` and is not on the index. Callers use `api.ts` only through the index. |
| `market-data` | `services/market-data/index.ts` | `fixture/` is reached through the index. Outside code does not import `fixture/` itself. |
| `alerts` | `services/alerts/index.ts` | The index exports `ALERTS_STATUS` and nothing else. No behavior until a ticket cites an approved plan. |

Dependency direction today:

- `market-data` imports portfolio through `services/portfolio/index.ts` (`Quote`, `D`, dates, validation and price errors).
- `portfolio` does not import `market-data` or `alerts`. It takes quotes in. It does not fetch them.
- `alerts` imports nothing.
- Apps may import the index files and may compose portfolio with market-data. They do not import a service internal (`averageCost.ts`, `fixture/`, `api.ts`, `types.ts`, and the rest).

`portfolio` modules:

| File | Role |
| --- | --- |
| `index.ts` | Public barrel. |
| `api.ts` | Read-only re-export of `computePortfolio`, `openSymbols`, and the public types. |
| `portfolio.ts` | `computePortfolio`, `openSymbols`, and `ComputePortfolioInput`. |
| `types.ts` | `TradeSide`, `Account`, `Trade`, `Quote`, `Position`, `SymbolPosition`, `PortfolioTotals`, `PortfolioSnapshot`. |
| `averageCost.ts` | Ledger. Internal. |
| `decimal.ts` | `D`, `Decimal`, `sumDecimal`. `decimal.js`, precision 40, half-up. |
| `dates.ts` | `assertISODate`, `shiftISODate`. `YYYY-MM-DD`. |
| `errors.ts` | `PortfolioError`, `ValidationError`, `InsufficientSharesError`, `NoPriceError`. |
| `demoBook.ts` | Sample accounts and trades. No prices. |

`market-data` modules:

| File | Role |
| --- | --- |
| `index.ts` | Public barrel. |
| `types.ts` | `PriceProvider`, `PriceBar`, `NewsProvider`, `NewsItem`, `NewsQuery`. |
| `priceChange.ts` | `dailyCloseChange`. |
| `fixture/data.ts` | Sample closes and headlines. |
| `fixture/priceProvider.ts` | `FixturePriceProvider`. |
| `fixture/newsProvider.ts` | `FixtureNewsProvider`, `selectNews`. |

## Apps

`apps/cli/` is the command line. `cli.ts` is the entry (`npm start`). `service.ts` wires a book to a `PriceProvider` and a `NewsProvider` (`buildSnapshot`, `buildDailyDigest`). `demo.ts` loads the sample book. `format.ts` is the only display rounding. `render.ts` prints positions and P&L. Signal rules, digest markdown, and the summary seam live in `apps/cli/signals/`, not in a service.

`apps/api/server.ts` is the HTTP entry (`npm run serve`). It serializes decimals as strings and does not re-round.

Apps have no `index.ts`. Their entry points are the files the npm scripts run.

## Tests

Tests live in `test/`, one file named `test/<topic>.test.ts`. Vitest picks up `test/**/*.test.ts`. They are not colocated next to the source.

`test/helpers.ts` holds the shared builders (`account`, `trade`, `quote`, `expectDec`). A helper used by one test file can stay in that file. A helper used by several tests goes in `test/helpers.ts`.

A test imports a service only through `services/<name>/index.ts`.

## Types

Types sit with the owner. Portfolio types are `services/portfolio/types.ts`, re-exported from the index via `api.ts`. Market-data types are `services/market-data/types.ts`, re-exported from that index. CLI signal types are `apps/cli/signals/types.ts`. A type used only inside one module stays in that module (`DailyCloseChange` in `priceChange.ts`, `BookInput` in `service.ts`).

Public types are re-exported from the service `index.ts`. Callers do not import `types.ts`.

## Shared helpers

There is no shared utilities package.

- Money and share counts use `D` and `Decimal` from `services/portfolio/decimal.ts`, re-exported on the portfolio index. Market-data and the apps import them from that index. They are not JavaScript numbers.
- Calendar dates use `assertISODate` and `shiftISODate` from portfolio, also through the index.
- Display rounding to cents is `apps/cli/format.ts` only.
- Test-only builders are `test/helpers.ts`.

A new helper goes in the service that owns the rule, or in `test/helpers.ts` when only tests use it.

## Naming

- Service directories are one word or kebab-case: `portfolio`, `market-data`, `alerts`.
- Files are `camelCase.ts`: `averageCost.ts`, `priceChange.ts`, `demoBook.ts`.
- Types, interfaces, and classes are PascalCase. Functions are camelCase.
- A few constants are `UPPER_SNAKE`: `DEMO_AS_OF`, `ALERTS_STATUS`, `DEFAULT_NEWS_WINDOW_DAYS`, `DEFAULT_THRESHOLD_INPUT`.
- Tests are `<topic>.test.ts` under `test/`.
- The package is ESM (`"type": "module"`) with NodeNext resolution. Relative imports use a `.js` suffix. Type-only imports use `import type`.

## What this doc does not change

Money rules, the sample-book totals, and the product scope are in the root `README.md`. This file is only where the code lives.
