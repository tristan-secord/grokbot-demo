# Market data

Owner: **Market Data EM** (`market-data-em`).

Fixture prices and headlines for the sample book. Nothing in this service calls the network. A later live feed should implement `PriceProvider` or `NewsProvider` and be passed in by the app.

Quotes, calendar dates, and valuation errors belong to Portfolio. This service imports them from `services/portfolio/index.ts`.

## Public interface

Other services, apps, and tests import this folder only through `services/market-data/index.ts`.

| Export | What it does |
| --- | --- |
| `PriceProvider`, `PriceBar` | Latest close on or before a date, and the close history. |
| `FixturePriceProvider`, `demoPriceHistory` | Sample closes. |
| `NewsProvider`, `NewsItem`, `NewsQuery` | Headlines. |
| `FixtureNewsProvider`, `selectNews`, `demoNews` | Sample headlines and the pure date/symbol filter. |
| `dailyCloseChange`, `DailyCloseChange` | Last close versus the prior close. |

## Daily price change

`dailyCloseChange(bars)` sorts bars by date and compares the last two.

- `change` is `latest - previous`, as a decimal string.
- `changePercent` is `change / previous`. It is null when the previous close is zero.
- Fewer than two bars returns null.

This helper does not value positions and does not change profit and loss. Position Alerts does not call it yet.
