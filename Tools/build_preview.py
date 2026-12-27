#!/usr/bin/env python3
"""Build the data of the browser version in Preview.

    python3 -m pip install fonttools uharfbuzz
    python3 Tools/build_preview.py --fonts <folder>

<folder> holds these files of https://github.com/google/fonts (ofl/sourceserif4, ofl/inter, ofl/reemkufi), all under the
SIL Open Font License: SourceSerif4[opsz,wght].ttf, SourceSerif4-Italic[opsz,wght].ttf, Inter[opsz,wght].ttf and
ReemKufi[wght].ttf. Amiri Quran is in this repository.

The browser version draws letters as shapes, exactly as the app does. This writes the outline of every glyph that is
used, and for every distinct word of the Quran which glyphs it is made of and where they stand. Words, hints, timings and
rules are read by the page itself from AyahLoop/Readings.

Writes Preview/data/core.json, which is enough for the four surahs with recordings, and Preview/data/shapes.json with
the words of all the others.
"""
import argparse
import io
import json
import pathlib
import re
import unicodedata

import uharfbuzz as hb
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.recordingPen import DecomposingRecordingPen, replayRecording
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

from check_recordings import milliseconds

ROOT = pathlib.Path(__file__).resolve().parent.parent
LETTERS = "".join(map(chr, range(32, 127))) + "\u0101\u012b\u016b\u1e25\u1e63\u1e0d\u1e6d\u1e93\u02bf\u02be\u2019\u2018\u201c\u201d\u00b7\u2013\u2026"

# Letters that don't join the one after them.
ENDS = "\u0621\u0622\u0623\u0624\u0625\u0627\u0629\u062f\u0630\u0631\u0632\u0648\u0649\u0671"


def seated(text):
    """The text as it is drawn, and for each of its signs the place in the text, or -1.

    A small alif between two joined letters stands on a stroke of its own, as in printed mushafs. Tanzil leaves the stroke
    out, so it is added here for drawing only. It is part of the line that joins the letters, and no letter itself."""
    drawn, places = "", []
    for i, sign in enumerate(text):
        if sign == "\u0670":
            letter = next((c for c in reversed(text[:i]) if unicodedata.category(c) != "Mn"), "")
            after = next((c for c in text[i + 1:] if unicodedata.category(c) != "Mn"), "")
            if after and after != "\u0621" and unicodedata.name(letter, "").startswith("ARABIC LETTER") and letter not in ENDS:
                drawn += "\u0640"
                places.append(-1)
        drawn += sign
        places.append(i)
    return drawn, places


def plain_kufi(name):
    """The plainer forms of the Kufic font, with an open ha and without cuts through the tall letters. In a joined lam-alif
    they have such a cut themselves, so a name with one keeps the other forms."""
    cut = re.search("[^\u0621-\u0625\u0627\u0629\u062f-\u0632\u0648 ]\u0644[\u0627\u0622\u0623\u0625]", name)
    return {"cv01": [(0, 5, 1)] if cut else True}


class Shaper:
    """Turns text into glyphs, measured in thousandths of the type size with down positive."""

    def __init__(self, font):
        data = io.BytesIO()
        font.save(data)
        self.font = TTFont(io.BytesIO(data.getvalue()))
        self.shaper = hb.Font(hb.Face(data.getvalue()))
        self.scale = 1000 / self.shaper.face.upem
        self.glyphs, self.names, self.used = self.font.getGlyphSet(), self.font.getGlyphOrder(), {}

    def outline(self, glyph):
        if glyph not in self.used:
            name, pen, bounds = self.names[glyph], SVGPathPen(self.glyphs, ntos=lambda v: "%d" % round(v)), BoundsPen(self.glyphs)
            self.glyphs[name].draw(TransformPen(pen, (self.scale, 0, 0, -self.scale, 0, 0)))
            self.glyphs[name].draw(bounds)
            self.used[glyph] = pen.getCommands(), bounds.bounds and [v * self.scale for v in bounds.bounds]
        return self.used[glyph]

    def halves(self, glyph):
        """The font draws a small alif and the stroke under it as one glyph. Only the alif takes a color, so they are told apart
        here: numbers for the stroke and for the alif, or nothing when the glyph is only one of them."""
        if (200000 + glyph) not in self.used:
            pen, parts, part = DecomposingRecordingPen(self.glyphs), ([], []), []
            self.glyphs[self.names[glyph]].draw(pen)
            for step in pen.value:
                part.append(step)
                if step[0] == "closePath":
                    bounds = BoundsPen(None)
                    replayRecording(part, bounds)
                    parts[bounds.bounds[1] * self.scale > 150].extend(part)
                    part = []
            if not all(parts):
                return None
            for number, part in zip((100000 + glyph, 200000 + glyph), parts):
                path = SVGPathPen(None, ntos=lambda v: "%d" % round(v))
                replayRecording(part, TransformPen(path, (self.scale, 0, 0, -self.scale, 0, 0)))
                self.used[number] = path.getCommands(), None
        return 100000 + glyph, 200000 + glyph

    def run(self, text, features=None):
        buffer = hb.Buffer()
        buffer.add_str(text)
        buffer.guess_segment_properties()
        buffer.cluster_level = hb.BufferClusterLevel.MONOTONE_CHARACTERS
        hb.shape(self.shaper, buffer, features or {})
        return buffer

    def width(self, text, features=None):
        return round(sum(p.x_advance for p in self.run(text, features).glyph_positions) * self.scale)

    def shape(self, text, features=None):
        """[width, left, top, right, bottom, then for each glyph: number, x, y, index of its letter]"""
        drawn, places = seated(text)
        buffer, x, y, glyphs, box = self.run(drawn, features), 0, 0, [], None
        for info, place in zip(buffer.glyph_infos, buffer.glyph_positions):
            assert info.codepoint, f"no glyph for a letter of {text}"
            left, base = (x + place.x_offset) * self.scale, -(y + place.y_offset) * self.scale
            bounds = self.outline(info.codepoint)[1]
            if bounds:
                two = self.halves(info.codepoint) if places[info.cluster] < 0 else None
                if two:
                    glyphs += [two[0], round(left), round(base), -1, two[1], round(left), round(base), places[info.cluster + 1]]
                else:
                    glyphs += [info.codepoint, round(left), round(base), places[info.cluster]]
                own = left + bounds[0], base - bounds[3], left + bounds[2], base - bounds[1]
                box = own if box is None else (min(box[0], own[0]), min(box[1], own[1]), max(box[2], own[2]), max(box[3], own[3]))
            x += place.x_advance
            y += place.y_advance
        return [round(x * self.scale), *map(round, box), *glyphs]

    def outlines(self):
        return {str(glyph): path for glyph, (path, _) in sorted(self.used.items()) if path}


def latin(font):
    """One outline and width for each character, and the pairs that stand closer or further apart."""
    face, letters, pairs = Shaper(font), {}, {}
    known = [c for c in LETTERS if ord(c) in font.getBestCmap()]
    for c in known:
        letters[c] = [face.outline(face.run(c).glyph_infos[0].codepoint)[0], face.width(c)]
    plain = {"liga": False, "clig": False, "dlig": False}
    for a in known:
        for b in known:
            shift = 0 if " " in a + b else face.width(a + b, plain) - letters[a][1] - letters[b][1]
            if abs(shift) >= 3:
                pairs[a + b] = shift
    return {"g": letters, "k": pairs}


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--fonts", type=pathlib.Path, required=True)
    fonts = options.parse_args().fonts

    def cut(name, **axes):
        return instantiateVariableFont(TTFont(fonts / name), axes)

    quran, kufi = Shaper(TTFont(ROOT / "AyahLoop/AmiriQuran-Regular.ttf")), Shaper(cut("ReemKufi[wght].ttf", wght=500))
    rows = [line.split("\t") for line in (ROOT / "Tools/Sources/surahs.tsv").read_text(encoding="utf-8").splitlines()[1:]]
    surahs = [{"n": int(n), "name": name, "ar": arabic, "count": int(count), "title": kufi.shape("\u0633\u0648\u0631\u0629 " + arabic, plain_kufi(arabic)),
               "short": quran.shape(arabic)} for n, name, arabic, count in rows]
    recordings = {int(p.stem): p for p in (ROOT / "Preview/Audio").glob("*.mp3")}
    first, near, far = 1, {}, {}
    for surah in surahs:
        page = json.loads((ROOT / f"AyahLoop/Readings/{surah['n']:03d}.json").read_text(encoding="utf-8"))
        texts = page.get("basmalah", "").split() + [word["text"] for verse in page["verses"] for word in verse]
        shapes = near if first in recordings else far
        shapes.update((text, quran.shape(text)) for text in texts if text not in shapes)
        first += surah["count"]
    code = (ROOT / "AyahLoop/Reading.swift").read_text(encoding="utf-8")
    names = {case: raw or case for line in re.findall(r"^    case (\w.*)$", code[:code.index("var guide")], re.M)
             for case, raw in re.findall(r'(\w+)(?: = "(\w+)")?(?:, |$)', line)}
    guide = {names[case]: [title, text] for case, title, text in re.findall(r'case \.(\w+): return \("([^"]+)", "([^"]+)"\)', code)}
    assert len(guide) == len(names), "a tajwid rule has no explanation"
    core = {
        "quran": quran.outlines(), "kufi": kufi.outlines(), "digits": [quran.shape(chr(0x660 + i)) for i in range(10)],
        "surahs": surahs, "words": near, "rules": guide,
        "seconds": {n: round(milliseconds(p.read_bytes()) / 1000, 3) for n, p in sorted(recordings.items())},
        "latin": {
            "serifb": latin(cut("SourceSerif4[opsz,wght].ttf", opsz=30, wght=600)),
            "ital": latin(cut("SourceSerif4-Italic[opsz,wght].ttf", opsz=12, wght=400)),
            "sans": latin(cut("Inter[opsz,wght].ttf", opsz=14, wght=440)),
            "sansm": latin(cut("Inter[opsz,wght].ttf", opsz=14, wght=560)),
            "sansb": latin(cut("Inter[opsz,wght].ttf", opsz=18, wght=650)),
        },
    }
    core["quran"] = quran.outlines()  # the digits are in by now
    out = ROOT / "Preview/data"
    out.mkdir(parents=True, exist_ok=True)
    far = {text: shape for text, shape in far.items() if text not in near}
    for name, data in ("core", core), ("shapes", far):
        path = out / f"{name}.json"
        path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        print(f"{path.relative_to(ROOT)}: {path.stat().st_size:,} bytes")
    print(f"{len(near):,} + {len(far):,} words, {len(quran.used)} glyphs, {len(guide)} rules, {len(recordings)} recordings")


if __name__ == "__main__":
    main()
