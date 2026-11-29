import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";

export const HOT = "linear-gradient(135deg, #FFB03A 0%, #FF4D6D 50%, #CE1E6E 100%)";

export function Eyebrow({ children }: { children: ReactNode }) {
  return (
    <p className="text-xs font-semibold uppercase tracking-[0.22em] text-muted-foreground">
      {children}
    </p>
  );
}

function Mark() {
  return (
    <span
      aria-hidden
      className="flex h-8 w-8 items-center justify-center rounded-[9px] bg-[#17171A] text-white"
    >
      <svg
        width="18"
        height="18"
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
      >
        <path d="M3 13l2.5-8h13L21 13v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" />
        <path d="M3 13h5l1.5 2.5h5L16 13h5" />
      </svg>
    </span>
  );
}

export function SiteHeader() {
  return (
    <header className="mx-auto flex max-w-[1360px] flex-wrap items-center justify-between gap-4 px-5 py-4 sm:px-6">
      <Link to="/" className="flex min-h-11 items-center gap-2.5">
        <Mark />
        <span className="font-display text-xl font-semibold tracking-tight">Mailbox</span>
      </Link>
      <nav
        aria-label="Main"
        className="order-3 flex w-full gap-6 text-[15px] text-[#4A4950] sm:order-none sm:w-auto sm:gap-7"
      >
        <a href="/#features" className="hover:text-foreground">
          Features
        </a>
        <a href="/#how" className="hover:text-foreground">
          How it works
        </a>
        <a href="/#pricing" className="hover:text-foreground">
          Pricing
        </a>
        <Link to="/privacy" className="hover:text-foreground">
          Privacy
        </Link>
      </nav>
      <div className="flex gap-2.5">
        <a
          href="/#pricing"
          className="hidden h-11 items-center rounded-full border border-[#E6E2DB] px-5 text-[15px] font-medium sm:inline-flex"
        >
          See plans
        </a>
        <a
          href="/#get"
          className="inline-flex h-11 items-center rounded-full bg-[#17171A] px-5 text-[15px] font-medium text-white"
        >
          Get Mailbox
        </a>
      </div>
    </header>
  );
}

export function SiteFooter() {
  return (
    <footer className="mx-auto flex max-w-[1360px] flex-col gap-3 px-5 pb-14 pt-12 text-sm text-[#6B6A70] sm:flex-row sm:items-center sm:justify-between sm:px-6">
      <p>© 2026 Mailbox. No ads. No selling your data.</p>
      <nav aria-label="Footer" className="flex gap-6">
        <Link to="/privacy" className="inline-flex min-h-11 items-center hover:text-foreground">
          Privacy
        </Link>
        <a href="/#pricing" className="inline-flex min-h-11 items-center hover:text-foreground">
          Pricing
        </a>
      </nav>
    </footer>
  );
}
