export class PortfolioError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.name = new.target.name;
    this.code = code;
  }
}

export class ValidationError extends PortfolioError {
  constructor(message: string) {
    super("validation", message);
  }
}

export class InsufficientSharesError extends PortfolioError {
  readonly accountId: string;
  readonly symbol: string;
  readonly held: string;
  readonly requested: string;
  readonly tradeId: string;

  constructor(details: {
    accountId: string;
    symbol: string;
    held: string;
    requested: string;
    tradeId: string;
  }) {
    super(
      "insufficient_shares",
      `Trade ${details.tradeId} sells ${details.requested} ${details.symbol} in account ${details.accountId}, but only ${details.held} shares are held.`,
    );
    this.accountId = details.accountId;
    this.symbol = details.symbol;
    this.held = details.held;
    this.requested = details.requested;
    this.tradeId = details.tradeId;
  }
}

export class NoPriceError extends PortfolioError {
  readonly symbol: string;
  readonly asOf: string | undefined;

  constructor(symbol: string, asOf?: string) {
    super(
      "no_price",
      asOf
        ? `No price for ${symbol} on or before ${asOf}.`
        : `No price for ${symbol}.`,
    );
    this.symbol = symbol;
    this.asOf = asOf;
  }
}
