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


const MS_PER_DAY = 86_400_000;

/** Whole calendar days from `priceAsOf` to `asOf` (both YYYY-MM-DD). Null when there is no price date. */
export function priceAgeDays(asOf: string, priceAsOf: string | null): number | null {
  if (priceAsOf === null) {
    return null;
  }
  return Math.round((Date.parse(`${asOf}T00:00:00Z`) - Date.parse(`${priceAsOf}T00:00:00Z`)) / MS_PER_DAY);
}
