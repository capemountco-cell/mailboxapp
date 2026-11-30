import { createFileRoute } from "@tanstack/react-router";
import { useState, type ReactNode } from "react";

import { GLASS, Logo, PAGE_BG, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Mailbox — email that sorts itself" },
      {
        name: "description",
        content:
          "Mailbox for iPhone and Mac: junk stays out, important mail comes first, and everything else waits until you're ready.",
      },
      { property: "og:title", content: "Mailbox — email that sorts itself" },
      {
        property: "og:description",
        content: "Junk stays out. Important mail comes first. The rest waits for you.",
      },
    ],
  }),
  component: Index,
});

const H2 =
  "font-display font-normal tracking-[-0.025em] text-[clamp(32px,3.2vw,46px)] leading-[1.2]";

/* ---------- small building blocks drawn from the real app ---------- */

function Avatar({
  letter,
  ink,
  tint,
  size = 30,
}: {
  letter: string;
  ink: string;
  tint: string;
  size?: number;
}) {
  return (
    <span
      aria-hidden
      className="flex shrink-0 items-center justify-center rounded-full font-semibold"
      style={{ width: size, height: size, background: tint, color: ink, fontSize: size * 0.4 }}
    >
      {letter}
    </span>
  );
}

function SearchGlyph({ size = 13, color = "#77767C" }: { size?: number; color?: string }) {
  return (
    <svg
      aria-hidden
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={color}
      strokeWidth="2.2"
      strokeLinecap="round"
    >
      <circle cx="11" cy="11" r="6.5" />
      <path d="M16 16l4 4" />
    </svg>
  );
}

function MacWindow() {
  return (
    <div
      role="img"
      aria-label="The Mailbox app on a Mac"
      className="overflow-hidden rounded-tl-[14px] bg-white font-sans text-[#17171A] shadow-[0_20px_60px_rgba(16,40,40,0.16)]"
    >
      <div className="flex h-12 items-center gap-4 border-b border-[#E6E2DB] bg-[#F4F2EE] px-4">
        <span className="flex gap-[7px]">
          <span className="h-[11px] w-[11px] rounded-full bg-[#FF5F57]" />
          <span className="h-[11px] w-[11px] rounded-full bg-[#FEBC2E]" />
          <span className="h-[11px] w-[11px] rounded-full bg-[#28C840]" />
        </span>
        <span className="flex flex-1 justify-center gap-1 text-[12.5px]">
          <span className="rounded-lg bg-white px-3 py-[5px] font-semibold shadow-sm">Inbox</span>
          {["Later", "Noise", "Archive", "Sent"].map((t) => (
            <span key={t} className="hidden px-3 py-[5px] text-[#6B6A70] sm:inline">
              {t}
            </span>
          ))}
        </span>
        <span className="w-16" />
      </div>
      <div className="flex h-[440px]">
        <div className="flex w-full shrink-0 flex-col border-r border-[#ECE9E3] sm:w-[330px]">
          <div className="px-3.5 pb-1.5 pt-3">
            <span className="flex h-8 items-center gap-2 rounded-lg bg-[#F3F1ED] px-2.5 text-xs text-[#77767C]">
              <SearchGlyph /> Search or describe an email
            </span>
          </div>
          <div className="flex gap-3.5 border-b border-[#ECE9E3] px-4 pb-2 pt-1.5 text-xs">
            <span className="border-b-2 border-[#17171A] pb-1.5 font-semibold">All</span>
            {["Unread", "Important", "Money", "Files"].map((t) => (
              <span key={t} className="text-[#6B6A70]">
                {t}
              </span>
            ))}
          </div>
          <span className="px-4 pb-0.5 pt-2.5 text-[11px] font-bold">Today</span>
          <MacRow
            avatar={<Avatar letter="D" ink="#B3261E" tint="#FDE8E4" />}
            from="DocuSign"
            time="9:41"
            subject="Lease renewal — please sign"
            gist="Needs your signature by Friday."
            selected
          />
          <MacRow
            avatar={<Avatar letter="S" ink="#1D6B3A" tint="#E3F1E7" />}
            from="Stripe"
            time="8:12"
            subject="Your payout is on the way"
            gist="$1,240.00 arrives Tuesday."
          />
          <MacRow
            from="Maya Chen"
            time="7:30"
            subject="Dinner Thursday?"
            gist="Asks if 7pm at Lupa works."
          />
          <span className="px-4 pb-0.5 pt-2.5 text-[11px] font-semibold text-[#77767C]">
            Yesterday
          </span>
          <MacRow from="Greenway Properties" time="Sat" subject="Move-out checklist" pdf read />
        </div>
        <div className="hidden min-w-0 flex-1 flex-col sm:flex">
          <div className="flex h-[46px] items-center gap-1.5 border-b border-[#ECE9E3] px-4 text-xs">
            <span className="rounded-[7px] border border-[#E6E2DB] px-2.5 py-[5px]">
              Archive <span className="text-[#77767C]">E</span>
            </span>
            <span className="rounded-[7px] border border-[#E6E2DB] px-2.5 py-[5px]">
              Later <span className="text-[#77767C]">L</span>
            </span>
            <span className="rounded-[7px] bg-[#17171A] px-2.5 py-[5px] text-white">
              Reply <span className="opacity-60">R</span>
            </span>
          </div>
          <div className="flex flex-col gap-3 px-5 py-[18px]">
            <span className="text-lg font-bold tracking-tight">Lease renewal — please sign</span>
            <span className="text-xs text-[#6B6A70]">DocuSign · to me · 9:41</span>
            <div className="flex flex-col gap-[3px] rounded-[10px] bg-[#F6F4F1] px-3.5 py-3">
              <span className="text-[11px] font-semibold text-[#6B6A70]">In short</span>
              <span className="text-[13px] leading-snug">
                Your landlord sent the 12-month renewal. Sign by Friday to keep the current rent.
              </span>
            </div>
            <span className="text-[13px] leading-relaxed text-[#3A393F]">
              Greenway Properties has sent you a document to review and sign: Lease Renewal — Unit
              4B.
            </span>
          </div>
        </div>
      </div>
    </div>
  );
}

function MacRow({
  avatar,
  from,
  time,
  subject,
  gist,
  selected,
  pdf,
  read,
}: {
  avatar?: ReactNode;
  from: string;
  time: string;
  subject: string;
  gist?: string;
  selected?: boolean;
  pdf?: boolean;
  read?: boolean;
}) {
  return (
    <div
      className={`mx-1.5 flex gap-2.5 rounded-[10px] px-3 py-2.5 ${selected ? "bg-[#2E6B6A]/[0.09]" : ""} ${avatar ? "" : "pl-[52px]"}`}
    >
      {avatar}
      <div className="flex min-w-0 flex-1 flex-col gap-px">
        <span
          className={`flex justify-between text-[12.5px] ${read ? "font-medium text-[#3A393F]" : avatar ? "font-bold" : "font-semibold"}`}
        >
          {from}
          <span className="text-[11px] font-normal text-[#77767C]">{time}</span>
        </span>
        <span className={`flex items-center gap-1.5 text-xs ${read ? "text-[#3A393F]" : ""}`}>
          {subject}
          {pdf && (
            <span className="rounded-[3px] bg-[#FDE8E4] px-1 py-px text-[9px] font-extrabold text-[#B3261E]">
              PDF
            </span>
          )}
        </span>
        {gist && <span className="text-[11.5px] text-[#77767C]">{gist}</span>}
      </div>
    </div>
  );
}

function Iphone() {
  return (
    <div
      role="img"
      aria-label="The Mailbox app on an iPhone"
      className="h-[620px] w-[330px] max-w-full rounded-t-[52px] border border-white/90 bg-white/45 px-3 pt-3 shadow-[0_30px_80px_-20px_rgba(20,48,48,0.3)] backdrop-blur-xl"
    >
      <div className="flex h-full flex-col overflow-hidden rounded-t-[42px] bg-white font-sans text-[#17171A]">
        <div className="flex flex-col gap-0.5 px-[18px] pb-2 pt-[46px]">
          <div className="flex h-[34px] items-center justify-between">
            <span className="flex h-7 w-7 items-center justify-center rounded-full bg-[#17171A] text-xs font-semibold text-white">
              C
            </span>
            <svg
              aria-hidden
              width="20"
              height="20"
              viewBox="0 0 24 24"
              fill="none"
              stroke="#17171A"
              strokeWidth="1.8"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M12 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-6" />
              <path d="M17.5 3.5a2.1 2.1 0 0 1 3 3L12 15l-4 1 1-4z" />
            </svg>
          </div>
          <span className="text-[11px] font-medium text-[#6B6A70]">Sunday, November 29</span>
          <span className="text-[28px] font-bold tracking-[-0.025em]">Inbox</span>
        </div>
        <div className="flex gap-4 border-b border-[#E6E2DB] px-[18px] pb-2 pt-1 text-[12.5px]">
          <span className="border-b-2 border-[#17171A] pb-1.5 font-semibold">All</span>
          {["Important", "Money", "Everyday"].map((t) => (
            <span key={t} className="text-[#6B6A70]">
              {t}
            </span>
          ))}
        </div>
        <div className="flex flex-1 flex-col">
          <PhoneRow
            avatar={<Avatar letter="D" ink="#B3261E" tint="#FDE8E4" size={32} />}
            from="DocuSign"
            time="9:41"
            subject="Lease renewal — please sign"
            gist="Needs your signature by Friday."
          />
          <PhoneRow
            avatar={<Avatar letter="S" ink="#1D6B3A" tint="#E3F1E7" size={32} />}
            from="Stripe"
            time="8:12"
            subject="Your payout is on the way"
            gist="$1,240.00 arrives Tuesday."
          />
          <PhoneRow from="Maya Chen" time="7:30" subject="Dinner Thursday?" />
        </div>
        <div className="flex flex-col gap-[7px] border-t border-[#E6E2DB] px-3 pb-3.5 pt-2">
          <span className="flex h-[38px] items-center gap-2 rounded-full bg-[#F3F1ED] px-3.5 text-[12.5px] text-[#6B6A70]">
            <SearchGlyph size={14} color="#6B6A70" /> Search or describe an email
          </span>
          <div className="grid h-[34px] grid-cols-3 items-center text-[12.5px]">
            <span className="text-center text-[#6B6A70]">Later</span>
            <span className="flex h-8 items-center justify-center rounded-full bg-[#17171A] font-semibold text-white">
              Inbox
            </span>
            <span className="text-center text-[#6B6A70]">Noise</span>
          </div>
        </div>
      </div>
    </div>
  );
}

function PhoneRow({
  avatar,
  from,
  time,
  subject,
  gist,
}: {
  avatar?: ReactNode;
  from: string;
  time: string;
  subject: string;
  gist?: string;
}) {
  return (
    <div
      className={`flex gap-2.5 border-b border-[#EFECE6] py-3 pr-4 ${avatar ? "pl-4" : "pl-[58px]"}`}
    >
      {avatar}
      <div className="flex flex-1 flex-col gap-px">
        <span
          className={`flex justify-between text-[13.5px] ${avatar ? "font-bold" : "font-semibold"}`}
        >
          {from}
          <span className="text-[11.5px] font-normal text-[#6B6A70]">{time}</span>
        </span>
        <span className={`text-[12.5px] ${avatar ? "font-semibold" : ""}`}>{subject}</span>
        {gist && <span className="text-xs text-[#6B6A70]">{gist}</span>}
      </div>
    </div>
  );
}

/* ---------- sections ---------- */

function Hero() {
  return (
    <section className="mx-auto flex max-w-[1280px] flex-wrap items-center gap-12 px-5 pt-6 sm:px-6">
      <div className="flex min-w-0 flex-[1_1_440px] flex-col gap-[22px]">
        <a
          href="#features"
          className="flex h-[38px] items-center gap-2.5 self-start rounded-[10px] border border-[#D5DCDC] pl-[5px] pr-3.5 text-sm"
        >
          <span className="flex h-7 items-center rounded-[7px] bg-[#111617] px-2 text-xs font-medium text-white">
            NEW
          </span>
          Send later is here →
        </a>
        <h1 className="font-display text-[clamp(40px,4.6vw,62px)] font-normal leading-[1.08] tracking-[-0.03em]">
          Email that sorts itself before you open it
        </h1>
        <p className="max-w-[520px] text-lg leading-relaxed text-[#4A5557]">
          Junk stays out, important mail comes first, and everything else waits until you’re ready.
          For iPhone and Mac, with Gmail, iCloud, Yahoo and more.
        </p>
        <div className="flex flex-wrap gap-2.5">
          <a
            href="#get"
            className="inline-flex h-[54px] items-center rounded-xl bg-[#111617] px-6 text-base font-medium text-white hover:bg-[#263032]"
          >
            Get Mailbox free
          </a>
          <a
            href="#features"
            className="inline-flex h-[54px] items-center rounded-xl border border-[#D5DCDC] px-6 text-base font-medium hover:bg-white/70"
          >
            See how it works
          </a>
        </div>
        <div className="flex flex-wrap gap-7 pt-1.5">
          {[
            ["Free to start", "No card needed"],
            ["Private by design", "Mail stays on your device"],
            ["iPhone + Mac", "One plan, every device"],
          ].map(([t, s]) => (
            <span key={t} className="flex flex-col gap-0.5">
              <span className="text-[15px] font-medium">{t}</span>
              <span className="text-[13.5px] text-[#5B6669]">{s}</span>
            </span>
          ))}
        </div>
      </div>
      <div className="min-w-0 flex-[1.25_1_560px] overflow-hidden rounded-[28px] border border-white/85 bg-white/40 backdrop-blur-xl shadow-[0_40px_100px_-30px_rgba(20,48,48,0.28)] pl-6 pt-6 sm:pl-12 sm:pt-12">
        <MacWindow />
      </div>
    </section>
  );
}

function FeatureCard({
  icon,
  title,
  body,
  tint,
  children,
}: {
  icon: ReactNode;
  title: string;
  body: string;
  tint: string;
  children: ReactNode;
}) {
  return (
    <article className="flex flex-col gap-2.5">
      {icon}
      <h3 className="text-[19px] font-medium">{title}</h3>
      <p className="text-[15.5px] leading-relaxed text-[#4A5557]">{body}</p>
      <div
        className={`mt-3.5 h-[340px] overflow-hidden rounded-[20px] px-7 pt-8 font-sans text-[#17171A] ${GLASS} ${tint}`}
      >
        {children}
      </div>
    </article>
  );
}

const iconProps = {
  width: 26,
  height: 26,
  viewBox: "0 0 24 24",
  fill: "none",
  stroke: "#2E6B6A",
  strokeWidth: 1.8,
  strokeLinecap: "round" as const,
  strokeLinejoin: "round" as const,
  "aria-hidden": true,
};

function Features() {
  return (
    <section
      id="features"
      className="mx-auto flex max-w-[1280px] scroll-mt-6 flex-col gap-14 px-5 sm:px-6"
    >
      <div className="flex flex-wrap items-start justify-between gap-6">
        <h2 className={`${H2} max-w-[600px] text-[clamp(32px,3.4vw,48px)] leading-[1.15]`}>
          Everything your inbox used to drown in, sorted in one place
        </h2>
        <div className="flex max-w-[500px] flex-col gap-[18px]">
          <p className="text-[17px] leading-relaxed text-[#4A5557]">
            Every email lands where it belongs the moment it arrives. You decide what’s left — and
            it learns from you.
          </p>
          <a
            href="#pricing"
            className="inline-flex h-12 items-center self-start rounded-xl bg-[#111617] px-5 text-[15px] font-medium text-white hover:bg-[#263032]"
          >
            See plans
          </a>
        </div>
      </div>
      <div className="grid gap-6 md:grid-cols-2 lg:grid-cols-3">
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M4 7h16M7 12h10M10 17h4" />
            </svg>
          }
          title="Noise, out of the way"
          body="Newsletters and promotions wait in Noise, grouped by sender, never notifying you. Unsubscribe or clear them in one tap."
          tint=""
        >
          <div className="flex flex-col gap-1 rounded-t-[14px] bg-white p-3.5 shadow-[0_12px_40px_rgba(16,40,40,0.10)]">
            <span className="px-1 pb-2 pt-0.5 text-xs font-semibold text-[#6B6A70]">By sender</span>
            {[
              ["M", "Morning Brew", "14 emails", "#6B3FA0", "#EFE7F8"],
              ["A", "Airline deals", "9 emails", "#9A4500", "#FDEBDD"],
              ["S", "Shop updates", "6 emails", "#1D6B3A", "#E3F1E7"],
            ].map(([l, n, c, ink, tint], i) => (
              <div
                key={n}
                className={`flex items-center gap-2.5 px-1 py-2 ${i < 2 ? "border-b border-[#F0EDE7]" : ""}`}
              >
                <Avatar letter={l} ink={ink} tint={tint} />
                <span className="flex-1 text-[13.5px] font-semibold">{n}</span>
                <span className="text-xs text-[#6B6A70]">{c}</span>
              </div>
            ))}
            <div className="flex gap-2 px-1 pb-4 pt-2.5">
              <span className="flex h-[34px] items-center rounded-full bg-[#17171A] px-3.5 text-[12.5px] font-semibold text-white">
                Clear all
              </span>
              <span className="flex h-[34px] items-center rounded-full bg-[#EFECE6] px-3.5 text-[12.5px] font-semibold">
                Unsubscribe
              </span>
            </div>
          </div>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <circle cx="12" cy="13" r="8" />
              <path d="M12 9v4l2.5 2M9 2.5h6" />
            </svg>
          }
          title="Later, with one swipe"
          body="Swipe left, pick a time, and it’s gone until then. It comes back to the top of your Inbox right when you said."
          tint=""
        >
          <div className="flex flex-col gap-2.5 rounded-t-[14px] bg-white p-4 shadow-[0_12px_40px_rgba(16,40,40,0.10)]">
            <span className="text-[15px] font-bold">Bring it back…</span>
            <div className="grid grid-cols-2 gap-2">
              {(
                [
                  ["This evening", "Today 6:00 PM", false],
                  ["Tomorrow", "Mon 8:00 AM", true],
                  ["This weekend", "Sat 9:00 AM", false],
                  ["Next week", "Mon 8:00 AM", false],
                ] as const
              ).map(([t, w, on]) => (
                <span
                  key={t}
                  className={`flex flex-col gap-1 rounded-xl p-3 ${on ? "bg-[#17171A] text-white" : "bg-[#F6F4F1]"}`}
                >
                  <span className="text-[13px] font-semibold">{t}</span>
                  <span className={`text-[11.5px] ${on ? "text-[#C9C7CC]" : "text-[#6B6A70]"}`}>
                    {w}
                  </span>
                </span>
              ))}
            </div>
            <span className="mt-1.5 flex h-[34px] items-center self-center rounded-full bg-[#111617] px-4 text-[12.5px] font-medium text-white">
              Back Mon 8:00 AM
            </span>
          </div>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M4 6h16M4 11h16M4 16h9" />
            </svg>
          }
          title="Every email, in one line"
          body="Each email gets a plain sentence saying what it wants, plus quick replies you can tap, edit and send."
          tint=""
        >
          <div className="flex items-center gap-2.5 rounded-[14px] bg-white p-3.5 shadow-[0_12px_40px_rgba(16,40,40,0.10)]">
            <Avatar letter="M" ink="#1F4FB8" tint="#E3EBFD" />
            <div className="flex flex-col gap-px">
              <span className="text-[13px] font-semibold">Maya Chen</span>
              <span className="text-xs text-[#6B6A70]">Dinner Thursday?</span>
            </div>
          </div>
          <div aria-hidden className="mx-auto h-[18px] w-0.5 bg-[#9DBAB8]" />
          <div className="flex flex-col gap-2.5 rounded-t-[14px] bg-white p-3.5 shadow-[0_12px_40px_rgba(16,40,40,0.10)]">
            <span className="text-[11.5px] font-semibold text-[#6B6A70]">In short</span>
            <span className="text-[13.5px] leading-snug">
              Maya asks if 7pm at Lupa on Thursday works for you.
            </span>
            <div className="flex flex-wrap gap-1.5 pb-3.5">
              {["Sounds great!", "Can we do 8?"].map((r) => (
                <span
                  key={r}
                  className="flex h-8 items-center rounded-full border border-[#968872] px-3 text-xs font-medium"
                >
                  {r}
                </span>
              ))}
            </div>
          </div>
        </FeatureCard>
      </div>
    </section>
  );
}

function InlineIcon({ from, to, children }: { from: string; to: string; children: ReactNode }) {
  return (
    <span
      aria-hidden
      className="mx-1 inline-flex h-10 w-10 items-center justify-center rounded-[11px] align-middle"
      style={{ background: `linear-gradient(135deg, ${from}, ${to})` }}
    >
      {children}
    </span>
  );
}

function IphoneSection() {
  const g = {
    width: 20,
    height: 20,
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "#fff",
    strokeWidth: 2.2,
    strokeLinecap: "round" as const,
  };
  return (
    <section id="iphone" className="mt-32 scroll-mt-6 overflow-hidden sm:mt-36">
      <div className="mx-auto flex max-w-[1280px] flex-wrap items-center gap-14 px-5 pt-20 sm:px-6">
        <div className="flex flex-[1_1_440px] flex-col gap-[22px] pb-4 lg:pb-20">
          <h2 className="font-display text-[clamp(28px,3vw,42px)] font-normal leading-[1.45] tracking-[-0.02em]">
            Spam
            <InlineIcon from="#2B3B3D" to="#111617">
              <svg {...g}>
                <path d="M12 3l8 3v6c0 4.5-3.4 8-8 9-4.6-1-8-4.5-8-9V6z" />
                <path d="M9 9l6 6M15 9l-6 6" />
              </svg>
            </InlineIcon>
            kept out.
            <br />
            Important
            <InlineIcon from="#3C6F6D" to="#2E6B6A">
              <svg width="20" height="20" viewBox="0 0 24 24" fill="#fff">
                <path d="M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8L3.5 9.7l5.9-.9z" />
              </svg>
            </InlineIcon>
            up top.
            <br />
            The rest
            <InlineIcon from="#5B6669" to="#3C4749">
              <svg {...g}>
                <circle cx="12" cy="13" r="8" />
                <path d="M12 9v4l2.5 2" />
              </svg>
            </InlineIcon>
            waits for you.
          </h2>
          <p className="max-w-[460px] text-[17px] leading-relaxed text-[#4A5557]">
            On iPhone, search lives in the bar under your thumb, and Later · Inbox · Noise are one
            swipe apart.
          </p>
        </div>
        <div className="flex flex-[1_1_360px] justify-center">
          <Iphone />
        </div>
      </div>
    </section>
  );
}

function PrivacyBand() {
  const s = {
    width: 30,
    height: 30,
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "#fff",
    strokeWidth: 1.6,
    strokeLinecap: "round" as const,
    strokeLinejoin: "round" as const,
    "aria-hidden": true,
  };
  const badges: [ReactNode, string][] = [
    [
      <svg key="d" {...s}>
        <rect x="6" y="2.5" width="12" height="19" rx="2.5" />
        <path d="M10.5 18.5h3" />
      </svg>,
      "Sorted on your device",
    ],
    [
      <svg key="s" {...s}>
        <ellipse cx="12" cy="6" rx="7" ry="3" />
        <path d="M5 6v12c0 1.7 3.1 3 7 3s7-1.3 7-3V6M4 4l16 16" />
      </svg>,
      "Never stored on our servers",
    ],
    [
      <svg key="k" {...s}>
        <rect x="5" y="10.5" width="14" height="10" rx="2" />
        <path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5" />
      </svg>,
      "Password in Keychain",
    ],
    [
      <svg key="a" {...s}>
        <circle cx="12" cy="12" r="8.5" />
        <path d="M6 18L18 6" />
      </svg>,
      "No ads, no selling",
    ],
  ];
  const facts = [
    ["0", "emails stored on our servers"],
    ["1 swipe", "to archive or snooze"],
    ["30", "free summaries every month"],
    ["3 days", "free Premium trial"],
  ];
  return (
    <section
      id="privacy"
      className="scroll-mt-6 bg-[radial-gradient(800px_420px_at_100%_0%,rgba(92,150,146,0.45),rgba(92,150,146,0)_70%),linear-gradient(160deg,#1D2C2E_0%,#142022_100%)] text-white"
    >
      <div className="mx-auto flex max-w-[1280px] flex-col gap-[72px] px-5 py-24 sm:px-6">
        <div className="flex flex-wrap items-center justify-between gap-10">
          <h2 className={`${H2} max-w-[520px]`}>Private by design, not by promise</h2>
          <div className="flex flex-wrap gap-5">
            {badges.map(([icon, label]) => (
              <span
                key={label}
                className="flex w-[108px] flex-col items-center gap-2.5 text-center"
              >
                <span className="flex h-[76px] w-[76px] items-center justify-center rounded-2xl border border-white/25">
                  {icon}
                </span>
                <span className="text-[13px]">{label}</span>
              </span>
            ))}
          </div>
        </div>
        <div className="grid gap-8 sm:grid-cols-2 lg:grid-cols-4">
          {facts.map(([n, l]) => (
            <div key={l} className="flex flex-col gap-1.5 border-l border-white/20 pl-6">
              <span className="font-display text-[56px] font-light tracking-[-0.03em]">{n}</span>
              <span className="text-[15px] text-[#A9BAB8]">{l}</span>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}

function PlanCard({
  name,
  blurb,
  price,
  unit,
  cta,
  features,
  featured,
}: {
  name: string;
  blurb: string;
  price: string;
  unit: string;
  cta: string;
  features: string[];
  featured?: boolean;
}) {
  return (
    <div
      className={`overflow-hidden rounded-[20px] border ${featured ? "border-white/95 bg-white/80 shadow-[0_30px_80px_-24px_rgba(16,40,40,0.24)] outline outline-1 outline-[#2E6B6A]/25 backdrop-blur-xl" : "border-white/85 bg-white/55 backdrop-blur-xl shadow-[0_24px_60px_-24px_rgba(16,40,40,0.14)]"}`}
    >
      <div
        className={`px-[22px] py-[18px] text-lg font-medium ${featured ? "border-b border-[#111617]/[0.06] text-[#111617]" : "border-b border-[#111617]/[0.06]"}`}
      >
        {name}
      </div>
      <div className="flex flex-col gap-[18px] px-[22px] pb-[26px] pt-5">
        <p className="text-[15px] leading-normal text-[#4A5557]">{blurb}</p>
        <div className="flex flex-col gap-3.5 rounded-2xl p-[18px] bg-white/70 shadow-[0_4px_20px_rgba(16,40,40,0.06)]">
          <span className="font-display text-[32px] font-medium">
            {price}
            <span className="text-sm font-normal text-[#5B6669]"> {unit}</span>
          </span>
          <a
            href="#get"
            className={`flex h-11 items-center justify-center rounded-[10px] text-[14.5px] font-medium ${featured ? "bg-[#111617] text-white hover:bg-[#263032]" : "border border-[#D5DCDC] bg-white/70 hover:bg-white"}`}
          >
            {cta}
          </a>
        </div>
        <ul className="flex flex-col gap-3 text-[14.5px]">
          {features.map((f) => (
            <li key={f} className="flex gap-2.5">
              <svg
                aria-hidden
                width="18"
                height="18"
                viewBox="0 0 24 24"
                fill="none"
                stroke="#2E6B6A"
                strokeWidth="2.6"
                strokeLinecap="round"
                strokeLinejoin="round"
                className="mt-0.5 shrink-0"
              >
                <path d="M5 12l5 5L20 7" />
              </svg>
              {f}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}

function Pricing() {
  const [yearly, setYearly] = useState(true);
  return (
    <section
      id="pricing"
      className="mx-auto flex max-w-[1280px] scroll-mt-6 flex-col gap-10 px-5 pt-28 sm:px-6 sm:pt-32"
    >
      <div className="flex flex-wrap justify-between gap-6">
        <h2 className={`${H2} max-w-[480px]`}>A plan for every inbox</h2>
        <p className="max-w-[560px] text-[16.5px] leading-relaxed text-[#4A5557]">
          Start free, forever. Premium adds unlimited accounts and summaries, describe-it search,
          the file finder, quick replies, Send later and six background themes — on every iPhone and
          Mac you own.
        </p>
      </div>
      <div
        role="tablist"
        aria-label="Billing"
        className="relative flex self-center rounded-xl border border-[#D5DCDC] p-1"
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
            className={`h-10 rounded-[9px] px-[18px] text-sm font-medium ${yearly === y ? "bg-[#111617] text-white" : "text-[#5B6669]"}`}
          >
            {label}
          </button>
        ))}
        <span className="absolute -right-3.5 -top-3 flex h-[22px] items-center rounded-full bg-[#111617] px-2 text-[11px] font-semibold text-white">
          Save 16%
        </span>
      </div>
      <div className="grid items-start gap-5 md:grid-cols-3">
        <PlanCard
          name="Free"
          blurb="For anyone who wants a clean inbox without paying a thing."
          price="$0"
          unit="/ forever"
          cta="Get Mailbox"
          features={[
            "Spam and Noise filtering",
            "One email account",
            "30 smart summaries a month",
            "Later, swipes and screener",
          ]}
        />
        <PlanCard
          featured
          name="Premium"
          blurb="For busy inboxes and more than one account."
          price={yearly ? "$9.99" : "$0.99"}
          unit={yearly ? "/ year" : "/ month"}
          cta="Start 3-day free trial"
          features={[
            "Everything in Free",
            "Unlimited accounts and summaries",
            "Describe-it search and file finder",
            "Quick replies and Send later",
            "Six background themes",
          ]}
        />
        <PlanCard
          name="Lifetime"
          blurb="Pay once and keep Premium forever, on every device."
          price="$19.99"
          unit="/ once"
          cta="Buy Lifetime"
          features={["Everything in Premium", "No subscription", "All future updates"]}
        />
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
    "Unlimited accounts and smart summaries, describe-it search, the file finder, quick replies, Send later and five extra background themes. Free stays free forever.",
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
      className="mx-auto flex max-w-[1280px] scroll-mt-6 flex-wrap gap-12 px-5 pt-28 sm:px-6 sm:pt-32"
    >
      <div className="flex flex-[1_1_360px] flex-col gap-3.5">
        <h2 className={H2}>Questions before you switch</h2>
        <p className="max-w-[440px] text-base leading-relaxed text-[#4A5557]">
          Moving your email somewhere new is a big deal. Here’s what people ask most.
        </p>
      </div>
      <div className="flex flex-[1.2_1_480px] flex-col border-t border-[#111617]/[0.07]">
        {FAQS.map(([q, a], i) => {
          const isOpen = open === i;
          return (
            <div key={q} className="border-b border-[#111617]/[0.07]">
              <button
                aria-expanded={isOpen}
                onClick={() => setOpen(isOpen ? -1 : i)}
                className="flex min-h-16 w-full items-center justify-between gap-4 text-left text-base font-medium"
              >
                {q}
                <span
                  aria-hidden
                  className="flex h-[22px] w-[22px] shrink-0 items-center justify-center rounded-full border-[1.5px] border-[#5E6A7B] text-[15px] leading-none text-[#5B6669]"
                >
                  {isOpen ? "−" : "+"}
                </span>
              </button>
              {isOpen && (
                <p className="pb-5 pr-10 text-[15px] leading-relaxed text-[#4A5557]">{a}</p>
              )}
            </div>
          );
        })}
      </div>
    </section>
  );
}

function CtaAndFooter() {
  return (
    <section
      id="get"
      className="mt-28 scroll-mt-6 bg-[linear-gradient(180deg,rgba(246,247,247,0)_0%,#DDEBEA_18%,#5E8C89_38%,#22393A_56%,#142022_100%)] text-white sm:mt-32"
    >
      <div className="mx-auto flex max-w-[900px] flex-col items-center gap-[22px] px-6 pb-36 pt-28 text-center">
        <h2 className="font-display text-[clamp(36px,4.4vw,62px)] font-normal leading-[1.1] tracking-[-0.03em] text-[#111617]">
          Your inbox is waiting to be quiet
        </h2>
        <p className="text-lg leading-relaxed text-[#111617]">
          Free to start on iPhone and Mac. Premium free for 3 days.
        </p>
        <p className="text-[15px] text-[#111617]/75">
          Mailbox is in early access for iPhone (iOS 17+) and Mac (macOS 14+).
        </p>
      </div>
      <footer className="relative mx-auto flex max-w-[1280px] flex-col gap-12 overflow-hidden px-5 pb-10 sm:px-6">
        <div className="flex flex-wrap justify-between gap-10">
          <div className="flex max-w-[300px] flex-col gap-3.5">
            <Logo light />
            <span className="text-[14.5px] leading-relaxed text-[#A9BAB8]">
              Email that sorts itself, for iPhone and Mac.
            </span>
          </div>
          <div className="flex flex-wrap gap-16 text-[14.5px]">
            <div className="flex flex-col gap-3">
              <span className="font-medium">Product</span>
              <a href="#features" className="text-[#A9BAB8] hover:text-white">
                Features
              </a>
              <a href="#pricing" className="text-[#A9BAB8] hover:text-white">
                Pricing
              </a>
              <a href="#iphone" className="text-[#A9BAB8] hover:text-white">
                iPhone
              </a>
            </div>
            <div className="flex flex-col gap-3">
              <span className="font-medium">Company</span>
              <a href="/privacy" className="text-[#A9BAB8] hover:text-white">
                Privacy
              </a>
              <a href="#faq" className="text-[#A9BAB8] hover:text-white">
                FAQ
              </a>
            </div>
          </div>
        </div>
        <span
          aria-hidden
          className="bg-gradient-to-b from-white/25 to-white/0 bg-clip-text text-center font-display text-[clamp(110px,20vw,300px)] font-semibold leading-[0.8] tracking-[-0.05em] text-transparent"
        >
          mailbox
        </span>
        <div className="flex flex-wrap justify-between gap-3 text-[13.5px] text-[#A9BAB8]">
          <span>© 2026 Mailbox. No ads. No selling your data.</span>
          <a href="/privacy" className="hover:text-white">
            Privacy Policy
          </a>
        </div>
      </footer>
    </section>
  );
}

const THEMES: [string, string, string, boolean][] = [
  ["Porcelain", "#F8F8F6", "#E8ECEB", false],
  ["Sage", "#EDF3EC", "#D5E3D5", true],
  ["Sky", "#EFF6F8", "#D3E8E8", true],
  ["Slate", "#F1F3F5", "#DCE1E5", true],
  ["Amber", "#FBF4E9", "#F1DDBD", true],
  ["Crimson", "#FBF0EF", "#EBC7C3", true],
];

const MORE: [string, string][] = [
  [
    "One line per email",
    "A dense list with the time, sender and subject on one line under centred day bands — far more mail on screen than a typical email app.",
  ],
  [
    "Rules that run themselves",
    "When an email is from someone or its subject says something, move it, mark it read, mute it or always notify you. Make one from any email in two taps.",
  ],
  [
    "Clear a whole day at once",
    "Press and hold a date to mark everything on or before it as read, archive it or delete it.",
  ],
  [
    "One-key shortcuts on Mac",
    "N next, P previous, R reply, F forward, E archive, L later, C write, S search. Off while you type.",
  ],
  [
    "Every account, one place",
    "See all your accounts together with a small colour dot for each, or switch to one with a tap.",
  ],
  [
    "Summaries when you want them",
    "Each email can show a one-line summary — tucked away until you tap to open it.",
  ],
];

function MoreFeatures() {
  return (
    <section className="mx-auto flex max-w-[1280px] flex-col gap-12 px-5 pt-28 sm:px-6 sm:pt-32">
      <div className="flex flex-wrap items-end justify-between gap-6">
        <h2 className={`${H2} max-w-[560px]`}>Made for getting through it fast</h2>
        <p className="max-w-[480px] text-[16.5px] leading-relaxed text-[#4A5557]">
          Small things that add up to an inbox you finish, on iPhone and Mac.
        </p>
      </div>
      <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
        {MORE.map(([title, body]) => (
          <article key={title} className={`flex flex-col gap-2 rounded-[14px] p-6 ${GLASS}`}>
            <h3 className="text-[17px] font-medium">{title}</h3>
            <p className="text-[15px] leading-relaxed text-[#4A5557]">{body}</p>
          </article>
        ))}
      </div>
      <div className={`flex flex-wrap items-center gap-8 rounded-[14px] p-6 sm:p-8 ${GLASS}`}>
        <div className="flex max-w-[360px] flex-col gap-2">
          <span className="self-start rounded-full bg-[#111617] px-2.5 py-0.5 text-[11.5px] font-semibold text-white">
            Premium
          </span>
          <h3 className="text-[22px] font-medium tracking-[-0.01em]">Six soft backgrounds</h3>
          <p className="text-[15px] leading-relaxed text-[#4A5557]">
            Porcelain comes free. Premium adds Sage, Sky, Slate, Amber and Crimson — the same calm
            light from the corner, in your colour.
          </p>
        </div>
        <ul className="grid flex-1 grid-cols-3 gap-3 sm:grid-cols-6">
          {THEMES.map(([name, from, to, paid]) => (
            <li key={name} className="flex flex-col items-center gap-2">
              <span
                className="h-16 w-full rounded-[10px] border border-[#C9D2D1]"
                style={{ background: `linear-gradient(200deg, ${from}, ${to})` }}
                aria-hidden="true"
              />
              <span className="text-[13px] text-[#3C4749]">
                {name}
                {paid ? "" : " · free"}
              </span>
            </li>
          ))}
        </ul>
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
        <section className="mx-auto flex max-w-[1280px] flex-wrap items-center gap-x-14 gap-y-8 px-5 pt-[72px] sm:px-6">
          <span className="max-w-[240px] text-lg leading-snug">
            Works with the email you already have
          </span>
          <div className="flex flex-1 flex-wrap justify-between gap-x-10 gap-y-6 text-[22px] font-medium tracking-[-0.01em] text-[#8A9497]">
            {["Gmail", "iCloud Mail", "Outlook", "Yahoo Mail", "Fastmail", "Any IMAP"].map((p) => (
              <span key={p}>{p}</span>
            ))}
          </div>
        </section>
        <section className="mx-auto max-w-[900px] px-6 py-28 text-center sm:py-[120px]">
          <p className="text-[clamp(26px,3vw,40px)] font-normal leading-[1.3] tracking-[-0.02em]">
            Most email isn’t for you.{" "}
            <span className="text-[#8A9497]">Mailbox reads the signals, keeps the</span>{" "}
            newsletters, promos and scams{" "}
            <span className="text-[#8A9497]">out of the way, and puts the</span> few emails that
            need you <span className="text-[#8A9497]">right at the top.</span>
          </p>
        </section>
        <Features />
        <IphoneSection />
        <MoreFeatures />
        <PrivacyBand />
        <Pricing />
        <Faq />
        <CtaAndFooter />
      </main>
    </div>
  );
}
