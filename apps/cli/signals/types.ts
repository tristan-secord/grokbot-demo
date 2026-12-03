import type { Decimal } from "../../../services/portfolio/index.js";

export type SignalKind = "take_profit" | "review_loss" | "concentration";

export interface SignalThresholds {
  /** Fire when unrealized return is at least this fraction. "0.20" means +20%. */
  takeProfitGain: Decimal;
  /** Fire when unrealized return is at most the negative of this fraction. "0.15" means -15%. */
  reviewLoss: Decimal;
  /** Fire when the symbol's market value is at least this fraction of the portfolio. */
  concentration: Decimal;
}

export interface ThresholdInput {
  takeProfitGain?: string;
  reviewLoss?: string;
  concentration?: string;
}

export interface Signal {
  /** Stable id, `${kind}:${symbol}`. */
  id: string;
  kind: SignalKind;
  symbol: string;
  /** Unrealized return, or portfolio weight. A loss is negative. */
  measured: Decimal;
  /** Positive fraction from the threshold that fired. */
  threshold: Decimal;
}

export const DEFAULT_THRESHOLD_INPUT = {
  takeProfitGain: "0.20",
  reviewLoss: "0.15",
  concentration: "0.40",
} as const;
