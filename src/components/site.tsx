import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";

export const HOT = "linear-gradient(135deg, #FFB03A 0%, #FF4D6D 50%, #CE1E6E 100%)";
export const BLUE = "#1F6FE5";
export const NAVY = "#13233A";

export function Eyebrow({ children }: { children: ReactNode }) {
  return (
    <p className="text-xs font-semibold uppercase tracking-[0.22em] text-muted-foreground">
      {children}
    </p>
  );
}

export function Logo({ light = false }: { light?: boolean }) {
  return (
    <span className="flex items-center gap-2.5">
      <span
        aria-hidden
        className="flex h-[34px] w-[34px] items-center justify-center rounded-[10px] bg-gradient-to-br from-[#3D8BFF] to-[#1F5FD0]"
      >
        <svg
          width="19"
          height="19"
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
        className={`font-display text-2xl font-semibold tracking-[-0.02em] ${light ? "text-white" : "text-[#13233A]"}`}
      >
        mailbox
      </span>
    </span>
  );
}

export function SiteHeader() {
  return (
    <header className="mx-auto flex max-w-[1280px] flex-wrap items-center justify-between gap-4 px-5 py-5 font-display text-[#13233A] sm:px-6">
      <Link to="/" className="flex min-h-11 items-center" aria-label="Mailbox home">
        <Logo />
      </Link>
      <nav
        aria-label="Main"
        className="order-3 flex w-full flex-wrap gap-x-7 gap-y-2 text-[15px] lg:order-none lg:w-auto"
      >
        <a href="/#features" className="hover:text-[#1F6FE5]">
          Features
        </a>
        <a href="/#iphone" className="hover:text-[#1F6FE5]">
          iPhone
        </a>
        <a href="/#privacy" className="hover:text-[#1F6FE5]">
          Privacy
        </a>
        <a href="/#pricing" className="hover:text-[#1F6FE5]">
          Pricing
        </a>
        <a href="/#faq" className="hover:text-[#1F6FE5]">
          FAQ
        </a>
      </nav>
      <div className="flex items-center gap-4">
        <a href="/#pricing" className="hidden text-[15px] hover:text-[#1F6FE5] sm:inline">
          See plans
        </a>
        <a
          href="/#get"
          className="inline-flex h-[46px] items-center rounded-xl bg-[#1F6FE5] px-5 text-[15px] font-medium text-white hover:bg-[#1A60C9]"
        >
          Get Mailbox
        </a>
      </div>
    </header>
  );
}

/** Light footer for inner pages (the home page has its own gradient footer). */
export function SiteFooter() {
  return (
    <footer className="mx-auto flex max-w-[1280px] flex-col gap-3 px-5 pb-14 pt-12 font-display text-sm text-[#5E6A7B] sm:flex-row sm:items-center sm:justify-between sm:px-6">
      <p>© 2026 Mailbox. No ads. No selling your data.</p>
      <nav aria-label="Footer" className="flex gap-6">
        <Link to="/" className="inline-flex min-h-11 items-center hover:text-[#13233A]">
          Home
        </Link>
        <Link to="/privacy" className="inline-flex min-h-11 items-center hover:text-[#13233A]">
          Privacy
        </Link>
        <a href="/#pricing" className="inline-flex min-h-11 items-center hover:text-[#13233A]">
          Pricing
        </a>
      </nav>
    </footer>
  );
}
