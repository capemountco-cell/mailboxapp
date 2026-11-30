import { createFileRoute } from "@tanstack/react-router";

// GET /me — marks this browser as the owner's, so its downloads aren't counted as visitors'.
// GET /me?off — undoes it.
export const Route = createFileRoute("/me")({
  server: {
    handlers: {
      GET: ({ request }) => {
        const url = new URL(request.url);
        const off = url.searchParams.has("off");
        const cookie = off
          ? "mb_owner=; Path=/; Max-Age=0; Secure; SameSite=Lax"
          : "mb_owner=1; Path=/; Max-Age=31536000; Secure; SameSite=Lax; HttpOnly";
        const body = off
          ? "This device's downloads will count as visitors again."
          : "Done. Downloads from this device won't be counted as visitors.";
        return new Response(
          `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex"><title>Mailbox</title><body style="font:16px/1.5 -apple-system,system-ui,sans-serif;display:grid;place-items:center;min-height:90vh;margin:0;background:#F6F5F2;color:#111617"><p>${body}</p></body>`,
          { headers: { "content-type": "text/html; charset=utf-8", "set-cookie": cookie, "cache-control": "no-store" } },
        );
      },
    },
  },
});
