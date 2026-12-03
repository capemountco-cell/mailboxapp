import { createFileRoute } from "@tanstack/react-router";

// GET /api/checkout — there's nothing to buy any more: Mailbox is free. Old plan buttons and
// links land on the downloads page.
export const Route = createFileRoute("/api/checkout")({
  server: {
    handlers: {
      GET: async ({ request }) => Response.redirect(new URL("/get", request.url).toString(), 302),
    },
  },
});
