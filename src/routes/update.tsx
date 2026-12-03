import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";

import { GLASS, NIGHT, PAGE_BG, SiteFooter, SiteHeader } from "@/components/site";

// /update — where the iPhone app's "A newer Mailbox is ready · Update" (and "Renew") line lands
// when Sideload for iPhone isn't there to take it. One job: get the update on with Sideload.
export const Route = createFileRoute("/update")({
  head: () => ({
    meta: [{ title: "Update Mailbox — Mailbox" }, { name: "robots", content: "noindex" }],
  }),
  component: UpdatePage,
});

function UpdatePage() {
  return (
    <div className={`min-h-screen font-sans text-[#111617] ${PAGE_BG}`}>
      <section className={`relative -mb-px overflow-hidden ${NIGHT}`}>
        <SiteHeader />
        <div className="relative mx-auto flex max-w-[640px] flex-col items-center px-5 pb-28 pt-10 text-center text-white sm:pb-32 sm:pt-14">
          <img
            src="/sideload-icon.png"
            alt=""
            width={80}
            height={80}
            className="h-16 w-16 rounded-[18px] shadow-[0_18px_50px_rgba(0,0,0,0.45)] ring-1 ring-white/15 sm:h-20 sm:w-20"
          />
          <h1 className="mt-6 font-display text-[clamp(34px,6vw,56px)] font-medium leading-[1.05] tracking-[-0.035em]">
            Update Mailbox
          </h1>
          <p className="mt-4 max-w-[460px] text-[16.5px] leading-relaxed text-white/75">
            A newer Mailbox is ready. Sideload puts it on your iPhone in one tap, over Wi-Fi.
          </p>
        </div>
      </section>

      <main className="mx-auto -mt-16 flex max-w-[560px] flex-col gap-4 px-4 pb-24 sm:-mt-20 sm:px-6">
        <article className={`relative flex flex-col gap-3.5 rounded-[14px] p-5 sm:p-7 ${GLASS}`}>
          <span className="text-[13px] font-medium text-[#5B6669]">Already have Sideload?</span>
          <a
            href="sideload://update"
            className="inline-flex h-12 items-center justify-center rounded-[10px] bg-[#111617] text-[15px] font-medium text-white hover:bg-[#263032]"
          >
            Open Sideload
          </a>
          <p className="text-[14px] leading-relaxed text-[#4A5557]">
            Using Sideload on your Mac? Open it there and press <b className="text-[#111617]">Put on iPhone</b>. Keep
            your iPhone on the same Wi-Fi.
          </p>
        </article>

        <article className={`relative flex flex-col gap-3.5 rounded-[14px] p-5 sm:p-7 ${GLASS}`}>
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 items-center justify-center rounded-[10px] bg-[#4A5560]/[0.08] text-[#4A5560]">
              <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
                <path d="M3 5h18v11H3zM8 20h8M12 16v4" />
              </svg>
            </span>
            <div className="flex flex-col">
              <h2 className="text-[18px] font-medium">Get Sideload</h2>
              <span className="text-[12.5px] text-[#5B6669]">Free Mac app · macOS 14 or later</span>
            </div>
          </div>
          <p className="text-[14px] leading-relaxed text-[#2A3335]">
            Sideload runs on a Mac. On your Mac, open this address to download it:
          </p>
          <CopyAddress text="mailbox.omniiii.com/sideload" />
          <a
            href="/sideload"
            className="inline-flex h-11 items-center justify-center rounded-[10px] border border-[#D5DCDC] bg-white/70 text-[14.5px] font-medium hover:bg-white"
          >
            Download Sideload
          </a>
        </article>

        <p className="px-4 text-center text-[12.5px] leading-relaxed text-[#5B6669]">
          With a free Apple ID, Mailbox needs renewing every 7 days. The same button in Sideload renews it.
        </p>
      </main>

      <SiteFooter />
    </div>
  );
}

function CopyAddress({ text }: { text: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <div className="flex h-11 items-center gap-2 rounded-[10px] border border-[#E2E5E7] bg-[#F4F5F6] pl-3 pr-1.5">
      <span className="flex-1 truncate text-[14px] font-medium">{text}</span>
      <button
        type="button"
        onClick={() => {
          navigator.clipboard?.writeText(`https://${text}`).then(
            () => {
              setCopied(true);
              setTimeout(() => setCopied(false), 1800);
            },
            () => undefined,
          );
        }}
        className="h-8 rounded-[8px] border border-[#D5DCDC] bg-white px-3 text-[13px] font-medium hover:bg-[#F6F7F7]"
      >
        {copied ? "Copied" : "Copy"}
      </button>
    </div>
  );
}
