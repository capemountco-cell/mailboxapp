import { createFileRoute } from "@tanstack/react-router";

import { checkDownloadKey } from "@/server/billing";
import { IPA_URL } from "@/server/release";

// GET /api/ipa?k=<download key> — the iPhone app file, for buyers only.
export const Route = createFileRoute("/api/ipa")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const url = new URL(request.url);
        const back = new URL("/get", url).toString();
        const e = await checkDownloadKey(url.searchParams.get("k") ?? "");
        if (!e.premium) return Response.redirect(back, 302);
        try {
          const res = await fetch(IPA_URL, { redirect: "follow", signal: AbortSignal.timeout(30_000) });
          if (!res.ok || !res.body) return Response.redirect(back, 302);
          const headers = new Headers({
            "content-type": "application/octet-stream",
            "content-disposition": 'attachment; filename="Mailbox.ipa"',
            "cache-control": "no-store",
          });
          const size = res.headers.get("content-length");
          if (size) headers.set("content-length", size);
          return new Response(res.body, { status: 200, headers });
        } catch {
          return Response.redirect(back, 302);
        }
      },
    },
  },
});
