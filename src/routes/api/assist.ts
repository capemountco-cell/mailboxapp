import { createFileRoute } from "@tanstack/react-router";

import { sanitizeItems, suggestReplies, triage, understandSearch } from "@/server/assist";

// POST /api/assist  — used by the Mailbox iOS and Mac apps.
// Body: { task: "triage", items: [...] } or { task: "replies", item: {...} }
// Always answers 200 with JSON; on any problem the apps simply keep their
// on-device result, so failures are silent by design.
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });

export const Route = createFileRoute("/api/assist")({
  server: {
    handlers: {
      GET: async () => json({ ok: true, service: "mailbox" }),
      POST: async ({ request }) => {
        if (request.headers.get("x-mailbox-client") !== "1") return json({ error: "client" }, 403);
        const length = Number(request.headers.get("content-length") ?? "0");
        if (length > 200_000) return json({ error: "too_large" }, 413);

        let payload: Record<string, unknown>;
        try {
          payload = (await request.json()) as Record<string, unknown>;
        } catch {
          return json({ error: "bad_json" }, 400);
        }

        if (payload["task"] === "triage") {
          const results = await triage(sanitizeItems(payload["items"]));
          return json({ results: results ?? [], ok: results !== null });
        }
        if (payload["task"] === "search") {
          const query = typeof payload["query"] === "string" ? payload["query"] : "";
          const today = typeof payload["today"] === "string" ? payload["today"] : new Date().toISOString().slice(0, 10);
          const search = await understandSearch(query, today);
          return json({ search, ok: search !== null });
        }
        if (payload["task"] === "replies") {
          const [item] = sanitizeItems([payload["item"]]);
          if (!item) return json({ replies: [], ok: false });
          const replies = await suggestReplies(item);
          return json({ replies: replies ?? [], ok: replies !== null });
        }
        return json({ error: "unknown_task" }, 400);
      },
    },
  },
});
