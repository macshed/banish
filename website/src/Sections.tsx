import { useEffect, useRef, useState, type CSSProperties } from "react";
import { coast, reviewLight, reviewDark, leftovers, removed, logo } from "./assets";
import { Brand } from "./Header";
import { Code, doc, Icon, RELEASE, REPO, Reveal, SHA, VERSION, ZIP, type IconName } from "./ui";

const ticker = ["App bundles", "Caches", "Logs", "Preferences", "Containers", "Application Support", "Saved state", "Web data", "Launch agents", "Leftovers", "Put Back", "History", "Reset App", "Protect App", "Batch removal", "Command palette", "banish-cli", "JSON export", "Works offline", "Dry run", "Five languages", "AI model storage"];

export function Ticker() {
  return (
    <div className="marquee" aria-label="What Banish covers">
      {[0, 1].map((k) => (
        <ul key={k} aria-hidden={k === 1}>
          {ticker.map((t) => <li key={t}>{t}</li>)}
        </ul>
      ))}
    </div>
  );
}

const cli: Record<string, string> = {
  "scan Sketchpad": "Sketchpad  (sample output)\n[✓] Certain      Sketchpad.app\n[✓] Exact match  Caches, Logs\n[ ] Likely       Preferences\n[ ] Unsure       Application Support\n[—] Kept         Group container (shared)",
  leftovers: "com.example.oldnotes  (sample output)\n[ ] Caches        96 MB\n[ ] Saved state    3 MB\nNothing is ticked. Nothing was moved.",
  doctor: "Sample output\nhistory + backup   ok\n~/Library/Containers   readable\n~/.Trash           grant Full Disk Access to read",
};

function Terminal() {
  const [cmd, setCmd] = useState("scan Sketchpad");
  return (
    <div className="win p-5 text-left font-mono text-xs sm:text-sm w-full" style={{ background: "#071024", color: "#d6e6ff", minHeight: "20rem" }}>
      <div className="lights mb-4"><i /><i /><i /></div>
      <div className="flex flex-wrap gap-2 mb-4">
        {Object.keys(cli).map((c) => (
          <button key={c} type="button" aria-pressed={c === cmd} onClick={() => setCmd(c)} className="px-3 py-1 rounded-full" style={{ background: c === cmd ? "#ececec" : "#ffffff18", color: c === cmd ? "#161616" : "inherit" }}>{c.split(" ")[0]}</button>
        ))}
      </div>
      <p style={{ color: "#6ee7b7" }}>$ banish-cli {cmd}</p>
      <pre key={cmd} className="rise mt-2 overflow-x-auto leading-7">{cli[cmd]}</pre>
    </div>
  );
}

const features: { icon: IconName; title: string; body: string; shot: string }[] = [
  { icon: "file", title: "Every file, with a reason", shot: "review", body: "The app, caches, logs, preferences, containers, Application Support, saved state, web data and launch agents, each grouped, sized and labelled with how sure Banish is." },
  { icon: "ghost", title: "Finds leftovers", shot: "left", body: "Files whose app is already gone, grouped by bundle ID or developer. Nothing is ticked for you, and apps installed outside Applications are never called leftovers." },
  { icon: "undo", title: "Undo that survives relaunch", shot: "gone", body: "Everything goes to the Trash and is written to a local history file first. Put Back (⌘Z or per item) restores without overwriting anything." },
  { icon: "broom", title: "Clear caches or reset an app", shot: "review", body: "Keep the app and clear only caches and logs named exactly for it, or reset it. Running apps are refused and every move is recorded in History." },
  { icon: "shield", title: "Keeps what is shared", shot: "review", body: "Files of other installed apps, shared group containers and data used by a second copy stay put, with the reason shown. Protect any app or file yourself." },
  { icon: "term", title: "Read-only command line", shot: "cli", body: "banish-cli prints the same facts with --json, filters, documented exit codes and shell completions. It never moves, deletes or writes anything." },
];

export function Features({ dark, openGallery }: { dark: boolean; openGallery: (i: number) => void }) {
  const [open, setOpen] = useState(0);
  const shot = features[open].shot;
  const img = shot === "left" ? leftovers : shot === "gone" ? removed : dark ? reviewDark : reviewLight;
  return (
    <section id="features" className="section" aria-labelledby="features-title">
      <div className="wrap grid lg:grid-cols-[1fr_1.05fr] gap-12 items-center">
        <Reveal>
          <h2 id="features-title" className="title">Inside Banish</h2>
          <div className="mt-8 border-t border-(--line)">
            {features.map((f, i) => (
              <div key={f.title} className={`fold ${i === open ? "open" : ""}`}>
                <button type="button" aria-expanded={i === open} onClick={() => setOpen(i)}><Icon n={f.icon} s={22} />{f.title}</button>
                <div className="fold-body" inert={i !== open}><div><p className="pl-9 pb-4">{f.body}</p></div></div>
              </div>
            ))}
          </div>
          <p className="mt-6"><a className="link" href={`${REPO}#what-it-does`}>Explore all capabilities →</a></p>
        </Reveal>
        <Reveal className="min-w-0" delay={0.1}>
          <div className="stage">
            <span className="blob" style={{ inset: "10% 20% 30% 5%", background: "#3d84ff" }} />
            <span className="blob" style={{ inset: "40% 5% 5% 35%", background: "#8de3ff", animationDelay: "-5s" }} />
            <div key={open} className="rise">
              {shot === "cli" ? (
                <Terminal />
              ) : (
                <button type="button" className="preview-window glass" onClick={() => openGallery(shot === "left" ? 1 : shot === "gone" ? 2 : 0)} aria-label="Enlarge screenshot">
                  <img src={img} width={1600} height={1056} alt={features[open].title} />
                </button>
              )}
            </div>
          </div>
          <p className="text-sm text-(--muted) text-center mt-2">Development build, rendered with example apps and files.</p>
        </Reveal>
      </div>
    </section>
  );
}

function Count({ to, prefix = "" }: { to: number; prefix?: string }) {
  const [v, setV] = useState(0);
  const ref = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    let raf = 0;
    const io = new IntersectionObserver(([e]) => {
      if (!e.isIntersecting) return;
      io.disconnect();
      const t0 = performance.now();
      const tick = (t: number) => {
        const p = Math.min(1, Math.max(0, (t - t0) / 1100));
        setV(Math.round(to * (1 - (1 - p) ** 3)));
        if (p < 1) raf = requestAnimationFrame(tick);
      };
      raf = requestAnimationFrame(tick);
    });
    if (ref.current) io.observe(ref.current);
    return () => { io.disconnect(); cancelAnimationFrame(raf); };
  }, [to]);
  return <span ref={ref}>{prefix}{v}</span>;
}

export function Stats() {
  const stats = [
    { to: 0, text: "Network requests. Banish works offline." },
    { to: 0, text: "Accounts, analytics or telemetry." },
    { to: 5, text: "Languages: English, Spanish, German, French and Japanese." },
    { to: 0, prefix: "$", text: "Free and open source under the MIT licence." },
  ];
  return (
    <section aria-label="Banish in numbers" className="border-y border-(--line) py-16">
      <div className="wrap grid grid-cols-2 lg:grid-cols-4 gap-8">
        {stats.map((s, i) => (
          <Reveal key={s.text} delay={i * 0.08}>
            <p className="stat-num"><Count to={s.to} prefix={s.prefix} /></p>
            <p className="mt-3 text-(--muted)">{s.text}</p>
          </Reveal>
        ))}
      </div>
    </section>
  );
}

const Yes = () => <span role="img" aria-label="Yes" className="inline-grid text-(--blue)"><Icon n="check" s={20} /></span>;
const No = () => <span role="img" aria-label="Not available" className="inline-grid text-(--muted)"><Icon n="dash" s={20} /></span>;

export function Matrix() {
  const rows: [string, boolean | string, boolean | string][] = [
    ["List apps and their facts", true, true],
    ["Scan with a reason for each file", true, true],
    ["Find leftovers", true, true],
    ["Read History", true, true],
    ["Machine-readable output", "Export JSON, CSV, HTML", "--json"],
    ["Move to Trash", true, false],
    ["Put Back", true, false],
    ["Reset App, Clear Caches & Logs", true, false],
    ["Health check (doctor) and shell completions", false, true],
  ];
  const cell = (v: boolean | string) => (typeof v === "string" ? <span className="text-sm text-(--muted)">{v}</span> : v ? <Yes /> : <No />);
  return (
    <section id="surfaces" className="section" aria-labelledby="surfaces-title">
      <div className="wrap center">
        <Reveal>
          <h2 id="surfaces-title" className="title">One core, two ways in.</h2>
          <p className="intro">The app and <code>banish-cli</code> share the same matching core written in Swift. The command line only reads. Removing and restoring happen in the app.</p>
        </Reveal>
        <Reveal>
          <div className="matrix-wrap">
            <table className="matrix">
              <thead><tr><th scope="col"><span className="sr-only">Feature</span></th><th scope="col">Banish app</th><th scope="col">banish-cli</th></tr></thead>
              <tbody>{rows.map(([h, a, b]) => <tr key={h}><th scope="row">{h}</th><td>{cell(a)}</td><td>{cell(b)}</td></tr>)}</tbody>
            </table>
          </div>
        </Reveal>
      </div>
    </section>
  );
}

const compare = [
  ["Removes the app bundle", "Yes", "Yes"],
  ["Shows support files, each with a reason and certainty", "Yes, and you choose what to tick", "Only the app bundle"],
  ["Finds leftovers of apps already gone", "Yes, nothing preselected", "No"],
  ["Undo after removing", "Per item or whole batch, until the Trash is emptied", "Finder's Put Back for the app"],
  ["Clears caches or resets data, app stays installed", "Yes, recorded in History", "No"],
  ["Restores part of a removal, or to another folder", "Yes, never overwrites", "No"],
  ["Permanently deletes anything", "No, Trash only", "No, Trash"],
  ["Asks for an administrator password", "Never", "No"],
  ["Network access, accounts or telemetry", "None", "None by this action"],
  ["Source code", "Public, MIT licence", "Built into macOS"],
  ["Price", "Free", "Included with macOS"],
];

export function Compare() {
  return (
    <section id="compare" className="section pt-0!" aria-labelledby="compare-title">
      <div className="wrap center">
        <Reveal>
          <h2 id="compare-title" className="title">More than dragging to the Trash.</h2>
          <p className="intro">Finder moves the app. Banish shows you what it leaves behind, and says plainly what it will not touch.</p>
        </Reveal>
        <Reveal>
          <div className="matrix-wrap" tabIndex={0} role="region" aria-label="Feature comparison">
            <table className="matrix">
              <thead><tr><th scope="col"><span className="sr-only">Capability</span></th><th scope="col">Dragging to the Trash</th><th scope="col" className="hl"><span className="inline-flex items-center gap-2"><img src={logo} alt="" width={22} height={22} />Banish</span></th></tr></thead>
              <tbody>{compare.map(([h, b, f]) => <tr key={h}><th scope="row">{h}</th><td className="text-(--muted)">{f}</td><td className="hl">{b}</td></tr>)}</tbody>
            </table>
          </div>
          <p className="mt-5 text-(--muted)">System extensions, vendor uninstallers, package receipts and admin-only items are listed as notes and left alone.</p>
        </Reveal>
      </div>
    </section>
  );
}

const tabs = ["Download", "Verify", "Build"];

export function Download({ onDownload }: { onDownload: () => void }) {
  const [tab, setTab] = useState(0);
  return (
    <section id="download" className="section border-t border-(--line)" aria-labelledby="download-title">
      <div className="wrap center" style={{ maxWidth: "52rem" }}>
        <Reveal>
          <img src={logo} alt="" width={96} height={96} className="mx-auto mb-5 hover:-rotate-12 hover:scale-110 transition-transform duration-500" />
          <h2 id="download-title" className="title">Download Banish</h2>
          <p className="intro">Free for macOS 14 or later, on Apple silicon and Intel. Public beta {VERSION}.</p>
          <div className="seg mt-8" style={{ "--n": tabs.length, "--at": tab } as CSSProperties}>
            <i className="glass" aria-hidden />
            {tabs.map((t, i) => <button key={t} type="button" aria-pressed={i === tab} onClick={() => setTab(i)}>{t}</button>)}
          </div>
        </Reveal>
        <div key={tab} className="panel rise mt-6 text-left">
          {tab === 0 && (
            <>
              <h3 className="text-2xl font-semibold">Download and open</h3>
              <ol className="mt-3 list-decimal pl-5 text-(--muted) space-y-1">
                <li>Download the ZIP, unzip it and move Banish to Applications.</li>
                <li>Banish is ad-hoc signed, not notarized, so macOS blocks the first launch.</li>
                <li>Open System Settings → Privacy &amp; Security and choose <b>Open Anyway</b>.</li>
              </ol>
              <div className="flex flex-wrap gap-3 mt-5">
                <a className="btn btn-solid" href={ZIP} onClick={onDownload}><Icon n="down" />Download ZIP</a>
                <a className="btn glass" href={RELEASE}>Release notes</a>
              </div>
            </>
          )}
          {tab === 1 && (
            <>
              <h3 className="text-2xl font-semibold">Check what you downloaded</h3>
              <p className="mt-2 text-(--muted)">Put the <a className="link" href={SHA}>SHA-256 checksum file</a> next to the ZIP, then run this in that folder.</p>
              <Code text={`shasum -a 256 -c Banish-${VERSION}.zip.sha256`} />
            </>
          )}
          {tab === 2 && (
            <>
              <h3 className="text-2xl font-semibold">Build from source</h3>
              <p className="mt-2 text-(--muted)">Needs a Swift 6 toolchain (Xcode 16+ or the Command Line Tools). The main branch may be ahead of the beta.</p>
              <Code text={"git clone https://github.com/macshed/banish\ncd banish\nswift test\n./Scripts/build-app.sh"} />
            </>
          )}
        </div>
        <p className="mt-5 text-sm text-(--muted)">Banish is pre-release. Automated tests use example apps and a test Trash, and the manual real-app checks are still unverified. Keep a backup and review the list before confirming. <a className="link" href={doc("QA.md")}>Read QA.md</a></p>
      </div>
    </section>
  );
}

export function Privacy() {
  const local = [
    ["history.json", "What moved, so it can be put back (with a backup copy)"],
    ["size-cache.json", "Measured sizes, so lists load faster"],
    ["protected.json", "Apps and files you told Banish to leave alone"],
    ["Local preferences", "Welcome screen, notifications, sort and filter choices"],
  ];
  const limits = ["Trash only. Banish never deletes permanently.", "No administrator password, sudo or privileged helper.", "Fixed allowlist of folders. Documents, Desktop, Downloads and Keychains are never touched.", "No symlinks, hard-linked files or cross-volume moves. Each item is pinned by inode.", "Put Back refuses an occupied destination.", "Full Disk Access is optional."];
  return (
    <section id="privacy" className="scene section" aria-labelledby="privacy-title">
      <img src={coast} alt="" loading="lazy" />
      <div className="wrap grid lg:grid-cols-[.8fr_1fr] gap-10 items-start">
        <Reveal className="lg:sticky lg:top-28">
          <h2 id="privacy-title" className="title">Your files stay yours.</h2>
          <p className="mt-5 text-lg opacity-85">No accounts, analytics, ads, telemetry, crash reporting or update checks. Banish has no networking code.</p>
          <p className="mt-6 flex gap-5"><a className="underline underline-offset-4" href={doc("PRIVACY.md")}>Privacy notes</a><a className="underline underline-offset-4" href={doc("docs/MATCHING.md")}>Matching rules</a></p>
        </Reveal>
        <div className="space-y-5">
          <Reveal>
            <div className="glass rounded-3xl p-6 sm:p-8">
              <h3 className="text-2xl font-semibold mb-3">What is stored on your Mac?</h3>
              <ul>{local.map(([a, b]) => <li key={a} className="py-3 border-b border-white/15 last:border-0"><b className="font-mono text-sm">{a}</b><p className="opacity-75 text-sm">{b}</p></li>)}</ul>
              <p className="text-sm opacity-75 mt-2">In ~/Library/Application Support/Banish. Exports are written only where you choose.</p>
            </div>
          </Reveal>
          <Reveal>
            <div className="glass rounded-3xl p-6 sm:p-8">
              <h3 className="text-2xl font-semibold mb-3">Limits on what can move</h3>
              <ul className="space-y-3">{limits.map((l) => <li key={l} className="flex gap-3"><Icon n="shield" className="mt-1 text-[#8fc3ff]" />{l}</li>)}</ul>
            </div>
          </Reveal>
        </div>
      </div>
    </section>
  );
}

export function Feedback() {
  return (
    <section id="feedback" className="section" aria-labelledby="feedback-title">
      <div className="wrap center">
        <Reveal>
          <p className="eyebrow">Built in the open</p>
          <h2 id="feedback-title" className="title">Help shape Banish.</h2>
          <p className="intro">Report a missed leftover or a wrong match on GitHub. Include the Banish version and the reason shown for the file.</p>
          <div className="flex flex-wrap justify-center gap-3 mt-8">
            <a className="btn btn-solid" href={`${REPO}/issues/new/choose`}>Report a bug</a>
            <a className="btn glass" href={`${REPO}/issues/new/choose`}>Suggest a rule</a>
            <a className="btn glass" href={doc("CONTRIBUTING.md")}>Contribute</a>
          </div>
        </Reveal>
      </div>
    </section>
  );
}

const faqs: [string, string][] = [
  ["Is Banish free and open source?", "Yes. Banish is free under the MIT licence, and the full source is on GitHub. No account, subscription, upsell or ads."],
  ["Does Banish permanently delete anything?", "No. Removed items go to the Trash through macOS, and there is no option to skip the Trash. Empty the Trash in Finder when you are ready."],
  ["Can I undo a removal?", "Yes. Put Back (⌘Z, per item, or Put Back All) restores items to their original path, even after relaunching, as long as the Trash has not been emptied. It never overwrites a file that is there now."],
  ["Can I clear an app's data without uninstalling it?", "Yes. Clear Caches & Logs offers only caches and logs named exactly for the app. Reset App also moves saved state and web data, with Preferences and Application Support only when you tick them."],
  ["Does it need Full Disk Access or an administrator password?", "An administrator password is never requested. Full Disk Access is optional. With it, macOS lets Banish verify sandbox containers and read the Trash."],
  ["Why does macOS warn me when I first open Banish?", "Release builds are ad-hoc signed and not notarized yet. Use Open Anyway in System Settings → Privacy & Security, after comparing the download with its .sha256 checksum."],
  ["Which apps can Banish remove?", "Apps in /Applications or ~/Applications, including one folder deep. Apps that are part of macOS and Banish itself are protected."],
  ["What about Homebrew apps?", "Banish labels them and lets you filter by them, but it does not run brew. Prefer brew uninstall --cask for a cask-installed app."],
  ["Is it safe to use today?", "Banish is pre-release. The manual walkthrough on real apps and the real Trash has not been verified yet. Keep a backup and read the list before confirming."],
];

export function Faq() {
  return (
    <section id="faq" className="section pt-0!" aria-labelledby="faq-title">
      <div className="wrap faq grid lg:grid-cols-[.62fr_1fr] gap-10">
        <Reveal>
          <h2 id="faq-title" className="title">Frequently asked questions</h2>
          <p className="mt-6"><a className="link" href={`${REPO}/issues`}>Get help on GitHub →</a></p>
        </Reveal>
        <Reveal>
          <div className="border-t border-(--line)">
            {faqs.map(([q, a]) => (
              <details key={q} name="faq"><summary>{q}<Icon n="plus" /></summary><p>{a}</p></details>
            ))}
          </div>
        </Reveal>
      </div>
    </section>
  );
}

export function Closing() {
  return (
    <section aria-labelledby="closing-title" className="scene grid place-items-center text-center" style={{ minHeight: "min(48rem, 90vh)" }}>
      <img src={coast} alt="" loading="lazy" />
      <Reveal className="wrap py-24">
        <div className="glass inline-block rounded-[2.5rem] px-6 py-10 sm:px-16">
          <img src={logo} alt="" width={84} height={84} className="mx-auto mb-5" />
          <h2 id="closing-title" className="title">A cleaner Mac, with a way back.</h2>
          <p className="mt-4 text-lg opacity-85">Free and open source. Nothing leaves your Mac.</p>
          <a href="#download" className="btn btn-solid mt-8">Download Banish <Icon n="down" /></a>
        </div>
      </Reveal>
    </section>
  );
}

const steps = [
  { at: 0, title: "Installed", text: "Sketchpad and its files sit in their usual places." },
  { at: 20, title: "Review", text: "Banish lists the footprint and gives a reason for each item." },
  { at: 40, title: "History first", text: "Each ticked item is recorded before it moves." },
  { at: 60, title: "In the Trash", text: "Only the ticked items moved. Preferences stayed." },
  { at: 85, title: "Put Back", text: "Everything returns to its original path. Nothing is overwritten." },
];
const chips = [["Sketchpad.app", true], ["Caches", true], ["Logs", true], ["Preferences", false]] as const;

export function Rewind() {
  const [v, setV] = useState(60);
  const [playing, setPlaying] = useState(false);
  const step = [...steps].reverse().find((s) => v >= s.at)!;
  useEffect(() => {
    if (!playing) return;
    const t = setInterval(() => setV((x) => Math.min(100, x + 1)), 60);
    return () => clearInterval(t);
  }, [playing]);
  useEffect(() => { if (v >= 100) setPlaying(false); }, [v]);
  const moved = (i: number) => v >= 47 + i * 5 && v < 85 + i * 4;
  return (
    <section id="rewind" className="section" aria-labelledby="rewind-title">
      <span id="how" className="anchor-alias" aria-hidden />
      <div className="wrap center" style={{ maxWidth: "56rem" }}>
        <Reveal>
          <p className="eyebrow"><i />Rewind a removal</p>
          <h2 id="rewind-title" className="title">Nothing is a one-way door.</h2>
          <p className="intro">Drag through a sample removal, forwards and back. Put Back works until you empty the Trash.</p>
        </Reveal>
        <Reveal>
          <div className="panel mt-10 text-left">
            <div aria-live="polite" className="min-h-20"><h3 className="text-2xl font-semibold">{step.title}</h3><p className="text-(--muted)">{step.text}</p></div>
            <div className="grid grid-cols-2 gap-3 my-5">
              {["Library", "Trash"].map((side, s) => (
                <div key={side} className="rounded-2xl border border-dashed border-(--line) p-3 min-h-56 bg-(--paper)">
                  <p className="flex items-center gap-2 text-sm font-bold mb-2"><Icon n={s ? "trash" : "file"} s={15} />{side}</p>
                  {chips.map(([name, ticked], i) => {
                    const inTrash = ticked && moved(i);
                    return inTrash === (s === 1) ? (
                      <p key={name} className="rise flex items-center justify-between gap-1 rounded-xl bg-(--tint) px-2 sm:px-3 py-2 mb-2 text-xs sm:text-sm font-medium">
                        {name}
                        {v >= 20 && v < 85 && !s && <span className={`tag ${ticked ? "" : "unsure"}`}>{ticked ? "✓" : "stays"}</span>}
                      </p>
                    ) : null;
                  })}
                </div>
              ))}
            </div>
            <input type="range" className="scrub" min={0} max={100} value={v} aria-label="Removal timeline" aria-valuetext={step.title} style={{ "--p": `${v}%` } as CSSProperties} onChange={(e) => { setPlaying(false); setV(+e.target.value); }} />
            <div className="flex justify-between items-center mt-4 gap-3">
              <button type="button" className="btn btn-solid btn-sm" onClick={() => { if (!playing && v >= 100) setV(0); setPlaying(!playing); }}>{playing ? "Pause" : "Play"}</button>
              <span className="text-sm text-(--muted)">Illustration with made-up data.</span>
            </div>
          </div>
        </Reveal>
      </div>
    </section>
  );
}

export function Footer() {
  const cols: [string, [string, string][]][] = [
    ["Product", [["Try the demo", "#demo"], ["Features", "#features"], ["Download", "#download"], ["Releases", `${REPO}/releases`], ["Changelog", doc("CHANGELOG.md")]]],
    ["Guides", [["Matching rules", doc("docs/MATCHING.md")], ["Recovery", doc("docs/RECOVERY.md")], ["Troubleshooting", doc("docs/TROUBLESHOOTING.md")], ["FAQ", doc("docs/FAQ.md")]]],
    ["Project", [["GitHub", REPO], ["Architecture", doc("docs/ARCHITECTURE.md")], ["Roadmap", doc("docs/ROADMAP.md")], ["Contributing", doc("CONTRIBUTING.md")]]],
    ["Support", [["Report a problem", `${REPO}/issues/new/choose`], ["Security", doc("SECURITY.md")], ["Privacy", doc("PRIVACY.md")]]],
  ];
  return (
    <footer id="docs" className="bg-(--surface) py-16">
      <div className="wrap grid grid-cols-2 lg:grid-cols-[1.4fr_repeat(4,1fr)] gap-10">
        <div className="col-span-2 lg:col-span-1 text-sm text-(--muted) space-y-2">
          <div className="text-(--ink)"><Brand /></div>
          <p>The Mac uninstaller you can undo.</p>
          <p><a className="link" href={doc("LICENSE")}>MIT licence</a></p>
          <p>© 2026 Banish contributors</p>
        </div>
        {cols.map(([h, ls]) => (
          <div key={h}>
            <h2 className="font-bold mb-3">{h}</h2>
            <ul className="space-y-2 text-(--muted) text-sm">{ls.map(([l, u]) => <li key={l}><a className="hover:text-(--blue)" href={u}>{l}</a></li>)}</ul>
          </div>
        ))}
      </div>
    </footer>
  );
}
