import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useRef, useState, type ReactNode } from "react";

import { AppBand, AppRow, PhoneSlice } from "@/components/phone";
import { GLASS, NIGHT, PAGE_BG, SiteFooter, SiteHeader } from "@/components/site";

export const Route = createFileRoute("/checkout/done")({
  head: () => ({
    meta: [{ title: "You're on Premium — Mailbox" }, { name: "robots", content: "noindex" }],
  }),
  component: Done,
});

/** The six background themes — the confetti and the swatches use their colours. */
const THEME_COLOURS = ["#A7AFB5", "#86B386", "#6FB3BA", "#8C9DB0", "#E0A85C", "#D58A82"];
const CONFETTI = [...THEME_COLOURS, "#FFFFFF", "#2E6B6A", "#F1DDBD"];

const UNLOCKED = [
  "The iPhone app download (.ipa), any time",
  "Unlimited email accounts",
  "Unlimited summaries",
  "Describe-it search and the file finder",
  "Quick replies and Send later",
  "All six background themes",
];

/** A short burst of confetti over the page, in the app's theme colours. Skipped for reduced motion. */
function Confetti({ burst }: { burst: number }) {
  const ref = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = ref.current;
    if (!canvas) return;
    if (window.matchMedia?.("(prefers-reduced-motion: reduce)").matches) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const resize = () => {
      canvas.width = canvas.clientWidth * dpr;
      canvas.height = canvas.clientHeight * dpr;
    };
    resize();
    window.addEventListener("resize", resize);

    const w = () => canvas.clientWidth;
    const count = Math.min(220, Math.round(w() / 5));
    const pieces = Array.from({ length: count }, (_, i) => {
      const fromLeft = i % 2 === 0;
      return {
        x: fromLeft ? -10 : w() + 10,
        y: canvas.clientHeight * (0.55 + Math.random() * 0.25),
        vx: (fromLeft ? 1 : -1) * (4 + Math.random() * 7),
        vy: -(9 + Math.random() * 9),
        size: 5 + Math.random() * 6,
        rot: Math.random() * Math.PI,
        vr: (Math.random() - 0.5) * 0.3,
        colour: CONFETTI[i % CONFETTI.length],
        round: Math.random() < 0.3,
      };
    });

    let frame = 0;
    let raf = 0;
    const tick = () => {
      frame += 1;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, canvas.clientWidth, canvas.clientHeight);
      const fade = frame > 150 ? Math.max(0, 1 - (frame - 150) / 60) : 1;
      for (const p of pieces) {
        p.vy += 0.28;
        p.vx *= 0.985;
        p.x += p.vx;
        p.y += p.vy;
        p.rot += p.vr;
        ctx.save();
        ctx.globalAlpha = fade;
        ctx.translate(p.x, p.y);
        ctx.rotate(p.rot);
        ctx.fillStyle = p.colour ?? "#000";
        if (p.round) {
          ctx.beginPath();
          ctx.arc(0, 0, p.size / 2.4, 0, Math.PI * 2);
          ctx.fill();
        } else {
          ctx.fillRect(-p.size / 2, -p.size / 4, p.size, p.size / 2);
        }
        ctx.restore();
      }
      if (fade > 0) raf = requestAnimationFrame(tick);
      else ctx.clearRect(0, 0, canvas.clientWidth, canvas.clientHeight);
    };
    raf = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener("resize", resize);
    };
  }, [burst]);

  return <canvas ref={ref} aria-hidden className="pointer-events-none absolute inset-0 h-full w-full" />;
}

function Done() {
  const [burst, setBurst] = useState(0);
  // The buyer's personal download page, found from the checkout session Stripe sends back.
  const [downloads, setDownloads] = useState<string | null>(null);
  const [key, setKey] = useState("");
  const [checking, setChecking] = useState(true);
  useEffect(() => {
    const session = new URLSearchParams(window.location.search).get("session_id") ?? "";
    if (!session) {
      setChecking(false);
      return;
    }
    let tries = 0;
    let stop = false;
    const look = () => {
      fetch(`/api/access?session=${encodeURIComponent(session)}`)
        .then((r) => r.json())
        .then((d: { ok?: boolean; key?: string; pending?: boolean }) => {
          if (stop) return;
          if (d.ok && d.key) {
            setDownloads(`/get?k=${encodeURIComponent(d.key)}`);
            setKey(d.key);
            setChecking(false);
          } else if (d.pending && tries++ < 10) {
            setTimeout(look, 3000);
          } else {
            setChecking(false);
          }
        })
        .catch(() => !stop && setChecking(false));
    };
    look();
    return () => {
      stop = true;
    };
  }, []);

  return (
    <div className={`min-h-screen font-sans text-[#111617] ${PAGE_BG}`}>
      <section className={`relative -mb-px overflow-hidden ${NIGHT}`}>
        <style>{`@keyframes pop{0%{transform:scale(.6);opacity:0}100%{transform:scale(1);opacity:1}}`}</style>
        <Confetti burst={burst} />
        <SiteHeader />
        <div className="relative mx-auto flex max-w-[720px] flex-col items-center px-5 pb-28 pt-12 text-center text-white sm:pb-36 sm:pt-20">
          <div className="relative">
            <span
              aria-hidden
              className="absolute inset-0 -z-10 scale-150 rounded-full bg-[radial-gradient(circle,rgba(167,175,181,0.45)_0%,rgba(167,175,181,0)_70%)] blur-xl"
            />
            <img
              src="/app-icon.png"
              alt="Mailbox"
              width={96}
              height={96}
              className="h-20 w-20 rounded-[22px] shadow-[0_18px_50px_rgba(0,0,0,0.45)] ring-1 ring-white/15 motion-safe:animate-[pop_700ms_cubic-bezier(0.2,0.9,0.3,1.3)_both] sm:h-24 sm:w-24"
            />
          </div>
          <span className="mt-8 inline-flex h-8 items-center rounded-full border border-white/20 px-3.5 text-[13px] font-medium text-white/85">
            You’re on Mailbox Premium
          </span>
          <h1 className="mt-5 font-display text-[clamp(44px,8vw,80px)] font-medium leading-[1.02] tracking-[-0.04em]">
            Thank you!
          </h1>
          <p className="mt-5 max-w-[520px] text-lg leading-relaxed text-white/75">
            Head back to the Mailbox app — Premium switches on by itself in a few seconds.
          </p>
          <div className="mt-8 grid w-full grid-cols-1 gap-2.5 sm:flex sm:w-auto sm:justify-center">
            <a
              href="/"
              className="inline-flex h-[52px] items-center justify-center rounded-md bg-white px-6 text-base font-medium text-[#111617] hover:bg-white/90"
            >
              Back to the Mailbox site
            </a>
            <button
              type="button"
              onClick={() => setBurst((b) => b + 1)}
              className="inline-flex h-[52px] items-center justify-center rounded-md border border-white/25 px-6 text-base font-medium text-white hover:bg-white/10"
            >
              Celebrate again
            </button>
          </div>
        </div>
      </section>

      <main className="mx-auto -mt-16 grid max-w-[960px] gap-5 px-5 pb-24 sm:-mt-20 sm:grid-cols-2 sm:px-6">
        <article className={`relative flex flex-col gap-4 rounded-[14px] p-6 sm:col-span-2 sm:flex-row sm:items-center sm:justify-between sm:p-8 ${GLASS}`}>
          <div>
            <h2 className="text-[20px] font-medium tracking-[-0.01em]">Your downloads: Mac and iPhone</h2>
            <p className="mt-1 max-w-[520px] text-[15px] leading-relaxed text-[#4A5557]">
              {downloads
                ? "Your personal page has the Mac app, the iPhone app and an easy install guide. Bookmark it to download again any time."
                : checking
                  ? "Getting your download page ready…"
                  : "Open this page from the link Stripe sent you back to after paying to see your downloads."}
            </p>
          </div>
          {downloads && (
            <a
              href={downloads}
              className="inline-flex h-12 shrink-0 items-center justify-center rounded-[10px] bg-[#111617] px-6 text-[15px] font-medium text-white hover:bg-[#263032]"
            >
              Open my downloads
            </a>
          )}
        </article>
        <IphoneCard downloadKey={key} checking={checking} />
        <article className={`relative rounded-[14px] p-6 sm:p-8 ${GLASS}`}>
          <h2 className="text-[20px] font-medium tracking-[-0.01em]">Now unlocked</h2>
          <ul className="mt-4 flex flex-col gap-3">
            {UNLOCKED.map((u) => (
              <li key={u} className="flex items-center gap-3 text-[15.5px] text-[#2A3335]">
                <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-[#4A5560] text-white">
                  <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
                    <path d="M5 12l5 5L19 7" />
                  </svg>
                </span>
                {u}
              </li>
            ))}
          </ul>
        </article>
        <article className={`relative flex flex-col rounded-[14px] p-6 sm:p-8 ${GLASS}`}>
          <h2 className="text-[20px] font-medium tracking-[-0.01em]">Make it yours</h2>
          <p className="mt-2 text-[15px] leading-relaxed text-[#4A5557]">
            Pick a background in Settings › Theme. Everything — buttons, the email you’re on, the
            menu bar panel — follows its colour.
          </p>
          <div className="mt-5 grid grid-cols-6 gap-2">
            {THEME_COLOURS.map((c) => (
              <span
                key={c}
                aria-hidden
                className="aspect-square rounded-[10px] border border-[#C9D2D1]"
                style={{ background: `linear-gradient(200deg, ${c}, #FBFBFB 85%)` }}
              />
            ))}
          </div>
          <div className="mt-auto pt-6">
            <h3 className="text-[15px] font-medium">On another iPhone or Mac?</h3>
            <p className="mt-1 text-[14.5px] leading-relaxed text-[#4A5557]">
              Open Plans and tap “Restore purchase”. One Premium covers every device you own.
            </p>
          </div>
        </article>
      </main>
      <SiteFooter />
    </div>
  );
}

/** The iPhone app comes with every purchase: a slice of the real app, and Sideload to put it on
 *  the phone. "Open in Sideload" hands Sideload the buyer's key so it fetches the newest app
 *  itself; no file to find. */
function IphoneCard({ downloadKey, checking }: { downloadKey: string; checking: boolean }) {
  const k = encodeURIComponent(downloadKey);
  return (
    <article className={`relative flex flex-col gap-8 overflow-hidden rounded-[14px] p-6 sm:col-span-2 sm:p-8 md:flex-row md:items-center md:gap-10 ${GLASS}`}>
      <div className="order-2 flex justify-center md:order-1">
        <PhoneSlice label="Mailbox on iPhone: the Inbox" height={300} width={300}>
          <div className="pt-[52px]">
            <AppBand>Today</AppBand>
            <AppRow time="9:41 AM" from="DocuSign" subject="Lease renewal, please sign" />
            <AppRow time="8:12 AM" from="Stripe" subject="Your payout is on the way" />
            <AppRow time="7:30 AM" from="Maya Chen" subject="Dinner Thursday?" />
            <AppBand>Yesterday</AppBand>
            <AppRow time="6:05 PM" from="Greenway" subject="Move-out checklist" read />
            <AppRow time="2:18 PM" from="Chase" subject="Your statement is ready" read />
            <AppRow time="9:02 AM" from="Ana López" subject="Trip photos" read />
          </div>
        </PhoneSlice>
      </div>
      <div className="order-1 flex min-w-0 flex-1 flex-col gap-5 md:order-2">
        <div>
          <span className="inline-flex h-7 items-center rounded-full border border-[#111617]/15 px-3 text-[12.5px] font-medium text-[#3C4749]">
            Included with your purchase
          </span>
          <h2 className="mt-3 font-display text-[clamp(26px,3vw,34px)] font-medium leading-[1.1] tracking-[-0.025em]">
            Mailbox for iPhone
          </h2>
          <p className="mt-2 max-w-[460px] text-[15px] leading-relaxed text-[#4A5557]">
            Sideload, our free Mac app, puts it on your phone in one click. It fetches the newest
            iPhone app for you, so there’s no file to find.
          </p>
        </div>
        <ol className="flex flex-col gap-4">
          <StepRow n={1} text="Get Sideload for your Mac">
            <a href="/sideload" className="inline-flex h-11 w-full items-center justify-center gap-2 rounded-[10px] border border-[#D5DCDC] bg-white px-4 text-[14.5px] font-medium hover:bg-[#F6F7F7] sm:w-auto">
              <img src="/sideload-icon.png" alt="" width={20} height={20} className="h-5 w-5 rounded-[5px]" />
              Download Sideload
            </a>
          </StepRow>
          <StepRow n={2} text="Open it with your iPhone app ready to install">
            {downloadKey ? (
              <a href={`sideload://open?k=${k}`} className="inline-flex h-11 w-full items-center justify-center rounded-[10px] bg-[#111617] px-5 text-[14.5px] font-medium text-white hover:bg-[#263032] sm:w-auto">
                Open in Sideload
              </a>
            ) : (
              <span className="text-[13.5px] text-[#5B6669]">{checking ? "Getting it ready…" : "Use the link from your purchase"}</span>
            )}
          </StepRow>
          <StepRow n={3} text="Plug in your iPhone and press Install Mailbox" />
        </ol>
        <p className="text-[13.5px] text-[#5B6669] sm:hidden">Sideload runs on a Mac: open this page there to use these buttons.</p>
        {downloadKey && (
          <p className="text-[13.5px] text-[#5B6669]">
            Prefer AltStore or Sideloadly?{" "}
            <a href={`/api/ipa?k=${k}`} className="font-medium text-[#111617] underline underline-offset-2">
              Download the iPhone app (.ipa)
            </a>
          </p>
        )}
      </div>
    </article>
  );
}

/** One step: number, words, and its button. On a phone the button sits under the words at full
 *  width; on wider screens it sits on the right. */
function StepRow({ n, text, children }: { n: number; text: string; children?: ReactNode }) {
  return (
    <li className="grid grid-cols-[28px_minmax(0,1fr)] items-start gap-x-3 gap-y-2.5 sm:flex sm:items-center">
      <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full border border-[#C9D2D1] bg-white text-[13px] font-semibold text-[#111617]">
        {n}
      </span>
      <span className="pt-[3px] text-[15px] leading-snug text-[#2A3335] sm:min-w-0 sm:flex-1 sm:pt-0">{text}</span>
      {children && <div className="col-start-2 sm:shrink-0">{children}</div>}
    </li>
  );
}
