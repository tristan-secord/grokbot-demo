import { execFile } from "node:child_process";
import path from "node:path";
import { promisify } from "node:util";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { parseCliArgs, run } from "../apps/cli/cli.js";
import { priceAgeDays } from "../apps/cli/format.js";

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

  it("runs from the package entry", async () => {
    const binary = path.join(root, "node_modules", ".bin", "tsx");
    const { stdout } = await execFileAsync(binary, ["apps/cli/cli.ts", "positions"], { cwd: root });
    expect(stdout).toContain("Portfolio value   $63,180.00");
  });

  it("shows the price age column after Price", async () => {
    const fresh = await run(["positions"]);
    expect(fresh.stdout).toMatch(/Price {2}Price age {2}Market value/);
    expect(fresh.stdout).toMatch(/AAPL.*\b0d\b/);

    const stale = await run(["positions", "--as-of", "2026-11-29"]);
    expect(stale.exitCode).toBe(0);
    expect(stale.stdout).toMatch(/NVDA.*\b87d\b/);
    for (const symbol of ["AAPL", "MSFT", "VTI", "JNJ"]) {
      expect(stale.stdout).toMatch(new RegExp(`${symbol}.*\\b89d\\b`));
    }
  });

  it("computes price age in whole calendar days", () => {
    expect(priceAgeDays("2026-12-01", "2026-12-01")).toBe(0);
    expect(priceAgeDays("2026-11-29", "2026-09-03")).toBe(87);
    expect(priceAgeDays("2026-12-01", null)).toBeNull();
  });
});
