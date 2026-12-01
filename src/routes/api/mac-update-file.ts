import { createFileRoute } from "@tanstack/react-router";

import { fetchReleaseFile } from "@/server/release";

// GET /api/mac-update-file — the disk image the Mac app downloads when it updates itself.
// A separate copy from Mailbox.dmg, so updates don't count as visitor downloads.
export const Route = createFileRoute("/api/mac-update-file")({
  server: {
    handlers: {
      GET: async () => {
        const res = (await fetchReleaseFile("Mailbox-update.dmg")) ?? (await fetchReleaseFile("Mailbox-owner.dmg"));
        if (!res || !res.body) return new Response("Not found", { status: 404 });
        const headers = new Headers({
          "content-type": "application/x-apple-diskimage",
          "content-disposition": 'attachment; filename="Mailbox.dmg"',
          "cache-control": "no-store",
        });
        const size = res.headers.get("content-length");
        if (size) headers.set("content-length", size);
        return new Response(res.body, { status: 200, headers });
      },
    },
  },
});
