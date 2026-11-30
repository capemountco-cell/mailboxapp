import { createFileRoute } from "@tanstack/react-router";

import { createCheckout, isPlan } from "@/server/billing";

// GET /api/checkout?plan=monthly|yearly|lifetime — the website's plan buttons.
// Opens a Stripe checkout page for that plan; if anything goes wrong, back to the plans.
export const Route = createFileRoute("/api/checkout")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const url = new URL(request.url);
        const plan = url.searchParams.get("plan");
        const back = new URL("/#pricing", url).toString();
        if (!isPlan(plan)) return Response.redirect(back, 303);
        const made = await createCheckout(plan);
        return Response.redirect(made?.url ?? back, 303);
      },
    },
  },
});
