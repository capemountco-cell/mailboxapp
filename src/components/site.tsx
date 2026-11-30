import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";

export const HOT = "linear-gradient(135deg, #FFB03A 0%, #FF4D6D 50%, #CE1E6E 100%)";

/** Calm off-white page. Colour lives in one place (the hero sky) and in small accents. */
export const PAGE_BG = "bg-[#F6F6F5]";

/** The vivid sky band behind the hero: deep blue fading to pale, with soft cloud light. */
export const SKY =
  "bg-[radial-gradient(900px_280px_at_78%_30%,rgba(255,255,255,0.5)_0%,rgba(255,255,255,0)_62%),radial-gradient(700px_240px_at_12%_80%,rgba(255,255,255,0.38)_0%,rgba(255,255,255,0)_60%),linear-gradient(180deg,#1D5CCB_0%,#3A85E4_42%,#86BEEE_78%,#D7EAF7_100%)]";

/** A plain white card with a hairline edge. */
export const GLASS =
  "border border-[#E4E6E6] bg-white shadow-[0_1px_2px_rgba(16,24,24,0.04)]";

export function Eyebrow({ children }: { children: ReactNode }) {
  return <p className="text-[12.5px] font-semibold uppercase tracking-[0.08em] text-[#1D5CCB]">{children}</p>;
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
        className={`flex flex-wrap items-center justify-between gap-x-4 gap-y-2 rounded-lg py-2.5 pl-5 pr-2.5 ${GLASS} shadow-[0_8px_24px_rgba(10,40,90,0.10)]`}
      >
        <Link to="/" className="flex min-h-10 items-center" aria-label="Mailbox home">
          <Logo />
        </Link>
        <nav
          aria-label="Main"
          className="order-3 flex w-full gap-6 pb-1 text-[14.5px] text-[#4A5557] sm:order-none sm:w-auto sm:pb-0 sm:gap-7"
        >
          <a href="/#features" className="hover:text-[#111617]">
            Features
          </a>
          <a href="/#privacy" className="hover:text-[#111617]">
            Privacy
          </a>
          <a href="/#pricing" className="hover:text-[#111617]">
            Pricing
          </a>
          <a href="/#faq" className="hover:text-[#111617]">
            FAQ
          </a>
        </nav>
        <a
          href="/#get"
          className="inline-flex h-10 items-center rounded-md bg-[#111617] px-[18px] text-sm font-medium text-white hover:bg-[#263032]"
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
