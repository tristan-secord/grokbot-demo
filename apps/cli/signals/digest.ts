import type { PortfolioSnapshot, SymbolPosition } from "../../../services/portfolio/index.js";
import { formatMoney, formatPercent, formatQuantity } from "../format.js";
import type { NewsItem } from "../../../services/market-data/index.js";
import type { Signal, SignalThresholds } from "./types.js";
import {
  TemplateSummarizer,
  type DigestContext,
  type DigestHeadlineView,
  type DigestSignalView,
  type DigestSummarizer,
} from "./summarizer.js";

export interface BuildDigestInput {
  snapshot: PortfolioSnapshot;
  signals: readonly Signal[];
  news: readonly NewsItem[];
  thresholds: SignalThresholds;
  /** Defaults to the deterministic template. This is the LLM plug-in point. */
  summarizer?: DigestSummarizer;
}

/** Markdown digest. The summary paragraph is the only part the summarizer writes. */
export function buildDigest(input: BuildDigestInput): string {
  const summarizer = input.summarizer ?? new TemplateSummarizer();
  const context = buildDigestContext(input);
  const summary = summarizer.summarize(context);
  return renderDigest(input.snapshot, context, summary, input.thresholds);
}

export function buildDigestContext(input: BuildDigestInput): DigestContext {
  const { snapshot, thresholds } = input;
  const signals = [...input.signals].map((signal) => toSignalView(signal, snapshot));
  const openPositions = snapshot.bySymbol
    .filter((position) => position.quantity.gt(0))
    .map((position) => ({
      symbol: position.symbol,
      quantity: formatQuantity(position.quantity),
      averageCost: formatMoney(position.averageCost),
      price: position.marketPrice ? formatMoney(position.marketPrice) : "—",
      marketValue: formatMoney(position.marketValue),
      allocation: position.allocation ? formatPercent(position.allocation) : "—",
      unrealizedPnl: formatMoney(position.unrealizedPnl, { signed: true }),
      unrealizedReturn:
        position.unrealizedReturn === null
          ? "—"
          : formatPercent(position.unrealizedReturn, { signed: true }),
      realizedPnl: formatMoney(position.realizedPnl, { signed: true }),
    }));

  return {
    asOf: snapshot.asOf,
    currency: snapshot.currency,
    portfolioValue: formatMoney(snapshot.totals.marketValue),
    totalPnl: formatMoney(snapshot.totals.totalPnl, { signed: true }),
    realizedPnl: formatMoney(snapshot.totals.realizedPnl, { signed: true }),
    unrealizedPnl: formatMoney(snapshot.totals.unrealizedPnl, { signed: true }),
    thresholds: {
      takeProfitGain: thresholds.takeProfitGain.toString(),
      reviewLoss: thresholds.reviewLoss.toString(),
      concentration: thresholds.concentration.toString(),
    },
    signals,
    openPositions,
    headlines: [...input.news]
      .sort(compareNews)
      .map((item) => ({
        publishedAt: item.publishedAt,
        source: item.source,
        symbols: [...item.symbols],
        headline: item.headline,
        summary: item.summary,
      })),
  };
}

function toSignalView(signal: Signal, snapshot: PortfolioSnapshot): DigestSignalView {
  const position = snapshot.bySymbol.find((row) => row.symbol === signal.symbol);
  if (!position) {
    throw new Error(`Signal ${signal.id} does not match a position.`);
  }
  return {
    kind: signal.kind,
    symbol: signal.symbol,
    clause: signalClause(signal),
    detail: signalDetail(signal, position, snapshot),
    measured: signal.measured.toString(),
    threshold: signal.threshold.toString(),
  };
}

function signalClause(signal: Signal): string {
  switch (signal.kind) {
    case "take_profit":
      return `consider taking profit in ${signal.symbol}`;
    case "review_loss":
      return `review ${signal.symbol}`;
    case "concentration":
      return `${signal.symbol} is above the ${formatPercent(signal.threshold)} concentration limit`;
    default: {
      const exhaustive: never = signal.kind;
      return exhaustive;
    }
  }
}

function signalDetail(
  signal: Signal,
  position: SymbolPosition,
  snapshot: PortfolioSnapshot,
): string {
  switch (signal.kind) {
    case "take_profit":
      return `**${position.symbol}** is up ${formatPercent(signal.measured)} from an average cost of ${formatMoney(position.averageCost)} (unrealized ${formatMoney(position.unrealizedPnl, { signed: true })} on ${formatQuantity(position.quantity)} shares).`;
    case "review_loss":
      return `**${position.symbol}** is down ${formatPercent(signal.measured.abs())} from an average cost of ${formatMoney(position.averageCost)} (unrealized ${formatMoney(position.unrealizedPnl, { signed: true })} on ${formatQuantity(position.quantity)} shares).`;
    case "concentration":
      return `**${position.symbol}** is ${formatPercent(signal.measured)} of the portfolio (${formatMoney(position.marketValue)} of ${formatMoney(snapshot.totals.marketValue)}).`;
    default: {
      const exhaustive: never = signal.kind;
      return exhaustive;
    }
  }
}

function renderDigest(
  snapshot: PortfolioSnapshot,
  context: DigestContext,
  summary: string,
  thresholds: SignalThresholds,
): string {
  const sections = [
    "# Daily portfolio digest",
    "",
    priceIntro(snapshot),
    "",
    "## Summary",
    "",
    summary.trim(),
    "",
    "## Signals",
    "",
    renderSignals(context),
    "",
    "## Positions",
    "",
    renderPositions(context),
    "",
    ...renderRealized(snapshot),
    "## Headlines",
    "",
    renderHeadlines(context.headlines),
    "",
    "## Notes",
    "",
    notes(thresholds),
    "",
  ];
  return sections.join("\n");
}

function priceIntro(snapshot: PortfolioSnapshot): string {
  const stale = snapshot.bySymbol.filter(
    (position) =>
      position.quantity.gt(0) &&
      position.priceAsOf !== null &&
      position.priceAsOf !== snapshot.asOf,
  );
  if (stale.length === 0) {
    return `As of ${snapshot.asOf}. Prices are the closes on that date. Currency ${snapshot.currency}.`;
  }
  const listed = stale
    .map((position) => `${position.symbol} ${position.priceAsOf ?? ""}`.trim())
    .join(", ");
  return `As of ${snapshot.asOf}. Latest closes on or before that date: ${listed}. Currency ${snapshot.currency}.`;
}

function renderSignals(context: DigestContext): string {
  if (context.signals.length === 0) {
    return "None.";
  }
  const groups: Array<{ kind: DigestSignalView["kind"]; title: string }> = [
    { kind: "take_profit", title: "Consider taking profit" },
    { kind: "review_loss", title: "Review losses" },
    { kind: "concentration", title: "Concentration" },
  ];
  const blocks: string[] = [];
  for (const group of groups) {
    const rows = context.signals.filter((signal) => signal.kind === group.kind);
    if (rows.length === 0) continue;
    blocks.push(`### ${group.title}`, "", ...rows.map((signal) => `- ${signal.detail}`), "");
  }
  return blocks.join("\n").trimEnd();
}

function renderPositions(context: DigestContext): string {
  if (context.openPositions.length === 0) {
    return "No open positions.";
  }
  const header = "| Symbol | Qty | Avg cost | Price | Market value | Alloc | Unrealized | Return |";
  const rule = "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |";
  const rows = context.openPositions.map(
    (position) =>
      `| ${position.symbol} | ${position.quantity} | ${position.averageCost} | ${position.price} | ${position.marketValue} | ${position.allocation} | ${position.unrealizedPnl} | ${position.unrealizedReturn} |`,
  );
  return [header, rule, ...rows].join("\n");
}

function renderRealized(snapshot: PortfolioSnapshot): string[] {
  const rows = snapshot.bySymbol.filter((position) => !position.realizedPnl.isZero());
  if (rows.length === 0) {
    return [];
  }
  const lines = rows.map((position) => {
    const status = position.quantity.gt(0)
      ? `${formatQuantity(position.quantity)} shares still open`
      : "position closed";
    return `- **${position.symbol}**: ${formatMoney(position.realizedPnl, { signed: true })} realized, ${status}.`;
  });
  return ["## Realized P&L", "", ...lines, ""];
}

function renderHeadlines(headlines: readonly DigestHeadlineView[]): string {
  if (headlines.length === 0) {
    return "No recent headlines.";
  }
  return headlines
    .map((item) => {
      const symbols = item.symbols.length > 0 ? item.symbols.join(", ") : "Market";
      return `- ${item.publishedAt} · ${item.source} · ${symbols} · ${item.headline}`;
    })
    .join("\n");
}

function notes(thresholds: SignalThresholds): string {
  const gain = formatPercent(thresholds.takeProfitGain, { signed: true });
  const loss = formatPercent(thresholds.reviewLoss.neg(), { signed: true });
  const weight = formatPercent(thresholds.concentration);
  return [
    "Cost basis is average cost, tracked per account and symbol, then blended for the portfolio view. Buy fees add to cost basis. Sell fees reduce proceeds. A sale does not change the average cost of the shares that remain.",
    `Rules, evaluated on unrounded figures: take profit at or above ${gain} versus average cost; review a loss at or below ${loss}; flag a symbol at or above ${weight} of portfolio value.`,
    "Portfolio value is the market value of open positions and does not include cash. Splits, dividends, and currencies other than USD are outside this version.",
    "The summary is the only section a language model should replace. Implement DigestSummarizer and pass it to buildDigest. Signal selection and the figures in this digest stay in the deterministic code.",
  ].join("\n\n");
}

function compareNews(left: NewsItem, right: NewsItem): number {
  if (left.publishedAt !== right.publishedAt) {
    return left.publishedAt < right.publishedAt ? 1 : -1;
  }
  return left.id < right.id ? -1 : left.id > right.id ? 1 : 0;
}
