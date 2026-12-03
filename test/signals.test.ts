import { describe, expect, it } from "vitest";
import { ValidationError } from "../src/domain/errors.js";
import { computePortfolio } from "../src/domain/portfolio.js";
import { generateSignals, resolveThresholds } from "../src/signals/rules.js";
import { account, quote, trade } from "./helpers.js";

const asOf = "2026-12-01";
const defaults = resolveThresholds();

function book(prices: Array<{ symbol: string; cost: string; price: string; quantity?: string }>) {
  return computePortfolio({
    accounts: [account()],
    trades: prices.map((item, index) =>
      trade({
        id: `b${index}`,
        symbol: item.symbol,
        side: "buy",
        quantity: item.quantity ?? "1",
        price: item.cost,
        executedAt: "2026-01-01",
      }),
    ),
    quotes: prices.map((item) => quote(item.symbol, item.price)),
    asOf,
  });
}

describe("signals", () => {
  it("fires take-profit at the threshold and not one cent below", () => {
    const at = generateSignals(book([{ symbol: "AAPL", cost: "100", price: "120" }]), defaults);
    const below = generateSignals(book([{ symbol: "AAPL", cost: "100", price: "119.99" }]), defaults);
    expect(at.map((signal) => signal.id)).toEqual(["take_profit:AAPL", "concentration:AAPL"]);
    expect(below.map((signal) => signal.id)).toEqual(["concentration:AAPL"]);
  });

  it("fires a loss review at the threshold and not one cent above it", () => {
    const at = generateSignals(
      book([
        { symbol: "MSFT", cost: "100", price: "85" },
        { symbol: "VTI", cost: "100", price: "100", quantity: "3" },
      ]),
      defaults,
    );
    const above = generateSignals(
      book([
        { symbol: "MSFT", cost: "100", price: "85.01" },
        { symbol: "VTI", cost: "100", price: "100", quantity: "3" },
      ]),
      defaults,
    );
    expect(at.some((signal) => signal.id === "review_loss:MSFT")).toBe(true);
    expect(above.some((signal) => signal.id === "review_loss:MSFT")).toBe(false);
  });

  it("flags concentration at 40 percent and not at 39", () => {
    const at = generateSignals(
      book([
        { symbol: "VTI", cost: "1", price: "1", quantity: "40" },
        { symbol: "JNJ", cost: "1", price: "1", quantity: "60" },
      ]),
      defaults,
    );
    const below = generateSignals(
      book([
        { symbol: "VTI", cost: "1", price: "1", quantity: "39" },
        { symbol: "JNJ", cost: "1", price: "1", quantity: "61" },
      ]),
      defaults,
    );
    expect(at.map((signal) => signal.id)).toEqual(["concentration:JNJ", "concentration:VTI"]);
    expect(below.map((signal) => signal.id)).toEqual(["concentration:JNJ"]);
  });

  it("can flag take-profit and concentration on the same symbol", () => {
    const signals = generateSignals(book([{ symbol: "AAPL", cost: "100", price: "150" }]), defaults);
    expect(signals.map((signal) => signal.id)).toEqual(["take_profit:AAPL", "concentration:AAPL"]);
  });

  it("returns no signals for an empty book", () => {
    const snapshot = computePortfolio({ accounts: [account()], trades: [], quotes: [], asOf });
    expect(generateSignals(snapshot, defaults)).toEqual([]);
  });

  it("rejects a non-positive threshold", () => {
    expect(() => resolveThresholds({ takeProfitGain: "0" })).toThrow(ValidationError);
    expect(() => resolveThresholds({ concentration: "1.1" })).toThrow(ValidationError);
  });
});
