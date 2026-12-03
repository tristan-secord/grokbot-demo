import { shiftISODate } from "../domain/dates.js";
import { computePortfolio, openSymbols } from "../domain/portfolio.js";
import type { Account, PortfolioSnapshot, Trade } from "../domain/types.js";
import type { NewsItem, NewsProvider, PriceProvider } from "../providers/types.js";
import { buildDigest } from "../signals/digest.js";
import { generateSignals, resolveThresholds } from "../signals/rules.js";
import type { DigestSummarizer } from "../signals/summarizer.js";
import type { Signal, ThresholdInput } from "../signals/types.js";

export const DEFAULT_NEWS_WINDOW_DAYS = 30;

export interface BookInput {
  accounts: readonly Account[];
  trades: readonly Trade[];
  prices: PriceProvider;
  asOf: string;
}

export async function buildSnapshot(input: BookInput): Promise<PortfolioSnapshot> {
  const symbols = openSymbols(input);
  const quotes = symbols.length === 0 ? [] : await input.prices.getQuotes(symbols, input.asOf);
  return computePortfolio({
    accounts: input.accounts,
    trades: input.trades,
    quotes,
    asOf: input.asOf,
  });
}

export interface DailyDigestInput extends BookInput {
  news: NewsProvider;
  thresholds?: ThresholdInput;
  summarizer?: DigestSummarizer;
  /** Headlines from `asOf` minus this many days through `asOf`, inclusive. */
  newsWindowDays?: number;
}

export interface DailyDigest {
  snapshot: PortfolioSnapshot;
  signals: Signal[];
  news: NewsItem[];
  markdown: string;
}

export async function buildDailyDigest(input: DailyDigestInput): Promise<DailyDigest> {
  const snapshot = await buildSnapshot(input);
  const thresholds = resolveThresholds(input.thresholds);
  const signals = generateSignals(snapshot, thresholds);
  const windowDays = input.newsWindowDays ?? DEFAULT_NEWS_WINDOW_DAYS;
  const since = shiftISODate(input.asOf, -windowDays);
  const symbols = snapshot.bySymbol
    .filter((position) => position.quantity.gt(0))
    .map((position) => position.symbol);
  const news = await input.news.getNews({ symbols, since, until: input.asOf });
  const markdown = buildDigest({
    snapshot,
    signals,
    news,
    thresholds,
    summarizer: input.summarizer,
  });
  return { snapshot, signals, news, markdown };
}
