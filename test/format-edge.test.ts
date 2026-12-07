import { describe, expect, it } from "vitest";
import { formatPercent, formatQuantity } from "../apps/cli/format.js";
import { D } from "../services/portfolio/index.js";

describe("formatQuantity edge cases", () => {
  it("formats zero without a sign or fraction", () => {
    expect(formatQuantity(D("0"))).toBe("0");
    expect(formatQuantity(D("0.00000000"))).toBe("0");
    expect(formatQuantity(D("-0"))).toBe("0");
  });

  it("keeps the sign of negative values", () => {
    expect(formatQuantity(D("-5"))).toBe("-5");
    expect(formatQuantity(D("-2.5"))).toBe("-2.5");
    expect(formatQuantity(D("-0.00000001"))).toBe("-0.00000001");
  });

  it("trims trailing zeros from fractional quantities", () => {
    expect(formatQuantity(D("1.50"))).toBe("1.5");
    expect(formatQuantity(D("10.10000000"))).toBe("10.1");
  });

  it("shows fractional quantities up to 8 decimal places", () => {
    expect(formatQuantity(D("0.1"))).toBe("0.1");
    expect(formatQuantity(D("0.12345678"))).toBe("0.12345678");
    expect(formatQuantity(D("0.00000001"))).toBe("0.00000001");
    expect(formatQuantity(D("123.12345678"))).toBe("123.12345678");
  });

  it("rounds beyond 8 decimal places", () => {
    expect(formatQuantity(D("0.123456789"))).toBe("0.12345679");
    expect(formatQuantity(D("0.000000004"))).toBe("0");
  });

  it("does not use exponent notation or separators for large values", () => {
    expect(formatQuantity(D("1000000"))).toBe("1000000");
    expect(formatQuantity(D("1e21"))).toBe("1000000000000000000000");
    expect(formatQuantity(D("123456789012.5"))).toBe("123456789012.5");
    expect(formatQuantity(D("-9999999999.99999999"))).toBe("-9999999999.99999999");
  });

  it("does not strip zeros from the whole part", () => {
    expect(formatQuantity(D("100"))).toBe("100");
    expect(formatQuantity(D("100.5"))).toBe("100.5");
  });
});

describe("formatPercent edge cases", () => {
  it("formats zero at default digits", () => {
    expect(formatPercent(D("0"))).toBe("0.0%");
    expect(formatPercent(D("0"), { signed: true })).toBe("0.0%");
  });

  it("rounds half up at 1 digit", () => {
    expect(formatPercent(D("0.12344"))).toBe("12.3%");
    expect(formatPercent(D("0.12345"))).toBe("12.3%");
    expect(formatPercent(D("0.12350"))).toBe("12.4%");
    expect(formatPercent(D("0.00049"))).toBe("0.0%");
    expect(formatPercent(D("0.0005"))).toBe("0.1%");
  });

  it("rounds negative values half away from zero", () => {
    expect(formatPercent(D("-0.0005"))).toBe("-0.1%");
    expect(formatPercent(D("-0.12351"))).toBe("-12.4%");
  });

  it("never shows negative zero", () => {
    expect(formatPercent(D("-0.00049"))).toBe("0.0%");
    expect(formatPercent(D("-0.00049"), { signed: true })).toBe("0.0%");
  });

  it("adds a plus sign for positive values only when signed", () => {
    expect(formatPercent(D("0.05"))).toBe("5.0%");
    expect(formatPercent(D("0.05"), { signed: true })).toBe("+5.0%");
    expect(formatPercent(D("-0.05"), { signed: true })).toBe("-5.0%");
    expect(formatPercent(D("0.0005"), { signed: true })).toBe("+0.1%");
  });

  it("does not add a plus sign when a positive value rounds to zero", () => {
    expect(formatPercent(D("0.00049"), { signed: true })).toBe("0.0%");
  });

  it("formats large values", () => {
    expect(formatPercent(D("12.3456"))).toBe("1234.6%");
    expect(formatPercent(D("1000000"), { signed: true })).toBe("+100000000.0%");
  });

  it("honours an explicit digits option", () => {
    expect(formatPercent(D("0.12345"), { digits: 0 })).toBe("12%");
    expect(formatPercent(D("0.12345"), { digits: 2 })).toBe("12.35%");
  });
});
