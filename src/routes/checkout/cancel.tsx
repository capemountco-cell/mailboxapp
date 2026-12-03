import { createFileRoute, redirect } from "@tanstack/react-router";

import { SiteFooter, SiteHeader } from "@/components/site";

// Mailbox is free now, so there's no checkout. Old links land on the downloads page.
export const Route = createFileRoute("/checkout/cancel")({
  beforeLoad: () => {
    throw redirect({ to: "/get" });
  },
  head: () => ({
    meta: [{ title: "Download Mailbox" }, { name: "robots", content: "noindex" }],
  }),
  component: Cancel,
});

function Cancel() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <SiteHeader tone="light" />
      <main className="mx-auto max-w-xl px-5 pt-16 pb-24 text-center sm:px-8">
        <h1 className="text-4xl font-bold tracking-[-0.03em] sm:text-5xl">Mailbox is free</h1>
        <p className="mt-5 text-lg text-muted-foreground">Every feature, on iPhone and Mac.</p>
        <a
          href="/get"
          className="mt-8 inline-flex h-11 items-center rounded-[10px] bg-[#111617] px-5 text-[14.5px] font-medium text-white hover:bg-[#263032]"
        >
          Download
        </a>
      </main>
      <SiteFooter />
    </div>
  );
}
