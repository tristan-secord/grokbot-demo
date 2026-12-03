import { assertISODate } from "../../domain/dates.js";
import { NoPriceError, ValidationError } from "../../domain/errors.js";
import type { Quote } from "../../domain/types.js";
import type { PriceBar, PriceProvider } from "../types.js";
import { demoPriceHistory } from "./data.js";

export class FixturePriceProvider implements PriceProvider {
  private readonly history: Readonly<Record<string, readonly PriceBar[]>>;

  constructor(history: Readonly<Record<string, readonly PriceBar[]>> = demoPriceHistory) {
    this.history = validateHistory(history);
  }

  async getQuotes(symbols: readonly string[], asOf?: string): Promise<Quote[]> {
    const date = asOf === undefined ? undefined : assertISODate(asOf, "asOf");
    return symbols.map((symbol) => this.quoteFor(symbol, date));
  }

  async getHistory(symbol: string): Promise<PriceBar[]> {
    return this.barsFor(symbol).map((bar) => ({ ...bar }));
  }

  private quoteFor(symbol: string, asOf: string | undefined): Quote {
    const normalized = normalizeSymbol(symbol);
    const bars = this.barsFor(normalized);
    const eligible = asOf === undefined ? bars : bars.filter((bar) => bar.date <= asOf);
    const bar = eligible[eligible.length - 1];
    if (!bar) {
      throw new NoPriceError(normalized, asOf);
    }
    return {
      symbol: normalized,
      price: bar.close,
      asOf: bar.date,
      currency: "USD",
    };
  }

  private barsFor(symbol: string): PriceBar[] {
    const bars = this.history[normalizeSymbol(symbol)];
    if (!bars) {
      throw new NoPriceError(normalizeSymbol(symbol));
    }
    return [...bars].sort((left, right) => (left.date < right.date ? -1 : left.date > right.date ? 1 : 0));
  }
}

function validateHistory(
  history: Readonly<Record<string, readonly PriceBar[]>>,
): Readonly<Record<string, readonly PriceBar[]>> {
  const copy: Record<string, PriceBar[]> = {};
  for (const [symbol, bars] of Object.entries(history)) {
    const normalized = normalizeSymbol(symbol);
    if (copy[normalized]) {
      throw new ValidationError(`Duplicate price history for ${normalized}.`);
    }
    const seen = new Set<string>();
    copy[normalized] = bars.map((bar) => {
      const date = assertISODate(bar.date, `${normalized} price date`);
      if (seen.has(date)) {
        throw new ValidationError(`Duplicate price date ${date} for ${normalized}.`);
      }
      seen.add(date);
      if (typeof bar.close !== "string" || bar.close.trim() === "") {
        throw new ValidationError(`Price for ${normalized} on ${date} is missing.`);
      }
      return { date, close: bar.close.trim() };
    });
  }
  return copy;
}

function normalizeSymbol(symbol: string): string {
  return symbol.trim().toUpperCase();
}
