import { createFileRoute } from "@tanstack/react-router";

import { releaseStatus } from "@/server/release";

// GET /api/release-status — whether the site can reach the app downloads on GitHub.
// Says whether a key is set and what GitHub answers; never shows the key.
export const Route = createFileRoute("/api/release-status")({
  server: {
    handlers: {
      GET: async () =>
        new Response(JSON.stringify(await releaseStatus()), {
          headers: { "content-type": "application/json", "cache-control": "no-store" },
        }),
    },
  },
});
