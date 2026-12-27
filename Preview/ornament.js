// Ornament built from geometry: strapwork by the polygons-in-contact method, woven over and under.
import { rgba, mix } from './kit.js';
const TAU = Math.PI * 2;

/// The star motif of a regular polygon: from the middle of each side two straps leave at `angle` to the side.
function motif(cx, cy, n, side, turn, angle) {
  const R = side / 2 / Math.tan(Math.PI / n), out = [];
  for (let i = 0; i < n; i++) {
    const a = turn + i * TAU / n, b = turn + (i + 1) * TAU / n;
    const m = [cx + R * Math.cos(a), cy + R * Math.sin(a)], q = [cx + R * Math.cos(b), cy + R * Math.sin(b)];
    // The strap leaves m towards the next side; by symmetry it meets the other one on the bisector.
    const mid = (a + b) / 2, half = Math.PI / n, r = R * Math.sin(Math.PI / 2 - angle) / Math.sin(Math.PI - half - (Math.PI / 2 - angle));
    out.push({ m, p: [cx + r * Math.cos(mid), cy + r * Math.sin(mid)], q });
  }
  return out;
}

/// Octagons and squares. Returns strap pieces, star outlines and crossings for the given box.
export function octagonField(w, h, side, angle, originX = 0, originY = 0) {
  const step = side * (1 + Math.SQRT2), pieces = [], stars = [], small = [];
  const add = (cx, cy, n, turn, list) => {
    const s = motif(cx, cy, n, side, turn, angle);
    pieces.push(...s); list.push({ cx, cy, pts: s.flatMap(k => [k.m, k.p]) });
  };
  for (let i = -1; i * step < w + step * 2; i++) for (let j = -1; j * step < h + step * 2; j++) {
    const cx = originX + i * step, cy = originY + j * step;
    add(cx, cy, 8, 0, stars);
    add(cx + step / 2, cy + step / 2, 4, Math.PI / 4, small);
  }
  return { pieces, stars, small };
}

/// Which strap runs on top alternates along every strap, as in real interlace.
export function crossings(pieces) {
  const key = p => Math.round(p[0] * 50) + ',' + Math.round(p[1] * 50), at = new Map();
  pieces.forEach((s, i) => { for (const e of ['m', 'q']) { const k = key(s[e]); if (!at.has(k)) at.set(k, []); at.get(k).push([i, e]); } });
  const dir = (i, e) => { const s = pieces[i], o = s[e]; return Math.atan2(s.p[1] - o[1], s.p[0] - o[0]); };
  const over = new Map(); // "piece end" -> true when that end runs on top
  const id = (i, e) => i + e, other = e => e === 'm' ? 'q' : 'm';
  for (let start = 0; start < pieces.length; start++) {
    if (over.has(id(start, 'm'))) continue;
    const stack = [[start, 'm', true]];
    while (stack.length) {
      const [i, e, top] = stack.pop();
      if (over.has(id(i, e))) continue;
      over.set(id(i, e), top);
      stack.push([i, other(e), !top]);
      const here = at.get(key(pieces[i][e])), a = dir(i, e);
      for (const [j, f] of here) {
        if (j === i && f === e) continue;
        const d = Math.abs(((dir(j, f) - a) % TAU + TAU) % TAU - Math.PI);
        stack.push([j, f, d < 0.05 ? top : !top]); // the piece straight ahead is the same strap
      }
    }
  }
  const list = [];
  for (const here of at.values()) for (const [i, e] of here) if (over.get(id(i, e))) list.push({ o: pieces[i][e], a: dir(i, e) });
  return list;
}

export function strapwork(x, field, { band, gap, gold, ground, edge }) {
  const line = () => { x.beginPath(); for (const s of field.pieces) { x.moveTo(...s.m); x.lineTo(...s.p); x.lineTo(...s.q); } };
  x.lineJoin = 'miter'; x.lineCap = 'butt'; x.miterLimit = 8;
  if (edge) { line(); x.lineWidth = band + gap; x.strokeStyle = edge; x.stroke(); }
  line(); x.lineWidth = band; x.strokeStyle = gold; x.stroke();
  const reach = band * 1.15 + gap;
  field.over ??= crossings(field.pieces);
  x.beginPath();
  for (const c of field.over) { x.moveTo(c.o[0], c.o[1]); x.lineTo(c.o[0] + Math.cos(c.a) * reach, c.o[1] + Math.sin(c.a) * reach); }
  x.lineWidth = band + gap * 2; x.strokeStyle = ground; x.stroke();
  x.beginPath();
  for (const c of field.over) { x.moveTo(c.o[0] - Math.cos(c.a) * .2, c.o[1] - Math.sin(c.a) * .2); x.lineTo(c.o[0] + Math.cos(c.a) * (reach + .3), c.o[1] + Math.sin(c.a) * (reach + .3)); }
  x.lineWidth = band; x.strokeStyle = gold; x.stroke();
}
export function starPath(x, pts) { x.moveTo(...pts[0]); for (let i = 1; i < pts.length; i++) x.lineTo(...pts[i]); x.closePath(); }

/// A long cartouche whose ends are drawn as three lobes.
export function cartouche(x, l, t, w, h) {
  const m = t + h / 2, r = h * 0.27, k = h / 2;
  x.beginPath();
  x.moveTo(l + k * 1.25, t); x.lineTo(l + w - k * 1.25, t);
  x.bezierCurveTo(l + w - k * .95, t, l + w - k * .82, t + r * .35, l + w - k * .8, t + r * .95);
  x.bezierCurveTo(l + w - k * .45, t + r * .8, l + w - k * .28, m - r * .55, l + w, m);
  x.bezierCurveTo(l + w - k * .28, m + r * .55, l + w - k * .45, t + h - r * .8, l + w - k * .8, t + h - r * .95);
  x.bezierCurveTo(l + w - k * .82, t + h - r * .35, l + w - k * .95, t + h, l + w - k * 1.25, t + h);
  x.lineTo(l + k * 1.25, t + h);
  x.bezierCurveTo(l + k * .95, t + h, l + k * .82, t + h - r * .35, l + k * .8, t + h - r * .95);
  x.bezierCurveTo(l + k * .45, t + h - r * .8, l + k * .28, m + r * .55, l, m);
  x.bezierCurveTo(l + k * .28, m - r * .55, l + k * .45, t + r * .8, l + k * .8, t + r * .95);
  x.bezierCurveTo(l + k * .82, t + r * .35, l + k * .95, t, l + k * 1.25, t);
  x.closePath();
}

/// The scalloped edge of a rosette.
export function scallop(x, cx, cy, r, n, depth, turn = 0) {
  x.moveTo(cx + r * Math.cos(turn), cy + r * Math.sin(turn));
  for (let i = 0; i < n; i++) {
    const a = turn + i * TAU / n, b = a + TAU / n, m = (a + b) / 2, R = r + depth * 2;
    x.quadraticCurveTo(cx + R * Math.cos(m), cy + R * Math.sin(m), cx + r * Math.cos(b), cy + r * Math.sin(b));
  }
  x.closePath();
}

const TIP = 2.5;
/// The surah panel: strapwork, a cartouche with the surah's name in Kufic, gold rules.
export function panel(x, l, t, w, h, title, T, drawTitle) {
  x.save(); x.translate(l, t);
  // Rules: a hairline, a gap, then the gold frame.
  x.strokeStyle = T.gold; x.lineWidth = .6; x.strokeRect(-3.2, -3.2, w + 6.4, h + 6.4);
  x.fillStyle = T.leaf; x.fillRect(0, 0, w, h);
  const b = 1.8, iw = w - 2 * b, ih = h - 2 * b;
  x.translate(b, b);
  x.beginPath(); x.rect(0, 0, iw, ih); x.save(); x.clip();
  x.fillStyle = T.lapis; x.fillRect(0, 0, iw, ih);
  // The stars repeat a whole number of times, two rows high, so that the frame cuts none of them anywhere but in the middle.
  const n = Math.round(iw / (ih / 2)), step = iw / n, side = step / (1 + Math.SQRT2);
  panel.cache ??= new Map();
  const key = iw.toFixed(1) + '/' + ih.toFixed(1);
  if (!panel.cache.has(key)) panel.cache.set(key, octagonField(iw, ih, side, 67.5 * Math.PI / 180, 0, ih / 2));
  const f = panel.cache.get(key);
  x.beginPath(); for (const s of f.stars) starPath(x, s.pts); x.fillStyle = T.lapis2; x.fill();
  x.beginPath(); for (const s of f.small) starPath(x, s.pts); x.fillStyle = T.red; x.fill();
  strapwork(x, f, { band: 1.05, gap: .6, gold: T.leaf, ground: T.lapis2 });
  x.fillStyle = T.leaf2;
  for (const s of f.stars) { x.beginPath(); scallop(x, s.cx, s.cy, 1.5, 8, .7); x.fill(); }
  // The cartouche runs from frame to frame, with its points on the axis of a star.
  const cl = step * TIP, cw = iw - 2 * cl, ct = -1.2, ch = ih + 2.4;
  cartouche(x, cl - 4, ct - 3, cw + 8, ch + 6); x.fillStyle = T.lapis2; x.fill();
  cartouche(x, cl - 2, ct - 1.4, cw + 4, ch + 2.8); x.fillStyle = T.leaf; x.fill();
  cartouche(x, cl, ct, cw, ch); x.fillStyle = T.lapis; x.fill();
  cartouche(x, cl + 4.4, 3.4, cw - 8.8, ih - 6.8); x.strokeStyle = rgba(T.leaf, .55); x.lineWidth = .5; x.stroke();
  drawTitle(x, iw / 2, ih / 2, cw - ih, ih);
  x.restore(); x.restore();
}

/// The rosette that closes an ayah, with its number. `r` is the outer radius.
export function rosette(x, cx, cy, r, T, a = 1) {
  // Colors are mixed with the paper, not made see-through, so that a dimmed rosette keeps its drawing. The middle stays open.
  const dim = c => a >= 1 ? c : mix(T.paper, c, a); x.save();
  x.beginPath(); scallop(x, cx, cy, r * .84, 12, r * .115, Math.PI / 12); x.moveTo(cx + r * .73, cy); x.arc(cx, cy, r * .73, 0, TAU); x.fillStyle = dim(T.leaf); x.fill('evenodd');
  x.beginPath(); scallop(x, cx, cy, r * .84, 12, r * .115, Math.PI / 12); x.strokeStyle = dim(T.gold); x.lineWidth = r * .05; x.stroke();
  x.fillStyle = dim(T.dark ? T.red : T.lapis);
  for (let i = 0; i < 12; i++) { const q = i * TAU / 12 + Math.PI / 12 + Math.PI / 12; x.beginPath(); x.arc(cx + r * .845 * Math.cos(q), cy + r * .845 * Math.sin(q), r * .055, 0, TAU); x.fill(); }
  x.beginPath(); x.arc(cx, cy, r * .73, 0, TAU); x.lineWidth = r * .05; x.strokeStyle = dim(T.gold); x.stroke();
  x.restore();
}
