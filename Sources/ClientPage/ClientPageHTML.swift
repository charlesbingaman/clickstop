import Words

/// The page itself, in one piece, so that it needs nothing from the internet.
enum ClientPageHTML {
    static func text(key: String) -> String { #"""
    <!DOCTYPE html>
    <html lang="\#(WordTable.shared.language)">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <meta name="theme-color" content="#101215">
    <meta name="key" content="\#(key)">
    <title>\#(word("Photos"))</title>
    <style>
    :root { color-scheme: dark; --ground: #101215; --panel: #1a1d22; --ink: #f4f5f6; --soft: #a9b0b9; --blue: #1a50ff; --strip: 0px; }
    body.offline { --strip: 44px; }
    body.offline #offline { display: block; }
    body.offline header { padding-top: calc(max(20px, env(safe-area-inset-top)) + 44px); }
    * { box-sizing: border-box; }
    html, body { height: 100%; margin: 0; }
    body { background: var(--ground); color: var(--ink); font: 17px/1.4 -apple-system, system-ui, "Segoe UI", Roboto, sans-serif;
      -webkit-tap-highlight-color: transparent; }
    button { font: inherit; color: inherit; background: none; border: 0; padding: 0; cursor: pointer; }
    button:focus-visible, textarea:focus-visible { outline: 3px solid var(--blue); outline-offset: 3px; }
    header { padding: max(20px, env(safe-area-inset-top)) 20px 14px; display: flex; flex-wrap: wrap; gap: 10px 20px; align-items: end; justify-content: space-between; }
    h1 { font-size: 28px; line-height: 1.15; margin: 0; font-weight: 650; letter-spacing: -.01em; overflow-wrap: anywhere; }
    header p { margin: 4px 0 0; color: var(--soft); }
    .tabs { display: flex; gap: 4px; background: var(--panel); border-radius: 12px; padding: 4px; }
    .tabs button { min-height: 44px; padding: 0 16px; border-radius: 9px; color: var(--soft); }
    .tabs [aria-selected=true] { background: #343942; color: var(--ink); }
    #grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(44vw, 230px), 1fr)); gap: 10px; padding: 6px 14px max(24px, env(safe-area-inset-bottom)); }
    .tile { position: relative; background: #777; aspect-ratio: 3 / 2; border-radius: 6px; overflow: hidden; }
    @supports not (aspect-ratio: 1) { .tile { height: 30vw; max-height: 160px; } }
    .tile > button:first-child { display: block; width: 100%; height: 100%; }
    .tile img { width: 100%; height: 100%; object-fit: contain; display: block; }
    .love { position: absolute; right: 4px; bottom: 4px; width: 48px; height: 48px; display: grid; place-items: center; }
    .love::before { content: ""; position: absolute; inset: 4px; border-radius: 50%; background: rgba(16, 18, 21, .6); }
    .love svg, #loved svg { position: relative; width: 24px; height: 24px; fill: none; stroke: #fff; stroke-width: 1.8; }
    [aria-pressed=true] svg { fill: #fff !important; }
    .count { position: absolute; left: 8px; bottom: 8px; background: rgba(16, 18, 21, .8); border-radius: 9px; padding: 2px 8px; font-size: 13px; pointer-events: none; }
    #empty { color: var(--soft); padding: 60px 24px; text-align: center; }
    #viewer { position: fixed; inset: 0; background: #777; display: none; touch-action: pan-y; }
    #viewer.open { display: block; }
    #stage { position: absolute; inset: 0; display: grid; place-items: center; }
    #frame { position: relative; line-height: 0; }
    #picture { max-width: 100vw; max-height: 100vh; max-height: 100dvh; display: block; }
    .pin::after { content: ""; position: absolute; inset: -8px; }
    .pin { position: absolute; width: 30px; height: 30px; margin: -15px 0 0 -15px; border-radius: 50%; background: var(--blue); color: #fff; font-size: 15px; line-height: 30px; text-align: center; box-shadow: 0 0 0 2px #fff, 0 2px 6px rgba(0, 0, 0, .4); }
    .bar { position: absolute; left: 50%; transform: translateX(-50%); bottom: max(18px, env(safe-area-inset-bottom)); display: flex; align-items: center; gap: 4px;
      background: rgba(26, 29, 34, .82); -webkit-backdrop-filter: blur(20px); backdrop-filter: blur(20px); border-radius: 30px; padding: 4px 8px; max-width: calc(100vw - 20px); }
    .bar button { min-width: 52px; height: 52px; display: flex; gap: 8px; align-items: center; justify-content: center; padding: 0 12px; border-radius: 26px; white-space: nowrap; }
    .bar button:disabled { opacity: .35; cursor: default; }
    .bar button.on { background: var(--blue); }
    #place { color: var(--soft); font-size: 15px; padding: 0 8px; white-space: nowrap; font-variant-numeric: tabular-nums; }
    #back { position: absolute; left: 14px; top: calc(max(14px, env(safe-area-inset-top)) + var(--strip)); height: 48px; padding: 0 18px; border-radius: 24px; background: rgba(26, 29, 34, .82); }
    #hint { position: absolute; top: calc(max(14px, env(safe-area-inset-top)) + 58px + var(--strip)); left: 50%; white-space: nowrap; pointer-events: none; transform: translateX(-50%); background: var(--panel); border-radius: 22px; padding: 10px 18px; display: none; }
    dialog { border: 0; border-radius: 18px; background: var(--panel); color: var(--ink); width: min(440px, calc(100vw - 32px)); padding: 20px; }
    dialog.plain { position: fixed; z-index: 4; top: 20px; left: 0; right: 0; margin: auto; box-shadow: 0 0 0 100vmax rgba(0, 0, 0, .5); }
    dialog.plain:not([open]) { display: none; }
    dialog::backdrop { background: rgba(0, 0, 0, .5); }
    dialog h2 { font-size: 20px; margin: 0 0 12px; }
    #read { overflow-wrap: anywhere; white-space: pre-wrap; margin: 0; }
    #unsent { color: #ffb340; margin: 10px 0 0; }
    dialog ol { margin: 0 0 14px; padding-left: 24px; }
    textarea { width: 100%; min-height: 96px; font: inherit; color: inherit; background: var(--ground); border: 1px solid #7a828d; border-radius: 10px; padding: 10px 12px; }
    .choices { display: flex; justify-content: flex-end; gap: 10px; margin-top: 14px; }
    .choices button { min-height: 44px; padding: 0 18px; border-radius: 11px; background: #343942; }
    .choices .main { background: var(--blue); color: #fff; }
    #offline { position: fixed; inset: 0 0 auto; z-index: 2; background: #ff9f0a; color: #000; text-align: center; padding: max(10px, env(safe-area-inset-top)) 10px 10px; display: none; }
    @media (max-width: 560px) { .bar .word { display: none; } #place { padding: 0 4px; } }
    \#(PageLockHTML.style)
    </style>
    </head>
    <body>
    <header>
      <div><h1 id="title">\#(word("Photos"))</h1><p>\#(word("Tap the hearts of the photos you love. The photographer sees it at once."))</p></div>
      <div class="tabs" role="tablist">
        <button role="tab" id="tab-all" aria-selected="true">\#(word("All"))</button>
        <button role="tab" id="tab-loved" aria-selected="false">\#(word("Favorites"))</button>
        <button role="tab" id="tab-live" aria-selected="false">\#(word("Live"))</button>
      </div>
    </header>
    <main id="grid"></main>
    <p id="empty" hidden></p>
    <section id="viewer" aria-label="\#(word("Photo"))">
      <div id="stage"><div id="frame"><img id="picture" alt=""><div id="pins"></div></div></div>
      <button id="back">\#(word("Back"))</button>
      <div id="hint">\#(word("Tap the place you mean"))</div>
      <div class="bar">
        <button id="previous" aria-label="\#(word("Previous photo"))"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" aria-hidden="true"><path d="M15 4 7 12l8 8"/></svg></button>
        <button id="loved" aria-pressed="false"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 20.5S3.5 15.6 3.5 9.4A4.7 4.7 0 0 1 12 6.6a4.7 4.7 0 0 1 8.500 2.800c0 6.200-8.500 11.100-8.500 11.100Z"/></svg><span class="word">\#(word("Love"))</span></button>
        <button id="note"><span>\#(word("Note"))</span></button>
        <span id="place"></span>
        <button id="next" aria-label="\#(word("Next photo"))"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" aria-hidden="true"><path d="m9 4 8 8-8 8"/></svg></button>
      </div>
    </section>
    <dialog id="reading"><h2>\#(word("Note"))</h2><p id="read"></p><div class="choices"><button class="main" id="readDone">\#(word("Done"))</button></div></dialog>
    <dialog id="writing"><form><h2>\#(word("Note for the photographer"))</h2><ol id="written"></ol>
      <textarea id="words" maxlength="500" aria-label="\#(word("Your note"))"></textarea>
      <p id="unsent" role="alert" hidden>\#(word("Not sent. Try again."))</p>
      <div class="choices"><button type="button" id="unwritten">\#(word("Cancel"))</button><button class="main" id="send">\#(word("Send"))</button></div></form></dialog>
    \#(PageLockHTML.entry)
    <div id="offline" role="status">\#(word("No connection to the studio. Trying again."))</div>
    <script>
    \#(PageLockHTML.script)
    const $ = id => document.getElementById(id), { ask, show } = Door;
    // Puts values into a text: "%@" takes the next one, and "%2$@" the second.
    const fill = (text, ...values) => { let next = 0; return text.replace(/%(?:(\d)\$)?@/g, (_, place) => values[place ? place - 1 : next++]); };
    const heart = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 20.5S3.500 15.600 3.500 9.400A4.700 4.700 0 0 1 12 6.600a4.700 4.700 0 0 1 8.500 2.800c0 6.200-8.500 11.100-8.500 11.100Z"/></svg>';
    let state = { title: '', photos: [], hasLiveView: false }, tab = 'all', open = null, placing = false, spot = null, drawn = '', live = false;
    const url = (id, size) => '/photo/' + encodeURIComponent(id) + '?size=' + size;
    // In Favorites, a photo that is open stays until it is left, so that a wrong tap can be taken back.
    let kept = new Set();
    const list = () => tab === 'loved' ? state.photos.filter(p => p.isLoved || kept.has(p.id)) : state.photos;
    const send = (path, body) => ask('POST', '/' + path, body)
      .then(r => { if (!r.ok) throw new Error(r.status); refresh(); return true; }).catch(() => { refresh(); return false; });

    function love(photo) { if (open) kept.add(photo.id); photo.isLoved = !photo.isLoved; draw(); send('love/' + encodeURIComponent(photo.id), { isLoved: photo.isLoved }); }

    function tile(photo) {
      const box = document.createElement('div'); box.className = 'tile';
      const show = document.createElement('button'); show.setAttribute('aria-label', fill('\#(word("Open %@"))', photo.name));
      const image = document.createElement('img'); image.alt = ''; image.dataset.photo = photo.id; nearby.observe(image);
      show.append(image); show.onclick = () => look(photo.id);
      const like = document.createElement('button'); like.className = 'love'; like.innerHTML = heart;
      box.append(show, like);
      const count = document.createElement('span'); count.className = 'count'; box.append(count);
      box.update = p => {
        like.setAttribute('aria-pressed', p.isLoved); like.setAttribute('aria-label', fill('\#(word("Love %@"))', p.name)); like.onclick = () => love(p);
        count.hidden = !p.notes.length; count.textContent = p.notes.length === 1 ? '\#(word("1 note"))' : fill('\#(word("%@ notes"))', p.notes.length);
      };
      return box;
    }

    const tiles = new Map();
    // Only the small pictures that are near the screen, four at a time, so that a heart never waits for them.
    const wanted = new Set(); let loading = 0;
    const nearby = new IntersectionObserver(all => {
      for (const { target, isIntersecting } of all) if (isIntersecting) wanted.add(target); else wanted.delete(target);
      fill();
    }, { rootMargin: '800px' });
    async function fill() {
      while (loading < 4 && wanted.size) {
        const [image] = wanted; wanted.delete(image); loading++;
        ask('GET', url(image.dataset.photo, 600)).then(r => {
          if (!r.ok) throw 0;
          nearby.unobserve(image); image.src = URL.createObjectURL(new Blob([r.bytes], { type: 'image/jpeg' })); image.onload = () => URL.revokeObjectURL(image.src);
        }).catch(() => {}).finally(() => { loading--; fill(); });
      }
    }
    function draw() {
      $('title').textContent = state.title || '\#(word("Photos"))'; document.title = state.title || '\#(word("Photos"))';
      $('tab-live').hidden = !state.hasLiveView;
      for (const name of ['all', 'loved', 'live']) $('tab-' + name).setAttribute('aria-selected', tab === name);
      const photos = list(), key = photos.map(p => p.id).join();
      for (const p of photos) { if (!tiles.has(p.id)) tiles.set(p.id, tile(p)); tiles.get(p.id).update(p); }
      if (key !== drawn) { $('grid').replaceChildren(...photos.map(p => tiles.get(p.id))); drawn = key; }
      $('empty').hidden = photos.length > 0;
      $('empty').textContent = tab === 'loved' ? '\#(word("No favorites yet. Tap the heart on a photo."))' : '\#(word("The first photo appears here as soon as it is taken."))';
      if (live) return;
      const at = photos.findIndex(p => p.id === open), photo = photos[at];
      if (!photo) { if (open) close(); return; }
      $('loved').setAttribute('aria-pressed', photo.isLoved);
      $('place').textContent = fill('\#(word("%@ of %@"))', at + 1, photos.length);
      $('previous').disabled = at === 0; $('next').disabled = at === photos.length - 1;
      $('pins').replaceChildren(...photo.notes.map((note, i) => {
        const pin = document.createElement('button'); pin.className = 'pin'; pin.textContent = i + 1;
        pin.setAttribute('aria-label', fill('\#(word("Note %@: %@"))', i + 1, note.text));
        pin.onclick = event => { if (placing) return; event.stopPropagation(); $('read').textContent = note.text; $('reading').showModal(); };
        pin.style.left = note.x * 100 + '%'; pin.style.top = note.y * 100 + '%'; return pin;
      }));
    }

    function controls(on) { for (const id of ['previous', 'loved', 'note', 'next', 'place']) $(id).style.display = on ? '' : 'none'; document.querySelector('.bar').style.display = on ? '' : 'none'; }
    function look(id) { live = false; open = id; place(false); controls(true); $('viewer').className = 'open'; show($('picture'), url(id, 2048)); draw();
      const photos = list(), at = photos.findIndex(p => p.id === id); for (const p of [photos[at + 1], photos[at - 1]]) if (p) Door.picture(url(p.id, 2048)).catch(() => {}); }
    function close() { open = null; kept.clear(); live = false; place(false); $('viewer').className = ''; Door.clear($('picture')); if (tab === 'live') tab = 'all'; draw(); }
    function step(by) { const photos = list(), p = photos[photos.findIndex(p => p.id === open) + by]; if (p && !live) look(p.id); }
    function place(on) { placing = on; $('hint').style.display = on ? 'block' : 'none'; $('note').className = on ? 'on' : ''; }

    async function watch() {
      let last = null;
      while (live) {
        try {
          const r = await ask('GET', '/live'); if (!r.ok) throw 0;
          const next = URL.createObjectURL(new Blob([r.bytes], { type: 'image/jpeg' }));
          if (live) { $('picture').src = next; if (last) URL.revokeObjectURL(last); last = next; }
          await new Promise(done => setTimeout(done, 120));
        } catch { await new Promise(done => setTimeout(done, 1000)); }
      }
      if (last) URL.revokeObjectURL(last);
    }

    $('tab-all').onclick = () => { tab = 'all'; draw(); };
    $('tab-loved').onclick = () => { tab = 'loved'; draw(); };
    $('tab-live').onclick = () => { tab = 'live'; open = null; live = true; Door.clear($('picture')); controls(false); $('pins').replaceChildren(); $('viewer').className = 'open'; draw(); watch(); };
    $('back').onclick = close;
    $('previous').onclick = () => step(-1);
    $('next').onclick = () => step(1);
    $('loved').onclick = () => { const p = state.photos.find(p => p.id === open); if (p) love(p); };
    $('note').onclick = () => place(!placing);
    $('frame').onclick = event => {
      if (!placing) return;
      const box = $('picture').getBoundingClientRect();
      spot = { x: Math.min(Math.max((event.clientX - box.left) / box.width, 0), 1), y: Math.min(Math.max((event.clientY - box.top) / box.height, 0), 1) };
      place(false); $('words').value = ''; $('unsent').hidden = true;
      const photo = state.photos.find(p => p.id === open);
      $('written').replaceChildren(...photo.notes.map(n => { const item = document.createElement('li'); item.textContent = n.text; return item; }));
      $('writing').showModal(); $('words').focus();
    };
    $('readDone').onclick = () => $('reading').close();
    $('unwritten').onclick = () => $('writing').close();
    // The note stays on screen until the Mac has it.
    $('writing').querySelector('form').onsubmit = async event => {
      event.preventDefault();
      const text = $('words').value.trim();
      if (!text || !open || $('send').disabled) return;
      $('send').disabled = true; $('unsent').hidden = true;
      const isSent = await send('note/' + encodeURIComponent(open), { x: spot.x, y: spot.y, text });
      $('send').disabled = false;
      if (isSent) $('writing').close(); else $('unsent').hidden = false;
    };
    addEventListener('keydown', event => {
      if (!open && !live || $('writing').open || $('reading').open) return;
      if (event.key === 'ArrowLeft') step(-1); if (event.key === 'ArrowRight') step(1); if (event.key === 'Escape') close();
    });
    let from = null;
    $('stage').addEventListener('touchstart', e => { from = e.touches.length === 1 ? e.touches[0].clientX : null; }, { passive: true });
    $('stage').addEventListener('touchend', e => {
      if (from === null || placing) return;
      const by = e.changedTouches[0].clientX - from; if (Math.abs(by) > 60) step(by < 0 ? 1 : -1); from = null;
    });

    async function refresh() {
      try {
        const r = await ask('GET', '/state'); if (!r.ok) throw 0;
        state = r.json(); document.body.classList.remove('offline'); draw();
      } catch { document.body.classList.add('offline'); }
    }
    (async () => { for (;;) { if (!document.hidden) await refresh(); await new Promise(done => setTimeout(done, 1500)); } })();
    window.isReady = true;
    </script>
    \#(PageLockHTML.old)
    </body>
    </html>
    """# }
}
