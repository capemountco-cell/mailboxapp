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

export function SiteHeader() {
  return (
    <header className="mx-auto flex max-w-5xl items-center justify-between px-5 py-5 sm:px-8">
      <Link to="/" className="flex min-h-12 items-center gap-3">
        <img src="/app-icon.png" alt="" className="h-10 w-10 rounded-[11px] shadow-md" />
        <span className="text-lg font-bold tracking-tight">Mailbox</span>
      </Link>
      <nav className="flex items-center gap-1 text-sm font-medium">
        <Link
          to="/privacy"
          className="inline-flex min-h-12 items-center rounded-full px-4 text-muted-foreground hover:text-foreground"
        >
          Privacy
        </Link>
      </nav>
    </header>
  );
}

export function SiteFooter() {
  return (
    <footer className="mx-auto max-w-5xl px-5 pb-10 pt-16 text-sm text-muted-foreground sm:px-8">
      <div className="flex flex-col gap-3 border-t border-border pt-6 sm:flex-row sm:items-center sm:justify-between">
        <p>© 2026 Mailbox. No ads. No selling your data.</p>
        <div className="flex gap-1">
          <Link to="/" className="inline-flex min-h-11 items-center px-2 hover:text-foreground">
            Home
          </Link>
          <Link
            to="/privacy"
            className="inline-flex min-h-11 items-center px-2 hover:text-foreground"
          >
            Privacy
          </Link>
        </div>
      </div>
    </footer>
  );
}
