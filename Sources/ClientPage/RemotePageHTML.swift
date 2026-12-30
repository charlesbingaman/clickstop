import Words

/// The remote's page, in one piece, so that it needs nothing from the internet.
enum RemotePageHTML {
    static func text(key: String) -> String { #"""
    <!DOCTYPE html>
    <html lang="\#(WordTable.shared.language)">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <meta name="theme-color" content="#101215">
    <meta name="apple-mobile-web-app-capable" content="yes">
    <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
    <meta name="key" content="\#(key)">
    <title>\#(word("Clickstop Remote"))</title>
    <style>
    :root { color-scheme: dark; --ground: #101215; --panel: #1d2025; --raised: #343942; --ink: #f4f5f6; --soft: #a9b0b9; --blue: #1a50ff; }
    * { box-sizing: border-box; }
    html, body { height: 100%; margin: 0; overflow: hidden; }
    body { background: var(--ground); color: var(--ink); font: 17px/1.3 -apple-system, system-ui, "Segoe UI", Roboto, sans-serif;
      -webkit-tap-highlight-color: transparent; -webkit-user-select: none; user-select: none; touch-action: manipulation; }
    button, select { font: inherit; color: inherit; background: none; border: 0; padding: 0; margin: 0; cursor: pointer; touch-action: manipulation; }
    button:disabled { opacity: .4; cursor: default; }
    :focus-visible { outline: 3px solid #7d9bff; outline-offset: 2px; }
    [hidden] { display: none !important; }
    #app { height: 100vh; height: 100dvh; display: grid; grid-template-rows: auto minmax(0, 1fr) auto; }
    header { display: flex; align-items: center; justify-content: space-between; gap: 14px; padding: max(8px, env(safe-area-inset-top)) max(16px, env(safe-area-inset-right)) 8px max(16px, env(safe-area-inset-left)); }
    header div { min-width: 0; }
    #camera { font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    #shoot { color: var(--soft); font-size: 14px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    #left { flex: none; color: var(--soft); font-size: 14px; text-align: right; font-variant-numeric: tabular-nums; }
    #view { position: relative; min-height: 0; display: grid; place-items: center; overflow: hidden; background: #000; }
    #live { max-width: 100%; max-height: 100%; display: block; position: absolute; inset: 0; margin: auto; }
    #none { color: var(--soft); padding: 24px; text-align: center; }
    #aim { position: absolute; width: 64px; height: 64px; margin: -32px 0 0 -32px; border: 2px solid #fff; border-radius: 10px; pointer-events: none; box-shadow: 0 0 0 1px rgba(0, 0, 0, .5); }
    #aim.focused { border-color: #30d158; } #aim.failed { border-color: #ff9f0a; }
    #count { position: absolute; font-size: 128px; font-weight: 600; font-variant-numeric: tabular-nums; text-shadow: 0 2px 24px rgba(0, 0, 0, .7); pointer-events: none; }
    #recording { position: absolute; top: 12px; left: 12px; background: #d70015; border-radius: 9px; padding: 4px 10px; font-size: 15px; font-weight: 600; }
    #news { position: absolute; left: 12px; right: 12px; bottom: 12px; background: rgba(29, 32, 37, .94); border-radius: 14px; padding: 12px 16px; font-size: 15px; }
    #controls { padding: 8px max(12px, env(safe-area-inset-right)) max(12px, env(safe-area-inset-bottom)) max(12px, env(safe-area-inset-left)); display: grid; gap: 10px; min-width: 0; }
    .dial { position: relative; background: var(--panel); border-radius: 18px; height: 132px; overflow: hidden; touch-action: none; cursor: grab; }
    .dial canvas { position: absolute; inset: 0; width: 100%; height: 100%; }
    .now { position: absolute; left: 0; right: 0; bottom: 14px; text-align: center; font-size: 40px; line-height: 1; font-weight: 600; font-variant-numeric: tabular-nums; pointer-events: none; }
    .auto { position: absolute; right: 12px; bottom: 12px; min-width: 60px; height: 44px; border-radius: 22px; padding: 0 14px; font-size: 15px; font-weight: 600; background: var(--raised); }
    .auto.on { background: var(--blue); color: #fff; }
    .title { display: none; }
    #strip { display: none; }
    #settings { display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; gap: 6px; }
    #settings button { min-width: 0; min-height: 58px; border-radius: 13px; background: var(--panel); padding: 6px 2px; }
    #settings [aria-pressed=true] { background: var(--raised); }
    #settings small { display: block; color: var(--soft); font-size: min(11.5px, 3vw); letter-spacing: -.01em; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    #settings [aria-pressed=true] small { color: var(--ink); }
    #settings b { display: block; font-size: 18px; font-weight: 600; white-space: nowrap; font-variant-numeric: tabular-nums; }
    #settings i { display: inline-block; width: 7px; height: 7px; border-radius: 50%; background: #6d8dff; margin-right: 5px; vertical-align: 2px; }
    #bar { display: grid; grid-template-columns: minmax(0, 1fr) auto minmax(0, 1fr); align-items: center; }
    #last { width: 72px; height: 56px; border-radius: 11px; overflow: hidden; background: var(--panel); justify-self: start; }
    #last img { width: 100%; height: 100%; object-fit: cover; display: block; }
    #shutter { width: 84px; height: 84px; border-radius: 50%; background: var(--ink); color: #101215; font-size: 26px; font-weight: 650; box-shadow: inset 0 0 0 4px var(--ground), 0 0 0 4px var(--ink); margin: 6px; font-variant-numeric: tabular-nums; }
    #shutter:active, #shutter.busy { background: #c4c9d0; }
    #shutter.stop { background: #ff453a; color: #fff; }
    #side { justify-self: end; display: flex; gap: 8px; }
    #side button { min-width: 56px; height: 56px; border-radius: 28px; background: var(--panel); font-size: 15px; padding: 0 10px; }
    #timer.on { background: var(--blue); color: #fff; }
    dialog { border: 0; border-radius: 20px; background: var(--panel); color: var(--ink); width: min(460px, calc(100vw - 24px)); max-height: calc(100dvh - 40px); padding: 18px 20px; overflow: auto; }
    dialog.plain { position: fixed; z-index: 4; top: 20px; left: 0; right: 0; margin: auto; box-shadow: 0 0 0 100vmax rgba(0, 0, 0, .55); }
    dialog.plain:not([open]) { display: none; }
    dialog::backdrop { background: rgba(0, 0, 0, .55); }
    dialog h2 { font-size: 20px; margin: 0 0 8px; }
    dialog h2:focus-visible { outline: none; }
    .row { display: flex; align-items: center; justify-content: space-between; gap: 16px; min-height: 52px; border-top: 1px solid #343942; }
    .row select { max-width: 62%; min-height: 44px; border-radius: 10px; background: var(--raised); padding: 0 12px; -webkit-appearance: none; appearance: none; text-overflow: ellipsis; }
    .wide { width: 100%; min-height: 50px; border-radius: 13px; background: var(--raised); margin-top: 10px; }
    .main { background: var(--blue); color: #fff; }
    #photos { position: fixed; inset: 0; z-index: 3; background: var(--ground); display: grid; grid-template-columns: minmax(0, 1fr); grid-template-rows: auto minmax(0, 1fr) auto; }
    #photos header button { min-height: 44px; padding: 0 18px; border-radius: 22px; background: var(--panel); }
    #photos header div { flex: none; }
    #photos header #name { flex: 0 1 auto; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    #photos header div button { padding: 0; width: 44px; }
    #large { width: 100%; height: 100%; object-fit: contain; display: block; min-height: 0; }
    #marks { display: flex; justify-content: center; flex-wrap: wrap; gap: 5px; padding: 10px 10px max(14px, env(safe-area-inset-bottom)); }
    #marks button { min-width: 42px; height: 48px; border-radius: 12px; background: var(--panel); font-size: 20px; }
    #marks button.word { font-size: 15px; padding: 0 10px; }
    #marks [aria-pressed=true] { background: var(--blue); color: #fff; }
    #offline { position: fixed; inset: 0 0 auto; z-index: 5; background: #ff9f0a; color: #000; text-align: center; padding: max(10px, env(safe-area-inset-top)) 12px 10px; }
    @media (min-aspect-ratio: 1/1) {
      #app { grid-template-columns: minmax(0, 1fr) min(44vw, 380px); grid-template-rows: auto minmax(0, 1fr); }
      header { grid-column: 2; } #view { grid-column: 1; grid-row: 1 / 3; } #controls { grid-column: 2; align-content: end; overflow: auto; }
      #photos header { grid-column: auto; } #settings { grid-auto-flow: row; grid-template-columns: 1fr 1fr; }
    }
    @media (min-aspect-ratio: 1/1) and (max-height: 430px) {
      .dial { height: 96px; } .now { font-size: 30px; bottom: 10px; } .auto { height: 40px; bottom: 8px; } #settings button { min-height: 46px; padding: 3px; }
      #settings b { font-size: 16px; } #shutter { width: 64px; height: 64px; font-size: 22px; } #controls { gap: 7px; }
    }
    @media (max-height: 640px) and (max-aspect-ratio: 1/1) { .dial { height: 104px; } .now { font-size: 32px; } #shutter { width: 70px; height: 70px; } }
    /* Tablets have room for every dial at once, and for the last photos beside the live view. */
    @media (min-width: 700px) and (min-height: 640px) {
      #app { grid-template-columns: minmax(0, 1fr); grid-template-rows: auto minmax(0, 1fr) auto auto; }
      header { grid-column: 1; } #view { grid-column: 1; grid-row: 2; } #strip { grid-column: 1; grid-row: 3; } #controls { grid-column: 1; grid-row: 4; gap: 12px; padding: 12px max(20px, env(safe-area-inset-right)) max(16px, env(safe-area-inset-bottom)) max(20px, env(safe-area-inset-left)); }
      #dials { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
      .dial { height: 124px; } .now { font-size: 34px; bottom: 12px; }
      .title { display: block; position: absolute; left: 14px; bottom: 14px; color: var(--soft); font-size: 14px; pointer-events: none; }
      .auto { height: 36px; right: 10px; bottom: 10px; } .auto::after { content: ''; position: absolute; inset: -8px; }
      #settings, #last { display: none; }
      #bar { grid-template-columns: auto minmax(0, 1fr) auto; } #shutter { width: 92px; height: 92px; justify-self: center; } #side { display: contents; }
      #more { order: -1; } #side button { min-width: 84px; }
      #strip { display: flex; gap: 8px; overflow-x: auto; padding: 10px max(20px, env(safe-area-inset-right)) 0 max(20px, env(safe-area-inset-left)); -webkit-overflow-scrolling: touch; }
      #strip button { position: relative; flex: none; width: 132px; height: 88px; border-radius: 9px; overflow: hidden; background: var(--panel); }
      #strip img { width: 100%; height: 100%; object-fit: cover; display: block; } #strip img:not([src]) { visibility: hidden; }
      #strip span { position: absolute; left: 6px; bottom: 6px; padding: 1px 7px; border-radius: 8px; background: rgba(16, 18, 21, .8); font-size: 13px; }
      #strip .rejected img { opacity: .4; }
      #marks { gap: 8px; } #marks button { min-width: 60px; height: 56px; font-size: 24px; } #marks button.word { font-size: 17px; padding: 0 20px; }
    }
    @media (min-width: 700px) and (min-height: 640px) and (min-aspect-ratio: 1/1) {
      #app { grid-template-columns: minmax(0, 1fr) clamp(330px, 31vw, 420px); grid-template-rows: auto minmax(0, 1fr) auto; }
      header { grid-column: 2; grid-row: 1; padding-top: max(16px, env(safe-area-inset-top)); } #view { grid-row: 1 / 3; } #strip { grid-row: 3; padding: 10px 12px max(12px, env(safe-area-inset-bottom)); background: #000; }
      #controls { grid-column: 2; grid-row: 2 / 4; grid-template-rows: minmax(0, 1fr) auto; overflow: auto; padding-left: 16px; padding-right: max(16px, env(safe-area-inset-right)); }
      #dials { grid-template-columns: 1fr; grid-auto-rows: minmax(84px, 132px); gap: 10px; } .dial { height: auto; }
      .now { font-size: 30px; bottom: 11px; } .title { left: 12px; bottom: 12px; font-size: 12.5px; }
    }
    \#(PageLockHTML.style)
    </style>
    </head>
    <body>
    <div id="app">
      <header>
        <div><div id="camera">\#(word("Connecting…"))</div><div id="shoot"></div></div>
        <div id="left"></div>
      </header>
      <main id="view">
        <p id="none">\#(word("Waiting for the live view"))</p>
        <img id="live" alt="\#(word("Live view. Tap to focus."))" hidden>
        <div id="aim" hidden></div>
        <div id="count" role="timer" hidden></div>
        <div id="recording" hidden>\#(word("Recording"))</div>
        <div id="news" role="status" hidden></div>
      </main>
      <nav id="strip" aria-label="\#(word("Last photos"))"></nav>
      <section id="controls" aria-label="\#(word("Camera controls"))">
        <div id="dials"></div>
        <div id="settings"></div>
        <div id="bar">
          <button id="last" aria-label="\#(word("Photos"))" disabled></button>
          <button id="shutter" aria-label="\#(word("Take photo"))" disabled></button>
          <div id="side"><button id="timer" aria-label="\#(word("Timer: off"))">\#(word("Timer"))</button><button id="more" aria-label="\#(word("More settings"))">\#(word("More"))</button></div>
        </div>
      </section>
    </div>
    <dialog id="sheet"><h2 tabindex="-1" autofocus>\#(word("Camera"))</h2><div id="lists"></div>
      <button class="wide" id="unfocused">\#(word("Take Photo Without Focusing"))</button>
      <button class="wide" id="movie">\#(word("Record Movie"))</button>
      <button class="wide main" id="done">\#(word("Done"))</button>
    </dialog>
    <section id="photos" aria-label="\#(word("Photos"))" hidden>
      <header><button id="back">\#(word("Back"))</button><div id="name"></div><div><button id="older" aria-label="\#(word("Older photo"))">‹</button> <button id="newer" aria-label="\#(word("Newer photo"))">›</button></div></header>
      <img id="large" alt="">
      <div id="marks"></div>
    </section>
    \#(PageLockHTML.entry)
    <div id="offline" role="alert" hidden>\#(word("The Mac does not answer. Is this device on its network, and the remote still on?"))</div>
    <script>
    \#(PageLockHTML.script)
    const $ = id => document.getElementById(id), { ask, show } = Door;
    // Puts values into a text: "%@" takes the next one, and "%2$@" the second.
    const fill = (text, ...values) => { let next = 0; return text.replace(/%(?:(\d)\$)?@/g, (_, place) => values[place ? place - 1 : next++]); };
    let state = { dials: [], lists: [], photos: [] }, chosen = null, open = null;
    // The newest wish for each setting. Until the camera has it, the screen shows the wish and not the older value.
    const wishes = new Map(), sending = new Set();
    const newID = () => Array.from(crypto.getRandomValues(new Uint8Array(12)), n => n.toString(16).padStart(2, '0')).join('');

    async function act(kind, more = {}) {
      try {
        const r = await ask('POST', '/do', { id: newID(), kind, ...more });
        if (r.status === 409) say('\#(word("Not possible right now."))');
        return r.ok;
      } catch { say('\#(word("Not sent. The Mac did not answer."))'); return false; }
    }
    let saying = 0;
    function say(text) { $('news').textContent = text; $('news').hidden = false; clearTimeout(saying); saying = setTimeout(() => { saying = 0; news(); }, 3000); }
    function news() { if (saying) return; $('news').textContent = state.problem || ''; $('news').hidden = !state.problem; }

    async function set(setting, index) {
      wishes.set(setting.id, { index, value: setting.choices[index], until: Infinity });
      if (sending.has(setting.id)) return;
      sending.add(setting.id);
      for (let sent; (sent = wishes.get(setting.id)) && sent.until === Infinity;) {
        const isTaken = await act('set', { setting: setting.id, value: sent.value });
        if (!isTaken) { wishes.delete(setting.id); break; }
        if (wishes.get(setting.id) === sent) { sent.until = Date.now() + 1200; break; }
      }
      sending.delete(setting.id);
      draw();
    }
    // As the camera has it, or as it was asked for a moment ago.
    function shown(setting) {
      const wish = wishes.get(setting.id);
      if (!wish) return setting;
      if (wish.until < Date.now() || (setting.value === wish.value && !setting.isAuto && wish.until !== Infinity)) { wishes.delete(setting.id); return setting; }
      return { ...setting, value: wish.value, place: wish.index, isAuto: false };
    }

    // The dials: one for the chosen setting on a phone, all of them on a tablet
    const STEP = 30, tablet = matchMedia('(min-width: 700px) and (min-height: 640px)');
    let dials = [];
    function makeDial(fixed) {
      const box = document.createElement('div'), canvas = document.createElement('canvas'), name = document.createElement('span'), now = document.createElement('div'), auto = document.createElement('button');
      box.className = 'dial'; box.setAttribute('role', 'slider'); box.tabIndex = 0; name.className = 'title'; now.className = 'now'; auto.className = 'auto'; auto.textContent = '\#(word("Auto"))';
      box.append(canvas, name, now, auto);
      let at = 0, drag = null, isMoving = false;
      const current = () => { const found = state.dials.find(d => d.id === (fixed || chosen)); return found && shown(found); };
      function paint() {
        const setting = current(), w = canvas.clientWidth, h = canvas.clientHeight, scale = devicePixelRatio || 1;
        if (!setting || !w) return;
        if (canvas.width !== Math.round(w * scale)) canvas.width = Math.round(w * scale);
        if (canvas.height !== Math.round(h * scale)) canvas.height = Math.round(h * scale);
        const c = canvas.getContext('2d'), r = Math.max(w * .9, 320), cy = r + 12;
        c.setTransform(scale, 0, 0, scale, 0, 0); c.clearRect(0, 0, w, h);
        c.strokeStyle = '#4a515c'; c.lineWidth = 3; c.beginPath(); c.arc(w / 2, cy, r, Math.PI, 2 * Math.PI); c.stroke();
        c.font = '600 14px -apple-system, system-ui, Roboto, sans-serif'; c.textAlign = 'center';
        // On a low dial the names keep clear of the value as well.
        const clear = h < 100 ? 56 : 0, stops = new Set(setting.stops), edge = w / 2 - (setting.canBeAuto && !fixed ? 74 : 30);
        // Beside the Auto button, and on a tablet beside the name of the dial.
        const right = setting.canBeAuto ? w / 2 - 74 : Infinity, left = fixed ? name.offsetWidth + 18 - w / 2 : -Infinity;
        let end = -Infinity;
        setting.choices.forEach((value, i) => {
          const angle = (i - at) * STEP / r; if (Math.abs(angle) > .8) return;
          const isStop = stops.has(i), fade = 1 - Math.abs(angle) / .85, isNow = Math.abs(i - at) < .5;
          c.save(); c.translate(w / 2, cy); c.rotate(angle); c.globalAlpha = Math.max(fade, .15);
          const middle = Math.sin(angle) * (r - 42), half = c.measureText(value).width / 2 + 5;
          // Above the button and the name of the dial there is room, beside them only between the two.
          const isFree = (depth, half) => cy - Math.cos(angle) * (r - depth) < h - (fixed ? 50 : 60) || (middle - half > left && middle + half < right);
          if (isFree(isStop ? 24 : 17, 0)) { c.fillStyle = isStop ? '#f4f5f6' : '#8b939e'; c.fillRect(-1.25, -r + 8, 2.5, isStop ? 16 : 9); }
          // Names that would touch each other or the Auto button stay away.
          if (isStop && !isNow && Math.abs(middle) < edge && middle - half > end && isFree(48, half) && Math.abs(middle) > half + clear) { c.fillStyle = '#c9ced5'; c.fillText(value, 0, -r + 42); end = middle + half; }
          c.restore();
        });
        c.fillStyle = '#1a50ff'; c.strokeStyle = '#fff'; c.lineWidth = 2; c.beginPath(); c.arc(w / 2, 12, 6, 0, 7); c.fill(); c.stroke();
      }
      function settle() {
        const setting = current(); if (!setting || drag) { isMoving = false; return; }
        const goal = setting.place ?? at, gap = goal - at;
        at = Math.abs(gap) < .02 || matchMedia('(prefers-reduced-motion: reduce)').matches ? goal : at + gap * .3;
        paint();
        if (at !== goal) requestAnimationFrame(settle); else isMoving = false;
      }
      function turnTo(index) {
        const setting = current(); if (!setting || !setting.choices.length) return;
        const next = Math.min(Math.max(index, 0), setting.choices.length - 1);
        if (next !== setting.place || setting.isAuto) set(setting, next);
        draw();
      }
      box.addEventListener('pointerdown', e => {
        if (e.target === auto || !current()?.choices.length) return;
        box.setPointerCapture(e.pointerId); drag = { x: e.clientX, from: at, last: Math.round(at) };
      });
      box.addEventListener('pointermove', e => {
        const setting = current(); if (!drag || !setting) return;
        at = Math.min(Math.max(drag.from - (e.clientX - drag.x) / STEP, -.4), setting.choices.length - .6);
        const index = Math.min(Math.max(Math.round(at), 0), setting.choices.length - 1);
        if (index !== drag.last) { drag.last = index; turnTo(index); }
        paint();
      });
      const move = () => { if (!isMoving && !drag) { isMoving = true; requestAnimationFrame(settle); } };
      for (const end of ['pointerup', 'pointercancel']) box.addEventListener(end, () => { drag = null; move(); });
      box.addEventListener('keydown', e => {
        if (e.target !== box) return;
        const by = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[e.key], setting = current();
        if (by && setting) { e.preventDefault(); turnTo((setting.place ?? Math.round(at)) + by); }
      });
      // With a mouse or a trackpad.
      let wheel = 0;
      box.addEventListener('wheel', e => {
        const setting = current(); if (!setting) return;
        e.preventDefault(); wheel += Math.abs(e.deltaY) > Math.abs(e.deltaX) ? -e.deltaY : e.deltaX;
        const by = Math.trunc(wheel / 40); if (by) { wheel -= by * 40; turnTo((setting.place ?? Math.round(at)) + by); }
      }, { passive: false });
      auto.onclick = () => { const setting = current(); if (setting) { wishes.delete(setting.id); act('reset', { setting: setting.id }).then(refresh); } };
      return {
        id: fixed, box, paint,
        jump(place) { at = place; },
        draw() {
          const setting = current(); box.hidden = !setting; if (!setting) return;
          name.textContent = setting.title; now.textContent = setting.value;
          auto.hidden = !setting.canBeAuto; auto.classList.toggle('on', setting.isAuto); auto.setAttribute('aria-pressed', setting.isAuto); auto.setAttribute('aria-label', setting.title + ': \#(word("Auto"))');
          box.setAttribute('aria-label', setting.title); box.setAttribute('aria-valuetext', setting.value);
          box.setAttribute('aria-valuemin', 0); box.setAttribute('aria-valuemax', Math.max(setting.choices.length - 1, 0)); box.setAttribute('aria-valuenow', setting.place ?? 0);
          move();
        },
      };
    }
    function drawDials() {
      const ids = tablet.matches ? state.dials.map(d => d.id) : [null];
      if (dials.map(d => d.id).join() !== ids.join() || dials.length !== ids.length) {
        dials = ids.map(makeDial);
        for (const one of dials) { const setting = state.dials.find(d => d.id === (one.id || chosen)); one.jump(setting?.place ?? 0); }
        $('dials').replaceChildren(...dials.map(d => d.box));
      }
      for (const one of dials) one.draw();
    }

    // The shutter
    const waits = [0, 2, 5, 10]; let wait = 0, counting = null;
    $('timer').onclick = () => { wait = waits[(waits.indexOf(wait) + 1) % waits.length]; draw(); };
    function stopCount() { clearInterval(counting); counting = null; $('count').hidden = true; draw(); }
    function press(more) {
      if (counting) return stopCount();
      if (!wait || state.isRecording || state.shutter === '\#(word("Stop Series"))') return act('shutter', more);
      const end = Date.now() + wait * 1000;
      const tick = () => {
        const left = Math.ceil((end - Date.now()) / 1000);
        if (left <= 0) { stopCount(); act('shutter', more); } else { $('count').textContent = left; $('count').hidden = false; }
      };
      counting = setInterval(tick, 100); tick(); draw();
    }
    $('shutter').onclick = () => press();

    // The live view
    $('live').onclick = event => {
      if (!state.canFocus) return;
      const box = $('live').getBoundingClientRect(), part = n => Math.min(Math.max(n, 0), 1);
      const spot = { x: part((event.clientX - box.left) / box.width), y: part((event.clientY - box.top) / box.height) };
      aim({ ...spot, result: 'working' }); tapped = Date.now(); act('focus', spot);
    };
    let tapped = 0, aimed = '', aiming = 0;
    function aim(spot) {
      const text = JSON.stringify(spot); if (text === aimed) return; aimed = text;
      clearTimeout(aiming);
      if (!spot) { $('aim').hidden = true; return; }
      const box = $('live').getBoundingClientRect(), view = $('view').getBoundingClientRect();
      $('aim').style.left = box.left - view.left + spot.x * box.width + 'px'; $('aim').style.top = box.top - view.top + spot.y * box.height + 'px';
      $('aim').className = spot.result; $('aim').hidden = false;
      if (spot.result !== 'working') aiming = setTimeout(() => { $('aim').hidden = true; }, 1500);
    }
    async function watch() {
      let last = null, number = -1, coming = null;
      const next = () => { const one = ask('GET', '/live?after=' + number); one.catch(() => {}); return one; };
      for (;;) {
        if (document.hidden || open || !state.hasLiveView) { coming = null; await new Promise(done => setTimeout(done, 200)); continue; }
        try {
          const r = await (coming || next()); coming = null;
          if (r.status === 200) {
            number = r.number;
            // On its way while this one is made ready. Otherwise every few pictures one would be missed.
            coming = next();
            const address = URL.createObjectURL(new Blob([r.bytes], { type: 'image/jpeg' })), picture = new Image();
            picture.src = address; await picture.decode();
            $('live').src = address; $('live').hidden = false; $('none').hidden = true;
            if (last) URL.revokeObjectURL(last); last = address;
          } else { await new Promise(done => setTimeout(done, r.status === 204 ? 15 : 500)); }
        } catch { coming = null; await new Promise(done => setTimeout(done, 500)); }
      }
    }

    // Photos
    const address = (id, size) => '/photo/' + encodeURIComponent(id) + '?size=' + size;
    function look(id) { if (!open) Door.clear($('large')); open = id; $('photos').hidden = false; show($('large'), address(id, 1600)); drawPhoto(); }
    function step(by) { const next = state.photos[state.photos.findIndex(p => p.id === open) + by]; if (next) look(next.id); }
    function drawPhoto() {
      const index = state.photos.findIndex(p => p.id === open), photo = state.photos[index];
      if (!photo) { open = null; $('photos').hidden = true; return; }
      $('name').textContent = photo.name; $('newer').disabled = index === 0; $('older').disabled = index === state.photos.length - 1;
      const key = photo.id + photo.stars + photo.flag; if ($('marks').dataset.key === key) return; $('marks').dataset.key = key;
      const button = (text, label, isOn, run, name) => {
        const b = document.createElement('button'); b.textContent = text; b.setAttribute('aria-label', label); b.setAttribute('aria-pressed', isOn);
        if (name) b.className = name; b.onclick = run; return b;
      };
      const mark = (kind, change) => async () => { Object.assign(photo, change); drawPhoto(); await act(kind, { photo: photo.id, ...change }); };
      $('marks').replaceChildren(
        button('\#(word("Reject"))', '\#(word("Reject"))', photo.flag === 'reject', mark('flag', { flag: photo.flag === 'reject' ? null : 'reject' }), 'word'),
        ...[1, 2, 3, 4, 5].map(n => button(n <= photo.stars ? '★' : '☆', n === 1 ? '\#(word("1 star"))' : fill('\#(word("%@ stars"))', n), false, mark('stars', { stars: n === photo.stars ? 0 : n }))),
        button('\#(word("Pick"))', '\#(word("Pick"))', photo.flag === 'pick', mark('flag', { flag: photo.flag === 'pick' ? null : 'pick' }), 'word'));
    }
    $('last').onclick = () => { if (state.photos[0]) look(state.photos[0].id); };
    $('back').onclick = () => { open = null; $('photos').hidden = true; };
    $('older').onclick = () => step(1); $('newer').onclick = () => step(-1);
    let swipe = null;
    $('large').addEventListener('touchstart', e => { swipe = e.touches.length === 1 ? e.touches[0].clientX : null; }, { passive: true });
    $('large').addEventListener('touchend', e => { if (swipe === null) return; const by = e.changedTouches[0].clientX - swipe; if (Math.abs(by) > 50) step(by < 0 ? 1 : -1); swipe = null; });

    const small = new Map();
    function drawStrip() {
      const photos = state.photos.slice(0, 30), key = JSON.stringify(photos); if ($('strip').dataset.key === key) return; $('strip').dataset.key = key;
      for (const id of small.keys()) if (!photos.some(p => p.id === id)) small.delete(id);
      $('strip').replaceChildren(...photos.map(photo => {
        let one = small.get(photo.id);
        if (!one) {
          one = document.createElement('button'); const image = new Image(), mark = document.createElement('span'); image.alt = '';
          one.append(image, mark); one.onclick = () => look(photo.id); show(image, address(photo.id, 300)); small.set(photo.id, one);
        }
        one.className = photo.flag === 'reject' ? 'rejected' : ''; one.setAttribute('aria-label', photo.name + (photo.stars ? ', ' + (photo.stars === 1 ? '\#(word("1 star"))' : fill('\#(word("%@ stars"))', photo.stars)) : ''));
        const mark = one.lastChild; mark.textContent = photo.flag === 'reject' ? '\#(word("Rejected"))' : (photo.flag === 'pick' ? '\#(word("Pick")) ' : '') + '★'.repeat(photo.stars); mark.hidden = !mark.textContent;
        return one;
      }));
    }

    // More
    $('more').onclick = () => { $('sheet').showModal(); draw(); };
    $('done').onclick = () => $('sheet').close();
    $('sheet').onclick = e => { if (e.target === $('sheet')) $('sheet').close(); };
    $('unfocused').onclick = () => { $('sheet').close(); press({ autofocus: false }); };
    $('movie').onclick = () => { $('sheet').close(); act('movie').then(refresh); };
    function drawLists() {
      const key = JSON.stringify(state.lists.map(shown)); if ($('lists').dataset.key === key || $('lists').contains(document.activeElement)) return;
      $('lists').dataset.key = key;
      $('lists').replaceChildren(...state.lists.map(shown).map(setting => {
        const row = document.createElement('label'); row.className = 'row'; row.append(setting.title);
        const list = document.createElement('select');
        setting.choices.forEach((name, i) => list.add(new Option(name, i, false, i === setting.place)));
        if (setting.place == null) { const now = new Option(setting.value, '', true, true); now.disabled = true; list.add(now, 0); }
        list.onchange = () => { list.blur(); set(setting, Number(list.value)); };
        row.append(list); return row;
      }));
    }

    function draw() {
      const isOn = !!state.camera;
      $('camera').textContent = state.camera || '\#(word("No camera"))'; $('shoot').textContent = state.shoot || '';
      $('left').textContent = [state.photosLeft == null ? null : fill('\#(word("%@ left"))', state.photosLeft), state.battery == null ? null : state.battery + '%'].filter(Boolean).join(' · ');
      if (!state.hasLiveView) { $('live').hidden = true; $('none').hidden = false; $('none').textContent = isOn ? '\#(word("Waiting for the live view"))' : '\#(word("Connect the camera to the Mac"))'; $('aim').hidden = true; }
      if (!state.dials.some(d => d.id === chosen)) chosen = state.dials[0]?.id ?? null;
      drawDials();
      const key = JSON.stringify([chosen, state.dials.map(shown).map(d => [d.id, d.value, d.isAuto])]);
      if ($('settings').dataset.key !== key) {
        const held = document.activeElement?.dataset?.setting; $('settings').dataset.key = key;
        $('settings').replaceChildren(...state.dials.map(shown).map(d => {
          const b = document.createElement('button'), name = document.createElement('small'), value = document.createElement('b');
          name.textContent = d.title; value.textContent = d.value; if (d.isAuto) { const dot = document.createElement('i'); value.prepend(dot); }
          b.append(name, value); b.dataset.setting = d.id; b.setAttribute('aria-pressed', d.id === chosen); b.setAttribute('aria-label', d.title + ' ' + d.value + (d.isAuto ? ', \#(word("automatic"))' : ''));
          b.onclick = () => { chosen = d.id; const place = shown(d).place; if (place != null) dials[0]?.jump(place); draw(); }; return b;
        }));
        if (held) $('settings').querySelector('[data-setting="' + held + '"]')?.focus();
      }
      const stops = state.isRecording || state.shutter === '\#(word("Stop Series"))' || counting;
      $('shutter').disabled = !isOn; $('shutter').classList.toggle('stop', !!stops); $('shutter').classList.toggle('busy', !!state.isShooting);
      $('shutter').textContent = stops ? '■' : ''; $('shutter').setAttribute('aria-label', counting ? '\#(word("Stop the timer"))' : state.isRecording ? '\#(word("Stop recording"))' : state.shutter || '\#(word("Take photo"))');
      $('timer').textContent = wait ? wait + ' s' : '\#(word("Timer"))'; $('timer').classList.toggle('on', !!wait); $('timer').setAttribute('aria-label', wait ? fill('\#(word("Timer: %@ seconds"))', wait) : '\#(word("Timer: off"))');
      $('recording').hidden = !state.isRecording;
      $('movie').hidden = !state.canRecord && !state.isRecording; $('movie').textContent = state.isRecording ? '\#(word("Stop Recording"))' : '\#(word("Record Movie"))';
      $('unfocused').disabled = !isOn; $('more').disabled = !isOn;
      const newest = state.photos[0]; $('last').disabled = !newest;
      if (newest && !tablet.matches && $('last').dataset.id !== newest.id) { $('last').dataset.id = newest.id; const small = new Image(); small.alt = '\#(word("Newest photo"))'; show(small, address(newest.id, 300)); $('last').replaceChildren(small); }
      if (!newest) { $('last').replaceChildren(); delete $('last').dataset.id; }
      if (tablet.matches) drawStrip();
      if (Date.now() - tapped > 400 && !$('live').hidden) aim(state.focus || null);
      news(); if (open) drawPhoto(); if ($('sheet').open) drawLists();
    }
    let isAsking = false;
    async function refresh() {
      if (isAsking) return; isAsking = true;
      try { const r = await ask('GET', '/state'); if (!r.ok) throw 0; state = r.json(); $('offline').hidden = true; draw(); }
      catch { $('offline').hidden = false; }
      isAsking = false;
    }
    addEventListener('resize', () => { draw(); for (const one of dials) one.paint(); });
    document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });
    (async () => { for (;;) { if (!document.hidden) await refresh(); await new Promise(done => setTimeout(done, 250)); } })();
    watch();
    window.isReady = true;
    </script>
    \#(PageLockHTML.old)
    </body>
    </html>
    """# }
}
