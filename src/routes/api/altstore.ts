import { createFileRoute } from "@tanstack/react-router";

import { latestIpa } from "@/server/release";

// GET /api/altstore — an AltStore / SideStore source, so those apps install Mailbox on an
// iPhone and keep it updated by themselves. Free for everyone (a ?k= from older links is ignored).
export const Route = createFileRoute("/api/altstore")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const url = new URL(request.url);
        const site = `${url.protocol}//${url.host}`;
        const rel = await latestIpa();
        const version = {
          version: "1.0",
          buildVersion: rel?.build ?? "1",
          date: rel?.date ?? new Date().toISOString(),
          localizedDescription: "The newest Mailbox for iPhone.",
          downloadURL: `${site}/api/ipa`,
          ...(rel?.size ? { size: rel.size } : {}),
          minOSVersion: "17.0",
        };
        const source = {
          name: "Mailbox",
          identifier: "com.omniiii.mailbox.source",
          sourceURL: `${site}/api/altstore`,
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
