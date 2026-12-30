// The dial on this page works like the ones in the app: one click is a third of a stop.
(() => {
  const dial = document.getElementById('dial'); if (!dial) return;
  const names = ['1/15','1/20','1/25','1/30','1/40','1/50','1/60','1/80','1/100','1/125','1/160','1/200','1/250','1/320','1/400','1/500','1/640','1/800','1/1000'];
  const start = 9, step = 5.4, R = 330, cx = 190, cy = 352, ns = 'http://www.w3.org/2000/svg';
  const face = dial.querySelector('.face'), out = dial.querySelector('output');
  const add = (tag, a, text) => { const e = document.createElementNS(ns, tag); for (const k in a) e.setAttribute(k, a[k]); if (text) e.textContent = text; face.append(e); };
  const at = (deg, r) => { const t = (deg - 90) * Math.PI / 180; return [cx + r * Math.cos(t), cy + r * Math.sin(t)]; };
  for (let d = -120; d < 120; d += 1.35) { const [x1, y1] = at(d, R), [x2, y2] = at(d, R - 11); add('line', { x1, y1, x2, y2, stroke: '#7a828d', 'stroke-width': 4 }); }
  names.forEach((n, i) => { const d = (i - start) * step, full = i % 3 === 0; const [x1, y1] = at(d, R - 22), [x2, y2] = at(d, R - (full ? 48 : 36)); add('line', { x1, y1, x2, y2, stroke: full ? '#f4f5f6' : '#7a828d', 'stroke-width': full ? 4 : 2.5 });
    if (full && i !== start) { const [x, y] = at(d, R - 68); add('text', { x, y, transform: `rotate(${d} ${x} ${y})`, 'text-anchor': 'middle', fill: '#a9b0b9', 'font-size': 18, 'font-weight': 600, 'font-family': 'Barlow Semi Condensed' }, n); }
    if (full && i === start) { const [x, y] = at(d, R - 68); add('text', { x, y, 'text-anchor': 'middle', fill: '#a9b0b9', 'font-size': 18, 'font-weight': 600, 'font-family': 'Barlow Semi Condensed', class: 'mid' }, n); } });
  let i = start, source = null;
  const photo = document.getElementById('photo'), pc = photo.getContext('2d', { willReadFrequently: true }), hc = document.getElementById('histogram').getContext('2d');
  const bright = document.getElementById('bright'), dark = document.getElementById('dark');
  const lin = v => v <= .04045 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4, enc = v => v <= .0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - .055;
  function develop() {
    if (!source) return; const gain = 2 ** ((start - i) / 3), lut = new Uint8ClampedArray(256); for (let v = 0; v < 256; v++) lut[v] = Math.min(1, enc(lin(v / 255) * gain)) * 255;
    const to = pc.createImageData(source.width, source.height), s = source.data, t = to.data, bins = [new Uint32Array(128), new Uint32Array(128), new Uint32Array(128)]; let hot = 0, cold = 0;
    for (let k = 0; k < s.length; k += 4) { const r = t[k] = lut[s[k]], g = t[k + 1] = lut[s[k + 1]], b = t[k + 2] = lut[s[k + 2]]; t[k + 3] = 255; if (k % 16 === 0) { bins[0][r >> 1]++; bins[1][g >> 1]++; bins[2][b >> 1]++; if (r > 253 || g > 253 || b > 253) hot++; if (r < 3 && g < 3 && b < 3) cold++; } }
    pc.putImageData(to, 0, 0); const n = s.length / 16, pct = x => x === 0 ? '0%' : x / n < .001 ? '<0.1%' : (x / n * 100).toFixed(1) + '%';
    bright.textContent = pct(hot); bright.className = hot / n > .05 ? 'on' : ''; dark.textContent = pct(cold);
    const W = 508, H = 216, top = n * .055; hc.clearRect(0, 0, W, H); hc.fillStyle = '#08090b'; hc.fillRect(0, 0, W, H); hc.globalCompositeOperation = 'lighter';
    ['#a02f27', '#1f6f36', '#2648b8'].forEach((c, q) => { hc.fillStyle = c; hc.beginPath(); hc.moveTo(0, H); bins[q].map((_, x, a) => { let sum = 0, m = 0; for (let j = -3; j <= 3; j++) if (a[x + j] !== undefined && (x + j < 127 || x > 125)) { sum += a[x + j]; m++; } return sum / m; }).forEach((v, x) => hc.lineTo(x / 127 * W, H - Math.min(1, v / top) * (H - 8))); hc.lineTo(W, H); hc.fill(); }); hc.globalCompositeOperation = 'source-over';
  }
  function set(to) { to = Math.max(0, Math.min(names.length - 1, to)); if (to === i && out.textContent) return; i = to; face.setAttribute('style', `transform-origin:${cx}px ${cy}px;transform:rotate(${(start - i) * step}deg)`); out.textContent = names[i]; dial.setAttribute('aria-valuenow', i); dial.setAttribute('aria-valuetext', names[i] + ' second'); develop(); }
  dial.setAttribute('aria-valuemax', names.length - 1); set(start);
  const picture = new Image(); picture.onload = () => { photo.width = 1080; photo.height = 720; pc.drawImage(picture, 0, 0, 1080, 720); source = pc.getImageData(0, 0, 1080, 720); develop(); }; picture.src = document.getElementById('scene').src;
  dial.addEventListener('keydown', e => { const by = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 3, PageDown: -3 }[e.key]; if (by) set(i + by); else if (e.key === 'Home') set(0); else if (e.key === 'End') set(99); else return; e.preventDefault(); });
  // Only a pointer that was moved onto the dial turns it, so that the page never stops scrolling under a resting hand.
  let meant = false, sum = 0; dial.addEventListener('pointermove', () => meant = true); dial.addEventListener('pointerleave', () => meant = false); addEventListener('scroll', () => meant = false, { passive: true });
  dial.addEventListener('wheel', e => { if (!meant || e.ctrlKey) return; e.preventDefault(); sum += Math.abs(e.deltaY) > Math.abs(e.deltaX) ? e.deltaY : e.deltaX; const need = e.deltaMode ? 1 : 40; if (Math.abs(sum) >= need) { set(i + Math.sign(sum)); sum = 0; } }, { passive: false });
  let from = null; dial.addEventListener('pointerdown', e => { from = [e.clientX, i]; dial.setPointerCapture(e.pointerId); dial.focus({ preventScroll: true }); }); dial.addEventListener('pointermove', e => { if (from) set(from[1] + Math.round((from[0] - e.clientX) / 30)); }); for (const end of ['pointerup', 'pointercancel']) dial.addEventListener(end, () => from = null);
})();
// The short films play while they are on screen, and not at all for people who asked for less motion.
(() => {
  const still = matchMedia('(prefers-reduced-motion:reduce)').matches, films = document.querySelectorAll('video[data-loop]');
  if (still) { films.forEach(v => { v.controls = true; }); const ring = document.querySelector('.ring video'); if (ring) { ring.autoplay = false; ring.pause(); ring.load(); } return; }
  const see = new IntersectionObserver(list => list.forEach(({ target: v, isIntersecting }) => { if (isIntersecting) v.play().catch(() => { v.controls = true; }); else v.pause(); }), { threshold: .35 });
  films.forEach(v => see.observe(v));
})();
