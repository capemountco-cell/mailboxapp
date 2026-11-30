import { createFileRoute } from "@tanstack/react-router";

import { checkDownloadKey, downloadKey, entitlementForSession } from "@/server/billing";

// GET /api/access?session=cs_…  (right after checkout) or ?k=<download key> (later visits).
// Answers whether this buyer can download, and their personal download key.
const json = (data: unknown) =>
  new Response(JSON.stringify(data), {
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });

export const Route = createFileRoute("/api/access")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const url = new URL(request.url);
        const session = url.searchParams.get("session") ?? "";
        const k = url.searchParams.get("k") ?? "";
        if (session) {
          const e = await entitlementForSession(session);
          if (e.state === "pending") return json({ ok: false, pending: true });
          const key = e.premium && e.customer ? await downloadKey(e.customer) : null;
          return json(key ? { ok: true, plan: e.plan, key } : { ok: false });
        }
        if (k) {
          const e = await checkDownloadKey(k);
          return json(e.premium ? { ok: true, plan: e.plan, key: k } : { ok: false });
        }
        return json({ ok: false });
      },
    },
  },
});
