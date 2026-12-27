# Ayah Loop

Ayah Loop is an iPhone and CarPlay audio design prototype for listening to Quran recitation and making room to recall it. It covers all 114 surahs with one reciter, and is not yet a production-ready app. The text of the whole Quran is in the app. So are the recordings of Al-Fatihah, Al-Ikhlas, Al-Falaq and An-Nas; every other surah is downloaded once and then plays offline. The iPhone can display Arabic ayahs; CarPlay remains audio-only.

In Practice, each ayah plays twice with an equally long silent interval between recitations. Listen plays each ayah once. Playback continues to the end of the selected surah, then stops; it never wraps or starts automatically on launch or connection.

In the car, the root list offers Play or Resume to open standard Now Playing, or Practice or Listen to choose a surah and start it. The optional Ayahs queue, replay and skip controls use system audio templates. The car lists only the surahs that are on the phone, in groups when they are more than the car allows in one list, so every row plays without a connection. A surah that is not there yet has to be downloaded on the iPhone before the drive; after that the car flow needs no phone interaction. Both scenes share one player and bookmark. Pause preserves the in-memory position; a cold launch restores the selected surah, ayah and mode at the beginning of that ayah, paused. A call can resume only if the system permits it and the user has not changed playback; unplugging pauses.

## Finding and downloading surahs

The Surahs list finds a surah by name, in Latin or Arabic letters, or by number, and goes straight to an ayah with "2:255" or "baqarah 255". The grid button beside the player jumps to any ayah of the current surah.

The arrow beside a surah downloads it. A surah plays only when all of its ayahs are on the phone: an incomplete one shows an error and never plays shortened. All 114 take about 1.7 GB; Al-Baqarah is the largest at about 117 MB. Download all fetches the rest one after the other. Downloads run while the app is open, keep the screen on, and carry on from the last finished ayah when they were stopped. Recordings are kept out of backups, and swiping a surah removes them.

## Reading on iPhone

After play, the current ayah appears with approximate word highlighting synchronized to the audio. Beside a long ayah the controls stay in view and the text scrolls along. Pausing freezes the highlight; the quiet recall interval and trailing silence have no highlighted word. Tap a word to start there on the first pass and continue in context, not as isolated speech. Each word carries a Latin pronunciation hint below it: macrons mark long vowels, doubled consonants show shadda, and hints follow the reciter's actual pronunciation, such as assimilated sun letters. Final written endings are shown even where the reciter drops them when pausing at a verse end. A hyphen sets off the article, a joined particle before a hamzah, and letters that would otherwise be read as one, as in "akhadhat-hum". The Tajwid guide explains the rules marked in that ayah and can toggle their colors. Text, timings and font are bundled for offline use.

Some parts are missing because their source has nothing usable, and the app then leaves them out: 105 of the 77,430 words, in 48 ayahs, have no timing and are not highlighted (in 10:1 and 13:1 no word has one), and 3 words have no Latin hint because they carry a special sign (11:41, 12:11 and 41:44). Pause marks are not part of this edition of the text and are not shown.

## Try the design

From the repository root:

```sh
python3 -m http.server 8127 --bind 127.0.0.1 --directory Preview
```

Open <http://127.0.0.1:8127/>. The offline browser walkthrough opens paused on the player for design purposes; the actual CarPlay interface starts in a list. The walkthrough is illustrative and still shows the first four surahs, and Apple controls the final CarPlay layout.

Open [AyahLoop.xcodeproj](AyahLoop.xcodeproj) in Xcode and run the AyahLoop scheme on an iPhone simulator. The checked-in project can optionally be regenerated with `xcodegen generate`; regeneration overwrites project signing edits.

## Audio and rights

Recitations are by Mishary Rashid Alafasy, from [Al Quran Cloud](https://alquran.cloud/cdn), edition `ar.alafasy` at 128 kbps, source numbers 1-6236. Only 1-7 and 6222-6236 are in this repository; the app downloads the others from the same source. Its [terms](https://alquran.cloud/terms-and-conditions) permit streaming, embedding and downloading for personal and educational use and ask apps to keep the files they fetched; copyright remains with the reciter. Verify recitation and distribution rights before public release, and do not add further recordings to this public repository before then.

Arabic: [Tanzil Project](https://tanzil.net/), [Uthmani 1.0.2](https://github.com/cpfair/quran-tajweed/files/7281388/quran-uthmani.txt) ([terms](https://tanzil.net/docs/Text_License)). `Tools/Sources/quran-uthmani.txt` is a verbatim copy with its notice, and each file in `AyahLoop/Readings` repeats the notice. The text puts the basmala before the first ayah of 112 surahs; it is not in those recordings and isn't shown. Al-Fatihah 1:1 is the basmala, and At-Tawbah has none.

Collin Fair's [quran-align](https://github.com/cpfair/quran-align/releases/tag/release-2016-11-24) (Alafasy_128kbps) and [quran-tajweed](https://github.com/cpfair/quran-tajweed/tree/496f71cd191da00fa2a37ded79dbbddb033bb0ad) data are [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The readings pair timestamps with per-word UTF-16 rule ranges. Joined rules can span words. Word boundaries are approximate; markings illustrate selected rules, not a substitute for a teacher. The Latin transliteration is prepared for this app: `Tools/latin.py` reads it off the letters and signs of the Tanzil text. [Amiri Quran](https://github.com/aliftype/amiri) is bundled under the [SIL Open Font License](AyahLoop/AmiriQuran-OFL.txt).

## Rebuilding and checking the data

```sh
python3 Tools/build_readings.py --download   # writes AyahLoop/Readings and SurahCatalog.swift
python3 Tools/check_readings.py              # puts the data back together and compares it with the sources
python3 Tools/check_recordings.py --folder ~/recitations   # downloads about 1.7 GB and compares lengths
```

`check_readings.py` can also compare the Arabic, word by word, with the [Quranic Arabic Corpus](https://corpus.quran.com) and the hints with Tanzil's own transliteration; its notes say where to get both files. With them, all 77,430 words of the 6,236 ayahs are identical in both copies of the text, and all but 152 hints agree; those were read one by one and are slips or habits of the other transliteration. `check_recordings.py` has so far only been run on the recordings in this repository.

## CarPlay entitlement and testing

Background audio is not CarPlay approval. For the car, the checked-in `com.apple.developer.carplay-audio` Boolean declares the capability; it does not grant it. [Request CarPlay Audio](https://developer.apple.com/contact/carplay) if needed. After Apple approval, choose your own bundle ID instead of `org.example.AyahLoop`, enable CarPlay Audio on that App ID, generate a matching profile and select your team and profile with manual signing. [Apple's signing steps](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development). Use the [audio templates](https://developer.apple.com/documentation/carplay/audio) only. On Xcode 27, run on the signed USB-connected iPhone and use Device Hub > Device > CarPlay Simulator. [Testing guide](https://developer.apple.com/documentation/carplay/testing-your-app-in-carplay-simulator). Verify the locked-iPhone launch, steering-wheel controls, pauses during calls, unplug and queue end while parked; these require manual validation.

Suggested entitlement description (not submitted):

> Ayah Loop plays offline Quran recitations. Drivers can resume a surah or choose a recording, then use system Now Playing and vehicle media controls. A practice version plays each ayah twice with a matching interval of silence. Standard listening plays it once. No verse text, quizzes, speech recording, or phone interaction are needed in CarPlay.
