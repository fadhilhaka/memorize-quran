#!/usr/bin/env python3
"""Check every ayah that build_readings.py wrote.

    python3 Tools/check_readings.py [--corpus FILE] [--transliteration FILE] [--list]

The Arabic, timings and tajwid are compared with their sources by a second route: the data is put back together and has
to give the source again. Two optional files make the check independent of those sources:

  --corpus           quranic-corpus-morphology-0.4.txt from the Quranic Arabic Corpus (corpus.quran.com), a separate copy
                     of the Uthmani text, one word at a time. The Python package quran-transcript 0.12.0 contains it.
  --transliteration  quran_transliteration.json from the npm package quran-json 3.1.2: Tanzil's own Latin transliteration.
"""
import argparse
import collections
import json
import re
import sys

from build_readings import ROOT, load_surahs, load_text, source

problems = []

# Words whose hint differs from Tanzil's transliteration after the two spellings are brought together. Each was read
# against the Arabic on 27 December 2026: they are slips and habits of that transliteration, not of the hints.
REVIEWED_DIFFERENCES = 152
WITHOUT_HINT = {(11, 41, 6), (12, 11, 6), (41, 44, 9)}


def expect(condition, message):
    if not condition:
        problems.append(message)


def check_structure(surahs, text):
    expect(len(surahs) == 114, "There are not 114 surahs")
    expect(list(text) == [(s, a) for s, _, _, n in surahs for a in range(1, n + 1)], "The ayahs are not in order")
    expect(len(text) == 6236, "There are not 6236 ayahs")
    swift = (ROOT / "AyahLoop/SurahCatalog.swift").read_text("utf-8")
    rows = re.findall(r'\("([^"]+)", "([^"]+)", (\d+), (\d+), \d+\)', swift)
    first = 1
    for (number, name, arabic, count), row in zip(surahs, rows):
        expect(row == (name, arabic, str(first), str(count)), f"SurahCatalog.swift is wrong for {number}")
        first += count
    expect(len(rows) == 114 and first == 6237, "SurahCatalog.swift does not end at ayah 6236")
    expect(len(list((ROOT / "AyahLoop/Readings").iterdir())) == 114, "There are not 114 files in Readings")


def check_arabic(key, words, line, basmalah):
    surah, ayah = key
    joined = " ".join(w["text"] for w in words)
    if ayah == 1 and surah not in (1, 9):
        opening = line[:len(line) - len(joined)]
        # 95 and 97 write it with a shadda on its first letter.
        expect(opening in (basmalah + " ", basmalah[0] + "\u0651" + basmalah[1:] + " "), f"{surah}:1 does not follow the basmalah")
        expect(line == opening + joined, f"{surah}:{ayah} differs from Tanzil")
    else:
        expect(line == joined, f"{surah}:{ayah} differs from Tanzil")
    return len(line) - len(joined)


def check_timing(key, words, segments, counts):
    latest = 0
    exact = {(a, start, end) for a, b, start, end in segments if b - a == 1}
    for index, word in enumerate(words):
        if "startMS" not in word:
            counts["words without timing"] += 1
            continue
        start, end = word["startMS"], word["endMS"]
        expect(latest <= start < end, f"{key} word {index + 1}: timing out of order")
        expect(any(a == index and end == e and 0 <= start - s <= 20 for a, s, e in exact),
               f"{key} word {index + 1}: timing is not in the source")
        latest = end
    missing = sum("startMS" not in w for w in words)
    counts["ayahs with some words untimed"] += 0 < missing < len(words)
    counts["ayahs without any timing"] += missing == len(words)


def check_tajwid(key, words, line, skipped, annotations, counts):
    shown, at = collections.Counter(), skipped
    for word in words:
        for mark in word.get("marks", []):
            for i in range(mark["offset"], mark["offset"] + mark["length"]):
                shown[at + i, mark["rule"]] += 1
        at += len(word["text"]) + 1
    wanted = collections.Counter(
        (i, a["rule"]) for a in annotations for i in range(a["start"], a["end"]) if i >= skipped and line[i] != " ")
    expect(shown == wanted, f"{key}: tajwid marks differ from the source")
    for a in annotations:
        letter = {"hamzat_wasl": "\u0671", "lam_shamsiyyah": "\u0644"}.get(a["rule"])
        expect(letter is None or line[a["start"]] == letter, f"{key}: a tajwid mark sits on the wrong letter")
        expect(a["end"] <= len(line), f"{key}: a tajwid mark runs past the ayah")
        counts["tajwid marks"] += a["start"] >= skipped


BUCKWALTER = dict(zip("'>&<}AbptvjHxd*rzs$SDTZEg_fqklmnhwYyFNKaui~o^#`{:@\"[;,.!-+%]",
                      "\u0621\u0623\u0624\u0625\u0626\u0627\u0628\u0629\u062a\u062b\u062c\u062d\u062e\u062f\u0630\u0631"
                      "\u0632\u0633\u0634\u0635\u0636\u0637\u0638\u0639\u063a\u0640\u0641\u0642\u0643\u0644\u0645\u0646"
                      "\u0647\u0648\u0649\u064a\u064b\u064c\u064d\u064e\u064f\u0650\u0651\u0652\u0653\u0654\u0670\u0671"
                      "\u06dc\u06df\u06e0\u06e2\u06e3\u06e5\u06e6\u06e8\u06ea\u06eb\u06ec\u06ed"))


def check_corpus(path, readings, counts):
    verses = collections.defaultdict(dict)
    for line in open(path, encoding="utf-8"):
        match = re.match(r"\((\d+):(\d+):(\d+):\d+\)\t([^\t]+)\t", line)
        if match:
            surah, ayah, word = map(int, match.groups()[:3])
            form = "".join(BUCKWALTER.get(c, c) for c in match[4])
            verses[surah, ayah][word] = verses[surah, ayah].get(word, "") + form
    expect(verses.keys() == readings.keys(), "The corpus has other ayahs")
    for key, words in readings.items():
        # The corpus counts the two words of 37:130's name as one.
        theirs = " ".join(verses[key][n] for n in sorted(verses[key])).split(" ")
        ours = [w["text"] for w in words]
        same = sum(a == b for a, b in zip(ours, theirs))
        counts["words identical in the corpus"] += same
        expect(ours == theirs, f"{key}: the Arabic differs from the corpus")


def plain_hint(hint):
    hint = hint.replace("ʿ", "E").replace("ʾ", "").replace("dh", "th").replace("ẓ", "th").replace("-", "")
    return hint.translate(str.maketrans("ḥṣḍṭāīū", "hsdtaIU"))


def plain_theirs(word):
    word = word.replace("AA", "\1").lower().replace("\1", "E").replace("oo", "U").replace("ee", "I")
    word = word.replace("o", "u").replace("'", "").replace("-", "")
    return re.sub(r"(^|(?<=[wfbk]a)|(?<=bi)|(?<=[aeiou]))l(th|sh|[tdrzsn])\2", r"\2\2", word)


def same_sound(ours, theirs):
    def key(word):
        word = re.sub(r"(?<=h)U$", "u", re.sub(r"(?<=h)I$", "i", word)).replace("awU", "awu")
        return re.sub(r"([a-zEUI])\1", r"\1", word)
    # They write the joining vowel after a prefix (biallahi), and leave the length of -hu and -hi out.
    joined = re.sub(r"^(a?(?:wa|fa)?(?:wa|fa|bi|ka|ta|li|la|a))[aiu]", r"\1", theirs)
    return key(ours) in (key(theirs), key(joined))


def check_hints(path, readings, counts, show):
    book = {(s["id"], v["id"]): v["transliteration"] for s in json.load(open(path, encoding="utf-8")) for v in s["verses"]}
    different = []
    for key, words in readings.items():
        ours = [plain_hint(w.get("latin", "")) for w in words]
        theirs = [plain_theirs(w) for w in book[key].split()]
        # They split some words, such as "ya ayyuha", so walk both lists and join their pieces where that fits.
        i = j = 0
        while i < len(ours):
            taken = next((n for n in (1, 2, 3) if j + n <= len(theirs) and same_sound(ours[i], "".join(theirs[j:j + n]))), 0)
            if not taken:
                different.append((key, words[i]["text"], words[i].get("latin"), " ".join(theirs[j:j + 1])))
                # Take up again where the next word matches.
                taken = next((n for n in (1, 2, 0, 3) if i + 1 < len(ours) and j + n < len(theirs)
                              and any(same_sound(ours[i + 1], "".join(theirs[j + n:j + n + m])) for m in (1, 2))), 1)
            i, j = i + 1, j + taken
    counts["hints that agree with Tanzil's transliteration"] = sum(map(len, readings.values())) - len(different)
    counts["hints that differ from it"] = len(different)
    if show:
        for row in different:
            print("  ", *row)
    expect(len(different) <= REVIEWED_DIFFERENCES, f"{len(different)} hints differ, but only {REVIEWED_DIFFERENCES} were reviewed")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--corpus")
    parser.add_argument("--transliteration")
    parser.add_argument("--list", action="store_true", help="show the hints that differ")
    options = parser.parse_args()
    text, notice = load_text()
    surahs = load_surahs()
    tajweed, align = source("tajweed.json"), source("Alafasy_128kbps.json")
    check_structure(surahs, text)
    expect(text[1, 1] and not text[9, 1].startswith(text[1, 1]), "The basmalah is not where it should be")
    counts, readings = collections.Counter(), {}
    for surah, name, _, count in surahs:
        page = json.loads((ROOT / f"AyahLoop/Readings/{surah:03}.json").read_text("utf-8"))
        expect(page["tanzilNotice"] == notice, f"{name}: Tanzil's notice is missing")
        expect(page["surah"] == surah and len(page["verses"]) == count, f"{name}: wrong number of ayahs")
        shown = [page["basmalah"]] if "basmalah" in page else []
        expect(" ".join(shown + [w["text"] for w in page["verses"][0]]) == text[surah, 1], f"{name}: its opening differs from Tanzil")
        counts["surahs with their basmalah"] += len(shown)
        for ayah, words in enumerate(page["verses"], 1):
            key = surah, ayah
            readings[key] = words
            counts["ayahs"] += 1
            counts["words"] += len(words)
            skipped = check_arabic(key, words, text[key], text[1, 1])
            check_timing(key, words, align[key]["segments"], counts)
            check_tajwid(key, words, text[key], skipped, tajweed[key]["annotations"], counts)
            for index, word in enumerate(words, 1):
                expect(bool(word.get("latin")) != ((surah, ayah, index) in WITHOUT_HINT), f"{key} word {index}: hint missing")
    counts["words without a hint"] = len(WITHOUT_HINT)
    if options.corpus:
        check_corpus(options.corpus, readings, counts)
    if options.transliteration:
        check_hints(options.transliteration, readings, counts, options.list)
    for name, number in counts.items():
        print(f"{number:>7,}  {name}")
    if problems:
        print(f"\n{len(problems)} problems:", *problems[:40], sep="\n  ")
        sys.exit(1)
    print("\nNo problems found.")


if __name__ == "__main__":
    main()
