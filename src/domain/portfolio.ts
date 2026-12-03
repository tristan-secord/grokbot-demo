import { applyTrade, emptyLot, type AppliedTrade, type LotState } from "./averageCost.js";
import { assertISODate } from "./dates.js";
import { D, sumDecimal, type Decimal } from "./decimal.js";
import { NoPriceError, ValidationError } from "./errors.js";
import type {
  Account,
  PortfolioSnapshot,
  Position,
  Quote,
  SymbolPosition,
  Trade,
  TradeSide,
} from "./types.js";

const KEY_SEP = "\u0000";

export interface ComputePortfolioInput {
  accounts: readonly Account[];
  trades: readonly Trade[];
  quotes: readonly Quote[];
  /** Include trades on this date. Later trades stay in the book and are not applied. */
  asOf: string;
}

interface NormalizedTrade extends AppliedTrade {
  executedAt: string;
}

interface PricedQuote {
  symbol: string;
  price: Decimal;
  asOf: string;
  currency: string;
}

/**
 * Value a book on `asOf` with the average-cost method.
 *
 * Positions are tracked per account and symbol, then rolled up. Portfolio value
 * is the market value of open positions and does not include cash. Flat
 * positions remain in the result so their realized P&L stays visible.
 * Open positions require a quote dated on or before `asOf`.
 */
export function computePortfolio(input: ComputePortfolioInput): PortfolioSnapshot {
  const prepared = prepare(input);
  const lots = applyLots(prepared.trades);
  return valueLots(prepared, lots);
}

/** Symbols with a positive quantity on `asOf`, in ascending order. */
export function openSymbols(input: Omit<ComputePortfolioInput, "quotes">): string[] {
  const prepared = prepare({ ...input, quotes: [] });
  const lots = applyLots(prepared.trades);
  const symbols = new Set<string>();
  for (const [key, lot] of lots) {
    if (lot.quantity.gt(0)) {
      symbols.add(symbolFromKey(key));
    }
  }
  return [...symbols].sort(compareText);
}

function prepare(input: ComputePortfolioInput): {
  asOf: string;
  currency: "USD";
  accounts: Map<string, Account>;
  trades: NormalizedTrade[];
  quotes: Map<string, PricedQuote>;
} {
  const asOf = assertISODate(input.asOf, "asOf");
  const accounts = validateAccounts(input.accounts);
  const currency = "USD" as const;
  const trades = normalizeTrades(input.trades, accounts, asOf);
  const quotes = normalizeQuotes(input.quotes, asOf, currency);
  return { asOf, currency, accounts, trades, quotes };
}

function applyLots(trades: readonly NormalizedTrade[]): Map<string, LotState> {
  const lots = new Map<string, LotState>();
  for (const trade of trades) {
    const key = positionKey(trade.accountId, trade.symbol);
    const current = lots.get(key) ?? emptyLot();
    lots.set(key, applyTrade(current, trade));
  }
  return lots;
}

function valueLots(
  prepared: ReturnType<typeof prepare>,
  lots: Map<string, LotState>,
): PortfolioSnapshot {
  const unallocated: Array<Omit<Position, "allocation">> = [];

  for (const [key, lot] of lots) {
    const accountId = accountFromKey(key);
    const symbol = symbolFromKey(key);
    const account = prepared.accounts.get(accountId);
    if (!account) {
      throw new ValidationError(`Unknown account ${accountId}.`);
    }
    const quote = prepared.quotes.get(symbol) ?? null;
    if (lot.quantity.gt(0) && !quote) {
      throw new NoPriceError(symbol, prepared.asOf);
    }

    const marketPrice = quote?.price ?? null;
    const marketValue = marketPrice ? lot.quantity.times(marketPrice) : D(0);
    const unrealizedPnl = marketPrice ? marketValue.minus(lot.costBasis) : D(0);
    unallocated.push({
      accountId,
      accountName: account.name,
      symbol,
      quantity: lot.quantity,
      averageCost: lot.quantity.isZero() ? D(0) : lot.costBasis.div(lot.quantity),
      costBasis: lot.costBasis,
      realizedPnl: lot.realizedPnl,
      marketPrice,
      priceAsOf: quote?.asOf ?? null,
      marketValue,
      unrealizedPnl,
      unrealizedReturn: returnFraction(unrealizedPnl, lot.costBasis),
    });
  }

  unallocated.sort((left, right) => {
    const bySymbol = compareText(left.symbol, right.symbol);
    return bySymbol === 0 ? compareText(left.accountId, right.accountId) : bySymbol;
  });

  const totals = {
    marketValue: sumDecimal(unallocated.map((position) => position.marketValue)),
    costBasis: sumDecimal(unallocated.map((position) => position.costBasis)),
    realizedPnl: sumDecimal(unallocated.map((position) => position.realizedPnl)),
    unrealizedPnl: sumDecimal(unallocated.map((position) => position.unrealizedPnl)),
    totalPnl: D(0),
  };
  totals.totalPnl = totals.realizedPnl.plus(totals.unrealizedPnl);

  const positions: Position[] = unallocated.map((position) => ({
    ...position,
    allocation: allocationOf(position.quantity, position.marketValue, totals.marketValue),
  }));

  return {
    asOf: prepared.asOf,
    currency: prepared.currency,
    positions,
    bySymbol: rollupSymbols(positions, totals.marketValue),
    totals,
  };
}

function rollupSymbols(positions: readonly Position[], portfolioValue: Decimal): SymbolPosition[] {
  const groups = new Map<string, Position[]>();
  for (const position of positions) {
    const group = groups.get(position.symbol);
    if (group) {
      group.push(position);
    } else {
      groups.set(position.symbol, [position]);
    }
  }

  const rows: SymbolPosition[] = [];
  for (const [symbol, group] of groups) {
    const prices = new Set(group.map((position) => position.marketPrice?.toString() ?? ""));
    if (prices.size > 1) {
      throw new ValidationError(`Conflicting prices for ${symbol}.`);
    }
    const quantity = sumDecimal(group.map((position) => position.quantity));
    const costBasis = sumDecimal(group.map((position) => position.costBasis));
    const marketValue = sumDecimal(group.map((position) => position.marketValue));
    const unrealizedPnl = sumDecimal(group.map((position) => position.unrealizedPnl));
    const priced = group.find((position) => position.marketPrice !== null);
    rows.push({
      symbol,
      accountIds: group.map((position) => position.accountId).sort(compareText),
      quantity,
      averageCost: quantity.isZero() ? D(0) : costBasis.div(quantity),
      costBasis,
      realizedPnl: sumDecimal(group.map((position) => position.realizedPnl)),
      marketPrice: priced?.marketPrice ?? null,
      priceAsOf: priced?.priceAsOf ?? null,
      marketValue,
      unrealizedPnl,
      unrealizedReturn: returnFraction(unrealizedPnl, costBasis),
      allocation: allocationOf(quantity, marketValue, portfolioValue),
    });
  }

  rows.sort((left, right) => compareText(left.symbol, right.symbol));
  return rows;
}

function returnFraction(unrealizedPnl: Decimal, costBasis: Decimal): Decimal | null {
  if (!costBasis.gt(0)) {
    return null;
  }
  return unrealizedPnl.div(costBasis);
}

function allocationOf(quantity: Decimal, marketValue: Decimal, portfolioValue: Decimal): Decimal | null {
  if (!quantity.gt(0) || !portfolioValue.gt(0)) {
    return null;
  }
  return marketValue.div(portfolioValue);
}

function validateAccounts(accounts: readonly Account[]): Map<string, Account> {
  const byId = new Map<string, Account>();
  for (const account of accounts) {
    const id = requiredToken(account.id, "Account id");
    const name = requiredText(account.name, "Account name");
    if (account.currency !== "USD") {
      throw new ValidationError(
        `Account ${id} uses ${String(account.currency)}. Only USD accounts are supported.`,
      );
    }
    if (byId.has(id)) {
      throw new ValidationError(`Duplicate account id ${id}.`);
    }
    byId.set(id, { id, name, currency: "USD" });
  }
  return byId;
}

function normalizeTrades(
  trades: readonly Trade[],
  accounts: Map<string, Account>,
  asOf: string,
): NormalizedTrade[] {
  const seen = new Set<string>();
  const normalized: NormalizedTrade[] = [];

  for (const trade of trades) {
    const id = requiredToken(trade.id, "Trade id");
    if (seen.has(id)) {
      throw new ValidationError(`Duplicate trade id ${id}.`);
    }
    seen.add(id);

    const accountId = requiredToken(trade.accountId, `Trade ${id} accountId`);
    if (!accounts.has(accountId)) {
      throw new ValidationError(`Trade ${id} references unknown account ${accountId}.`);
    }

    const side = parseSide(trade.side, id);
    const quantity = parseAmount(trade.quantity, `Trade ${id} quantity`, "positive");
    const price = parseAmount(trade.price, `Trade ${id} price`, "positive");
    const fee = parseAmount(trade.fee, `Trade ${id} fee`, "non-negative");
    const executedAt = assertISODate(trade.executedAt, `Trade ${id} executedAt`);
    const symbol = normalizeSymbol(trade.symbol, `Trade ${id} symbol`);

    normalized.push({
      id,
      accountId,
      symbol,
      side,
      quantity,
      price,
      fee,
      executedAt,
    });
  }

  return normalized
    .filter((trade) => trade.executedAt <= asOf)
    .sort((left, right) => {
      const byDate = compareText(left.executedAt, right.executedAt);
      return byDate === 0 ? compareText(left.id, right.id) : byDate;
    });
}

function normalizeQuotes(
  quotes: readonly Quote[],
  asOf: string,
  currency: "USD",
): Map<string, PricedQuote> {
  const bySymbol = new Map<string, PricedQuote>();
  for (const quote of quotes) {
    const symbol = normalizeSymbol(quote.symbol, "Quote symbol");
    if (bySymbol.has(symbol)) {
      throw new ValidationError(`Duplicate quote for ${symbol}.`);
    }
    if (quote.currency !== currency) {
      throw new ValidationError(
        `Quote for ${symbol} is in ${String(quote.currency)}. The book is ${currency}.`,
      );
    }
    const quoteAsOf = assertISODate(quote.asOf, `Quote ${symbol} asOf`);
    if (quoteAsOf > asOf) {
      throw new ValidationError(
        `Quote for ${symbol} is dated ${quoteAsOf}, which is after the valuation date ${asOf}.`,
      );
    }
    bySymbol.set(symbol, {
      symbol,
      price: parseAmount(quote.price, `Quote ${symbol} price`, "positive"),
      asOf: quoteAsOf,
      currency,
    });
  }
  return bySymbol;
}

function parseSide(value: unknown, tradeId: string): TradeSide {
  if (value === "buy" || value === "sell") {
    return value;
  }
  throw new ValidationError(`Trade ${tradeId} side must be buy or sell.`);
}

function parseAmount(value: unknown, label: string, sign: "positive" | "non-negative"): Decimal {
  if (typeof value !== "string" || value.trim() === "") {
    throw new ValidationError(`${label} must be a decimal string.`);
  }
  let parsed: Decimal;
  try {
    parsed = D(value.trim());
  } catch {
    throw new ValidationError(`${label} is not a valid number: ${value}.`);
  }
  if (!parsed.isFinite()) {
    throw new ValidationError(`${label} must be a finite number.`);
  }
  if (sign === "positive" && !parsed.gt(0)) {
    throw new ValidationError(`${label} must be greater than 0.`);
  }
  if (sign === "non-negative" && parsed.isNeg()) {
    throw new ValidationError(`${label} must be zero or greater.`);
  }
  return parsed;
}

function normalizeSymbol(value: unknown, label: string): string {
  if (typeof value !== "string") {
    throw new ValidationError(`${label} is required.`);
  }
  const symbol = value.trim().toUpperCase();
  if (!/^[A-Z][A-Z0-9.]{0,9}$/.test(symbol)) {
    throw new ValidationError(
      `${label} must be 1 to 10 characters (letters, digits, or a dot), got ${JSON.stringify(value)}.`,
    );
  }
  return symbol;
}

function requiredToken(value: unknown, label: string): string {
  if (typeof value !== "string") {
    throw new ValidationError(`${label} is required.`);
  }
  const token = value.trim();
  if (token === "" || /\s/.test(token) || token.length > 64) {
    throw new ValidationError(`${label} must be 1 to 64 characters without whitespace.`);
  }
  return token;
}

function requiredText(value: unknown, label: string): string {
  if (typeof value !== "string" || value.trim() === "") {
    throw new ValidationError(`${label} is required.`);
  }
  return value.trim();
}

function positionKey(accountId: string, symbol: string): string {
  return `${accountId}${KEY_SEP}${symbol}`;
}

function accountFromKey(key: string): string {
  const accountId = key.split(KEY_SEP)[0];
  if (!accountId) {
    throw new Error("Internal error: blank position key.");
  }
  return accountId;
}

function symbolFromKey(key: string): string {
  const symbol = key.split(KEY_SEP)[1];
  if (!symbol) {
    throw new Error("Internal error: position key is missing a symbol.");
  }
  return symbol;
}

function compareText(left: string, right: string): number {
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}
