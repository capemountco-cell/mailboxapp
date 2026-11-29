// Mailbox Premium billing through Stripe's REST API (no SDK, so no new dependency).
// The secret key lives only in Lovable Secrets and never reaches the apps or the browser.

export type Plan = "monthly" | "yearly" | "lifetime";

export const PLANS: Record<Plan, { name: string; amount: number; interval?: "month" | "year" }> = {
  monthly: { name: "Mailbox Premium — Monthly", amount: 99, interval: "month" },
  yearly: { name: "Mailbox Premium — Yearly", amount: 999, interval: "year" },
  lifetime: { name: "Mailbox Premium — Lifetime", amount: 1999 },
};

export const TRIAL_DAYS = 3;
export const SITE = "https://mailboxapp.lovable.app";

export type Entitlement = {
  premium: boolean;
  plan: Plan | null;
  customer: string | null;
  /** "pending" while checkout is still open; "none" when nothing was bought. */
  state: "active" | "pending" | "none";
};

const NONE: Entitlement = { premium: false, plan: null, customer: null, state: "none" };

export function isPlan(value: unknown): value is Plan {
  return value === "monthly" || value === "yearly" || value === "lifetime";
}

function secretKey(): string | null {
  for (const name of ["STRIPE_SECRET_KEY", "STRIPE_API_KEY", "STRIPE_KEY"]) {
    const v = process.env[name];
    if (v && v.trim()) return v.trim();
  }
  return null;
}

export function hasStripe(): boolean {
  return secretKey() !== null;
}

/** Stripe wants form encoding with bracketed keys: a[b][c]=v. */
export function formEncode(params: Record<string, string | number | undefined>): string {
  const out = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined) out.append(k, String(v));
  }
  return out.toString();
}

/** The Checkout Session parameters for a plan. */
export function checkoutParams(
  plan: Plan,
  email?: string,
): Record<string, string | number | undefined> {
  const p = PLANS[plan];
  const base: Record<string, string | number | undefined> = {
    success_url: `${SITE}/checkout/done?session_id={CHECKOUT_SESSION_ID}`,
    cancel_url: `${SITE}/checkout/cancel`,
    "line_items[0][quantity]": 1,
    "line_items[0][price_data][currency]": "usd",
    "line_items[0][price_data][unit_amount]": p.amount,
    "line_items[0][price_data][product_data][name]": p.name,
    "metadata[plan]": plan,
    "metadata[app]": "mailbox",
    allow_promotion_codes: "true",
    customer_email: email && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ? email : undefined,
  };
  if (p.interval) {
    return {
      ...base,
      mode: "subscription",
      "line_items[0][price_data][recurring][interval]": p.interval,
      "subscription_data[trial_period_days]": TRIAL_DAYS,
      "subscription_data[metadata][plan]": plan,
      "subscription_data[metadata][app]": "mailbox",
    };
  }
  return {
    ...base,
    mode: "payment",
    customer_creation: "always",
    "payment_intent_data[metadata][plan]": plan,
    "payment_intent_data[metadata][app]": "mailbox",
  };
}

async function stripe(
  method: "GET" | "POST",
  path: string,
  params?: Record<string, string | number | undefined>,
): Promise<Record<string, unknown> | null> {
  const key = secretKey();
  if (!key) return null;
  const query = params && method === "GET" ? `?${formEncode(params)}` : "";
  try {
    const res = await fetch(`https://api.stripe.com/v1/${path}${query}`, {
      method,
      headers: {
        authorization: `Bearer ${key}`,
        "content-type": "application/x-www-form-urlencoded",
        "stripe-version": "2024-06-20",
      },
      body: method === "POST" && params ? formEncode(params) : undefined,
      signal: AbortSignal.timeout(15_000),
    });
    const data = (await res.json()) as Record<string, unknown>;
    if (!res.ok) {
      const err = data["error"] as Record<string, unknown> | undefined;
      console.error(
        `stripe ${path} ${res.status} ${String(err?.["type"] ?? "")} ${String(err?.["code"] ?? "")}`,
      );
      return null;
    }
    return data;
  } catch (error) {
    console.error(`stripe ${path} failed`, error);
    return null;
  }
}

const str = (v: unknown): string | null => (typeof v === "string" && v ? v : null);

export async function createCheckout(
  plan: Plan,
  email?: string,
): Promise<{ url: string; session: string } | null> {
  const s = await stripe("POST", "checkout/sessions", checkoutParams(plan, email));
  const url = str(s?.["url"]);
  const id = str(s?.["id"]);
  return url && id ? { url, session: id } : null;
}

/** Checks a customer: an active or trialing subscription, or a lifetime purchase. */
export async function entitlementForCustomer(customer: string): Promise<Entitlement> {
  if (!/^cus_[A-Za-z0-9]+$/.test(customer)) return NONE;
  const c = await stripe("GET", `customers/${customer}`);
  if (!c || c["deleted"] === true) return NONE;
  const meta = (c["metadata"] ?? {}) as Record<string, unknown>;
  if (meta["mailbox_lifetime"] === "1")
    return { premium: true, plan: "lifetime", customer, state: "active" };

  const subs = await stripe("GET", "subscriptions", { customer, status: "all", limit: 10 });
  const list = (subs?.["data"] as Record<string, unknown>[] | undefined) ?? [];
  for (const s of list) {
    const status = str(s["status"]);
    if (status !== "active" && status !== "trialing" && status !== "past_due") continue;
    const plan = ((s["metadata"] ?? {}) as Record<string, unknown>)["plan"];
    return { premium: true, plan: isPlan(plan) ? plan : "monthly", customer, state: "active" };
  }
  return { premium: false, plan: null, customer, state: "none" };
}

/** Checks a finished (or still open) Checkout Session the app started. */
export async function entitlementForSession(session: string): Promise<Entitlement> {
  if (!/^cs_[A-Za-z0-9_]+$/.test(session)) return NONE;
  const s = await stripe("GET", `checkout/sessions/${session}`);
  if (!s) return NONE;
  const status = str(s["status"]);
  if (status === "open") return { ...NONE, state: "pending" };
  if (status !== "complete") return NONE;
  const customer = str(s["customer"]);
  const plan = ((s["metadata"] ?? {}) as Record<string, unknown>)["plan"];
  if (!customer) return NONE;
  if (plan === "lifetime") {
    if (s["payment_status"] !== "paid") return { ...NONE, customer, state: "pending" };
    // Remember lifetime on the customer so later checks need only the customer id.
    await stripe("POST", `customers/${customer}`, { "metadata[mailbox_lifetime]": "1" });
    return { premium: true, plan: "lifetime", customer, state: "active" };
  }
  return entitlementForCustomer(customer);
}

/** Finds a purchase by the email used at checkout (for a new device). */
export async function entitlementForEmail(email: string): Promise<Entitlement> {
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return NONE;
  const list: Record<string, unknown>[] = [];
  for (const e of new Set([email, email.toLowerCase()])) {
    const found = await stripe("GET", "customers", { email: e, limit: 10 });
    list.push(...((found?.["data"] as Record<string, unknown>[] | undefined) ?? []));
  }
  for (const c of list) {
    const id = str(c["id"]);
    if (!id) continue;
    const e = await entitlementForCustomer(id);
    if (e.premium) return e;
  }
  return NONE;
}

/** A link to Stripe's page for changing or cancelling a subscription. */
export async function portalLink(customer: string): Promise<string | null> {
  if (!/^cus_[A-Za-z0-9]+$/.test(customer)) return null;
  const s = await stripe("POST", "billing_portal/sessions", {
    customer,
    return_url: `${SITE}/checkout/done`,
  });
  return str(s?.["url"]);
}
