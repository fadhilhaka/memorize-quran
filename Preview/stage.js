// The reading surface: a mushaf page that opens into one ayah and follows the recitation.
import * as K from './kit.js';
import * as O from './ornament.js';
import { pageLayout, ayahBlock, hintSize } from './layout.js';
const { clamp, lerp, smooth, rgba, Spring, drawRun, runPath } = K;
/// The tajwid rules by family. Every family has its own color.
export const FAMILY = {
  hamzat_wasl: 'link', lam_shamsiyyah: 'link', silent: 'silent', madd_2: 'madd2', madd_246: 'madd2', madd_muttasil: 'madd', madd_munfasil: 'madd', madd_6: 'madd6',
  qalqalah: 'echo', ghunnah: 'nasal', ikhfa: 'soften', ikhfa_shafawi: 'soften', iqlab: 'iqlab', idghaam_ghunnah: 'merge', idghaam_no_ghunnah: 'join',
  idghaam_shafawi: 'merge', idghaam_mutajanisayn: 'join', idghaam_mutaqaribayn: 'join',
};
const REST = .42, PITCH = 2.04, FADE = .16;

/// A number set close by the ink of its digits, to fit inside a disc of `room` across.
export function drawNumber(x, n, cx, cy, size, room, fill) {
  const digits = [...String(n)].map(d => K.core.digits[+d]), gap = 95, w = digits.reduce((s, d) => s + d.b[2] - d.b[0], 0) + (digits.length - 1) * gap;
  size = Math.min(size, room * (digits.length > 2 ? .8 : .78) / w * 1000); const k = size / 1000; let at = cx - w * k / 2;
  const top = Math.min(...digits.map(d => d.b[1])), bottom = Math.max(...digits.map(d => d.b[3])), base = cy - (top + bottom) / 2 * k;
  for (const d of digits) { drawRun(x, d, at - d.b[0] * k, base, size, fill); at += (d.b[2] - d.b[0] + gap) * k; }
}

/// Colors of a word: one path for the plain letters and one for each tajwid family.
function inks(word) {
  if (word.inks) return word.inks;
  const at = new Map();
  for (const m of word.m || []) for (let c = m.offset; c < m.offset + m.length; c++) at.set(c, FAMILY[m.rule]);
  const all = runPath(word), parts = [], used = new Set(at.values());
  if (used.size) {
    const plain = runPath(word, 'quran', c => !at.has(c)); if (plain) parts.push([null, plain]);
    for (const f of used) { const p = runPath(word, 'quran', c => at.get(c) === f); if (p) parts.push([f, p]); }
  }
  return word.inks = { all, parts };
}

export class Stage {
  constructor(W, H, theme, surahs) {
    this.surahs = surahs; // number -> loaded text
    this.T = K.themes[theme]; this.top = 116; this.bottom = 212; this.margin = 24;
    this.hints = true; this.tajwid = true; this.hide = true;
    this.open = new Spring(0, 7.6); this.index = new Spring(0, 8.5); this.follow = new Spring(0, 7);
    this.level = new Spring(1, 9); this.veil = new Spring(0, 7); this.peek = new Spring(0, 14); this.scroll = 0; this.wash = new Spring(1, 10);
    this.finish = new Spring(0, 9); this.zoom = 1; this.shown = new Map(); this.stuck = new Set(); this.threads = []; this.fetch = () => {}; this.look = 0; this.lastLine = 0; this.lastWord = 0; this.resize(W, H);
  }
  /// The ayah and word under a finger.
  touch(px, py) {
    const mid = this.W / 2, right = mid + this.col / 2;
    if (py < this.top - 8 || py > this.H - this.bottom + 10) return null;
    if (this.open.to === 0) {
      let best = null; for (const s of this.sections()) for (const w of s.p.words) { const y = this.top - 10 - this.scroll + s.start + w.y - s.p.size * .3, dy = Math.abs(py - y), dx = Math.max(0, Math.abs(px - (right - w.r - w.w / 2)) - w.w / 2), d = dx + dy * 1.5; if (dy < 30 * this.zoom && d < 40 && (!best || d < best.d)) best = { d, surah: s.n, ayah: w.a + 1, word: w.i }; }
      return best;
    }
    let best = null; for (const [a, f] of this.layoutFocus()) { const b = this.block(a); b.words.forEach((g, i) => { const P = this.place(b, g, f), y = f.y + P.y - P.size * .25, d = Math.max(0, Math.abs(px - mid + P.c) - g.w / 2) + Math.abs(py - y) * 1.2; if (d < 60 && (!best || d < best.d)) best = { d, surah: this.surah, ayah: a + 1, word: i }; }); }
    return best;
  }
  resize(W, H) { this.W = W; this.H = H; this.col = Math.min(460, W - 2 * this.margin); this.blocks = new Map(); this.pages = new Map(); }
  /// Ink of a given strength. Mixed with the paper rather than made see-through, so that joined letters show no seams.
  ink(color, a) { return K.mix(this.T.paper, color, clamp(a)); }
  setTheme(name) { this.T = K.themes[name]; this.panels = null; }
  get text() { return this.surahs.get(this.surah); }
  block(i) {
    const key = this.surah + ':' + i + this.hints + this.zoom;
    if (!this.blocks.has(key)) { if (this.blocks.size > 80) this.blocks.clear(); this.blocks.set(key, ayahBlock(this.text.verses[i], this.col, this.hints, this.zoom)); }
    return this.blocks.get(key);
  }
  /// The surahs on the page, one below the other, as far as the screen shows them. Choosing an ayah further down leaves
  /// the page where it is, so it can begin with an earlier surah.
  sections() {
    const list = []; let y = 8;
    for (let n = this.origin; n <= 114 && y < this.scroll + this.H * 2.2; n++) {
      if (!this.surahs.has(n)) { this.fetch(n); break; }
      const s = this.surahs.get(n), key = n + '@' + this.col + '@' + this.zoom, Z = this.zoom;
      if (!this.pages.has(key)) this.pages.set(key, pageLayout(s, this.col, [25, 25.5, 26, 26.5, 27, 27.5].map(v => v * Math.min(1.15, this.col / 354) * Z), PITCH));
      const p = this.pages.get(key), head = 54, line = s.basmala ? 54 * Z : 6, start = y + head + line;
      list.push({ n, s, p, y, start, end: start + p.height + 12 }); y = start + p.height + 40;
    }
    this.pageHeight = y; return list;
  }
  /// Where the page has to stand for an ayah to be in view, or null when it is in view already.
  scrollFor(ayah) {
    const s = this.sections().find(s => s.n === this.surah); if (!s) return null;
    const room = this.H - this.top - this.bottom, words = s.p.words.filter(w => w.a === ayah - 1);
    if (words.some(w => { const y = s.start + w.y - this.scroll; return y > 0 && y < room - 20; })) return null;
    const y = s.start + words[0].y; return y < room * .8 ? 0 : y - room * .35;
  }
  /// The points of an open ayah that can stand in the middle, when it doesn't fit as a whole.
  reach() { const h = this.block(this.now.ayah - 1).height, room = this.H - this.top - this.bottom; return h > room - 40 ? [room / 2 - 26, Math.max(room / 2 - 26, h - room / 2 + 26)] : null; }
  /// An ayah too long for the screen moves under the finger. Returns what is left once its end is reached.
  shift(d) { const r = this.reach(); if (!r) return d; const want = this.follow.x + d, x = clamp(want, r[0], r[1]); this.look += x - this.follow.x; this.follow.jump(x); return want - x; }

  /// `now`: { surah, ayah, playing, phase: 'listen' | 'recall' | 'repeat', ms, clip, started }
  step(dt, now, calm = false) {
    // When a surah ends, its last ayah goes back to its place on the page before the first one is chosen again.
    if (!now.started && now.surah === this.surah && this.open.x > .004 && !calm) now.ayah = this.now.ayah;
    if (now.surah !== this.surah) {
      if (!this.surahs.has(now.surah)) { this.fetch(now.surah); return; }
      const kept = this.surah && this.open.x < .5 && this.sections().some(s => s.n === now.surah && s.y - this.scroll < this.H);
      if (!kept) { this.origin = now.surah; this.scroll = 0; }
      this.surah = now.surah; this.index.jump(now.ayah - 1); this.follow.jump(0); this.open.jump(0); this.threads = [];
    }
    if (now.ayah !== this.now?.ayah || now.surah !== this.now?.surah) { this.wash.jump(.2); this.wash.to = 1; this.lastWord = 0; this.look = 0; this.inked = []; this.paced = []; this.stuck.clear(); }
    this.now = now; this.open.to = now.started ? 1 : 0;
    const i = now.ayah - 1; if (Math.abs(this.index.to - i) > 3) this.index.jump(i); this.index.to = i;
    const words = this.text.verses[i], timed = words.some(w => w.t);
    this.words = words; this.timed = timed;
    // Upcoming words wait in a lighter ink while the reciter is on his way to them.
    const going = now.started && (now.playing || now.ms > 0 || now.phase !== 'listen');
    // Behind the lines of your turn they are got ready, so that they come back in that lighter ink.
    const hidden = this.veil.to === 1 && this.veil.x > .98;
    this.level.to = going && timed && (now.phase !== 'recall' || hidden) ? 0 : 1;
    this.veil.to = this.hide && going && now.phase === 'recall' ? 1 : 0;
    this.current = now.started && now.phase !== 'recall' ? this.wordAt(Math.round(now.ms), words) : null;
    if (this.current !== null) this.lastWord = this.current; else if (now.ms < 50 && now.phase === 'listen') this.lastWord = 0;
    const b = this.block(i), line = b.words[Math.min(this.lastWord, words.length - 1)].line, reach = this.reach();
    if (line !== this.lastLine && now.playing) this.look = 0; // the page goes along with the reciter again
    this.lastLine = line;
    this.follow.to = reach ? clamp(b.above + line * b.step + this.look, reach[0], reach[1]) : b.height / 2;
    // Ink comes with the voice at once. When the reciter goes back, it draws back quickly instead of vanishing.
    const fade = 1 - Math.exp(-dt * 11);
    words.forEach((_, j) => { const to = this.level.to === 1 ? 1 : now.phase === 'recall' ? 0 : this.said(j, now.ms), at = this.inked[j] ?? 0; this.inked[j] = to >= at ? to : at + (to - at) * fade < .004 ? 0 : at + (to - at) * fade; });
    if (now.phase === 'recall') words.forEach((_, j) => { this.paced[j] = this.said(j, now.ms); });
    // Where you had to look, a gold dot stays under the word when you hear it again.
    if (now.phase === 'recall' && this.peek.to === 1 && this.veil.x > .9) { const at = this.paced.findIndex(p => p < 1); if (at >= 0) this.stuck.add(at); }
    this.finish.to = now.done ? 1 : 0;
    // The words leave from the right, and come back from the right as well.
    if (this.veil.x > .98 || this.veil.x < .02) this.returns = this.veil.to === 0 && this.veil.x > .5;
    this.thread(dt, b, i);
    if (this.index.hold) { this.index.to = this.index.x; } else this.index.to = i;
    for (const s of [this.open, this.index, this.follow, this.level, this.veil, this.peek, this.wash, this.finish]) s.step(calm ? 10 : dt);
    for (const [key, s] of this.shown) { if (s.frame < this.frame) this.shown.delete(key); else s.x = clamp(s.x + (s.to ? dt : -dt) / FADE); }
  }
  /// A line of text, or anything else that stands on its own, is there or not there. In between it fades for a moment, so
  /// that nothing is ever cut by an edge or left standing half faded. `over` says how far it reaches into the header or
  /// the controls; when it is moved there faster than it fades, it is gone after ten points. Returns how much of it is there.
  seen(key, over) {
    const to = over <= 0 ? 1 : 0; let s = this.shown.get(key); if (!s) this.shown.set(key, s = { x: to }); s.to = to; s.frame = this.frame; return smooth(s.x) * clamp(1 - over / 10);
  }
  /// How far something between two heights reaches into the header or the controls. Not at all when it is 0 or less.
  over(top, bottom) { return Math.max(this.top - 8 - top, bottom - (this.H - this.bottom + 4)); }
  /// A line of the page.
  row(s, line, base) { const S = s.p.size, y = base + (line + 1) * PITCH * S; return this.seen(s.n + ':' + line, this.over(y - 1.2 * S, y + .72 * S)); }
  /// The surah that is being looked at.
  get visible() {
    if (this.open.to === 1 || !this.surah) return this.surah; let n = this.origin;
    for (const s of this.sections()) if (s.y - this.scroll < (this.H - this.top - this.bottom) * .4) n = s.n; return n;
  }
  wordAt(ms, words) {
    if (ms == null) return null;
    let at = -1; for (let i = 0; i < words.length; i++) if (words[i].t && words[i].t[0] <= ms) at = i;
    if (at < 0) return null;
    if (ms < words[at].t[1]) return at;
    const next = words[at + 1]?.t; return next && next[0] - words[at].t[1] <= 10 ? at : null;
  }
  /// How much of a word has been recited, 0 to 1. A word without a timing fills with the gap it stands in.
  said(i, ms) {
    const w = this.words[i];
    if (w.t) return clamp((ms - w.t[0]) / (w.t[1] - w.t[0]));
    let a = i, b = i; while (a > 0 && !this.words[a - 1].t) a--; while (b < this.words.length - 1 && !this.words[b + 1].t) b++;
    const from = a > 0 ? this.words[a - 1].t[1] : 0, to = b < this.words.length - 1 ? this.words[b + 1].t[0] : Math.max(from, this.now.clip);
    return clamp((ms - lerp(from, to, (i - a) / (b - a + 1))) / Math.max(1, (to - from) / (b - a + 1)));
  }
  thread(dt, b, ayah) {
    const cur = this.current, list = this.threads, k = 1 - Math.exp(-dt * 24);
    if (cur !== null && this.now.phase !== 'recall') {
      const g = b.words[cur], w = g.w * .5 + 5; let t = list.find(t => t.on && t.ayah === ayah && t.line === g.line);
      if (!t) { for (const o of list) o.on = false; t = { on: true, ayah, line: g.line, c: g.c - w * .4, w: w * .3, a: 0 }; list.push(t); }
      t.c = lerp(t.c, g.c, k); t.w = lerp(t.w, w, k); t.a = lerp(t.a, 1, k);
    } else for (const o of list) o.on = false;
    for (const o of list) if (!o.on) o.a *= Math.exp(-dt * 12);
    this.threads = list.filter(o => o.on || o.a > .01);
  }

  // Positions
  focusY(i, active) { const b = this.block(i); return lerp(b.restHeight, b.height, active); }
  layoutFocus() {
    const f = this.index.x, n = this.text.verses.length, base = Math.floor(f), focal = this.top + (this.H - this.top - this.bottom) * .5;
    const act = i => smooth(1 - Math.abs(i - f)), gap = 30, pos = new Map();
    const reach = i => { const b = this.block(i), a = act(i), h = lerp(b.restHeight, b.height, a), own = i === this.index.to ? this.follow.x : b.height / 2; return { a, h, anchor: lerp(b.restHeight / 2, own, a) }; };
    const hi = Math.min(n - 1, base + 1), A = reach(base), B = reach(hi), t = f - base;
    // The middle of the open ayah sits on the focal line; between two ayahs the point travels from one to the other.
    const topA = 0, topB = hi === base ? 0 : A.h + gap, anchor = lerp(topA + A.anchor, topB + B.anchor, t);
    let y = focal - anchor; pos.set(base, { y, ...A });
    let d = y + A.h + gap; for (let i = base + 1; i < n && d < this.H; i++) { const r = i === hi ? B : reach(i); pos.set(i, { y: d, ...r }); d += r.h + gap; }
    this.after = d;
    d = y; let i = base - 1; for (; i >= 0 && d > 0; i--) { const r = reach(i); d -= r.h + gap; pos.set(i, { y: d, ...r }); }
    this.before = i < 0 ? d : null;
    return pos;
  }
  /// A neighbour is shown whole or not at all. So is every line of an ayah too long for the screen.
  part(f, b, a, line) {
    const own = a === this.now.ayah - 1 && !this.index.hold, long = b.height > this.H - this.top - this.bottom - 40; if (!long) line = 0;
    const y = f.y + b.above + line * b.step, over = !own ? this.over(f.y + 4, f.y + f.h - 4) : !long || line === this.lastLine && this.now.playing ? 0 : this.over(y - b.above * .96, y + b.hintY + 10);
    const shown = this.seen('ayah ' + a + ':' + line, over);
    return a > this.now.ayah - 1 ? shown * (1 - this.veil.x) : shown; // what comes next would help you on your turn
  }
  /// Whether the open ayah stands in one line on the page and when it is open. Then it is lifted off the page as it is. A
  /// longer one would fly through itself and its neighbours, so its lines come in one after the other instead.
  lifts(s) {
    const key = this.surah + ':' + this.now.ayah + this.hints + this.zoom + this.col; if (this.liftKey === key) return this.lift;
    const words = s.p.words.filter(w => w.a === this.now.ayah - 1); this.liftKey = key;
    return this.lift = this.block(this.now.ayah - 1).lines === 1 && words.every(w => w.line === words[0].line);
  }

  draw(x) {
    const { T, W, col } = this, z = this.open.x, mid = W / 2, right = mid + col / 2, active = this.now.ayah - 1; this.frame = (this.frame || 0) + 1;
    const sections = this.sections(), rises = z > .001 && sections.some(s => s.n === this.surah && !this.lifts(s));
    const pageTop = this.top - 10 - this.scroll, leaving = clamp(1 - z * (rises ? 2.5 : 3.6)), arriving = clamp(z * 3 - 1.9);
    if (leaving > 0) for (const s of sections) { // the heading, never alone at the foot of the page
      const y = pageTop + s.y, Z = this.zoom, S = s.p.size, foot = pageTop + s.start + PITCH * S + .72 * S; if (y > this.H + 60 || y + 160 < 0) continue;
      const head = this.seen('head ' + s.n, this.over(y + 6, foot)) * leaving; if (head > .003) { x.save(); x.globalAlpha = head; this.panel(x, mid - col / 2, y, s.n); x.restore(); }
      if (s.s.basmala) this.basmala(x, y + 54 + 42 * Z, s.s, 24 * Z, leaving * this.seen('line ' + s.n, this.over(y + 54 + 13 * Z, foot)));
    }
    const focus = z > .001 ? this.layoutFocus() : null;
    for (const s of sections) {
      const base = pageTop + s.start, own = s.n === this.surah; if (!own && (base > this.H + 60 || base + s.p.height < this.top - 100)) continue;
      const rows = []; for (let i = 0; i < s.p.lines; i++) { const y = base + (i + 1) * PITCH * s.p.size; if (y > this.top - 60 && y < this.H + 60) rows[i] = this.row(s, i, base); }
      if (own && leaving > 0) this.drawWash(x, s, base, right, leaving, rows);
      const lift = own && focus && this.lifts(s), t = smooth(clamp((z - .14) / .86)), onPage = new Set();
      for (const w of s.p.words) {
        const row = rows[w.line]; if (row === undefined) continue;
        if (!lift || w.a !== active) { this.pageWord(x, s, w, right, base, leaving * row); continue; }
        // The chosen ayah is lifted off the page. The others leave where they stand and come back in their new places.
        onPage.add(w.i);
        const f = focus.get(w.a), b = this.block(w.a), g = b.words[w.i], P = this.place(b, g, f);
        this.word(x, s.s.verses[w.a][w.i], lerp(right - w.r - w.w / 2, mid - P.c, t), lerp(base + w.y, f.y + P.y, t), lerp(s.p.size, P.size, t), w.a, w.i, f.a, t, lerp(row, this.part(f, b, w.a, g.line), t), b, lerp(w.k, 1, t));
      }
      if (focus && own) for (const [a, f] of focus) {
        const b = this.block(a), from = a === active && !lift ? this.lastLine : 0;
        // Lines that are not lifted off the page rise into their places one after the other.
        const come = line => a !== active || lift ? arriving : smooth(clamp((z - .3 - .05 * clamp(line - from + 1, 0, 4)) / .34)), low = line => a !== active || lift ? 0 : 12 * (1 - come(line));
        b.words.forEach((g, i) => { if (a === active && onPage.has(i)) return; const c = come(g.line); if (c <= .003) return; const P = this.place(b, g, f); this.word(x, s.s.verses[a][i], mid - P.c, f.y + P.y + low(g.line), P.size, a, i, f.a, 1, this.part(f, b, a, g.line) * c, b, 1); });
        if (a === active && lift && rows[s.p.marks[a].line] !== undefined) continue;
        const last = b.lines - 1; this.mark(x, a, mid - lerp(b.mark.rc, b.mark.c, f.a), f.y + lerp(b.mark.ry, b.mark.y, f.a) + low(last), lerp(b.mark.rd, b.mark.d, f.a), this.part(f, b, a, last) * lerp(.55, 1, f.a) * come(last));
      }
      for (const m of s.p.marks) {
        const row = rows[m.line], y = base + m.y; if (row === undefined) continue;
        if (!lift || m.a !== active) { this.mark(x, m.a, right - m.r, y, m.d, leaving * row); continue; }
        const f = focus.get(m.a), b = this.block(m.a);
        this.mark(x, m.a, lerp(right - m.r, mid - lerp(b.mark.rc, b.mark.c, f.a), t), lerp(y, f.y + lerp(b.mark.ry, b.mark.y, f.a), t), lerp(m.d, lerp(b.mark.rd, b.mark.d, f.a), t), lerp(row, this.part(f, b, m.a, b.lines - 1) * lerp(.55, 1, f.a), t));
      }
    }
    if (focus && arriving > 0) this.focusEnds(x, focus, arriving);
  }
  place(b, g, f) { return { c: lerp(g.rc, g.c, f.a), y: lerp(g.ry, g.y, f.a), size: lerp(b.rest, b.size, f.a) }; }
  pageWord(x, s, w, right, base, a) {
    if (a <= .003) return; const word = s.s.verses[w.a][w.i];
    this.fill(x, inks(word).all, right - w.r - w.w, base + w.y, s.p.size, a >= 1 ? this.T.ink : this.ink(this.T.ink, a), w.k);
  }
  mark(x, ayah, cx, cy, d, a) {
    if (a <= .003) return;
    O.rosette(x, cx, cy, d / 2, this.T, a); drawNumber(x, ayah + 1, cx, cy, d * (ayah > 8 ? .6 : .66), d * .73, this.ink(this.T.ink, a));
  }
  fill(x, path, left, y, size, paint, wide = 1) { const k = size / 1000; x.save(); x.translate(left, y); x.scale(k * wide, k); x.fillStyle = paint; x.fill(path); x.restore(); }

  /// One word of the open surah, with its ink, colors, veil and hint.
  word(x, word, cx, y, size, ayah, i, act, t, edge, b, wide = 1) {
    if (edge <= .003) return;
    const T = this.T, now = this.now, k = size / 1000, w = word.a, left = cx - w * k * wide / 2, own = ayah === now.ayah - 1, on = act * t;
    const order = b.words.length > 1 ? i / (b.words.length - 1) : 0;
    const hidden = own ? smooth(clamp(this.veil.x * 1.6 - (this.returns ? 1 - order : order) * .6)) : 0, veil = hidden * (1 - this.peek.x);
    // Neighbours are dimmed. Words that are still to come wait in the color of sand, until the voice brings the ink.
    const base = lerp(1, lerp(REST, 1, act), t), wait = own ? (1 - this.level.x) * (1 - this.peek.x) * on : 0, said = own ? this.inked[i] ?? 0 : 0;
    const a = edge * (1 - veil), sink = veil * size * .06, shape = inks(word);
    if (a > .003) {
      const paint = color => {
        const low = this.ink(wait > 0 ? K.mix(color, T.wait, wait) : color, a * base); if (said <= 0 || wait <= 0) return low;
        const high = this.ink(color, a * base); if (said >= 1) return high;
        const soft = Math.min(w * .5, 260), edgeAt = w + soft / 2 - said * (w + soft), G = x.createLinearGradient(edgeAt - soft / 2, 0, edgeAt + soft / 2, 0);
        G.addColorStop(0, low); G.addColorStop(1, high); return G;
      };
      x.save(); x.translate(left, y + sink); x.scale(k * wide, k);
      const tint = this.tajwid ? clamp(on * 1.4 - .4) : 0;
      if (tint <= 0 || !shape.parts.length) { x.fillStyle = paint(T.ink); x.fill(shape.all); }
      else for (const [family, path] of shape.parts) { x.fillStyle = paint(family ? K.mix(T.ink, T.rules[family], tint) : T.ink); x.fill(path); }
      x.restore();
    }
    if (hidden > .003) this.guide(x, cx, y, w * k, size, edge * hidden, i);
    const near = smooth(on * 4 - 3) * (1 - veil) * edge; // the hint comes once the word has arrived
    if (this.hints && word.l && near > .003) K.text(x, word.l, cx, y + b.hintY * lerp(.8, 1, act), 'ital', hintSize(this.zoom), this.ink(T.soft, near * lerp(1, lerp(.78, 1, said), wait)), .5);
    if (own && this.stuck.has(i) && hidden < 1) { x.beginPath(); x.arc(cx, y + b.below + 4.7, 2.3, 0, 7); x.fillStyle = rgba(T.gold, edge * on * (1 - hidden)); x.fill(); }
  }
  /// Where a hidden word stands: a ruled line that fills at the reciter's pace.
  guide(x, cx, y, w, size, a, i) {
    const T = this.T, h = 2.4, l = cx - w / 2 + 2, W = w - 4, yy = y + size * .1, p = this.paced[i] ?? 0;
    const you = T.dark ? '#8DB4FF' : T.lapis;
    K.roundRect(x, l, yy, W, h, h / 2); x.fillStyle = rgba(T.ink, .3 * a); x.fill();
    const next = i === 0 && p === 0 ? smooth(this.now.ready * 2 - 1) : 0; // a blue point shows where you begin
    if (next > 0) { x.beginPath(); x.arc(l + W - h, yy + h / 2, lerp(1.2, 3.2, next), 0, 7); x.fillStyle = rgba(you, .95 * a * next); x.fill(); }
    if (p > 0) { const f = Math.min(W, h + (W - h) * p); K.roundRect(x, l + W - f, yy, f, h, h / 2); x.fillStyle = rgba(you, .95 * a); x.fill(); if (i === 0 && p < .12) { x.beginPath(); x.arc(l + W - h, yy + h / 2, lerp(3.2, 1.2, p / .12), 0, 7); x.fill(); } }
  }
  /// The chosen ayah, or at the end the whole surah, on a wash of color.
  drawWash(x, s, base, right, a, seen) {
    if (this.finish.x < 1) this.washOf(x, s, base, right, a * this.wash.x * (1 - this.finish.x), seen, this.now.ayah - 1);
    if (this.finish.x > 0) this.washOf(x, s, base, right, a * this.finish.x, seen, null);
  }
  washOf(x, s, base, right, a, seen, ayah) {
    const T = this.T, S = s.p.size, lines = new Map(); if (a <= .003) return;
    for (const w of s.p.words) if (ayah === null || w.a === ayah) { const l = lines.get(w.line) || { line: w.line, r: w.r, l: 0, y: w.y }; l.l = Math.max(l.l, w.r + w.w); l.r = Math.min(l.r, w.r); lines.set(w.line, l); }
    for (const m of s.p.marks) if (ayah === null || m.a === ayah) lines.get(m.line).l = Math.max(lines.get(m.line).l, m.r + m.d / 2);
    for (const l of lines.values()) if (l.l > this.col - S * .6) l.l = this.col; // a line that ends with an ayah mark reaches the edge as well
    const rows = [...lines.values()].filter(l => seen[l.line] !== undefined).map(l => ({ a: seen[l.line], l: right - l.l - 3.5, r: right - l.r + 3.5, t: base + l.y - S * 1.26, b: base + l.y + S * .78 })); if (!rows.length) return;
    const top = rows[0].t, bottom = rows.at(-1).b, at = y => clamp((y - top) / (bottom - top)), full = (T.dark ? .5 : .24) * a, G = x.createLinearGradient(0, top, 0, bottom);
    for (const q of rows) for (const y of [q.t, q.b]) G.addColorStop(at(y), rgba(T.dark ? '#2B4C88' : T.leaf, full * q.a));
    x.beginPath(); for (const shape of joined(rows.map(q => ({ ...q })))) roundPolygon(x, shape, 8); x.fillStyle = G; x.fill();
  }
  focusEnds(x, focus, a) {
    const T = this.T;
    for (const t of this.threads) {
      const f = focus.get(t.ayah); if (!f) continue;
      const b = this.block(t.ayah), y = f.y + b.above + t.line * b.step + b.below + 3.4, e = this.part(f, b, t.ayah, t.line);
      K.roundRect(x, this.W / 2 - t.c - t.w / 2, y, t.w, 2.6, 1.3); x.fillStyle = rgba(T.dark ? T.leaf : '#C08A2A', t.a * a * clamp(f.a * 5 - 4) * e); x.fill();
    }
    const f = focus.get(this.now.ayah - 1); if (f) { // a sign that an ayah too long for the screen goes on below
      const b = this.block(this.now.ayah - 1), end = f.y + b.above + (b.lines - 1) * b.step + b.hintY + 10, foot = this.H - this.bottom;
      const more = b.height > foot - this.top - 40 && !this.now.playing && end > foot + 4, s = this.seen('more', more ? 0 : 1) * a, y = foot + 3, mid = this.W / 2;
      if (s > .003) { x.beginPath(); x.moveTo(mid - 6.5, y - 2.4); x.lineTo(mid, y + 2.4); x.lineTo(mid + 6.5, y - 2.4); x.lineCap = x.lineJoin = 'round'; x.lineWidth = 1.8; x.strokeStyle = rgba(T.dark ? T.leaf : '#C08A2A', s); x.stroke(); }
    }
    if (this.before !== null && this.text.basmala) { const Z = this.zoom, y = this.before - 34 * Z; this.basmala(x, y, this.text, 24 * Z, this.seen('opening', this.over(y - 29 * Z, y + 14 * Z)) * a * REST); }
  }
  panel(x, l, t, n) {
    if (x.globalAlpha > .995 || !K.env.canvas) return this.paintPanel(x, l, t, n);
    const m = 6, w = this.col + 2 * m, h = 54 + 2 * m, S = this.scale || 3; this.panels ??= new Map();
    if (!this.panels.has(n)) { const c = K.env.canvas(Math.ceil(w * S), Math.ceil(h * S)), p = c.getContext('2d'); p.scale(S, S); this.paintPanel(p, m, m, n); if (this.panels.size > 6) this.panels.clear(); this.panels.set(n, c); }
    x.drawImage(this.panels.get(n), l - m, t - m, w, h);
  }
  paintPanel(x, l, t, n) {
    const T = this.T, info = K.core.surahs[n - 1];
    O.panel(x, l, t, this.col, 54, null, T, (x, cx, cy, cw, ch) => {
      const r = info.title, size = Math.min(31, 34 / (r.b[3] - r.b[1]) * 1000, cw / (r.b[2] - r.b[0]) * 1000); drawRun(x, r, cx - (r.b[0] + r.b[2]) / 2 * size / 1000, cy - (r.b[1] + r.b[3]) / 2 * size / 1000, size, T.leaf2, 'kufi');
    });
  }
  basmala(x, y, s, size, a = 1) {
    const k = size / 1000, gap = size * .2, w = s.basmala.reduce((q, b) => q + b.a * k, 0) + 3 * gap; let r = this.W / 2 + w / 2;
    for (const b of s.basmala) { r -= b.a * k; this.fill(x, inks(b).all, r, y, size, this.ink(this.T.ink, a)); r -= gap; }
  }
}

/// Lines of a marked passage as one shape: each reaches down to the next, and the corners in between are cut in.
function joined(rows) {
  const shapes = []; let group = [];
  const close = () => { if (group.length) shapes.push([...group.flatMap(r => [[r.r, r.t], [r.r, r.b]]), ...group.reverse().flatMap(r => [[r.l, r.b], [r.l, r.t]])]); group = []; };
  for (const row of rows) {
    const last = group.at(-1);
    if (last && Math.min(last.r, row.r) - Math.max(last.l, row.l) < 24) close(); else if (last) last.b = row.t = (last.b + row.t) / 2;
    group.push(row);
  }
  close(); return shapes;
}
function roundPolygon(x, points, radius) {
  const p = points.filter((q, i) => { const a = points.at(i - 1), b = points[(i + 1) % points.length]; return !(Math.abs(a[0] - q[0]) < .01 && Math.abs(b[0] - q[0]) < .01); }), n = p.length;
  const far = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
  x.moveTo((p[n - 1][0] + p[0][0]) / 2, (p[n - 1][1] + p[0][1]) / 2);
  p.forEach((q, i) => { const a = p.at(i - 1), b = p[(i + 1) % n]; x.arcTo(q[0], q[1], (q[0] + b[0]) / 2, (q[1] + b[1]) / 2, Math.min(radius, far(a, q) / 2, far(q, b) / 2)); });
  x.closePath();
}
