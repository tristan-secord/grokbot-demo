import type { SignalKind } from "./types.js";

export interface DigestSignalView {
  kind: SignalKind;
  symbol: string;
  /** Short clause used in the summary sentence, with no trailing period. */
  clause: string;
  /** One-sentence bullet. The structured digest prints this unchanged. */
  detail: string;
  /** Decimal fraction. A loss is negative. */
  measured: string;
  /** Positive decimal fraction from the rule that fired. */
  threshold: string;
}

export interface DigestPositionView {
  symbol: string;
  quantity: string;
  averageCost: string;
  price: string;
  marketValue: string;
  allocation: string;
  unrealizedPnl: string;
  unrealizedReturn: string;
  realizedPnl: string;
}

export interface DigestHeadlineView {
  publishedAt: string;
  source: string;
  symbols: string[];
  headline: string;
  summary: string;
}

/**
 * Everything the narrative needs, already computed.
 * Money fields are display strings. `measured` and `threshold` are plain decimal fractions.
 */
export interface DigestContext {
  asOf: string;
  currency: string;
  portfolioValue: string;
  totalPnl: string;
  realizedPnl: string;
  unrealizedPnl: string;
  thresholds: {
    takeProfitGain: string;
    reviewLoss: string;
    concentration: string;
  };
  signals: DigestSignalView[];
  openPositions: DigestPositionView[];
  headlines: DigestHeadlineView[];
}

/**
 * Writes the digest's summary paragraph and nothing else.
 *
 * `TemplateSummarizer` is deterministic. A later LLM integration should implement
 * this interface and be passed to `buildDigest`. Signal selection, positions, and
 * P&L stay in the domain code either way. Return plain text, without a heading.
 */
export interface DigestSummarizer {
  summarize(context: DigestContext): string;
}

export class TemplateSummarizer implements DigestSummarizer {
  summarize(context: DigestContext): string {
    const totals = `Portfolio value is ${context.portfolioValue}. Total P&L is ${context.totalPnl} (realized ${context.realizedPnl}, unrealized ${context.unrealizedPnl}).`;
    if (context.signals.length === 0) {
      return `${totals} No rule-based signals fired.`;
    }
    const noun = context.signals.length === 1 ? "signal" : "signals";
    const clauses = joinClauses(context.signals.map((signal) => signal.clause));
    return `${totals} ${context.signals.length} ${noun} fired: ${clauses}.`;
  }
}

function joinClauses(clauses: string[]): string {
  if (clauses.length <= 1) {
    return clauses[0] ?? "";
  }
  if (clauses.length === 2) {
    return `${clauses[0]} and ${clauses[1]}`;
  }
  const head = clauses.slice(0, -1).join(", ");
  return `${head}, and ${clauses[clauses.length - 1]}`;
}
