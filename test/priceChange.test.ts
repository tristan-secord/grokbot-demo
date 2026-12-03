import { describe, expect, it } from "vitest";
import { dailyCloseChange } from "../services/market-data/index.js";

describe("dailyCloseChange", () => {
  it("compares the last two closes and ignores order of input", () => {
    const change = dailyCloseChange([
      { date: "2026-01-02", close: "110" },
      { date: "2026-01-01", close: "100" },
    ]);
    expect(change).toEqual({
      date: "2026-01-02",
      previousDate: "2026-01-01",
      close: "110",
      previousClose: "100",
      change: "10",
      changePercent: "0.1",
    });
  });

  it("returns null without a prior close", () => {
    expect(dailyCloseChange([{ date: "2026-01-01", close: "100" }])).toBeNull();
    expect(dailyCloseChange([])).toBeNull();
  });
});
