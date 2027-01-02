import { useEffect, useRef, useState } from "react";
import { logo } from "./assets";
import { Icon, Modal, REPO, type IconName } from "./ui";

const links = [
  ["demo", "Try it"],
  ["desktop", "Put Back"],
  ["features", "Features"],
  ["compare", "Compare"],
  ["privacy", "Privacy"],
  ["faq", "FAQ"],
] as const;

export function Brand() {
  return (
    <a href="#top" className="brand" aria-label="Banish home">
      <img src={logo} alt="" /> Banish
    </a>
  );
}

const go = (id: string) => document.getElementById(id)?.scrollIntoView();

export function Header({ dark, toggle }: { dark: boolean; toggle: (x: number, y: number) => void }) {
  const [scrolled, setScrolled] = useState(false);
  const [active, setActive] = useState("");
  const [menu, setMenu] = useState(false);
  const [palette, setPalette] = useState(false);
  const bar = useRef<HTMLDivElement>(null);
  const head = useRef<HTMLElement>(null);

  useEffect(() => {
    const onScroll = () => {
      setScrolled(scrollY > 30);
      const max = document.documentElement.scrollHeight - innerHeight;
      if (bar.current) bar.current.style.transform = `scaleX(${max ? scrollY / max : 0})`;
      let current = "";
      document.querySelectorAll<HTMLElement>("main > section[id]").forEach((s) => {
        if (s.getBoundingClientRect().top < innerHeight * 0.35) current = s.id;
      });
      setActive(current);
    };
    const key = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setPalette((p) => !p);
      }
      if (e.key === "Escape") setMenu(false);
    };
    const outside = (e: PointerEvent) => {
      if (!head.current?.contains(e.target as Node)) setMenu(false);
    };
    onScroll();
    addEventListener("scroll", onScroll, { passive: true });
    addEventListener("keydown", key);
    addEventListener("pointerdown", outside);
    return () => {
      removeEventListener("scroll", onScroll);
      removeEventListener("keydown", key);
      removeEventListener("pointerdown", outside);
    };
  }, []);

  return (
    <>
      <div ref={bar} className="progress" aria-hidden />
      <header ref={head} className="header">
        <div className={`header-bar ${scrolled ? "glass" : ""}`}>
          <Brand />
          <nav className="nav" aria-label="Main">
            {links.map(([id, label]) => (
              <a key={id} href={`#${id}`} aria-current={active === id}>{label}</a>
            ))}
            <a href={`${REPO}#documentation`} className="inline-flex items-center gap-1">Docs <Icon n="out" s={14} /></a>
          </nav>
          <div className="flex items-center gap-1 justify-self-end">
            <button type="button" className="icon-btn" aria-label="Quick navigation (Command K)" title="Quick navigation (⌘K)" onClick={() => setPalette(true)}>
              <Icon n="search" s={19} />
            </button>
            <button type="button" className="icon-btn" aria-label={dark ? "Switch to light mode" : "Switch to dark mode"} onClick={(e) => { const r = e.currentTarget.getBoundingClientRect(); toggle(r.x + r.width / 2, r.y + r.height / 2); }}>
              <Icon n={dark ? "sun" : "moon"} s={19} />
            </button>
            <a href="#download" className="btn btn-solid btn-sm header-download ml-1">Download <Icon n="down" s={15} /></a>
            <button type="button" className="icon-btn mobile-menu" aria-label="Navigation menu" aria-expanded={menu} onClick={() => setMenu(!menu)}>
              <Icon n={menu ? "x" : "menu"} s={22} />
            </button>
          </div>
          {menu && (
            <nav className="popover glass" style={{ top: "4.25rem", right: 0 }} aria-label="Mobile">
              {[...links, ["download", "Download"] as const].map(([id, label]) => (
                <a key={id} href={`#${id}`} onClick={() => setMenu(false)}>{label}</a>
              ))}
              <a href={REPO}>GitHub <span>↗</span></a>
            </nav>
          )}
        </div>
      </header>
      {palette && <Palette close={() => setPalette(false)} dark={dark} toggle={() => toggle(innerWidth / 2, innerHeight / 3)} />}
    </>
  );
}

function Palette({ close, dark, toggle }: { close: () => void; dark: boolean; toggle: () => void }) {
  const [q, setQ] = useState("");
  const [at, setAt] = useState(0);
  const commands: { label: string; icon: IconName; run: () => void }[] = [
    { label: "Try the live demo", icon: "app", run: () => go("demo") },
    { label: "Drag an app to Banish", icon: "undo", run: () => go("desktop") },
    { label: "Features", icon: "star", run: () => go("features") },
    { label: "Compare with Finder", icon: "check", run: () => go("compare") },
    { label: "Download Banish", icon: "down", run: () => go("download") },
    { label: "Privacy and safety limits", icon: "shield", run: () => go("privacy") },
    { label: "Rewind a removal", icon: "clock", run: () => go("rewind") },
    { label: "Frequently asked questions", icon: "info", run: () => go("faq") },
    { label: dark ? "Switch to light mode" : "Switch to dark mode", icon: dark ? "sun" : "moon", run: toggle },
    { label: "Open GitHub", icon: "out", run: () => window.open(REPO, "_blank", "noopener") },
  ];
  const found = commands.filter((c) => c.label.toLowerCase().includes(q.toLowerCase()));
  const run = (i: number) => {
    const c = found[i];
    if (!c) return;
    close();
    setTimeout(c.run, 30);
  };
  return (
    <Modal onClose={close} label="Quick navigation">
      <input
        autoFocus
        value={q}
        placeholder="Where to?"
        aria-label="Search commands"
        className="w-full bg-transparent border-b border-(--line) px-2 pb-3 text-lg outline-none"
        onChange={(e) => { setQ(e.target.value); setAt(0); }}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown") { e.preventDefault(); setAt((at + 1) % Math.max(found.length, 1)); }
          if (e.key === "ArrowUp") { e.preventDefault(); setAt((at - 1 + found.length) % Math.max(found.length, 1)); }
          if (e.key === "Enter") { e.preventDefault(); run(at); }
        }}
      />
      <ul className="mt-2">
        {found.map((c, i) => (
          <li key={c.label}>
            <button type="button" onClick={() => run(i)} onPointerMove={() => setAt(i)} className={`w-full flex items-center gap-3 p-3 rounded-xl text-left font-medium ${i === at ? "bg-(--blue) text-(--control-text)" : ""}`}>
              <Icon n={c.icon} /> {c.label}
            </button>
          </li>
        ))}
        {!found.length && <li className="p-3 text-(--muted)">Nothing matches.</li>}
      </ul>
    </Modal>
  );
}
