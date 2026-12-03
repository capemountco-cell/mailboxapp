import { createFileRoute } from "@tanstack/react-router";

import { fetchReleaseFile } from "@/server/release";

// GET /download — the free Mac app. The file comes from the newest GitHub release, passed
// straight through, so visitors only ever see mailbox.omniiii.com/download. The owner's own
// devices (marked by visiting /me) get an identical copy under another name, so GitHub counts
// their downloads separately from visitors'.

export const Route = createFileRoute("/download")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const back = new URL("/#download", request.url).toString();
        try {
          const owner = /(?:^|;\s*)mb_owner=1(?:;|$)/.test(request.headers.get("cookie") ?? "");
          let res = await fetchReleaseFile(owner ? "Mailbox-owner.dmg" : "Mailbox.dmg");
          // Older releases have no owner copy; fall back to the normal file.
          if (owner && !res) res = await fetchReleaseFile("Mailbox.dmg");
          if (!res || !res.body) return Response.redirect(back, 302);
          const headers = new Headers({
            "content-type": "application/x-apple-diskimage",
            "content-disposition": 'attachment; filename="Mailbox.dmg"',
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
