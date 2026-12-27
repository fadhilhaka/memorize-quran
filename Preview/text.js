// The text of a surah, put together from the app's own readings and the shape of every word, and the search for a surah.
import { core } from './kit.js';

/// A shaped run as the drawing kit takes it: width, box and glyphs.
export const run = ([a, l, t, r, b, ...g]) => ({ a, b: [l, t, r, b], g });

/// `page` is a file of AyahLoop/Readings, `shapes` has the glyphs of each word by its text.
export function surah(page, shapes) {
  const shape = text => { const s = core.words[text] || shapes[text]; if (!s) throw Error('No shape for ' + text); return { ...run(s), s: text }; };
  return {
    n: page.surah, basmala: page.basmalah?.split(' ').map(shape),
    verses: page.verses.map(v => v.map(w => ({ ...shape(w.text), l: w.latin, t: w.startMS === undefined ? null : [w.startMS, w.endMS], m: w.marks }))),
  };
}
export const isShaped = page => page.verses.every(v => v.every(w => core.words[w.text]));

// Finds a surah by name or number, and an ayah by "2:255", "2 255" or "baqarah 255". The same rules as SurahSearch in the app.
const ARTICLES = new Set(['al', 'an', 'ar', 'as', 'ash', 'at', 'ath', 'ad', 'adh', 'az']), SPELLINGS = [['sy', 'sh'], ['ts', 'th'], ['dz', 'dh'], ['o', 'a'], ['ai', 'ay'], ['au', 'aw']];
function keys(text) {
  let plain = text.normalize('NFKD').replace(/\p{M}/gu, '').normalize('NFC').toLowerCase();
  for (const [from, to] of SPELLINGS) plain = plain.replaceAll(from, to);
  const words = plain.replaceAll('-', ' ').split(/\s+/).filter(w => w && !['surah', 'surat', '\u0633\u0648\u0631\u0629'].includes(w));
  const joined = parts => { let r = ''; for (const c of parts.join('')) if (/\p{L}/u.test(c) && c !== r.at(-1)) r += c; return r; };
  const whole = joined(words); if (!whole) return [];
  if (words.length > 1 && ARTICLES.has(words[0])) return [whole, joined(words.slice(1))];
  return whole.startsWith('\u0627\u0644') && whole.length > 4 ? [whole, whole.slice(2)] : [whole];
}
let names;
export function find(query) {
  names ??= core.surahs.map(s => [...keys(s.name), ...keys(s.ar)]);
  const typed = [...query].map(c => /\p{Nd}/u.test(c) ? String((c.codePointAt(0) - (c.codePointAt(0) >= 0x6F0 ? 0x6F0 : c.codePointAt(0) >= 0x660 ? 0x660 : 0x30)) % 10) : c).join('');
  const numbers = (typed.match(/\d+/g) || []).map(Number), wanted = keys(typed.replace(/\d/g, '')), name = wanted.at(-1);
  const inside = (ayah, s) => ayah && s && ayah >= 1 && ayah <= s.count ? ayah : null;
  if (name) {
    const surahs = core.surahs.map((s, i) => [names[i].includes(name) ? 0 : names[i].some(n => wanted.some(w => n.startsWith(w))) ? 1 : names[i].some(n => n.includes(name)) ? 2 : 3, s]).filter(r => r[0] < 3).sort((a, b) => a[0] - b[0] || a[1].n - b[1].n).map(r => r[1]);
    return { surahs, ayah: inside(numbers[0], surahs[0]) };
  }
  if (numbers.length > 1) { const s = core.surahs[numbers[0] - 1]; return { surahs: s ? [s] : [], ayah: inside(numbers[1], s) }; }
  return { surahs: numbers.length ? core.surahs.filter(s => String(s.n).startsWith(String(numbers[0]))) : core.surahs, ayah: null };
}
