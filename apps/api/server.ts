import { createServer, type IncomingMessage, type Server, type ServerResponse } from "node:http";
import { loadDemoSnapshot } from "../cli/demo.js";
import {
  daysBetweenISODates,
  PortfolioError,
  type Decimal,
  type PortfolioSnapshot,
  type Position,
  type SymbolPosition,
} from "../../services/portfolio/index.js";

function decimal(value: Decimal | null): string | null {
  return value === null ? null : value.toString();
}

function positionJson(position: Position | SymbolPosition, snapshotAsOf: string) {
  return {
    ...("accountId" in position ? { accountId: position.accountId, accountName: position.accountName } : { accountIds: position.accountIds }),
    symbol: position.symbol,
    quantity: decimal(position.quantity),
    averageCost: decimal(position.averageCost),
    costBasis: decimal(position.costBasis),
    realizedPnl: decimal(position.realizedPnl),
    marketPrice: decimal(position.marketPrice),
    priceAsOf: position.priceAsOf,
    priceAgeDays: position.priceAsOf === null ? null : daysBetweenISODates(position.priceAsOf, snapshotAsOf),
    marketValue: decimal(position.marketValue),
    unrealizedPnl: decimal(position.unrealizedPnl),
    unrealizedReturn: decimal(position.unrealizedReturn),
    allocation: decimal(position.allocation),
  };
}

/** JSON view of a snapshot. Decimal fields are strings. Figures are not re-rounded. */
export function snapshotJson(snapshot: PortfolioSnapshot) {
  return {
    asOf: snapshot.asOf,
    currency: snapshot.currency,
    totals: {
      marketValue: decimal(snapshot.totals.marketValue),
      costBasis: decimal(snapshot.totals.costBasis),
      realizedPnl: decimal(snapshot.totals.realizedPnl),
      unrealizedPnl: decimal(snapshot.totals.unrealizedPnl),
      totalPnl: decimal(snapshot.totals.totalPnl),
    },
    positions: snapshot.positions.map((position) => positionJson(position, snapshot.asOf)),
    bySymbol: snapshot.bySymbol.map((position) => positionJson(position, snapshot.asOf)),
  };
}

function sendJson(response: ServerResponse, status: number, body: unknown): void {
  const payload = JSON.stringify(body);
  response.writeHead(status, {
    "content-type": "application/json; charset=utf-8",
    "content-length": Buffer.byteLength(payload),
  });
  response.end(payload);
}

export async function handleRequest(request: IncomingMessage, response: ServerResponse): Promise<void> {
  const url = new URL(request.url ?? "/", "http://127.0.0.1");
  if (request.method !== "GET") {
    sendJson(response, 405, { error: "Method not allowed" });
    return;
  }
  if (url.pathname === "/health") {
    sendJson(response, 200, { ok: true });
    return;
  }
  if (url.pathname === "/positions") {
    const asOf = url.searchParams.get("asOf") ?? undefined;
    try {
      const snapshot = await loadDemoSnapshot(asOf);
      sendJson(response, 200, snapshotJson(snapshot));
    } catch (error) {
      if (error instanceof PortfolioError) {
        sendJson(response, 400, { error: error.message });
        return;
      }
      throw error;
    }
    return;
  }
  sendJson(response, 404, { error: "Not found" });
}

export function createApiServer(): Server {
  return createServer((request, response) => {
    handleRequest(request, response).catch((error: unknown) => {
      const message = error instanceof Error ? error.message : String(error);
      if (!response.headersSent) {
        sendJson(response, 500, { error: message });
        return;
      }
      response.end();
    });
  });
}

const invokedDirectly =
  process.argv[1]?.endsWith("/apps/api/server.ts") || process.argv[1]?.endsWith("/apps/api/server.js");

if (invokedDirectly) {
  const port = Number(process.env.PORT ?? 3000);
  const server = createApiServer();
  server.listen(port, "127.0.0.1", () => {
    process.stdout.write(`Folio API listening on http://127.0.0.1:${port}\n`);
  });
}
