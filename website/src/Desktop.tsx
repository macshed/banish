import { useEffect, useRef, useState, type CSSProperties, type PointerEvent } from "react";
import { coast, logo } from "./assets";
import { AppIcon, Icon, Reveal } from "./ui";

const apps = [
  { id: "a", name: "Sketchpad", color: "linear-gradient(135deg,#ff9a5a,#ff4d7d)", mb: 413 },
  { id: "b", name: "Tunebox", color: "linear-gradient(135deg,#8f7bff,#4b3fd6)", mb: 293 },
  { id: "c", name: "Pixel Farm", color: "linear-gradient(135deg,#55d98b,#0f8f6a)", mb: 745 },
];
const spots = [
  { x: 5, y: 14 },
  { x: 5, y: 38 },
  { x: 5, y: 62 },
];
const files = ["App.app", "Caches", "Logs"];

export function Desktop() {
  const [gone, setGone] = useState<string[]>([]);
  const [picked, setPicked] = useState<string | null>(null);
  const [drag, setDrag] = useState<{ id: string; dx: number; dy: number } | null>(null);
  const [hot, setHot] = useState(false);
  const [burst, setBurst] = useState(0);
  const start = useRef({ x: 0, y: 0, moved: false });
  const target = useRef<HTMLButtonElement>(null);
  const timer = useRef(0);
  const app = apps.find((a) => a.id === picked);

  useEffect(() => () => clearTimeout(timer.current), []);

  const over = (e: PointerEvent) => {
    const r = target.current!.getBoundingClientRect();
    return e.clientX > r.left - 30 && e.clientX < r.right + 30 && e.clientY > r.top - 40 && e.clientY < r.bottom + 20;
  };

  const confirm = () => {
    if (!picked) return;
    setGone((g) => [...g, picked]);
    setPicked(null);
    setBurst((b) => b + 1);
    clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setBurst(0), 1800);
  };
  const undo = () => {
    setBurst(0);
    setGone((g) => g.slice(0, -1));
  };

  return (
    <section id="desktop" className="section pt-0!" aria-labelledby="desktop-title">
      <div className="wrap center">
        <Reveal>
          <h2 id="desktop-title" className="title">Send it away. Call it back.</h2>
          <p className="intro">Drag a sample app onto Banish in the Dock, or select it. Review the proposed files, move them to the demo Trash, then put the app back.</p>
        </Reveal>
        <Reveal>
          <div className="mac">
            <img src={coast} alt="" draggable={false} />
            <div className="menubar">
              <span className="flex gap-4"><b>Banish</b><span className="hidden sm:inline">File</span><span className="hidden sm:inline">Edit</span><span className="hidden sm:inline">Go</span><span className="hidden sm:inline">Help</span></span>
              <button type="button" className="flex items-center gap-1 disabled:opacity-40" disabled={!gone.length} onClick={undo}><Icon n="undo" s={13} />Put Back</button>
            </div>

            {apps.map((a, i) =>
              gone.includes(a.id) ? null : (
                <button
                  key={a.id}
                  type="button"
                  className="desk-icon"
                  aria-label={`Review ${a.name}`}
                  style={{ left: `${spots[i].x}%`, top: `${spots[i].y}%`, translate: drag?.id === a.id ? `${drag.dx}px ${drag.dy}px` : undefined, zIndex: drag?.id === a.id ? 10 : undefined }}
                  onPointerDown={(e) => { e.currentTarget.setPointerCapture(e.pointerId); start.current = { x: e.clientX, y: e.clientY, moved: false }; setDrag({ id: a.id, dx: 0, dy: 0 }); }}
                  onPointerMove={(e) => {
                    if (drag?.id !== a.id) return;
                    const dx = e.clientX - start.current.x;
                    const dy = e.clientY - start.current.y;
                    if (Math.hypot(dx, dy) > 6) start.current.moved = true;
                    setDrag({ id: a.id, dx, dy });
                    setHot(over(e));
                  }}
                  onPointerUp={(e) => { if (!start.current.moved || over(e)) setPicked(a.id); setDrag(null); setHot(false); }}
                  onPointerCancel={() => { setDrag(null); setHot(false); }}
                  onClick={(e) => e.detail === 0 && setPicked(a.id)}
                >
                  <AppIcon letter={a.name[0]} color={a.color} size={56} />
                  {a.name}
                </button>
              ),
            )}

            <div className="absolute inset-0 z-[6] grid place-items-center max-sm:justify-items-end pointer-events-none px-3">
              {app ? (
                <div className="win glass rise pointer-events-auto w-[min(100%,21rem)] z-20 relative p-4">
                  <div className="flex items-center gap-3">
                    <AppIcon letter={app.name[0]} color={app.color} />
                    <div><b>{app.name}</b><p className="text-xs text-(--muted)">{app.mb} MB certain or exact</p></div>
                  </div>
                  <ul className="my-3 text-sm">
                    {[`${app.name}.app`, "Caches", "Logs"].map((f) => (
                      <li key={f} className="flex items-center gap-2 py-1"><Icon n="check" s={15} className="text-(--blue)" />{f}</li>
                    ))}
                    <li className="flex items-center gap-2 py-1 text-(--muted)"><Icon n="dash" s={15} />Preferences stay unticked</li>
                  </ul>
                  <div className="flex justify-end gap-2">
                    <button type="button" className="btn glass btn-sm" onClick={() => setPicked(null)}>Cancel</button>
                    <button type="button" className="btn btn-solid btn-sm" onClick={confirm}>Move to demo Trash</button>
                  </div>
                </div>
              ) : gone.length ? (
                <div className="win glass rise pointer-events-auto px-5 py-4 text-center">
                  <b>{gone.length === apps.length ? "Desktop cleared." : `${gone.length} app${gone.length > 1 ? "s" : ""} in the demo Trash.`}</b>
                  <div className="mt-2"><button type="button" className="btn btn-solid btn-sm" onClick={undo}><Icon n="undo" s={15} />Put Back</button></div>
                </div>
              ) : (
                <p className="win glass px-5 py-3 text-sm font-semibold"><span className="sm:hidden">Tap an app</span><span className="hidden sm:inline">Drag an app down to Banish ↓</span></p>
              )}
            </div>

            {burst > 0 &&
              files.map((f, i) => (
                <span key={`${burst}-${f}`} className="fly" style={{ "--d": `${i * 0.15}s`, "--tx": "62%" } as CSSProperties}>{f}</span>
              ))}

            <div className="dock glass">
              <AppIcon letter="✦" color="linear-gradient(135deg,#5cc8ff,#2367e8)" size={46} />
              <AppIcon letter="✉" color="linear-gradient(135deg,#6ad0ff,#0a84ff)" size={46} />
              <button ref={target} type="button" className={hot ? "hot" : ""} disabled={gone.length === apps.length} aria-label="Banish in the Dock" onClick={() => setPicked(apps.find((a) => !gone.includes(a.id))?.id ?? null)}>
                <img src={logo} alt="" width={52} height={52} draggable={false} />
              </button>
              <AppIcon letter="♫" color="linear-gradient(135deg,#ff7ab0,#e8366f)" size={46} />
              <span className="relative">
                <span className="app-ico" style={{ width: 46, height: 46, background: "linear-gradient(#f4f7ff,#b9c3d8)", color: "#33415f" }}><Icon n="trash" s={24} /></span>
                {gone.length > 0 && <b key={gone.length} className="rise absolute -top-1 -right-1 grid place-items-center w-5 h-5 rounded-full bg-(--control) text-(--control-text) text-[11px]">{gone.length}</b>}
              </span>
            </div>
          </div>
        </Reveal>
      </div>
    </section>
  );
}
