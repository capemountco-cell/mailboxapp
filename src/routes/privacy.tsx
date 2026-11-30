import { createFileRoute } from "@tanstack/react-router";

import { Eyebrow, PAGE_BG, SiteFooter, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/privacy")({
  head: () => ({
    meta: [
      { title: "Privacy — Mailbox" },
      { name: "description", content: "What Mailbox does with your email, in plain English." },
      { property: "og:title", content: "Privacy — Mailbox" },
      {
        property: "og:description",
        content: "What Mailbox does with your email, in plain English.",
      },
    ],
  }),
  component: Privacy,
});

const items: [string, string][] = [
  [
    "Your password",
    "Mailbox signs in with an app password you create. It's stored in your device's secure Keychain and only sent to your email provider (like Google or Apple).",
  ],
  [
    "Your email",
    "The apps connect straight from your device to your email provider. Messages are kept on your device so the app is fast — never on our servers.",
  ],
  [
    "Filtering",
    "The filter that decides between Inbox, Noise and Spam runs on your device and learns from your choices on your device. With “Tidy my inbox everywhere” on, Mailbox moves Noise and Spam into folders in your own email account so other apps stay clean. Nothing is deleted.",
  ],
  [
    "Search",
    'Searching happens on your device. If smart features are on, the words you type are sent to Mailbox\'s server to understand what you mean (like "last month" or "from Jordan"); your emails never are. Older mail is searched by asking your email provider directly from your device.',
  ],
  [
    "Unsubscribing",
    "When you tap Unsubscribe, Mailbox uses the sender's own unsubscribe link or address, sent from your device. Some senders ask you to confirm on their website.",
  ],
  [
    "Smart sorting (optional)",
    "Smart sorting is off until you turn it on in Settings. When it's on, the sender, subject and a short preview (up to about 600 characters) of new emails — plus the text of an email you open, for quick replies, and the words you type into search (never the emails themselves) — are sent securely to Mailbox's server to double-check spam, write one-line summaries and suggest replies. It's processed to give you an answer and isn't stored by Mailbox or used for advertising. You can turn it off again any time.",
  ],
  [
    "Tracking",
    "Emails open as plain text by default, so senders can't tell when you've read them. Images and original designs load only if you ask.",
  ],
  ["Notifications", "Only used to tell you a snoozed email is back, and only if you allow it."],
  ["No ads, no selling", "We don't sell or share your data, and there's no advertising."],
];

function Privacy() {
  return (
    <div className={`min-h-screen text-foreground ${PAGE_BG}`}>
      <SiteHeader tone="light" />
      <main className="mx-auto max-w-3xl px-5 pt-8 sm:px-8">
        <Eyebrow>Privacy, in plain English</Eyebrow>
        <h1 className="mt-4 text-4xl font-bold tracking-[-0.03em] sm:text-5xl">
          Your email stays yours.
        </h1>
        <div className="mt-10 space-y-4">
          {items.map(([title, body]) => (
            <section key={title} className="rounded-[22px] border border-border bg-card p-6">
              <h2 className="text-lg font-bold tracking-tight">{title}</h2>
              <p className="mt-2 leading-relaxed text-muted-foreground">{body}</p>
            </section>
          ))}
        </div>
      </main>
      <SiteFooter />
    </div>
  );
}
