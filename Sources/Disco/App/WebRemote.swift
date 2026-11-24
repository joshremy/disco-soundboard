import Foundation

/// A self-contained page served at http://<mac>:<port>/ — a soundboard remote for any
/// phone, tablet or browser on the same network, with Grid and Keyboard views.
/// Tuned for iPad: no double-tap / pinch zoom, no text selection, instant taps, and it
/// can be added to the Home Screen as a full-screen app.
enum WebRemote {
    static let page = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="Disco">
<meta name="theme-color" content="#0d0b14">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="icon" type="image/png" href="/icon-192.png">
<title>Disco Remote</title>
<style>
  :root { color-scheme: dark; --bg:#0d0b14; --text:#f5f3ff; --muted:#a39db9; --line:rgba(255,255,255,.08);
          --stop:#e5484d; --accent:#fa5ccc; --live:#3dd68c; }
  * { box-sizing: border-box; }
  @font-face { font-family: "Material Symbols Rounded"; src: url("/fonts/MaterialSymbolsRounded.ttf") format("truetype"); font-display: block; }
  .mi { font-family: "Material Symbols Rounded"; font-weight: normal; font-style: normal; line-height: 1; letter-spacing: normal;
        text-transform: none; white-space: nowrap; direction: ltr; font-feature-settings: "liga"; -webkit-font-feature-settings: "liga";
        font-variation-settings: "FILL" 1; -webkit-font-smoothing: antialiased; }
  .ic { display:block; line-height:1; margin-bottom:4px; }
  /* Material icons are words until the font arrives — keep them hidden (and one icon wide) till then. */
  .ic.mi { width:1em; overflow:hidden; visibility:hidden; }
  body.icons-ready .ic.mi { visibility:visible; }
  /* No double-tap zoom, text selection or long-press callouts — fast taps just tap. */
  html, body { touch-action: manipulation; -webkit-user-select: none; user-select: none;
               -webkit-touch-callout: none; -webkit-tap-highlight-color: transparent; }
  body { margin:0; min-height:100vh; font:15px/1.3 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", sans-serif;
         background:var(--bg); color:var(--text); -webkit-font-smoothing:antialiased; }
  /* A faint wash of the logo's purple and pink behind everything. */
  body::before { content:""; position:fixed; inset:0; z-index:-1; pointer-events:none;
                 background: radial-gradient(900px 520px at 10% -12%, rgba(124,77,255,.17), transparent 70%),
                             radial-gradient(760px 440px at 100% -8%, rgba(250,92,204,.08), transparent 70%); }
  button { touch-action: manipulation; font: inherit; cursor: pointer; }
  svg { display:block; flex:none; }

  /* Header */
  header { position:sticky; top:0; z-index:10; display:grid; grid-template-columns:minmax(0,1fr) auto minmax(0,1fr);
           align-items:center; gap:16px;
           padding: calc(env(safe-area-inset-top) + 12px) calc(env(safe-area-inset-right) + 20px) 12px calc(env(safe-area-inset-left) + 20px);
           background:rgba(15,13,24,.72); backdrop-filter:saturate(170%) blur(20px); -webkit-backdrop-filter:saturate(170%) blur(20px);
           border-bottom:1px solid var(--line); }
  .brand { display:flex; align-items:center; gap:11px; min-width:0; }
  .logo { width:38px; height:38px; border-radius:10px; flex:none;
          box-shadow: 0 4px 14px rgba(91,40,180,.45), 0 0 0 1px rgba(255,255,255,.12); }
  .wordmark { display:flex; flex-direction:column; line-height:1.1; min-width:0; }
  .wordmark b { font-size:19px; font-weight:700; letter-spacing:-.01em; }
  /* The open profile, under the wordmark — a picker when there's more than one. */
  .wordmark select { -webkit-appearance:none; appearance:none; border:0; margin:0; padding:1px 15px 1px 0; min-width:0; max-width:min(190px, 100%);
                     background:transparent no-repeat right center / 9px 6px; color:var(--muted); font-family:inherit; font-size:12.5px;
                     font-weight:500; letter-spacing:.01em; text-overflow:ellipsis; white-space:nowrap; overflow:hidden; cursor:pointer;
                     background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 9 6'%3E%3Cpath d='M1 1l3.5 3.5L8 1' fill='none' stroke='%23a39db9' stroke-width='1.6' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E"); }
  .wordmark select:disabled { background-image:none; padding-right:0; cursor:default; opacity:1; color:var(--muted); }
  .wordmark select:focus-visible { outline:2px solid var(--accent); outline-offset:2px; border-radius:4px; }
  .toggle { display:flex; gap:2px; padding:3px; border-radius:12px; background:rgba(255,255,255,.06);
            box-shadow: inset 0 0 0 1px rgba(255,255,255,.06); }
  .toggle button { display:flex; align-items:center; gap:7px; border:0; border-radius:9px; padding:7px 16px; background:transparent;
                   color:var(--muted); font-size:14px; font-weight:600; transition: background .15s, color .15s; }
  .toggle button.on { background:rgba(255,255,255,.14); color:#fff;
                      box-shadow: 0 1px 3px rgba(0,0,0,.35), inset 0 1px 0 rgba(255,255,255,.08); }
  .actions { display:flex; align-items:center; justify-content:flex-end; gap:12px; min-width:0; }
  .pill { display:flex; align-items:center; gap:8px; min-width:0; padding:7px 13px; border-radius:999px;
          background:rgba(255,255,255,.05); box-shadow: inset 0 0 0 1px rgba(255,255,255,.06);
          color:var(--muted); font-size:13px; font-weight:500; font-variant-numeric:tabular-nums; }
  .pill span { white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .pill i { flex:none; width:8px; height:8px; border-radius:50%; background:#6b6680; }
  .pill.live i { background:var(--live); box-shadow:0 0 0 3px rgba(61,214,140,.16); }
  .pill.playing { color:#fff; }
  .pill.playing i { background:var(--accent); animation: pulse 1.2s ease-in-out infinite; }
  .pill.off i { background:var(--stop); }
  @keyframes pulse { 0%,100% { box-shadow:0 0 0 0 rgba(250,92,204,.55); } 50% { box-shadow:0 0 0 5px rgba(250,92,204,0); } }
  #stop { display:flex; align-items:center; gap:8px; flex:none; border:0; border-radius:12px; padding:10px 18px;
          font-size:15px; font-weight:700; color:#fff; background:linear-gradient(180deg, #f2585d, #d8393f);
          box-shadow: 0 4px 14px rgba(229,72,77,.35), inset 0 1px 0 rgba(255,255,255,.22); transition: transform .08s; }
  #stop:active { transform:scale(.96); }

  main { padding: 22px calc(env(safe-area-inset-right) + 20px) calc(env(safe-area-inset-bottom) + 28px) calc(env(safe-area-inset-left) + 20px); }

  /* Grid */
  #grid { display:grid; gap:14px; grid-template-columns:repeat(var(--cols,4), minmax(0,1fr)); }
  @media (max-width: 700px) { #grid { grid-template-columns:repeat(min(var(--cols,4), 4), minmax(0,1fr)); gap:12px; } }
  @media (max-width: 420px) { #grid { grid-template-columns:repeat(2, minmax(0,1fr)); } }
  .pad { --c:#5c6378; position:relative; aspect-ratio:1.35; border:0; border-radius:18px; padding:12px; text-align:left; color:#fff;
         display:flex; flex-direction:column; justify-content:flex-end; overflow:hidden; container-type:inline-size;
         box-shadow: 0 1px 2px rgba(0,0,0,.4), 0 10px 22px -8px rgba(0,0,0,.55),
                     inset 0 1px 0 rgba(255,255,255,.22), inset 0 0 0 1px rgba(255,255,255,.06);
         transition: transform .08s, box-shadow .2s; }
  .pad:active:not(.empty) { transform:scale(.965); }
  /* A pad's icon sits centred in the space above the name, sized to the pad. */
  .pad .pic { flex:1; min-height:0; display:flex; align-items:center; justify-content:center; padding-top:16px; }
  .pad .pic .ic { margin:0; font-size:32px; font-size:clamp(20px, 25cqw, 56px); filter:drop-shadow(0 2px 4px rgba(0,0,0,.22)); }
  .pad .name { font-size:15px; font-size:clamp(13px, 9cqw, 17px); font-weight:650; line-height:1.15; letter-spacing:-.005em;
               text-shadow:0 1px 2px rgba(0,0,0,.22);
               display:-webkit-box; -webkit-line-clamp:3; -webkit-box-orient:vertical; overflow:hidden; }
  .pad.has-icon .name { -webkit-line-clamp:1; }
  /* On pads too small for a centred icon (see fitPads), it sits before the name instead. */
  .pad .nic { display:none; }
  .pad.tight .pic { display:none; }
  .pad.tight .nic { display:inline; margin-right:.3em; }
  .pad.tight .name { -webkit-line-clamp:2; font-size:13px; font-size:clamp(11px, 8.5cqw, 15px); }
  .pad.tight .nic .ic { display:inline; font-size:1.1em; margin:0; }
  .pad .meta { position:absolute; top:10px; left:12px; right:12px; display:flex; justify-content:space-between; align-items:center;
               font-size:11px; font-weight:600; font-variant-numeric:tabular-nums; }
  .pad .num { opacity:.6; }
  .badge { background:rgba(0,0,0,.22); border-radius:6px; padding:2px 7px; box-shadow: inset 0 0 0 1px rgba(255,255,255,.12); }
  .pad.empty { background:rgba(255,255,255,.022); box-shadow: inset 0 0 0 1px rgba(255,255,255,.05); cursor:default; }
  .dark { color:#16131c !important; }
  .dark .name { text-shadow:none; }
  .dark .badge { background:rgba(255,255,255,.3); box-shadow: inset 0 0 0 1px rgba(0,0,0,.08); }

  /* Keyboard */
  #keyboard { overflow-x:auto; -webkit-overflow-scrolling:touch; padding:2px 2px 24px; }
  .kb { position:relative; margin:0 auto; border-radius:20px; background:linear-gradient(180deg, #17151f, #0f0e16);
        box-shadow: 0 24px 60px -14px rgba(0,0,0,.75), 0 0 0 1px rgba(255,255,255,.06), inset 0 1px 0 rgba(255,255,255,.05); }
  .key { --c:transparent; position:absolute; border:0; padding:4px 5px; color:rgba(255,255,255,.72); font-weight:500;
         background:linear-gradient(180deg, #32304a, #29273c); text-align:left; overflow:hidden;
         display:flex; flex-direction:column; justify-content:flex-start; line-height:1.05;
         box-shadow: 0 2px 3px rgba(0,0,0,.55), inset 0 1px 0 rgba(255,255,255,.07); transition: transform .06s, box-shadow .06s; }
  .key:active:not(:disabled) { transform:scale(.94); box-shadow: 0 1px 1px rgba(0,0,0,.35); }
  .key:disabled { cursor:default; }
  .key.mod { background:linear-gradient(180deg, #221f2e, #1c1a27); color:rgba(255,255,255,.3); }
  .key.stop { background:linear-gradient(180deg, #f0565b, #d23a40); color:#fff; font-weight:600;
              box-shadow: 0 2px 4px rgba(0,0,0,.5), inset 0 1px 0 rgba(255,255,255,.2); }
  .key.sound { color:#fff; font-weight:700; box-shadow: 0 2px 4px rgba(0,0,0,.5), inset 0 1px 0 rgba(255,255,255,.22); }
  /* A sound key's icon and name, scaled in fitKeys() so both always fit inside the key. */
  .key .nm { flex:1; min-height:0; display:flex; align-items:center; justify-content:center; overflow:hidden; margin:0 -2px; }
  .key .fit { display:flex; flex-direction:column; align-items:center; max-width:100%; text-align:center; font-weight:650; }
  .key .nt { display:-webkit-box; -webkit-box-orient:vertical; max-width:100%; overflow:hidden; text-overflow:ellipsis;
             word-break:normal; overflow-wrap:normal; }
  .key.stop .nt, .key .nt.one { display:block; white-space:nowrap; }
  .key .ic { margin:0 0 .08em; line-height:1.12; }
  .key.stop .nm { align-items:flex-end; justify-content:flex-end; }
  .key.stop .fit { align-items:flex-end; text-align:right; font-weight:800; letter-spacing:.02em; }

  /* Playing: white ring, a glow in the button's colour, and a progress line along the bottom. */
  .pad.playing, .key.playing { box-shadow: 0 0 0 2.5px #fff, 0 0 26px -2px var(--c), 0 10px 22px -8px rgba(0,0,0,.6),
                                           inset 0 1px 0 rgba(255,255,255,.25); z-index:1; }
  .playing::after { content:""; position:absolute; left:12px; right:12px; bottom:6px; height:3px; border-radius:2px;
                    background:linear-gradient(90deg, currentColor var(--p,0%), rgba(255,255,255,.28) var(--p,0%)); }
  .key.playing::after { left:5px; right:5px; bottom:3px; }

  /* Empty / first run */
  #empty { display:none; flex-direction:column; align-items:center; text-align:center; padding:12vh 24px 40px; }
  #empty img { width:84px; height:84px; border-radius:20px; margin-bottom:22px;
               box-shadow: 0 14px 34px rgba(91,40,180,.45), 0 0 0 1px rgba(255,255,255,.12); }
  #empty h2 { margin:0 0 8px; font-size:21px; font-weight:700; letter-spacing:-.01em; }
  #empty p { margin:0; max-width:320px; color:var(--muted); font-size:15px; line-height:1.45; }
  .hidden { display:none !important; }

  /* Narrower screens: drop secondary labels so everything fits on one line. */
  @media (max-width: 700px) { .pill span { display:none; } .pill { padding:10px; } }
  @media (max-width: 520px) {
    header { gap:10px; padding-left:calc(env(safe-area-inset-left) + 14px); padding-right:calc(env(safe-area-inset-right) + 14px); }
    .pill { display:none; }
    .toggle button { padding:8px 12px; }
    .toggle button span { display:none; }
    #stop { padding:10px 14px; }
    main { padding-left:calc(env(safe-area-inset-left) + 14px); padding-right:calc(env(safe-area-inset-right) + 14px); }
  }
  @media (max-width: 360px) { .wordmark { display:none; } }
</style>
</head>
<body>
<header>
  <div class="brand">
    <img class="logo" src="/icon-192.png" alt="Disco" width="38" height="38">
    <div class="wordmark"><b>Disco</b><select id="profile" aria-label="Profile" disabled><option>Remote</option></select></div>
  </div>
  <div class="toggle" role="tablist">
    <button id="tab-grid" role="tab" onclick="setView('grid')">
      <svg width="15" height="15" viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><rect x="1" y="1" width="6" height="6" rx="1.6"/><rect x="9" y="1" width="6" height="6" rx="1.6"/><rect x="1" y="9" width="6" height="6" rx="1.6"/><rect x="9" y="9" width="6" height="6" rx="1.6"/></svg>
      <span>Grid</span>
    </button>
    <button id="tab-keyboard" role="tab" onclick="setView('keyboard')">
      <svg width="18" height="15" viewBox="0 0 19 15" fill="currentColor" aria-hidden="true"><rect x="1" y="1.5" width="17" height="12" rx="2.6" fill="none" stroke="currentColor" stroke-width="1.6"/><rect x="4" y="4.6" width="2" height="2" rx=".5"/><rect x="8.5" y="4.6" width="2" height="2" rx=".5"/><rect x="13" y="4.6" width="2" height="2" rx=".5"/><rect x="5.5" y="8.6" width="8" height="2" rx=".8"/></svg>
      <span>Keyboard</span>
    </button>
  </div>
  <div class="actions">
    <div id="status" class="pill"><i></i><span id="status-text">Connecting…</span></div>
    <button id="stop">
      <svg width="12" height="12" viewBox="0 0 12 12" fill="currentColor" aria-hidden="true"><rect x="1" y="1" width="10" height="10" rx="2.2"/></svg>
      Stop All
    </button>
  </div>
</header>
<main>
  <div id="grid"></div>
  <div id="keyboard" class="hidden"></div>
  <div id="empty">
    <img src="/icon-192.png" alt="">
    <h2>No sounds yet</h2>
    <p>Add sounds in Disco on your Mac and they'll show up here.</p>
  </div>
</main>
<script>
const colors = { slate:"#5c6378", red:"#e33d45", orange:"#f28529", yellow:"#f5c933", green:"#45bd5c", mint:"#38ccb0",
  teal:"#299ec7", blue:"#3b75f2", indigo:"#6657e6", purple:"#a854e6", pink:"#ed52a3", brown:"#9e7352" };
const darkText = new Set(["yellow","mint"]);
let sounds = [], cols = 4, playing = {}, layout = null, revision = -1, loaded = false;
let view = (() => { try { return localStorage.getItem("discoView") || "grid"; } catch { return "grid"; } })();

// Pinch-zoom guard for iPad Safari (double-tap zoom is handled by touch-action above).
document.addEventListener("gesturestart", e => e.preventDefault());
document.addEventListener("dblclick", e => e.preventDefault(), { passive: false });

async function api(path) {
  const r = await fetch(path, { method: "POST", cache: "no-store" });
  return r.json();
}
function trigger(id) { api(`/api/sounds/${id}/trigger`).then(refresh); }
function stopAll() { api("/api/stop-all").then(refresh); }
function esc(t) { return String(t).replace(/[&<>"']/g, c => ({ "&":"&amp;", "<":"&lt;", ">":"&gt;", '"':"&quot;", "'":"&#39;" }[c])); }
function lines(t) { return esc(t).replace(/\n/g, "<br>"); }
// A button's icon: an emoji, or a Material Symbol drawn with the font Disco serves.
function iconHTML(icon, size) {
  if (!icon) return "";
  const cls = icon.type === "material" ? "ic mi" : "ic";
  const style = size ? ` style="font-size:${size}px"` : "";
  return `<span class="${cls}"${style}>${esc(icon.value)}</span>`;
}
// Mix a #rrggbb colour toward white (255) or black (0).
function mix(hex, target, t) {
  const n = parseInt(hex.slice(1), 16), m = c => Math.round(c + (target - c) * t);
  return `rgb(${m(n >> 16)},${m(n >> 8 & 255)},${m(n & 255)})`;
}
function paintColor(el, s) {
  const c = colors[s.color] || colors.slate;
  el.style.setProperty("--c", c);
  // A soft top sheen over a gentle diagonal gradient.
  el.style.background = `linear-gradient(180deg, rgba(255,255,255,.13), rgba(255,255,255,0) 46%),
    linear-gradient(155deg, ${mix(c, 255, .1)}, ${c} 48%, ${mix(c, 0, .26)})`;
  if (darkText.has(s.color)) el.classList.add("dark");
}

function setView(v) {
  view = v;
  try { localStorage.setItem("discoView", v); } catch {}
  for (const [id, on] of [["tab-grid", v === "grid"], ["tab-keyboard", v === "keyboard"]]) {
    const t = document.getElementById(id);
    t.classList.toggle("on", on);
    t.setAttribute("aria-selected", on);
  }
  render();
}

function render() {
  const none = loaded && !sounds.length;
  document.getElementById("grid").classList.toggle("hidden", none || view !== "grid");
  document.getElementById("keyboard").classList.toggle("hidden", none || view !== "keyboard");
  document.getElementById("empty").style.display = none ? "flex" : "none";
  if (view === "grid") renderGrid(); else renderKeyboard();
  paint();
}

function renderGrid() {
  const grid = document.getElementById("grid");
  grid.style.setProperty("--cols", cols);
  const max = sounds.reduce((m, s) => Math.max(m, s.pad || 0), 0);
  const cells = Math.max(cols, Math.ceil(max / cols) * cols);
  const byPad = {}; sounds.forEach(s => { if (s.pad) byPad[s.pad] = s; });
  grid.innerHTML = "";
  for (let i = 1; i <= cells; i++) {
    const s = byPad[i];
    const b = document.createElement("button");
    b.className = "pad" + (s ? (s.icon ? " has-icon" : "") : " empty");
    if (s) {
      paintColor(b, s);
      b.innerHTML = `<div class="meta"><span>${s.key ? `<span class="badge">${esc(s.key)}</span>` : ""}</span><span class="num">${s.pad}</span></div>${s.icon ? `<div class="pic">${iconHTML(s.icon)}</div>` : ""}<div class="name">${s.icon ? `<span class="nic">${iconHTML(s.icon)}</span>` : ""}${esc(s.name)}</div>`;
      b.onclick = () => trigger(s.id);
      b.dataset.id = s.id;
    } else {
      b.disabled = true;
    }
    grid.appendChild(b);
  }
  fitPads(grid);
}

// Size each pad's centred icon to the room above the name; on tiny pads move it beside the name.
function fitPads(root) {
  root.querySelectorAll(".pad.has-icon").forEach(pad => {
    const pic = pad.querySelector(".pic"), ic = pic.querySelector(".ic");
    const room = pic.clientHeight - parseFloat(getComputedStyle(pic).paddingTop);
    if (room < 16) { pad.classList.add("tight"); return; }
    const wanted = parseFloat(getComputedStyle(ic).fontSize);
    if (wanted > room * 0.95) ic.style.fontSize = (room * 0.95) + "px";
  });
}

function renderKeyboard() {
  const wrap = document.getElementById("keyboard");
  if (!layout) { wrap.textContent = "Loading keyboard…"; return; }
  const pad = 18;
  const cs = getComputedStyle(wrap);
  const inner = wrap.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
  const u = Math.max(30, (Math.max(320, inner) - pad * 2) / layout.width);   // scrolls sideways on small screens
  const board = document.createElement("div");
  board.className = "kb";
  board.style.width = (layout.width * u + pad * 2) + "px";
  board.style.height = (layout.height * u + pad * 2) + "px";
  const byCode = {}; sounds.forEach(s => { if (s.keyCode != null) byCode[s.keyCode] = s; });
  const labelSize = Math.max(8, Math.min(13, u * 0.2));
  for (const k of layout.keys) {
    const el = document.createElement("button");
    el.className = "key";
    el.style.left = (pad + k.x * u) + "px";
    el.style.top = (pad + k.y * u) + "px";
    el.style.width = (k.w * u) + "px";
    el.style.height = (k.h * u) + "px";
    el.style.fontSize = labelSize + "px";
    el.style.borderRadius = Math.max(5, u * 0.12) + "px";
    el.style.padding = `${Math.max(2, u * 0.09)}px ${Math.max(3, u * 0.11)}px`;
    const s = byCode[k.code];
    if (k.stop) {
      el.classList.add("stop");
      el.innerHTML = `<span>${lines(k.label)}</span><span class="nm"><span class="fit" style="font-size:${labelSize * 0.85}px"><span class="nt">STOP ALL</span></span></span>`;
      el.onclick = stopAll;
    } else if (s) {
      el.classList.add("sound");
      paintColor(el, s);
      el.innerHTML = `<span>${lines(k.label)}</span><span class="nm"><span class="fit" style="font-size:${Math.max(8, Math.min(13, u * 0.19))}px">${iconHTML(s.icon, Math.max(12, Math.min(30, u * 0.5)))}<span class="nt">${esc(s.name)}</span></span></span>`;
      el.onclick = () => trigger(s.id);
      el.dataset.id = s.id;
    } else {
      if (!k.assignable) el.classList.add("mod");
      el.innerHTML = (k.shift ? `<span>${esc(k.shift)}</span>` : "") + `<span>${lines(k.label)}</span>`;
      el.disabled = true;
    }
    board.appendChild(el);
  }
  wrap.replaceChildren(board);
  fitKeys(board);
}

// Fit each key's icon and name inside the key, so nothing is ever cut off. The name tries one
// line and two (three on keys without an icon) and keeps whichever shows it whole at the largest
// size; if none can, it ends in "…" (never breaking mid-word). The icon takes the height left,
// keeping at least ~40% of the key.
function fitKeys(root) {
  root.querySelectorAll(".nm").forEach(nm => {
    const fit = nm.firstElementChild, name = fit.querySelector(".nt"), icon = fit.querySelector(".ic");
    const room = nm.clientHeight, stop = nm.parentElement.classList.contains("stop");
    const base = parseFloat(fit.style.fontSize) || 12, iconMax = icon ? parseFloat(icon.style.fontSize) : 0;
    const floor = stop ? 6 : Math.max(6.5, base * 0.75);
    const avail = room - (icon ? Math.max(9, room * 0.4) * 1.2 : 0);   // height the name may use
    const clipped = () => name.scrollWidth > name.clientWidth || name.scrollHeight > name.clientHeight + 1;
    let size = base;
    const set = v => { size = v; fit.style.fontSize = v + "px"; };
    // Lay the name out on n lines, shrinking toward the floor until it fits; true if it shows whole.
    const layout = n => {
      name.classList.toggle("one", n === 1);
      name.style.webkitLineClamp = n > 1 ? n : "";
      set(base);
      while (size > floor && (clipped() || name.offsetHeight > avail + 0.5)) set(Math.max(floor, size - 0.5));
      return !clipped() && name.offsetHeight <= avail + 0.5;
    };
    if (icon) icon.style.display = "none";
    const most = stop ? 1 : Math.max(1, Math.min(icon ? 2 : 3, Math.floor(avail / (floor * 1.05))));
    let best = 0, bestSize = 0;
    for (let n = 1; n <= most; n++) if (layout(n) && size > bestSize + 0.01) { best = n; bestSize = size; }
    layout(best || (icon ? 1 : most));
    if (stop) { if (!best) nm.style.visibility = "hidden"; return; }
    if (icon) {
      icon.style.display = "";
      const isz = Math.min(iconMax, (room - name.offsetHeight) / 1.2);
      if (isz < 7) icon.style.display = "none";   // too small to show whole: leave it out
      else icon.style.fontSize = isz + "px";
    }
  });
}

function paint() {
  document.querySelectorAll("[data-id]").forEach(b => {
    const p = playing[b.dataset.id];
    b.classList.toggle("playing", !!p);
    if (p) b.style.setProperty("--p", p.duration > 0 && p.elapsed != null ? Math.min(100, p.elapsed / p.duration * 100) + "%" : "0%");
  });
}

// The profile picker: rebuilt only when the list or the open profile changes.
let profileKey = "";
function showProfiles(active, names) {
  const list = names && names.length ? names : (active ? [active] : []);
  const key = (active || "") + "\n" + list.join("\n");
  if (key === profileKey) return;
  profileKey = key;
  const select = document.getElementById("profile");
  if (!active) { select.replaceChildren(new Option("Remote")); select.disabled = true; return; }
  select.replaceChildren(...list.map(name => new Option(name, name, name === active, name === active)));
  select.value = active;
  select.disabled = list.length < 2;
  select.title = "Profile: " + active;
  // Fit the picker to the chosen name (a select is otherwise as wide as its longest option).
  const ctx = (showProfiles.canvas ||= document.createElement("canvas")).getContext("2d");
  const cs = getComputedStyle(select);
  ctx.font = `${cs.fontWeight} ${cs.fontSize} ${cs.fontFamily}`;
  select.style.width = Math.ceil(ctx.measureText(active).width + (select.disabled ? 2 : 18)) + "px";
}
document.getElementById("profile").onchange = e => {
  api(`/api/profiles/${encodeURIComponent(e.target.value)}/load`).then(refresh);
};

function setStatus(state, text) {
  document.getElementById("status").className = "pill " + state;
  document.getElementById("status-text").textContent = text;
  document.getElementById("status").title = text;
}

async function load() {
  const r = await fetch("/api/sounds", { cache: "no-store" }).then(r => r.json());
  sounds = r.sounds || [];
  cols = Math.max(1, Math.min(16, r.gridColumns || 4));
  if (!layout) { try { layout = await fetch("/api/layout", { cache: "no-store" }).then(r => r.json()); } catch {} }
  loaded = true;
  render();
}

async function refresh() {
  try {
    const s = await fetch("/api/status", { cache: "no-store" }).then(r => r.json());
    playing = {}; (s.playing || []).forEach(p => playing[p.id] = p);
    if (s.playing.length) setStatus("playing", s.playing.map(p => p.name).join(", "));
    else setStatus("live", `${s.sounds} sound${s.sounds === 1 ? "" : "s"} · ${s.volume}% volume`);
    showProfiles(s.profile, s.profiles);
    if (s.revision !== revision) { revision = s.revision; await load(); } else paint();
  } catch { setStatus("off", "Disconnected — is Disco running?"); }
}

// Reveal Material icons once their font has loaded from Disco.
if (document.fonts && document.fonts.load) {
  document.fonts.load('24px "Material Symbols Rounded"', "celebration").then(faces => {
    if (faces.length) document.body.classList.add("icons-ready");
  }).catch(() => {});
}

let resizeTimer;
window.addEventListener("resize", () => { clearTimeout(resizeTimer); resizeTimer = setTimeout(render, 150); });
document.getElementById("stop").onclick = stopAll;
setView(view);
refresh();
setInterval(refresh, 500);
</script>
</body>
</html>
"""#
}
