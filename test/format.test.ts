import { describe, expect, it } from "vitest";
import { formatMoney, formatPercent, formatPriceAge, formatQuantity } from "../apps/cli/format.js";
import { D } from "../services/portfolio/index.js";

describe("formatting", () => {
  it("rounds half up to cents and inserts separators", () => {
    expect(formatMoney(D("1.005"))).toBe("$1.01");
    expect(formatMoney(D("1.004"))).toBe("$1.00");
    expect(formatMoney(D("-0.004"))).toBe("$0.00");
    expect(formatMoney(D("63180"))).toBe("$63,180.00");
    expect(formatMoney(D("5700"), { signed: true })).toBe("+$5,700.00");
    expect(formatMoney(D("-1800"), { signed: true })).toBe("-$1,800.00");
    expect(formatMoney(D("0"), { signed: true })).toBe("$0.00");
  });

  it("rounds losses the same way as gains", () => {
    expect(formatMoney(D("2.345"))).toBe("$2.35");
    expect(formatMoney(D("-2.345"))).toBe("-$2.35");
    expect(formatMoney(D("-0.005"))).toBe("-$0.01");
    expect(formatMoney(D("-1234.565"), { signed: true })).toBe("-$1,234.57");
    expect(formatMoney(D("-2.344"))).toBe("-$2.34");
  });

  it("formats price age in whole days", () => {
    expect(formatPriceAge(0)).toBe("0d");
    expect(formatPriceAge(87)).toBe("87d");
    expect(formatPriceAge(89)).toBe("89d");
    expect(formatPriceAge(null)).toBe("—");
  });

  it("formats quantities and percents", () => {
    expect(formatQuantity(D("100"))).toBe("100");
    expect(formatQuantity(D("1.50"))).toBe("1.5");
    expect(formatQuantity(D("0.25"))).toBe("0.25");
    expect(formatPercent(D("0.3"), { signed: true })).toBe("+30.0%");
    expect(formatPercent(D("-0.2"))).toBe("-20.0%");
    expect(formatPercent(D("0.435264"))).toBe("43.5%");
  });
});
