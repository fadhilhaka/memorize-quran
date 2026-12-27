// Puts the app on the page: loads the text, passes on fingers, keys and wheel, and draws whenever something moves.
import * as K from './kit.js';
import { App } from './app.js';
import { Recitation } from './recitation.js';
import { surah, isShaped } from './text.js';

const here = new URL('./', import.meta.url), readings = new URL('../AyahLoop/Readings/', here), $ = s => document.querySelector(s);
const root = $('#app'), canvas = $('canvas'), query = $('#query'), controls = $('#controls'), x = canvas.getContext('2d');
const json = async url => { const r = await fetch(url); if (!r.ok) throw Error(r.status + ' ' + url); return r.json(); };
const saved = (() => { try { return JSON.parse(localStorage.getItem('ayah-loop')) || {}; } catch { return {}; } })();

K.env.canvas = (w, h) => Object.assign(document.createElement('canvas'), { width: w, height: h });
let shapes = null;
/// The words of the four surahs with recitation come with the first download, those of the others when they are needed.
async function load(n) {
  const page = await json(new URL(String(n).padStart(3, '0') + '.json', readings));
  return surah(page, isShaped(page) ? {} : await (shapes ??= json(new URL('data/shapes.json', here))));
}

async function start() {
  K.useCore(await json(new URL('data/core.json', here)));
  const media = new Recitation(K.core.seconds, new URL('Audio/', here)), app = new App(402, 874, media, load);
  media.onfail = () => { app.pause(); app.problem = true; };
  const { surah: first = 112, ayah = 1, mode, hints, tajwid, hide, turn, rounds, size: letters } = saved;
  if (mode) app.mode = mode; for (const [k, v, max] of [['turn', turn, 2], ['rounds', rounds, 3], ['text', letters, 3]]) if (v >= 0 && v <= max) app[k] = v; for (const [k, v] of Object.entries({ hints, tajwid, hide })) if (v !== undefined) app.stage[k] = v;
  await app.open(K.core.surahs[first - 1] ? first : 112, ayah);

  const calm = matchMedia('(prefers-reduced-motion: reduce)'), dark = matchMedia('(prefers-color-scheme: dark)');
  let scale = 1, last = 0, asked = false;
  const wake = () => { if (!asked) { asked = true; last = 0; requestAnimationFrame(frame); } };
  function size() {
    const box = root.getBoundingClientRect(), probe = getComputedStyle(root);
    scale = Math.min(3, window.devicePixelRatio || 1); canvas.width = Math.round(box.width * scale); canvas.height = Math.round(box.height * scale);
    const inset = side => Math.max(0, parseFloat(probe.getPropertyValue('--safe-' + side)) || 0);
    app.safe = { top: Math.max(4, inset('top')), bottom: Math.max(10, inset('bottom')) }; app.stage.scale = scale; app.resize(box.width, box.height); wake();
  }
  function theme() { const t = document.documentElement.dataset.theme; app.setTheme(t === 'dark' || t === 'light' ? t : dark.matches ? 'dark' : 'light'); wake(); }
  function frame(now) {
    const dt = last ? Math.min(.1, (now - last) / 1000) : 1 / 60; last = now;
    app.calm = calm.matches; app.step(dt); x.setTransform(scale, 0, 0, scale, 0, 0); app.draw(x); mirror(); $('#message')?.remove();
    if (app.isStill) { asked = false; save(); } else requestAnimationFrame(frame);
  }
  // In a hidden tab nothing is drawn, but the next ayah still has to follow.
  setInterval(() => { if (document.hidden && app.playing) app.step(.05); }, 100);

  let memory = '';
  function save() {
    const s = app.stage, text = JSON.stringify({ surah: app.sel.surah, ayah: app.sel.ayah, mode: app.mode, hints: s.hints, tajwid: s.tajwid, hide: s.hide, turn: app.turn, rounds: app.rounds, size: app.text });
    if (text !== memory) { memory = text; try { localStorage.setItem('ayah-loop', text); } catch {} }
  }

  // The drawn controls once more as real buttons
  let shown = '';
  function mirror() {
    const list = app.hits.map(h => { const d = app.describe(h.id); return d && { ...h, label: d[0], on: d[1], off: d[2] }; }).filter(Boolean), key = list.map(h => [h.id, h.label, h.on, h.off, h.l | 0, h.t | 0, h.r | 0, h.b | 0].join()).join(';');
    if (key !== shown) {
      shown = key; const old = new Map([...controls.children].map(b => [b.dataset.id, b])), focus = document.activeElement?.dataset?.id;
      controls.replaceChildren(...list.map(h => {
        const b = old.get(h.id) || Object.assign(document.createElement('button'), { type: 'button' }); b.dataset.id = h.id; b.textContent = h.label; b.disabled = h.off === true;
        if (h.on !== undefined) b.setAttribute('aria-pressed', h.on); else b.removeAttribute('aria-pressed');
        b.style.cssText = `left:${h.l}px;top:${h.t}px;width:${h.r - h.l}px;height:${h.b - h.t}px`; b.onclick = () => { media.wake(); app.hits.find(g => g.id === h.id)?.act(); wake(); }; return b;
      }));
      if (focus && focus !== document.activeElement?.dataset?.id) [...controls.children].find(b => b.dataset.id === focus)?.focus({ preventScroll: true });
    }
    const [title, note] = app.caption(), state = title + '. ' + note, info = app.info(), name = info.name + ', ayah ' + app.sel.ayah + ' of ' + info.count;
    if ($('#state').textContent !== state) $('#state').textContent = state;
    const secret = app.started && app.phase === 'recall' && app.stage.hide, key2 = name + secret; // nothing is read out that you are about to recite
    if (mirror.key !== key2) { mirror.key = key2; $('#name').textContent = name; const t = app.surahs.get(app.sel.surah); $('#ayah').textContent = t && !secret ? t.verses[app.sel.ayah - 1].map(w => w.s).join(' ') : ''; }
    const box = app.sheet === 'surahs' && app.sheetOpen.x > .97 ? app.searchBox : null; query.hidden = !box;
    if (box) Object.assign(query.style, { left: box.l + 'px', top: box.t + 'px', width: box.w + 'px', height: box.h + 'px' });
  }
  query.addEventListener('focus', () => { app.typing = true; query.classList.add('typing'); wake(); });
  query.addEventListener('blur', () => { app.typing = false; query.classList.remove('typing'); wake(); });
  query.addEventListener('input', () => { app.query = query.value; app.sheetScroll = 0; wake(); });
  query.addEventListener('keydown', e => { if (e.key === 'Enter') { const f = app.found(); if (f.surahs[0]) { app.go(f.surahs[0].n, f.ayah || 1); } } });
  app.onSheet = kind => { if (kind !== 'surahs') { query.value = app.query = ''; query.blur(); } wake(); };

  // Fingers, wheel and keys
  const at = e => { const b = root.getBoundingClientRect(); return [e.clientX - b.left, e.clientY - b.top]; };
  canvas.addEventListener('pointerdown', e => { if (e.button) return; try { canvas.setPointerCapture(e.pointerId); } catch {} query.blur(); app.down(...at(e)); wake(); });
  canvas.addEventListener('pointermove', e => { if (app.finger) { app.drag(...at(e), Math.max(.004, (e.timeStamp - (app.finger.when || e.timeStamp - 16)) / 1000)); if (app.finger) app.finger.when = e.timeStamp; wake(); } });
  canvas.addEventListener('pointerup', () => { media.wake(); app.up(); wake(); });
  canvas.addEventListener('pointercancel', () => { app.cancel(); wake(); });
  root.addEventListener('wheel', e => { e.preventDefault(); app.wheel(e.deltaY * (e.deltaMode ? 30 : 1)); wake(); }, { passive: false });
  addEventListener('keydown', e => {
    if (e.target === query && e.key !== 'Escape' || e.metaKey || e.ctrlKey || e.altKey) return;
    const act = { ' ': () => app.toggle(), k: () => app.toggle(), ArrowDown: () => app.sheet ? app.wheel(120) : app.move(1), ArrowUp: () => app.sheet ? app.wheel(-120) : app.move(-1), ArrowLeft: () => app.move(1), ArrowRight: () => app.move(-1), r: () => app.play(0), s: () => app.show('surahs'), Escape: () => app.sheet ? app.hide() : app.toPage() }[e.key];
    if (!act || e.key === ' ' && e.target.tagName === 'BUTTON') return;
    e.preventDefault(); media.wake(); act(); wake();
  });
  new ResizeObserver(size).observe(root); dark.addEventListener('change', theme); new MutationObserver(theme).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
  app.wake = wake; size(); theme();
  window.ayahLoop = app; // for looking at any moment from the console
}
start().catch(error => { console.error(error); $('#message').textContent = 'The page could not be opened. Check the connection and load it again.'; });
