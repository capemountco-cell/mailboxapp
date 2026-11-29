import { createFileRoute } from "@tanstack/react-router";

import { SiteFooter, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/checkout/done")({
  head: () => ({
    meta: [{ title: "You're on Premium — Mailbox" }, { name: "robots", content: "noindex" }],
  }),
  component: Done,
});

function Done() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <SiteHeader />
      <main className="mx-auto max-w-xl px-5 pt-16 pb-24 text-center sm:px-8">
        <h1 className="text-4xl font-bold tracking-[-0.03em] sm:text-5xl">Thank you!</h1>
        <p className="mt-5 text-lg text-muted-foreground">
          You're on Mailbox Premium. Go back to the Mailbox app — it unlocks by itself in a few
          seconds.
        </p>
        <p className="mt-3 text-sm text-muted-foreground">
          On another iPhone or Mac, open Plans and tap “Restore purchase”.
        </p>
      </main>
      <SiteFooter />
    </div>
  );
}
