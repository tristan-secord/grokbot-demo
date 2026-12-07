import type { Decimal } from "../../services/portfolio/index.js";

export function formatMoney(value: Decimal, options?: { signed?: boolean }): string {
  // Half-up to whole cents.
  const rounded = value.times(100).plus(0.5).floor().div(100);
  const negative = rounded.isNeg() && !rounded.isZero();
  const positive = Boolean(options?.signed) && rounded.gt(0);
  const [whole, fraction] = rounded.abs().toFixed(2).split(".");
  const withCommas = (whole ?? "0").replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const sign = negative ? "-" : positive ? "+" : "";
  return `${sign}$${withCommas}.${fraction ?? "00"}`;
}

/** Whole days as `<n>d`, or an em dash when the position has no price. */
export function formatPriceAge(days: number | null): string {
  if (days === null) {
    return "—";
  }
  return `${days}d`;
}

export function formatQuantity(value: Decimal): string {
  if (value.isInteger()) {
    return value.toFixed(0);
  }
  return value.toFixed(8).replace(/\.?0+$/, "");
}

export function formatPercent(
  fraction: Decimal,
  options?: { digits?: number; signed?: boolean },
): string {
  const digits = options?.digits ?? 1;
  const percent = fraction.times(100).toDecimalPlaces(digits);
  const negative = percent.isNeg() && !percent.isZero();
  const positive = Boolean(options?.signed) && percent.gt(0);
  const sign = negative ? "-" : positive ? "+" : "";
  return `${sign}${percent.abs().toFixed(digits)}%`;
}

