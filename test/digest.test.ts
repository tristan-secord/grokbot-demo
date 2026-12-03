import { describe, expect, it } from "vitest";
import { buildDailyDigest } from "../src/app/service.js";
import { computePortfolio } from "../src/domain/portfolio.js";
import { loadDemoBook } from "../src/providers/fixture/data.js";
import { FixtureNewsProvider } from "../src/providers/fixture/newsProvider.js";
import { FixturePriceProvider } from "../src/providers/fixture/priceProvider.js";
import { buildDigest } from "../src/signals/digest.js";
import { generateSignals, resolveThresholds } from "../src/signals/rules.js";
import type { DigestContext, DigestSummarizer } from "../src/signals/summarizer.js";
import { account, quote, trade } from "./helpers.js";

describe("digest", () => {
  it("lets a custom summarizer replace only the summary paragraph", async () => {
    const book = loadDemoBook();
    const digest = await buildDailyDigest({
      accounts: book.accounts,
      trades: book.trades,
      prices: new FixturePriceProvider(),
      news: new FixtureNewsProvider(),
      asOf: "2026-12-01",
      summarizer: {
        summarize(context: DigestContext): string {
          return `CUSTOM ${context.portfolioValue} ${context.signals.length}`;
        },
      },
    });
    expect(digest.markdown).toContain("CUSTOM $63,180.00 3");
    expect(digest.markdown).toContain("## Signals");
    expect(digest.markdown).toContain("## Positions");
    expect(digest.markdown).toContain("| AAPL | 100 | $190.00 | $247.00 | $24,700.00 | 39.1% | +$5,700.00 | +30.0% |");
    expect(digest.markdown.indexOf("CUSTOM")).toBeLessThan(digest.markdown.indexOf("## Signals"));
  });

  it("describes a closed position and an empty headline list", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "buy", quantity: "2", price: "10", executedAt: "2026-01-01" }),
        trade({ id: "s", side: "sell", quantity: "2", price: "12", executedAt: "2026-02-01" }),
      ],
      quotes: [],
      asOf: "2026-03-01",
    });
    const thresholds = resolveThresholds();
    const markdown = buildDigest({
      snapshot,
      signals: generateSignals(snapshot, thresholds),
      news: [],
      thresholds,
    });
    expect(markdown).toContain("Portfolio value is $0.00. Total P&L is +$4.00 (realized +$4.00, unrealized $0.00). No rule-based signals fired.");
    expect(markdown).toContain("None.");
    expect(markdown).toContain("No open positions.");
    expect(markdown).toContain("**AAPL**: +$4.00 realized, position closed.");
    expect(markdown).toContain("No recent headlines.");
  });

  it("passes headlines and raw fractions to the summarizer", async () => {
    let seen: DigestContext | undefined;
    const summarizer: DigestSummarizer = {
      summarize(context) {
        seen = context;
        return "ok";
      },
    };
    const book = loadDemoBook();
    await buildDailyDigest({
      accounts: book.accounts,
      trades: book.trades,
      prices: new FixturePriceProvider(),
      news: new FixtureNewsProvider(),
      asOf: "2026-12-01",
      summarizer,
    });
    expect(seen?.headlines.map((item) => item.publishedAt)).toEqual([
      "2026-11-28",
      "2026-11-21",
      "2026-11-18",
      "2026-11-12",
      "2026-11-04",
    ]);
    const apple = seen?.signals.find((signal) => signal.symbol === "AAPL" && signal.kind === "take_profit");
    expect(apple?.measured).toBe("0.3");
    expect(apple?.threshold).toBe("0.2");
    expect(seen?.openPositions).toHaveLength(5);
  });

  it("does not mutate the news array it is given", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [trade({ id: "b", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" })],
      quotes: [quote("AAPL", "10", "2026-02-01")],
      asOf: "2026-02-01",
    });
    const news = [
      {
        id: "later",
        symbols: ["AAPL"],
        headline: "Later",
        summary: "Later summary",
        source: "Demo Wire",
        publishedAt: "2026-02-01",
      },
      {
        id: "earlier",
        symbols: ["AAPL"],
        headline: "Earlier",
        summary: "Earlier summary",
        source: "Demo Wire",
        publishedAt: "2026-01-15",
      },
    ];
    const order = news.map((item) => item.id);
    const thresholds = resolveThresholds();
    const markdown = buildDigest({
      snapshot,
      signals: [],
      news,
      thresholds,
    });
    expect(news.map((item) => item.id)).toEqual(order);
    expect(markdown.indexOf("Later")).toBeLessThan(markdown.indexOf("Earlier"));
  });
});
