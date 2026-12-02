import { createFileRoute } from "@tanstack/react-router";
import { Children, isValidElement, useEffect, useLayoutEffect, useRef, useState, type ReactElement, type ReactNode } from "react";

import { AppBand, AppRow, Envelope, INK2, INK3, PhoneSlice, TEAL } from "@/components/phone";
import { AnalyticsBadge, GLASS, Logo, NIGHT, PAGE_BG, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Mailbox — your inbox, sorted before you open it" },
      {
        name: "description",
        content:
          "Mailbox for iPhone and Mac: junk stays out, important mail comes first, and everything else waits until you're ready.",
      },
      { property: "og:title", content: "Mailbox — your inbox, sorted before you open it" },
      {
        property: "og:description",
        content: "Junk stays out. Important mail comes first. The rest waits for you.",
      },
    ],
  }),
  component: Index,
});

const H2 =
  "font-display font-normal tracking-[-0.025em] text-[clamp(32px,3.2vw,46px)] leading-[1.15] text-balance";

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


/** A centred day band, as in the app ("Today", "Yesterday", "Fri, Nov 27"). */
function DayBand({ children, h = 24 }: { children: ReactNode; h?: number }) {
  return (
    <div
      className="flex items-center justify-center border-b border-[#111617]/[0.13] bg-[#111617]/[0.05] text-[11px] font-semibold text-[#111617]"
      style={{ height: h }}
    >
      {children}
    </div>
  );
}

/**
 * The Mac window is always drawn at its desktop size, then scaled to fit. On a phone it shows
 * one section of it, the open email with its summary, large enough to read, instead of the
 * whole window in miniature or a cramped single column.
 */
const WINDOW_W = 1192;
const WINDOW_H = 492;
const READER_X = 400; // where the reading pane starts in the window
function ScaledWindow() {
  const box = useRef<HTMLDivElement>(null);
  const [fit, setFit] = useState<{ scale: number; x: number; w: number } | null>(null);
  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    const measure = () => {
      const width = el.clientWidth;
      const narrow = width < 720;
      const w = narrow ? WINDOW_W - READER_X : WINDOW_W;
      setFit({ scale: Math.min(1, width / w), x: narrow ? READER_X : 0, w });
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  const w = fit?.w ?? WINDOW_W;
  return (
    <div
      ref={box}
      className="relative -mb-16 w-full overflow-hidden rounded-[10px] border border-[#E4E6E6] bg-white shadow-[0_40px_100px_-30px_rgba(0,0,0,0.5)] sm:-mb-36"
      style={{ aspectRatio: `${w} / ${WINDOW_H}` }}
    >
      <div
        className={`absolute left-0 top-0 origin-top-left ${fit ? "" : "invisible"}`}
        style={{ width: WINDOW_W, transform: `scale(${fit?.scale ?? 1}) translateX(${-(fit?.x ?? 0)}px)` }}
      >
        <MacWindow />
      </div>
    </div>
  );
}

/** The current Mac app: top bar with Write and plain-word places, dense list, labelled reader. */
function MacWindow() {
  return (
    <div
      role="img"
      aria-label="The Mailbox app on a Mac"
      className="overflow-hidden bg-white font-sans text-[#111617]"
    >
      <div className="flex h-[52px] items-center gap-3 border-b border-[#C9D2D1] bg-[#FAFAF9] px-4">
        <span className="flex gap-[7px]">
          <span className="h-[11px] w-[11px] rounded-full bg-[#FF5F57]" />
          <span className="h-[11px] w-[11px] rounded-full bg-[#FEBC2E]" />
          <span className="h-[11px] w-[11px] rounded-full bg-[#28C840]" />
        </span>
        <span className="ml-3 flex items-center gap-1.5 rounded-[7px] border border-[#B8C2C1] bg-white px-3 py-[5px] text-[12px] font-semibold text-[#111617]">
          Write
          <span className="flex h-[16px] min-w-[16px] items-center justify-center rounded-[4px] border border-[#B8C2C1] px-1 text-[9.5px] font-semibold text-[#4A5557]">
            ⌘N
          </span>
        </span>
        <span className="flex flex-1 items-center justify-center gap-1 text-[12.5px]">
          <span className="px-2.5 py-1.5 text-[#3C4749]">Later</span>
          <span className="flex items-center gap-1.5 rounded-[7px] bg-[#4A5560] px-3 py-1.5 font-semibold text-white">
            Inbox
            <span className="rounded-[5px] bg-white/25 px-1.5 text-[10.5px] font-bold">13</span>
          </span>
          <span className="px-2.5 py-1.5 text-[#3C4749]">Sent</span>
          <span className="px-2.5 py-1.5 text-[#3C4749]">More ⌄</span>
        </span>
        <span className="flex items-center gap-1.5">
          <svg width="16" height="16" viewBox="0 0 20 20" aria-hidden>
            <circle cx="10" cy="10" r="7.5" fill="none" stroke="rgba(17,22,23,0.18)" strokeWidth="2.5" />
            <circle cx="10" cy="10" r="7.5" fill="none" stroke="#2F7CF6" strokeWidth="2.5" strokeLinecap="round" strokeDasharray="31 47" transform="rotate(-90 10 10)" />
          </svg>
          <span className="flex h-6 w-6 items-center justify-center rounded-full text-[11px] font-semibold text-white" style={{ background: TEAL }}>
            F
          </span>
        </span>
      </div>
      <div className="flex h-[440px]">
        <div className="flex w-[400px] shrink-0 flex-col border-r border-[#C9D2D1]">
          <div className="px-3 py-2.5">
            <span className="flex h-8 items-center gap-2 rounded-[5px] border border-[#C9D2D1] px-2.5 text-xs text-[#4A5557]">
              <SearchGlyph /> Describe an email or file…
            </span>
          </div>
          <DayBand>Today</DayBand>
          <MacRow time="9:41 AM" from="DocuSign" subject="Lease renewal — please sign" selected label="Sign" />
          <MacRow time="8:12 AM" from="Stripe" subject="Your payout is on the way" label="Paid" />
          <MacRow time="7:30 AM" from="Maya Chen" subject="Dinner Thursday?" />
          <DayBand>Yesterday</DayBand>
          <MacRow time="6:05 PM" from="Greenway" subject="Move-out checklist" read pdf />
          <MacRow time="2:18 PM" from="Chase" subject="Your statement is ready" read />
          <MacRow time="9:02 AM" from="Ana López" subject="Trip photos" read />
          <DayBand>Fri, Nov 27</DayBand>
          <MacRow time="4:40 PM" from="QuiverAI" subject="Your payment went through" read />
          <MacRow time="11:10 AM" from="Lovable" subject="Your verification code" read />
        </div>
        <div className="flex min-w-0 flex-1 flex-col">
          <div className="flex h-[46px] items-center gap-1.5 border-b border-[#C9D2D1] px-4 text-xs">
            {[
              ["Archive", "E"],
              ["Later", "L"],
              ["Forward", "F"],
            ].map(([t, k]) => (
              <span key={t} className="flex items-center gap-1.5 rounded-[5px] border border-[#C9D2D1] bg-white px-2.5 py-[5px]">
                {t}
                <span className="flex h-[15px] min-w-[15px] items-center justify-center rounded-[3px] border border-[#C9D2D1] bg-[#F4F5F6] px-1 text-[9px] font-semibold text-[#4A5557]">
                  {k}
                </span>
              </span>
            ))}
          </div>
          <div className="flex flex-1 flex-col gap-3 px-6 py-5">
            <span className="text-[19px] font-bold tracking-tight">Lease renewal — please sign</span>
            <div className="flex flex-col text-[12px]">
              {[
                ["From", "DocuSign"],
                ["To", "me"],
                ["Date", "Today, 9:41 AM"],
              ].map(([k, v]) => (
                <span key={k} className="flex gap-3 border-b border-[#111617]/[0.06] py-1">
                  <span className="w-[34px] text-[#6E787B]">{k}</span>
                  <span>{v}</span>
                </span>
              ))}
            </div>
            {/* The app's open summary: a thin outline, "Summary" in the theme colour, Hide on the right. */}
            <div className="flex flex-col gap-1 rounded-[7px] border border-[#B8C2C1] px-3 pb-2.5 pt-1.5">
              <span className="flex items-center justify-between text-[11px]">
                <span className="flex items-center gap-1 font-semibold" style={{ color: TEAL }}>
                  <svg aria-hidden width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round"><path d="M4 6h16M4 10h10M4 14h16M4 18h10" /></svg>
                  Summary
                </span>
                <span className="font-medium text-[#4A5557]">Hide ⌃</span>
              </span>
              <span className="text-[12.5px] text-[#111617]">
                Sign the lease renewal for Unit 4B by Friday to keep your current rent.
              </span>
            </div>
            {/* Key facts the app finds on the device, as small outlined chips. */}
            <FactChip>Sign by Friday</FactChip>
            <span className="text-[13.5px] leading-[1.65] text-[#1F2729]">
              Greenway Properties has sent you a document to review and sign:{" "}
              <span className="underline" style={{ color: TEAL }}>
                Lease Renewal — Unit 4B
              </span>
              .
            </span>
            <span className="text-[13.5px] leading-[1.65] text-[#1F2729]">
              Please sign by Friday to keep the current rent.
            </span>
            <div className="mt-auto flex flex-col gap-2 rounded-[8px] border border-[#C9D2D1] bg-white p-2">
              <span className="px-1 pt-1 text-[12.5px] text-[#6E787B]">Reply to DocuSign…</span>
              <span className="flex items-center justify-end">
                <span
                  className="flex min-w-[86px] items-center justify-center gap-1.5 rounded-[6px] px-3 py-[5px] text-[12px] font-semibold text-white"
                  style={{ background: "#4A5560" }}
                >
                  Send
                  <span className="rounded-[3px] border border-white/30 bg-white/15 px-1 text-[9px]">⌘↩</span>
                </span>
              </span>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}

function MacRow({
  time,
  from,
  subject,
  selected,
  read,
  pdf,
  label,
}: {
  time: string;
  from: string;
  subject: string;
  selected?: boolean;
  read?: boolean;
  pdf?: boolean;
  label?: keyof typeof ROW_LABEL;
}) {
  return (
    <div
      className="mx-1.5 flex h-[30px] items-center gap-2 rounded-[6px] px-2.5 text-[12.5px]"
      style={
        selected
          ? {
              background: "#fff",
              border: "1px solid rgba(46,107,106,0.8)",
              boxShadow: "0 1px 4px rgba(46,107,106,0.18)",
            }
          : undefined
      }
    >
      <span className="flex w-3.5 shrink-0 justify-center [&_svg]:h-3 [&_svg]:w-3.5">
        <Envelope open={read} />
      </span>
      <span className="w-[58px] shrink-0 text-[11px] text-[#4A5557]">
        {time}
      </span>
      <span className={`w-[96px] shrink-0 truncate ${read ? "" : "font-bold"}`}>{from}</span>
      <span className={`flex min-w-0 flex-1 items-center gap-1.5 truncate ${read ? "" : "font-semibold"}`}>
        {subject}
        {pdf && (
          <span className="rounded-[3px] bg-[#FDE8E4] px-1 py-px text-[9px] font-extrabold text-[#B3261E]">
            PDF
          </span>
        )}
      </span>
      {label && <RowLabel kind={label} />}
    </div>
  );
}

/** The app's row labels: a short word at the end of a row, in a calm colour (as in the app). */
const ROW_LABEL = {
  Sign: ["#F0F1F4", "#535461"],
  "Bill due": ["#FBF0DA", "#8A5A00"],
  Package: ["#E5EDEF", "#2C4A52"],
  Paid: ["#E1EFE3", "#036E43"],
} as const;

function RowLabel({ kind }: { kind: keyof typeof ROW_LABEL }) {
  const ink = ROW_LABEL[kind][1];
  return (
    <span className="shrink-0 text-[11px] font-semibold" style={{ color: ink }}>
      {kind}
    </span>
  );
}

/** The app's Packages card, open: one order with its progress, tracking number, Copy and the carrier's page. */
function PackagesCardMock() {
  const stages = ["Ordered", "Shipped", "Out for delivery", "Delivered"];
  const row = (store: string, status: string, done: number, strong: boolean, tracking?: [string, string]) => (
    <div className="flex flex-col gap-[9px] border-t border-[#C9D2D1] p-[14px]">
      <div className="flex items-baseline">
        <span className="flex-1 truncate text-[15px] font-semibold">{store}</span>
        <span className={`text-[13px] ${strong ? "font-semibold text-[#2C4A52]" : "text-[#4A5557]"}`}>{status}</span>
      </div>
      <div className="flex flex-col gap-1">
        <div className="flex gap-1">
          {stages.map((s, i) => (
            <span key={s} className="h-1 flex-1 rounded-full" style={{ background: i <= done ? "#2C4A52" : "#DCE2E1" }} />
          ))}
        </div>
        <div className="flex gap-1">
          {stages.map((s, i) => (
            <span key={s} className={`flex-1 truncate text-[11px] ${i === done ? "font-semibold text-[#2C4A52]" : "text-[#4A5557]"} ${i === 3 ? "text-right" : ""}`}>{s}</span>
          ))}
        </div>
      </div>
      {tracking ? (
        <div className="flex items-center gap-2">
          <span className="min-w-0 flex-1 truncate text-[12.5px] tabular-nums text-[#4A5557]">{tracking[0]} · {tracking[1]}</span>
          <span className="flex h-8 items-center rounded-[7px] bg-[#111617]/[0.06] px-2.5 text-[12.5px] font-semibold">Copy</span>
          <span className="flex h-8 items-center rounded-[7px] bg-[#111617] px-2.5 text-[12.5px] font-semibold text-white">Track on {tracking[0]} ↗</span>
        </div>
      ) : (
        <span className="text-[12.5px] text-[#4A5557]">Tracking appears when the shop emails it</span>
      )}
    </div>
  );
  return (
    <div className="overflow-hidden rounded-[14px] border border-[#DCE2E1] bg-white">
      <div className="flex min-h-[52px] items-center gap-2.5 px-[14px]">
        <span className="flex h-[30px] w-[30px] items-center justify-center rounded-lg bg-[#E5EDEF] text-[#2C4A52]">
          <svg aria-hidden width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinejoin="round"><path d="M3 7.5L12 3l9 4.5v9L12 21l-9-4.5z" /><path d="M3 7.5L12 12l9-4.5M12 12v9" /></svg>
        </span>
        <span className="flex-1 text-[15px] font-semibold">Packages</span>
        <svg aria-hidden width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="#4A5557" strokeWidth="3" strokeLinecap="round"><path d="M6 15l6-6 6 6" /></svg>
      </div>
      {row("Sole Supply", "Arrives today", 2, true, ["UPS", "1Z999AA10123456784"])}
      {row("Bright Home", "Ordered Sunday", 0, false)}
    </div>
  );
}

/** The app's Sale seasons screen, cropped to its list: the region row and three seasons with switches. */
function SaleSeasonsMock() {
  const sw = (on: boolean) => (
    <span aria-hidden className="relative h-[31px] w-[51px] shrink-0 rounded-full" style={{ background: on ? "#2E6B6A" : "#E1E5E4" }}>
      <span className="absolute top-[2px] h-[27px] w-[27px] rounded-full bg-white shadow-[0_1px_3px_rgba(0,0,0,0.2)]" style={{ left: on ? 22 : 2 }} />
    </span>
  );
  const row = (title: string, dates: string, on: boolean, last = false) => (
    <div className={`flex items-center gap-3 py-3 ${last ? "" : "border-b border-[#C9D2D1]"}`}>
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="text-[16px] font-semibold">{title}</span>
        <span className="text-[13px] text-[#4A5557]">{dates}</span>
      </span>
      {sw(on)}
    </div>
  );
  return (
    <div className="flex flex-col gap-3">
      <div className="flex items-center gap-3 rounded-[14px] border border-[#DCE2E1] bg-white p-4">
        <span className="flex flex-1 flex-col gap-0.5">
          <span className="text-[16px] font-semibold">Region</span>
          <span className="text-[13px] text-[#4A5557]">Seasons and dates follow your region</span>
        </span>
        <span className="text-[15px] text-[#4A5557]">United States ›</span>
      </div>
      <div className="rounded-[14px] border border-[#DCE2E1] bg-white px-4">
        {row("Black Friday to Cyber Monday", "Nov 20 – Dec 2 · on now", true)}
        {row("Holiday gift season", "Dec 3 – Dec 24", true)}
        {row("Valentine’s Day", "Feb 1 – Feb 14", false, true)}
      </div>
    </div>
  );
}

/** The app's Undo bar: the whole block takes the colour of what happened (red for spam, as in
 *  the app), with the icon and words in a darker shade of it, and Undo on the right. */
function UndoBar({ children }: { children: ReactNode }) {
  return (
    <div className="flex min-h-[52px] items-center gap-2.5 rounded-lg border border-[#F0C9C3] bg-[#F9E4E1] pl-2.5 pr-2 text-[#8C2A1F] shadow-[0_6px_16px_rgba(16,40,40,0.12)]">
      <span className="flex h-7 w-7 shrink-0 items-center justify-center">
        <svg aria-hidden width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round">
          <path d="M5 22V3h12l-2 4.5L17 12H5" />
        </svg>
      </span>
      <span className="min-w-0 flex-1 truncate text-[14.5px] font-medium">{children}</span>
      <span className="flex h-8 shrink-0 items-center rounded-md bg-[#8C2A1F]/10 px-3 text-[14px] font-semibold">
        Undo
      </span>
    </div>
  );
}

/** The app's Undo send bar: the calm blue-grey card shown for a few seconds after Send, with a
 *  ring counting down and Undo on the right. Same size and shape as the swipe Undo bar. */
function UndoSendBar({ to, subject, left = 7, of = 10 }: { to: string; subject: string; left?: number; of?: number }) {
  const c = 2 * Math.PI * 10;
  return (
    <div className="flex min-h-[56px] items-center gap-2.5 rounded-lg border border-[#CCDCE0] bg-[#E5EDEF] pl-3 pr-2 text-[#2C4A52] shadow-[0_6px_16px_rgba(16,40,40,0.12)]">
      <svg role="img" aria-label={`${left} seconds left to undo`} width="26" height="26" viewBox="0 0 26 26" className="shrink-0">
        <circle cx="13" cy="13" r="10" fill="none" stroke="currentColor" strokeOpacity="0.18" strokeWidth="3" />
        <circle cx="13" cy="13" r="10" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeDasharray={c} strokeDashoffset={c * (1 - left / of)} transform="rotate(-90 13 13)" />
        <text x="13" y="17" textAnchor="middle" fontSize="11" fontWeight="700" fill="currentColor">{left}</text>
      </svg>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-[14.5px] font-semibold">Sending to {to}…</span>
        <span className="truncate text-[12.5px]">{subject}</span>
      </span>
      <span className="flex h-9 shrink-0 items-center rounded-[7px] bg-[#2C4A52]/[0.12] px-4 text-[15px] font-semibold">Undo</span>
    </div>
  );
}

/** The top of an open email in the app: From, To, Subject, Sent, with faint lines between. */
function MailHeader({ from, address, to, subject, sent }: { from: string; address: string; to: string; subject: string; sent: string }) {
  const line = (label: string, value: ReactNode) => (
    <div className="flex items-baseline gap-2.5 border-b border-[#111617]/[0.06] py-2 text-[13.5px]">
      <span className="w-[62px] shrink-0" style={{ color: INK3 }}>
        {label}
      </span>
      <span className="min-w-0 flex-1 truncate">{value}</span>
    </div>
  );
  return (
    <div>
      {line("From", <><b className="font-semibold">{from}</b><span style={{ color: INK2 }}>{"  "}{address}</span></>)}
      {line("To", to)}
      {line("Subject", <b className="font-semibold">{subject}</b>)}
      {line("Sent", sent)}
    </div>
  );
}

/** The app's open summary: a thin outline, "Summary" in the theme colour, Hide on the right. */
function OpenSummary({ children }: { children: ReactNode }) {
  return (
    <div className="rounded-[7px] border border-[#B8C2C1] px-3.5 pb-3.5 pt-1.5">
      <div className="flex min-h-8 items-center justify-between">
        <span className="flex items-center gap-1.5 text-[13px] font-semibold" style={{ color: TEAL }}>
          <svg aria-hidden width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round">
            <path d="M4 6h16M4 10h10M4 14h16M4 18h10" />
          </svg>
          Summary
        </span>
        <span className="flex items-center gap-1 text-[13px] font-medium" style={{ color: INK2 }}>
          Hide
          <svg aria-hidden width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round"><path d="M6 15l6-6 6 6" /></svg>
        </span>
      </div>
      <p className="text-[15px] leading-[1.45]">{children}</p>
    </div>
  );
}

/** A key fact the app finds on the device ("Sign by Friday", "Code 482913"): an outlined chip like the Summary button. */
function FactChip({ children, large }: { children: ReactNode; large?: boolean }) {
  return (
    <span
      className={`inline-flex items-center gap-1.5 self-start rounded-[7px] border border-[#B8C2C1] font-semibold text-[#111617] ${large ? "h-[30px] px-2.5 text-[13.5px]" : "h-[22px] px-2 text-[11px]"}`}
    >
      <svg aria-hidden width={large ? 13 : 10} height={large ? 13 : 10} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
        <path d="M3 17c3-1 4-6 6-6s1 5 3 5 3-3 4-3 2 2 5 2" />
        <path d="M3 21h18" />
      </svg>
      {children}
    </span>
  );
}

/** The app's "Bring it back…" choices (the first options of the real sheet). */
const SNOOZE_OPTIONS: [string, string, string][] = [
  ["Later Today", "Today, 1:30 PM", "M5 8h11v6a5 5 0 0 1-5 5H10a5 5 0 0 1-5-5zM16 10h2a2 2 0 0 1 0 4h-2M8 3v2M11 3v2"],
  ["This Evening", "Today, 6:00 PM", "M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z"],
  ["Tomorrow", "Tomorrow, 8:00 AM", "M3 18h18M7 18a5 5 0 0 1 10 0M12 4v4M5 10l1.5 1.5M19 10l-1.5 1.5"],
  ["This Weekend", "Saturday, Dec 5, 9:00 AM", "M4 12V9a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v3M3 12h18v5H3zM5 17v2M19 17v2"],
  ["Next Week", "Monday, Dec 7, 8:00 AM", "M4 8h16v11H4zM9 8V5h6v3M4 13h16"],
  ["In a Month", "Wednesday, Dec 30, 8:00 AM", "M4 6h16v14H4zM4 10h16M8 3v4M16 3v4"],
];

function SnoozeSheet({ subject, count = 6 }: { subject: string; count?: number }) {
  return (
    <div>
      <div className="flex flex-col gap-1">
        <span className="text-[22px] font-bold">Bring it back…</span>
        <span className="truncate text-[14px]" style={{ color: INK2 }}>{subject}</span>
      </div>
      <div className="mt-5 grid grid-cols-2 gap-3">
        {SNOOZE_OPTIONS.slice(0, count).map(([t, w, d]) => (
          <div key={t} className="flex min-h-[112px] flex-col gap-2.5 rounded-[7px] bg-[#F2F6F5] p-4">
            <svg aria-hidden width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="#111617" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
              <path d={d} />
            </svg>
            <span className="text-[17px] font-semibold">{t}</span>
            <span className="truncate text-[12px]" style={{ color: INK2 }}>{w}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

/** A piece of the app shown at its real size inside a feature panel. */
function AppCard({ children, className = "" }: { children: ReactNode; className?: string }) {
  return (
    <div className={`overflow-hidden rounded-t-[14px] border border-b-0 border-[#E4E6E6] bg-[linear-gradient(200deg,#F8F9F9,#E9EDEC)] font-sans text-[#111617] shadow-[0_12px_40px_rgba(16,40,40,0.10)] ${className}`}>
      {children}
    </div>
  );
}

/** Screen 1 — Spam kept out: the Inbox right after marking one Starbucks email as spam. */
function SpamScreen() {
  return (
    <PhoneSlice label="Every Starbucks email leaves the Inbox at once, with Undo">
      <div className="pt-[52px]">
        <AppBand>Today</AppBand>
        <AppRow time="8:40 AM" from="Mom" subject="Dinner on Sunday?" />
        <AppRow time="7:15 AM" from="City Power" subject="Your bill is ready" label="Bill due" />
        <AppRow time="6:58 AM" from="Chase" subject="Payment received" read label="Paid" />
        <AppBand>Yesterday</AppBand>
        <AppRow time="6:20 PM" from="Maya Chen" subject="Photos from Saturday" read />
        <AppRow time="2:05 PM" from="Greenway" subject="Move-out checklist" read />
        <div className="px-4 pt-5">
          <UndoBar>Marked 20 emails from Starbucks as spam</UndoBar>
        </div>
      </div>
    </PhoneSlice>
  );
}

/** Screen 2 — Important up top: an important email open, with its summary showing. */
function ImportantScreen() {
  return (
    <PhoneSlice label="An important email with its short summary open">
      <div className="px-4 pt-[50px]">
        <MailHeader from="DocuSign" address="dse@docusign.net" to="Jordan Lee" subject="Lease renewal for Unit 4B" sent="Mon, Nov 30, 2026, 9:41 AM" />
        <div className="mt-5">
          <OpenSummary>Sign the renewal for Unit 4B by Friday to keep your current rent. It takes about two minutes.</OpenSummary>
        </div>
        <div className="mt-3">
          <FactChip large>Sign by Friday</FactChip>
        </div>
        <p className="mt-5 text-[16px] leading-[1.5] text-[#2A3335]">
          Hi Jordan, Greenway Property has sent you a document to review and sign: Lease renewal, Unit 4B…
        </p>
      </div>
    </PhoneSlice>
  );
}

/** Screen 3 — The rest waits: the app's "Bring it back…" choices. */
function LaterScreen() {
  return (
    <PhoneSlice label="Later: pick when an email comes back">
      <div className="px-4 pt-[50px]">
        <SnoozeSheet subject="Move-out checklist" />
      </div>
    </PhoneSlice>
  );
}

function PhoneRow({
  time,
  from,
  subject,
  read,
}: {
  time: string;
  from: string;
  subject: string;
  read?: boolean;
}) {
  return (
    <div className="flex h-[34px] items-center gap-2 border-b border-[#C9D2D1]/70 px-3.5 text-[12.5px]">
      <span className="w-[34px] shrink-0 text-[10.5px] text-[#4A5557]">{time}</span>
      <span className={`w-[74px] shrink-0 truncate ${read ? "" : "font-bold"}`}>{from}</span>
      <span className={`min-w-0 truncate ${read ? "" : "font-semibold"}`}>{subject}</span>
    </div>
  );
}

/* ---------- sections ---------- */

function Hero() {
  const deal = useDeal();
  return (
    // The sky runs up under the sticky header so the top of the page is one band of colour.
    <section className={`-mt-[84px] pt-[84px] ${NIGHT}`}>
      <div className="mx-auto flex max-w-[1240px] flex-col px-5 sm:px-6">
        <div className="flex flex-wrap items-end justify-between gap-x-10 gap-y-8 pb-12 pt-10 text-white sm:pb-16 sm:pt-24">
          <div className="flex min-w-0 max-w-[640px] flex-[1_1_440px] flex-col gap-[22px]">
            {deal ? (
              <a
                href="#pricing"
                className="inline-flex min-h-8 flex-wrap items-center gap-x-2 self-start rounded-[4px] border border-white/30 bg-white/[0.08] px-3 py-1 text-[13.5px] font-medium hover:bg-white/15"
              >
                <span className="rounded-[3px] bg-white px-1.5 text-[11.5px] font-bold uppercase tracking-wide text-[#111617]">Cyber deal</span>
                {deal.percent}% off for the first 10 · code {deal.code} · {deal.left} left →
              </a>
            ) : (
              <a
                href="#features"
                className="inline-flex h-8 items-center self-start rounded-[4px] border border-white/20 px-3 text-[13.5px] font-medium hover:bg-white/10"
              >
                New · Send later is here →
              </a>
            )}
            <h1 className="font-display text-[clamp(40px,5vw,66px)] font-medium leading-[1.04] tracking-[-0.035em]">
              Your inbox, sorted before you open it
            </h1>
          </div>
          <div className="flex min-w-0 max-w-[440px] flex-[1_1_320px] flex-col gap-6">
            <p className="text-lg leading-relaxed text-white/75">
              Junk stays out, important mail comes first, and everything else waits until you’re
              ready. For iPhone and Mac, with Gmail, iCloud, Yahoo and more.
            </p>
            <div className="grid grid-cols-1 gap-2.5 sm:flex sm:flex-wrap">
              <a
                href="#pricing"
                className="inline-flex h-[52px] items-center justify-center rounded-md bg-white px-6 text-base font-medium text-[#111617] hover:bg-white/90"
              >
                Get Mailbox free
              </a>
              <a
                href="#features"
                className="inline-flex h-[52px] items-center justify-center rounded-md border border-white/25 px-6 text-base font-medium text-white hover:bg-white/10"
              >
                See how it works
              </a>
            </div>
          </div>
        </div>
        <ScaledWindow />
      </div>
    </section>
  );
}

/** The five features as one screen-sized showcase: titles on the left, the matching app
 *  preview on the right. It moves on by itself and stops once someone picks one. */
function FeatureTabs({ children }: { children: ReactNode }) {
  const items = Children.toArray(children).filter(isValidElement) as ReactElement<{
    icon: ReactNode;
    title: string;
    body: string;
    children: ReactNode;
  }>[];
  const [active, setActive] = useState(0);
  const [held, setHeld] = useState(false);
  useEffect(() => {
    if (held) return;
    const t = setInterval(() => setActive((i) => (i + 1) % items.length), 6000);
    return () => clearInterval(t);
  }, [held, items.length]);
  return (
    <div className={`grid overflow-hidden rounded-[18px] md:grid-cols-[minmax(0,0.9fr)_minmax(0,1.1fr)] ${GLASS}`}>
      <div role="tablist" aria-label="Features" className="flex flex-col p-3 sm:p-4">
        {items.map((it, i) => {
          const on = i === active;
          return (
            <button
              key={it.props.title}
              role="tab"
              aria-selected={on}
              onClick={() => {
                setActive(i);
                setHeld(true);
              }}
              className={`relative flex flex-col gap-1.5 rounded-[12px] px-4 py-3.5 text-left transition-colors sm:px-5 ${on ? "bg-white shadow-[0_6px_24px_rgba(16,40,40,0.08)]" : "hover:bg-white/50"}`}
            >
              <span className="flex items-center gap-3">
                <span className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-[9px] transition-opacity [&_svg]:h-[18px] [&_svg]:w-[18px] ${on ? "bg-[#2E6B6A]/10 opacity-100" : "opacity-60"}`}>
                  {it.props.icon}
                </span>
                <span className={`text-[16.5px] font-medium tracking-[-0.01em] ${on ? "text-[#111617]" : "text-[#4A5557]"}`}>
                  {it.props.title}
                </span>
              </span>
              <span
                className={`grid pl-11 text-[14.5px] leading-relaxed text-[#4A5557] transition-[grid-template-rows,opacity] duration-300 ${on ? "grid-rows-[1fr] opacity-100" : "grid-rows-[0fr] opacity-0"}`}
              >
                <span className="overflow-hidden">{it.props.body}</span>
              </span>
              {on && !held && (
                <span className="absolute inset-x-5 bottom-1.5 h-[2px] overflow-hidden rounded-full bg-[#111617]/[0.06]">
                  <span key={active} className="block h-full origin-left animate-[featureprogress_6s_linear_forwards] bg-[#2E6B6A]/60" />
                </span>
              )}
            </button>
          );
        })}
      </div>
      <div className="relative flex min-h-[340px] items-end justify-center border-t border-[#E7E3DC] bg-[#F3F1EC] px-4 pt-8 font-sans text-[#17171A] sm:px-8 md:min-h-[400px] md:border-l md:border-t-0 md:px-12 md:pt-12">
        {items.map((it, i) => (
          <div
            key={it.props.title}
            aria-hidden={i !== active}
            className={`absolute inset-x-4 bottom-0 mx-auto max-w-[460px] transition-[opacity,translate] duration-500 sm:inset-x-8 md:inset-x-12 ${i === active ? "translate-y-0 opacity-100" : "pointer-events-none translate-y-3 opacity-0"}`}
          >
            {it.props.children}
          </div>
        ))}
      </div>
      <style>{`@keyframes featureprogress{from{transform:scaleX(0)}to{transform:scaleX(1)}}`}</style>
    </div>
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
    // A wide, horizontal showcase: words on one side, the app on the other.
    <article
      className={`flex flex-col overflow-hidden rounded-lg md:flex-row md:items-stretch ${GLASS} ${tint}`}
    >
      <div className="flex flex-col justify-center gap-3 p-6 sm:p-8 md:w-[38%] md:p-12">
        {icon}
        <h3 className="text-[22px] font-medium tracking-[-0.02em] sm:text-[24px]">{title}</h3>
        <p className="text-[16px] leading-relaxed text-[#4A5557]">{body}</p>
      </div>
      <div className="flex flex-1 items-end justify-center border-t border-[#E7E3DC] bg-[#F3F1EC] px-4 pt-6 sm:px-8 sm:pt-10 md:min-h-[340px] font-sans text-[#17171A] md:border-l md:border-t-0 md:px-14 md:pt-12">
        <div className="w-full max-w-[460px]">{children}</div>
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
      className="mx-auto flex max-w-[1280px] scroll-mt-6 flex-col gap-10 px-5 py-16 sm:px-6 sm:py-20"
    >
      <div className="flex flex-wrap items-start justify-between gap-6">
        <h2 className={`${H2} max-w-[640px] text-[clamp(30px,3vw,44px)] leading-[1.15]`}>
          Everything your inbox used to drown in, sorted in one place
        </h2>
        <div className="flex max-w-[420px] flex-col gap-4">
          <p className="text-[17px] leading-relaxed text-[#4A5557]">
            Every email lands where it belongs the moment it arrives. You decide what’s left — and
            it learns from you.
          </p>
          <a
            href="#pricing"
            className="inline-flex h-12 items-center self-start rounded-md bg-[#111617] px-5 text-[15px] font-medium text-white hover:bg-[#263032]"
          >
            See plans
          </a>
        </div>
      </div>
      <FeatureTabs>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M4 7h16M7 12h10M10 17h4" />
            </svg>
          }
          title="Noise, out of the way"
          body="Newsletters, promotions and automated mail wait in Noise, one line per sender, and never notify you. Newsletters have their own tab there. Unsubscribe, keep or block each sender in one click."
          tint=""
        >
          <AppCard>
            <p className="px-4 pt-3 text-[14px]" style={{ color: INK2 }}>
              Newsletters, promotions and automated mail wait here. They never notify you.
            </p>
            <div className="flex gap-2.5 px-4 pb-2 pt-3">
              <span className="flex h-[34px] items-center gap-1.5 rounded-lg border border-[#B8C2C1] bg-white px-3.5 text-[14px] font-semibold">
                <svg aria-hidden width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round"><path d="M3 4h18v4H3zM5 8v12h14V8M10 12h4" /></svg>
                Archive All
              </span>
              <span className="flex h-[34px] items-center rounded-lg border border-[#B8C2C1] bg-white px-3.5 text-[14px] font-semibold">Spam</span>
            </div>
            <div className="relative pb-4">
              {(
                [
                  ["9", "Airline Deals", "Fares from $59 this week", true],
                  ["6", "Shop Updates", "Your order has shipped", false],
                  ["12", "Starbucks", "Ready for Friendsgiving?", false],
                  ["31", "Spotify", "Your 2026 Wrapped is here", false],
                  ["8", "Bright Home", "Your cart misses you", false],
                ] as const
              ).map(([c, n, subj, unread], i) => (
                <div key={n} className={`flex h-[38px] items-center gap-2 pl-4 ${i === 1 ? "bg-white/70" : ""}`}>
                  <span className="flex w-4 justify-center"><Envelope open={!unread} /></span>
                  <span className="w-[34px] shrink-0 text-[11.5px] tabular-nums" style={{ color: INK2 }}>{c}</span>
                  <span className={`w-[100px] shrink-0 truncate text-[13.5px] ${unread ? "font-bold" : "text-[#2A3335]"}`}>{n}</span>
                  <span className={`min-w-0 flex-1 truncate text-[13.5px] ${unread ? "font-semibold" : "text-[#2A3335]"}`}>{subj}</span>
                  <span className="flex w-9 justify-center text-[15px] font-semibold" style={{ color: INK2 }}>···</span>
                </div>
              ))}
              {/* The row's menu, open: the same three choices as in the app. */}
              <div className="absolute right-3 top-[74px] w-[200px] overflow-hidden rounded-[13px] bg-white/95 text-[14.5px] shadow-[0_12px_40px_rgba(16,40,40,0.22)] backdrop-blur">
                {(
                  [
                    ["Unsubscribe", "M4 6h16v12H4zM4 7l8 6 8-6M15 18h6", false],
                    ["Keep in Inbox", "M3 13l3-8h12l3 8v6H3zM3 13h5l1 2h6l1-2h5", false],
                    ["Block", "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM5.6 5.6l12.8 12.8", true],
                  ] as const
                ).map(([t, d, red], i) => (
                  <div key={t} className={`flex h-[42px] items-center justify-between px-3.5 ${i ? "border-t border-[#111617]/[0.08]" : ""}`} style={{ color: red ? "#D2483A" : "#111617" }}>
                    {t}
                    <svg aria-hidden width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d={d} /></svg>
                  </div>
                ))}
              </div>
            </div>
          </AppCard>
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
          <AppCard className="px-4 pt-4">
            <SnoozeSheet subject="Move-out checklist" count={4} />
            <div className="h-4" />
          </AppCard>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M5 21V4" />
              <path d="M5 4h11l-2 4 2 4H5" />
            </svg>
          }
          title="Spam once, gone for good"
          body="Mark one email as spam and every email from that sender leaves your inbox, and anything new they send goes straight to Spam. Changed your mind? Undo brings them all back."
          tint=""
        >
          <AppCard>
            <AppBand>Today</AppBand>
            <AppRow time="8:40 AM" from="Mom" subject="Dinner on Sunday?" />
            <AppRow time="7:15 AM" from="City Power" subject="Your bill is ready" label="Bill due" />
            <AppBand>Yesterday</AppBand>
            <AppRow time="6:20 PM" from="Maya Chen" subject="Photos from Saturday" read />
            <AppRow time="2:05 PM" from="Greenway" subject="Move-out checklist" read />
            <div className="px-4 pb-5 pt-4">
              <UndoBar>Marked 20 emails from Starbucks as spam</UndoBar>
            </div>
          </AppCard>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <rect x="3" y="5" width="18" height="16" rx="2" />
              <path d="M3 10h18M8 3v4M16 3v4" />
            </svg>
          }
          title="Sale seasons"
          body="Around Black Friday, the holidays, Valentine’s and more, sales go to Noise, even from shops that usually reach your Inbox, or wait in Later until it’s over. People, receipts, shipping and your rules stay put. Dates follow your country."
          tint=""
        >
          <AppCard className="p-4">
            <SaleSeasonsMock />
          </AppCard>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M3 7.5L12 3l9 4.5v9L12 21l-9-4.5z" />
              <path d="M3 7.5L12 12l9-4.5M12 12v9" />
            </svg>
          }
          title="Packages, without the hunt"
          body="Orders on their way sit folded at the top of your Inbox, read from the shop's own emails on your device. One tap shows where each is, the tracking number to copy, and the carrier's page. Delivered ones send a quiet notice."
          tint=""
        >
          <AppCard className="p-4">
            <PackagesCardMock />
          </AppCard>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M9 14L4 9l5-5" />
              <path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11" />
            </svg>
          }
          title="Undo send"
          body="Spotted a typo the moment you hit Send? For a few seconds after, one tap on Undo brings it back to edit, before it ever leaves. Pick 5 to 30 seconds in Settings."
          tint=""
        >
          <AppCard>
            <AppBand>Today</AppBand>
            <AppRow time="6:02 PM" from="Maya Chen" subject="Dinner Thursday?" read />
            <AppRow time="5:40 PM" from="Chase" subject="Your statement is ready" read />
            <AppRow time="4:15 PM" from="UPS" subject="Out for delivery today" read label="Package" />
            <div className="px-4 pb-5 pt-4">
              <UndoSendBar to="Maya Chen" subject="Re: Dinner Thursday?" />
            </div>
          </AppCard>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M4 6h16M4 11h16M4 16h9" />
            </svg>
          }
          title="Summaries where you want them"
          body="Every email has a short summary a tap away. Choose whether it opens on its own for important email, everything in your inbox, all email, or never."
          tint=""
        >
          <AppCard className="px-4 pb-5 pt-2">
            <MailHeader from="Maya Chen" address="maya@hey.com" to="Jordan Lee" subject="Dinner Thursday?" sent="Mon, Nov 30, 2026, 7:30 AM" />
            <div className="mt-4">
              <OpenSummary>Maya asks if 7pm at Lupa on Thursday works for you.</OpenSummary>
            </div>
          </AppCard>
        </FeatureCard>
        <FeatureCard
          icon={
            <svg {...iconProps}>
              <path d="M5 5h14M5 10h14M5 15h9M5 20h6" />
            </svg>
          }
          title="Email that’s easy to read"
          body="Messy plain-text email is tidied as you open it: comfortable spacing, real paragraphs and headings, short clean links without tracking, and codes shown large with a Copy button."
          tint=""
        >
          <AppCard className="flex flex-col gap-4 px-4 pb-5 pt-5">
            <span className="text-[17px] font-semibold">Verify it’s you</span>
            <p className="text-[16px] leading-[1.5] text-[#111617]">
              Enter this code to confirm it’s you and continue. If you didn’t request it, you can safely ignore this email.
            </p>
            {/* One-time codes: large, with Copy — as the app shows them. */}
            <span className="flex items-center gap-3 self-start rounded-lg border border-[#C9D2D1] bg-white/70 px-4 py-3">
              <span className="font-mono text-[26px] font-semibold tracking-[4px]">518495</span>
              <span className="flex h-[30px] items-center gap-1.5 rounded-md bg-[#111617]/[0.06] px-2.5 text-[13px] font-semibold" style={{ color: INK2 }}>
                <svg aria-hidden width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round"><path d="M8 8h11v13H8zM5 16H4V3h11v1" /></svg>
                Copy
              </span>
            </span>
            <span className="text-[11.5px]" style={{ color: INK3 }}>Terms · Privacy · Unsubscribe</span>
          </AppCard>
        </FeatureCard>
      </FeatureTabs>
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
  const screens: [ReactNode, string, string, string][] = [
    [<SpamScreen key="s" />, "#2B3B3D", "Spam kept out", "Mark one email as spam and the whole sender leaves — with Undo, just in case."],
    [<ImportantScreen key="i" />, "#2E6B6A", "Important up top", "Bills, people and deadlines get their own tab, with a short summary a tap away."],
    [<LaterScreen key="l" />, "#4A5560", "The rest waits for you", "Swipe left, pick a time, and it’s back at the top of your Inbox right when you said."],
  ];
  return (
    <section id="iphone" className="scroll-mt-6 overflow-hidden py-14 sm:py-16">
      <div className="mx-auto flex max-w-[1280px] flex-col gap-10 px-5 sm:px-6">
        <div className="flex flex-col items-center gap-3 text-center">
          <h2 className="font-display text-[clamp(26px,2.6vw,36px)] font-normal leading-[1.4] tracking-[-0.02em] text-balance">
            Spam
            <InlineIcon from="#2B3B3D" to="#111617">
              <svg {...g}>
                <path d="M5 21V4" />
                <path d="M5 4h11l-2 4 2 4H5" />
              </svg>
            </InlineIcon>
            kept out.
            Important
            <InlineIcon from="#3C6F6D" to="#2E6B6A">
              <svg width="20" height="20" viewBox="0 0 24 24" fill="#fff">
                <path d="M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8L3.5 9.7l5.9-.9z" />
              </svg>
            </InlineIcon>
            up top.
            The rest
            <InlineIcon from="#4A5557" to="#3C4749">
              <svg {...g}>
                <circle cx="12" cy="13" r="8" />
                <path d="M12 9v4l2.5 2" />
              </svg>
            </InlineIcon>
            waits for you.
          </h2>
          <p className="max-w-[680px] text-[16.5px] leading-relaxed text-[#4A5557]">
            On iPhone, search lives in the bar under your thumb, and Later · Inbox · Noise are one
            swipe apart.
          </p>
        </div>
        {/* Three phones side by side; on a phone screen they scroll sideways. */}
        <div className="-mx-5 flex snap-x snap-mandatory gap-5 overflow-x-auto px-5 pb-2 sm:mx-0 sm:px-0 lg:grid lg:grid-cols-3 lg:overflow-visible">
          {screens.map(([phone, colour, title, body]) => (
            <figure key={title} className="flex w-[360px] max-w-[calc(100vw-40px)] shrink-0 snap-center flex-col items-center gap-5 lg:w-auto">
              <figcaption className="flex w-full max-w-[300px] flex-col items-center gap-1.5 text-center lg:min-h-[76px]">
                <span className="flex items-center gap-2 text-[17px] font-medium">
                  <span aria-hidden className="h-2.5 w-2.5 rounded-full" style={{ background: colour }} />
                  {title}
                </span>
                <span className="text-[14.5px] leading-relaxed text-[#4A5557]">{body}</span>
              </figcaption>
              {phone}
            </figure>
          ))}
        </div>
      </div>
    </section>
  );
}

function PrivacyBand() {
  const s = {
    width: 22,
    height: 22,
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "#fff",
    strokeWidth: 1.7,
    strokeLinecap: "round" as const,
    strokeLinejoin: "round" as const,
    "aria-hidden": true,
  };
  const badges: [ReactNode, string, string][] = [
    [
      <svg key="d" {...s}>
        <rect x="6" y="2.5" width="12" height="19" rx="2.5" />
        <path d="M10.5 18.5h3" />
      </svg>,
      "Smart sorting is your choice",
      "Off until you turn it on in Settings. Then it sends the sender, subject and a short preview to sort and summarise. Never stored.",
    ],
    [
      <svg key="s" {...s}>
        <ellipse cx="12" cy="6" rx="7" ry="3" />
        <path d="M5 6v12c0 1.7 3.1 3 7 3s7-1.3 7-3V6M4 4l16 16" />
      </svg>,
      "Never stored on our servers",
      "Mail goes straight from your provider to your device.",
    ],
    [
      <svg key="k" {...s}>
        <rect x="5" y="10.5" width="14" height="10" rx="2" />
        <path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5" />
      </svg>,
      "Password in Keychain",
      "Kept by Apple’s Keychain and never sent to us.",
    ],
    [
      <svg key="a" {...s}>
        <circle cx="12" cy="12" r="8.5" />
        <path d="M6 18L18 6" />
      </svg>,
      "No ads, no selling",
      "You pay for the app, so your data isn’t the product.",
    ],
  ];
  const facts = [
    ["0", "emails stored on our servers"],
    ["30", "free summaries every month"],
    ["3 days", "free Premium trial"],
    ["6", "background themes with Premium"],
  ];
  return (
    <section id="privacy" className="scroll-mt-6 bg-[#111617] text-white">
      <div className="mx-auto flex max-w-[1280px] flex-col gap-10 px-5 py-20 sm:gap-12 sm:px-6 sm:py-24">
        <div className="flex flex-wrap items-end justify-between gap-6">
          <h2 className={`${H2} max-w-[560px]`}>Private by design, not by promise</h2>
          <p className="max-w-[440px] text-[16.5px] leading-relaxed text-white/65">
            Your mail and your password stay on your device, never on our servers. Smart sorting
            is off until you turn it on; then it sends a short preview of new emails to sort and
            summarise them, never stored.
          </p>
        </div>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 sm:gap-4 lg:grid-cols-4">
          {badges.map(([icon, label, detail]) => (
            <div
              key={label}
              className="flex flex-col gap-4 rounded-2xl border border-white/10 bg-white/[0.04] p-6"
            >
              <span className="flex h-12 w-12 items-center justify-center rounded-xl border border-white/15 bg-white/[0.06]">
                {icon}
              </span>
              <span className="flex flex-col gap-1.5">
                <span className="text-[16.5px] font-medium">{label}</span>
                <span className="text-[14.5px] leading-relaxed text-white/60">{detail}</span>
              </span>
            </div>
          ))}
        </div>
        <div className="grid grid-cols-2 overflow-hidden rounded-2xl border border-white/10 lg:grid-cols-4">
          {facts.map(([n, l], i) => (
            <div
              key={l}
              className={`flex flex-col gap-1 p-6 sm:p-8 ${i % 2 === 1 ? "border-l border-white/10" : ""} ${i >= 2 ? "border-t border-white/10 lg:border-t-0" : ""} ${i === 2 ? "lg:border-l lg:border-white/10" : ""}`}
            >
              <span className="font-display text-[40px] font-light tracking-[-0.03em] sm:text-[52px]">{n}</span>
              <span className="text-[14.5px] text-white/60">{l}</span>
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
  href,
  note,
  dealLabel,
  features,
  featured,
}: {
  name: string;
  blurb: string;
  price: string;
  unit: string;
  cta: string;
  /** Free downloads the Mac app; paid plans open Stripe checkout. */
  href: string;
  /** A small line under the button. */
  note?: string;
  /** "50% off" while the launch deal is on. */
  dealLabel?: string;
  features: string[];
  featured?: boolean;
}) {
  return (
    <div
      className={`overflow-hidden rounded-[14px] border ${featured ? "border-[#111617] bg-white shadow-[0_30px_80px_-24px_rgba(10,40,90,0.22)]" : "border-[#E4E6E6] bg-white"}`}
    >
      <div
        className="flex flex-col gap-1 px-[22px] pb-0 pt-5"
      >
        <span className="text-lg font-medium">{name}</span>
        <p className="text-[14.5px] leading-snug text-[#4A5557] md:min-h-[2.75em]">{blurb}</p>
      </div>
      <div className="flex flex-col gap-4 px-[22px] pb-6 pt-4">
        <div className="flex flex-col gap-3">
          <span className="flex flex-wrap items-baseline gap-x-2 gap-y-1">
            <span className="font-display text-[34px] font-medium leading-none">
              {price}
              <span className="text-sm font-normal text-[#4A5557]"> {unit}</span>
            </span>
            {dealLabel && (
              <span className="rounded-full bg-[#111617] px-2 py-0.5 text-[11.5px] font-semibold text-white">{dealLabel}</span>
            )}
          </span>
          <a
            href={href}
            className="flex h-11 items-center justify-center rounded-[10px] bg-[#111617] text-[14.5px] font-medium text-white hover:bg-[#263032]"
          >
            {cta}
          </a>
          {note && <p className="text-center text-[12px] leading-snug text-[#4A5557]">{note}</p>}
        </div>
        <ul className="flex flex-col gap-2.5 border-t border-[#111617]/[0.06] pt-4 text-[14.5px]">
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
  const deal = useDeal();
  const dealLabel = deal ? `${deal.percent}% off first payment` : undefined;
  return (
    <section
      id="pricing"
      className="mx-auto flex max-w-[1280px] scroll-mt-6 flex-col gap-8 px-5 py-20 sm:px-6 sm:py-24"
    >
      <div className="flex flex-wrap items-end justify-between gap-6">
        <div className="flex max-w-[620px] flex-col gap-3">
          <h2 className={H2}>A plan for every inbox</h2>
          <p className="text-[16px] leading-relaxed text-[#4A5557]">
            Start free, forever. Premium unlocks everything — on every iPhone and Mac you own.
          </p>
        </div>
      <div
        role="tablist"
        aria-label="Billing"
        className="relative flex rounded-xl border border-[#D5DCDC] bg-white/60 p-1"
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
            className={`h-10 rounded-[9px] px-[18px] text-sm font-medium ${yearly === y ? "bg-[#111617] text-white" : "text-[#4A5557]"}`}
          >
            {label}
          </button>
        ))}
        <span className="absolute -right-3.5 -top-3 flex h-[22px] items-center rounded-full bg-[#111617] px-2 text-[11px] font-semibold text-white">
          Save 16%
        </span>
      </div>
      </div>
      {deal && (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-[14px] bg-[#111617] px-5 py-4 text-white sm:px-6">
          <p className="text-[15px] leading-snug">
            <b className="font-semibold">Cyber deal:</b> {deal.percent}% off your first payment for the first 10 customers. Code{" "}
            <b className="rounded-[4px] bg-white/15 px-1.5 py-0.5 font-mono text-[14px] font-semibold tracking-wide">{deal.code}</b>{" "}
            is added for you at checkout.
          </p>
          <span className="rounded-full bg-white px-3 py-1 text-[13px] font-semibold text-[#111617]">
            {deal.left} of 10 left
          </span>
        </div>
      )}
      <div className="grid items-start gap-5 md:grid-cols-3">
        <PlanCard
          name="Free"
          blurb="For anyone who wants a clean inbox without paying a thing."
          price="$0"
          unit="/ forever"
          cta="Download for Mac"
          href="/download"
          note="First launch: System Settings → Privacy & Security → Open Anyway."
          features={[
            "Mac and iPhone app downloads",
            "Spam and Noise filtering",
            "One email account",
            "30 on-device summaries a month",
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
          href={`/api/checkout?plan=${yearly ? "yearly" : "monthly"}`}
          dealLabel={dealLabel}
          features={[
            "Everything in Free",
            "Unlimited accounts and summaries",
            "Server summaries and quick replies",
            "Describe-it search and file finder",
            "Send later",
            "Six background themes",
          ]}
        />
        <PlanCard
          name="Lifetime"
          blurb="Pay once and keep Premium forever, on every device."
          price="$19.99"
          unit="/ once"
          cta="Buy Lifetime"
          href="/api/checkout?plan=lifetime"
          dealLabel={dealLabel}
          features={["Everything in Premium", "No subscription", "All future updates"]}
        />
      </div>
      <div className="flex flex-wrap items-center justify-between gap-4 rounded-[14px] border border-[#111617]/[0.08] bg-white/70 px-5 py-4 sm:px-6">
        <div className="flex items-center gap-3.5">
          <img src="/sideload-icon.png" alt="" width={40} height={40} className="h-10 w-10 rounded-[10px]" />
          <p className="text-[15px] leading-snug text-[#2A3335]">
            <b className="font-semibold text-[#111617]">The iPhone app is free.</b> Sideload, our free Mac app,
            puts it on your phone in one click.
          </p>
        </div>
        <div className="flex flex-wrap gap-2.5">
          <a
            href="/api/ipa"
            className="inline-flex h-11 items-center justify-center rounded-[10px] border border-[#D5DCDC] bg-white px-5 text-[14.5px] font-medium hover:bg-[#F6F7F7]"
          >
            iPhone app (.ipa)
          </a>
          <a
            href="/sideload"
            className="inline-flex h-11 items-center justify-center rounded-[10px] bg-[#111617] px-5 text-[14.5px] font-medium text-white hover:bg-[#263032]"
          >
            Download Sideload
          </a>
        </div>
      </div>
    </section>
  );
}

const FAQS: [string, string][] = [
  [
    "Is my email stored on your servers?",
    "No. Mailbox connects straight from your device to your email provider and keeps your mail on your device. Smart sorting is off until you turn it on in Settings. When it's on, the sender, subject and a short preview of each new email (up to about 600 characters) are sent to Mailbox's server to sort it, write its one-line summary and suggest replies. That text is processed for the answer and not stored.",
  ],
  [
    "How do I get the iPhone app?",
    "It's free. The easiest way to install it is Sideload, our free one-button Mac app: plug in your iPhone, enter your Apple ID and press Install. After that, Sideload on your iPhone keeps it up to date. You can also download the iPhone app file (.ipa) from this page and use AltStore or SideStore.",
  ],
  [
    "Why does my Mac say Mailbox can't be opened?",
    "Mailbox isn't notarized by Apple yet, so the first time you open it macOS stops it. Open System Settings → Privacy & Security, scroll down and click Open Anyway, then confirm. You only need to do this once.",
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
    "Unlimited accounts and summaries, server summaries and quick replies, describe-it search, the file finder, Send later and five extra background themes. Free stays free forever.",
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
      className="mx-auto flex max-w-[1280px] scroll-mt-6 flex-wrap gap-10 px-5 py-16 sm:gap-12 sm:px-6 sm:py-24"
    >
      <div className="flex flex-[1_1_360px] flex-col gap-4 self-start lg:sticky lg:top-8">
        <h2 className={H2}>Questions before you switch</h2>
        <p className="max-w-[440px] text-base leading-relaxed text-[#4A5557]">
          Moving your email somewhere new is a big deal. Here’s what people ask most.
        </p>
        <div className={`mt-2 flex max-w-[440px] flex-col gap-3 rounded-[14px] p-5 ${GLASS}`}>
          <span className="text-[15px] font-medium">Want the details?</span>
          <span className="text-[14.5px] leading-relaxed text-[#4A5557]">
            The privacy policy explains exactly what Mailbox touches — and what it never does.
          </span>
          <div className="flex flex-wrap gap-2 pt-1">
            <a
              href="/privacy"
              className="inline-flex h-10 items-center rounded-md border border-[#B8C2C1] bg-white px-4 text-[14px] font-medium hover:bg-[#F4F5F6]"
            >
              Read the privacy policy
            </a>
            <a
              href="#pricing"
              className="inline-flex h-10 items-center rounded-md px-3 text-[14px] font-medium text-[#4A5557] hover:text-[#111617]"
            >
              See plans →
            </a>
          </div>
        </div>
      </div>
      <div className="flex flex-[1.2_1_480px] flex-col gap-2">
        {FAQS.map(([q, a], i) => {
          const isOpen = open === i;
          return (
            <div
              key={q}
              className={`rounded-[14px] border transition-colors ${isOpen ? "border-[#E7E3DC] bg-white shadow-[0_1px_2px_rgba(20,18,14,0.04)]" : "border-transparent hover:bg-white/60"}`}
            >
              <button
                aria-expanded={isOpen}
                onClick={() => setOpen(isOpen ? -1 : i)}
                className="flex min-h-[60px] w-full items-center justify-between gap-4 px-5 text-left text-[16px] font-medium"
              >
                {q}
                <span
                  aria-hidden
                  className={`flex h-7 w-7 shrink-0 items-center justify-center rounded-full text-[16px] leading-none transition-transform duration-200 ${isOpen ? "rotate-45 bg-[#4A5560] text-white" : "bg-[#111617]/[0.06] text-[#4A5557]"}`}
                >
                  +
                </span>
              </button>
              {isOpen && (
                <p className="px-5 pb-5 pr-14 text-[15px] leading-relaxed text-[#4A5557]">{a}</p>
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
      className="mt-20 scroll-mt-6 bg-[#0E1011] text-white sm:mt-32"
    >
      <div className="relative mx-auto flex max-w-[900px] flex-col items-center gap-[22px] px-6 pb-24 pt-20 text-center sm:pb-36 sm:pt-28">
        <span
          aria-hidden
          className="pointer-events-none absolute left-1/2 top-10 h-[320px] w-[620px] max-w-full -translate-x-1/2 rounded-full bg-[radial-gradient(closest-side,rgba(167,175,181,0.22),rgba(167,175,181,0))] blur-2xl"
        />
        <img
          src="/app-icon.png"
          alt=""
          aria-hidden
          width={80}
          height={80}
          className="relative h-16 w-16 rounded-[18px] shadow-[0_16px_44px_rgba(0,0,0,0.5)] ring-1 ring-white/15 sm:h-20 sm:w-20 sm:rounded-[22px]"
        />
        <h2 className="relative max-w-[760px] text-balance font-display text-[clamp(36px,4.4vw,62px)] font-normal leading-[1.08] tracking-[-0.03em] text-white">
          Your inbox is waiting to be quiet
        </h2>
        <p className="relative text-lg leading-relaxed text-white/80">
          Free to start on iPhone and Mac. Premium free for 3 days.
        </p>
        <div className="relative mt-2 grid w-full grid-cols-1 gap-2.5 sm:flex sm:w-auto">
          <a
            href="#pricing"
            className="inline-flex h-[52px] items-center justify-center rounded-md bg-white px-7 text-base font-medium text-[#111617] hover:bg-white/90"
          >
            Get Mailbox free
          </a>
          <a
            href="#features"
            className="inline-flex h-[52px] items-center justify-center rounded-md border border-white/25 px-7 text-base font-medium text-white hover:bg-white/10"
          >
            See how it works
          </a>
        </div>
        <div className="relative flex flex-wrap justify-center gap-2 pt-2 text-[13px] text-white/70">
          {["iPhone · iOS 17+", "Mac · macOS 14+", "Early access"].map((t) => (
            <span key={t} className="rounded-full border border-white/15 px-3 py-1">
              {t}
            </span>
          ))}
        </div>
      </div>
      <footer className="relative mx-auto flex max-w-[1280px] flex-col gap-12 overflow-hidden px-5 pb-10 sm:px-6">
        <div className="flex flex-wrap justify-between gap-10">
          <div className="flex max-w-[300px] flex-col gap-3.5">
            <Logo light />
            <span className="text-[14.5px] leading-relaxed text-white/80">
              Your inbox, sorted before you open it. For iPhone and Mac.
            </span>
          </div>
          <div className="flex flex-wrap gap-16 text-[14.5px]">
            <div className="flex flex-col gap-3">
              <span className="font-medium">Product</span>
              <a href="#features" className="text-white/80 hover:text-white">
                Features
              </a>
              <a href="#pricing" className="text-white/80 hover:text-white">
                Pricing
              </a>
              <a href="#iphone" className="text-white/80 hover:text-white">
                iPhone
              </a>
              <a href="/sideload" className="text-white/80 hover:text-white">
                Sideload (free)
              </a>
            </div>
            <div className="flex flex-col gap-3">
              <span className="font-medium">Company</span>
              <a href="/privacy" className="text-white/80 hover:text-white">
                Privacy
              </a>
              <a href="#faq" className="text-white/80 hover:text-white">
                FAQ
              </a>
            </div>
          </div>
        </div>
        {/* The wordmark, big and fading out — the SVG is used as a mask over a soft gradient. */}
        <span
          aria-hidden
          className="mx-auto block aspect-[2035/448] w-full max-w-[1100px] bg-gradient-to-b from-white/25 to-white/0 [mask-image:url(/wordmark.svg)] [mask-position:center] [mask-repeat:no-repeat] [mask-size:contain] [-webkit-mask-image:url(/wordmark.svg)] [-webkit-mask-position:center] [-webkit-mask-repeat:no-repeat] [-webkit-mask-size:contain]"
        />
        <div className="flex flex-wrap justify-between gap-3 text-[13.5px] text-white/80">
          <span>© 2026 Mailbox. No ads. No selling your data.</span>
          <span className="flex flex-wrap items-center gap-5">
            <a href="/privacy" className="hover:text-white">
              Privacy Policy
            </a>
            <AnalyticsBadge onDark />
          </span>
        </div>
      </footer>
    </section>
  );
}

const THEMES: [string, string, string, boolean][] = [
  ["Porcelain", "#E9ECEE", "#C9CFD3", false],
  ["Sage", "#EDF3EC", "#D5E3D5", true],
  ["Sky", "#EFF6F8", "#D3E8E8", true],
  ["Slate", "#F1F3F5", "#DCE1E5", true],
  ["Amber", "#FBF4E9", "#F1DDBD", true],
  ["Crimson", "#FBF0EF", "#EBC7C3", true],
];

const MORE: [string, string][] = [
  [
    "Codes in one tap",
    "Turn it on and sign-in emails show their code right in the list. One tap copies it, no need to open the email.",
  ],
  [
    "No-reply emails, as a card",
    "Emails from noreply addresses open as a light card you swipe away, with no Reply box, since nobody reads replies to them.",
  ],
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
    "⌘N new email, ⌘K search, E archive, L later, R reply, F forward, N next, P previous, ⌘↩ send — each shown as a small key on its button. Single keys are off while you type.",
  ],
  [
    "Every account, one place",
    "See all your accounts together with a small colour dot for each, or switch to one with a tap.",
  ],
  [
    "Your theme, everywhere",
    "The email you’re on, input boxes and the Send button all pick up your background’s colour — subtle, never loud.",
  ],
  [
    "A reply box that stays out of the way",
    "Write your reply right under the email, then send with ⌘↩ on Mac. Expand it for the full editor.",
  ],
  [
    "Send later",
    "Write it now and choose when it goes out — tomorrow morning, Monday, or any time you pick.",
  ],
  [
    "Starred means important",
    "Star an email and it moves to Important; unstar it and it goes back where it was.",
  ],
];

const MORE_ICONS: Record<string, string> = {
  "Codes in one tap": "M8 8h11v13H8zM5 16H4V3h11v1",
  "No-reply emails, as a card": "M5 5h14v14H5zM9 10l-2 2 2 2M7 12h6a3 3 0 0 1 3 3M4 20L20 4",
  "One line per email": "M4 6h16M4 11h16M4 16h16",
  "Rules that run themselves": "M4 7h10M4 12h6M4 17h10M17 5l3 3-3 3M17 14l3 3-3 3",
  "Clear a whole day at once": "M7 3v3M17 3v3M4 8h16M5 5h14v15H5zM9 14l2 2 4-4",
  "One-key shortcuts on Mac": "M4 7h16v10H4zM7 10h1M10 10h1M13 10h1M16 10h1M8 14h8",
  "Every account, one place": "M8 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM16 11a3 3 0 1 0 0-6M3 19c0-3 2.5-5 5-5s5 2 5 5M15 14c2.5 0 5 2 5 5",
  "Your theme, everywhere": "M12 3a9 9 0 1 0 0 18c1 0 1.5-.8 1.5-1.6 0-.9-.6-1.4-.6-2.2 0-.9.7-1.6 1.6-1.6H17a4 4 0 0 0 4-4c0-4.7-4-8.6-9-8.6zM7.5 11.5h.01M10 7.5h.01M15 7.5h.01",
  "A reply box that stays out of the way": "M4 5h16v10H8l-4 4z",
  "Send later": "M4 12l16-8-6 16-2-6zM12 14l3-3",
  "Starred means important": "M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8L3.5 9.7l5.9-.9z",
};

function MoreFeatures() {
  return (
    <section id="more" className="mx-auto flex max-w-[1280px] scroll-mt-6 flex-col gap-8 px-5 py-14 sm:px-6 sm:py-16">
      <div className="flex flex-wrap items-end justify-between gap-6">
        <h2 className={H2}>Made for getting through it fast</h2>
        <p className="max-w-[480px] text-[16.5px] leading-relaxed text-[#4A5557]">
          Small things that add up to an inbox you finish, on iPhone and Mac.
        </p>
      </div>
      <div className="grid gap-3 sm:grid-cols-2 sm:gap-4 lg:grid-cols-3">
        {MORE.map(([title, body]) => (
          <article key={title} className={`flex flex-col gap-2 rounded-[14px] px-5 py-4 ${GLASS}`}>
            <span className="flex items-center gap-3">
              <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-[9px] bg-[#4A5560]/[0.08] text-[#4A5560]">
                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
                  <path d={MORE_ICONS[title] ?? "M5 12h14"} />
                </svg>
              </span>
              <h3 className="text-[16.5px] font-medium">{title}</h3>
            </span>
            {title === "One-key shortcuts on Mac" ? (
              <div className="flex flex-col gap-2.5">
                <p className="text-[14.5px] leading-relaxed text-[#4A5557]">
                  Every action has a key, shown right on its button.
                </p>
                <div className="flex flex-wrap gap-1.5">
                  {[["⌘N", "New"], ["⌘K", "Search"], ["E", "Archive"], ["L", "Later"], ["R", "Reply"], ["⌘↩", "Send"]].map(([k, l]) => (
                    <span key={k} className="flex items-center gap-1.5 rounded-md border border-[#E7E3DC] bg-[#F7F5F1] py-1 pl-1 pr-2 text-[12.5px] text-[#4A5557]">
                      <span className="min-w-[22px] rounded-[5px] border border-[#C9D2D1] bg-white px-1.5 py-px text-center text-[11.5px] font-semibold text-[#111617]">{k}</span>
                      {l}
                    </span>
                  ))}
                </div>
              </div>
            ) : (
              <p className="text-[14.5px] leading-relaxed text-[#4A5557]">{body}</p>
            )}
          </article>
        ))}
      </div>
      <div className={`flex flex-wrap items-center gap-6 rounded-[14px] px-5 py-5 sm:px-6 lg:flex-nowrap lg:gap-10 ${GLASS}`}>
        <div className="flex max-w-[380px] flex-col gap-1.5 lg:shrink-0">
          <span className="self-start rounded-full bg-[#111617] px-2.5 py-0.5 text-[11.5px] font-semibold text-white">
            Premium
          </span>
          <h3 className="text-[19px] font-medium tracking-[-0.01em]">Six soft backgrounds</h3>
          <p className="text-[14.5px] leading-relaxed text-[#4A5557]">
            Porcelain comes free. Premium adds Sage, Sky, Slate, Amber and Crimson — the same calm
            light from the corner, in your colour.
          </p>
        </div>
        <ul className="grid flex-1 grid-cols-3 gap-3 sm:grid-cols-6">
          {THEMES.map(([name, from, to, paid]) => (
            <li key={name} className="flex flex-col items-center gap-2">
              <span
                className="h-12 w-full rounded-[10px] border border-[#C9D2D1]"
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

type Deal = { active: boolean; left: number; code: string; percent: number };
/** The launch deal, live from Stripe (via /api/deal). Hidden until it answers, and once it's over. */
function useDeal(): Deal | null {
  const [deal, setDeal] = useState<Deal | null>(null);
  useEffect(() => {
    fetch("/api/deal")
      .then((r) => r.json())
      .then((d: Deal) => setDeal(d.active ? d : null))
      .catch(() => setDeal(null));
  }, []);
  return deal;
}

/** In-page links (Features, Pricing, Get Mailbox…) glide so the section sits in the
 *  middle of the screen; a section taller than the screen lines up with the top instead. */
function useCentredSectionLinks() {
  useEffect(() => {
    const go = (id: string, smooth: boolean) => {
      const el = document.getElementById(id);
      if (!el) return false;
      const r = el.getBoundingClientRect();
      const top = r.height < window.innerHeight
        ? window.scrollY + r.top - (window.innerHeight - r.height) / 2
        : window.scrollY + r.top - 12;
      window.scrollTo({ top: Math.max(0, top), behavior: smooth ? "smooth" : "auto" });
      return true;
    };
    const onClick = (e: MouseEvent) => {
      const a = (e.target as HTMLElement | null)?.closest?.("a");
      const href = a?.getAttribute("href") ?? "";
      const m = href.match(/^\/?#([\w-]+)$/);
      if (!m || (href.startsWith("/") && window.location.pathname !== "/")) return;
      if (m[1] && go(m[1], true)) {
        e.preventDefault();
        history.replaceState(null, "", `#${m[1]}`);
      }
    };
    document.addEventListener("click", onClick);
    if (window.location.hash) setTimeout(() => go(window.location.hash.slice(1), false), 50);
    return () => document.removeEventListener("click", onClick);
  }, []);
}

/** Provider marks for the "works with" band. Gmail, Outlook and iCloud use their own logos;
 *  Yahoo Mail, Fastmail and IMAP use simple marks in their colours. */
function ProviderLogo({ id }: { id: string }) {
  switch (id) {
    case "gmail":
      return (
        <svg aria-hidden viewBox="0 0 256 204" className="h-7 w-auto">
          <defs><linearGradient id="SVGHzDbHcwG" x1="165" x2="165" y1="44" y2="166" gradientUnits="userSpaceOnUse"><stop stopColor="#60d673"/><stop offset=".17" stopColor="#42c868"/><stop offset=".39" stopColor="#0ebc5f"/><stop offset=".62" stopColor="#00a9bb"/><stop offset=".86" stopColor="#3c90ff"/><stop offset="1" stopColor="#3186ff"/></linearGradient><linearGradient id="SVG41ATXboZ" x1="8" x2="184" y1="46.13" y2="46.13" gradientUnits="userSpaceOnUse"><stop offset=".08" stopColor="#ff63a0"/><stop offset=".3" stopColor="#fc413d"/><stop offset=".5" stopColor="#fc413d"/><stop offset=".65" stopColor="#fc413d"/><stop offset=".72" stopColor="#fc5c30"/><stop offset=".86" stopColor="#feb10c"/><stop offset=".91" stopColor="#fec700"/><stop offset=".96" stopColor="#ffdb0f"/></linearGradient></defs><path fill="url(#SVGHzDbHcwG)" d="M146 44h38v110c0 6.627-5.373 12-12 12h-20a6 6 0 0 1-6-6z" transform="translate(-11.636 -37.818)scale(1.45454)"/><path fill="#fc413d" d="M55.273 26.182H0v160c0 9.638 7.816 17.454 17.455 17.454h29.09a8.727 8.727 0 0 0 8.728-8.728z"/><path fill="url(#SVG41ATXboZ)" d="M39.226 30.456c-8.033-6.752-20.018-5.714-26.77 2.319c-6.752 8.032-5.714 20.017 2.319 26.77l76.078 63.949a8 8 0 0 0 10.295 0l76.078-63.95c8.032-6.752 9.07-18.737 2.318-26.77c-6.752-8.032-18.737-9.07-26.769-2.318L96 78.18z" transform="translate(-11.636 -37.818)scale(1.45454)"/>
        </svg>
      );
    case "outlook":
      return (
        <svg aria-hidden viewBox="2 2 28 28" className="h-8 w-8">
          <path fill="#0072c6" d="M19.484 7.937v5.477l1.916 1.205a.5.5 0 0 0 .21 0l8.238-5.554a1.174 1.174 0 0 0-.959-1.128Z"/><path fill="#0072c6" d="m19.484 15.457l1.747 1.2a.52.52 0 0 0 .543 0c-.3.181 8.073-5.378 8.073-5.378v10.066a1.408 1.408 0 0 1-1.49 1.555h-8.874zm-9.044-2.525a1.61 1.61 0 0 0-1.42.838a4.13 4.13 0 0 0-.526 2.218A4.05 4.05 0 0 0 9.02 18.2a1.6 1.6 0 0 0 2.771.022a4 4 0 0 0 .515-2.2a4.37 4.37 0 0 0-.5-2.281a1.54 1.54 0 0 0-1.366-.809"/><path fill="#0072c6" d="M2.153 5.155v21.427L18.453 30V2Zm10.908 14.336a3.23 3.23 0 0 1-2.7 1.361a3.19 3.19 0 0 1-2.64-1.318A5.46 5.46 0 0 1 6.706 16.1a5.87 5.87 0 0 1 1.036-3.616a3.27 3.27 0 0 1 2.744-1.384a3.12 3.12 0 0 1 2.61 1.321a5.64 5.64 0 0 1 1 3.484a5.76 5.76 0 0 1-1.035 3.586"/>
        </svg>
      );
    case "icloud":
      return (
        <svg aria-hidden viewBox="0 0 24 24" className="h-8 w-8">
          <defs>
            <linearGradient id="icloudFill" x1="0" x2="0" y1="0" y2="1">
              <stop offset="0" stopColor="#3FA9F5" />
              <stop offset="1" stopColor="#1E6FE0" />
            </linearGradient>
          </defs>
          <path fill="url(#icloudFill)" d="M13.762 4.29a6.51 6.51 0 0 0-5.669 3.332 3.571 3.571 0 0 0-1.558-.36 3.571 3.571 0 0 0-3.516 3A4.918 4.918 0 0 0 0 14.796a4.918 4.918 0 0 0 4.92 4.914 4.93 4.93 0 0 0 .617-.045h14.42c2.305-.272 4.041-2.258 4.043-4.589v-.009a4.594 4.594 0 0 0-3.727-4.508 6.51 6.51 0 0 0-6.511-6.27z" />
        </svg>
      );
    case "yahoo":
      return (
        <span aria-hidden className="flex h-8 w-8 items-center justify-center rounded-[9px] bg-[#6001D2] text-[15px] font-extrabold italic tracking-[-0.04em] text-white">
          Y!
        </span>
      );
    case "fastmail":
      return (
        <span aria-hidden className="flex h-8 w-8 items-center justify-center rounded-[9px] bg-[#0067B9]">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth="2.2" strokeLinejoin="round"><path d="M3 6h18v12H3zM3 7l9 6 9-6" /></svg>
        </span>
      );
    default:
      return (
        <span aria-hidden className="flex h-8 w-8 items-center justify-center rounded-[9px] bg-[#E3E7E7] text-[#4A5560]">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M4 5h16v6H4zM4 13h16v6H4zM8 8h.01M8 16h.01" /></svg>
        </span>
      );
  }
}

const PROVIDERS: [string, string][] = [
  ["gmail", "Gmail"],
  ["icloud", "iCloud Mail"],
  ["outlook", "Outlook"],
  ["yahoo", "Yahoo Mail"],
  ["fastmail", "Fastmail"],
  ["imap", "Any IMAP"],
];

const TRUST: [string, string, string][] = [
  ["Free to start", "No card needed", "M20 12v9H4v-9M2 7h20v5H2zM12 21V7M12 7H7.5a2.5 2.5 0 1 1 0-5C11 2 12 7 12 7zM12 7h4.5a2.5 2.5 0 1 0 0-5C13 2 12 7 12 7z"],
  ["Private by design", "Mail kept on your device, not ours", "M5 11h14v10H5zM8 11V7a4 4 0 0 1 8 0v4"],
  ["iPhone + Mac", "One plan, every device", "M2 6h14v10H2zM5 20h8M9 16v4M18 8h4v12h-4z"],
];

/** One calm band under the hero: three promises, then the email services it works with. */
function TrustAndProviders() {
  return (
    <section className="mx-auto max-w-[1280px] px-5 pt-28 sm:px-6 sm:pt-56">
      <div className={`flex flex-col overflow-hidden rounded-[20px] ${GLASS}`}>
        <ul className="grid grid-cols-3 divide-x divide-[#111617]/[0.07]">
          {TRUST.map(([t, sub, d]) => (
            <li key={t} className="flex flex-col items-center gap-2 px-2 py-5 text-center sm:flex-row sm:justify-center sm:gap-3 sm:px-6 sm:py-6 sm:text-left">
              <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-[#2E6B6A]/10 text-[#2E6B6A]">
                <svg aria-hidden width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d={d} /></svg>
              </span>
              <span className="flex flex-col gap-0.5">
                <span className="text-[13px] font-medium leading-tight sm:text-[15px]">{t}</span>
                <span className="text-[12px] leading-snug text-[#4A5557] sm:text-[13.5px]">{sub}</span>
              </span>
            </li>
          ))}
        </ul>
        <div className="flex flex-col gap-5 border-t border-[#111617]/[0.07] bg-white/40 px-4 py-6 sm:px-8 sm:py-8 lg:flex-row lg:items-center lg:gap-10">
          <p className="text-center text-[17px] font-medium leading-snug tracking-[-0.01em] lg:w-[220px] lg:shrink-0 lg:text-left lg:text-[19px]">
            Works with the email you already have
          </p>
          <ul className="grid flex-1 grid-cols-3 gap-2.5 sm:gap-3 lg:grid-cols-6">
            {PROVIDERS.map(([id, name]) => (
              <li key={id} className="flex h-[92px] flex-col items-center justify-center gap-2.5 rounded-[14px] border border-[#111617]/[0.06] bg-white shadow-[0_4px_14px_rgba(16,40,40,0.05)]">
                <span className="flex h-8 items-center"><ProviderLogo id={id} /></span>
                <span className="text-[12.5px] font-medium text-[#3C4749] sm:text-[13.5px]">{name}</span>
              </li>
            ))}
          </ul>
        </div>
      </div>
    </section>
  );
}

function Index() {
  useCentredSectionLinks();
  return (
    <div className={`min-h-screen font-sans text-[#111617] ${PAGE_BG}`}>
      <SiteHeader />
      <main>
        <Hero />
        <TrustAndProviders />
        <section className="mx-auto max-w-[900px] px-6 py-20 text-center sm:py-[120px]">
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
