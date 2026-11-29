import { createFileRoute, Link } from "@tanstack/react-router";
import { Clock, Laptop, ShieldCheck, Smartphone, Sparkles, Star } from "lucide-react";

import { Eyebrow, HOT, SiteFooter, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Mailbox — email that sorts itself" },
      {
        name: "description",
        content:
          "Mailbox for iPhone and Mac: real spam filtering, important mail first, snooze with a swipe, and a beautiful menu bar.",
      },
      { property: "og:title", content: "Mailbox — email that sorts itself" },
      {
        property: "og:description",
        content: "Spam stays out. Important mail floats up. Anything can wait until later.",
      },
    ],
  }),
  component: Index,
});

const features = [
  {
    icon: ShieldCheck,
    color: "#C48A58",
    title: "Only what matters gets in",
    body: "Newsletters, promotions and daily blasts wait in Noise — with one-tap unsubscribe. Bank, security and account alerts always get through. Scams go to Spam, with the reason in plain English.",
  },
  {
    icon: Star,
    color: "#E5533D",
    title: "A screener for strangers",
    body: "The first email from someone new waits for a yes or no. Your rules for a sender always win — past and future mail.",
  },
  {
    icon: Clock,
    color: "#F2B230",
    title: "Snooze with a swipe",
    body: "Swipe left and pick a time. It comes back when you're ready — with a gentle nudge if you want one.",
  },
  {
    icon: Sparkles,
    color: "#2B8BE0",
    title: "One-line summaries",
    body: "Optional summaries and quick replies, so a busy inbox reads in seconds. Easy to switch off.",
  },
];

function Index() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <div
        aria-hidden
        className="pointer-events-none fixed -right-40 -top-40 h-[520px] w-[520px] rounded-full opacity-25 blur-[120px]"
        style={{ background: HOT }}
      />
      <SiteHeader />
      <main className="relative mx-auto max-w-5xl px-5 sm:px-8">
        <section className="pb-16 pt-10 sm:pt-20">
          <Eyebrow>Private · Spam-free · Calm</Eyebrow>
          <h1 className="mt-5 text-5xl font-bold leading-[1.02] tracking-[-0.035em] sm:text-7xl">
            Email that
            <br />
            sorts itself.
            <br />
            <span className="text-muted-foreground/70">Finally.</span>
          </h1>
          <p className="mt-6 max-w-xl text-lg leading-relaxed text-muted-foreground">
            Mailbox for iPhone and Mac keeps junk out, brings important mail to the top, and lets
            anything wait until later with one swipe. Works with Gmail, iCloud, Yahoo, Fastmail and
            more.
          </p>
          <div className="mt-9 flex flex-col gap-3 sm:flex-row">
            <a
              href="#get"
              className="inline-flex min-h-14 items-center justify-center rounded-full bg-primary px-8 text-base font-semibold text-primary-foreground shadow-lg transition active:scale-[0.98]"
            >
              Get Mailbox
            </a>
            <Link
              to="/privacy"
              className="inline-flex min-h-14 items-center justify-center rounded-full border border-border bg-card px-8 text-base font-semibold transition hover:bg-secondary active:scale-[0.98]"
            >
              How we handle privacy
            </Link>
          </div>
        </section>

        <section className="grid gap-4 sm:grid-cols-2">
          {features.map(({ icon: Icon, color, title, body }) => (
            <div key={title} className="rounded-[24px] border border-border bg-card p-7">
              <div
                className="flex h-12 w-12 items-center justify-center rounded-full"
                style={{ background: `${color}1f`, color }}
              >
                <Icon className="h-5 w-5" strokeWidth={2.4} />
              </div>
              <h2 className="mt-5 text-xl font-bold tracking-tight">{title}</h2>
              <p className="mt-2 leading-relaxed text-muted-foreground">{body}</p>
            </div>
          ))}
        </section>

        <section className="mt-20">
          <Eyebrow>Swipe like it's 2013 — in a good way</Eyebrow>
          <div className="mt-6 grid gap-3 sm:grid-cols-4">
            {[
              ["Swipe right", "Archive", "#3DB862"],
              ["Long swipe right", "Trash", "#E5533D"],
              ["Swipe left", "Later", "#F2B230"],
              ["Long swipe left", "Spam", "#C48A58"],
            ].map(([gesture, action, color]) => (
              <div
                key={action}
                className="flex min-h-28 flex-col justify-end rounded-[22px] p-5 text-white"
                style={{ background: color }}
              >
                <span className="text-sm font-medium opacity-90">{gesture}</span>
                <span className="text-2xl font-bold tracking-tight">{action}</span>
              </div>
            ))}
          </div>
        </section>

        <section id="get" className="mt-20 grid gap-4 sm:grid-cols-2">
          <div className="rounded-[28px] border border-border bg-card p-8">
            <Smartphone className="h-7 w-7" />
            <h2 className="mt-4 text-2xl font-bold tracking-tight">iPhone & iPad</h2>
            <p className="mt-2 leading-relaxed text-muted-foreground">
              Big, easy tap targets and swipe actions. Requires iOS 17 or later.
            </p>
          </div>
          <div className="rounded-[28px] border border-border bg-card p-8">
            <Laptop className="h-7 w-7" />
            <h2 className="mt-4 text-2xl font-bold tracking-tight">Mac</h2>
            <p className="mt-2 leading-relaxed text-muted-foreground">
              A full mail window plus a menu bar panel that shows what's important, what's snoozed
              and how much spam was blocked today. Requires macOS 14 or later.
            </p>
          </div>
        </section>
      </main>
      <SiteFooter />
    </div>
  );
}
