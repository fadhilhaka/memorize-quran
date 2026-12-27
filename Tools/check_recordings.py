#!/usr/bin/env python3
"""Check that each recording belongs to its ayah.

    python3 Tools/check_recordings.py --folder ~/recitations            # all 6236, about 1.7 GB
    python3 Tools/check_recordings.py --folder ~/recitations --surahs 36,67
    python3 Tools/check_recordings.py --folder Preview/Audio --surahs 1,112,113,114

Recordings that are not in the folder yet are downloaded from Al Quran Cloud, a few at a time. Keep them out of the
repository: the copyright stays with the reciter.

The word timings were measured on these recordings. So the right recording lasts a little longer than its last word, and
no two ayahs with different words share one.
"""
import argparse
import concurrent.futures
import hashlib
import json
import pathlib
import sys
import urllib.request

from build_readings import ROOT, load_surahs

ADDRESS = "https://cdn.islamic.network/quran/audio/128/ar.alafasy/{}.mp3"
RATES = {1: [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
         2: [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]}
SAMPLES = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]}
LONGEST_TAIL = 5000  # milliseconds of silence after the last word that would be surprising


def milliseconds(data):
    """The length of an MP3, added up frame by frame."""
    at, total = 0, 0.0
    if data[:3] == b"ID3":
        at = 10 + sum((b & 0x7F) << shift for b, shift in zip(data[6:10], (21, 14, 7, 0)))
    while at + 4 <= len(data):
        head = int.from_bytes(data[at:at + 4], "big")
        version, layer, rate, sample = head >> 19 & 3, head >> 17 & 3, head >> 12 & 15, head >> 10 & 3
        if head >> 21 != 0x7FF or version == 1 or layer != 1 or rate in (0, 15) or sample == 3:
            at += 1
            continue
        first = version == 3
        hertz = SAMPLES[version][sample]
        samples = 1152 if first else 576
        total += samples * 1000 / hertz
        at += samples // 8 * RATES[1 if first else 2][rate] * 1000 // hertz + (head >> 9 & 1)
    return total


def fetch(number, folder):
    path = folder / f"{number}.mp3"
    if not path.exists():
        with urllib.request.urlopen(ADDRESS.format(number), timeout=60) as response:
            data = response.read()
        path.write_bytes(data)
    return number, path.read_bytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--folder", required=True, type=pathlib.Path)
    parser.add_argument("--surahs", help="numbers with commas between them; all when left out")
    options = parser.parse_args()
    wanted = {int(n) for n in options.surahs.split(",")} if options.surahs else set(range(1, 115))
    options.folder.mkdir(parents=True, exist_ok=True)
    ayahs, first = {}, 1
    for surah, _, _, count in load_surahs():
        if surah in wanted:
            verses = json.loads((ROOT / f"AyahLoop/Readings/{surah:03}.json").read_text("utf-8"))["verses"]
            for ayah, words in enumerate(verses, 1):
                ayahs[first + ayah - 1] = (f"{surah}:{ayah}", " ".join(w["text"] for w in words),
                                           max((w["endMS"] for w in words if "endMS" in w), default=0))
        first += count
    problems, contents, tails = [], {}, []
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        jobs = {pool.submit(fetch, number, options.folder): number for number in ayahs}
        for done, job in enumerate(concurrent.futures.as_completed(jobs), 1):
            place, text, end = ayahs[jobs[job]]
            try:
                _, data = job.result()
            except OSError as error:
                problems.append(f"{place}: could not be downloaded ({error})")
                continue
            tail = milliseconds(data) - end
            if tail < -50:
                problems.append(f"{place}: the recording ends {-tail / 1000:.1f} s before its last word")
            elif end and tail > LONGEST_TAIL:
                problems.append(f"{place}: the recording goes on for {tail / 1000:.1f} s after its last word")
            elif end:
                tails.append(tail)
            twin = contents.setdefault(hashlib.sha256(data).hexdigest(), (place, text))
            if twin[1] != text:
                problems.append(f"{place}: the same recording as {twin[0]}")
            if done % 500 == 0:
                print(f"{done} of {len(ayahs)}")
    print(f"Checked {len(ayahs)} recordings. After the last word they go on for {min(tails, default=0):.0f} to "
          f"{max(tails, default=0):.0f} ms.")
    if problems:
        print(f"{len(problems)} to look at:", *problems, sep="\n  ")
        sys.exit(1)
    print("Every recording fits its ayah.")


if __name__ == "__main__":
    main()
