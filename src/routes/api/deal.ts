import { createFileRoute } from "@tanstack/react-router";

import { dealState } from "@/server/billing";

// GET /api/deal — whether the launch deal is on and how many are left (for the site's banner).
export const Route = createFileRoute("/api/deal")({
  server: {
    handlers: {
      GET: async () => {
        const d = await dealState();
        return new Response(
          JSON.stringify({ active: d.active, left: d.left, code: d.code, percent: d.percent }),
          { headers: { "content-type": "application/json", "cache-control": "public, max-age=30" } },
        );
      },
    },
  },
});
