import { Decimal } from "decimal.js";

// Base-10 arithmetic so money and share quantities do not pick up binary
// float error. Display rounding is half-up and happens only in the formatter.
Decimal.set({
  precision: 40,
  rounding: Decimal.ROUND_HALF_UP,
});

export { Decimal };

export function D(value: Decimal.Value): Decimal {
  return new Decimal(value);
}

export function sumDecimal(values: readonly Decimal[]): Decimal {
  return values.reduce((total, value) => total.plus(value), new Decimal(0));
}
