export { D, Decimal } from "./domain/decimal.js";
export {
  InsufficientSharesError,
  NoPriceError,
  PortfolioError,
  ValidationError,
} from "./domain/errors.js";
export { assertISODate, shiftISODate } from "./domain/dates.js";
export { computePortfolio, openSymbols } from "./domain/portfolio.js";
export type {
  Account,
  PortfolioSnapshot,
  Position,
  Quote,
  SymbolPosition,
  Trade,
  TradeSide,
} from "./domain/types.js";

export type { NewsItem, NewsProvider, NewsQuery, PriceBar, PriceProvider } from "./providers/types.js";
export { DEMO_AS_OF, loadDemoBook } from "./providers/fixture/data.js";
export { FixturePriceProvider } from "./providers/fixture/priceProvider.js";
export { FixtureNewsProvider, selectNews } from "./providers/fixture/newsProvider.js";

export { generateSignals, resolveThresholds } from "./signals/rules.js";
export { DEFAULT_THRESHOLD_INPUT } from "./signals/types.js";
export type { Signal, SignalKind, SignalThresholds, ThresholdInput } from "./signals/types.js";
export { buildDigest, buildDigestContext } from "./signals/digest.js";
export { TemplateSummarizer } from "./signals/summarizer.js";
export type { DigestContext, DigestSummarizer } from "./signals/summarizer.js";

export { buildDailyDigest, buildSnapshot, DEFAULT_NEWS_WINDOW_DAYS } from "./app/service.js";
export { loadDemoDigest, loadDemoSnapshot } from "./app/demo.js";
