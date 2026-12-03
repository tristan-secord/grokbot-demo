# Alerts

Owner: **Alerts EM** (`alerts-em`).

Status: **not implemented**. `services/alerts/index.ts` exports `ALERTS_STATUS = "planned"` and nothing else.

## Planned service: Position Alerts

Watch open positions and flag a held symbol when its latest close moved more than a configured percent from the prior close.

The shape below is a sketch, not a contract:

- Read positions from Portfolio through `services/portfolio/index.ts` (`openSymbols`, `computePortfolio`).
- Read closes from Market Data through `services/market-data/index.ts` (`PriceProvider.getHistory`, `dailyCloseChange`).
- Compare the absolute daily move with a threshold a human sets. Do not invent the percent, which symbols qualify, or whether the alert recommends an order.
- Return alert records a caller can show. Do not send messages, place orders, or size a trade.

The digest rules that already ship (take profit at +20%, review a loss at −15%, concentration at 40%) stay in `apps/cli`. They are not this service.

Do not add implementation here until a human approves a plan. The planning steps are `grokbot/skills/feature-planning.md`. Which EM leads a project is recorded in `grokbot/projects.md`, not in a bot file.
