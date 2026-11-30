// The newest app release on GitHub (where the website's downloads come from).
const REPO = "capemountco-cell/mailboxapp";
export const IPA_URL = `https://github.com/${REPO}/releases/latest/download/Mailbox.ipa`;

export type IpaRelease = { build: string; date: string; size?: number };

let cache: { at: number; value: IpaRelease | null } | null = null;

export async function latestIpa(): Promise<IpaRelease | null> {
  if (cache && Date.now() - cache.at < 10 * 60_000) return cache.value;
  let value: IpaRelease | null = null;
  try {
    const res = await fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
      headers: { accept: "application/vnd.github+json", "user-agent": "mailbox-site" },
      signal: AbortSignal.timeout(10_000),
    });
    if (res.ok) {
      const r = (await res.json()) as Record<string, unknown>;
      const assets = (r["assets"] as Record<string, unknown>[] | undefined) ?? [];
      const ipa = assets.find((a) => a["name"] === "Mailbox.ipa");
      if (ipa) {
        const tag = String(r["tag_name"] ?? "");
        value = {
          build: tag.replace(/^\D+/, "") || "1",
          date: String(r["published_at"] ?? new Date().toISOString()),
          size: typeof ipa["size"] === "number" ? (ipa["size"] as number) : undefined,
        };
      }
    }
  } catch {
    value = null;
  }
  cache = { at: Date.now(), value };
  return value;
}
