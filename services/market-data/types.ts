import type { Quote } from "../portfolio/index.js";

export interface PriceBar {
  /** YYYY-MM-DD. */
  date: string;
  /** Close, as a decimal string. */
  close: string;
}

/**
 * Closes used to value the book.
 *
 * `getQuotes` returns the latest close on or before `asOf` for every requested
 * symbol. When `asOf` is omitted, it returns the newest close. Implementations
 * throw `NoPriceError` when a symbol is unknown or has no bar in range.
 * `FixturePriceProvider` is the default and does not call the network.
 */
export interface PriceProvider {
  getQuotes(symbols: readonly string[], asOf?: string): Promise<Quote[]>;
  getHistory(symbol: string): Promise<PriceBar[]>;
}

export interface NewsItem {
  id: string;
  /** Empty means a market-wide item. Otherwise the tickers the item is about. */
  symbols: string[];
  headline: string;
  summary: string;
  source: string;
  /** YYYY-MM-DD. */
  publishedAt: string;
}

export interface NewsQuery {
  /**
   * When set, keep items that mention one of these symbols and market-wide items.
   * An empty array selects nothing. When omitted, symbols are not filtered.
   */
  symbols?: readonly string[];
  /** Inclusive lower bound, YYYY-MM-DD. */
  since?: string;
  /** Inclusive upper bound, YYYY-MM-DD. */
  until?: string;
}

/**
 * Headlines for the digest. `FixtureNewsProvider` is the default.
 * A live feed can implement this later and be passed to `buildDailyDigest`.
 */
export interface NewsProvider {
  getNews(query?: NewsQuery): Promise<NewsItem[]>;
}
