import type { Account, Trade } from "./types.js";

/**
 * Sample book for local runs and tests. Figures are invented and internally
 * consistent. Edit these arrays to extend the demo; keep dates as YYYY-MM-DD
 * and money as decimal strings. Prices and headlines live in market-data.
 *
 * Valuation date for the canned digest is 2026-12-01.
 * AAPL is a large winner, MSFT is a loser, NVDA was trimmed, VTI is a large
 * share of the book, and JNJ is quiet.
 */
export const DEMO_AS_OF = "2026-12-01";

export const demoAccounts: readonly Account[] = [
  { id: "brokerage", name: "Brokerage", currency: "USD" },
  { id: "ira", name: "IRA", currency: "USD" },
];

export const demoTrades: readonly Trade[] = [
  {
    id: "t-vti-buy",
    accountId: "ira",
    symbol: "VTI",
    side: "buy",
    quantity: "100",
    price: "250.00",
    fee: "0.00",
    executedAt: "2026-01-15",
  },
  {
    id: "t-msft-buy",
    accountId: "brokerage",
    symbol: "MSFT",
    side: "buy",
    quantity: "20",
    price: "450.00",
    fee: "0.00",
    executedAt: "2026-02-10",
  },
  {
    id: "t-aapl-buy-1",
    accountId: "brokerage",
    symbol: "AAPL",
    side: "buy",
    quantity: "50",
    price: "180.00",
    fee: "0.00",
    executedAt: "2026-03-02",
  },
  {
    id: "t-nvda-buy",
    accountId: "brokerage",
    symbol: "NVDA",
    side: "buy",
    quantity: "10",
    price: "100.00",
    fee: "0.00",
    executedAt: "2026-04-01",
  },
  {
    id: "t-jnj-buy",
    accountId: "ira",
    symbol: "JNJ",
    side: "buy",
    quantity: "20",
    price: "150.00",
    fee: "0.00",
    executedAt: "2026-05-20",
  },
  {
    id: "t-aapl-buy-2",
    accountId: "brokerage",
    symbol: "AAPL",
    side: "buy",
    quantity: "50",
    price: "200.00",
    fee: "0.00",
    executedAt: "2026-07-15",
  },
  {
    id: "t-nvda-sell",
    accountId: "brokerage",
    symbol: "NVDA",
    side: "sell",
    quantity: "4",
    price: "150.00",
    fee: "0.00",
    executedAt: "2026-09-03",
  },
];

export function loadDemoBook(): { accounts: Account[]; trades: Trade[] } {
  return {
    accounts: demoAccounts.map((account) => ({ ...account })),
    trades: demoTrades.map((trade) => ({ ...trade })),
  };
}

for (const account of demoAccounts) Object.freeze(account);
Object.freeze(demoAccounts);
for (const trade of demoTrades) Object.freeze(trade);
Object.freeze(demoTrades);
