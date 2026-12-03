import { D } from "../domain/decimal.js";
import { ValidationError } from "../domain/errors.js";
import type { PortfolioSnapshot } from "../domain/types.js";
import {
  DEFAULT_THRESHOLD_INPUT,
  type Signal,
  type SignalThresholds,
  type ThresholdInput,
} from "./types.js";

const KIND_ORDER = {
  take_profit: 0,
  review_loss: 1,
  concentration: 2,
} as const;

/**
 * Rule-based signals on blended symbol positions.
 *
 * - Take profit when unrealized return is at least the gain threshold.
 * - Review when unrealized return is at most the negative of the loss threshold.
 * - Flag concentration when the symbol's weight is at least the concentration threshold.
 *
 * Comparisons use full decimal precision, not the rounded percents shown in the digest.
 * Flat positions are skipped. Return rules need a positive remaining cost basis.
 * A symbol can carry a P&L signal and a concentration signal at the same time.
 */
export function generateSignals(
  snapshot: PortfolioSnapshot,
  thresholds: SignalThresholds = resolveThresholds(),
): Signal[] {
  const signals: Signal[] = [];

  for (const position of snapshot.bySymbol) {
    if (!position.quantity.gt(0)) {
      continue;
    }

    if (
      position.unrealizedReturn !== null &&
      position.unrealizedReturn.gte(thresholds.takeProfitGain)
    ) {
      signals.push({
        id: `take_profit:${position.symbol}`,
        kind: "take_profit",
        symbol: position.symbol,
        measured: position.unrealizedReturn,
        threshold: thresholds.takeProfitGain,
      });
    }

    if (
      position.unrealizedReturn !== null &&
      position.unrealizedReturn.lte(thresholds.reviewLoss.neg())
    ) {
      signals.push({
        id: `review_loss:${position.symbol}`,
        kind: "review_loss",
        symbol: position.symbol,
        measured: position.unrealizedReturn,
        threshold: thresholds.reviewLoss,
      });
    }

    if (
      position.allocation !== null &&
      position.allocation.gte(thresholds.concentration)
    ) {
      signals.push({
        id: `concentration:${position.symbol}`,
        kind: "concentration",
        symbol: position.symbol,
        measured: position.allocation,
        threshold: thresholds.concentration,
      });
    }
  }

  signals.sort((left, right) => {
    const byKind = KIND_ORDER[left.kind] - KIND_ORDER[right.kind];
    return byKind === 0 ? (left.symbol < right.symbol ? -1 : left.symbol > right.symbol ? 1 : 0) : byKind;
  });
  return signals;
}

export function resolveThresholds(input: ThresholdInput = {}): SignalThresholds {
  return {
    takeProfitGain: parseThreshold(
      input.takeProfitGain ?? DEFAULT_THRESHOLD_INPUT.takeProfitGain,
      "takeProfitGain",
      false,
    ),
    reviewLoss: parseThreshold(
      input.reviewLoss ?? DEFAULT_THRESHOLD_INPUT.reviewLoss,
      "reviewLoss",
      false,
    ),
    concentration: parseThreshold(
      input.concentration ?? DEFAULT_THRESHOLD_INPUT.concentration,
      "concentration",
      true,
    ),
  };
}

function parseThreshold(value: string, label: string, capAtOne: boolean): ReturnType<typeof D> {
  let parsed: ReturnType<typeof D>;
  try {
    parsed = D(value);
  } catch {
    throw new ValidationError(`${label} is not a valid number: ${value}.`);
  }
  if (!parsed.isFinite() || !parsed.gt(0)) {
    throw new ValidationError(`${label} must be greater than 0.`);
  }
  if (capAtOne && parsed.gt(1)) {
    throw new ValidationError(`${label} must be at most 1.`);
  }
  return parsed;
}
