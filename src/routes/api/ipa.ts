import { createFileRoute } from "@tanstack/react-router";

import { fetchReleaseFile } from "@/server/release";

// GET /api/ipa — the iPhone app file. Free for everyone (a ?k= key from older links is ignored).
export const Route = createFileRoute("/api/ipa")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const back = new URL("/", request.url).toString();
        try {
          const res = await fetchReleaseFile("Mailbox.ipa");
          if (!res || !res.body) return Response.redirect(back, 302);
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
