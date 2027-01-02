import { useEffect, useRef, useState } from "react";
import { AppIcon, Icon, Reveal } from "./ui";

type Conf = "Certain" | "Exact match" | "Likely" | "Unsure" | "Kept";
type Item = { id: string; name: string; path: string; mb: number; conf: Conf; why: string; on?: boolean };
type Target = { id: string; name: string; color: string; leftover?: boolean; items: Item[] };
type Batch = { id: number; app: string; items: { target: string; item: Item }[]; emptied?: boolean };

const I = (id: string, name: string, path: string, mb: number, conf: Conf, why: string, on = false): Item => ({ id, name, path, mb, conf, why, on });

const footprint = (p: string, app: string, size: number): Item[] => [
  I(`${p}-app`, `${app}.app`, "/Applications", size, "Certain", "The app bundle you selected.", true),
  I(`${p}-cache`, "Caches", `~/Library/Caches/com.example.${p}`, Math.round(size * 0.9), "Exact match", "Folder named exactly for the app's bundle ID.", true),
  I(`${p}-logs`, "Logs", `~/Library/Logs/com.example.${p}`, 12, "Exact match", "Folder named exactly for the app's bundle ID.", true),
  I(`${p}-pref`, "Preferences", `~/Library/Preferences/com.example.${p}.plist`, 1, "Likely", "May hold your settings, so it waits for you."),
  I(`${p}-sup`, "Application Support", `~/Library/Application Support/${app}`, Math.round(size * 1.6), "Unsure", "Matched by name and may hold your data, so it is not ticked."),
  I(`${p}-group`, "Shared group container", "~/Library/Group Containers/group.example", 44, "Kept", "Shared with another app. Blocked items cannot be ticked."),
];

const seed = (): Target[] => [
  { id: "sketchpad", name: "Sketchpad", color: "linear-gradient(135deg,#ff9a5a,#ff4d7d)", items: footprint("sketchpad", "Sketchpad", 212) },
  { id: "tunebox", name: "Tunebox", color: "linear-gradient(135deg,#8f7bff,#4b3fd6)", items: footprint("tunebox", "Tunebox", 148) },
  { id: "pixelfarm", name: "Pixel Farm", color: "linear-gradient(135deg,#55d98b,#0f8f6a)", items: footprint("pixelfarm", "Pixel Farm", 386) },
  {
    id: "oldnotes", name: "com.example.oldnotes", color: "linear-gradient(135deg,#8a94aa,#4d566b)", leftover: true,
    items: [
      I("on-cache", "Caches", "~/Library/Caches/com.example.oldnotes", 96, "Exact match", "Its app is no longer installed."),
      I("on-state", "Saved state", "~/Library/Saved Application State/com.example.oldnotes", 3, "Exact match", "Its app is no longer installed."),
      I("on-pref", "Preferences", "~/Library/Preferences/com.example.oldnotes.plist", 1, "Likely", "May hold settings you want if you reinstall."),
    ],
  },
];

const size = (mb: number) => (mb >= 1000 ? `${(mb / 1000).toFixed(2)} GB` : `${mb} MB`);
const ticks = (t: Target[]) => Object.fromEntries(t.flatMap((a) => a.items.map((i) => [i.id, !!i.on])));

export function Demo() {
  const [targets, setTargets] = useState(seed);
  const [checked, setChecked] = useState<Record<string, boolean>>(() => ticks(seed()));
  const [view, setView] = useState("sketchpad");
  const [history, setHistory] = useState<Batch[]>([]);
  const [leaving, setLeaving] = useState(false);
  const [why, setWhy] = useState("");
  const [say, setSay] = useState("");
  const inView = useRef(false);
  const root = useRef<HTMLElement>(null);
  const n = useRef(0);
  const timer = useRef(0);

  const current = targets.find((t) => t.id === view);
  const selected = current?.items.filter((i) => checked[i.id] && i.conf !== "Kept") ?? [];
  const inTrash = history.filter((b) => !b.emptied).flatMap((b) => b.items);

  const trash = () => {
    if (!current || !selected.length || leaving) return;
    setLeaving(true);
    const ids = new Set(selected.map((i) => i.id));
    const id = ++n.current;
    timer.current = window.setTimeout(() => {
      setHistory((h) => [{ id, app: current.name, items: selected.map((item) => ({ target: current.id, item })) }, ...h]);
      setTargets((ts) => ts.map((t) => (t.id === current.id ? { ...t, items: t.items.filter((i) => !ids.has(i.id)) } : t)));
      setSay(`Moved ${ids.size} item${ids.size > 1 ? "s" : ""} to the demo Trash.`);
      setLeaving(false);
    }, matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 450);
  };

  const putBack = (batchId: number, itemId?: string) => {
    const batch = history.find((b) => b.id === batchId);
    if (!batch || batch.emptied) return;
    const back = batch.items.filter((x) => !itemId || x.item.id === itemId);
    const order = seed();
    setTargets((ts) =>
      ts.map((t) => {
        const add = back.filter((x) => x.target === t.id).map((x) => x.item);
        const pos = (i: Item) => order.find((o) => o.id === t.id)!.items.findIndex((o) => o.id === i.id);
        return add.length ? { ...t, items: [...t.items, ...add].sort((a, b) => pos(a) - pos(b)) } : t;
      }),
    );
    setHistory((h) => h.map((b) => (b.id === batchId ? { ...b, items: b.items.filter((x) => !back.includes(x)) } : b)).filter((b) => b.items.length));
    setSay(`Put back ${back.length} item${back.length > 1 ? "s" : ""}.`);
  };

  const undoRef = useRef(() => {});
  undoRef.current = () => {
    const last = history.find((b) => !b.emptied);
    if (last) putBack(last.id);
  };

  useEffect(() => {
    const io = new IntersectionObserver(([e]) => (inView.current = e.intersectionRatio > 0.25), { threshold: [0, 0.25, 0.5] });
    if (root.current) io.observe(root.current);
    const key = (e: KeyboardEvent) => {
      const typing = (e.target as HTMLElement).matches?.("input:not([type=checkbox])");
      if ((e.metaKey || e.ctrlKey) && !e.shiftKey && e.key.toLowerCase() === "z" && inView.current && !typing) {
        e.preventDefault();
        undoRef.current();
      }
    };
    addEventListener("keydown", key);
    return () => { io.disconnect(); removeEventListener("keydown", key); clearTimeout(timer.current); };
  }, []);

  const reset = () => {
    clearTimeout(timer.current);
    setLeaving(false);
    setTargets(seed()); setChecked(ticks(seed())); setHistory([]); setView("sketchpad"); setWhy(""); setSay("Demo reset.");
  };

  const appButton = (t: Target) => (
    <button key={t.id} type="button" aria-pressed={view === t.id} onClick={() => { setView(t.id); setWhy(""); }} disabled={leaving}>
      <AppIcon letter={t.leftover ? "?" : t.name[0]} color={t.color} size={24} />
      {t.leftover ? "Old Notes" : t.name}
      <small>{size(t.items.reduce((a, i) => a + i.mb, 0))}</small>
    </button>
  );

  return (
    <section id="demo" ref={root} className="section" aria-labelledby="demo-title">
      <div className="wrap center">
        <Reveal>
          <p className="eyebrow"><i />Live demo · sample data</p>
          <h2 id="demo-title" className="title">Try Banish.</h2>
          <p className="intro">Review an app or check its leftovers, move sample files to the demo Trash, then put them back. Nothing here touches your computer.</p>
        </Reveal>
        <Reveal className="mt-12">
          <div className="stage">
            <span className="blob" style={{ width: "50%", height: "60%", left: 0, top: 0, background: "#3d84ff" }} />
            <span className="blob" style={{ width: "45%", height: "55%", right: "5%", bottom: 0, background: "#63e0ff", animationDelay: "-7s" }} />
            <div className="win glass">
              <div className="demo">
                <aside className="side">
                  <div className="lights px-2 pb-1"><i /><i /><i /></div>
                  <h4>Apps</h4>
                  {targets.filter((t) => !t.leftover).map(appButton)}
                  <h4>Leftovers</h4>
                  {targets.filter((t) => t.leftover).map(appButton)}
                  <h4>Records</h4>
                  <button type="button" aria-pressed={view === "history"} onClick={() => setView("history")} disabled={leaving}>
                    <Icon n="clock" />History<small>{inTrash.length || ""}</small>
                  </button>
                  <button type="button" onClick={reset} className="md:mt-auto"><Icon n="undo" />Reset demo</button>
                </aside>

                <div className="flex flex-col min-w-0 p-3 sm:p-5">
                  {current ? (
                    <>
                      <div className="flex items-center gap-3 mb-3">
                        <AppIcon letter={current.leftover ? "?" : current.name[0]} color={current.color} size={48} />
                        <div className="min-w-0">
                          <h3 className="font-bold text-lg truncate">{current.name}</h3>
                          <p className="text-sm text-(--muted)">{current.leftover ? "App is gone. No leftovers are preselected." : "Certain or exact matches are preselected."}</p>
                        </div>
                      </div>
                      <ul className="flex-1" key={current.id}>
                        {current.items.map((i) => (
                          <li key={i.id}>
                            <div className={`row ${leaving && checked[i.id] ? "leaving" : ""}`} style={i.conf === "Kept" ? { opacity: 0.6 } : undefined}>
                              <input type="checkbox" aria-label={`Select ${i.name}`} disabled={i.conf === "Kept" || leaving} checked={i.conf !== "Kept" && !!checked[i.id]} onChange={(e) => setChecked({ ...checked, [i.id]: e.target.checked })} />
                              <div className="min-w-0">
                                <p className="font-semibold text-sm truncate">{i.name}</p>
                                <p className="text-xs text-(--muted) truncate">{i.path}</p>
                              </div>
                              <span className={`tag ${i.conf.toLowerCase()}`}>{i.conf}</span>
                              <span className="flex items-center gap-1 text-xs text-(--muted) tabular-nums">
                                <span className="hidden sm:inline w-14 text-right">{size(i.mb)}</span>
                                <button type="button" className="icon-btn" aria-label={`Why ${i.name}?`} aria-expanded={why === i.id} onClick={() => setWhy(why === i.id ? "" : i.id)}><Icon n="info" s={16} /></button>
                              </span>
                            </div>
                            {why === i.id && <p className="rise text-sm mx-3 mb-2 px-3 py-2 rounded-xl bg-(--tint)">{i.why}</p>}
                          </li>
                        ))}
                        {!current.items.length && <li className="text-center text-(--muted) py-16">All moved. Open History to put it back.</li>}
                      </ul>
                      <div className="flex flex-wrap items-center justify-between gap-3 border-t border-(--line) pt-3 mt-3">
                        <p className="text-sm"><b>{selected.length}</b> selected · {size(selected.reduce((a, i) => a + i.mb, 0))}</p>
                        <div className="flex gap-2">
                          <button type="button" className="btn glass btn-sm" disabled={!history.some((b) => !b.emptied)} onClick={() => undoRef.current()}><Icon n="undo" s={15} />Put Back</button>
                          <button type="button" className="btn btn-solid btn-sm" disabled={!selected.length || leaving} onClick={trash}><Icon n="trash" s={15} />Move to demo Trash</button>
                        </div>
                      </div>
                    </>
                  ) : (
                    <>
                      <div className="flex flex-wrap justify-between items-center gap-3 mb-3">
                        <h3 className="font-bold text-lg">History</h3>
                        <button type="button" className="btn glass btn-sm" disabled={!inTrash.length} onClick={() => { setHistory((h) => h.map((b) => ({ ...b, emptied: true }))); setSay("Demo Trash emptied. Those items can no longer be put back."); }}>Empty demo Trash</button>
                      </div>
                      {!history.length && <p className="text-center text-(--muted) py-20">Nothing removed yet. Pick an app and move something to the Trash.</p>}
                      {history.map((b) => (
                        <div key={b.id} className="border border-(--line) rounded-2xl p-2 mb-3 rise">
                          <div className="flex justify-between items-center gap-2 px-2 py-1">
                            <b className="text-sm truncate">{b.app}</b>
                            {b.emptied ? <span className="tag unsure">Trash emptied</span> : <button type="button" className="btn btn-solid btn-sm" onClick={() => putBack(b.id)}>Put Back All</button>}
                          </div>
                          {b.items.map(({ item }) => (
                            <div key={item.id} className="flex justify-between items-center gap-2 px-2 py-1 text-sm">
                              <span className="truncate text-(--muted)">{item.name} · {size(item.mb)}</span>
                              {!b.emptied && <button type="button" className="link shrink-0" onClick={() => putBack(b.id, item.id)}>Put Back</button>}
                            </div>
                          ))}
                        </div>
                      ))}
                    </>
                  )}
                </div>
              </div>
            </div>
          </div>
          <p role="status" className="mt-3 text-sm text-(--muted) min-h-5">{say || "Tip: press ⌘Z / Ctrl+Z to undo the last removal."}</p>
        </Reveal>
      </div>
    </section>
  );
}
