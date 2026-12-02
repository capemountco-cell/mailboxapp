import { createFileRoute } from "@tanstack/react-router";

import { fetchReleaseFile, latestRelease } from "@/server/release";

// GET /api/mac-update — what the Mac app checks to update itself:
// { build, url, sha256 } for the newest release, or 404 when there's nothing to offer.
export const Route = createFileRoute("/api/mac-update")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const rel = await latestRelease();
        const build = Number((rel?.tag ?? "").replace(/^mac-build-/, ""));
        const hasFile = rel?.assets.some((a) => a.name === "Mailbox-update.dmg" || a.name === "Mailbox-owner.dmg");
        if (!rel || !Number.isFinite(build) || build <= 0 || !hasFile) {
          return new Response(JSON.stringify({ error: "no update" }), {
            status: 404,
            headers: { "content-type": "application/json", "cache-control": "no-store" },
          });
        }
        let sha256: string | null = null;
        const sum = rel.assets.some((a) => a.name === "Mailbox-update.sha256") ? await fetchReleaseFile("Mailbox-update.sha256") : null;
        if (sum) {
          const text = (await sum.text()).trim().split(/\s+/)[0] ?? "";
          if (/^[0-9a-f]{64}$/i.test(text)) sha256 = text.toLowerCase();
        }
        // The iPhone app compares this with its own, so it only offers an update when Mailbox changed.
        let ipa_hash: string | null = null;
        const ipaSum = rel.assets.some((a) => a.name === "Mailbox-ipa.hash") ? await fetchReleaseFile("Mailbox-ipa.hash") : null;
        if (ipaSum) {
          const text = (await ipaSum.text()).trim();
          if (/^[0-9a-f]{40,64}$/i.test(text)) ipa_hash = text.toLowerCase();
        }
        const url = new URL("/api/mac-update-file", request.url).toString();
        return new Response(JSON.stringify({ build, url, sha256, ipa_hash }), {
          headers: { "content-type": "application/json", "cache-control": "no-store" },
        });
      },
    },
  },
});
