// Where every word goes: justified lines as on a mushaf page, and one large ayah with its hints.
import { textWidth } from './kit.js';
import * as K from './kit.js';

/// Breaks boxes into full lines, chosen together so that no line is much looser than its neighbours. `stretch` says how
/// much of a line's slack goes to the room inside a box, where an ayah mark stands. Spaces may shrink by a quarter.
export function breakLines(widths, stretch, space, width) {
  const n = widths.length, best = new Array(n + 1).fill(Infinity), from = new Array(n + 1).fill(0);
  best[0] = 0;
  for (let i = 0; i < n; i++) {
    if (best[i] === Infinity) continue;
    let w = -space, units = -1;
    for (let j = i; j < n; j++) {
      w += widths[j] + space; units += 1 + stretch[j];
      const ratio = (width - w) / Math.max(1, units) / space, end = j === n - 1;
      if (ratio < (end ? -.001 : -.25) && j > i) break;
      const c = best[i] + (end ? (j === i && n > 1 ? 4 : .035 * Math.min(1, Math.max(0, ratio))) : 1 + (ratio > 0 ? Math.pow(ratio / 1.1, 3) * 8 : ratio * ratio * 8));
      if (c < best[j + 1]) { best[j + 1] = c; from[j + 1] = i; }
    }
  }
  const lines = []; for (let e = n; e > 0; e = from[e]) lines.unshift([from[e], e]);
  return { lines, cost: best[n] };
}

/// The text of a surah as on a page. Positions are from the right edge of the column, in points.
export function pageLayout(surah, width, sizes, pitch) {
  const items = [], stretch = []; let pick = null;
  surah.verses.forEach((v, a) => v.forEach((w, i) => { const end = i === v.length - 1; items.push({ a, i, end, w: w.a / 1000 }); stretch.push(end ? .7 : 0); }));
  for (const size of sizes) {
    const boxes = items.map(t => t.w * size + (t.end ? size * 1.23 : 0)), { lines, cost } = breakLines(boxes, stretch, size * .2, width);
    const score = cost / lines.length - size * .012;
    if (!pick || score < pick.score) pick = { size, boxes, lines, score };
  }
  const { size, boxes, lines } = pick, mark = size * .98, space = size * .2, words = [], marks = [];
  lines.forEach(([s, e], n) => {
    let sum = 0, units = e - s - 1; for (let j = s; j < e; j++) { sum += boxes[j]; units += stretch[j]; }
    const slack = width - sum - (e - s - 1) * space, y = (n + 1) * pitch * size, full = n < lines.length - 1 && units > 0 && slack / units < size * .9, unit = full ? slack / units : 0;
    let right = full ? 0 : slack / 2;
    for (let j = s; j < e; j++) {
      const { a, i, end, w } = items[j];
      words.push({ a, i, line: n, r: right, y, w: w * size });
      if (end) marks.push({ a, line: n, r: right + w * size + space * 1.25 + unit * .7 + mark / 2, y: y - size * .3, d: mark });
      right += boxes[j] + space + unit * (1 + stretch[j]);
    }
  });
  return { size, words, marks, height: lines.length * pitch * size, lines: lines.length };
}

/// Lines of roughly the same length, as few as fit.
export function balance(widths, space, width) {
  const n = widths.length, count = limit => {
    let lines = 1, w = widths[0];
    for (let i = 1; i < n; i++) { if (w + space + widths[i] > limit) { lines++; w = widths[i]; } else w += space + widths[i]; }
    return lines;
  };
  let low = Math.max(...widths), high = Math.max(width, low); const need = count(high);
  for (let i = 0; i < 24 && high - low > .25; i++) { const m = (low + high) / 2; if (count(m) <= need) high = m; else low = m; }
  const lines = [[0, 1]]; let w = widths[0];
  for (let i = 1; i < n; i++) { if (w + space + widths[i] > high + .01) { lines.push([i, i + 1]); w = widths[i]; } else { lines[lines.length - 1][1] = i + 1; w += space + widths[i]; } }
  return lines;
}

const HINT = 14.5;
export function ayahSize(count, width) {
  const base = count > 40 ? 30 : count > 20 ? 33 : count > 12 ? 37 : count > 6 ? 42 : count > 4 ? 46 : count > 2 ? 52 : 58;
  return Math.min(base * Math.min(1.12, width / 354), width / 4.6);
}

/// One ayah in its two states: at rest between its neighbours, and open with the hint under each word.
/// Both keep the same line breaks, so words only glide apart and never jump to another line.
export function ayahBlock(words, width, hints) {
  // A little smaller is better than one line more.
  const base = ayahSize(words.length, width); let best = null;
  for (const f of [1, .95, .9, .86]) { const b = blockAt(words, width, hints, base * f); if (!best || b.lines < best.lines) best = b; }
  return best;
}
function blockAt(words, width, hints, size) {
  const widest = Math.max(...words.map(w => w.a)) / 1000;
  size = Math.min(size, width / widest);
  const k = size / 1000, latin = hints ? words.map(w => w.l ? textWidth(w.l, 'ital', HINT) : 0) : words.map(() => 0);
  const mark = Math.min(36, size * .8), cells = words.map((w, i) => Math.max(w.a * k, latin[i] + 2));
  cells[cells.length - 1] += mark + size * .3;
  const space = Math.max(size * .2, hints ? 9 : 0), lines = balance(cells, space, width);
  const top = Math.min(...words.map(w => w.b[1])), bottom = Math.max(...words.map(w => w.b[3]));
  const above = -top * k, below = Math.max(bottom, 420) * k, step = above + below + (hints ? 30 : 10) + size * .08;
  const rest = Math.max(23, Math.min(29, size * .6)), q = rest / 1000, restMark = rest * .92, restSpace = rest * .21, restStep = rest * 2.02;
  const out = [], n = lines.length;
  lines.forEach(([s, e], line) => {
    const open = cells.slice(s, e).reduce((a, b) => a + b, 0) + (e - s - 1) * space;
    const shut = words.slice(s, e).reduce((a, w) => a + w.a * q, 0) + (e - s - 1) * restSpace + (e === words.length ? restMark + restSpace * 1.3 : 0);
    let r = -open / 2, p = -shut / 2; // from the middle of the column, growing towards the left
    for (let i = s; i < e; i++) {
      const tail = i === words.length - 1 ? mark + size * .3 : 0, cell = cells[i] - tail, w = words[i].a;
      out.push({ line, c: r + cell / 2, w: w * k, cell, y: above + line * step, rc: p + w * q / 2, rw: w * q, ry: rest * 1.25 + line * restStep, latin: latin[i] });
      if (tail) out.mark = { c: r + cell + size * .3 + mark / 2, d: mark, y: above + line * step - size * .29, rc: p + w * q + restSpace * 1.3 + restMark / 2, rd: restMark, ry: rest * 1.25 + line * restStep - rest * .3 };
      r += cells[i] + space; p += w * q + restSpace;
    }
  });
  return { size, rest, words: out, mark: out.mark, lines: n, above, below, step, hintY: below + 17, height: above + (n - 1) * step + below + (hints ? 24 : 4), restHeight: rest * 1.25 + (n - 1) * restStep + rest * .6 };
}
