import type { Decimal } from "./decimal.js";

export type TradeSide = "buy" | "sell";

export interface Account {
  id: string;
  name: string;
  /** Only USD books are supported. */
  currency: string;
}

/**
 * A filled buy or sell. `executedAt` is a calendar date (YYYY-MM-DD).
 * Same-day trades are applied in ascending `id` order.
 * Fees are non-negative: buy fees add to cost basis, sell fees reduce proceeds.
 */
export interface Trade {
  id: string;
  accountId: string;
  symbol: string;
  side: TradeSide;
  /** Positive share quantity. Decimal string, not a JS number. */
  quantity: string;
  /** Positive price per share, in account currency. */
  price: string;
  /** Non-negative commission or fee, in account currency. */
  fee: string;
  executedAt: string;
}

/** A close used to value open positions. `price` is a decimal string. */
export interface Quote {
  symbol: string;
  price: string;
  /** Calendar date of this close. Must be on or before the snapshot date. */
  asOf: string;
  currency: string;
}

/** One account's running average-cost position in a symbol, after all applicable trades. */
export interface Position {
  accountId: string;
  accountName: string;
  symbol: string;
  quantity: Decimal;
  /** Remaining cost basis divided by quantity. Zero when the position is flat. */
  averageCost: Decimal;
  costBasis: Decimal;
  realizedPnl: Decimal;
  /** Null when the position is flat and no quote was required. */
  marketPrice: Decimal | null;
  priceAsOf: string | null;
  marketValue: Decimal;
  unrealizedPnl: Decimal;
  /** Unrealized P&L divided by remaining cost basis. Null when cost basis is zero. */
  unrealizedReturn: Decimal | null;
  /** Share of portfolio market value. Null when flat or the portfolio value is zero. */
  allocation: Decimal | null;
}

/** The same symbol summed across accounts. Average cost is the blended remaining basis. */
export interface SymbolPosition {
  symbol: string;
  accountIds: string[];
  quantity: Decimal;
  averageCost: Decimal;
  costBasis: Decimal;
  realizedPnl: Decimal;
  marketPrice: Decimal | null;
  priceAsOf: string | null;
  marketValue: Decimal;
  unrealizedPnl: Decimal;
  unrealizedReturn: Decimal | null;
  allocation: Decimal | null;
}

export interface PortfolioTotals {
  marketValue: Decimal;
  costBasis: Decimal;
  realizedPnl: Decimal;
  unrealizedPnl: Decimal;
  totalPnl: Decimal;
}

export interface PortfolioSnapshot {
  /** Requested valuation date. Trades after this date are excluded. */
  asOf: string;
  currency: "USD";
  /** Per account and symbol, including flat positions that still have realized P&L. */
  positions: Position[];
  /** One row per symbol, blended across accounts. */
  bySymbol: SymbolPosition[];
  totals: PortfolioTotals;
}
