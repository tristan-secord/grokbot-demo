# Portfolio

Trades, positions, and average-cost profit and loss. Callers pass a book and quotes in. The service returns a snapshot. It does not fetch prices, send alerts, or store trades.

Money rules live in the root README. Do not change the arithmetic without a human decision.

## Public interface

Other services, apps, and tests import this folder only through `services/portfolio/index.ts`.

The read-only cost-basis and positions API is `services/portfolio/api.ts`, re-exported from the index:

| Export | What it does |
| --- | --- |
| `computePortfolio` | Values the book on `asOf`. Average cost per account and symbol, then a blended symbol rollup. |
| `openSymbols` | Symbols with a positive quantity on `asOf`. |
| `ComputePortfolioInput`, `Account`, `Trade`, `Quote`, `Position`, `SymbolPosition`, `PortfolioSnapshot`, `PortfolioTotals`, `TradeSide` | Input and result types. |

Also exported from the index, still read-only:

| Export | What it does |
| --- | --- |
| `loadDemoBook`, `DEMO_AS_OF`, `demoAccounts`, `demoTrades` | Sample accounts and trades. Prices are not included. |
| `D`, `Decimal` | Decimal values. Money is not a JavaScript number. |
| `assertISODate`, `shiftISODate`, `priceAgeDays` | `YYYY-MM-DD` dates. `priceAgeDays` is the whole calendar days from a price date to the valuation date, or null when there is no price date. |
| `PortfolioError`, `ValidationError`, `InsufficientSharesError`, `NoPriceError` | Failures from validation and valuation. |

`applyTrade` stays inside this service. It is not a write API and it is not exported.
