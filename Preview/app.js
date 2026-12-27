// Ayah Loop in the browser: state, gestures and controls. Everything is drawn on one canvas.
import * as K from './kit.js';
import { find } from './text.js';
import { Stage, drawNumber, FAMILY } from './stage.js';
const { clamp, lerp, smooth, rgba, Spring, text } = K, TAU = Math.PI * 2;

const ICONS = {
  play: ['f', 'M7.2 4.3c0-1 1.1-1.6 2-1.1l11 7.2c.8.5.8 1.7 0 2.2l-11 7.2c-.9.5-2-.1-2-1.1z'],
  pause: ['f', 'M6.6 4h3.2c.5 0 .8.4.8.8v14.4c0 .5-.4.8-.8.8H6.6c-.5 0-.8-.4-.8-.8V4.8c0-.4.4-.8.8-.8zM14.2 4h3.2c.5 0 .8.4.8.8v14.4c0 .5-.4.8-.8.8h-3.2c-.5 0-.8-.4-.8-.8V4.8c0-.4.4-.8.8-.8z'],
  prev: ['f', 'M5 5.2h2.2v13.6H5zM18.6 5.4c.6-.4 1.4 0 1.4.8v11.6c0 .8-.8 1.2-1.4.8l-8.7-5.8c-.5-.4-.5-1.2 0-1.6z'],
  next: ['f', 'M16.8 5.2H19v13.6h-2.2zM5.4 5.4c-.6-.4-1.4 0-1.4.8v11.6c0 .8.8 1.2 1.4.8l8.7-5.8c.5-.4.5-1.2 0-1.6z'],
  replay: ['s', 'M5 12a7.2 7.2 0 1 0 2.3-5.3M7.6 2.9v4.2h4.2'],
  grid: ['s', 'M5 5h3.4v3.4H5zM15.6 5H19v3.4h-3.4zM5 15.6h3.4V19H5zM15.6 15.6H19V19h-3.4z'],
  page: ['s', 'M12 6.4C9.9 5 7.1 4.6 3.6 4.9v13.2c3.5-.3 6.3.1 8.4 1.5 2.1-1.4 4.9-1.8 8.4-1.5V4.9C16.9 4.6 14.1 5 12 6.4zM12 6.4v13.2'],
  list: ['s', 'M4.5 7h15M4.5 12h15M4.5 17h9'],
  down: ['s', 'M12 4.5v11M7.4 11.2 12 15.8l4.6-4.6M5.5 19.5h13'],
  search: ['s', 'M10.8 4.6a6.2 6.2 0 1 0 0 12.4 6.2 6.2 0 0 0 0-12.4M15.4 15.4l4.2 4.2'],
  close: ['s', 'M7 7l10 10M17 7 7 17'],
  chevron: ['s', 'M7.5 10l4.5 4.5L16.5 10'],
};
const iconPaths = {};
export function icon(x, name, cx, cy, size, color, weight = 1.7) {
  const [kind, d] = ICONS[name], p = iconPaths[name] ??= new K.env.Path2D(d), k = size / 24;
  x.save(); x.translate(cx - size / 2, cy - size / 2); x.scale(k, k);
  if (kind === 'f') { x.fillStyle = color; x.fill(p); } else { x.strokeStyle = color; x.lineWidth = weight; x.lineCap = 'round'; x.lineJoin = 'round'; x.stroke(p); }
  x.restore();
}

export class App {
  /// `media`: { duration(recording) -> seconds or null, play(recording, seconds, practice), pause(), position() }
  constructor(W, H, media, load, options = {}) {
    this.media = media; this.load = load; this.surahs = new Map();
    this.theme = options.theme || 'light'; this.safe = options.safe || { top: 0, bottom: 0 };
    this.stage = new Stage(W, H, this.theme, this.surahs);
    this.sel = { surah: 112, ayah: 1 }; this.mode = 'practice'; this.playing = false; this.started = false; this.at = 0; this.clip = 0;
    this.label = { now: null, old: null, t: new Spring(1, 9) }; this.thumb = new Spring(0, 14); this.press = new Map(); this.playIcon = new Spring(0, 18);
    this.ring = new Spring(0, 9); this.sheet = null; this.sheetOpen = new Spring(0, 9.5); this.sheetScroll = 0; this.momentum = 0; this.query = '';
    this.stage.fetch = n => this.need(n); this.waiting = new Set(); this.resize(W, H);
  }
  resize(W, H) {
    this.W = W; this.H = H; const s = this.stage;
    s.top = this.safe.top + 62; s.bottom = this.safe.bottom + 206; s.resize(W, H);
  }
  get T() { return K.themes[this.theme]; }
  setTheme(name) { this.theme = name; this.stage.setTheme(name); }
  info(n = this.sel.surah) { return K.core.surahs[n - 1]; }
  recording(s = this.sel) { return K.core.surahs.slice(0, s.surah - 1).reduce((a, b) => a + b.count, 0) + s.ayah; }
  get ready() { return this.media.duration(this.recording()) != null; }
  async open(surah, ayah = 1) {
    await this.need(surah); this.need(surah + 1);
    this.stop(); this.sel = { surah, ayah }; this.momentum = 0; this.goTo = true;
  }
  async need(n) {
    if (n > 114 || this.surahs.has(n) || this.waiting.has(n)) return;
    this.waiting.add(n); this.wake?.(); try { const text = await this.load(n); if (text) this.surahs.set(n, text); } finally { this.waiting.delete(n); this.wake?.(); }
  }

  // Playback
  get parts() { return this.mode === 'practice' ? 3 : 1; }
  get phase() { const p = this.clip ? Math.min(this.parts - 1, Math.floor(this.at / this.clip)) : 0; return this.mode === 'practice' ? ['listen', 'recall', 'repeat'][p] : 'listen'; }
  play(from = null) {
    const d = this.media.duration(this.recording()); if (d == null) return;
    if (from !== null) this.at = from; this.clip = d; this.playing = true; this.started = true;
    this.media.play(this.recording(), this.at, this.mode === 'practice');
  }
  pause() { this.playing = false; this.media.pause(); }
  stop() { this.pause(); this.started = false; this.at = 0; }
  toggle() { this.playing ? this.pause() : this.play(); }
  move(step) {
    const a = this.sel.ayah + step; if (a < 1 || a > this.info().count) return;
    this.select(a);
  }
  select(ayah) {
    const was = this.playing; this.media.pause(); this.playing = false; this.sel = { ...this.sel, ayah }; this.at = 0; this.clip = this.media.duration(this.recording()) ?? 0; this.goTo = true;
    if (was) this.play(0);
  }
  setMode(mode) {
    if (mode === this.mode) return; const was = this.playing; this.media.pause(); this.playing = false; this.mode = mode; this.at = 0;
    if (was) this.play(0);
  }
  step(dt) {
    if (this.playing) {
      this.at = this.media.position();
      if (this.at >= this.clip * this.parts - .001) {
        if (this.sel.ayah < this.info().count) { this.sel = { ...this.sel, ayah: this.sel.ayah + 1 }; this.play(0); }
        else { this.stop(); this.sel = { ...this.sel, ayah: 1 }; this.goTo = true; }
      }
    }
    const inPart = this.clip ? this.at - Math.floor(this.at / this.clip + 1e-9) * this.clip : 0;
    this.now = { surah: this.sel.surah, ayah: this.sel.ayah, playing: this.playing, started: this.started, phase: this.phase, ms: this.started ? inPart * 1000 : 0, clip: this.clip * 1000 };
    if (!this.finger) this.glide(dt);
    this.stage.step(dt, this.now, this.calm); this.follow(this.calm ? 1 : dt);
    const want = this.caption(); if (want[0] !== this.label.now?.[0]) { this.label.old = this.label.now; this.label.now = want; this.label.t.jump(this.label.old ? 0 : 1); this.label.t.to = 1; } else this.label.now = want;
    this.thumb.to = this.mode === 'practice' ? 0 : 1; this.playIcon.to = this.playing ? 1 : 0; this.ring.to = this.mode === 'practice' ? 0 : 1;
    if (this.sheet && this.sheetOpen.to === 0 && this.sheetOpen.x < .005) this.sheet = null;
    for (const s of [this.label.t, this.thumb, this.playIcon, this.ring, this.sheetOpen, ...this.press.values()]) s.step(this.calm ? 10 : dt);
  }
  glide(dt) {
    const stage = this.stage, max = Math.max(0, (stage.pageHeight || 0) - (this.H - stage.top - stage.bottom) + 10);
    if (Math.abs(this.momentum) > 4 && !this.sheet) { stage.scroll += this.momentum * dt; this.momentum *= Math.exp(-dt * 2.6); }
    const k = 1 - Math.exp(-dt * 12);
    if (stage.scroll < 0) { stage.scroll += -stage.scroll * k; this.momentum *= .8; } else if (stage.scroll > max) { stage.scroll += (max - stage.scroll) * k; this.momentum *= .8; }
    if (this.sheet && this.sheetHeight != null) {
      if (Math.abs(this.sheetSpeed || 0) > 4) { this.sheetScroll += this.sheetSpeed * dt; this.sheetSpeed *= Math.exp(-dt * 2.6); }
      const limit = Math.max(0, (this.sheetHeight || 0) - (this.sheetRoom || 0));
      if (this.sheetScroll < 0) this.sheetScroll += -this.sheetScroll * k; else if (this.sheetScroll > limit) this.sheetScroll += (limit - this.sheetScroll) * k;
    }
  }
  caption() {
    const a = this.sel.ayah, name = this.info().name;
    if (!this.ready) return [this.started ? 'Ayah ' + a + ' of ' + this.info().count : 'Read ' + name, 'To hear it, use the iPhone app.'];
    if (!this.playing && !this.at) return this.mode === 'practice' ? ['Practice from ayah ' + a, 'Hear it, recite it, hear it again.'] : ['Listen from ayah ' + a, 'Each ayah once, without a pause.'];
    if (!this.playing) return ['Paused', 'Ayah ' + a + ' of ' + this.info().count];
    return { listen: ['Listen', this.mode === 'practice' ? 'Your turn comes next.' : 'Ayah ' + a + ' of ' + this.info().count], recall: ['Your turn', 'Recite it from memory. Hold to peek.'], repeat: ['Listen again', 'Check yourself word by word.'] }[this.phase];
  }

  /// What a control is called, and whether it is on or off. The page puts real buttons over the drawn ones with it.
  describe(id) {
    const info = this.info(), n = parseInt(id.slice(1), 10), first = this.sel.ayah === 1, last = this.sel.ayah === info.count;
    const fixed = { surahs: ['Surahs'], reading: ['Reading options'], title: [info.name + ', choose an ayah'], play: [this.playing ? 'Pause' : 'Play'], prev: ['Previous ayah', , first], next: ['Next ayah', , last],
      replay: ['Replay ayah', , !this.ready || !this.started], page: ['Back to the page'], grid: ['Choose an ayah'], mode0: ['Practice', this.mode === 'practice'], mode1: ['Listen', this.mode === 'listen'], shade: ['Close'],
      thide: ['Hide the ayah on my turn', this.stage.hide], thints: ['Pronunciation under each word', this.stage.hints], ttajwid: ['Tajwid colors', this.stage.tajwid] }[id];
    if (fixed) return fixed;
    if (n && id[0] === 's') return [this.info(n).name + ', ' + this.info(n).count + ' ayahs', n === this.sel.surah];
    return id[0] === 'a' && n >= 0 ? ['Ayah ' + (n + 1), n + 1 === this.sel.ayah] : null;
  }

  // Drawing
  draw(x) {
    const T = this.T; x.fillStyle = T.paper; x.fillRect(0, 0, this.W, this.H);
    this.hits = []; this.stage.draw(x); this.header(x); this.controls(x);
    if (this.sheet) this.drawSheet(x);
  }
  hit(id, cx, cy, w, h, act) { this.hits.push({ id, l: cx - w / 2, t: cy - h / 2, r: cx + w / 2, b: cy + h / 2, act }); if (!this.press.has(id)) this.press.set(id, new Spring(0, 22)); return this.press.get(id).x; }
  header(x) {
    const T = this.T, y = this.safe.top + 26, info = this.info(), W = this.W, m = this.stage.margin;
    const p = this.hit('surahs', m + 14, y, 52, 48, () => this.show('surahs')); icon(x, 'list', m + 9, y, 23, rgba(T.ink, lerp(.9, .4, p)));
    const q = this.hit('reading', W - m - 14, y, 52, 48, () => this.show('reading'));
    text(x, 'A', W - m - 21, y + 7, 'serifb', 21, rgba(T.ink, lerp(.9, .4, q)), .5); text(x, 'a', W - m - 8, y + 7, 'serifb', 16, rgba(T.ink, lerp(.9, .4, q)), .5);
    const w = this.hit('title', W / 2, y, 200, 48, () => this.show('ayahs'));
    text(x, info.name, W / 2, y + 1, 'serifb', 18, rgba(T.ink, lerp(1, .5, w)), .5);
    const n = info.count, a = this.sel.ayah, done = a - 1 + (this.clip && this.started ? this.at / (this.clip * this.parts) : 0);
    if (n <= 20) { // one bead for each ayah
      const gap = Math.min(11, 150 / n), l = W / 2 - (n - 1) * gap / 2;
      for (let i = 0; i < n; i++) {
        const f = clamp(done - i), here = i === a - 1, r = here ? 3 : 2.1, cx = l + i * gap;
        x.beginPath(); x.arc(cx, y + 16, r, 0, TAU); x.fillStyle = T.faint; x.fill();
        if (f > 0) { x.save(); x.beginPath(); x.arc(cx, y + 16, r, 0, TAU); x.clip(); x.fillStyle = T.leaf; x.fillRect(cx - r, y + 16 - r, 2 * r * f, 2 * r); x.restore(); }
        else if (here) { x.beginPath(); x.arc(cx, y + 16, r - .5, 0, TAU); x.strokeStyle = T.leaf; x.lineWidth = 1; x.stroke(); }
      }
    } else {
      const L = 96; K.roundRect(x, W / 2 - L / 2, y + 14.5, L, 3, 1.5); x.fillStyle = T.faint; x.fill();
      K.roundRect(x, W / 2 - L / 2, y + 14.5, Math.max(3, L * done / n), 3, 1.5); x.fillStyle = T.leaf; x.fill();
    }
  }
  controls(x) {
    const T = this.T, W = this.W, base = this.H - this.safe.bottom, cx = W / 2, cy = base - 94;
    // Caption
    const t = smooth(this.label.t.x), show = (c, a, dy) => { if (!c || a <= .01) return; text(x, c[0], cx, base - 167 + dy, 'serifb', 20, rgba(T.ink, a), .5); text(x, c[1], cx, base - 148 + dy, 'sans', 12.5, rgba(T.soft, a), .5); };
    show(this.label.old, clamp(1 - t * 2), -6 * t); show(this.label.now, clamp(t * 2 - 1), 6 * (1 - t));
    // Ring: gold while the reciter reads, blue while it is your turn
    const you = T.dark ? '#8DB4FF' : T.lapis, r = 39.5, k = this.ring.x, total = this.clip * this.parts, done = this.started && total ? clamp(this.at / total) : 0;
    x.lineCap = 'round'; x.lineWidth = 3.4;
    const arc = (a, b, color) => { x.beginPath(); x.arc(cx, cy, r, a - Math.PI / 2, b - Math.PI / 2); x.strokeStyle = color; x.stroke(); };
    const three = 1 - k;
    if (three > .01) for (let i = 0; i < 3; i++) {
      const g = .13, a = i * TAU / 3 + g, b = (i + 1) * TAU / 3 - g, f = clamp(done * 3 - i), c = i === 1 ? you : T.leaf;
      arc(a, b, rgba(c, (i === 1 ? .2 : .3) * three)); if (f > 0 && this.mode === 'practice') arc(a, lerp(a, b, f), rgba(c, three));
    }
    if (k > .01) { arc(0, TAU, rgba(T.leaf, .3 * k)); if (done > 0 && this.mode === 'listen') arc(0, TAU * done, rgba(T.leaf, k)); }
    if (this.ready) {
      const p = this.hit('play', cx, cy, 88, 88, () => this.toggle()), R = 30 * lerp(1, .94, p), i = this.playIcon.x;
      x.beginPath(); x.arc(cx, cy, R, 0, TAU); x.fillStyle = T.button; x.fill();
      if (i < .99) { x.save(); x.translate(cx, cy); x.scale(lerp(1, .6, i), lerp(1, .6, i)); icon(x, 'play', 1.2, .4, 25, rgba(T.onButton, clamp(1 - i * 2))); x.restore(); }
      if (i > .01) { x.save(); x.translate(cx, cy); x.scale(lerp(.6, 1, i), lerp(.6, 1, i)); icon(x, 'pause', 0, 0, 25, rgba(T.onButton, clamp(i * 2 - 1))); x.restore(); }
    } else { x.beginPath(); x.arc(cx, cy, 30, 0, TAU); x.fillStyle = T.faint; x.fill(); icon(x, 'play', cx + 1.2, cy + .4, 25, T.paper); }
    const side = (id, name, dx, size, on, act) => { const p = this.hit(id, cx + dx, cy, 52, 56, on ? act : () => {}); icon(x, name, cx + dx, cy, size * lerp(1, .88, p), rgba(T.ink, on ? .92 : .25)); };
    side('prev', 'prev', -80, 27, this.sel.ayah > 1, () => this.move(-1)); side('next', 'next', 80, 27, this.sel.ayah < this.info().count, () => this.move(1));
    side('replay', 'replay', -142, 23, this.ready && this.started, () => this.play(0));
    const open = this.stage.open.to === 1; side(open ? 'page' : 'grid', open ? 'page' : 'grid', 142, 23, true, () => open ? this.toPage() : this.show('ayahs'));
    // Practice or Listen
    const w = 196, h = 34, l = cx - w / 2, top = base - 41;
    K.roundRect(x, l, top, w, h, h / 2); x.fillStyle = T.dark ? T.paper2 : rgba('#8A6D3B', .13); x.fill();
    const tx = l + 3 + this.thumb.x * (w / 2 - 3); x.save(); x.shadowColor = 'rgba(40,25,5,.16)'; x.shadowBlur = 5; x.shadowOffsetY = 1; K.roundRect(x, tx, top + 3, w / 2 - 3, h - 6, (h - 6) / 2); x.fillStyle = T.dark ? '#33405A' : T.white; x.fill(); x.restore();
    ['Practice', 'Listen'].forEach((s, i) => { this.hit('mode' + i, l + w * (i + .5) / 2, top + h / 2, w / 2, 46, () => this.setMode(s.toLowerCase())); text(x, s, l + w * (i + .5) / 2, top + 21.7, 'sansm', 13.5, K.mix(T.soft, T.ink, 1 - Math.abs(this.thumb.x - i)), .5); });
  }
  toPage() { this.stop(); }
  /// From a list or the search: the surah opens on its page.
  go(surah, ayah) { this.hide(); return this.open(surah, ayah); }
  wheel(d) { this.momentum = this.sheetSpeed = 0; this.target = null; if (this.sheet) this.sheetScroll = clamp(this.sheetScroll + d, 0, Math.max(0, (this.sheetHeight || 0) - (this.sheetRoom || 0))); else if (this.stage.open.to === 0) this.stage.scroll = clamp(this.stage.scroll + d, 0, Math.max(0, this.stage.pageHeight - (this.H - this.stage.top - this.stage.bottom) + 10)); else this.stage.shift(d); }
  /// Whether everything has come to rest, so that nothing needs to be drawn again.
  get isStill() {
    const s = this.stage;
    return !this.playing && !this.finger && !this.waiting.size && this.target == null && !this.goTo && Math.abs(this.momentum) <= 4 && Math.abs(this.sheetSpeed || 0) <= 4 && s.scroll > -.3 && !(this.sheet && this.sheetScroll < -.3) && !s.threads.some(t => !t.on)
      && [s.open, s.index, s.follow, s.level, s.veil, s.peek, s.wash, this.label.t, this.thumb, this.playIcon, this.ring, this.sheetOpen, ...this.press.values()].every(v => v.still);
  }
  /// The page goes to an ayah chosen elsewhere, and stays put for one that was touched on it.
  follow(dt) {
    const s = this.stage, ayah = s.now?.ayah; if (!ayah) return;
    if (this.goTo && s.now.ayah === this.sel.ayah && s.surah === this.sel.surah) { this.goTo = false; const y = s.scrollFor(ayah); if (y !== null) { if (s.open.x > .9 || Math.abs(y - s.scroll) > 4000) s.scroll = y; else this.target = y; } }
    if (this.finger) this.target = null;
    if (this.target != null) { s.scroll += (this.target - s.scroll) * (1 - Math.exp(-dt * 9)); if (Math.abs(this.target - s.scroll) < .3) { s.scroll = this.target; this.target = null; } }
  }

  // Sheets
  show(kind) { this.sheet = kind; this.sheetOpen.to = 1; this.sheetScroll = 0; this.sheetSpeed = 0; this.sheetHeight = null; this.onSheet?.(kind); }
  hide() { this.sheetOpen.to = 0; this.onSheet?.(null); }
  drawSheet(x) {
    const T = this.T, W = this.W, k = this.sheetOpen.x, tall = this.sheet === 'surahs' ? this.H - this.safe.top - 10 : Math.min(this.H - this.safe.top - 60, this.sheet === 'ayahs' ? Math.min(470, 60 + this.gridHeight(22) + this.safe.bottom) : 600), top = this.H - tall * k;
    x.fillStyle = `rgba(12,9,4,${(T.dark ? .55 : .34) * k})`; x.fillRect(0, 0, W, this.H); this.hits = [];
    this.hit('shade', W / 2, this.H / 2, W, this.H, () => this.hide());
    K.roundRect(x, 0, top, W, tall + 60, 26); x.fillStyle = T.dark ? T.paper2 : T.white; x.fill();
    this.hits.push({ id: 'sheet', l: 0, t: top, r: W, b: this.H, act: () => {} });
    K.roundRect(x, W / 2 - 18, top + 8, 36, 4.5, 2.25); x.fillStyle = rgba(T.ink, .16); x.fill();
    text(x, { surahs: 'Surahs', ayahs: this.info().name, reading: 'Reading' }[this.sheet], W / 2, top + 40, 'serifb', 19, T.ink, .5);
    const m = 22, head = this.sheet === 'surahs' ? 108 : 60, room = tall - head; this.sheetRoom = room - 10; this.sheetTop = top + head;
    if (this.sheetHeight == null) { // it opens with what is chosen in the middle
      const [all, at] = this.sheet === 'surahs' ? [114 * 62 + 44, this.sel.surah * 62 - 31] : this.sheet === 'ayahs' ? [this.gridHeight(m), this.gridTop(m, this.sel.ayah - 1)] : [1e6, 0];
      this.sheetHeight = all; this.sheetScroll = clamp(at - this.sheetRoom / 2, 0, Math.max(0, all - this.sheetRoom));
    }
    if (this.sheet === 'surahs') { K.roundRect(x, m, top + 58, W - 2 * m, 38, 12); x.fillStyle = rgba(T.ink, T.dark ? .09 : .055); x.fill(); icon(x, 'search', m + 20, top + 77, 17, T.soft); if (!this.query) text(x, 'Name, number or 2:255', m + 37, top + 81.7, 'sans', 14.5, T.soft); else if (!this.typing) text(x, this.query, m + 37, top + 81.7, 'sans', 14.5, T.ink); this.searchBox = { l: m, t: top + 58, w: W - 2 * m, h: 38 }; }
    x.save(); x.beginPath(); x.rect(0, top + head, W, room); x.clip(); this[this.sheet + 'List'](x, m, top + head - this.sheetScroll, top + head); x.restore();
    if (this.sheetScroll > 1) { x.fillStyle = rgba(T.ink, .09); x.fillRect(0, top + head, W, .5); }
  }
  row(id, y, h, act, min) { if (y + h > min && y < this.H) { const cy = Math.max(y, min); this.hits.push({ id, l: 0, t: cy, r: this.W, b: y + h, act }); if (!this.press.has(id)) this.press.set(id, new Spring(0, 22)); return this.press.get(id).x; } return 0; }
  found() { return find(this.query); }
  surahsList(x, m, y, min) {
    const T = this.T, W = this.W, h = 62, f = this.found(); this.sheetHeight = f.surahs.length * h + 44; y += 4;
    f.surahs.forEach((s, i) => {
      const t = y + i * h; if (t + h < min || t > this.H) return;
      const here = s.n === this.sel.surah, p = this.row('s' + s.n, t, h, () => this.go(s.n, f.ayah || 1), min);
      if (here || p > .01) { K.roundRect(x, 10, t + 2, W - 20, h - 4, 14); x.fillStyle = here ? rgba(T.leaf, T.dark ? .16 : .2) : rgba(T.ink, .06 * p); x.fill(); }
      star(x, m + 18, t + h / 2, 17, T.leaf, 1.1); text(x, String(s.n), m + 18, t + h / 2 + 4.3, 'sansm', s.n > 99 ? 11 : 12.5, T.ink, .5);
      text(x, s.name, m + 50, t + 28, 'serifb', 17, T.ink); text(x, (f.ayah ? 'Go to ayah ' + f.ayah + ' of ' : '') + s.count + ' ayahs' + (this.media.duration(this.recording({ surah: s.n, ayah: 1 })) != null ? ' · plays here' : ''), m + 50, t + 45.5, 'sans', 12.5, T.soft);
      K.drawRun(x, s.short, W - m - 4 - s.short.b[2] * .025, t + 40, 25, T.dark ? T.leaf : T.lapis);
      if (i < f.surahs.length - 1 && !here && f.surahs[i + 1].n !== this.sel.surah) { x.fillStyle = rgba(T.ink, .07); x.fillRect(m + 50, t + h - .5, W - m * 2 - 50, .5); }
    });
    if (!f.surahs.length) text(x, 'No surah matches “' + this.query + '”.', W / 2, min + 60, 'sans', 14.5, T.soft, .5);
  }
  grid(m) { const cols = Math.floor((this.W - 2 * m + 10) / 62), g = 10; return { cols, g, w: (this.W - 2 * m - (cols - 1) * g) / cols }; }
  gridHeight(m) { const { cols, g, w } = this.grid(m); return Math.ceil(this.info().count / cols) * (w + g) + 26; }
  gridTop(m, i) { const { cols, g, w } = this.grid(m); return Math.floor(i / cols) * (w + g) + w / 2; }
  ayahsList(x, m, y, min) {
    const T = this.T, n = this.info().count, { cols, g, w } = this.grid(m); this.sheetHeight = this.gridHeight(m);
    for (let i = 0; i < n; i++) {
      const cx = m + (i % cols) * (w + g) + w / 2, cy = y + 6 + Math.floor(i / cols) * (w + g) + w / 2, here = i + 1 === this.sel.ayah; if (cy + w < min || cy - w > this.H) continue;
      this.hits.push({ id: 'a' + i, l: cx - w / 2, r: cx + w / 2, t: Math.max(min, cy - w / 2), b: cy + w / 2, act: () => { this.select(i + 1); this.hide(); } });
      if (!this.press.has('a' + i)) this.press.set('a' + i, new Spring(0, 22)); const p = this.press.get('a' + i).x;
      K.roundRect(x, cx - w / 2, cy - w / 2, w, w, 14); x.fillStyle = here ? T.button : rgba(T.ink, lerp(.05, .12, p)); x.fill();
      text(x, String(i + 1), cx, cy + 6, here ? 'sansb' : 'sans', 17, here ? T.onButton : T.ink, .5);
    }
  }
  readingList(x, m, y, min) {
    const T = this.T, W = this.W, S = this.stage; let t = y;
    for (const [key, title, note] of [['hide', 'Hide the ayah on my turn', 'Hold the lines to peek.'], ['hints', 'Pronunciation under each word', 'Latin letters, long vowels marked.'], ['tajwid', 'Tajwid colors', 'On the ayah that is open.']]) {
      this.row('t' + key, t, 60, () => { S[key] = !S[key]; }, min); const on = this.press.get('on' + key) || new Spring(S[key] ? 1 : 0, 16); this.press.set('on' + key, on); on.to = S[key] ? 1 : 0;
      text(x, title, m, t + 26, 'sansm', 15.5, T.ink); text(x, note, m, t + 44, 'sans', 12.5, T.soft);
      K.roundRect(x, W - m - 50, t + 16, 50, 30, 15); x.fillStyle = K.mix(T.dark ? '#39425A' : '#DDD5C4', T.dark ? '#5B86D6' : T.lapis, on.x); x.fill();
      x.beginPath(); x.arc(W - m - 35 + 20 * on.x, t + 31, 12.6, 0, TAU); x.fillStyle = '#fff'; x.fill(); t += 62;
      x.fillStyle = rgba(T.ink, .07); x.fillRect(m, t - 3, W - 2 * m, .5);
    }
    const words = this.stage.text.verses[this.sel.ayah - 1], used = Object.keys(K.core.rules).filter(r => words.some(w => w.m?.some(m => m.rule === r)));
    t += 24; text(x, 'In ayah ' + this.sel.ayah, m, t, 'serifb', 17, T.ink); t += 14;
    for (const r of used) {
      const [title, body] = K.core.rules[r]; t += 12; x.beginPath(); x.arc(m + 4.5, t + 9, 4.5, 0, TAU); x.fillStyle = T.rules[FAMILY[r]]; x.fill();
      text(x, title, m + 18, t + 14, 'sansm', 14.5, T.ink); t += 16;
      for (const line of K.wrap(body, 'sans', 13, W - 2 * m - 18)) { t += 17.5; text(x, line, m + 18, t, 'sans', 13, T.soft); }
      t += 6;
    }
    this.sheetHeight = t - y + 40;
  }

  // Fingers
  down(px, py) {
    const h = [...this.hits].reverse().find(h => px >= h.l && px <= h.r && py >= h.t && py <= h.b);
    this.finger = { x: px, y: py, x0: px, y0: py, h, moved: false, v: 0 }; this.momentum = 0; this.sheetSpeed = 0;
    if (h) this.press.get(h.id) && (this.press.get(h.id).to = 1);
    else if (!this.sheet && this.phase === 'recall' && this.started) this.stage.peek.to = 1;
  }
  drag(px, py, dt = 1 / 60) {
    const f = this.finger; if (!f) return; const dy = py - f.y;
    if (!f.moved && Math.hypot(px - f.x0, py - f.y0) > 8) { f.moved = true; if (f.h && this.press.get(f.h.id)) this.press.get(f.h.id).to = 0; if (this.stage.peek.to) this.stage.peek.to = 0; }
    f.v = lerp(f.v, -dy / Math.max(dt, .004), .4);
    if (f.moved) {
      if (this.sheet) { if (this.sheetScroll <= 0 && dy > 0 && !f.scrolled) { f.pull = (f.pull || 0) + dy; this.sheetOpen.x = clamp(1 - f.pull / 700, 0, 1); } else { f.scrolled = true; this.sheetScroll -= dy * (this.sheetScroll < 0 ? .4 : 1); } }
      else if (this.stage.open.to === 0) this.stage.scroll -= dy * (this.stage.scroll < 0 ? .4 : 1);
      else { f.swipe = f.swipe ? f.swipe + dy : -this.stage.shift(-dy); if (!f.swipe) { f.x = px; f.y = py; return; } const i = this.sel.ayah - 1, d = clamp(-f.swipe / 230, i > 0 ? -.6 : -.12, i < this.info().count - 1 ? .6 : .12); this.stage.index.x = i + d; this.stage.index.v = 0; this.stage.index.hold = true; }
    }
    f.x = px; f.y = py;
  }
  cancel() {
    const f = this.finger; if (!f) return; this.finger = null; this.stage.peek.to = 0; this.stage.index.hold = false; if (this.sheet) this.sheetOpen.to = 1;
    if (f.h && this.press.get(f.h.id)) this.press.get(f.h.id).to = 0;
  }
  up() {
    const f = this.finger; if (!f) return; this.finger = null; this.stage.peek.to = 0; this.stage.index.hold = false;
    if (f.h && this.press.get(f.h.id)) this.press.get(f.h.id).to = 0;
    if (f.moved) {
      if (this.sheet) { if (f.pull > 110) this.hide(); else { this.sheetOpen.to = 1; this.sheetSpeed = f.v; } }
      else if (this.stage.open.to === 0) this.momentum = clamp(f.v, -3200, 3200);
      else if (f.swipe) { if (f.swipe < -56 || (f.swipe < -20 && f.v > 500)) this.move(1); else if (f.swipe > 56 || (f.swipe > 20 && f.v < -500)) this.move(-1); }
      return;
    }
    if (f.h) return f.h.act();
    const t = this.stage.touch(f.x, f.y); if (!t || this.sheet) return;
    if (this.stage.open.to === 0) { if (t.surah !== this.sel.surah) { this.stop(); this.sel = { surah: t.surah, ayah: t.ayah }; } else if (t.ayah === this.sel.ayah) this.started = true; else this.select(t.ayah); } // a second tap opens the ayah to read it
    else if (t.ayah !== this.sel.ayah) this.select(t.ayah);
    else if (this.phase !== 'recall' || !this.started) { const w = this.stage.words; let i = t.word; while (i > 0 && !w[i].t) i--; this.media.pause(); this.play(w[i].t ? w[i].t[0] / 1000 : 0); }
  }
}
/// An eight-pointed star made of two squares.
function star(x, cx, cy, r, color, w) {
  x.beginPath(); for (let i = 0; i < 16; i++) { const a = i * TAU / 16, q = i % 2 ? r * Math.cos(Math.PI / 4) / Math.cos(Math.PI / 8) : r; x[i ? 'lineTo' : 'moveTo'](cx + q * Math.cos(a), cy + q * Math.sin(a)); }
  x.closePath(); x.strokeStyle = color; x.lineWidth = w; x.lineJoin = 'round'; x.stroke();
}
