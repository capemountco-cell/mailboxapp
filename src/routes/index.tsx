import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";

import { SiteFooter, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Mailbox — email that sorts itself" },
      {
        name: "description",
        content:
          "Mailbox for iPhone and Mac: junk stays out, important mail comes first, and anything else can wait until later with one swipe.",
      },
      { property: "og:title", content: "Mailbox — email that sorts itself" },
      {
        property: "og:description",
        content: "Junk stays out. Important mail comes first. Anything else can wait.",
      },
    ],
  }),
  component: Index,
});

// Stand-in photos (Pexels, free to use). Replace the files in public/photos before launch.
const PHOTOS = {
  hero: "/photos/hero.jpg",
  noise: "/photos/noise.jpg",
  cta: "/photos/cta.jpg",
  train: "/photos/train.jpg",
  cafe: "/photos/cafe.jpg",
};

const display = "font-display font-light tracking-[-0.03em]";

function Chevron({ className = "" }: { className?: string }) {
  return (
    <svg
      aria-hidden
      className={className}
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.2"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="M9 6l6 6-6 6" />
    </svg>
  );
}

function Initial({ letter, ink, tint }: { letter: string; ink: string; tint: string }) {
  return (
    <span
      aria-hidden
      className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-sm font-semibold"
      style={{ background: tint, color: ink }}
    >
      {letter}
    </span>
  );
}

function Index() {
  const [device, setDevice] = useState<"iphone" | "mac">("iphone");

  return (
    <div className="min-h-screen bg-white font-sans text-[#17171A]">
      <SiteHeader />
      <main>
        {/* Hero */}
        <section className="mx-auto max-w-[1360px] px-5 pt-2 sm:px-6">
          <div className="relative flex min-h-[560px] flex-col justify-end overflow-hidden rounded-[28px] sm:min-h-[680px]">
            <img
              src={PHOTOS.hero}
              alt="A woman smiling at her phone on a sunny street"
              className="absolute inset-0 h-full w-full object-cover object-[center_30%]"
            />
            <div
              aria-hidden
              className="absolute inset-0 bg-gradient-to-b from-transparent from-20% via-black/45 via-55% to-black/80 sm:from-40% sm:via-transparent sm:to-black/65"
            />
            <div className="relative flex flex-wrap items-end justify-between gap-8 p-7 sm:p-12">
              <div className="flex min-w-0 flex-[1_1_520px] flex-col gap-4">
                <span className="inline-flex h-[30px] items-center gap-2 self-start rounded-full border border-white/35 bg-white/20 px-3 text-[13px] font-medium text-white backdrop-blur">
                  <span aria-hidden className="h-1.5 w-1.5 rounded-full bg-white" />
                  For iPhone and Mac
                </span>
                <h1
                  className={`${display} text-[clamp(44px,6.4vw,92px)] leading-none tracking-[-0.04em] text-white`}
                >
                  Email that
                  <br />
                  sorts itself.
                </h1>
              </div>
              <div className="flex flex-[0_1_360px] flex-col gap-4 text-white">
                <p className="text-base leading-relaxed text-white/90">
                  Junk stays out. Important mail comes first. Anything else can wait until later
                  with one swipe. Works with Gmail, iCloud, Yahoo and more.
                </p>
                <a
                  href="#get"
                  className="inline-flex h-[50px] items-center gap-2 self-start rounded-full bg-white px-6 text-[15px] font-semibold text-[#17171A]"
                >
                  Get Mailbox free <Chevron />
                </a>
              </div>
            </div>
          </div>
        </section>

        {/* Statement */}
        <section
          id="features"
          className="mx-auto flex max-w-[1360px] scroll-mt-6 flex-wrap gap-12 px-5 pb-16 pt-20 sm:px-6 sm:pb-[72px] sm:pt-24"
        >
          <div className="flex flex-[1_1_300px] flex-col justify-between gap-8">
            <span className="flex items-center gap-2 text-base font-medium">
              <svg aria-hidden width="14" height="14" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 1l2.6 8.4L23 12l-8.4 2.6L12 23l-2.6-8.4L1 12l8.4-2.6z" />
              </svg>
              Only what matters
            </span>
            <div className="flex max-w-[340px] flex-col gap-2.5">
              <p className="text-[15px] leading-relaxed text-[#4A4950]">
                Bank, security and account alerts always get through. Newsletters and promotions
                wait quietly in Noise, with one-tap unsubscribe.
              </p>
              <p className="text-[13px] text-[#6B6A70]">
                Filtering runs on your device. Your email is never stored on our servers.
              </p>
            </div>
          </div>
          <div className="flex min-w-0 flex-[2_1_600px] flex-col gap-8">
            <h2 className={`${display} text-[clamp(32px,3.6vw,52px)] leading-[1.1]`}>
              Your inbox, down to the emails that need you.{" "}
              <span className="text-[#8D8C92]">Everything else waits its turn.</span>
            </h2>
            <div className="flex flex-wrap gap-3">
              <img
                src={PHOTOS.train}
                alt="A woman reading email on her phone on a train"
                className="h-[120px] w-[120px] rounded-2xl object-cover"
              />
              <img
                src={PHOTOS.cafe}
                alt="A woman checking her phone in a café"
                className="h-[120px] w-[120px] rounded-2xl object-cover"
              />
              <div className="flex min-h-[120px] flex-[1_1_260px] items-center justify-between gap-4 rounded-2xl bg-[#F6F5F3] p-4">
                <div className="flex flex-col gap-1">
                  <span className="font-display text-[22px] tracking-tight">Free to start</span>
                  <span className="text-[13.5px] text-[#6B6A70]">
                    Filtering, one account and 30 smart summaries a month.
                  </span>
                </div>
                <div className="flex h-[88px] w-24 shrink-0 flex-col items-center justify-center gap-0.5 rounded-xl bg-white">
                  <span className="font-display text-[28px] tracking-tight">3 days</span>
                  <span className="text-xs text-[#6B6A70]">Premium trial</span>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Big photo card */}
        <section className="mx-auto max-w-[1360px] px-5 sm:px-6">
          <div className="relative flex min-h-[480px] flex-col justify-end overflow-hidden rounded-[28px] sm:min-h-[560px]">
            <img
              src={PHOTOS.noise}
              alt="A woman reading her phone by a window"
              className="absolute inset-0 h-full w-full object-cover"
            />
            <div
              aria-hidden
              className="absolute inset-0 bg-gradient-to-t from-black/80 via-black/45 to-black/10 sm:bg-gradient-to-r sm:from-black/70 sm:via-black/40 sm:to-black/15"
            />
            <div className="relative flex max-w-[560px] flex-col gap-3.5 p-7 text-white sm:p-12">
              <span className="text-[13px] font-semibold uppercase tracking-[0.05em] text-white/80">
                Noise
              </span>
              <h3 className={`${display} text-[clamp(32px,3.4vw,48px)] leading-[1.05]`}>
                Newsletters, handled.
              </h3>
              <p className="text-base leading-relaxed text-white/90">
                Promotions and daily blasts are grouped by sender, never notify you, and clear in
                one tap. Scams go to Spam with the reason in plain English.
              </p>
              <a
                href="#how"
                className="self-start text-[15px] font-medium underline underline-offset-4"
              >
                See how it sorts →
              </a>
            </div>
          </div>
        </section>

        {/* Two cards */}
        <section className="mx-auto grid max-w-[1360px] gap-4 px-5 pt-4 sm:px-6 lg:grid-cols-2">
          <article className="flex flex-col gap-3.5 overflow-hidden rounded-[28px] bg-[#F6F5F3] px-7 pt-9 sm:px-10 sm:pt-10">
            <h3 className="font-display text-[30px] tracking-tight">Snooze with a swipe</h3>
            <p className="text-[15.5px] leading-relaxed text-[#4A4950]">
              Swipe left, pick a time, and it comes back when you’re ready — tomorrow morning, this
              weekend or next week.
            </p>
            <div className="mt-5 w-full max-w-[440px] self-center rounded-t-[22px] bg-white px-[18px] pt-[18px] shadow-[0_10px_40px_rgba(23,23,26,0.08)]">
              <div className="flex items-center gap-3 border-b border-[#EFECE6] py-3">
                <Initial letter="D" ink="#B3261E" tint="#FDE8E4" />
                <div className="flex flex-1 flex-col gap-0.5">
                  <span className="text-[14.5px] font-bold">DocuSign</span>
                  <span className="text-[13.5px] text-[#6B6A70]">Lease renewal — please sign</span>
                </div>
                <span className="text-[12.5px] text-[#6B6A70]">9:41</span>
              </div>
              <div className="relative flex items-center border-b border-[#EFECE6] py-3">
                <div className="mr-28 flex flex-1 flex-col gap-0.5 pl-12">
                  <span className="text-[14.5px] font-semibold">Maya Chen</span>
                  <span className="text-[13.5px] text-[#6B6A70]">Dinner Thursday?</span>
                </div>
                <span className="absolute -right-[18px] bottom-0 top-0 flex w-[130px] items-center justify-center gap-1.5 bg-[#F2B230] text-sm font-semibold">
                  <svg
                    aria-hidden
                    width="16"
                    height="16"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="2"
                    strokeLinecap="round"
                  >
                    <circle cx="12" cy="13" r="8" />
                    <path d="M12 9v4l2.5 2" />
                  </svg>
                  Later
                </span>
              </div>
              <div className="flex items-center gap-3 pb-[18px] pt-3">
                <div className="flex flex-1 flex-col gap-0.5 pl-12">
                  <span className="text-[14.5px] font-medium text-[#3A393F]">Alex Rivera</span>
                  <span className="text-[13.5px] text-[#6B6A70]">Photos from the trip</span>
                </div>
                <span className="text-[12.5px] text-[#6B6A70]">Sat</span>
              </div>
            </div>
          </article>
          <article className="flex flex-col gap-3.5 overflow-hidden rounded-[28px] bg-[#F6F5F3] px-7 pt-9 sm:px-10 sm:pt-10">
            <h3 className="font-display text-[30px] tracking-tight">A doorbell for strangers</h3>
            <p className="text-[15.5px] leading-relaxed text-[#4A4950]">
              The first email from someone new waits for a yes or no. Your answer applies to
              everything they send, past and future.
            </p>
            <div className="mt-5 flex w-full max-w-[440px] flex-col gap-3.5 self-center rounded-t-[22px] bg-white p-[22px] shadow-[0_10px_40px_rgba(23,23,26,0.08)]">
              <span className="text-[12.5px] font-semibold text-[#2F6FEB]">
                First email from Jordan Lee
              </span>
              <div className="flex items-center gap-3">
                <Initial letter="J" ink="#1F4FB8" tint="#E3EBFD" />
                <div className="flex flex-col gap-0.5">
                  <span className="text-[15px] font-semibold">
                    Want their emails in your Inbox?
                  </span>
                  <span className="text-[13.5px] text-[#6B6A70]">
                    “Quick question about the apartment”
                  </span>
                </div>
              </div>
              <div aria-hidden className="grid grid-cols-3 gap-2 pb-2.5">
                <span className="flex h-11 items-center justify-center rounded-full bg-[#17171A] text-[14.5px] font-semibold text-white">
                  Yes
                </span>
                <span className="flex h-11 items-center justify-center rounded-full bg-[#EFECE6] text-[14.5px] font-semibold">
                  Noise
                </span>
                <span className="flex h-11 items-center justify-center rounded-full bg-[#EFECE6] text-[14.5px] font-semibold">
                  Block
                </span>
              </div>
            </div>
          </article>
        </section>

        {/* How it works */}
        <section
          id="how"
          className="mx-auto flex max-w-[1360px] scroll-mt-6 flex-col items-center gap-7 px-5 pt-24 sm:px-6 sm:pt-28"
        >
          <h2 className={`${display} text-center text-[clamp(32px,3.6vw,52px)] leading-[1.1]`}>
            Calm on your phone. <span className="text-[#8D8C92]">Quick on your Mac.</span>
          </h2>
          <div
            role="tablist"
            aria-label="Device"
            className="flex rounded-full border border-[#E6E2DB] bg-[#F3F1ED] p-1"
          >
            {(["iphone", "mac"] as const).map((d) => (
              <button
                key={d}
                role="tab"
                aria-selected={device === d}
                onClick={() => setDevice(d)}
                className={`h-11 rounded-full px-6 text-[15px] transition ${
                  device === d
                    ? "bg-white font-medium shadow-[0_1px_4px_rgba(0,0,0,0.08)]"
                    : "text-[#6B6A70]"
                }`}
              >
                {d === "iphone" ? "iPhone" : "Mac"}
              </button>
            ))}
          </div>
          <div className="grid w-full overflow-hidden rounded-[28px] border border-[#ECE9E3] bg-[#F6F5F3] lg:grid-cols-2">
            <div className="flex flex-col gap-2.5 border-b border-[#ECE9E3] p-7 sm:p-10 lg:border-b-0 lg:border-r">
              <h3 className="text-[17px] font-semibold">Important comes first</h3>
              <p className="max-w-[440px] text-[15px] leading-relaxed text-[#4A4950]">
                {device === "iphone"
                  ? "Things to sign, deliveries and bills due get a place at the top — and a nudge only when it matters."
                  : "The same mail, sorted the same way, with single-key shortcuts: E to archive, L for later, R to reply."}
              </p>
              <div className="relative mt-5 h-[260px]">
                <div className="absolute left-[4%] top-5 flex w-[min(280px,85%)] -rotate-2 items-center gap-3 rounded-2xl bg-white px-4 py-3.5 shadow-[0_8px_30px_rgba(23,23,26,0.08)]">
                  <Initial letter="D" ink="#B3261E" tint="#FDE8E4" />
                  <div className="flex flex-col gap-0.5">
                    <span className="text-xs font-semibold text-[#A8331F]">Important</span>
                    <span className="text-sm font-semibold">Sign by Friday</span>
                  </div>
                </div>
                <div className="absolute left-[14%] top-[110px] flex w-[min(280px,85%)] items-center gap-3 rounded-2xl bg-white px-4 py-3.5 shadow-[0_8px_30px_rgba(23,23,26,0.08)] sm:left-[30%]">
                  <Initial letter="S" ink="#1D6B3A" tint="#E3F1E7" />
                  <div className="flex flex-col gap-0.5">
                    <span className="text-xs font-semibold text-[#1D6B3A]">Money</span>
                    <span className="text-sm font-semibold">Your payout is on the way</span>
                  </div>
                </div>
                <div className="absolute left-[8%] top-[196px] flex items-center gap-2 rounded-xl bg-white px-3.5 py-2.5 text-[13px] font-medium shadow-[0_6px_20px_rgba(23,23,26,0.06)]">
                  <svg
                    aria-hidden
                    width="14"
                    height="14"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="#1D6B3A"
                    strokeWidth="2.4"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  >
                    <path d="M5 12l5 5L20 7" />
                  </svg>
                  Package delivered
                </div>
              </div>
            </div>
            <div className="flex flex-col gap-2.5 p-7 sm:p-10">
              <h3 className="text-[17px] font-semibold">One-line summaries</h3>
              <p className="max-w-[440px] text-[15px] leading-relaxed text-[#4A4950]">
                Every email gets a plain sentence saying what it wants, plus quick replies you can
                tap and edit.
              </p>
              <div className="mt-5 flex max-w-[420px] flex-col gap-2.5">
                <div className="flex flex-col gap-1 rounded-2xl bg-white px-[18px] py-4 shadow-[0_8px_30px_rgba(23,23,26,0.06)]">
                  <span className="text-[12.5px] font-semibold text-[#6B6A70]">In short</span>
                  <span className="text-[15px] leading-snug">
                    Maya asks if 7pm at Lupa on Thursday works for you.
                  </span>
                </div>
                <div className="flex flex-wrap gap-2">
                  {["Sounds great, see you then", "Can we do 8?"].map((r) => (
                    <span
                      key={r}
                      className="flex h-[38px] items-center rounded-full border border-[#968872] bg-white px-3.5 text-sm font-medium"
                    >
                      {r}
                    </span>
                  ))}
                </div>
              </div>
            </div>
            <div className="flex flex-wrap items-center justify-between gap-6 border-t border-[#ECE9E3] p-7 sm:p-10 lg:col-span-2">
              <div className="flex max-w-[520px] flex-col gap-2.5">
                <h3 className="text-[17px] font-semibold">Find it by describing it</h3>
                <p className="text-[15px] leading-relaxed text-[#4A4950]">
                  “The lease PDF from last month.” Search understands what you mean and finds the
                  file, not just the words.
                </p>
              </div>
              <div className="flex w-full flex-col gap-2.5 sm:w-auto sm:flex-[0_1_460px]">
                <div className="flex h-[50px] items-center gap-2.5 rounded-full border-[1.5px] border-[#17171A] bg-white px-[18px] text-[15px]">
                  <svg
                    aria-hidden
                    width="18"
                    height="18"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="2"
                    strokeLinecap="round"
                  >
                    <circle cx="11" cy="11" r="6.5" />
                    <path d="M16 16l4 4" />
                  </svg>
                  the lease pdf from last month
                </div>
                <div className="flex items-center gap-3 rounded-[14px] bg-white p-3">
                  <span
                    aria-hidden
                    className="flex h-10 w-[34px] items-end justify-center rounded-md bg-[#FDE8E4] pb-1.5 text-[10px] font-extrabold text-[#B3261E]"
                  >
                    PDF
                  </span>
                  <div className="flex flex-col gap-0.5">
                    <span className="text-sm font-semibold">Lease_Renewal_4B.pdf</span>
                    <span className="text-[12.5px] text-[#6B6A70]">
                      Greenway Properties · Nov 12
                    </span>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Pricing */}
        <section
          id="pricing"
          className="mx-auto flex max-w-[1360px] scroll-mt-6 flex-col gap-8 px-5 pt-24 sm:px-6 sm:pt-28"
        >
          <div className="flex flex-wrap items-end justify-between gap-6">
            <h2 className={`${display} text-[clamp(32px,3.6vw,52px)] leading-[1.1]`}>
              Simple pricing. <span className="text-[#8D8C92]">Every device.</span>
            </h2>
            <p className="max-w-[420px] text-[15.5px] leading-relaxed text-[#4A4950]">
              Start free. Premium adds unlimited accounts and summaries, describe-it search, the
              file finder, quick replies and Send later.
            </p>
          </div>
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {[
              {
                name: "Free",
                price: "$0",
                unit: "",
                note: "Filtering, one account, 30 smart summaries a month.",
              },
              {
                name: "Monthly",
                price: "$0.99",
                unit: " / month",
                note: "3-day free trial. Cancel any time.",
              },
              {
                name: "Yearly",
                price: "$9.99",
                unit: " / year",
                note: "3-day free trial. Cancel any time.",
                best: true,
              },
              {
                name: "Lifetime",
                price: "$19.99",
                unit: " once",
                note: "Pay once, yours forever.",
              },
            ].map((p) => (
              <div
                key={p.name}
                className={`flex flex-col gap-2.5 rounded-3xl p-7 ${
                  p.best ? "bg-[#17171A] text-white" : "border border-[#E6E2DB]"
                }`}
              >
                <span className="flex items-center justify-between text-[15px] font-semibold">
                  {p.name}
                  {p.best && (
                    <span className="rounded-full bg-white/15 px-2.5 py-0.5 text-xs">
                      Best value
                    </span>
                  )}
                </span>
                <span className="font-display text-[40px] tracking-tight">
                  {p.price}
                  <span className={`text-base ${p.best ? "text-[#B9B8BD]" : "text-[#6B6A70]"}`}>
                    {p.unit}
                  </span>
                </span>
                <span
                  className={`text-sm leading-relaxed ${p.best ? "text-[#C9C7CC]" : "text-[#6B6A70]"}`}
                >
                  {p.note}
                </span>
              </div>
            ))}
          </div>
        </section>

        {/* Call to action */}
        <section
          id="get"
          className="mx-auto max-w-[1360px] scroll-mt-6 px-5 pt-24 sm:px-6 sm:pt-28"
        >
          <div className="relative flex min-h-[420px] items-center justify-center overflow-hidden rounded-[28px] text-center">
            <img
              src={PHOTOS.cta}
              alt="A woman laughing at something on her phone"
              className="absolute inset-0 h-full w-full object-cover object-[center_25%]"
            />
            <div aria-hidden className="absolute inset-0 bg-black/50" />
            <div className="relative flex flex-col items-center gap-5 px-6 py-12 text-white">
              <h2 className={`${display} text-[clamp(36px,4.4vw,64px)] leading-[1.02]`}>
                A calmer inbox,
                <br />
                starting today.
              </h2>
              <p className="max-w-md text-[15px] text-white/85">
                Mailbox is in early access for iPhone (iOS 17+) and Mac (macOS 14+).
              </p>
            </div>
          </div>
        </section>
      </main>
      <SiteFooter />
    </div>
  );
}
