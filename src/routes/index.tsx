import { createFileRoute } from "@tanstack/react-router";
import { useState, type ReactNode } from "react";

import { GLASS, PAGE_BG, SiteFooter, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Mailbox — email that sorts itself, quietly" },
      {
        name: "description",
        content:
          "Mailbox for iPhone and Mac: junk stays out, what matters rises to the top, and everything else waits until you're ready.",
      },
      { property: "og:title", content: "Mailbox — email that sorts itself, quietly" },
      {
        property: "og:description",
        content: "Junk stays out. What matters rises to the top. The rest waits for you.",
      },
    ],
  }),
  component: Index,
});

const H2 = "text-[clamp(32px,3.4vw,48px)] font-medium leading-[1.1] tracking-[-0.035em]";
const MUTED = "text-[#4A5557]";

function SearchGlyph({ size = 14 }: { size?: number }) {
  return (
    <svg
      aria-hidden
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="#7A8487"
      strokeWidth="2"
      strokeLinecap="round"
    >
      <circle cx="11" cy="11" r="6.5" />
      <path d="M16 16l4 4" />
    </svg>
  );
}

/* ---------- the app, drawn ---------- */

function Row({
  from,
  time,
  subject,
  gist,
  initial,
  dark,
  selected,
  quiet,
  pdf,
}: {
  from: string;
  time: string;
  subject: string;
  gist?: string;
  initial?: string;
  dark?: boolean;
  selected?: boolean;
  quiet?: boolean;
  pdf?: boolean;
}) {
  return (
    <div
      className={`mx-2 flex gap-3 rounded-xl p-3 ${selected ? "bg-[#EDF4F3]" : ""} ${initial ? "" : "pl-14"}`}
    >
      {initial && (
        <span
          aria-hidden
          className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-xs font-semibold ${dark ? "bg-[#111617] text-white" : "bg-[#DCE7E6] text-[#2E6B6A]"}`}
        >
          {initial}
        </span>
      )}
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span
          className={`flex justify-between text-[13.5px] ${quiet ? "text-[#3C4749]" : initial ? "font-semibold" : "font-medium"}`}
        >
          {from}
          <span className="text-xs font-normal text-[#7A8487]">{time}</span>
        </span>
        <span className={`flex items-center gap-1.5 text-[13px] ${quiet ? "text-[#3C4749]" : ""}`}>
          {subject}
          {pdf && (
            <span className="rounded border border-[#DCE2E2] px-1 text-[9.5px] font-bold text-[#6A7477]">
              PDF
            </span>
          )}
        </span>
        {gist && <span className="text-[12.5px] text-[#7A8487]">{gist}</span>}
      </div>
    </div>
  );
}

function MacApp() {
  return (
    <div
      role="img"
      aria-label="The Mailbox app on a Mac"
      className="overflow-hidden rounded-[18px] border border-[#111617]/[0.06] bg-white text-left"
    >
      <div className="flex h-[50px] items-center gap-4 border-b border-[#EEF1F1] bg-[#FAFBFB] px-[18px]">
        <span className="flex gap-[7px]">
          {[0, 1, 2].map((i) => (
            <span key={i} className="h-[11px] w-[11px] rounded-full bg-[#E2E6E6]" />
          ))}
        </span>
        <span className="flex flex-1 justify-center gap-1 text-[13px]">
          <span className="rounded-[9px] bg-[#F0F3F3] px-3.5 py-1.5 font-semibold">Inbox</span>
          {["Later", "Noise", "Archive", "Sent"].map((t) => (
            <span key={t} className="hidden px-3.5 py-1.5 text-[#6A7477] sm:inline">
              {t}
            </span>
          ))}
        </span>
        <span className="w-[60px]" />
      </div>
      <div className="flex h-[480px]">
        <div className="flex w-full shrink-0 flex-col border-r border-[#EEF1F1] md:w-[380px]">
          <div className="px-4 pb-2 pt-3.5">
            <span className="flex h-9 items-center gap-2 rounded-[10px] bg-[#F3F5F5] px-3 text-[13px] text-[#7A8487]">
              <SearchGlyph /> Search or describe an email
            </span>
          </div>
          <span className="px-5 pb-1 pt-2.5 text-[11.5px] font-semibold">Today</span>
          <Row
            initial="D"
            dark
            selected
            from="DocuSign"
            time="9:41"
            subject="Lease renewal — please sign"
            gist="Needs your signature by Friday."
          />
          <Row
            initial="S"
            from="Stripe"
            time="8:12"
            subject="Your payout is on the way"
            gist="$1,240.00 arrives Tuesday."
          />
          <Row from="Maya Chen" time="7:30" subject="Dinner Thursday?" />
          <span className="px-5 pb-1 pt-3 text-[11.5px] font-medium text-[#7A8487]">Yesterday</span>
          <Row quiet pdf from="Greenway Properties" time="Sat" subject="Move-out checklist" />
        </div>
        <div className="hidden min-w-0 flex-1 flex-col gap-3.5 px-7 py-[22px] md:flex">
          <div className="flex gap-2 text-[12.5px]">
            <span className="rounded-[9px] border border-[#E4E8E8] px-3 py-1.5">Archive</span>
            <span className="rounded-[9px] border border-[#E4E8E8] px-3 py-1.5">Later</span>
            <span className="rounded-[9px] bg-[#111617] px-3 py-1.5 text-white">Reply</span>
          </div>
          <span className="text-[22px] font-semibold tracking-[-0.02em]">
            Lease renewal — please sign
          </span>
          <span className="text-[13px] text-[#7A8487]">DocuSign · to me · Today 9:41</span>
          <div className="flex max-w-[560px] flex-col gap-1 rounded-[14px] border border-[#E5ECEB] bg-[#F2F6F5] px-4 py-3.5">
            <span className="text-xs font-semibold text-[#2E6B6A]">In short</span>
            <span className="text-[14.5px] leading-normal">
              Your landlord sent the 12-month renewal. Sign by Friday to keep the current rent.
            </span>
          </div>
          <span className="max-w-[560px] text-[14.5px] leading-[1.7] text-[#3C4749]">
            Greenway Properties has sent you a document to review and sign: Lease Renewal — Unit 4B.
            Please complete it by December 4.
          </span>
          <div className="flex w-[300px] items-center gap-3 rounded-xl border border-[#E4E8E8] px-3 py-2.5">
            <span className="flex h-[38px] w-8 items-end justify-center rounded-md border border-[#E4E8E8] bg-[#F3F5F5] pb-[5px] text-[9.5px] font-bold text-[#4A5557]">
              PDF
            </span>
            <span className="flex flex-col gap-px">
              <span className="text-[13.5px] font-semibold">Lease_Renewal_4B.pdf</span>
              <span className="text-xs text-[#7A8487]">PDF document · 240 KB</span>
            </span>
          </div>
        </div>
      </div>
    </div>
  );
}

function PhoneApp() {
  return (
    <div className="rounded-[50px] border border-white/90 bg-white/45 p-2.5 shadow-[0_40px_90px_-30px_rgba(20,48,48,0.3)] backdrop-blur-xl">
      <div
        role="img"
        aria-label="The Mailbox app on an iPhone"
        className="flex h-[600px] w-[300px] max-w-full flex-col overflow-hidden rounded-[42px] border border-[#111617]/[0.06] bg-white"
      >
        <div className="flex flex-col gap-0.5 px-5 pb-2.5 pt-[52px]">
          <span className="text-[11.5px] text-[#7A8487]">Sunday, November 29</span>
          <span className="text-[28px] font-semibold tracking-[-0.03em]">Inbox</span>
        </div>
        <div className="flex flex-1 flex-col">
          {[
            ["DocuSign", "9:41", "Lease renewal — please sign", true],
            ["Stripe", "8:12", "Your payout is on the way", true],
            ["Maya Chen", "7:30", "Dinner Thursday?", false],
          ].map(([f, t, s, strong]) => (
            <div
              key={f as string}
              className="flex flex-col gap-0.5 border-b border-[#F1F3F3] px-5 py-3"
            >
              <span
                className={`flex justify-between text-[13.5px] ${strong ? "font-semibold" : "font-medium"}`}
              >
                {f}
                <span className="text-[11.5px] font-normal text-[#7A8487]">{t}</span>
              </span>
              <span className={`text-[12.5px] ${strong ? "" : "text-[#3C4749]"}`}>{s}</span>
            </div>
          ))}
        </div>
        <div className="flex flex-col gap-2 border-t border-[#F1F3F3] px-3.5 pb-[18px] pt-2.5">
          <span className="flex h-10 items-center gap-2 rounded-full bg-[#F3F5F5] px-3.5 text-[12.5px] text-[#7A8487]">
            <SearchGlyph /> Search
          </span>
          <div className="grid h-[34px] grid-cols-3 items-center text-[12.5px]">
            <span className="text-center text-[#7A8487]">Later</span>
            <span className="flex h-8 items-center justify-center rounded-full bg-[#111617] font-medium text-white">
              Inbox
            </span>
            <span className="text-center text-[#7A8487]">Noise</span>
          </div>
        </div>
      </div>
    </div>
  );
}

/* ---------- sections ---------- */

function Hero() {
  return (
    <>
      <section className="mx-auto flex max-w-[1240px] flex-col items-center gap-[22px] px-5 pt-20 text-center sm:px-6 sm:pt-24">
        <span
          className={`flex h-8 items-center gap-2 rounded-full px-3.5 text-[13px] text-[#3C4749] ${GLASS}`}
        >
          <span aria-hidden className="h-1.5 w-1.5 rounded-full bg-[#2E6B6A]" />
          For iPhone and Mac
        </span>
        <h1 className="max-w-[860px] text-[clamp(42px,5.4vw,76px)] font-medium leading-[1.02] tracking-[-0.045em]">
          Email that sorts itself, quietly.
        </h1>
        <p className={`max-w-[560px] text-lg leading-relaxed ${MUTED}`}>
          Junk stays out, what matters rises to the top, and everything else waits until you’re
          ready. Works with Gmail, iCloud, Outlook and more.
        </p>
        <div className="flex flex-wrap justify-center gap-2.5 pt-1">
          <a
            href="#get"
            className="inline-flex h-[50px] items-center rounded-xl bg-[#111617] px-6 text-[15px] font-medium text-white hover:bg-[#263032]"
          >
            Get Mailbox free
          </a>
          <a
            href="#features"
            className={`inline-flex h-[50px] items-center rounded-xl px-6 text-[15px] font-medium hover:bg-white/80 ${GLASS}`}
          >
            See how it works
          </a>
        </div>
      </section>
      <section className="mx-auto max-w-[1240px] px-4 pt-16 sm:px-6 sm:pt-[72px]">
        <div className="rounded-[28px] border border-white/85 bg-white/40 p-2.5 shadow-[0_40px_100px_-30px_rgba(20,48,48,0.28),inset_0_1px_0_rgba(255,255,255,0.7)] backdrop-blur-xl sm:p-3.5">
          <MacApp />
        </div>
      </section>
      <section className="mx-auto flex max-w-[1240px] flex-wrap justify-center gap-x-12 gap-y-4 px-5 pt-[72px] text-[15px] text-[#7A8487] sm:px-6">
        <span>Works with</span>
        {["Gmail", "iCloud Mail", "Outlook", "Yahoo Mail", "Fastmail", "Any IMAP"].map((p) => (
          <span key={p} className="font-medium text-[#3C4749]">
            {p}
          </span>
        ))}
      </section>
    </>
  );
}

function Feature({
  label,
  title,
  body,
  children,
}: {
  label: string;
  title: string;
  body: string;
  children: ReactNode;
}) {
  return (
    <article className={`flex flex-col gap-2.5 rounded-3xl p-7 ${GLASS}`}>
      <span className="text-[12.5px] font-semibold text-[#2E6B6A]">{label}</span>
      <h3 className="text-xl font-medium tracking-[-0.015em]">{title}</h3>
      <p className={`text-[14.5px] leading-relaxed ${MUTED}`}>{body}</p>
      <div className="mt-3.5 rounded-2xl border border-[#EEF1F1] bg-white">{children}</div>
    </article>
  );
}

function Features() {
  return (
    <section
      id="features"
      className="mx-auto flex max-w-[1240px] scroll-mt-28 flex-col gap-12 px-5 pt-32 sm:px-6 sm:pt-[140px]"
    >
      <div className="flex flex-wrap items-end justify-between gap-6">
        <h2 className={`${H2} max-w-[620px]`}>
          Less to read. <span className="text-[#8A9497]">Nothing missed.</span>
        </h2>
        <p className={`max-w-[440px] text-base leading-relaxed ${MUTED}`}>
          Every email lands where it belongs the moment it arrives. You decide what’s left — and
          Mailbox learns from you.
        </p>
      </div>
      <div className="grid gap-5 md:grid-cols-2 lg:grid-cols-3">
        <Feature
          label="Noise"
          title="Newsletters, out of the way"
          body="Grouped by sender, never notifying you. Unsubscribe or clear them in one tap."
        >
          <div className="flex flex-col px-3.5 py-2.5">
            {[
              ["Morning Brew", "14"],
              ["Airline deals", "9"],
              ["Shop updates", "6"],
            ].map(([n, c], i) => (
              <div
                key={n}
                className={`flex items-center gap-2.5 py-2.5 ${i < 2 ? "border-b border-[#F1F3F3]" : ""}`}
              >
                <span className="flex-1 text-[13.5px] font-medium">{n}</span>
                <span className="text-[12.5px] text-[#7A8487]">{c}</span>
              </div>
            ))}
            <span className="mb-1.5 mt-1 flex h-8 items-center self-start rounded-[9px] bg-[#111617] px-3.5 text-[12.5px] font-medium text-white">
              Clear all
            </span>
          </div>
        </Feature>
        <Feature
          label="Later"
          title="Gone until you want it"
          body="Swipe, pick a time, and it comes back to the top of your Inbox right when you said."
        >
          <div className="grid grid-cols-2 gap-2 p-3.5">
            {(
              [
                ["This evening", "6:00 PM", false],
                ["Tomorrow", "Mon 8:00 AM", true],
                ["This weekend", "Sat 9:00 AM", false],
                ["Next week", "Mon 8:00 AM", false],
              ] as const
            ).map(([t, w, on]) => (
              <span
                key={t}
                className={`flex flex-col gap-[3px] rounded-[11px] p-[11px] ${on ? "bg-[#111617] text-white" : "bg-[#F3F5F5]"}`}
              >
                <span className="text-[13px] font-medium">{t}</span>
                <span className={`text-[11.5px] ${on ? "text-[#A7B0B2]" : "text-[#7A8487]"}`}>
                  {w}
                </span>
              </span>
            ))}
          </div>
        </Feature>
        <Feature
          label="In short"
          title="Every email, in one line"
          body="A plain sentence saying what it wants, plus quick replies you can tap, edit and send."
        >
          <div className="flex flex-col gap-2.5 p-3.5">
            <span className="text-[12.5px] text-[#7A8487]">Maya Chen · Dinner Thursday?</span>
            <span className="text-sm leading-normal">
              Maya asks if 7pm at Lupa on Thursday works for you.
            </span>
            <div className="flex flex-wrap gap-1.5">
              {["Sounds great", "Can we do 8?"].map((r) => (
                <span
                  key={r}
                  className="flex h-8 items-center rounded-[9px] border border-[#DCE2E2] px-3 text-[12.5px]"
                >
                  {r}
                </span>
              ))}
            </div>
          </div>
        </Feature>
      </div>
    </section>
  );
}

function OneHand() {
  return (
    <section className="mx-auto flex max-w-[1240px] flex-wrap items-center gap-16 px-5 pt-32 sm:px-6 sm:pt-[140px]">
      <div className="flex flex-[1_1_420px] flex-col gap-[18px]">
        <h2 className={H2}>Made for one hand.</h2>
        <p className={`max-w-[460px] text-base leading-relaxed ${MUTED}`}>
          Search sits in the bar under your thumb. Later, Inbox and Noise are one swipe apart. Open
          an email and Forward, Reply and More are right where you reach.
        </p>
      </div>
      <div className="flex flex-[1_1_340px] justify-center">
        <PhoneApp />
      </div>
    </section>
  );
}

function Privacy() {
  const facts = [
    ["0", "emails stored on our servers"],
    ["1 swipe", "to archive or snooze"],
    ["30", "free summaries every month"],
    ["No ads", "and we never sell your data"],
  ];
  return (
    <section
      id="privacy"
      className="mx-auto max-w-[1240px] scroll-mt-28 px-4 pt-32 sm:px-6 sm:pt-[140px]"
    >
      <div className="flex flex-col gap-14 rounded-[28px] bg-[radial-gradient(700px_400px_at_100%_0%,rgba(92,150,146,0.45),rgba(92,150,146,0)_70%),linear-gradient(160deg,#1D2C2E_0%,#142022_100%)] px-7 py-14 text-[#EAF1F0] sm:px-14 sm:py-16">
        <div className="flex flex-wrap items-end justify-between gap-6">
          <h2 className="max-w-[520px] text-[clamp(30px,3vw,42px)] font-medium leading-[1.15] tracking-[-0.03em] text-white">
            Private by design, not by promise.
          </h2>
          <p className="max-w-[420px] text-[15.5px] leading-relaxed text-[#A9BAB8]">
            Mailbox connects straight from your device to your email provider. Sorting happens on
            your device, and your password lives in your Keychain.
          </p>
        </div>
        <div className="grid gap-7 sm:grid-cols-2 lg:grid-cols-4">
          {facts.map(([n, l]) => (
            <div key={l} className="flex flex-col gap-1.5 border-t border-white/[0.14] pt-[18px]">
              <span className="text-[44px] font-normal tracking-[-0.03em] text-white">{n}</span>
              <span className="text-sm text-[#A9BAB8]">{l}</span>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}

function Pricing() {
  const [yearly, setYearly] = useState(true);
  const quiet = `rounded-[11px] border border-[#D5DCDC] bg-white/70 hover:bg-white`;
  return (
    <section
      id="pricing"
      className="mx-auto flex max-w-[1240px] scroll-mt-28 flex-col gap-10 px-5 pt-32 sm:px-6 sm:pt-[140px]"
    >
      <div className="flex flex-wrap items-end justify-between gap-6">
        <h2 className={H2}>Simple pricing.</h2>
        <p className={`max-w-[460px] text-base leading-relaxed ${MUTED}`}>
          Free forever. Premium adds unlimited accounts and summaries, describe-it search, quick
          replies and Send later — on every device you own.
        </p>
      </div>
      <div
        role="tablist"
        aria-label="Billing"
        className={`flex self-center rounded-xl p-1 ${GLASS}`}
      >
        {(
          [
            ["Monthly", false],
            ["Yearly", true],
          ] as const
        ).map(([label, y]) => (
          <button
            key={label}
            role="tab"
            aria-selected={yearly === y}
            onClick={() => setYearly(y)}
            className={`h-9 rounded-[9px] px-4 text-sm font-medium ${yearly === y ? "bg-[#111617] text-white" : "text-[#4A5557]"}`}
          >
            {label}
            {y && (
              <span className={`ml-1.5 text-xs ${yearly ? "text-[#A7B0B2]" : "text-[#2E6B6A]"}`}>
                save 16%
              </span>
            )}
          </button>
        ))}
      </div>
      <div className="grid gap-5 md:grid-cols-3">
        <div className={`flex flex-col gap-4 rounded-3xl p-7 ${GLASS}`}>
          <span className="text-[15px] font-medium">Free</span>
          <span className="text-[40px] font-medium tracking-[-0.03em]">$0</span>
          <span className={`text-sm leading-relaxed ${MUTED}`}>
            Filtering, one account and 30 smart summaries a month.
          </span>
          <a
            href="#get"
            className={`mt-auto flex h-11 items-center justify-center text-sm font-medium ${quiet}`}
          >
            Get Mailbox
          </a>
        </div>
        <div className="flex flex-col gap-4 rounded-3xl border border-white/95 bg-white/80 p-7 shadow-[0_30px_80px_-24px_rgba(16,40,40,0.24)] outline outline-1 outline-[#2E6B6A]/25 backdrop-blur-xl">
          <span className="flex justify-between text-[15px] font-medium">
            Premium <span className="text-xs text-[#2E6B6A]">3 days free</span>
          </span>
          <span className="text-[40px] font-medium tracking-[-0.03em]">
            {yearly ? "$9.99" : "$0.99"}
            <span className="text-[15px] font-normal tracking-normal text-[#7A8487]">
              {" "}
              {yearly ? "/ year" : "/ month"}
            </span>
          </span>
          <span className={`text-sm leading-relaxed ${MUTED}`}>
            Unlimited accounts and summaries, describe-it search and file finder, quick replies,
            Send later.
          </span>
          <a
            href="#get"
            className="mt-auto flex h-11 items-center justify-center rounded-[11px] bg-[#111617] text-sm font-medium text-white hover:bg-[#263032]"
          >
            Start free trial
          </a>
        </div>
        <div className={`flex flex-col gap-4 rounded-3xl p-7 ${GLASS}`}>
          <span className="text-[15px] font-medium">Lifetime</span>
          <span className="text-[40px] font-medium tracking-[-0.03em]">
            $19.99
            <span className="text-[15px] font-normal tracking-normal text-[#7A8487]"> once</span>
          </span>
          <span className={`text-sm leading-relaxed ${MUTED}`}>
            Everything in Premium, forever. No subscription.
          </span>
          <a
            href="#get"
            className={`mt-auto flex h-11 items-center justify-center text-sm font-medium ${quiet}`}
          >
            Buy Lifetime
          </a>
        </div>
      </div>
    </section>
  );
}

const FAQS: [string, string][] = [
  [
    "Is my email stored on your servers?",
    "No. Mailbox connects straight from your device to your email provider and keeps your mail on your device. Smart summaries send only a short preview to be processed, and nothing is kept.",
  ],
  [
    "Which email accounts work?",
    "Gmail, iCloud Mail, Outlook, Yahoo Mail, Fastmail and any account that supports IMAP. You connect with an app password from your provider — never your normal password.",
  ],
  [
    "Will I miss important emails?",
    "Bank, security and account alerts always reach your Inbox. Anything you move teaches Mailbox, and your rules for a sender always win.",
  ],
  [
    "What does Premium add?",
    "Unlimited accounts and smart summaries, describe-it search, the file finder, quick replies and Send later. Free stays free forever.",
  ],
  ["Can I use it on my iPhone and my Mac?", "Yes. One plan covers every iPhone and Mac you own."],
  [
    "How do I cancel?",
    "Monthly and yearly plans can be cancelled any time from Plans in the app. Lifetime is a single payment with nothing to cancel.",
  ],
];

function Faq() {
  const [open, setOpen] = useState(0);
  return (
    <section
      id="faq"
      className="mx-auto flex max-w-[1240px] scroll-mt-28 flex-wrap gap-12 px-5 pt-32 sm:px-6 sm:pt-[140px]"
    >
      <div className="flex flex-[1_1_340px] flex-col gap-3.5">
        <h2 className={H2}>Questions.</h2>
        <p className={`max-w-[420px] text-base leading-relaxed ${MUTED}`}>
          Moving your email somewhere new is a big decision. Here’s what people ask most.
        </p>
      </div>
      <div className={`flex flex-[1.3_1_520px] flex-col rounded-3xl px-6 py-2 ${GLASS}`}>
        {FAQS.map(([q, a], i) => {
          const isOpen = open === i;
          return (
            <div key={q} className={i < FAQS.length - 1 ? "border-b border-[#111617]/[0.07]" : ""}>
              <button
                aria-expanded={isOpen}
                onClick={() => setOpen(isOpen ? -1 : i)}
                className="flex min-h-[60px] w-full items-center justify-between gap-4 text-left text-[15.5px] font-medium"
              >
                {q}
                <span aria-hidden className="text-lg font-normal text-[#7A8487]">
                  {isOpen ? "−" : "+"}
                </span>
              </button>
              {isOpen && <p className={`pb-5 pr-8 text-[14.5px] leading-relaxed ${MUTED}`}>{a}</p>}
            </div>
          );
        })}
      </div>
    </section>
  );
}

function Index() {
  return (
    <div className={`min-h-screen font-sans text-[#111617] ${PAGE_BG}`}>
      <SiteHeader />
      <main>
        <Hero />
        <Features />
        <OneHand />
        <Privacy />
        <Pricing />
        <Faq />
        <section
          id="get"
          className="mx-auto flex max-w-[1240px] scroll-mt-28 flex-col items-center gap-[18px] px-5 pb-20 pt-32 text-center sm:px-6 sm:pt-[140px]"
        >
          <h2 className="text-[clamp(36px,4.4vw,64px)] font-medium leading-[1.04] tracking-[-0.045em]">
            A quieter inbox
            <br />
            starts today.
          </h2>
          <p className={`text-base ${MUTED}`}>
            Free on iPhone and Mac. Early access: iOS 17+ and macOS 14+.
          </p>
        </section>
      </main>
      <SiteFooter />
    </div>
  );
}
