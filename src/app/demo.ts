import { FixtureNewsProvider } from "../providers/fixture/newsProvider.js";
import { FixturePriceProvider } from "../providers/fixture/priceProvider.js";
import { DEMO_AS_OF, loadDemoBook } from "../providers/fixture/data.js";
import type { DailyDigest } from "./service.js";
import { buildDailyDigest, buildSnapshot } from "./service.js";
import type { PortfolioSnapshot } from "../domain/types.js";
import type { DigestSummarizer } from "../signals/summarizer.js";
import type { ThresholdInput } from "../signals/types.js";

export async function loadDemoSnapshot(asOf: string = DEMO_AS_OF): Promise<PortfolioSnapshot> {
  const book = loadDemoBook();
  return buildSnapshot({
    accounts: book.accounts,
    trades: book.trades,
    prices: new FixturePriceProvider(),
    asOf,
  });
}

export async function loadDemoDigest(options?: {
  asOf?: string;
  thresholds?: ThresholdInput;
  summarizer?: DigestSummarizer;
}): Promise<DailyDigest> {
  const book = loadDemoBook();
  return buildDailyDigest({
    accounts: book.accounts,
    trades: book.trades,
    prices: new FixturePriceProvider(),
    news: new FixtureNewsProvider(),
    asOf: options?.asOf ?? DEMO_AS_OF,
    thresholds: options?.thresholds,
    summarizer: options?.summarizer,
  });
}
