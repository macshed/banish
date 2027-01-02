import { useEffect, useState } from "react";
import { flushSync } from "react-dom";
import { Header } from "./Header";
import { Gallery, Hero } from "./Hero";
import { Demo } from "./Demo";
import { Desktop } from "./Desktop";
import { Closing, Compare, Download, Faq, Features, Feedback, Footer, Matrix, Privacy, Rewind, Stats, Ticker } from "./Sections";
import { Code, Icon, Modal, SHA, VERSION } from "./ui";

const KEY = "banish-theme";

function initialDark() {
  try {
    const saved = localStorage.getItem(KEY);
    if (saved) return saved === "dark";
  } catch { /* storage unavailable */ }
  return matchMedia("(prefers-color-scheme: dark)").matches;
}

export default function App() {
  const [dark, setDark] = useState(() => {
    const d = initialDark();
    document.documentElement.dataset.theme = d ? "dark" : "light";
    return d;
  });
  const [gallery, setGallery] = useState<number | null>(null);
  const [install, setInstall] = useState(false);

  const toggle = (x: number, y: number) => {
    const next = !dark;
    const root = document.documentElement;
    const apply = () => {
      root.dataset.theme = next ? "dark" : "light";
      flushSync(() => setDark(next));
      try { localStorage.setItem(KEY, next ? "dark" : "light"); } catch { /* ignore */ }
    };
    if (!document.startViewTransition || matchMedia("(prefers-reduced-motion: reduce)").matches) return apply();
    root.classList.add("vt");
    const t = document.startViewTransition(apply);
    const r = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
    t.ready
      .then(() => root.animate({ clipPath: [`circle(0 at ${x}px ${y}px)`, `circle(${r}px at ${x}px ${y}px)`] }, { duration: 650, easing: "cubic-bezier(.2,.8,.2,1)", pseudoElement: "::view-transition-new(root)" }))
      .catch(() => {});
    t.finished.finally(() => root.classList.remove("vt"));
  };

  // Specular highlight follows the pointer across every glass surface.
  useEffect(() => {
    const move = (e: PointerEvent) => {
      let el = (e.target as Element).closest?.<HTMLElement>(".glass");
      while (el) {
        const r = el.getBoundingClientRect();
        el.style.setProperty("--mx", `${e.clientX - r.left}px`);
        el.style.setProperty("--my", `${e.clientY - r.top}px`);
        el = el.parentElement?.closest<HTMLElement>(".glass") ?? null;
      }
    };
    addEventListener("pointermove", move, { passive: true });
    return () => removeEventListener("pointermove", move);
  }, []);

  const onDownload = () => setInstall(true);

  return (
    <div id="top">
      <a href="#main" className="sr-only focus:not-sr-only focus:fixed! focus:z-70 focus:top-2 focus:left-2 focus:bg-(--paper) focus:p-3">Skip to content</a>
      <Header dark={dark} toggle={toggle} />
      <main id="main" tabIndex={-1}>
        <Hero dark={dark} onDownload={onDownload} openGallery={() => setGallery(0)} />
        <Ticker />
        <Demo />
        <Desktop />
        <Features dark={dark} openGallery={setGallery} />
        <Stats />
        <Matrix />
        <Compare />
        <Download onDownload={onDownload} />
        <Privacy />
        <Feedback />
        <Faq />
        <Rewind />
        <Closing />
      </main>
      <Footer />
      {gallery !== null && <Gallery dark={dark} start={gallery} close={() => setGallery(null)} />}
      {install && (
        <Modal onClose={() => setInstall(false)} label="Install Banish">
          <div className="flex justify-between items-center">
            <h2 className="text-2xl font-semibold">Install Banish</h2>
            <button type="button" className="icon-btn" aria-label="Close" onClick={() => setInstall(false)}><Icon n="x" /></button>
          </div>
          <ol className="list-decimal pl-5 mt-3 space-y-2">
            <li>Unzip the download and move Banish to Applications.</li>
            <li>Open it once. macOS may block this beta because it is not notarized.</li>
            <li>In System Settings → Privacy &amp; Security, choose <b>Open Anyway</b>.</li>
          </ol>
          <p className="mt-4 text-sm text-(--muted)">First, you can verify the file with the <a className="link" href={SHA}>published checksum</a>:</p>
          <Code text={`shasum -a 256 -c Banish-${VERSION}.zip.sha256`} />
        </Modal>
      )}
    </div>
  );
}
