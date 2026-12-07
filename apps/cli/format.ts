import { Decimal } from "../../services/portfolio/index.js";

export function formatMoney(value: Decimal, options?: { signed?: boolean }): string {
  // Half away from zero to whole cents (decimal.js ROUND_HALF_UP rounds ties
  // away from zero), so a loss and a gain of the same size show the same digits.
  const rounded = value.toDecimalPlaces(2, Decimal.ROUND_HALF_UP);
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

