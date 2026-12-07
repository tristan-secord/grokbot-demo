import { describe, expect, it } from "vitest";
import { assertISODate, priceAgeDays, shiftISODate, ValidationError } from "../services/portfolio/index.js";

describe("dates", () => {
  it("rejects impossible calendar dates", () => {
    expect(() => assertISODate("2026-02-31", "asOf")).toThrow(ValidationError);
    expect(() => assertISODate("2026-13-01", "asOf")).toThrow(ValidationError);
    expect(() => assertISODate("03/02/2026", "asOf")).toThrow(ValidationError);
  });

  it("shifts across month and year boundaries", () => {
    expect(shiftISODate("2026-12-01", -30)).toBe("2026-11-01");
    expect(shiftISODate("2026-03-01", -1)).toBe("2026-02-28");
    expect(shiftISODate("2024-03-01", -1)).toBe("2024-02-29");
    expect(shiftISODate("2026-01-01", -1)).toBe("2025-12-31");
    expect(shiftISODate("2026-12-31", 1)).toBe("2027-01-01");
  });

  it("counts whole calendar days from a price date to the valuation date", () => {
    expect(priceAgeDays(null, "2026-12-01")).toBeNull();
    expect(priceAgeDays("2026-12-01", "2026-12-01")).toBe(0);
    expect(priceAgeDays("2026-09-03", "2026-11-29")).toBe(87);
    expect(priceAgeDays("2026-09-01", "2026-11-29")).toBe(89);
    expect(priceAgeDays("2024-02-28", "2024-03-01")).toBe(2);
    expect(priceAgeDays("2025-12-31", "2026-01-01")).toBe(1);
    expect(() => priceAgeDays("2026-02-31", "2026-03-01")).toThrow(ValidationError);
  });
});
