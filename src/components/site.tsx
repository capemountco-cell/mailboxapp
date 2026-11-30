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
      <span
        aria-hidden
        className={`flex h-7 w-7 items-center justify-center rounded-lg ${light ? "bg-white/15" : "bg-[#111617]"}`}
      >
        <svg
          width="16"
          height="16"
          viewBox="0 0 24 24"
          fill="none"
          stroke="#fff"
          strokeWidth="2"
          strokeLinecap="round"
          strokeLinejoin="round"
        >
          <path d="M3 13l2.5-8h13L21 13v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" />
          <path d="M3 13h5l1.5 2.5h5L16 13h5" />
        </svg>
      </span>
      <span
        className={`text-[17px] font-semibold tracking-[-0.02em] ${light ? "text-white" : "text-[#111617]"}`}
      >
        Mailbox
      </span>
    </span>
  );
}

export function SiteHeader() {
  return (
    <div className="sticky top-0 z-30 mx-auto max-w-[1240px] px-4 pt-4 sm:px-6">
      <header
        className={`flex flex-wrap items-center justify-between gap-x-4 gap-y-2 rounded-lg border border-white/10 bg-[#111617]/95 py-2.5 pl-5 pr-2.5 text-white shadow-[0_8px_24px_rgba(0,0,0,0.18)] backdrop-blur`}
      >
        <Link to="/" className="flex min-h-10 items-center" aria-label="Mailbox home">
          <Logo light />
        </Link>
        <nav
          aria-label="Main"
          className="order-3 flex w-full gap-6 pb-1 text-[14.5px] text-white/75 sm:order-none sm:w-auto sm:pb-0 sm:gap-7"
        >
          <a href="/#features" className="hover:text-white">
            Features
          </a>
          <a href="/#privacy" className="hover:text-white">
            Privacy
          </a>
          <a href="/#pricing" className="hover:text-white">
            Pricing
          </a>
          <a href="/#faq" className="hover:text-white">
            FAQ
          </a>
        </nav>
        <a
          href="/#get"
          className="inline-flex h-10 items-center rounded-md bg-white px-[18px] text-sm font-medium text-[#111617] hover:bg-white/90"
        >
          Get Mailbox
        </a>
      </header>
    </div>
  );
}

export function SiteFooter() {
  return (
    <footer className="mx-auto flex max-w-[1240px] flex-col gap-3 border-t border-[#111617]/[0.08] px-5 pb-12 pt-7 text-[13.5px] text-[#6A7477] sm:flex-row sm:items-center sm:justify-between sm:px-6">
      <p>© 2026 Mailbox. No ads. No selling your data.</p>
      <nav aria-label="Footer" className="flex gap-6">
        <Link to="/" className="inline-flex min-h-11 items-center hover:text-[#111617]">
          Home
        </Link>
        <Link to="/privacy" className="inline-flex min-h-11 items-center hover:text-[#111617]">
          Privacy
        </Link>
        <a href="/#pricing" className="inline-flex min-h-11 items-center hover:text-[#111617]">
          Pricing
        </a>
      </nav>
    </footer>
  );
}
