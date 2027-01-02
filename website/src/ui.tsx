import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";

export const REPO = "https://github.com/macshed/banish";
export const VERSION = "0.2.0-beta.2";
export const ZIP = `${REPO}/releases/download/v${VERSION}/Banish-${VERSION}.zip`;
export const SHA = `${ZIP}.sha256`;
export const RELEASE = `${REPO}/releases/tag/v${VERSION}`;
export const doc = (p: string) => `${REPO}/blob/main/${p}`;

const paths = {
  undo: "M9 14 4 9l5-5M4 9h10.5a5.5 5.5 0 0 1 0 11H11",
  search: "M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16ZM21 21l-4.3-4.3",
  moon: "M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z",
  sun: "M12 16a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M6.3 17.7l-1.4 1.4M19.1 4.9l-1.4 1.4",
  down: "M12 5v14M19 12l-7 7-7-7",
  chev: "m6 9 6 6 6-6",
  left: "m15 18-6-6 6-6",
  right: "m9 18 6-6-6-6",
  menu: "M4 6h16M4 12h16M4 18h16",
  x: "M18 6 6 18M6 6l12 12",
  plus: "M12 5v14M5 12h14",
  check: "M20 6 9 17l-5-5",
  dash: "M6 12h12",
  trash: "M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6M10 11v5M14 11v5",
  file: "M14 3H6v18h12V7ZM14 3v4h4",
  ghost: "M9 10h.01M15 10h.01M12 2a8 8 0 0 0-8 8v12l3-3 2.5 2.5L12 19l2.500 2.5L17 19l3 3V10a8 8 0 0 0-8-8Z",
  clock: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM12 7v5l3 2",
  shield: "M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10ZM9 12l2 2 4-4",
  broom: "m14 10 7-7M9 9l6 6-3 6c-4 0-9-4-9-9ZM7 14l3 3",
  term: "m4 17 6-6-6-6M12 19h8",
  app: "M4 4h6v6H4ZM14 4h6v6h-6ZM4 14h6v6H4ZM14 14h6v6h-6Z",
  info: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM12 11v5M12 8h.01",
  out: "M7 17 17 7M7 7h10v10",
  star: "m12 3 2.800 5.700 6.200.9-4.500 4.400 1.100 6.200L12 17.300l-5.600 2.900 1.100-6.200L3 9.600l6.200-.9Z",
};
export type IconName = keyof typeof paths;

export function Icon({ n, s = 18, className }: { n: IconName; s?: number; className?: string }) {
  return (
    <svg className={className} width={s} height={s} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden style={{ flex: "none" }}>
      <path d={paths[n]} />
    </svg>
  );
}

export function AppIcon({ letter, color, size = 40 }: { letter: string; color: string; size?: number }) {
  return (
    <span className="app-ico" style={{ width: size, height: size, fontSize: size * 0.45, background: color }} aria-hidden>
      {letter}
    </span>
  );
}

export function Reveal({ children, className = "", delay = 0 }: { children: ReactNode; className?: string; delay?: number }) {
  const ref = useRef<HTMLDivElement>(null);
  const [seen, setSeen] = useState(false);
  useEffect(() => {
    const io = new IntersectionObserver(
      ([e]) => {
        if (e.isIntersecting) {
          setSeen(true);
          io.disconnect();
        }
      },
      { rootMargin: "0px 0px -8% 0px" },
    );
    if (ref.current) io.observe(ref.current);
    return () => io.disconnect();
  }, []);
  return (
    <div ref={ref} className={`reveal ${seen ? "in" : ""} ${className}`} style={{ "--d": `${delay}s` } as CSSProperties}>
      {children}
    </div>
  );
}

export function Code({ text }: { text: string }) {
  const [done, setDone] = useState("Copy");
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(text);
      setDone("Copied ✓");
    } catch {
      setDone("Select & copy");
    }
    setTimeout(() => setDone("Copy"), 1600);
  };
  return (
    <div className="code">
      <pre>{text}</pre>
      <button type="button" onClick={copy}>{done}</button>
    </div>
  );
}

export function Modal({ onClose, label, children, wide }: { onClose: () => void; label: string; children: ReactNode; wide?: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  const close = useRef(onClose);
  close.current = onClose;
  useEffect(() => {
    const last = document.activeElement as HTMLElement | null;
    if (!ref.current?.contains(document.activeElement)) ref.current?.focus();
    const key = (e: KeyboardEvent) => {
      if (e.key === "Escape") close.current();
      if (e.key !== "Tab" || !ref.current) return;
      const f = ref.current.querySelectorAll<HTMLElement>("a[href],button,input");
      const first = f[0];
      const end = f[f.length - 1];
      if (e.shiftKey && (document.activeElement === first || document.activeElement === ref.current)) {
        e.preventDefault();
        end?.focus();
      } else if (!e.shiftKey && document.activeElement === end) {
        e.preventDefault();
        first?.focus();
      }
    };
    document.addEventListener("keydown", key);
    document.body.style.overflow = "hidden";
    return () => {
      document.removeEventListener("keydown", key);
      document.body.style.overflow = "";
      last?.focus({ preventScroll: true });
    };
  }, []);
  return (
    <div className="overlay" onPointerDown={(e) => e.target === e.currentTarget && onClose()}>
      <div ref={ref} tabIndex={-1} role="dialog" aria-modal="true" aria-label={label} className="modal glass" style={wide ? { width: "min(100%, 68rem)" } : undefined}>
        {children}
      </div>
    </div>
  );
}
