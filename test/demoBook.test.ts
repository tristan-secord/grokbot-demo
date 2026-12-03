import { describe, expect, it } from "vitest";
import { loadDemoDigest, loadDemoSnapshot } from "../src/app/demo.js";
import { buildSnapshot } from "../src/app/service.js";
import { NoPriceError } from "../src/domain/errors.js";
import { loadDemoBook } from "../src/providers/fixture/data.js";
import { FixturePriceProvider } from "../src/providers/fixture/priceProvider.js";
import { generateSignals, resolveThresholds } from "../src/signals/rules.js";
import { expectDec } from "./helpers.js";

describe("sample book", () => {
  it("matches the hand-computed December valuation", async () => {
    const snapshot = await loadDemoSnapshot();
    expect(snapshot.asOf).toBe("2026-12-01");
    expectDec(snapshot.totals.marketValue, "63180", "value");
    expectDec(snapshot.totals.costBasis, "56600", "cost");
    expectDec(snapshot.totals.realizedPnl, "200", "realized");
    expectDec(snapshot.totals.unrealizedPnl, "6580", "unrealized");
    expectDec(snapshot.totals.totalPnl, "6780", "total");

    const bySymbol = Object.fromEntries(snapshot.bySymbol.map((position) => [position.symbol, position]));
    expectDec(bySymbol.AAPL!.quantity, "100", "aapl qty");
    expectDec(bySymbol.AAPL!.averageCost, "190", "aapl avg");
    expectDec(bySymbol.AAPL!.unrealizedPnl, "5700", "aapl pnl");
    expectDec(bySymbol.MSFT!.unrealizedPnl, "-1800", "msft pnl");
    expectDec(bySymbol.NVDA!.quantity, "6", "nvda qty");
    expectDec(bySymbol.NVDA!.realizedPnl, "200", "nvda realized");
    expectDec(bySymbol.NVDA!.unrealizedPnl, "60", "nvda unrealized");
    expectDec(bySymbol.VTI!.marketValue, "27500", "vti value");
    expectDec(bySymbol.JNJ!.unrealizedPnl, "120", "jnj pnl");

    const openValue = snapshot.positions
      .filter((position) => position.quantity.gt(0))
      .reduce((total, position) => total.plus(position.marketValue), bySymbol.AAPL!.marketValue.minus(bySymbol.AAPL!.marketValue));
    expect(openValue.eq(snapshot.totals.marketValue)).toBe(true);
    const allocationSum = snapshot.bySymbol.reduce(
      (total, position) => total.plus(position.allocation ?? 0),
      bySymbol.AAPL!.marketValue.minus(bySymbol.AAPL!.marketValue),
    );
    expect(allocationSum.minus(1).abs().lt("0.0000000001")).toBe(true);
  });

  it("uses December prices and the default signals", async () => {
    const snapshot = await loadDemoSnapshot();
    expect(snapshot.bySymbol.every((position) => position.priceAsOf === "2026-12-01")).toBe(true);
    const signals = generateSignals(snapshot, resolveThresholds());
    expect(signals.map((signal) => signal.id)).toEqual([
      "take_profit:AAPL",
      "review_loss:MSFT",
      "concentration:VTI",
    ]);
  });

  it("drops the September trim when valued on 1 August and prices the earlier closes", async () => {
    const snapshot = await loadDemoSnapshot("2026-08-01");
    const nvda = snapshot.bySymbol.find((position) => position.symbol === "NVDA")!;
    expectDec(nvda.quantity, "10", "nvda qty");
    expectDec(nvda.realizedPnl, "0", "nvda realized");
    expect(nvda.priceAsOf).toBe("2026-04-01");
    expectDec(nvda.marketPrice!, "100", "nvda price");
    expectDec(snapshot.totals.marketValue, "57900", "value");
    expectDec(snapshot.totals.costBasis, "57000", "cost");
    expectDec(snapshot.totals.unrealizedPnl, "900", "unrealized");
    expectDec(snapshot.totals.realizedPnl, "0", "realized");
    const signals = generateSignals(snapshot, resolveThresholds());
    expect(signals.map((signal) => signal.id)).toEqual(["concentration:VTI"]);
  });

  it("includes the 3 September sale and that day's close", async () => {
    const snapshot = await loadDemoSnapshot("2026-09-03");
    const nvda = snapshot.bySymbol.find((position) => position.symbol === "NVDA")!;
    expectDec(nvda.quantity, "6", "qty");
    expectDec(nvda.realizedPnl, "200", "realized");
    expectDec(nvda.marketPrice!, "150", "price");
    expectDec(nvda.unrealizedPnl, "300", "unrealized");
    const msft = snapshot.bySymbol.find((position) => position.symbol === "MSFT")!;
    expectDec(msft.unrealizedPnl, "-1200", "msft");
    expectDec(snapshot.totals.marketValue, "60560", "value");
    expectDec(snapshot.totals.unrealizedPnl, "3960", "unrealized");
    expectDec(snapshot.totals.realizedPnl, "200", "realized");
    const signals = generateSignals(snapshot, resolveThresholds());
    expect(signals.map((signal) => signal.id)).toEqual(["take_profit:NVDA", "concentration:VTI"]);
  });

  it("is empty before the first trade and fully invested in VTI on the first trade date", async () => {
    const empty = await loadDemoSnapshot("2026-01-01");
    expect(empty.positions).toEqual([]);
    expectDec(empty.totals.marketValue, "0", "value");

    const first = await loadDemoSnapshot("2026-01-15");
    expect(first.bySymbol.map((position) => position.symbol)).toEqual(["VTI"]);
    expectDec(first.totals.marketValue, "25000", "vti");
    expectDec(first.totals.unrealizedPnl, "0", "flat");
    expect(generateSignals(first, resolveThresholds()).map((signal) => signal.id)).toEqual([
      "concentration:VTI",
    ]);
  });

  it("does not ask for prices when nothing is open", async () => {
    const book = loadDemoBook();
    const prices = {
      async getQuotes(): Promise<never> {
        throw new Error("prices should not be requested");
      },
      async getHistory(): Promise<never> {
        throw new Error("history should not be requested");
      },
    };
    const snapshot = await buildSnapshot({
      accounts: book.accounts,
      trades: book.trades,
      prices,
      asOf: "2026-01-01",
    });
    expect(snapshot.positions).toEqual([]);
  });

  it("reports a missing price from the fixture provider", async () => {
    const provider = new FixturePriceProvider();
    await expect(provider.getQuotes(["AAPL"], "2026-01-01")).rejects.toBeInstanceOf(NoPriceError);
  });

  it("respects a stricter take-profit threshold on the sample book", async () => {
    const snapshot = await loadDemoSnapshot();
    const signals = generateSignals(snapshot, resolveThresholds({ takeProfitGain: "0.50" }));
    expect(signals.map((signal) => signal.id)).toEqual(["review_loss:MSFT", "concentration:VTI"]);
  });

  it("builds a digest that names the three December signals and skips the old headline", async () => {
    const digest = await loadDemoDigest();
    expect(digest.markdown).toContain(
      "Portfolio value is $63,180.00. Total P&L is +$6,780.00 (realized +$200.00, unrealized +$6,580.00). 3 signals fired: consider taking profit in AAPL, review MSFT, and VTI is above the 40.0% concentration limit.",
    );
    expect(digest.markdown).toContain("**AAPL** is up 30.0%");
    expect(digest.markdown).toContain("**MSFT** is down 20.0%");
    expect(digest.markdown).toContain("**VTI** is 43.5% of the portfolio");
    expect(digest.markdown).toContain("+$200.00 realized, 6 shares still open");
    expect(digest.markdown).toContain("Microsoft cloud growth cooled as renewals slipped.");
    expect(digest.markdown).not.toContain("volatile September session");
    expect(digest.markdown).toContain("DigestSummarizer");
    expect(digest.signals.map((signal) => signal.id)).toEqual([
      "take_profit:AAPL",
      "review_loss:MSFT",
      "concentration:VTI",
    ]);
  });
});
