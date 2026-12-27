#!/usr/bin/env python3
"""Build Ayah Loop's reading data for all 114 surahs from its published sources.

    python3 Tools/build_readings.py --download     # fetch the two large sources, then build
    python3 Tools/build_readings.py                # build from Tools/.cache

Writes AyahLoop/Readings/001.json ... 114.json and AyahLoop/SurahCatalog.swift.
Nothing is typed in by hand: Arabic, timings and tajwid come from the sources
below, and the Latin hints are read off the Arabic by latin.py. Where a source
has nothing usable for a word, that part is left out of the data and the app
shows the word without it. Run check_readings.py afterwards.

Python 3.9 or later, standard library only.
"""
import argparse
import hashlib
import io
import json
import pathlib
import sys
import urllib.request
import zipfile

from latin import latin

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
CACHE = HERE / ".cache"
TEXT = HERE / "Sources/quran-uthmani.txt"
SURAHS = HERE / "Sources/surahs.tsv"
TEXT_SHA = "abe6447a5d29bb126383ba9120628060cf96dc9ef5b402a506fc251f6ed0b9a2"

# (cached name, address, member of the zip, SHA-256 of the member)
DOWNLOADS = [
    ("tajweed.json",
     "https://codeload.github.com/cpfair/quran-tajweed/zip/496f71cd191da00fa2a37ded79dbbddb033bb0ad",
     "quran-tajweed-496f71cd191da00fa2a37ded79dbbddb033bb0ad/output/tajweed.hafs.uthmani-pause-sajdah.json",
     "151d616ad37a4cc21a80f20d5e1104c5b408375107ddd4d71247dea4c05ebf67"),
    ("Alafasy_128kbps.json",
     "https://github.com/cpfair/quran-align/releases/download/release-2016-11-24/quran-align-data-2016-11-24.zip",
     "Alafasy_128kbps.json",
     "55c1353848d8f3140abab72bb5d1d4533476a8219f6241079a425d232f001eb7"),
]

SOURCES = {
    "text": "Tanzil Project, Uthmani 1.0.2, http://tanzil.net/ (CC BY 3.0). Verbatim words; the basmalah that Tanzil "
            "puts before ayah 1 of 112 surahs is not in the recordings and is kept apart, as \"basmalah\".",
    "tajwid": "Collin Fair, quran-tajweed (CC BY 4.0), https://github.com/cpfair/quran-tajweed/tree/"
              "496f71cd191da00fa2a37ded79dbbddb033bb0ad . Rule spans projected to word-relative UTF-16 ranges.",
    "timing": "Collin Fair, quran-align, Alafasy_128kbps.json (CC BY 4.0), https://github.com/cpfair/quran-align/"
              "releases/tag/release-2016-11-24 . Milliseconds; words the source could not time have none.",
    "license": "https://creativecommons.org/licenses/by/4.0/",
    "transliteration": "Latin hints prepared for Ayah Loop by Tools/latin.py from the Tanzil text.",
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def download():
    CACHE.mkdir(exist_ok=True)
    for name, url, member, digest in DOWNLOADS:
        target = CACHE / name
        if target.exists() and sha(target.read_bytes()) == digest:
            continue
        print("Downloading", url)
        with urllib.request.urlopen(url) as response:
            data = zipfile.ZipFile(io.BytesIO(response.read())).read(member)
        if sha(data) != digest:
            sys.exit(f"{name}: not the expected file")
        target.write_bytes(data)


def source(name):
    digest = next(d for n, _, _, d in DOWNLOADS if n == name)
    path = CACHE / name
    if not path.exists():
        sys.exit(f"{path} is missing. Run this again with --download.")
    data = path.read_bytes()
    if sha(data) != digest:
        sys.exit(f"{path} is not the expected file")
    return {(v["surah"], v["ayah"]): v for v in json.loads(data)}


def load_text():
    data = TEXT.read_bytes()
    if sha(data) != TEXT_SHA:
        sys.exit(f"{TEXT} has been changed. Tanzil's terms allow verbatim copies only.")
    verses, notice = {}, []
    for line in data.decode("utf-8").splitlines():
        if line.startswith("#"):
            notice.append(line)
        elif line.strip():
            surah, ayah, text = line.split("|")
            verses[int(surah), int(ayah)] = text
    return verses, "\n".join(notice)


def load_surahs():
    rows = [line.split("\t") for line in SURAHS.read_text("utf-8").splitlines()[1:]]
    return [(int(n), name, arabic, int(count)) for n, name, arabic, count in rows]


def opening_of(surah, text, basmalah):
    """The basmalah that stands before the first ayah, exactly as Tanzil writes it there."""
    if surah in (1, 9):
        return None  # in Al-Fatihah it is the first ayah, and At-Tawbah has none
    # Two surahs join the basmalah to the one before, written with a shadda on its first letter.
    return next(b for b in (basmalah, basmalah[0] + "\u0651" + basmalah[1:]) if text.startswith(b + " "))


def recited_words(key, text, basmalah):
    """The words of the recording and where they begin in Tanzil's line."""
    surah, ayah = key
    opening = opening_of(surah, text, basmalah) if ayah == 1 else None
    skip = len(opening) + 1 if opening else 0
    words, at = [], skip
    for word in text[skip:].split(" "):
        words.append((at, word))
        at += len(word) + 1
    return words


def timings(count, entry):
    """Start and end for each word, or None for a word the source did not time on its own."""
    result = [None] * count
    segments = entry["segments"]
    if any(not (0 <= a < b <= count) for a, b, _, _ in segments):
        return result  # numbered against a different word count: 10:1 and 13:1
    timed = {i for a, b, _, _ in segments for i in range(a, b)}
    latest = 0
    for a, b, start, end in segments:
        start = max(start, latest)  # 50:30 has one overlap of a hundredth of a second
        # A word next to one the source missed has swallowed its neighbour's time.
        if b - a == 1 and end > start and (b == count or b in timed):
            result[a] = (start, end)
            latest = end
    return result


def build():
    text, notice = load_text()
    tajweed, align = source("tajweed.json"), source("Alafasy_128kbps.json")
    surahs = load_surahs()
    basmalah = text[1, 1]
    folder = ROOT / "AyahLoop/Readings"
    folder.mkdir(exist_ok=True)
    catalog, first = [], 1
    for surah, name, arabic, count in surahs:
        lines, spoken = [], 0
        for ayah in range(1, count + 1):
            key = surah, ayah
            words = recited_words(key, text[key], basmalah)
            times = timings(len(words), align[key])
            spoken += max(s[3] for s in align[key]["segments"])
            verse = []
            for index, (at, word) in enumerate(words):
                entry = {"text": word}
                hint = latin(word, last=index == len(words) - 1)
                if hint:
                    entry["latin"] = hint
                if times[index]:
                    entry["startMS"], entry["endMS"] = times[index]
                marks = []
                for mark in tajweed[key]["annotations"]:
                    a, b = max(mark["start"], at), min(mark["end"], at + len(word))
                    if a < b:
                        marks.append({"offset": a - at, "length": b - a, "rule": mark["rule"]})
                if marks:
                    entry["marks"] = sorted(marks, key=lambda m: (m["offset"], m["length"], m["rule"]))
                verse.append(entry)
            lines.append("    " + json.dumps(verse, ensure_ascii=False, separators=(",", ":")))
        head = json.dumps({"tanzilNotice": notice, "sources": SOURCES}, ensure_ascii=False, indent=2)[:-2]
        opening = opening_of(surah, text[surah, 1], basmalah)
        if opening:
            head += f',\n  "basmalah": {json.dumps(opening, ensure_ascii=False)}'
        body = f'{head},\n  "surah": {surah},\n  "verses": [\n' + ",\n".join(lines) + "\n  ]\n}\n"
        (folder / f"{surah:03}.json").write_text(body, "utf-8")
        catalog.append(f'        ("{name}", "{arabic}", {first}, {count}, {round(spoken / 1000)}),')
        first += count
    (ROOT / "AyahLoop/SurahCatalog.swift").write_text(
        "// Generated by Tools/build_readings.py. Edit Tools/Sources/surahs.tsv instead.\n\n"
        "extension Surah {\n"
        "    /// Name, Arabic name, number of its first ayah in the whole Quran, ayahs, seconds of recitation.\n"
        "    static let catalog: [(name: String, arabic: String, first: Int, count: Int, seconds: Int)] = [\n"
        + "\n".join(catalog) + "\n    ]\n}\n", "utf-8")
    print(f"Wrote {len(surahs)} surahs, {first - 1} ayahs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--download", action="store_true", help="fetch the sources that are not in the repository")
    if parser.parse_args().download:
        download()
    build()
