# Ayah Loop

Ayah Loop is an iPhone and CarPlay audio design prototype for listening to Quran recitation and making room to recall it. It covers all 114 surahs with one reciter, and is not yet a production-ready app. The text of the whole Quran is in the app. So are the recordings of Al-Fatihah, Al-Ikhlas, Al-Falaq and An-Nas; every other surah is downloaded once and then plays offline. The iPhone can display Arabic ayahs; CarPlay remains audio-only.

In Practice, you hear an ayah, recite it from memory, and hear it again. Your turn begins after a moment to gather yourself and lasts a third longer than the recitation; it can also last just as long, or wait for a tap. An ayah can be practiced for one, two, three or endless rounds. Listen plays each ayah once. Playback continues to the end of the selected surah, then stops; it never wraps or starts automatically on launch or connection.

In the car, the root list offers Play or Resume to open standard Now Playing, or Practice or Listen to choose a surah and start it. The optional Ayahs queue, replay and skip controls use system audio templates. The car lists only the surahs that are on the phone, in groups when they are more than the car allows in one list, so every row plays without a connection. A surah that is not there yet has to be downloaded on the iPhone before the drive; after that the car flow needs no phone interaction. Both scenes share one player and bookmark. Pause preserves the in-memory position; a cold launch restores the selected surah, ayah and mode at the beginning of that ayah, paused. A call can resume only if the system permits it and the user has not changed playback; unplugging pauses.

## Finding and downloading surahs

The Surahs list finds a surah by name, in Latin or Arabic letters, or by number, and goes straight to an ayah with "2:255" or "baqarah 255". The grid button beside the player jumps to any ayah of the current surah.

The arrow beside a surah downloads it. A surah plays only when all of its ayahs are on the phone: an incomplete one shows an error and never plays shortened. All 114 take about 1.7 GB; Al-Baqarah is the largest at about 117 MB. Download all fetches the rest one after the other. Downloads run while the app is open, keep the screen on, and carry on from the last finished ayah when they were stopped. Recordings are kept out of backups, and swiping a surah removes them.

## Reading on iPhone

Ayah Loop opens on a page set like a mushaf: full lines, the surah's name in a panel of strapwork, a rosette with its number after every ayah, and the following surahs below. Tap an ayah to choose it, and once more to open it for reading, which needs no recording. After play, the chosen ayah lifts off the page and opens in the middle, with its neighbours above and below in lighter ink. Words that are still to come wait in the color of sand and fill with ink as they are recited, and a gold line runs under them, approximately in time with the audio. On your turn the words give way to lines that fill in blue, and the ayahs that follow are hidden. Hold to peek: your turn stands still meanwhile, and a gold dot marks the word when you hear it again. Tap when you are done. When he recites again, the words come back one by one. At the end the page shows the whole surah, and the next button leads on to the following one. Pull up or down for the next or previous ayah, or to look ahead in a long one. Pausing freezes the ink. Tap a word to start there on the first pass and continue in context, not as isolated speech. The book button returns to the page.

The Aa button sets the text size, the time for your turn and the rounds, hides or shows the lines for your turn, the pronunciation hints and the tajwid colors, and explains the rules marked in the chosen ayah. The page follows the system's text size, dark appearance and Reduce Motion, and VoiceOver reads the ayahs on the page and the words of the open ayah.

Each word carries a Latin pronunciation hint below it: macrons mark long vowels, doubled consonants show shadda, and hints follow the reciter's actual pronunciation, such as assimilated sun letters. Final written endings are shown even where the reciter drops them when pausing at a verse end. A hyphen sets off the article, a joined particle before a hamzah, and letters that would otherwise be read as one, as in "akhadhat-hum". Text, timings and fonts are bundled for offline use.

Some parts are missing because their source has nothing usable, and the app then leaves them out: 105 of the 77,430 words, in 48 ayahs, have no timing and are not highlighted (in 10:1 and 13:1 no word has one), and 3 words have no Latin hint because they carry a special sign (11:41, 12:11 and 41:44). Pause marks are not part of this edition of the text and are not shown. As in printed mushafs, a small alif between two joined letters is drawn standing on a stroke; the stroke is added when the word is drawn, and the text itself is unchanged.

## Try the design

From the repository root:

```sh
python3 -m http.server 8127 --bind 127.0.0.1
```

Open <http://127.0.0.1:8127/Preview/>. It is the iPhone design in the browser: the same layout, ornament and motion, drawn on one canvas from the app's own readings. All 114 surahs can be read; the four with recordings in this repository play. Space plays and pauses, the arrow keys go from ayah to ayah, S opens the surahs and Escape returns to the page. `Tools/build_preview.py` makes the letter shapes in `Preview/data`; run it again after the readings change.

<http://127.0.0.1:8127/Preview/CarPlay/> is a walkthrough of the car screens for design purposes. It opens paused on the player; the actual CarPlay interface starts in a list. It shows four surahs, and Apple controls the final CarPlay layout.

Open [AyahLoop.xcodeproj](AyahLoop.xcodeproj) in Xcode and run the AyahLoop scheme on an iPhone simulator. The checked-in project can optionally be regenerated with `xcodegen generate`; regeneration overwrites project signing edits.

## Audio and rights

Recitations are by Mishary Rashid Alafasy, from [Al Quran Cloud](https://alquran.cloud/cdn), edition `ar.alafasy` at 128 kbps, source numbers 1-6236. Only 1-7 and 6222-6236 are in this repository; the app downloads the others from the same source. Its [terms](https://alquran.cloud/terms-and-conditions) permit streaming, embedding and downloading for personal and educational use and ask apps to keep the files they fetched; copyright remains with the reciter. Verify recitation and distribution rights before public release, and do not add further recordings to this public repository before then.

Arabic: [Tanzil Project](https://tanzil.net/), [Uthmani 1.0.2](https://github.com/cpfair/quran-tajweed/files/7281388/quran-uthmani.txt) ([terms](https://tanzil.net/docs/Text_License)). `Tools/Sources/quran-uthmani.txt` is a verbatim copy with its notice, and each file in `AyahLoop/Readings` repeats the notice. The text puts the basmala before the first ayah of 112 surahs; it is not in those recordings, so it stands above the first ayah without being recited. Al-Fatihah 1:1 is the basmala, and At-Tawbah has none.

Collin Fair's [quran-align](https://github.com/cpfair/quran-align/releases/tag/release-2016-11-24) (Alafasy_128kbps) and [quran-tajweed](https://github.com/cpfair/quran-tajweed/tree/496f71cd191da00fa2a37ded79dbbddb033bb0ad) data are [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The readings pair timestamps with per-word UTF-16 rule ranges. Joined rules can span words. Word boundaries are approximate; markings illustrate selected rules, not a substitute for a teacher. The Latin transliteration is prepared for this app: `Tools/latin.py` reads it off the letters and signs of the Tanzil text. [Amiri Quran](https://github.com/aliftype/amiri) is bundled under the [SIL Open Font License](AyahLoop/AmiriQuran-OFL.txt).

The titles over the surahs are set in a cut of [Reem Kufi](https://github.com/aliftype/reem-kufi) ([license](AyahLoop/ReemKufi-OFL.txt)), Latin titles and hints in cuts of [Source Serif 4](https://github.com/adobe-fonts/source-serif) ([license](AyahLoop/SourceSerif-OFL.txt)), all under the SIL Open Font License and renamed as it asks of changed versions. The browser version also draws letters of [Inter](https://github.com/rsms/inter), under the same license. The strapwork, rosettes, covers and icon are drawn by the code from geometry; no artwork was copied.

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

> Ayah Loop plays offline Quran recitations. Drivers can resume a surah or choose a recording, then use system Now Playing and vehicle media controls. A practice version plays each ayah twice with an interval of silence in between. Standard listening plays it once. No verse text, quizzes, speech recording, or phone interaction are needed in CarPlay.
