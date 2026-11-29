import { createFileRoute } from "@tanstack/react-router";

import { SiteFooter, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/checkout/cancel")({
  head: () => ({
    meta: [{ title: "Checkout cancelled — Mailbox" }, { name: "robots", content: "noindex" }],
  }),
  component: Cancel,
});

function Cancel() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <SiteHeader />
      <main className="mx-auto max-w-xl px-5 pt-16 pb-24 text-center sm:px-8">
        <h1 className="text-4xl font-bold tracking-[-0.03em] sm:text-5xl">No charge made</h1>
        <p className="mt-5 text-lg text-muted-foreground">
          Checkout was cancelled. You can go back to the Mailbox app and keep using the Free plan.
        </p>
      </main>
      <SiteFooter />
    </div>
  );
}
