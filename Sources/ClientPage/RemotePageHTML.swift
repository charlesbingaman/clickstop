/// The remote's page, in one piece, so that it needs nothing from the internet.
enum RemotePageHTML {
    static let text = #"""
    <!DOCTYPE html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <meta name="theme-color" content="#101215">
    <meta name="apple-mobile-web-app-capable" content="yes">
    <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
    <title>Clickstop Remote</title>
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
    #dial { position: relative; background: var(--panel); border-radius: 18px; height: 132px; overflow: hidden; touch-action: none; cursor: grab; }
    #dial canvas { position: absolute; inset: 0; width: 100%; height: 100%; }
    #now { position: absolute; left: 0; right: 0; bottom: 14px; text-align: center; font-size: 40px; line-height: 1; font-weight: 600; font-variant-numeric: tabular-nums; pointer-events: none; }
    #auto { position: absolute; right: 12px; bottom: 12px; min-width: 60px; height: 44px; border-radius: 22px; padding: 0 14px; font-size: 15px; font-weight: 600; background: var(--raised); }
    #auto.on { background: var(--blue); color: #fff; }
    #settings { display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; gap: 6px; }
    #settings button { min-width: 0; min-height: 58px; border-radius: 13px; background: var(--panel); padding: 6px 2px; }
    #settings [aria-pressed=true] { background: var(--raised); }
    #settings small { display: block; color: var(--soft); font-size: 11.5px; letter-spacing: -.01em; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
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
      #dial { height: 96px; } #now { font-size: 30px; bottom: 10px; } #auto { height: 40px; bottom: 8px; } #settings button { min-height: 46px; padding: 3px; }
      #settings b { font-size: 16px; } #shutter { width: 64px; height: 64px; font-size: 22px; } #controls { gap: 7px; }
    }
    @media (max-height: 640px) and (max-aspect-ratio: 1/1) { #dial { height: 104px; } #now { font-size: 32px; } #shutter { width: 70px; height: 70px; } }
    </style>
    </head>
    <body>
    <div id="app">
      <header>
        <div><div id="camera">Connecting…</div><div id="shoot"></div></div>
        <div id="left"></div>
      </header>
      <main id="view">
        <p id="none">Waiting for the live view</p>
        <img id="live" alt="Live view. Tap to focus." hidden>
        <div id="aim" hidden></div>
        <div id="count" role="timer" hidden></div>
        <div id="recording" hidden>Recording</div>
        <div id="news" role="status" hidden></div>
      </main>
      <section id="controls" aria-label="Camera controls">
        <div id="dial" role="slider" tabindex="0" hidden><canvas></canvas><div id="now"></div><button id="auto" hidden>Auto</button></div>
        <div id="settings"></div>
        <div id="bar">
          <button id="last" aria-label="Photos" disabled></button>
          <button id="shutter" aria-label="Take photo" disabled></button>
          <div id="side"><button id="timer" aria-label="Timer: off">Timer</button><button id="more" aria-label="More settings">More</button></div>
        </div>
      </section>
    </div>
    <dialog id="sheet"><h2 tabindex="-1" autofocus>Camera</h2><div id="lists"></div>
      <button class="wide" id="unfocused">Take Photo Without Focusing</button>
      <button class="wide" id="movie">Record Movie</button>
      <button class="wide main" id="done">Done</button>
    </dialog>
    <section id="photos" aria-label="Photos" hidden>
      <header><button id="back">Back</button><div id="name"></div><div><button id="older" aria-label="Older photo">‹</button> <button id="newer" aria-label="Newer photo">›</button></div></header>
      <img id="large" alt="">
      <div id="marks"></div>
    </section>
    <div id="offline" role="alert" hidden>The Mac does not answer. Is this device on its network, and the remote still on?</div>
    <script>
    'use strict';
    const $ = id => document.getElementById(id), base = location.pathname.replace(/\/?$/, '/');
    let state = { dials: [], lists: [], photos: [] }, chosen = null, open = null;
    // The newest wish for each setting. Until the camera has it, the screen shows the wish and not the older value.
    const wishes = new Map(), sending = new Set();
    const newID = () => Array.from(crypto.getRandomValues(new Uint8Array(12)), n => n.toString(16).padStart(2, '0')).join('');

    async function act(kind, more = {}) {
      try {
        const r = await fetch(base + 'do', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id: newID(), kind, ...more }) });
        if (r.status === 409) say('Not possible right now.');
        return r.ok;
      } catch { say('Not sent. The Mac did not answer.'); return false; }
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

    // The dial
    const canvas = document.querySelector('#dial canvas'), STEP = 30;
    let at = 0, drag = null, isMoving = false;
    const dial = () => { const found = state.dials.find(d => d.id === chosen); return found && shown(found); };
    function paint() {
      const setting = dial(), w = canvas.clientWidth, h = canvas.clientHeight, scale = devicePixelRatio || 1;
      if (!setting || !w) return;
      if (canvas.width !== Math.round(w * scale)) canvas.width = Math.round(w * scale);
      if (canvas.height !== Math.round(h * scale)) canvas.height = Math.round(h * scale);
      const c = canvas.getContext('2d'), r = Math.max(w * .9, 320), cy = r + 12;
      c.setTransform(scale, 0, 0, scale, 0, 0); c.clearRect(0, 0, w, h);
      c.strokeStyle = '#4a515c'; c.lineWidth = 3; c.beginPath(); c.arc(w / 2, cy, r, Math.PI, 2 * Math.PI); c.stroke();
      c.font = '600 14px -apple-system, system-ui, sans-serif'; c.textAlign = 'center';
      const stops = new Set(setting.stops), edge = w / 2 - (setting.canBeAuto ? 74 : 30);
      let end = -Infinity;
      setting.choices.forEach((name, i) => {
        const angle = (i - at) * STEP / r; if (Math.abs(angle) > .8) return;
        const isStop = stops.has(i), fade = 1 - Math.abs(angle) / .85, isNow = Math.abs(i - at) < .5;
        c.save(); c.translate(w / 2, cy); c.rotate(angle); c.globalAlpha = Math.max(fade, .15);
        c.fillStyle = isStop ? '#f4f5f6' : '#8b939e'; c.fillRect(-1.25, -r + 8, 2.5, isStop ? 16 : 9);
        const middle = Math.sin(angle) * (r - 42), half = c.measureText(name).width / 2 + 5;
        // Names that would touch each other or the Auto button stay away.
        if (isStop && !isNow && Math.abs(middle) < edge && middle - half > end && Math.abs(middle) > half) { c.fillStyle = '#c9ced5'; c.fillText(name, 0, -r + 42); end = middle + half; }
        c.restore();
      });
      c.fillStyle = '#1a50ff'; c.strokeStyle = '#fff'; c.lineWidth = 2; c.beginPath(); c.arc(w / 2, 12, 6, 0, 7); c.fill(); c.stroke();
    }
    function settle() {
      const setting = dial(); if (!setting || drag) { isMoving = false; return; }
      const goal = setting.place ?? at, gap = goal - at;
      at = Math.abs(gap) < .02 || matchMedia('(prefers-reduced-motion: reduce)').matches ? goal : at + gap * .3;
      paint();
      if (at !== goal) requestAnimationFrame(settle); else isMoving = false;
    }
    function move() { if (!isMoving && !drag) { isMoving = true; requestAnimationFrame(settle); } }
    function turnTo(index) {
      const setting = dial(); if (!setting || !setting.choices.length) return;
      const next = Math.min(Math.max(index, 0), setting.choices.length - 1);
      if (next !== setting.place || setting.isAuto) set(setting, next);
      draw();
    }
    $('dial').addEventListener('pointerdown', e => {
      if (e.target === $('auto') || !dial()?.choices.length) return;
      $('dial').setPointerCapture(e.pointerId); drag = { x: e.clientX, from: at, last: Math.round(at) };
    });
    $('dial').addEventListener('pointermove', e => {
      const setting = dial(); if (!drag || !setting) return;
      at = Math.min(Math.max(drag.from - (e.clientX - drag.x) / STEP, -.4), setting.choices.length - .6);
      const index = Math.min(Math.max(Math.round(at), 0), setting.choices.length - 1);
      if (index !== drag.last) { drag.last = index; turnTo(index); }
      paint();
    });
    for (const end of ['pointerup', 'pointercancel']) $('dial').addEventListener(end, () => { drag = null; move(); });
    $('dial').addEventListener('keydown', e => {
      if (e.target !== $('dial')) return;
      const by = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[e.key], setting = dial();
      if (by && setting) { e.preventDefault(); turnTo((setting.place ?? Math.round(at)) + by); }
    });
    $('auto').onclick = () => { const setting = dial(); if (setting) { wishes.delete(setting.id); act('reset', { setting: setting.id }).then(refresh); } };

    // The shutter
    const waits = [0, 2, 5, 10]; let wait = 0, counting = null;
    $('timer').onclick = () => { wait = waits[(waits.indexOf(wait) + 1) % waits.length]; draw(); };
    function stopCount() { clearInterval(counting); counting = null; $('count').hidden = true; draw(); }
    function press(more) {
      if (counting) return stopCount();
      if (!wait || state.isRecording || state.shutter === 'Stop Series') return act('shutter', more);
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
      let last = null, number = -1;
      for (;;) {
        if (document.hidden || open || !state.hasLiveView) { await new Promise(done => setTimeout(done, 200)); continue; }
        try {
          const r = await fetch(base + 'live?after=' + number);
          if (r.status === 200) {
            number = r.headers.get('X-Picture') || -1;
            const next = URL.createObjectURL(await r.blob()), picture = new Image();
            picture.src = next; await picture.decode();
            $('live').src = next; $('live').hidden = false; $('none').hidden = true;
            if (last) URL.revokeObjectURL(last); last = next;
          } else { await new Promise(done => setTimeout(done, r.status === 204 ? 15 : 500)); }
        } catch { await new Promise(done => setTimeout(done, 500)); }
      }
    }

    // Photos
    const picture = (id, size) => base + 'photo/' + encodeURIComponent(id) + '?size=' + size;
    function look(id) { open = id; $('photos').hidden = false; $('large').src = picture(id, 1600); drawPhoto(); }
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
        button('Reject', 'Reject', photo.flag === 'reject', mark('flag', { flag: photo.flag === 'reject' ? null : 'reject' }), 'word'),
        ...[1, 2, 3, 4, 5].map(n => button(n <= photo.stars ? '★' : '☆', n + (n === 1 ? ' star' : ' stars'), false, mark('stars', { stars: n === photo.stars ? 0 : n }))),
        button('Pick', 'Pick', photo.flag === 'pick', mark('flag', { flag: photo.flag === 'pick' ? null : 'pick' }), 'word'));
    }
    $('last').onclick = () => { if (state.photos[0]) look(state.photos[0].id); };
    $('back').onclick = () => { open = null; $('photos').hidden = true; };
    $('older').onclick = () => step(1); $('newer').onclick = () => step(-1);
    let swipe = null;
    $('large').addEventListener('touchstart', e => { swipe = e.touches.length === 1 ? e.touches[0].clientX : null; }, { passive: true });
    $('large').addEventListener('touchend', e => { if (swipe === null) return; const by = e.changedTouches[0].clientX - swipe; if (Math.abs(by) > 50) step(by < 0 ? 1 : -1); swipe = null; });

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
      $('camera').textContent = state.camera || 'No camera'; $('shoot').textContent = state.shoot || '';
      $('left').textContent = [state.photosLeft == null ? null : state.photosLeft + ' left', state.battery == null ? null : state.battery + '%'].filter(Boolean).join(' · ');
      if (!state.hasLiveView) { $('live').hidden = true; $('none').hidden = false; $('none').textContent = isOn ? 'Waiting for the live view' : 'Connect the camera to the Mac'; $('aim').hidden = true; }
      if (!state.dials.some(d => d.id === chosen)) chosen = state.dials[0]?.id ?? null;
      const setting = dial();
      $('dial').hidden = !setting;
      if (setting) {
        $('now').textContent = setting.value; $('auto').hidden = !setting.canBeAuto; $('auto').classList.toggle('on', setting.isAuto); $('auto').setAttribute('aria-pressed', setting.isAuto);
        $('dial').setAttribute('aria-label', setting.title); $('dial').setAttribute('aria-valuetext', setting.value);
        $('dial').setAttribute('aria-valuemin', 0); $('dial').setAttribute('aria-valuemax', Math.max(setting.choices.length - 1, 0)); $('dial').setAttribute('aria-valuenow', setting.place ?? 0);
        move();
      }
      const key = JSON.stringify([chosen, state.dials.map(shown).map(d => [d.id, d.value, d.isAuto])]);
      if ($('settings').dataset.key !== key) {
        const held = document.activeElement?.dataset?.setting; $('settings').dataset.key = key;
        $('settings').replaceChildren(...state.dials.map(shown).map(d => {
          const b = document.createElement('button'), name = document.createElement('small'), value = document.createElement('b');
          name.textContent = d.title; value.textContent = d.value; if (d.isAuto) { const dot = document.createElement('i'); value.prepend(dot); }
          b.append(name, value); b.dataset.setting = d.id; b.setAttribute('aria-pressed', d.id === chosen); b.setAttribute('aria-label', d.title + ' ' + d.value + (d.isAuto ? ', automatic' : ''));
          b.onclick = () => { chosen = d.id; at = shown(d).place ?? at; draw(); }; return b;
        }));
        if (held) $('settings').querySelector('[data-setting="' + held + '"]')?.focus();
      }
      const stops = state.isRecording || state.shutter === 'Stop Series' || counting;
      $('shutter').disabled = !isOn; $('shutter').classList.toggle('stop', !!stops); $('shutter').classList.toggle('busy', !!state.isShooting);
      $('shutter').textContent = stops ? '■' : ''; $('shutter').setAttribute('aria-label', counting ? 'Stop the timer' : state.isRecording ? 'Stop recording' : state.shutter || 'Take photo');
      $('timer').textContent = wait ? wait + ' s' : 'Timer'; $('timer').classList.toggle('on', !!wait); $('timer').setAttribute('aria-label', wait ? 'Timer: ' + wait + ' seconds' : 'Timer: off');
      $('recording').hidden = !state.isRecording;
      $('movie').hidden = !state.canRecord && !state.isRecording; $('movie').textContent = state.isRecording ? 'Stop Recording' : 'Record Movie';
      $('unfocused').disabled = !isOn; $('more').disabled = !isOn;
      const newest = state.photos[0]; $('last').disabled = !newest;
      if (newest && $('last').dataset.id !== newest.id) { $('last').dataset.id = newest.id; const small = new Image(); small.alt = 'Newest photo'; small.src = picture(newest.id, 300); $('last').replaceChildren(small); }
      if (!newest) { $('last').replaceChildren(); delete $('last').dataset.id; }
      if (Date.now() - tapped > 400 && !$('live').hidden) aim(state.focus || null);
      news(); if (open) drawPhoto(); if ($('sheet').open) drawLists();
    }
    let isAsking = false;
    async function refresh() {
      if (isAsking) return; isAsking = true;
      try { const r = await fetch(base + 'state'); if (!r.ok) throw 0; state = await r.json(); $('offline').hidden = true; draw(); }
      catch { $('offline').hidden = false; }
      isAsking = false;
    }
    addEventListener('resize', paint);
    document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });
    (async () => { for (;;) { if (!document.hidden) await refresh(); await new Promise(done => setTimeout(done, 250)); } })();
    watch();
    </script>
    </body>
    </html>
    """#
}
