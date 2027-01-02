import { useEffect, useRef, useState, type CSSProperties, type PointerEvent } from "react";
import { coast, reviewLight, reviewDark, leftovers, removed } from "./assets";
import { Icon, Modal, RELEASE, REPO, SHA, VERSION, ZIP } from "./ui";

const LENS_MAP =
  "data:image/svg+xml;utf8," +
  encodeURIComponent(
    `<svg xmlns='http://www.w3.org/2000/svg' width='144' height='144'><defs><linearGradient id='x'><stop stop-color='#f00'/><stop offset='1' stop-color='#000'/></linearGradient><linearGradient id='y' x2='0' y2='1'><stop stop-color='#0f0'/><stop offset='1' stop-color='#000'/></linearGradient><filter id='b'><feGaussianBlur stdDeviation='12'/></filter></defs><rect width='144' height='144' fill='#000'/><rect width='144' height='144' fill='url(#x)'/><rect width='144' height='144' fill='url(#y)' style='mix-blend-mode:screen'/><circle cx='72' cy='72' r='48' fill='#808000' filter='url(#b)'/></svg>`,
  );

const lensDirections: Partial<Record<string, readonly [number, number]>> = {
  ArrowLeft: [-18, 0],
  ArrowRight: [18, 0],
  ArrowUp: [0, -18],
  ArrowDown: [0, 18],
};

function lensPosition(x: number, y: number) {
  return {
    x: Math.max(0, Math.min(innerWidth * 0.78 - 144, x)),
    y: Math.max(-88, Math.min(430, y)),
  };
}

/** A draggable drop of glass. Refracts in Chromium, frosts elsewhere. */
function Lens() {
  const [pos, setPos] = useState({ x: 0, y: 0 });
  const from = useRef<{ x: number; y: number } | null>(null);
  const chromium = typeof navigator !== "undefined" && /Chrome\//.test(navigator.userAgent);
  const filter = chromium ? "url(#liquid) saturate(1.5)" : "blur(6px) saturate(1.8)";
  return (
    <>
      <svg width="0" height="0" aria-hidden style={{ position: "absolute" }}>
        <filter id="liquid" x="0" y="0" width="100%" height="100%" colorInterpolationFilters="sRGB">
          <feImage href={LENS_MAP} width="144" height="144" result="map" />
          <feDisplacementMap in="SourceGraphic" in2="map" scale="60" xChannelSelector="R" yChannelSelector="G" />
        </filter>
      </svg>
      <button
        type="button"
        className="lens"
        aria-label="Move the glass lens with the arrow keys"
        style={{ left: `calc(7% + ${pos.x}px)`, top: `calc(13rem + ${pos.y}px)`, backdropFilter: filter, WebkitBackdropFilter: filter }}
        onPointerDown={(e) => { e.currentTarget.setPointerCapture(e.pointerId); from.current = { x: e.clientX - pos.x, y: e.clientY - pos.y }; }}
        onPointerMove={(e) => from.current && setPos(lensPosition(e.clientX - from.current.x, e.clientY - from.current.y))}
        onPointerUp={() => (from.current = null)}
        onPointerCancel={() => (from.current = null)}
        onKeyDown={(e) => {
          const direction = lensDirections[e.key];
          if (!direction) return;
          e.preventDefault();
          setPos(({ x, y }) => lensPosition(x + direction[0], y + direction[1]));
        }}
      >
        drag me
      </button>
    </>
  );
}

export function Gallery({ dark, start, close }: { dark: boolean; start: number; close: () => void }) {
  const shots = [
    { src: dark ? reviewDark : reviewLight, cap: "Review: every file, with a reason" },
    { src: leftovers, cap: "Leftovers of apps that are already gone" },
    { src: removed, cap: "After removal, with Put Back" },
  ];
  const [i, setI] = useState(start);
  const step = (d: number) => setI((v) => (v + d + shots.length) % shots.length);
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.key === "ArrowRight") step(1);
      if (e.key === "ArrowLeft") step(-1);
    };
    addEventListener("keydown", key);
    return () => removeEventListener("keydown", key);
  }, []);
  return (
    <Modal onClose={close} label="Screenshots" wide>
      <div className="flex justify-between items-center mb-3">
        <h2 className="font-semibold">{shots[i].cap}</h2>
        <button type="button" className="icon-btn" onClick={close} aria-label="Close"><Icon n="x" /></button>
      </div>
      <img key={i} src={shots[i].src} alt={shots[i].cap} className="w-full rounded-2xl rise" />
      <div className="flex justify-between items-center mt-3">
        <button type="button" className="icon-btn" onClick={() => step(-1)} aria-label="Previous"><Icon n="left" /></button>
        <span className="text-sm text-(--muted)">{i + 1} / {shots.length} · Development build, sample data</span>
        <button type="button" className="icon-btn" onClick={() => step(1)} aria-label="Next"><Icon n="right" /></button>
      </div>
    </Modal>
  );
}

const word = "Banish".split("");

export function Hero({ dark, onDownload, openGallery }: { dark: boolean; onDownload: () => void; openGallery: () => void }) {
  const [menu, setMenu] = useState(false);
  const art = useRef<HTMLImageElement>(null);
  const split = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const out = (e: Event) => {
      if (e instanceof KeyboardEvent ? e.key === "Escape" : !split.current?.contains(e.target as Node)) setMenu(false);
    };
    addEventListener("pointerdown", out);
    addEventListener("keydown", out);
    return () => { removeEventListener("pointerdown", out); removeEventListener("keydown", out); };
  }, []);

  const tilt = (e: PointerEvent<HTMLDivElement>) => {
    if (e.pointerType !== "mouse" || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const r = e.currentTarget.getBoundingClientRect();
    const x = (e.clientX - r.left) / r.width - 0.5;
    const y = (e.clientY - r.top) / r.height - 0.5;
    e.currentTarget.style.setProperty("--ry", `${x * 7}deg`);
    e.currentTarget.style.setProperty("--rx", `${-y * 7}deg`);
  };

  return (
    <section
      className="hero"
      aria-labelledby="product-title"
      onPointerMove={(e) => {
        if (art.current && e.pointerType === "mouse" && !matchMedia("(prefers-reduced-motion: reduce)").matches) art.current.style.translate = `${(e.clientX / innerWidth - 0.5) * -18}px ${(e.clientY / innerHeight - 0.5) * -10}px`;
      }}
    >
      <div className="hero-art" aria-hidden>
        <img ref={art} src={coast} alt="" fetchPriority="high" width={1536} height={1024} />
      </div>
      <Lens />
      <div className="wrap relative" style={{ zIndex: 10 }}>
        <div className="rise">
          <a href={RELEASE} className="launch glass">
            <em>Beta</em>
            <span><b>Public beta {VERSION}</b><br />Release notes →</span>
          </a>
        </div>
        <h1 id="product-title" aria-label="Banish: the Mac uninstaller you can undo">
          {word.map((l, i) => (
            <span key={i} aria-hidden style={{ "--i": i } as CSSProperties}>{l}</span>
          ))}
        </h1>
        <div className="rise" style={{ "--d": ".15s" } as CSSProperties}>
          <p className="lede glass">
            <b>The Mac uninstaller you can undo.</b> See what an app leaves behind, choose what moves to the Trash, and put it back if you change your mind.
          </p>
        </div>
        <div className="rise mt-7 flex flex-wrap justify-center gap-3 relative" style={{ "--d": ".25s", zIndex: 20 } as CSSProperties}>
          <div className="split" ref={split}>
            <a href={ZIP} className="btn btn-solid" onClick={onDownload}>
              <Icon n="down" s={20} /> Download for macOS
            </a>
            <button type="button" className="btn btn-solid" aria-label="Other downloads and options" aria-expanded={menu} onClick={() => setMenu(!menu)}>
              <Icon n="chev" />
            </button>
            {menu && (
              <div className="popover glass" style={{ top: "3.75rem", right: 0 }} onClick={() => setMenu(false)}>
                <a href={ZIP}><Icon n="down" /> ZIP download <span>{VERSION}</span></a>
                <a href={SHA}><Icon n="shield" /> SHA-256 checksum</a>
                <a href={`${REPO}/releases`}><Icon n="clock" /> All releases</a>
                <a href="#download"><Icon n="term" /> Build from source</a>
              </div>
            )}
          </div>
          <a href={REPO} className="btn btn-outline"><Icon n="star" /> Star on GitHub</a>
        </div>
        <div className="rise" style={{ "--d": ".35s" } as CSSProperties}>
          <p className="note glass">Free &amp; open source · macOS 14+ · Apple silicon and Intel</p>
        </div>
      </div>

      <div className="preview" id="screenshots">
        <div className="tilt" onPointerMove={tilt} onPointerLeave={(e) => { e.currentTarget.style.setProperty("--rx", "0deg"); e.currentTarget.style.setProperty("--ry", "0deg"); }}>
          <img className="preview-back" src={leftovers} alt="" />
          <span className="chip glass" style={{ left: "-5%", bottom: "14%" }}><i />Trash only · nothing deleted for good</span>
          <span className="chip glass" style={{ right: "-4%", bottom: "32%", animationDelay: "-3s" }}><Icon n="undo" s={15} />⌘Z puts it back</span>
          <button type="button" className="preview-window glass" onClick={openGallery} aria-label="Open screenshot gallery">
            <img src={dark ? reviewDark : reviewLight} width={1600} height={1056} alt="Banish lists the files associated with the example app Sketchpad, each with a reason and confidence label." />
          </button>
        </div>
        <div className="flex flex-wrap justify-between gap-2 mt-3 text-sm text-(--muted)">
          <span>File review · Development preview, sample data</span>
          <button type="button" className="link" onClick={openGallery}>Open screenshot gallery</button>
        </div>
      </div>
    </section>
  );
}
