import type { Account, Trade } from "../../domain/types.js";
import type { NewsItem, PriceBar } from "../types.js";

/**
 * Sample book for local runs and tests. Figures are invented and internally
 * consistent. Edit these arrays to extend the demo; keep dates as YYYY-MM-DD
 * and money as decimal strings. No live market data is fetched.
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

export const demoPriceHistory: Readonly<Record<string, readonly PriceBar[]>> = {
  AAPL: [
    { date: "2026-03-02", close: "180.00" },
    { date: "2026-06-01", close: "195.00" },
    { date: "2026-09-01", close: "220.00" },
    { date: "2026-12-01", close: "247.00" },
  ],
  MSFT: [
    { date: "2026-02-10", close: "450.00" },
    { date: "2026-06-01", close: "420.00" },
    { date: "2026-09-01", close: "390.00" },
    { date: "2026-12-01", close: "360.00" },
  ],
  NVDA: [
    { date: "2026-04-01", close: "100.00" },
    { date: "2026-09-03", close: "150.00" },
    { date: "2026-12-01", close: "110.00" },
  ],
  VTI: [
    { date: "2026-01-15", close: "250.00" },
    { date: "2026-06-01", close: "260.00" },
    { date: "2026-09-01", close: "268.00" },
    { date: "2026-12-01", close: "275.00" },
  ],
  JNJ: [
    { date: "2026-05-20", close: "150.00" },
    { date: "2026-09-01", close: "153.00" },
    { date: "2026-12-01", close: "156.00" },
  ],
};

export const demoNews: readonly NewsItem[] = [
  {
    id: "n-nvda-sep",
    symbols: ["NVDA"],
    headline: "Chip stocks swung sharply in a volatile September session.",
    summary: "An older sample headline. The default digest window ends before this date.",
    source: "Demo Wire",
    publishedAt: "2026-09-15",
  },
  {
    id: "n-jnj",
    symbols: ["JNJ"],
    headline: "Johnson & Johnson reaffirmed its full-year outlook.",
    summary: "A quiet quarter in the sample book, with no change to the position.",
    source: "Demo Wire",
    publishedAt: "2026-11-04",
  },
  {
    id: "n-nvda-nov",
    symbols: ["NVDA"],
    headline: "Nvidia data-center demand stayed firm after the summer run-up.",
    summary: "Demand commentary stayed positive. The sample position was trimmed in September.",
    source: "Demo Wire",
    publishedAt: "2026-11-12",
  },
  {
    id: "n-aapl",
    symbols: ["AAPL"],
    headline: "Apple services revenue grew again in the September quarter.",
    summary: "Services kept a steady growth pace in this sample write-up.",
    source: "Demo Wire",
    publishedAt: "2026-11-18",
  },
  {
    id: "n-msft",
    symbols: ["MSFT"],
    headline: "Microsoft cloud growth cooled as renewals slipped.",
    summary: "A few large renewals slipped. The sample MSFT lot is below its purchase price.",
    source: "Demo Wire",
    publishedAt: "2026-11-21",
  },
  {
    id: "n-vti",
    symbols: ["VTI"],
    headline: "Broad US indexes finished November higher on easing inflation data.",
    summary: "A market-level sample item for the indexed IRA holding.",
    source: "Demo Wire",
    publishedAt: "2026-11-28",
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
for (const bars of Object.values(demoPriceHistory)) {
  for (const bar of bars) Object.freeze(bar);
  Object.freeze(bars);
}
Object.freeze(demoPriceHistory);
for (const item of demoNews) {
  Object.freeze(item.symbols);
  Object.freeze(item);
}
Object.freeze(demoNews);
