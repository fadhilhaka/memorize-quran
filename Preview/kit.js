// Drawing kit: glyph outlines, colors, springs. The same code runs in the browser and in the frame renderer.
export const env = { Path2D: globalThis.Path2D };
export let core = null;
const cache = new Map();
export function useCore(data) {
  const run = ([a, l, t, r, b, ...g]) => ({ a, b: [l, t, r, b], g }); // width, box and glyphs of a shaped run
  core = { ...data, digits: data.digits.map(run), surahs: data.surahs.map(s => ({ ...s, name: s.name.replace(/(^|[ -])'/g, '$1\u2018').replaceAll("'", '\u2019'), title: run(s.title), short: run(s.short) })) };
  cache.clear();
}
function outline(face, id) {
  const key = face + ' ' + id;
  let p = cache.get(key);
  if (p === undefined) {
    const d = face === 'quran' ? core.quran[id] : face === 'kufi' ? core.kufi[id] : core.latin[face].g[id]?.[0];
    if (!d && !core.latin[face]) throw Error('A letter has no shape: ' + key); // better no page than one with a letter missing
    p = d ? new env.Path2D(d) : null;
    cache.set(key, p);
  }
  return p;
}

/// Draws a shaped Arabic run with its origin at the left end of the baseline. `paint(cluster)` picks the fill of a glyph.
export function drawRun(x, run, left, base, size, paint, face = 'quran') {
  const k = size / 1000, g = run.g;
  x.save(); x.translate(left, base); x.scale(k, k);
  for (let i = 0; i < g.length; i += 4) {
    const p = outline(face, g[i]);
    if (!p) continue;
    const fill = typeof paint === 'function' ? paint(g[i + 3]) : paint;
    if (fill === null) continue;
    x.fillStyle = fill;
    x.translate(g[i + 1], g[i + 2]); x.fill(p); x.translate(-g[i + 1], -g[i + 2]);
  }
  x.restore();
}

/// One path for a whole shaped word, or for the part of it that `keep` picks by letter position.
function shifted(d, dx, dy) {
  let i = 0;
  return d.replace(/([MLHVQCZ])|(-?\d+)/g, (m, c, n, at, all) => {
    if (c) { i = 0; shifted.c = c; return c; }
    const x = shifted.c === 'H' || (shifted.c !== 'V' && i++ % 2 === 0);
    const v = +n + (x ? dx : dy), before = all[at - 1];
    return (before >= '0' && before <= '9' && v >= 0 ? ' ' : '') + v;
  });
}
export function runPath(run, face = 'quran', keep) {
  const table = core[face]; let d = '';
  for (let i = 0; i < run.g.length; i += 4) {
    if (keep && !keep(run.g[i + 3])) continue;
    const o = table[run.g[i]]; if (!o) throw Error('A letter has no shape: ' + face + ' ' + run.g[i]); d += shifted(o, run.g[i + 1], run.g[i + 2]);
  }
  return d ? new env.Path2D(d) : null;
}

export function textWidth(s, face, size, track = 0) {
  const f = core.latin[face]; let w = 0, last = '';
  for (const c of s) { const g = f.g[c]; if (!g) continue; w += g[1] + (f.k[last + c] || 0) + track * 1000; last = c; }
  return (w - track * 1000) * size / 1000;
}
/// align: 0 left, 0.5 center, 1 right
export function text(x, s, px, py, face, size, fill, align = 0, track = 0) {
  const f = core.latin[face], k = size / 1000;
  x.save(); x.translate(px - align * textWidth(s, face, size, track), py); x.scale(k, k); x.fillStyle = fill;
  let at = 0, last = '';
  for (const c of s) {
    const g = f.g[c]; if (!g) continue;
    at += f.k[last + c] || 0;
    const p = outline(face, c);
    if (p) { x.translate(at, 0); x.fill(p); x.translate(-at, 0); }
    at += g[1] + track * 1000; last = c;
  }
  x.restore();
  return at * k;
}
export function wrap(s, face, size, width) {
  const lines = []; let line = '';
  for (const word of s.split(' ')) {
    const next = line ? line + ' ' + word : word;
    if (line && textWidth(next, face, size) > width) { lines.push(line); line = word; } else line = next;
  }
  if (line) lines.push(line);
  return lines;
}

export const clamp = (v, a = 0, b = 1) => v < a ? a : v > b ? b : v;
export const lerp = (a, b, t) => a + (b - a) * t;
export const smooth = t => { t = clamp(t); return t * t * (3 - 2 * t); };
export const easeOut = t => 1 - Math.pow(1 - clamp(t), 3);
export function rgba(hex, a = 1) {
  const n = parseInt(hex.slice(1), 16);
  return `rgba(${n >> 16},${n >> 8 & 255},${n & 255},${a})`;
}
export function mix(a, b, t) {
  const p = parseInt(a.slice(1), 16), q = parseInt(b.slice(1), 16), c = s => Math.round(lerp(p >> s & 255, q >> s & 255, t));
  return '#' + ((c(16) << 16) | (c(8) << 8) | c(0)).toString(16).padStart(6, '0');
}
/// A spring without overshoot, advanced exactly for any time step.
export class Spring {
  constructor(value, speed = 12) { this.x = value; this.to = value; this.v = 0; this.speed = speed; }
  step(dt) {
    const w = this.speed, d = this.x - this.to, e = Math.exp(-w * dt), c = this.v + w * d;
    this.x = this.to + (d + c * dt) * e; this.v = (this.v - w * c * dt) * e;
    if (Math.abs(this.x - this.to) < 1e-4 && Math.abs(this.v) < 1e-3) { this.x = this.to; this.v = 0; }
    return this.x;
  }
  jump(v) { this.x = this.to = v; this.v = 0; }
  get still() { return this.x === this.to && this.v === 0; }
}
export function roundRect(x, l, t, w, h, r) {
  r = Math.min(r, w / 2, h / 2); x.beginPath(); x.moveTo(l + r, t);
  x.arcTo(l + w, t, l + w, t + h, r); x.arcTo(l + w, t + h, l, t + h, r); x.arcTo(l, t + h, l, t, r); x.arcTo(l, t, l + w, t, r); x.closePath();
}

export const themes = {
  light: {
    dark: false, paper: '#FBF5E9', paper2: '#F4EBD8', ink: '#221B13', soft: '#6E6250', faint: '#E6DAC2', dots: '#C2AF86', wait: '#A98A56', gold: '#9A6B1F', leaf: '#D3A84E', leaf2: '#F0D79A',
    lapis: '#1F3D70', lapis2: '#172F59', red: '#A93A22', white: '#FFFDF6', button: '#221B13', onButton: '#FBF5E9',
    rules: { link: '#6B6A66', madd2: '#2F7DB8', madd: '#1D4BA6', madd6: '#15235F', echo: '#B0281F', nasal: '#A15A00', soften: '#7B3A8C', merge: '#3D7A24', join: '#0C7772', iqlab: '#77670A', silent: '#8A857B' },
  },
  dark: {
    dark: true, paper: '#0F1420', paper2: '#161C2B', ink: '#F2E9D8', soft: '#A9A392', faint: '#2A3142', dots: '#57617A', wait: '#8C7B57', gold: '#D9B469', leaf: '#D9B469', leaf2: '#F3DDA6',
    lapis: '#22437A', lapis2: '#182F59', red: '#E0705A', white: '#FBF3E2', button: '#F2E9D8', onButton: '#0F1420',
    rules: { link: '#A3A8B0', madd2: '#A6D4F5', madd: '#7FA8FF', madd6: '#6E7BFF', echo: '#FF8E86', nasal: '#F2AE62', soften: '#DDA0EA', merge: '#9AD271', join: '#5FCFC4', iqlab: '#DCC85E', silent: '#8C93A0' },
  },
};
