// The newest app release on GitHub (where the website's downloads come from).
//
// With a GITHUB_TOKEN secret (a read-only key for this repository) the files are fetched
// through GitHub's API, which also works once the repository is private. Without one they
// come from the public release links.
const REPO = "capemountco-cell/mailboxapp";

function token(): string | null {
  for (const name of ["GITHUB_TOKEN", "GH_TOKEN", "GITHUB_KEY"]) {
    const v = process.env[name];
    if (v && v.trim()) return v.trim();
  }
  return null;
}

function apiHeaders(accept: string): Record<string, string> {
  const t = token();
  return {
    accept,
    "user-agent": "mailbox-site",
    "x-github-api-version": "2022-11-28",
    ...(t ? { authorization: `Bearer ${t}` } : {}),
  };
}

type Asset = { id: number; name: string; size: number };
type Release = { tag: string; date: string; assets: Asset[] };

let cache: { at: number; value: Release | null } | null = null;

/** The newest release and its files (cached for a few minutes). */
export async function latestRelease(): Promise<Release | null> {
  if (cache && Date.now() - cache.at < 5 * 60_000) return cache.value;
  let value: Release | null = null;
  try {
    const res = await fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
      headers: apiHeaders("application/vnd.github+json"),
      signal: AbortSignal.timeout(10_000),
    });
    if (res.ok) {
      const r = (await res.json()) as Record<string, unknown>;
      const assets = ((r["assets"] as Record<string, unknown>[] | undefined) ?? []).map((a) => ({
        id: Number(a["id"]),
        name: String(a["name"] ?? ""),
        size: Number(a["size"] ?? 0),
      }));
      value = { tag: String(r["tag_name"] ?? ""), date: String(r["published_at"] ?? ""), assets };
    }
  } catch {
    value = null;
  }
  cache = { at: Date.now(), value };
  return value;
}

/** Fetches a file from the newest release, or null if it isn't there. */
export async function fetchReleaseFile(name: string): Promise<Response | null> {
  try {
    if (token()) {
      const rel = await latestRelease();
      const asset = rel?.assets.find((a) => a.name === name);
      if (!asset) return null;
      // GitHub answers with a redirect to its file storage. Follow it by hand, without the
      // key: the storage link is already signed, and sending the key along makes it refuse.
      const first = await fetch(`https://api.github.com/repos/${REPO}/releases/assets/${asset.id}`, {
        headers: apiHeaders("application/octet-stream"),
        redirect: "manual",
        signal: AbortSignal.timeout(30_000),
      });
      if (first.ok && first.body) return first;
      const location = first.headers.get("location");
      if (!location) return null;
      const res = await fetch(location, { redirect: "follow", signal: AbortSignal.timeout(30_000) });
      return res.ok && res.body ? res : null;
    }
    const res = await fetch(`https://github.com/${REPO}/releases/latest/download/${name}`, {
      redirect: "follow",
      signal: AbortSignal.timeout(30_000),
    });
    return res.ok && res.body ? res : null;
  } catch {
    return null;
  }
}

export type IpaRelease = { build: string; date: string; size?: number };

/** What AltStore / SideStore need to know about the newest iPhone app. */
export async function latestIpa(): Promise<IpaRelease | null> {
  const rel = await latestRelease();
  const ipa = rel?.assets.find((a) => a.name === "Mailbox.ipa");
  if (!rel || !ipa) return null;
  return {
    build: rel.tag.replace(/^\D+/, "") || "1",
    date: rel.date || new Date().toISOString(),
    size: ipa.size || undefined,
  };
}

/** For the status check: whether a key is set and what GitHub answers, never the key itself. */
export async function releaseStatus(): Promise<Record<string, unknown>> {
  const out: Record<string, unknown> = { key: token() !== null };
  try {
    const res = await fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
      headers: apiHeaders("application/vnd.github+json"),
      signal: AbortSignal.timeout(10_000),
    });
    out.release = res.status;
    if (res.ok) {
      const r = (await res.json()) as Record<string, unknown>;
      out.tag = r["tag_name"];
      out.files = ((r["assets"] as Record<string, unknown>[] | undefined) ?? []).map((a) => a["name"]);
    }
  } catch (e) {
    out.release = `failed: ${(e as Error).message}`;
  }
  cache = null;
  // Test with the owner's copy so the check never counts as a visitor download.
  const file = (await fetchReleaseFile("Mailbox-owner.dmg")) ?? (await fetchReleaseFile("Mailbox.dmg"));
  out.download = file ? "ok" : "failed";
  try {
    await file?.body?.cancel();
  } catch {
    /* only checking */
  }
  return out;
}
