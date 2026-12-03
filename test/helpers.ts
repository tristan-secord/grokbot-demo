import { Decimal } from "../src/domain/decimal.js";
import type { Account, Quote, Trade } from "../src/domain/types.js";

export function account(overrides: Partial<Account> = {}): Account {
  return {
    id: "brokerage",
    name: "Brokerage",
    currency: "USD",
    ...overrides,
  };
}

export function trade(
  overrides: Partial<Trade> & Pick<Trade, "id" | "side" | "quantity" | "price" | "executedAt">,
): Trade {
  return {
    accountId: "brokerage",
    symbol: "AAPL",
    fee: "0",
    ...overrides,
  };
}

export function quote(symbol: string, price: string, asOf = "2026-12-01"): Quote {
  return { symbol, price, asOf, currency: "USD" };
}

export function expectDec(actual: Decimal, expected: string, label = "value"): void {
  if (!actual.eq(expected)) {
    throw new Error(`${label}: expected ${expected}, received ${actual.toString()}`);
  }
}
