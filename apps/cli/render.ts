import type { PortfolioSnapshot } from "../../services/portfolio/index.js";
import { formatMoney, formatPercent, formatQuantity, priceAgeDays } from "./format.js";

function formatPriceAge(asOf: string, priceAsOf: string | null): string {
  const age = priceAgeDays(asOf, priceAsOf);
  return age === null ? "—" : `${age}d`;
}

export function renderPositions(snapshot: PortfolioSnapshot): string {
  const open = snapshot.positions.filter((position) => position.quantity.gt(0));
  const lines = [
    `Open positions as of ${snapshot.asOf} (${snapshot.currency})`,
    "",
  ];
  if (open.length === 0) {
    lines.push("No open positions.", "");
  } else {
    lines.push(
      renderTable(
        ["Account", "Symbol", "Qty", "Avg cost", "Price", "Price age", "Market value", "Alloc", "Unrealized"],
        open.map((position) => [
          position.accountName,
          position.symbol,
          formatQuantity(position.quantity),
          formatMoney(position.averageCost),
          position.marketPrice ? formatMoney(position.marketPrice) : "—",
          formatPriceAge(snapshot.asOf, position.priceAsOf),
          formatMoney(position.marketValue),
          position.allocation ? formatPercent(position.allocation) : "—",
          formatMoney(position.unrealizedPnl, { signed: true }),
        ]),
        ["left", "left", "right", "right", "right", "right", "right", "right", "right"],
      ),
      "",
    );
  }
  lines.push(
    `Portfolio value   ${formatMoney(snapshot.totals.marketValue)}`,
    `Unrealized P&L    ${formatMoney(snapshot.totals.unrealizedPnl, { signed: true })}`,
    `Realized P&L      ${formatMoney(snapshot.totals.realizedPnl, { signed: true })}`,
    `Total P&L         ${formatMoney(snapshot.totals.totalPnl, { signed: true })}`,
    "",
  );
  return lines.join("\n");
}

export function renderPnl(snapshot: PortfolioSnapshot): string {
  const lines = [
    `P&L by symbol as of ${snapshot.asOf} (${snapshot.currency})`,
    "Blended across accounts. Average cost.",
    "",
  ];
  if (snapshot.bySymbol.length === 0) {
    lines.push("No trades on or before this date.", "");
  } else {
    lines.push(
      renderTable(
        ["Symbol", "Qty", "Cost basis", "Market value", "Realized", "Unrealized", "Total P&L"],
        snapshot.bySymbol.map((position) => [
          position.symbol,
          formatQuantity(position.quantity),
          formatMoney(position.costBasis),
          formatMoney(position.marketValue),
          formatMoney(position.realizedPnl, { signed: true }),
          formatMoney(position.unrealizedPnl, { signed: true }),
          formatMoney(position.realizedPnl.plus(position.unrealizedPnl), { signed: true }),
        ]),
        ["left", "right", "right", "right", "right", "right", "right"],
      ),
      "",
    );
  }
  lines.push(
    `Portfolio value   ${formatMoney(snapshot.totals.marketValue)}`,
    `Realized P&L      ${formatMoney(snapshot.totals.realizedPnl, { signed: true })}`,
    `Unrealized P&L    ${formatMoney(snapshot.totals.unrealizedPnl, { signed: true })}`,
    `Total P&L         ${formatMoney(snapshot.totals.totalPnl, { signed: true })}`,
    "",
  );
  return lines.join("\n");
}

export function renderTable(
  headers: string[],
  rows: string[][],
  align: Array<"left" | "right">,
): string {
  const widths = headers.map((header, index) => {
    let width = header.length;
    for (const row of rows) {
      width = Math.max(width, row[index]?.length ?? 0);
    }
    return width;
  });
  const formatRow = (cells: string[]): string =>
    cells
      .map((cell, index) => {
        const width = widths[index] ?? 0;
        return align[index] === "right" ? cell.padStart(width) : cell.padEnd(width);
      })
      .join("  ");
  return [
    formatRow(headers),
    formatRow(widths.map((width) => "-".repeat(width))),
    ...rows.map((row) => formatRow(row)),
  ].join("\n");
}
