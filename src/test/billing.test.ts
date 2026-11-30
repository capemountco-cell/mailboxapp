import { describe, expect, it } from "vitest";

import { checkoutParams, formEncode, isPlan } from "@/server/billing";

describe("billing", () => {
  it("monthly and yearly are subscriptions with a 3-day trial", () => {
    const m = checkoutParams("monthly");
    expect(m["mode"]).toBe("subscription");
    expect(m["line_items[0][price_data][unit_amount]"]).toBe(99);
    expect(m["line_items[0][price_data][recurring][interval]"]).toBe("month");
    expect(m["subscription_data[trial_period_days]"]).toBe(3);
    const y = checkoutParams("yearly");
    expect(y["line_items[0][price_data][unit_amount]"]).toBe(999);
    expect(y["line_items[0][price_data][recurring][interval]"]).toBe("year");
  });

  it("lifetime is a one-time $19.99 payment, paid now", () => {
    const l = checkoutParams("lifetime");
    expect(l["mode"]).toBe("payment");
    expect(l["line_items[0][price_data][unit_amount]"]).toBe(1999);
    expect(l["subscription_data[trial_period_days]"]).toBeUndefined();
    expect(l["customer_creation"]).toBe("always");
  });

  it("only passes a real-looking email to Stripe", () => {
    expect(checkoutParams("monthly", "a@b.co")["customer_email"]).toBe("a@b.co");
    expect(checkoutParams("monthly", "nope")["customer_email"]).toBeUndefined();
  });

  it("encodes bracketed keys and skips empty values", () => {
    const s = formEncode({ "a[b]": 1, c: undefined, d: "x y" });
    expect(s).toBe("a%5Bb%5D=1&d=x+y");
  });

  it("knows the plans", () => {
    expect(isPlan("yearly")).toBe(true);
    expect(isPlan("weekly")).toBe(false);
  });
});

describe("launch deal at checkout", () => {
  it("applies the promotion code and drops the code box when a deal is on", () => {
    const p = checkoutParams("monthly", undefined, "promo_123");
    expect(p["discounts[0][promotion_code]"]).toBe("promo_123");
    expect(p["allow_promotion_codes"]).toBeUndefined();
  });
  it("lets buyers type a code when there is no deal", () => {
    const p = checkoutParams("lifetime");
    expect(p["allow_promotion_codes"]).toBe("true");
    expect(p["discounts[0][promotion_code]"]).toBeUndefined();
  });
});
