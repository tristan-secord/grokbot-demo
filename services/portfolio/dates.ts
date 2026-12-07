import { ValidationError } from "./errors.js";

const ISO_DATE = /^(\d{4})-(\d{2})-(\d{2})$/;

/** Validate a calendar date. Trade dates and valuation dates are YYYY-MM-DD. */
export function assertISODate(value: string, label: string): string {
  const match = ISO_DATE.exec(value);
  if (!match) {
    throw new ValidationError(`${label} must be YYYY-MM-DD, got ${JSON.stringify(value)}.`);
  }
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const date = new Date(Date.UTC(year, month - 1, day));
  if (
    date.getUTCFullYear() !== year ||
    date.getUTCMonth() !== month - 1 ||
    date.getUTCDate() !== day
  ) {
    throw new ValidationError(`${label} is not a real calendar date: ${value}.`);
  }
  return value;
}

/** Shift a validated YYYY-MM-DD date by a whole number of calendar days. */
export function shiftISODate(isoDate: string, days: number): string {
  if (!Number.isInteger(days)) {
    throw new ValidationError(`Day offset must be a whole number, got ${String(days)}.`);
  }
  const validated = assertISODate(isoDate, "date");
  const year = Number(validated.slice(0, 4));
  const month = Number(validated.slice(5, 7));
  const dayOfMonth = Number(validated.slice(8, 10));
  const shifted = new Date(Date.UTC(year, month - 1, dayOfMonth));
  shifted.setUTCDate(shifted.getUTCDate() + days);
  const yearText = shifted.getUTCFullYear().toString().padStart(4, "0");
  const monthText = (shifted.getUTCMonth() + 1).toString().padStart(2, "0");
  const dayText = shifted.getUTCDate().toString().padStart(2, "0");
  return `${yearText}-${monthText}-${dayText}`;
}

/** Whole calendar days from `from` to `to`, both YYYY-MM-DD. Negative when `to` is earlier. */
export function daysBetweenISODates(from: string, to: string): number {
  const toUtcDay = (value: string, label: string): number => {
    const validated = assertISODate(value, label);
    return Date.UTC(
      Number(validated.slice(0, 4)),
      Number(validated.slice(5, 7)) - 1,
      Number(validated.slice(8, 10)),
    );
  };
  return Math.round((toUtcDay(to, "to") - toUtcDay(from, "from")) / 86_400_000);
}
