import { createFileRoute } from "@tanstack/react-router";

import { fetchReleaseFile } from "@/server/release";

// GET /sideload — Sideload for Mac, free for everyone: the one-button app that puts Mailbox on
// an iPhone. Served from the newest release so the address never changes.
export const Route = createFileRoute("/sideload")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const back = new URL("/get", request.url).toString();
        const res = await fetchReleaseFile("Sideload.dmg");
        if (!res || !res.body) return Response.redirect(back, 302);
        const headers = new Headers({
          "content-type": "application/x-apple-diskimage",
          "content-disposition": 'attachment; filename="Sideload.dmg"',
          "cache-control": "no-store",
        });
        const size = res.headers.get("content-length");
        if (size) headers.set("content-length", size);
        return new Response(res.body, { status: 200, headers });
      },
    },
  },
});
