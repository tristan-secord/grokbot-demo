import type { Server } from "node:http";
import { describe, expect, it } from "vitest";
import { createApiServer } from "../apps/api/server.js";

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

interface AgeRow {
  symbol: string;
  priceAsOf: string | null;
  priceAgeDays: number | null;
  quantity: string;
}

async function getPositions(asOf?: string): Promise<{ positions: AgeRow[]; bySymbol: AgeRow[] }> {
  const server = createApiServer();
  const port = await listen(server);
  try {
    const query = asOf ? `?asOf=${asOf}` : "";
    const response = await fetch(`http://127.0.0.1:${port}/positions${query}`);
    expect(response.status).toBe(200);
    return (await response.json()) as { positions: AgeRow[]; bySymbol: AgeRow[] };
  } finally {
    await close(server);
  }
}

describe("HTTP API", () => {
  it("reports priceAgeDays 0 for open positions on the default date", async () => {
    const body = await getPositions();
    for (const rows of [body.positions, body.bySymbol]) {
      const open = rows.filter((row) => row.quantity !== "0");
      expect(open.length).toBeGreaterThan(0);
      for (const row of open) {
        expect(row.priceAgeDays).toBe(0);
        expect(typeof row.priceAgeDays).toBe("number");
      }
    }
  });

  it("reports priceAgeDays from priceAsOf to the snapshot date", async () => {
    const body = await getPositions("2026-11-29");
    const expected: Record<string, number> = { NVDA: 87, AAPL: 89, MSFT: 89, VTI: 89, JNJ: 89 };
    for (const rows of [body.positions, body.bySymbol]) {
      const open = rows.filter((row) => row.quantity !== "0");
      expect(open.map((row) => row.symbol).sort()).toEqual(Object.keys(expected).sort());
      for (const row of open) {
        expect(row.priceAgeDays).toBe(expected[row.symbol]);
      }
    }
  });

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
});
