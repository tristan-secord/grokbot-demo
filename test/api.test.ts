import type { Server } from "node:http";
import { describe, expect, it } from "vitest";
import { createApiServer, snapshotJson } from "../apps/api/server.js";
import { D, type PortfolioSnapshot, type Position, type SymbolPosition } from "../services/portfolio/index.js";

function listen(server: Server): Promise<number> {
  return new Promise((resolve) => {
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      resolve(typeof address === "object" && address !== null ? address.port : 0);
    });
  });
}

function close(server: Server): Promise<void> {
  return new Promise((resolve, reject) => {
    server.close((error) => (error ? reject(error) : resolve()));
  });
}

describe("HTTP API", () => {
  it("serves health and the sample positions", async () => {
    const server = createApiServer();
    const port = await listen(server);
    try {
      const health = await fetch(`http://127.0.0.1:${port}/health`);
      expect(health.status).toBe(200);
      expect(await health.json()).toEqual({ ok: true });

      const positions = await fetch(`http://127.0.0.1:${port}/positions`);
      expect(positions.status).toBe(200);
      const body = (await positions.json()) as {
        asOf: string;
        totals: { marketValue: string; costBasis: string; realizedPnl: string; unrealizedPnl: string };
      };
      expect(body.asOf).toBe("2026-12-01");
      expect(body.totals.marketValue).toBe("63180");
      expect(body.totals.costBasis).toBe("56600");
      expect(body.totals.realizedPnl).toBe("200");
      expect(body.totals.unrealizedPnl).toBe("6580");

      const missing = await fetch(`http://127.0.0.1:${port}/digest`);
      expect(missing.status).toBe(404);
    } finally {
      await close(server);
    }
  });

  it("reports a price age of 0 days on the default valuation date", async () => {
    const body = await getPositions("/positions");
    expect(body.asOf).toBe("2026-12-01");
    const openPositions = body.positions.filter((row) => D(row.quantity).gt(0));
    const openSymbols = body.bySymbol.filter((row) => D(row.quantity).gt(0));
    expect(openPositions.length).toBeGreaterThan(0);
    expect(openSymbols.length).toBeGreaterThan(0);
    for (const row of [...openPositions, ...openSymbols]) {
      expect(row.priceAgeDays).toBe(0);
      expect(row.priceAsOf).toBe("2026-12-01");
    }
  });

  it("reports stale price ages for 29 November 2026", async () => {
    const body = await getPositions("/positions?asOf=2026-11-29");
    expect(body.asOf).toBe("2026-11-29");
    const expected: Record<string, number> = {
      AAPL: 89,
      MSFT: 89,
      NVDA: 87,
      VTI: 89,
      JNJ: 89,
    };
    expectAges(body.positions, expected);
    expectAges(body.bySymbol, expected);
  });

  it("sets priceAgeDays to null when the row has no price date", () => {
    const asOf = "2026-11-29";
    const body = snapshotJson(snapshotWithUnpricedRow(asOf));
    expect(body.positions[0]?.priceAsOf).toBeNull();
    expect(body.positions[0]?.priceAgeDays).toBeNull();
    expect(body.positions[0]?.marketPrice).toBeNull();
    expect(body.bySymbol[0]?.priceAsOf).toBeNull();
    expect(body.bySymbol[0]?.priceAgeDays).toBeNull();
    expect(body.positions[1]?.priceAgeDays).toBe(87);
    expect(body.bySymbol[1]?.priceAgeDays).toBe(89);
    expect(body.positions[1]?.marketPrice).toBe("150");
  });
});

interface PositionRow {
  symbol: string;
  quantity: string;
  marketPrice: string | null;
  priceAsOf: string | null;
  priceAgeDays: number | null;
}

interface PositionsResponse {
  asOf: string;
  positions: PositionRow[];
  bySymbol: PositionRow[];
}

async function getPositions(path: string): Promise<PositionsResponse> {
  const server = createApiServer();
  const port = await listen(server);
  try {
    const response = await fetch(`http://127.0.0.1:${port}${path}`);
    expect(response.status).toBe(200);
    return (await response.json()) as PositionsResponse;
  } finally {
    await close(server);
  }
}

function expectAges(rows: readonly PositionRow[], expected: Record<string, number>): void {
  expect(rows.map((row) => row.symbol).sort()).toEqual(Object.keys(expected).sort());
  for (const row of rows) {
    expect(typeof row.priceAgeDays).toBe("number");
    expect(row.priceAgeDays).toBe(expected[row.symbol]);
  }
}

function snapshotWithUnpricedRow(asOf: string): PortfolioSnapshot {
  const zero = D(0);
  const unpriced: Position = {
    accountId: "brokerage",
    accountName: "Brokerage",
    symbol: "GONE",
    quantity: zero,
    averageCost: zero,
    costBasis: zero,
    realizedPnl: zero,
    marketPrice: null,
    priceAsOf: null,
    marketValue: zero,
    unrealizedPnl: zero,
    unrealizedReturn: null,
    allocation: null,
  };
  const priced: Position = {
    ...unpriced,
    symbol: "NVDA",
    quantity: D(6),
    marketPrice: D(150),
    priceAsOf: "2026-09-03",
    marketValue: D(900),
  };
  const unpricedSymbol: SymbolPosition = {
    symbol: "GONE",
    accountIds: ["brokerage"],
    quantity: zero,
    averageCost: zero,
    costBasis: zero,
    realizedPnl: zero,
    marketPrice: null,
    priceAsOf: null,
    marketValue: zero,
    unrealizedPnl: zero,
    unrealizedReturn: null,
    allocation: null,
  };
  const pricedSymbol: SymbolPosition = {
    ...unpricedSymbol,
    symbol: "AAPL",
    quantity: D(100),
    marketPrice: D(220),
    priceAsOf: "2026-09-01",
    marketValue: D(22000),
  };
  return {
    asOf,
    currency: "USD",
    positions: [unpriced, priced],
    bySymbol: [unpricedSymbol, pricedSymbol],
    totals: {
      marketValue: zero,
      costBasis: zero,
      realizedPnl: zero,
      unrealizedPnl: zero,
      totalPnl: zero,
    },
  };
}
