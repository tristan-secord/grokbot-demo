import { D } from "../portfolio/index.js";
import type { PriceBar } from "./types.js";

/** Latest close compared with the previous close. Not used by portfolio P&L. */
export interface DailyCloseChange {
  date: string;
  previousDate: string;
  close: string;
  previousClose: string;
  /** `close - previousClose`, as a decimal string. */
  change: string;
  /** `change / previousClose`. Null when the previous close is zero. */
  changePercent: string | null;
}

/**
 * Change from the prior bar to the latest bar, sorted by date.
 * Returns null when fewer than two bars are present.
 */
export function dailyCloseChange(bars: readonly PriceBar[]): DailyCloseChange | null {
  if (bars.length < 2) return null;
  const ordered = [...bars].sort((left, right) => (left.date < right.date ? -1 : left.date > right.date ? 1 : 0));
  const previous = ordered[ordered.length - 2];
  const latest = ordered[ordered.length - 1];
  if (previous === undefined || latest === undefined) return null;

  const previousClose = D(previous.close);
  const close = D(latest.close);
  const change = close.minus(previousClose);
  return {
    date: latest.date,
    previousDate: previous.date,
    close: close.toString(),
    previousClose: previousClose.toString(),
    change: change.toString(),
    changePercent: previousClose.isZero() ? null : change.div(previousClose).toString(),
  };
}
