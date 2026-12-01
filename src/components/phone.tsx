import type { ReactNode } from "react";

/* Pieces of the real iPhone app, drawn at the app's sizes, shared by the home page and the
   thank-you page. */

export const TEAL = "#2E6B6A";

/**
 * A close-up of one part of the iPhone app: the phone's sides show, but its top and bottom
 * fade away so the eye goes to the one feature. The content inside is drawn at the app's real
 * sizes (390pt wide) and scaled down, so it matches what people actually see.
 */
export function PhoneSlice({ label, height = 380, width = 360, children }: { label: string; height?: number; width?: number; children: ReactNode }) {
  const W = width; // shown width; the screen inside is 390pt wide, scaled to fit
  const inner = W - 20;
  const scale = inner / 390;
  return (
    <div
      role="img"
      aria-label={label}
      className="relative shrink-0 rounded-[34px] border border-[#E4E6E6] bg-white px-2.5 shadow-[0_30px_80px_-28px_rgba(10,40,90,0.30)] [mask-image:linear-gradient(to_bottom,transparent,#000_14%,#000_84%,transparent)]"
      style={{ width: W, height }}
    >
      <div className="h-full overflow-hidden bg-[linear-gradient(200deg,#F8F9F9,#E9EDEC)] font-sans text-[#111617]">
        <div style={{ width: 390, transform: `scale(${scale})`, transformOrigin: "top left" }}>{children}</div>
      </div>
    </div>
  );
}

export const INK2 = "#4A5557";
export const INK3 = "#5B6669";

/** The app's envelope marks: closed = unopened (ink), open = read (grey). */
export function Envelope({ open }: { open?: boolean | undefined }) {
  return (
    <svg aria-hidden width="16" height="14" viewBox="0 0 24 20" fill={open ? "none" : "#111617"} stroke={open ? INK3 : "#111617"} strokeWidth="1.8" strokeLinejoin="round">
      {open ? (
        <>
          <path d="M3 9l9-6 9 6v9H3z" />
          <path d="M3 9l9 6 9-6" />
        </>
      ) : (
        <>
          <rect x="2.5" y="3" width="19" height="14" rx="2" />
          <path d="M3 4.5l9 6.5 9-6.5" stroke="#fff" />
        </>
      )}
    </svg>
  );
}

/** The app's compact row: envelope · time · sender · subject, 34pt tall. */
/** The app's row labels: a short word at the end of a row, in a calm colour. */
const LABELS = {
  Sign: ["#EEF1F0", "#2A3335"],
  "Bill due": ["#FBF0DA", "#744B08"],
  Package: ["#E5EDEF", "#2C4A52"],
  Paid: ["#E1EFE3", "#2E5A34"],
} as const;

export function AppRow({ time, from, subject, read, label }: { time: string; from: string; subject: string; read?: boolean; label?: keyof typeof LABELS }) {
  return (
    <div className="flex h-[38px] items-center gap-2 px-4">
      <span className="flex w-4 justify-center">
        <Envelope open={read} />
      </span>
      <span className="w-[54px] shrink-0 text-[11.5px] tabular-nums" style={{ color: INK2 }}>
        {time}
      </span>
      <span className={`w-[90px] shrink-0 truncate text-[13.5px] ${read ? "text-[#2A3335]" : "font-bold"}`}>{from}</span>
      <span className={`min-w-0 flex-1 truncate text-[13.5px] ${read ? "text-[#2A3335]" : "font-semibold"}`}>{subject}</span>
      {label && (
        <span className="shrink-0 rounded-[6px] px-[7px] py-[2px] text-[11px] font-semibold" style={{ background: LABELS[label][0], color: LABELS[label][1] }}>
          {label}
        </span>
      )}
    </div>
  );
}

/** The app's centred day band, edge to edge. */
export function AppBand({ children }: { children: ReactNode }) {
  return (
    <div className={`flex h-6 items-center justify-center border-b border-[#111617]/[0.13] bg-[#111617]/[0.05] text-[12px] ${children === "Today" ? "font-bold" : "font-semibold"}`}>
      {children}
    </div>
  );
}

