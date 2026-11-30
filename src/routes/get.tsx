import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useState, type ReactNode } from "react";

import { GLASS, NIGHT, PAGE_BG, SiteFooter, SiteHeader } from "@/components/site";

// /get?k=<download key> — a buyer's personal download page: the Mac app, the iPhone app file,
// and a guided install that keeps the iPhone app updated.
export const Route = createFileRoute("/get")({
  head: () => ({
    meta: [{ title: "Your downloads — Mailbox" }, { name: "robots", content: "noindex" }],
  }),
  component: GetPage,
});

type Access = { state: "loading" } | { state: "none" } | { state: "ok"; key: string; plan: string };

function GetPage() {
  const [access, setAccess] = useState<Access>({ state: "loading" });
  const [method, setMethod] = useState<"sideload" | "altstore" | "sideloadly">("sideload");

  useEffect(() => {
    const k = new URLSearchParams(window.location.search).get("k") ?? "";
    if (!k) {
      setAccess({ state: "none" });
      return;
    }
    fetch(`/api/access?k=${encodeURIComponent(k)}`)
      .then((r) => r.json())
      .then((d: { ok?: boolean; key?: string; plan?: string }) =>
        setAccess(d.ok && d.key ? { state: "ok", key: d.key, plan: d.plan ?? "" } : { state: "none" }),
      )
      .catch(() => setAccess({ state: "none" }));
  }, []);

  const origin = typeof window === "undefined" ? "https://mailbox.omniiii.com" : window.location.origin;
  const key = access.state === "ok" ? access.key : "";
  const source = `${origin}/api/altstore?k=${encodeURIComponent(key)}`;

  return (
    <div className={`min-h-screen font-sans text-[#111617] ${PAGE_BG}`}>
      <section className={`relative -mb-px overflow-hidden ${NIGHT}`}>
        <SiteHeader />
        <div className="relative mx-auto flex max-w-[760px] flex-col items-center px-5 pb-28 pt-12 text-center text-white sm:pb-32 sm:pt-16">
          <img
            src="/app-icon.png"
            alt=""
            width={80}
            height={80}
            className="h-16 w-16 rounded-[18px] shadow-[0_18px_50px_rgba(0,0,0,0.45)] ring-1 ring-white/15 sm:h-20 sm:w-20"
          />
          <h1 className="mt-6 font-display text-[clamp(36px,6vw,60px)] font-medium leading-[1.05] tracking-[-0.035em]">
            Your Mailbox downloads
          </h1>
          <p className="mt-4 max-w-[540px] text-[17px] leading-relaxed text-white/75">
            {access.state === "ok"
              ? "Mac and iPhone, any time. Bookmark this page — it's your personal link."
              : access.state === "loading"
                ? "Checking your purchase…"
                : "This page is for Premium and Lifetime members. Open it from the link on your thank-you page."}
          </p>
        </div>
      </section>

      <main className="mx-auto -mt-16 flex max-w-[960px] flex-col gap-5 px-5 pb-24 sm:-mt-20 sm:px-6">
        {access.state === "none" && (
          <article className={`relative rounded-[14px] p-6 text-center sm:p-8 ${GLASS}`}>
            <h2 className="text-[20px] font-medium">No purchase found for this link</h2>
            <p className="mx-auto mt-2 max-w-[520px] text-[15px] leading-relaxed text-[#4A5557]">
              The Mac app is free for everyone. The iPhone app download comes with Premium and Lifetime.
            </p>
            <div className="mt-5 flex flex-wrap justify-center gap-2.5">
              <a href="/download" className="inline-flex h-11 items-center rounded-[10px] bg-[#111617] px-5 text-[14.5px] font-medium text-white hover:bg-[#263032]">
                Download for Mac
              </a>
              <a href="/#pricing" className="inline-flex h-11 items-center rounded-[10px] border border-[#D5DCDC] bg-white/70 px-5 text-[14.5px] font-medium hover:bg-white">
                See plans
              </a>
            </div>
          </article>
        )}

        {access.state === "ok" && (
          <>
            <div className="grid gap-5 sm:grid-cols-2">
              <DownloadCard
                title="Mac"
                detail="macOS 14 or later. Drag Mailbox to Applications. The first time, open System Settings → Privacy & Security → Open Anyway."
                icon="M3 5h18v11H3zM8 20h8M12 16v4"
              >
                <a href="/download" className="inline-flex h-11 w-full items-center justify-center rounded-[10px] bg-[#111617] text-[14.5px] font-medium text-white hover:bg-[#263032]">
                  Download for Mac
                </a>
              </DownloadCard>
              <DownloadCard
                title="iPhone"
                detail="iOS 17 or later. Easiest: Sideload, our free Mac app, gets it and installs it in one click. Steps below."
                icon="M7 2h10v20H7zM11 18h2"
              >
                <a href={`/api/ipa?k=${encodeURIComponent(key)}`} className="inline-flex h-11 w-full items-center justify-center rounded-[10px] bg-[#111617] text-[14.5px] font-medium text-white hover:bg-[#263032]">
                  Download iPhone app (.ipa)
                </a>
              </DownloadCard>
            </div>

            <article className={`relative rounded-[14px] p-6 sm:p-8 ${GLASS}`}>
              <div className="flex flex-wrap items-end justify-between gap-4">
                <div>
                  <h2 className="text-[22px] font-medium tracking-[-0.01em]">Install on your iPhone</h2>
                  <p className="mt-1 text-[15px] text-[#4A5557]">Pick one. All are free and use your own Apple ID.</p>
                </div>
                <div role="tablist" aria-label="Install method" className="flex rounded-xl border border-[#D5DCDC] bg-white/60 p-1">
                  {(
                    [
                      ["sideload", "Sideload (easiest)"],
                      ["altstore", "AltStore / SideStore"],
                      ["sideloadly", "Sideloadly"],
                    ] as const
                  ).map(([m, label]) => (
                    <button
                      key={m}
                      type="button"
                      role="tab"
                      aria-selected={method === m}
                      onClick={() => setMethod(m)}
                      className={`h-10 rounded-[9px] px-4 text-sm font-medium ${method === m ? "bg-[#111617] text-white" : "text-[#5B6669]"}`}
                    >
                      {label}
                    </button>
                  ))}
                </div>
              </div>

              {method === "sideload" ? (
                <div className="mt-6 grid gap-6 lg:grid-cols-[minmax(0,1fr)_300px]">
                  <Steps
                    items={[
                      <>Download <b>Sideload</b>, our free one-button Mac app, and open it once (the first time: System Settings → Privacy &amp; Security → Open Anyway).</>,
                      <>Press <b>Open in Sideload</b>. Sideload gets the newest iPhone app by itself, no file to find. Plug in your iPhone with a cable; after the first install, it works over Wi-Fi.</>,
                      <>Enter your Apple ID and press <b>Install Mailbox</b>. Type the 6-digit code from Apple if it asks.</>,
                      <>On the iPhone, open Settings → General → VPN &amp; Device Management and trust your Apple ID.</>,
                      <>With a free Apple ID the app lasts 7 days: open Sideload and press the button again to renew or update, over Wi-Fi, no cable.</>,
                    ]}
                  />
                  <div className="flex flex-col gap-2.5 rounded-[12px] border border-[#111617]/[0.06] bg-white p-4">
                    <span className="text-[13px] font-medium text-[#5B6669]">On your Mac</span>
                    <a href="/sideload" className="inline-flex h-11 items-center justify-center rounded-[10px] bg-[#111617] text-[14.5px] font-medium text-white hover:bg-[#263032]">
                      Download Sideload
                    </a>
                    <a href={`sideload://open?k=${encodeURIComponent(key)}`} className="inline-flex h-11 items-center justify-center rounded-[10px] border border-[#D5DCDC] bg-white text-[14.5px] font-medium hover:bg-[#F6F7F7]">
                      Open in Sideload
                    </a>
                    <span className="text-center text-[12px] text-[#5B6669]">Free · macOS 14 or later</span>
                  </div>
                </div>
              ) : method === "altstore" ? (
                <div className="mt-6 grid gap-6 lg:grid-cols-[minmax(0,1fr)_300px]">
                  <Steps
                    items={[
                      <>Install <b>AltStore</b> (altstore.io) or <b>SideStore</b> (sidestore.io) on your iPhone. Each has a short setup guide.</>,
                      <>On your iPhone, tap the button for the one you installed. It adds Mailbox as a source.</>,
                      <>Open the source in AltStore or SideStore and tap <b>Get</b> next to Mailbox.</>,
                      <>That's it. New versions show up in AltStore or SideStore, which also refreshes the app before it expires.</>,
                    ]}
                  />
                  <div className="flex flex-col gap-2.5 rounded-[12px] border border-[#111617]/[0.06] bg-white p-4">
                    <span className="text-[13px] font-medium text-[#5B6669]">On your iPhone</span>
                    <a href={`altstore://source?url=${encodeURIComponent(source)}`} className="inline-flex h-11 items-center justify-center rounded-[10px] bg-[#111617] text-[14.5px] font-medium text-white hover:bg-[#263032]">
                      Add to AltStore
                    </a>
                    <a href={`sidestore://source?url=${encodeURIComponent(source)}`} className="inline-flex h-11 items-center justify-center rounded-[10px] bg-[#111617] text-[14.5px] font-medium text-white hover:bg-[#263032]">
                      Add to SideStore
                    </a>
                    <CopyLink text={source} />
                  </div>
                </div>
              ) : (
                <div className="mt-6">
                  <Steps
                    items={[
                      <>On your Mac or Windows PC, install <b>Sideloadly</b> (sideloadly.io) and connect your iPhone with a cable.</>,
                      <>Download the iPhone app above and drag <b>Mailbox.ipa</b> into Sideloadly.</>,
                      <>Enter your Apple ID and press <b>Start</b>. Sideloadly signs the app for your phone and installs it.</>,
                      <>On the iPhone, open Settings → General → VPN &amp; Device Management, trust your Apple ID, then turn on Developer Mode if asked.</>,
                      <>With a free Apple ID the app works for 7 days; reinstall the same way to renew, or to update to a newer version from this page.</>,
                    ]}
                  />
                </div>
              )}
            </article>
          </>
        )}
      </main>
      <SiteFooter />
    </div>
  );
}

function DownloadCard({ title, detail, icon, children }: { title: string; detail: string; icon: string; children: ReactNode }) {
  return (
    <article className={`relative flex flex-col gap-4 rounded-[14px] p-6 sm:p-7 ${GLASS}`}>
      <div className="flex items-center gap-3">
        <span className="flex h-10 w-10 items-center justify-center rounded-[10px] bg-[#4A5560]/[0.08] text-[#4A5560]">
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
            <path d={icon} />
          </svg>
        </span>
        <h2 className="text-[20px] font-medium">{title}</h2>
      </div>
      <p className="text-[14.5px] leading-relaxed text-[#4A5557]">{detail}</p>
      <div className="mt-auto">{children}</div>
    </article>
  );
}

function Steps({ items }: { items: ReactNode[] }) {
  return (
    <ol className="flex flex-col gap-4">
      {items.map((it, i) => (
        <li key={i} className="flex gap-3.5 text-[15px] leading-relaxed text-[#2A3335]">
          <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full border border-[#C9D2D1] bg-white text-[13px] font-semibold text-[#111617]">
            {i + 1}
          </span>
          <span className="pt-0.5">{it}</span>
        </li>
      ))}
    </ol>
  );
}

function CopyLink({ text }: { text: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <button
      type="button"
      onClick={() => {
        navigator.clipboard?.writeText(text).then(
          () => {
            setCopied(true);
            setTimeout(() => setCopied(false), 1800);
          },
          () => undefined,
        );
      }}
      className="inline-flex h-10 items-center justify-center rounded-[10px] border border-[#D5DCDC] bg-white/70 text-[13.5px] font-medium text-[#3C4749] hover:bg-white"
    >
      {copied ? "Copied" : "Copy source link"}
    </button>
  );
}
