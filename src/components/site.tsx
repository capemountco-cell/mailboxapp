import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";

export const HOT = "linear-gradient(135deg, #FFB03A 0%, #FF4D6D 50%, #CE1E6E 100%)";

/** Warm cream page that sits well next to the app's silver-white screens. */
export const PAGE_BG = "bg-[#F7F5F1]";

/** The near-black band behind the hero and the closing section, with a faint silver light. */
export const NIGHT =
  "bg-[radial-gradient(900px_420px_at_85%_0%,rgba(167,175,181,0.22)_0%,rgba(167,175,181,0)_65%),linear-gradient(180deg,#0E1011_0%,#121516_100%)]";

/** A plain white card with a warm hairline edge. */
export const GLASS = "border border-[#E7E3DC] bg-white shadow-[0_1px_2px_rgba(20,18,14,0.04)]";

export function Eyebrow({ children }: { children: ReactNode }) {
  return <p className="text-[12.5px] font-semibold uppercase tracking-[0.08em] text-[#2E6B6A]">{children}</p>;
}

export function Logo({ light = false }: { light?: boolean }) {
  return (
    <span className="flex items-center gap-2.5">
      {/* The app icon: grey gradient with the black envelope running off the right edge. */}
      <img
        src="/logo-mark.png"
        alt=""
        aria-hidden
        width={28}
        height={28}
        className="h-7 w-7 rounded-[7px] ring-1 ring-black/10"
      />
      {/* The Mailbox wordmark (black SVG; inverted to white on dark backgrounds). */}
      <img
        src="/wordmark.svg"
        alt="Mailbox"
        width={80}
        height={18}
        className={`h-[16px] w-auto ${light ? "invert" : ""}`}
      />
    </span>
  );
}

export function SiteHeader({ tone = "dark" }: { tone?: "dark" | "light" }) {
  const onDark = tone === "dark";
  const link = onDark ? "text-white/75 hover:text-white" : "text-[#4A5557] hover:text-[#111617]";
  return (
    <div className="relative z-30 mx-auto max-w-[1240px] px-4 pt-4 sm:px-6">
      <header className="flex items-center justify-between gap-4 py-2.5">
        <Link to="/" className="flex min-h-10 items-center" aria-label="Mailbox home">
          <Logo light={onDark} />
        </Link>
        <nav
          aria-label="Main"
          className="hidden gap-7 text-[14.5px] sm:flex"
        >
          <a href="/#features" className={link}>
            Features
          </a>
          <a href="/#privacy" className={link}>
            Privacy
          </a>
          <a href="/#download" className={link}>
            Download
          </a>
          <a href="/#faq" className={link}>
            FAQ
          </a>
        </nav>
        <a
          href="/#download"
          className={`inline-flex h-10 items-center rounded-md px-4 text-sm font-medium sm:px-[18px] ${onDark ? "bg-white text-[#111617] hover:bg-white/90" : "bg-[#111617] text-white hover:bg-[#263032]"}`}
        >
          Get Mailbox
        </a>
      </header>
    </div>
  );
}

/** The Simple Analytics badge (required on the free plan, in the footer of every page).
 *  Colours match the footer it sits in; the link must stay exactly as is. */
export function AnalyticsBadge({ onDark = false }: { onDark?: boolean }) {
  const colours = onDark
    ? "background=transparent&text=c9d2d1&logo=c9d2d1&border=4a5557&border-width=1&radius=6"
    : "background=transparent&text=6A7477&logo=6A7477&border=d5dcdc&border-width=1&radius=6";
  return (
    <a
      href="https://www.simpleanalytics.com?utm_source=mailbox.omniiii.com&utm_content=badge"
      referrerPolicy="origin"
      target="_blank"
      className="inline-flex shrink-0"
    >
      <img
        src={`https://simpleanalyticsbadges.com/mailbox.omniiii.com?${colours}&counter=false`}
        width="168"
        height="40"
        alt="Simple Analytics"
        loading="lazy"
        referrerPolicy="no-referrer"
        crossOrigin="anonymous"
      />
    </a>
  );
}

export function SiteFooter() {
  return (
    <footer className="mx-auto flex max-w-[1240px] flex-col gap-3 border-t border-[#111617]/[0.08] px-5 pb-12 pt-7 text-[13.5px] text-[#6A7477] sm:flex-row sm:items-center sm:justify-between sm:px-6">
      <p>© 2026 Mailbox. No ads. No selling your data.</p>
      <AnalyticsBadge />
      <nav aria-label="Footer" className="flex gap-6">
        <Link to="/" className="inline-flex min-h-11 items-center hover:text-[#111617]">
          Home
        </Link>
        <Link to="/privacy" className="inline-flex min-h-11 items-center hover:text-[#111617]">
          Privacy
        </Link>
        <a href="/#download" className="inline-flex min-h-11 items-center hover:text-[#111617]">
          Download
        </a>
      </nav>
    </footer>
  );
}
