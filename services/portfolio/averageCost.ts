import { D, type Decimal } from "./decimal.js";
import { InsufficientSharesError } from "./errors.js";

/**
 * Average-cost ledger for one account and one symbol.
 *
 * Buys add `quantity * price + fee` to cost basis.
 * A partial sell sets remaining cost to `costBasis * remainingQty / previousQty`
 * and removes the complement, so removed basis plus remaining basis equals the
 * previous basis. That sale does not change the average cost of the shares that
 * remain. Proceeds are `quantity * price - fee`. Realized P&L increases by
 * `proceeds - cost removed`. Selling the full remaining quantity removes the
 * entire remaining cost basis, so a completed round trip leaves no residue.
 * A later buy starts a new basis and leaves realized P&L already booked untouched.
 *
 * Splits and dividends are not applied here.
 */
export interface LotState {
  quantity: Decimal;
  costBasis: Decimal;
  realizedPnl: Decimal;
}

export interface AppliedTrade {
  id: string;
  accountId: string;
  symbol: string;
  side: "buy" | "sell";
  quantity: Decimal;
  price: Decimal;
  fee: Decimal;
}

export function emptyLot(): LotState {
  return {
    quantity: D(0),
    costBasis: D(0),
    realizedPnl: D(0),
  };
}

export function applyTrade(state: LotState, trade: AppliedTrade): LotState {
  if (trade.side === "buy") {
    return {
      quantity: state.quantity.plus(trade.quantity),
      costBasis: state.costBasis.plus(trade.quantity.times(trade.price)).plus(trade.fee),
      realizedPnl: state.realizedPnl,
    };
  }

  if (trade.quantity.gt(state.quantity)) {
    throw new InsufficientSharesError({
      accountId: trade.accountId,
      symbol: trade.symbol,
      held: state.quantity.toString(),
      requested: trade.quantity.toString(),
      tradeId: trade.id,
    });
  }

  const nextQuantity = state.quantity.minus(trade.quantity);
  // Full exits take the exact remaining basis. Partial exits scale it.
  // costRemoved is the complement, so removed basis + remaining basis = previous basis.
  const nextCost = nextQuantity.isZero()
    ? D(0)
    : state.costBasis.times(nextQuantity).div(state.quantity);
  const costRemoved = state.costBasis.minus(nextCost);
  const proceeds = trade.quantity.times(trade.price).minus(trade.fee);

  if (nextCost.isNeg()) {
    throw new Error(
      `Internal error: cost basis for ${trade.symbol} in ${trade.accountId} went negative.`,
    );
  }

  return {
    quantity: nextQuantity,
    costBasis: nextCost,
    realizedPnl: state.realizedPnl.plus(proceeds.minus(costRemoved)),
  };
}
