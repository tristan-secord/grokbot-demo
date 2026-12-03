import { assertISODate } from "../../domain/dates.js";
import { ValidationError } from "../../domain/errors.js";
import type { NewsItem, NewsProvider, NewsQuery } from "../types.js";
import { demoNews } from "./data.js";

export class FixtureNewsProvider implements NewsProvider {
  private readonly items: readonly NewsItem[];

  constructor(items: readonly NewsItem[] = demoNews) {
    this.items = validateNews(items);
  }

  async getNews(query: NewsQuery = {}): Promise<NewsItem[]> {
    return selectNews(this.items, query).map((item) => ({
      ...item,
      symbols: [...item.symbols],
    }));
  }
}

/** Pure filter shared by the fixture provider and tests. */
export function selectNews(items: readonly NewsItem[], query: NewsQuery = {}): NewsItem[] {
  const since = query.since === undefined ? undefined : assertISODate(query.since, "since");
  const until = query.until === undefined ? undefined : assertISODate(query.until, "until");
  const symbols =
    query.symbols === undefined
      ? undefined
      : new Set(query.symbols.map((symbol) => symbol.trim().toUpperCase()));

  return items
    .filter((item) => {
      if (since !== undefined && item.publishedAt < since) return false;
      if (until !== undefined && item.publishedAt > until) return false;
      if (symbols === undefined) return true;
      if (symbols.size === 0) return false;
      if (item.symbols.length === 0) return true;
      return item.symbols.some((symbol) => symbols.has(symbol.toUpperCase()));
    })
    .map((item) => ({ ...item, symbols: [...item.symbols] }))
    .sort((left, right) => {
      if (left.publishedAt !== right.publishedAt) {
        return left.publishedAt < right.publishedAt ? 1 : -1;
      }
      return left.id < right.id ? -1 : left.id > right.id ? 1 : 0;
    });
}

function validateNews(items: readonly NewsItem[]): NewsItem[] {
  const seen = new Set<string>();
  return items.map((item) => {
    const id = item.id.trim();
    if (id === "" || seen.has(id)) {
      throw new ValidationError(`News ids must be unique and non-empty (problem at ${JSON.stringify(item.id)}).`);
    }
    seen.add(id);
    const publishedAt = assertISODate(item.publishedAt, `News ${id} publishedAt`);
    if (item.headline.trim() === "" || item.source.trim() === "") {
      throw new ValidationError(`News ${id} needs a headline and a source.`);
    }
    return {
      id,
      symbols: item.symbols.map((symbol) => symbol.trim().toUpperCase()),
      headline: item.headline.trim(),
      summary: item.summary.trim(),
      source: item.source.trim(),
      publishedAt,
    };
  });
}
