import Foundation
import Words

/// A text of the pages in the language of the Mac, made safe for a page and for a text of its script.
func word(_ key: String) -> String {
    [("&", "&amp;"), ("<", "&lt;"), ("'", "\u{2019}"), ("\"", "&quot;"), ("\\", "")].reduce(loc(key: key)) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
}

/// The part that both pages share: how a browser gets in with a code, and how it encrypts everything after that.
enum PageLockHTML {
    static let style = #"""
    #entry { position: fixed; inset: 0; z-index: 10; display: grid; place-items: center; overflow: auto; background: #101215; color: #f4f5f6; text-align: center;
      padding: max(24px, env(safe-area-inset-top)) max(24px, env(safe-area-inset-right)) max(24px, env(safe-area-inset-bottom)) max(24px, env(safe-area-inset-left)); }
    #entry[hidden] { display: none; }
    #entry form { width: min(340px, 100%); display: grid; gap: 14px; }
    #entry h1 { font-size: 26px; line-height: 1.2; font-weight: 650; margin: 0; }
    #entry p { margin: 0; color: #a9b0b9; text-wrap: balance; }
    #entry p[role=alert] { color: #ffb340; min-height: 1.4em; }
    #entry input { width: 100%; height: 64px; border: 1px solid #7a828d; border-radius: 14px; background: #1d2025; color: inherit; font: 600 32px/1 -apple-system, system-ui, sans-serif;
      font-variant-numeric: tabular-nums; letter-spacing: .14em; text-align: center; -webkit-user-select: text; user-select: text; }
    #entry input:focus-visible { outline: 3px solid #7d9bff; outline-offset: 2px; }
    #entry button { min-height: 52px; border-radius: 14px; background: #1a50ff; color: #fff; font-weight: 600; }
    #entry button:disabled { opacity: .5; }
    """#

    static let entry = #"""
    <section id="entry" aria-label="\#(word("Code"))" hidden>
      <form>
        <h1>\#(word("Enter the code"))</h1>
        <p>\#(word("Point the camera at the code on the Mac, or type the number beside it."))</p>
        <input id="digits" inputmode="numeric" autocomplete="off" maxlength="9" aria-label="\#(word("Number on the Mac"))" enterkeyhint="go">
        <p id="why" role="alert"></p>
        <button id="enter">\#(word("Connect"))</button>
      </form>
    </section>
    """#

    /// For a browser that cannot even read the script before it.
    static let old = #"""
    <div id="old" style="position: fixed; top: 0; left: 0; right: 0; bottom: 0; z-index: 20; background: #101215; color: #f4f5f6; padding: 48px 24px; text-align: center" hidden>\#(word("This browser is too old for this page. Update it, or open the page with another browser or device."))</div>
    <script>if (!window.isReady) { document.getElementById('old').removeAttribute('hidden'); document.getElementById('old').style.display = 'block'; }</script>
    """#

    /// Noise_IK_25519_ChaChaPoly_SHA512, the browser's side. The Mac's is in NoiseReply.swift.
    static let noise = #"""
    'use strict';
    const Noise = (() => {
      const { crypto_scalarmult: multiply, crypto_scalarmult_base: multiplyBase, crypto_onetimeauth: authenticate } = nacl.lowlevel;
      const join = (...parts) => {
        const all = new Uint8Array(parts.reduce((sum, part) => sum + part.length, 0)); let at = 0;
        for (const part of parts) { all.set(part, at); at += part.length; }
        return all;
      };
      const words = (bytes, count) => { const view = new DataView(bytes.buffer, bytes.byteOffset); return Array.from({ length: count }, (_, i) => view.getUint32(i * 4, true)); };

      // ChaCha20 of RFC 8439, with Noise's nonce: four zero bytes, then the number. Changes `data`, which must own its memory.
      function chacha(key, number, counter, data) {
        const [k0, k1, k2, k3, k4, k5, k6, k7] = words(key, 8), low = number >>> 0, high = Math.floor(number / 4294967296);
        const whole = data.length >>> 6, all = new Uint32Array(data.buffer, 0, whole << 4), block = new Uint32Array(16), rest = new Uint8Array(block.buffer);
        for (let i = 0; i << 6 < data.length; i++, counter++) {
          let a0 = 0x61707865, a1 = 0x3320646e, a2 = 0x79622d32, a3 = 0x6b206574, b0 = k0, b1 = k1, b2 = k2, b3 = k3, c0 = k4, c1 = k5, c2 = k6, c3 = k7, d0 = counter, d1 = 0, d2 = low, d3 = high;
          for (let round = 0; round < 10; round++) {
            a0 = a0 + b0 | 0; d0 ^= a0; d0 = d0 << 16 | d0 >>> 16; c0 = c0 + d0 | 0; b0 ^= c0; b0 = b0 << 12 | b0 >>> 20; a0 = a0 + b0 | 0; d0 ^= a0; d0 = d0 << 8 | d0 >>> 24; c0 = c0 + d0 | 0; b0 ^= c0; b0 = b0 << 7 | b0 >>> 25;
            a1 = a1 + b1 | 0; d1 ^= a1; d1 = d1 << 16 | d1 >>> 16; c1 = c1 + d1 | 0; b1 ^= c1; b1 = b1 << 12 | b1 >>> 20; a1 = a1 + b1 | 0; d1 ^= a1; d1 = d1 << 8 | d1 >>> 24; c1 = c1 + d1 | 0; b1 ^= c1; b1 = b1 << 7 | b1 >>> 25;
            a2 = a2 + b2 | 0; d2 ^= a2; d2 = d2 << 16 | d2 >>> 16; c2 = c2 + d2 | 0; b2 ^= c2; b2 = b2 << 12 | b2 >>> 20; a2 = a2 + b2 | 0; d2 ^= a2; d2 = d2 << 8 | d2 >>> 24; c2 = c2 + d2 | 0; b2 ^= c2; b2 = b2 << 7 | b2 >>> 25;
            a3 = a3 + b3 | 0; d3 ^= a3; d3 = d3 << 16 | d3 >>> 16; c3 = c3 + d3 | 0; b3 ^= c3; b3 = b3 << 12 | b3 >>> 20; a3 = a3 + b3 | 0; d3 ^= a3; d3 = d3 << 8 | d3 >>> 24; c3 = c3 + d3 | 0; b3 ^= c3; b3 = b3 << 7 | b3 >>> 25;
            a0 = a0 + b1 | 0; d3 ^= a0; d3 = d3 << 16 | d3 >>> 16; c2 = c2 + d3 | 0; b1 ^= c2; b1 = b1 << 12 | b1 >>> 20; a0 = a0 + b1 | 0; d3 ^= a0; d3 = d3 << 8 | d3 >>> 24; c2 = c2 + d3 | 0; b1 ^= c2; b1 = b1 << 7 | b1 >>> 25;
            a1 = a1 + b2 | 0; d0 ^= a1; d0 = d0 << 16 | d0 >>> 16; c3 = c3 + d0 | 0; b2 ^= c3; b2 = b2 << 12 | b2 >>> 20; a1 = a1 + b2 | 0; d0 ^= a1; d0 = d0 << 8 | d0 >>> 24; c3 = c3 + d0 | 0; b2 ^= c3; b2 = b2 << 7 | b2 >>> 25;
            a2 = a2 + b3 | 0; d1 ^= a2; d1 = d1 << 16 | d1 >>> 16; c0 = c0 + d1 | 0; b3 ^= c0; b3 = b3 << 12 | b3 >>> 20; a2 = a2 + b3 | 0; d1 ^= a2; d1 = d1 << 8 | d1 >>> 24; c0 = c0 + d1 | 0; b3 ^= c0; b3 = b3 << 7 | b3 >>> 25;
            a3 = a3 + b0 | 0; d2 ^= a3; d2 = d2 << 16 | d2 >>> 16; c1 = c1 + d2 | 0; b0 ^= c1; b0 = b0 << 12 | b0 >>> 20; a3 = a3 + b0 | 0; d2 ^= a3; d2 = d2 << 8 | d2 >>> 24; c1 = c1 + d2 | 0; b0 ^= c1; b0 = b0 << 7 | b0 >>> 25;
          }
          const target = i < whole ? all : block, at = i < whole ? i << 4 : 0;
          if (target === block) block.fill(0);
          target[at] ^= a0 + 0x61707865; target[at + 1] ^= a1 + 0x3320646e; target[at + 2] ^= a2 + 0x79622d32; target[at + 3] ^= a3 + 0x6b206574;
          target[at + 4] ^= b0 + k0; target[at + 5] ^= b1 + k1; target[at + 6] ^= b2 + k2; target[at + 7] ^= b3 + k3;
          target[at + 8] ^= c0 + k4; target[at + 9] ^= c1 + k5; target[at + 10] ^= c2 + k6; target[at + 11] ^= c3 + k7;
          target[at + 12] ^= d0 + counter; target[at + 13] ^= d1; target[at + 14] ^= d2 + low; target[at + 15] ^= d3 + high;
          if (target === block) for (let j = i << 6; j < data.length; j++) data[j] ^= rest[j & 63];
        }
        return data;
      }
      function tag(key, number, extra, sealed) {
        const once = chacha(key, number, 0, new Uint8Array(32)), pad = n => (16 - n % 16) % 16, end = extra.length + pad(extra.length);
        const all = new Uint8Array(end + sealed.length + pad(sealed.length) + 16), sizes = new DataView(all.buffer, all.length - 16), out = new Uint8Array(16);
        all.set(extra); all.set(sealed, end); sizes.setUint32(0, extra.length, true); sizes.setUint32(8, sealed.length, true);
        authenticate(out, 0, all, 0, all.length, once);
        return out;
      }
      const nothing = new Uint8Array(0);
      function seal(key, number, text, extra = nothing) { const sealed = chacha(key, number, 1, new Uint8Array(text)); return join(sealed, tag(key, number, extra, sealed)); }
      function open(key, number, message, extra = nothing) {
        if (message.length < 16) throw new Error('short');
        const sealed = message.slice(0, -16);
        if (!nacl.verify(tag(key, number, extra, sealed), message.slice(-16))) throw new Error('changed');
        return chacha(key, number, 1, sealed);
      }

      function hmac(key, data) {
        const block = new Uint8Array(128); block.set(key);
        return nacl.hash(join(block.map(b => b ^ 0x5c), nacl.hash(join(block.map(b => b ^ 0x36), data))));
      }
      function derive(chain, input) { const first = hmac(chain, input), one = hmac(first, new Uint8Array([1])); return [one, hmac(first, join(one, new Uint8Array([2])))]; }
      function agree(own, other) {
        const shared = new Uint8Array(32); multiply(shared, own, other);
        if (shared.every(b => b === 0)) throw new Error('weak');
        return shared;
      }
      function publicKey(own) { const key = new Uint8Array(32); multiplyBase(key, own); return key; }

      // The first message, and what turns the Mac's answer into its text and the two keys.
      function begin(mac, own, text, prologue, ephemeral = nacl.randomBytes(32)) {
        const name = new Uint8Array(64); name.set(Array.from('Noise_IK_25519_ChaChaPoly_SHA512', c => c.charCodeAt(0)));
        let hash = name, chain = name, key = null, number = 0;
        const mix = data => { hash = nacl.hash(join(hash, data)); };
        const mixKey = input => { const [a, b] = derive(chain, input); chain = a; key = b.slice(0, 32); number = 0; };
        const sealNext = data => { const sealed = seal(key, number++, data, hash); mix(sealed); return sealed; };
        const openNext = sealed => { const data = open(key, number++, sealed, hash); mix(sealed); return data; };
        mix(prologue); mix(mac);
        const ours = publicKey(ephemeral); mix(ours);
        mixKey(agree(ephemeral, mac));
        const who = sealNext(publicKey(own));
        mixKey(agree(own, mac));
        const message = join(ours, who, sealNext(text));
        const finish = answer => {
          const theirs = answer.slice(0, 32); mix(theirs);
          mixKey(agree(ephemeral, theirs)); mixKey(agree(own, theirs));
          const text = openNext(answer.slice(32)), [a, b] = derive(chain, nothing);
          return { text, send: a.slice(0, 32), receive: b.slice(0, 32) };
        };
        return { message, finish };
      }
      return { join, seal, open, begin, publicKey };
    })();
    """#

    /// Gives the page `ask`, which waits until this browser is let in.
    static let door = #"""
    const Door = (() => {
      const $ = id => document.getElementById(id), text = new TextEncoder(), words = new TextDecoder();
      const bytes = name => Uint8Array.from(atob(name), c => c.charCodeAt(0));
      const mac = bytes(document.querySelector('meta[name=key]').content), prologue = text.encode('Clickstop 1');
      const wait = ms => new Promise(done => setTimeout(done, ms));
      // This browser's own key. The Mac remembers it until the page is turned off, so that a reload needs no new code.
      let own;
      try { own = bytes(localStorage.getItem('own') || ''); } catch { }
      if (!own || own.length !== 32) {
        own = nacl.randomBytes(32);
        try { localStorage.setItem('own', btoa(String.fromCharCode(...own))); } catch { }
      }
      const kind = /iPhone/.test(navigator.userAgent) ? 'iPhone' : /iPad/.test(navigator.userAgent) || /Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1 ? 'iPad'
        : /Android/.test(navigator.userAgent) ? (/Mobile/.test(navigator.userAgent) ? 'Android phone' : 'Android tablet') : /Macintosh/.test(navigator.userAgent) ? 'Mac' : /Windows/.test(navigator.userAgent) ? 'Windows PC' : 'Browser';
      const reasons = { used: '\#(word("That code is used up. Show a new one on the Mac."))', wrong: '\#(word("That is not the number on the Mac."))', closed: '\#(word("Show a new code on the Mac first."))' };
      let code = location.hash.slice(1), session = null, entering = null, letIn = null;

      // Nothing behind the question can be reached meanwhile.
      function cover(isOn) {
        if ($('entry').hidden !== isOn) return;
        $('entry').hidden = !isOn;
        for (const part of document.body.children) if (part !== $('entry')) part.inert = isOn;
        if (isOn) { for (const sheet of document.querySelectorAll('dialog[open]')) sheet.close(); $('digits').value = ''; }
      }
      // Browsers from before 2022 may not have dialogs.
      if (!window.HTMLDialogElement || !HTMLDialogElement.prototype.showModal) for (const sheet of document.querySelectorAll('dialog')) {
        sheet.classList.add('plain'); Object.defineProperty(sheet, 'open', { get: () => sheet.hasAttribute('open') });
        sheet.showModal = () => sheet.setAttribute('open', ''); sheet.close = () => sheet.removeAttribute('open');
      }
      const post = (path, body) => fetch(path, { method: 'POST', headers: { 'Content-Type': 'application/octet-stream' }, body });

      // Resolves once the Mac has let this browser in, however long that takes.
      async function enter() {
        for (;;) {
          const start = Noise.begin(mac, own, text.encode(JSON.stringify({ code, name: kind })), prologue);
          const r = await post('/hello', start.message);
          // The page was turned off and on again, and the Mac has another key. The new page brings it.
          if (r.status === 410) { location.reload(); await wait(5000); }
          if (!r.ok) throw new Error(r.status);
          const answer = new Uint8Array(await r.arrayBuffer()), { text: said, send, receive } = start.finish(answer.slice(16)), reply = JSON.parse(words.decode(said));
          // Used up now, and of no use to anyone who sees the address.
          if (location.hash) history.replaceState(null, '', location.pathname);
          const had = code; code = '';
          if (reply.isIn) { session = { id: answer.slice(0, 16), send, receive, number: 0 }; cover(false); return; }
          cover(true);
          $('why').textContent = had ? reasons[reply.reason] || '' : '';
          $('enter').disabled = false;
          if (had) $('digits').select();
          await new Promise(done => { letIn = done; });
          $('enter').disabled = true;
        }
      }
      const ready = () => entering || (entering = enter().finally(() => { entering = null; }));

      function typed() {
        code = $('digits').value.trim(); if (!code || !letIn) return;
        const go = letIn; letIn = null; go();
      }
      $('entry').querySelector('form').onsubmit = event => { event.preventDefault(); typed(); };
      $('digits').oninput = () => { if ($('digits').value.replace(/\D/g, '').length === 6) typed(); };
      // Another code was scanned while the page was open.
      addEventListener('hashchange', () => {
        code = location.hash.slice(1); if (!code) return;
        if (letIn) { const go = letIn; letIn = null; go(); } else history.replaceState(null, '', location.pathname);
      });

      // One question to the Mac. Nobody else on the network can read, change or repeat it, nor the answer.
      async function ask(method, path, body) {
        for (let tries = 0; ; tries++) {
          if (!session) await ready();
          const own = session, number = own.number++, head = new Uint8Array(24), view = new DataView(head.buffer);
          head.set(own.id); view.setUint32(16, number >>> 0, true); view.setUint32(20, Math.floor(number / 4294967296), true);
          const question = text.encode(JSON.stringify({ method, path, body: body === undefined ? undefined : JSON.stringify(body) }));
          const r = await post('/ask', Noise.join(head, Noise.seal(own.send, number, question)));
          // The Mac does not know this browser any more, or a browser sent the question twice. Asked anew, it is a new one.
          if ((r.status === 403 || r.status === 409) && tries < 3) { if (r.status === 403 && session === own) session = null; continue; }
          if (!r.ok) throw new Error(r.status);
          const answer = Noise.open(own.receive, number, new Uint8Array(await r.arrayBuffer())), said = new DataView(answer.buffer);
          return { status: said.getUint16(0, true), ok: said.getUint16(0, true) < 300, number: said.getUint32(2, true), bytes: answer.subarray(6), json() { return JSON.parse(words.decode(this.bytes)); } };
        }
      }

      // The addresses of pictures that came through `ask`, the last ones kept.
      const kept = new Map();
      function picture(path, limit = 60) {
        let one = kept.get(path); kept.delete(path);
        if (!one) {
          one = ask('GET', path).then(r => { if (!r.ok) throw new Error(r.status); return URL.createObjectURL(new Blob([r.bytes], { type: 'image/jpeg' })); });
          one.catch(() => { if (kept.get(path) === one) kept.delete(path); });
        }
        kept.set(path, one);
        for (const [old, address] of kept) { if (kept.size <= limit) break; kept.delete(old); address.then(URL.revokeObjectURL, () => {}); }
        return one;
      }
      // Shows a picture, unless the image was given another one meanwhile.
      function show(image, path) {
        image.dataset.path = path;
        return picture(path).then(address => { if (image.dataset.path === path) image.src = address; }, () => {});
      }
      function clear(image) { delete image.dataset.path; image.removeAttribute('src'); }
      return { ask, show, clear, picture };
    })();
    """#

    static var script: String { NaCl.script + "\n" + noise + "\n" + door }
}
