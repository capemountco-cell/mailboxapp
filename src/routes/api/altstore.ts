import { createFileRoute } from "@tanstack/react-router";

import { checkDownloadKey } from "@/server/billing";
import { latestIpa } from "@/server/release";

// GET /api/altstore?k=<download key> — an AltStore / SideStore source, so those apps install
// Mailbox on a buyer's iPhone and keep it updated by themselves.
export const Route = createFileRoute("/api/altstore")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const url = new URL(request.url);
        const k = url.searchParams.get("k") ?? "";
        const e = await checkDownloadKey(k);
        if (!e.premium) return new Response("Not found", { status: 404 });
        const site = `${url.protocol}//${url.host}`;
        const rel = await latestIpa();
        const version = {
          version: "1.0",
          buildVersion: rel?.build ?? "1",
          date: rel?.date ?? new Date().toISOString(),
          localizedDescription: "The newest Mailbox for iPhone.",
          downloadURL: `${site}/api/ipa?k=${encodeURIComponent(k)}`,
          ...(rel?.size ? { size: rel.size } : {}),
          minOSVersion: "17.0",
        };
        const source = {
          name: "Mailbox",
          identifier: "com.omniiii.mailbox.source",
          sourceURL: `${site}/api/altstore?k=${encodeURIComponent(k)}`,
          website: site,
          iconURL: `${site}/app-icon.png`,
          apps: [
            {
              name: "Mailbox",
              bundleIdentifier: "co.capemount.mailbox",
              developerName: "Mailbox",
              subtitle: "Your inbox, sorted before you open it.",
              localizedDescription:
                "Junk stays out, important mail comes first, and everything else waits until you're ready.",
              iconURL: `${site}/app-icon.png`,
              tintColor: "4A5560",
              versions: [version],
              // Older AltStore versions read these from the app itself.
              ...version,
            },
          ],
          news: [],
        };
        return new Response(JSON.stringify(source), {
          headers: { "content-type": "application/json", "cache-control": "no-store" },
        });
      },
    },
  },
});
