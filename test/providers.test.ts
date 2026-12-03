import { describe, expect, it } from "vitest";
import { loadDemoBook } from "../src/providers/fixture/data.js";
import { FixtureNewsProvider, selectNews } from "../src/providers/fixture/newsProvider.js";
import { FixturePriceProvider } from "../src/providers/fixture/priceProvider.js";
import type { NewsItem } from "../src/providers/types.js";

describe("fixture providers", () => {
  it("returns the latest close on or before the requested date", async () => {
    const prices = new FixturePriceProvider();
    const latest = await prices.getQuotes(["aapl"]);
    expect(latest).toEqual([{ symbol: "AAPL", price: "247.00", asOf: "2026-12-01", currency: "USD" }]);

    const august = await prices.getQuotes(["AAPL", "NVDA"], "2026-08-01");
    expect(august).toEqual([
      { symbol: "AAPL", price: "195.00", asOf: "2026-06-01", currency: "USD" },
      { symbol: "NVDA", price: "100.00", asOf: "2026-04-01", currency: "USD" },
    ]);

    const saleDay = await prices.getQuotes(["NVDA"], "2026-09-03");
    expect(saleDay[0]).toMatchObject({ price: "150.00", asOf: "2026-09-03" });
    const dayBeforeSale = await prices.getQuotes(["NVDA"], "2026-09-01");
    expect(dayBeforeSale[0]).toMatchObject({ price: "100.00", asOf: "2026-04-01" });
  });

  it("returns a copy of price history", async () => {
    const prices = new FixturePriceProvider();
    const history = await prices.getHistory("MSFT");
    expect(history.map((bar) => bar.date)).toEqual(["2026-02-10", "2026-06-01", "2026-09-01", "2026-12-01"]);
    history.pop();
    const again = await prices.getHistory("MSFT");
    expect(again).toHaveLength(4);
  });

  it("filters news by symbol, window, and market-wide items", () => {
    const items: NewsItem[] = [
      {
        id: "old",
        symbols: ["AAPL"],
        headline: "Old",
        summary: "",
        source: "Demo Wire",
        publishedAt: "2026-01-01",
      },
      {
        id: "market",
        symbols: [],
        headline: "Market",
        summary: "",
        source: "Demo Wire",
        publishedAt: "2026-02-01",
      },
      {
        id: "msft",
        symbols: ["MSFT"],
        headline: "Microsoft",
        summary: "",
        source: "Demo Wire",
        publishedAt: "2026-02-02",
      },
    ];
    expect(selectNews(items, { symbols: ["AAPL"], since: "2026-02-01", until: "2026-02-28" }).map((item) => item.id)).toEqual([
      "market",
    ]);
    expect(selectNews(items, { symbols: [] }).map((item) => item.id)).toEqual([]);
    expect(selectNews(items).map((item) => item.id)).toEqual(["msft", "market", "old"]);
  });

  it("does not let callers mutate fixture news or the sample book", async () => {
    const news = new FixtureNewsProvider();
    const first = await news.getNews({ symbols: ["AAPL"] });
    first[0]!.headline = "changed";
    const second = await news.getNews({ symbols: ["AAPL"] });
    expect(second[0]!.headline).not.toBe("changed");

    const book = loadDemoBook();
    book.trades.pop();
    expect(loadDemoBook().trades).toHaveLength(7);
  });
});
