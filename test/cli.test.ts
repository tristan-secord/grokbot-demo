import { execFile } from "node:child_process";
import path from "node:path";
import { promisify } from "node:util";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { parseCliArgs, run } from "../apps/cli/cli.js";
import { renderPositions } from "../apps/cli/render.js";
import { D, type PortfolioSnapshot, type Position } from "../services/portfolio/index.js";

const execFileAsync = promisify(execFile);
const root = fileURLToPath(new URL("..", import.meta.url));

describe("CLI", () => {
  it("parses the command and the valuation date", () => {
    expect(parseCliArgs([])).toEqual({ ok: true, command: "digest" });
    expect(parseCliArgs(["positions", "--as-of", "2026-08-01"])).toEqual({
      ok: true,
      command: "positions",
      asOf: "2026-08-01",
    });
    expect(parseCliArgs(["--as-of", "2026-09-03", "pnl"])).toEqual({
      ok: true,
      command: "pnl",
      asOf: "2026-09-03",
    });
    expect(parseCliArgs(["nope"]).ok).toBe(false);
    expect(parseCliArgs(["--as-of"]).ok).toBe(false);
  });

  it("prints the sample digest, positions, and P&L", async () => {
    const digest = await run([]);
    expect(digest.exitCode).toBe(0);
    expect(digest.stdout).toContain("# Daily portfolio digest");
    expect(digest.stdout).toContain("$63,180.00");

    const positions = await run(["positions"]);
    expect(positions.exitCode).toBe(0);
    expect(positions.stdout).toContain("Open positions as of 2026-12-01");
    expect(positions.stdout).toContain("Brokerage");
    expect(positions.stdout).toContain("IRA");
    expect(positions.stdout).toContain("AAPL");
    expect(positions.stdout).toContain("+$6,780.00");

    const pnl = await run(["pnl", "--as-of", "2026-08-01"]);
    expect(pnl.exitCode).toBe(0);
    expect(pnl.stdout).toContain("P&L by symbol as of 2026-08-01");
    expect(pnl.stdout).toContain("$57,900.00");
    expect(pnl.stdout).toContain("NVDA");
  });

  it("returns a useful error for a bad date", async () => {
    const result = await run(["--as-of", "2026-02-31"]);
    expect(result.exitCode).toBe(1);
    expect(result.stderr).toMatch(/not a real calendar date/);
    expect(result.stdout).toBe("");
  });

  it("shows price age after the price column", async () => {
    const current = await run(["positions"]);
    expect(current.exitCode).toBe(0);
    const currentTable = parsePositionsTable(current.stdout);
    expect(currentTable.headers.indexOf("Price age")).toBe(currentTable.headers.indexOf("Price") + 1);
    expect(agesBySymbol(currentTable)).toEqual({
      AAPL: "0d",
      JNJ: "0d",
      MSFT: "0d",
      NVDA: "0d",
      VTI: "0d",
    });

    const stale = await run(["positions", "--as-of", "2026-11-29"]);
    expect(stale.exitCode).toBe(0);
    const staleTable = parsePositionsTable(stale.stdout);
    expect(staleTable.headers).toEqual([
      "Account",
      "Symbol",
      "Qty",
      "Avg cost",
      "Price",
      "Price age",
      "Market value",
      "Alloc",
      "Unrealized",
    ]);
    expect(agesBySymbol(staleTable)).toEqual({
      AAPL: "89d",
      JNJ: "89d",
      MSFT: "89d",
      NVDA: "87d",
      VTI: "89d",
    });
  });

  it("prints an em dash for price age when the position has no price", () => {
    const text = renderPositions(snapshotWithUnpricedOpenPosition());
    const table = parsePositionsTable(text);
    const ageIndex = table.headers.indexOf("Price age");
    expect(ageIndex).toBe(table.headers.indexOf("Price") + 1);
    expect(table.rows[0]?.[table.headers.indexOf("Price")]).toBe("—");
    expect(table.rows[0]?.[ageIndex]).toBe("—");
  });

  it("runs from the package entry", async () => {
    const binary = path.join(root, "node_modules", ".bin", "tsx");
    const { stdout } = await execFileAsync(binary, ["apps/cli/cli.ts", "positions"], { cwd: root });
    expect(stdout).toContain("Portfolio value   $63,180.00");
  });
});

function parsePositionsTable(stdout: string): { headers: string[]; rows: string[][] } {
  const lines = stdout.split("\n");
  const headerIndex = lines.findIndex((line) => line.includes("Account") && line.includes("Price age"));
  expect(headerIndex).toBeGreaterThanOrEqual(0);
  const headerLine = lines[headerIndex];
  expect(headerLine).toBeDefined();
  const headers = headerLine!.trim().split(/\s{2,}/);
  const rows: string[][] = [];
  for (const line of lines.slice(headerIndex + 2)) {
    if (line.trim() === "") break;
    rows.push(line.trim().split(/\s{2,}/));
  }
  return { headers, rows };
}

function agesBySymbol(table: { headers: string[]; rows: string[][] }): Record<string, string> {
  const symbolIndex = table.headers.indexOf("Symbol");
  const ageIndex = table.headers.indexOf("Price age");
  expect(symbolIndex).toBeGreaterThanOrEqual(0);
  expect(ageIndex).toBeGreaterThanOrEqual(0);
  return Object.fromEntries(
    table.rows.map((row) => [row[symbolIndex] ?? "", row[ageIndex] ?? ""]),
  );
}

function snapshotWithUnpricedOpenPosition(): PortfolioSnapshot {
  const zero = D(0);
  const position: Position = {
    accountId: "brokerage",
    accountName: "Brokerage",
    symbol: "ZZZ",
    quantity: D(1),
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
  return {
    asOf: "2026-11-29",
    currency: "USD",
    positions: [position],
    bySymbol: [],
    totals: {
      marketValue: zero,
      costBasis: zero,
      realizedPnl: zero,
      unrealizedPnl: zero,
      totalPnl: zero,
    },
  };
}
