import { describe, expect, it } from "vitest";
import { shiftISODate } from "../src/domain/dates.js";
import { D, type Decimal } from "../src/domain/decimal.js";
import { InsufficientSharesError } from "../src/domain/errors.js";
import { computePortfolio } from "../src/domain/portfolio.js";
import type { Account, PortfolioSnapshot, Quote, Trade } from "../src/domain/types.js";

const accounts: Account[] = [
  { id: "a", name: "A", currency: "USD" },
  { id: "b", name: "B", currency: "USD" },
];
const symbols = ["AAA", "BBB", "CCC"];
const asOf = "2026-12-31";

describe("portfolio invariants", () => {
  for (let index = 0; index < 40; index += 1) {
    const seed = 20261203 + index;
    it(`holds for a random book (seed ${seed})`, () => {
      const scenario = buildScenario(seed);
      const snapshot = computePortfolio({
        accounts,
        trades: scenario.trades,
        quotes: scenario.quotes,
        asOf,
      });
      assertBook(snapshot, scenario.trades, scenario.quotes);
      assertAverageCostStable(scenario.trades, scenario.quotes);
      assertOrderIndependent(scenario.trades, scenario.quotes);
      assertOversellRejected(scenario.trades, scenario.quotes);
    });
  }
});

function assertBook(snapshot: PortfolioSnapshot, trades: readonly Trade[], quotes: readonly Quote[]): void {
  const quoteBySymbol = new Map(quotes.map((item) => [item.symbol, D(item.price)]));

  for (const position of snapshot.positions) {
    const mine = trades.filter(
      (item) => item.accountId === position.accountId && item.symbol === position.symbol,
    );
    const bought = sumQuantity(mine, "buy");
    const sold = sumQuantity(mine, "sell");
    expect(position.quantity.eq(bought.minus(sold)), qtyMessage(position.accountId, position.symbol)).toBe(true);
    expect(position.quantity.isZero()).toBe(position.costBasis.isZero());
    if (position.quantity.isZero()) {
      expect(position.unrealizedPnl.isZero()).toBe(true);
      expect(position.marketValue.isZero()).toBe(true);
      expect(position.allocation).toBeNull();
    } else {
      const price = quoteBySymbol.get(position.symbol);
      expect(price, position.symbol).toBeDefined();
      expect(position.marketValue.eq(position.quantity.times(price!))).toBe(true);
      expect(position.unrealizedPnl.eq(position.marketValue.minus(position.costBasis))).toBe(true);
      expect(position.allocation!.eq(position.marketValue.div(snapshot.totals.marketValue))).toBe(true);
    }
    const pnl = position.realizedPnl.plus(position.unrealizedPnl);
    const expected = position.marketValue.plus(sellProceeds(mine)).minus(buyCost(mine));
    expectClose(pnl, expected, `identity ${position.accountId} ${position.symbol}`);
  }

  expectClose(snapshot.totals.marketValue, sum(snapshot.positions.map((position) => position.marketValue)), "total value");
  expectClose(snapshot.totals.costBasis, sum(snapshot.positions.map((position) => position.costBasis)), "total cost");
  expectClose(snapshot.totals.realizedPnl, sum(snapshot.positions.map((position) => position.realizedPnl)), "total realized");
  expectClose(
    snapshot.totals.unrealizedPnl,
    sum(snapshot.positions.map((position) => position.unrealizedPnl)),
    "total unrealized",
  );
  expectClose(snapshot.totals.totalPnl, snapshot.totals.realizedPnl.plus(snapshot.totals.unrealizedPnl), "total pnl");

  const bookPnl = snapshot.totals.realizedPnl.plus(snapshot.totals.unrealizedPnl);
  const bookExpected = snapshot.totals.marketValue.plus(sellProceeds(trades)).minus(buyCost(trades));
  expectClose(bookPnl, bookExpected, "portfolio identity");

  expect(sum(snapshot.bySymbol.map((position) => position.quantity)).eq(sum(snapshot.positions.map((position) => position.quantity)))).toBe(
    true,
  );
  expectClose(
    sum(snapshot.bySymbol.map((position) => position.marketValue)),
    snapshot.totals.marketValue,
    "symbol market value",
  );
  expectClose(
    sum(snapshot.bySymbol.map((position) => position.realizedPnl)),
    snapshot.totals.realizedPnl,
    "symbol realized",
  );
}

/** Repeated division is carried at 40 significant digits. A real accounting miss is many orders larger. */
function expectClose(actual: Decimal, expected: Decimal, label: string): void {
  const diff = actual.minus(expected).abs();
  if (diff.gte("0.000000001")) {
    throw new Error(
      `${label}: expected ${expected.toString()}, received ${actual.toString()}, diff ${diff.toString()}`,
    );
  }
}

function assertAverageCostStable(trades: readonly Trade[], quotes: readonly Quote[]): void {
  let previous = computePortfolio({ accounts, trades: [], quotes, asOf });
  for (let index = 0; index < trades.length; index += 1) {
    const trade = trades[index]!;
    const next = computePortfolio({
      accounts,
      trades: trades.slice(0, index + 1),
      quotes,
      asOf,
    });
    const before = previous.positions.find(
      (position) => position.accountId === trade.accountId && position.symbol === trade.symbol,
    );
    const after = next.positions.find(
      (position) => position.accountId === trade.accountId && position.symbol === trade.symbol,
    );
    expect(after, trade.id).toBeDefined();
    if (trade.side === "buy") {
      expect(after!.realizedPnl.eq(before?.realizedPnl ?? D(0)), `${trade.id} realized unchanged`).toBe(true);
    } else if (after!.quantity.isZero()) {
      const proceeds = D(trade.quantity).times(trade.price).minus(trade.fee);
      const expectedRealized = (before?.realizedPnl ?? D(0)).plus(proceeds).minus(before?.costBasis ?? D(0));
      expect(after!.costBasis.isZero(), `${trade.id} flat cost`).toBe(true);
      expect(after!.unrealizedPnl.isZero(), `${trade.id} flat unrealized`).toBe(true);
      expectClose(after!.realizedPnl, expectedRealized, `${trade.id} full exit`);
    } else {
      const drift = after!.averageCost.minus(before!.averageCost).abs();
      expect(drift.lt("0.000000001"), `${trade.id} average drifted by ${drift.toString()}`).toBe(true);
    }
    previous = next;
  }
}

function assertOrderIndependent(trades: readonly Trade[], quotes: readonly Quote[]): void {
  const shuffled = shuffle(trades, mulberry32(trades.length * 17 + 3));
  const original = computePortfolio({ accounts, trades, quotes, asOf });
  const reordered = computePortfolio({ accounts, trades: shuffled, quotes, asOf });
  expect(reordered.positions.length).toBe(original.positions.length);
  for (const position of original.positions) {
    const match = reordered.positions.find(
      (candidate) => candidate.accountId === position.accountId && candidate.symbol === position.symbol,
    );
    expect(match, `${position.accountId} ${position.symbol}`).toBeDefined();
    expect(match!.quantity.eq(position.quantity)).toBe(true);
    expect(match!.costBasis.eq(position.costBasis)).toBe(true);
    expect(match!.realizedPnl.eq(position.realizedPnl)).toBe(true);
    expect(match!.unrealizedPnl.eq(position.unrealizedPnl)).toBe(true);
  }
}

function assertOversellRejected(trades: readonly Trade[], quotes: readonly Quote[]): void {
  const snapshot = computePortfolio({ accounts, trades, quotes, asOf });
  const open = snapshot.positions.find((position) => position.quantity.gt(0)) ?? snapshot.positions[0];
  const accountId = open?.accountId ?? "a";
  const symbol = open?.symbol ?? "AAA";
  const held = open?.quantity ?? D(0);
  const requested = held.plus(1);
  const extra: Trade = {
    id: "oversell",
    accountId,
    symbol,
    side: "sell",
    quantity: requested.toString(),
    price: "10.00",
    fee: "0.00",
    executedAt: "2026-12-30",
  };
  try {
    computePortfolio({ accounts, trades: [...trades, extra], quotes, asOf });
    throw new Error("oversell was accepted");
  } catch (error) {
    expect(error).toBeInstanceOf(InsufficientSharesError);
    const shares = error as InsufficientSharesError;
    expect(shares.symbol).toBe(symbol);
    expect(shares.accountId).toBe(accountId);
    expect(D(shares.held).eq(held)).toBe(true);
    expect(D(shares.requested).eq(requested)).toBe(true);
  }

  const again = computePortfolio({ accounts, trades, quotes, asOf });
  expect(again.totals.totalPnl.eq(snapshot.totals.totalPnl)).toBe(true);
}

function buildScenario(seed: number): { trades: Trade[]; quotes: Quote[] } {
  const rand = mulberry32(seed);
  const held = new Map<string, number>();
  const trades: Trade[] = [];
  let day = "2026-01-01";
  for (let index = 0; index < 25; index += 1) {
    const accountId = accounts[Math.floor(rand() * accounts.length)]!.id;
    const symbol = symbols[Math.floor(rand() * symbols.length)]!;
    const key = `${accountId}:${symbol}`;
    const have = held.get(key) ?? 0;
    const sell = have > 0 && rand() < 0.45;
    const quantity = sell ? 1 + Math.floor(rand() * have) : 1 + Math.floor(rand() * 20);
    held.set(key, sell ? have - quantity : have + quantity);
    trades.push({
      id: `t${index.toString().padStart(2, "0")}`,
      accountId,
      symbol,
      side: sell ? "sell" : "buy",
      quantity: String(quantity),
      price: cents(100 + Math.floor(rand() * 50_000)),
      fee: cents(Math.floor(rand() * 500)),
      executedAt: day,
    });
    day = shiftISODate(day, 1);
  }
  return {
    trades,
    quotes: symbols.map((symbol) => ({
      symbol,
      price: cents(100 + Math.floor(rand() * 50_000)),
      asOf,
      currency: "USD",
    })),
  };
}

function buyCost(trades: readonly Trade[]): Decimal {
  return trades
    .filter((item) => item.side === "buy")
    .reduce((total, item) => total.plus(D(item.quantity).times(item.price).plus(item.fee)), D(0));
}

function sellProceeds(trades: readonly Trade[]): Decimal {
  return trades
    .filter((item) => item.side === "sell")
    .reduce((total, item) => total.plus(D(item.quantity).times(item.price).minus(item.fee)), D(0));
}

function sumQuantity(trades: readonly Trade[], side: Trade["side"]): Decimal {
  return trades
    .filter((item) => item.side === side)
    .reduce((total, item) => total.plus(item.quantity), D(0));
}

function sum(values: Decimal[]): Decimal {
  return values.reduce((total, value) => total.plus(value), D(0));
}

function cents(amount: number): string {
  const whole = Math.floor(amount / 100);
  const fraction = amount % 100;
  return `${whole}.${fraction.toString().padStart(2, "0")}`;
}

function qtyMessage(accountId: string, symbol: string): string {
  return `quantity ${accountId} ${symbol}`;
}

function shuffle(trades: readonly Trade[], rand: () => number): Trade[] {
  const copy = trades.map((item) => ({ ...item }));
  for (let index = copy.length - 1; index > 0; index -= 1) {
    const swap = Math.floor(rand() * (index + 1));
    const current = copy[index]!;
    copy[index] = copy[swap]!;
    copy[swap] = current;
  }
  return copy;
}

function mulberry32(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
