import { createFileRoute } from "@tanstack/react-router";

import {
  createCheckout,
  entitlementForCustomer,
  entitlementForEmail,
  entitlementForSession,
  hasStripe,
  isPlan,
  portalLink,
} from "@/server/billing";

// POST /api/billing — used by the Mailbox iOS and Mac apps for Premium.
// Body: { task: "checkout", plan, email? } | { task: "status", session? , customer? }
//     | { task: "restore", email } | { task: "portal", customer }
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });

const text = (v: unknown, max = 200) => (typeof v === "string" ? v.trim().slice(0, max) : "");

export const Route = createFileRoute("/api/billing")({
  server: {
    handlers: {
      GET: async () => json({ ok: true, ready: hasStripe() }),
      POST: async ({ request }) => {
        if (request.headers.get("x-mailbox-client") !== "1") return json({ error: "client" }, 403);
        if (Number(request.headers.get("content-length") ?? "0") > 10_000)
          return json({ error: "too_large" }, 413);
        if (!hasStripe()) return json({ ok: false, error: "not_configured" });

        let payload: Record<string, unknown>;
        try {
          payload = (await request.json()) as Record<string, unknown>;
        } catch {
          return json({ error: "bad_json" }, 400);
        }

        switch (payload["task"]) {
          case "checkout": {
            const plan = payload["plan"];
            if (!isPlan(plan)) return json({ error: "plan" }, 400);
            const made = await createCheckout(plan, text(payload["email"]));
            return made ? json({ ok: true, ...made }) : json({ ok: false, error: "stripe" });
          }
          case "status": {
            const session = text(payload["session"]);
            const customer = text(payload["customer"]);
            const e = session
              ? await entitlementForSession(session)
              : customer
                ? await entitlementForCustomer(customer)
                : null;
            return e ? json({ ok: true, ...e }) : json({ error: "missing" }, 400);
          }
          case "restore": {
            const e = await entitlementForEmail(text(payload["email"]));
            return json({ ok: true, ...e });
          }
          case "portal": {
            const url = await portalLink(text(payload["customer"]));
            return url ? json({ ok: true, url }) : json({ ok: false, error: "stripe" });
          }
          default:
            return json({ error: "unknown_task" }, 400);
        }
      },
    },
  },
});
