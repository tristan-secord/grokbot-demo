import { describe, expect, it } from "vitest";
import { D } from "../src/domain/decimal.js";
import { InsufficientSharesError, ValidationError } from "../src/domain/errors.js";
import { computePortfolio } from "../src/domain/portfolio.js";
import { account, expectDec, quote, trade } from "./helpers.js";

const asOf = "2026-12-01";

describe("average cost", () => {
  it("keeps decimal quantities exact", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [trade({ id: "b", side: "buy", quantity: "0.30", price: "0.10", executedAt: "2026-01-01" })],
      quotes: [quote("AAPL", "0.10")],
      asOf,
    });
    expectDec(snapshot.positions[0]!.costBasis, "0.03", "cost");
    expectDec(snapshot.positions[0]!.marketValue, "0.03", "value");
    expectDec(snapshot.positions[0]!.unrealizedPnl, "0", "unrealized");
  });

  it("adds buy fees to basis and subtracts sell fees from proceeds", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "buy", quantity: "2", price: "10", fee: "1", executedAt: "2026-01-01" }),
        trade({ id: "s", side: "sell", quantity: "2", price: "10", fee: "1", executedAt: "2026-02-01" }),
      ],
      quotes: [],
      asOf,
    });
    const position = snapshot.positions[0]!;
    expectDec(position.quantity, "0", "qty");
    expectDec(position.costBasis, "0", "cost");
    expectDec(position.realizedPnl, "-2", "realized");
    expectDec(position.unrealizedPnl, "0", "unrealized");
    expectDec(snapshot.totals.totalPnl, "-2", "total");
  });

  it("matches the worked average-cost example, including a partial sale", () => {
    const trades = [
      trade({ id: "b1", side: "buy", quantity: "10", price: "100", fee: "5", executedAt: "2026-01-02" }),
      trade({ id: "b2", side: "buy", quantity: "10", price: "120", fee: "0", executedAt: "2026-02-02" }),
      trade({ id: "s1", side: "sell", quantity: "5", price: "130", fee: "2", executedAt: "2026-03-02" }),
    ];
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [...trades].reverse(),
      quotes: [quote("AAPL", "130")],
      asOf,
    });
    const position = snapshot.positions[0]!;
    expectDec(position.quantity, "15", "qty");
    expectDec(position.costBasis, "1653.75", "cost");
    expectDec(position.averageCost, "110.25", "avg");
    expectDec(position.realizedPnl, "96.75", "realized");
    expectDec(position.marketValue, "1950", "value");
    expectDec(position.unrealizedPnl, "296.25", "unrealized");
    expectDec(snapshot.totals.totalPnl, "393", "total");
    expect(trades.map((item) => item.id)).toEqual(["b1", "b2", "s1"]);
  });

  it("leaves the average cost unchanged by a partial sale", () => {
    const before = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "buy", quantity: "10", price: "100", fee: "5", executedAt: "2026-01-01" }),
      ],
      quotes: [quote("AAPL", "100")],
      asOf,
    });
    const after = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "buy", quantity: "10", price: "100", fee: "5", executedAt: "2026-01-01" }),
        trade({ id: "s", side: "sell", quantity: "4", price: "140", fee: "0", executedAt: "2026-02-01" }),
      ],
      quotes: [quote("AAPL", "140")],
      asOf,
    });
    expectDec(before.positions[0]!.averageCost, "100.5", "before");
    expectDec(after.positions[0]!.averageCost, "100.5", "after");
    expectDec(after.positions[0]!.quantity, "6", "qty");
    expectDec(after.positions[0]!.costBasis, "603", "cost");
  });

  it("clears the basis on a full sale when the cost does not divide evenly", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "buy", quantity: "3", price: "10", fee: "1", executedAt: "2026-01-01" }),
        trade({ id: "s", side: "sell", quantity: "3", price: "10", fee: "0", executedAt: "2026-02-01" }),
      ],
      quotes: [],
      asOf,
    });
    const position = snapshot.positions[0]!;
    expectDec(position.quantity, "0", "qty");
    expectDec(position.costBasis, "0", "cost");
    expectDec(position.realizedPnl, "-1", "realized");
    expectDec(position.unrealizedPnl, "0", "unrealized");
  });

  it("starts a new basis after a flat position is reopened", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b1", side: "buy", quantity: "2", price: "10", fee: "0", executedAt: "2026-01-01" }),
        trade({ id: "s", side: "sell", quantity: "2", price: "12", fee: "0", executedAt: "2026-02-01" }),
        trade({ id: "b2", side: "buy", quantity: "1", price: "8", fee: "1", executedAt: "2026-03-01" }),
      ],
      quotes: [quote("AAPL", "8")],
      asOf,
    });
    const position = snapshot.positions[0]!;
    expectDec(position.quantity, "1", "qty");
    expectDec(position.costBasis, "9", "cost");
    expectDec(position.averageCost, "9", "avg");
    expectDec(position.realizedPnl, "4", "realized");
    expectDec(position.unrealizedPnl, "-1", "unrealized");
    expectDec(snapshot.totals.totalPnl, "3", "total");
  });

  it("applies same-day trades in id order", () => {
    const buyFirst = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "sell", quantity: "1", price: "12", executedAt: "2026-04-01" }),
        trade({ id: "a", side: "buy", quantity: "5", price: "10", executedAt: "2026-04-01" }),
      ],
      quotes: [quote("AAPL", "12")],
      asOf,
    });
    expectDec(buyFirst.positions[0]!.quantity, "4", "lower id is the buy");

    expect(() =>
      computePortfolio({
        accounts: [account()],
        trades: [
          trade({ id: "b", side: "buy", quantity: "5", price: "10", executedAt: "2026-04-01" }),
          trade({ id: "a", side: "sell", quantity: "1", price: "12", executedAt: "2026-04-01" }),
        ],
        quotes: [quote("AAPL", "12")],
        asOf,
      }),
    ).toThrow(InsufficientSharesError);
  });

  it("rejects a sale larger than the shares held in that account", () => {
    const heldElsewhere = [
      trade({
        id: "ira-buy",
        accountId: "ira",
        side: "buy",
        quantity: "10",
        price: "20",
        executedAt: "2026-01-01",
      }),
      trade({ id: "br-buy", side: "buy", quantity: "2", price: "20", executedAt: "2026-01-02" }),
      trade({ id: "br-sell", side: "sell", quantity: "3", price: "21", executedAt: "2026-01-03" }),
    ];
    try {
      computePortfolio({
        accounts: [account(), account({ id: "ira", name: "IRA" })],
        trades: heldElsewhere,
        quotes: [quote("AAPL", "21")],
        asOf,
      });
      throw new Error("expected an insufficient-shares error");
    } catch (error) {
      expect(error).toBeInstanceOf(InsufficientSharesError);
      const shares = error as InsufficientSharesError;
      expect(shares.accountId).toBe("brokerage");
      expect(shares.symbol).toBe("AAPL");
      expect(shares.held).toBe("2");
      expect(shares.requested).toBe("3");
      expect(shares.tradeId).toBe("br-sell");
    }
  });

  it("ignores trades after the valuation date and still rejects them once that date arrives", () => {
    const trades = [
      trade({ id: "b", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" }),
      trade({ id: "s", side: "sell", quantity: "5", price: "12", executedAt: "2026-03-01" }),
    ];
    const early = computePortfolio({
      accounts: [account()],
      trades,
      quotes: [quote("AAPL", "11", "2026-02-01")],
      asOf: "2026-02-01",
    });
    expectDec(early.positions[0]!.quantity, "1", "qty");
    expect(() =>
      computePortfolio({
        accounts: [account()],
        trades,
        quotes: [quote("AAPL", "12", "2026-03-01")],
        asOf: "2026-03-01",
      }),
    ).toThrow(InsufficientSharesError);
  });

  it("blends accounts without mixing their lots", () => {
    const snapshot = computePortfolio({
      accounts: [account(), account({ id: "ira", name: "IRA" })],
      trades: [
        trade({ id: "b1", side: "buy", quantity: "10", price: "100", executedAt: "2026-01-01" }),
        trade({ id: "s1", side: "sell", quantity: "4", price: "150", executedAt: "2026-02-01" }),
        trade({
          id: "b2",
          accountId: "ira",
          side: "buy",
          quantity: "10",
          price: "200",
          executedAt: "2026-01-15",
        }),
      ],
      quotes: [quote("AAPL", "180")],
      asOf,
    });
    const brokerage = snapshot.positions.find((position) => position.accountId === "brokerage")!;
    const ira = snapshot.positions.find((position) => position.accountId === "ira")!;
    expectDec(brokerage.quantity, "6", "broker qty");
    expectDec(brokerage.averageCost, "100", "broker avg");
    expectDec(brokerage.realizedPnl, "200", "broker realized");
    expectDec(brokerage.unrealizedPnl, "480", "broker unrealized");
    expectDec(ira.quantity, "10", "ira qty");
    expectDec(ira.averageCost, "200", "ira avg");
    expectDec(ira.unrealizedPnl, "-200", "ira unrealized");

    const blended = snapshot.bySymbol[0]!;
    expectDec(blended.quantity, "16", "blend qty");
    expectDec(blended.costBasis, "2600", "blend cost");
    expectDec(blended.averageCost, "162.5", "blend avg");
    expectDec(blended.marketValue, "2880", "blend value");
    expectDec(blended.realizedPnl, "200", "blend realized");
    expectDec(blended.unrealizedPnl, "280", "blend unrealized");
    expectDec(snapshot.totals.totalPnl, "480", "total");
  });

  it("uppercases symbols and rejects malformed books", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [trade({ id: "b", symbol: "aapl", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" })],
      quotes: [quote("AAPL", "10")],
      asOf,
    });
    expect(snapshot.positions[0]!.symbol).toBe("AAPL");

    expect(() =>
      computePortfolio({
        accounts: [account()],
        trades: [
          trade({ id: "b", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" }),
          trade({ id: "b", side: "buy", quantity: "1", price: "11", executedAt: "2026-01-02" }),
        ],
        quotes: [quote("AAPL", "11")],
        asOf,
      }),
    ).toThrow(/Duplicate trade id/);

    expect(() =>
      computePortfolio({
        accounts: [account()],
        trades: [trade({ id: "b", side: "buy", quantity: "0", price: "10", executedAt: "2026-01-01" })],
        quotes: [],
        asOf,
      }),
    ).toThrow(ValidationError);

    expect(() =>
      computePortfolio({
        accounts: [account()],
        trades: [trade({ id: "b", side: "buy", quantity: "1", price: "10", fee: "-1", executedAt: "2026-01-01" })],
        quotes: [quote("AAPL", "10")],
        asOf,
      }),
    ).toThrow(/fee/);

    expect(() =>
      computePortfolio({
        accounts: [],
        trades: [trade({ id: "b", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" })],
        quotes: [],
        asOf,
      }),
    ).toThrow(/unknown account/i);
  });

  it("requires a quote for an open position and skips one for a flat position", () => {
    expect(() =>
      computePortfolio({
        accounts: [account()],
        trades: [trade({ id: "b", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" })],
        quotes: [],
        asOf,
      }),
    ).toThrow(/No price for AAPL/);

    const flat = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" }),
        trade({ id: "s", side: "sell", quantity: "1", price: "12", executedAt: "2026-02-01" }),
      ],
      quotes: [],
      asOf,
    });
    expectDec(flat.totals.realizedPnl, "2", "realized");
    expect(flat.positions[0]!.allocation).toBeNull();
    expectDec(flat.totals.marketValue, "0", "value");
  });

  it("rejects a quote dated after the valuation date", () => {
    expect(() =>
      computePortfolio({
        accounts: [account()],
        trades: [trade({ id: "b", side: "buy", quantity: "1", price: "10", executedAt: "2026-01-01" })],
        quotes: [quote("AAPL", "12", "2026-12-02")],
        asOf,
      }),
    ).toThrow(/after the valuation date/);
  });

  it("gives a single open position the full allocation", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [trade({ id: "b", side: "buy", quantity: "4", price: "25", executedAt: "2026-01-01" })],
      quotes: [quote("AAPL", "30")],
      asOf,
    });
    expect(snapshot.positions[0]!.allocation!.eq(1)).toBe(true);
    expect(snapshot.bySymbol[0]!.allocation!.eq(1)).toBe(true);
  });

  it("supports fractional shares", () => {
    const snapshot = computePortfolio({
      accounts: [account()],
      trades: [
        trade({ id: "b", side: "buy", quantity: "1.5", price: "10", executedAt: "2026-01-01" }),
        trade({ id: "s", side: "sell", quantity: "0.5", price: "12", executedAt: "2026-02-01" }),
      ],
      quotes: [quote("AAPL", "10")],
      asOf,
    });
    const position = snapshot.positions[0]!;
    expectDec(position.quantity, "1", "qty");
    expectDec(position.costBasis, "10", "cost");
    expectDec(position.realizedPnl, "1", "realized");
    expectDec(position.unrealizedPnl, "0", "unrealized");
    expect(position.marketValue.plus(D("6")).minus(D("15")).eq(position.realizedPnl.plus(position.unrealizedPnl))).toBe(
      true,
    );
  });
});
