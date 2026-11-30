import { createFileRoute } from "@tanstack/react-router";

// GET /download — the free Mac app. The file comes from the newest GitHub release, passed
// straight through, so visitors only ever see mailbox.omniiii.com/download.
const LATEST = "https://github.com/capemountco-cell/mailboxapp/releases/latest/download/Mailbox.dmg";

export const Route = createFileRoute("/download")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const back = new URL("/#pricing", request.url).toString();
        try {
          const res = await fetch(LATEST, { redirect: "follow", signal: AbortSignal.timeout(30_000) });
          if (!res.ok || !res.body) return Response.redirect(back, 302);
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
