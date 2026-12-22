# Ayah Loop

Ayah Loop is an offline iPhone and CarPlay audio design prototype for listening to Quran recitation and making room to recall it. This is a limited sample, not a production-ready app. It includes only Al-Fatihah, Al-Ikhlas, Al-Falaq and An-Nas, with one reciter. The iPhone can display Arabic ayahs; CarPlay remains audio-only.

In Practice, each ayah plays twice with an equally long silent interval between recitations. Listen plays each ayah once. Playback continues to the end of the selected surah, then stops; it never wraps or starts automatically on launch or connection.

In the car, the root list offers Play or Resume to open standard Now Playing, or Practice or Listen to choose a surah and start it. The optional Ayahs queue, replay and skip controls use system audio templates. The iPhone can select a surah before a drive, but the car flow needs no phone interaction. Both scenes share one player and bookmark. Pause preserves the in-memory position; a cold launch restores the selected surah, ayah and mode at the beginning of that ayah, paused. A call can resume only if the system permits it and the user has not changed playback; unplugging pauses.

## Reading on iPhone

After play, the current ayah appears with approximate word highlighting synchronized to the audio. Pausing freezes the highlight; the quiet recall interval and trailing silence have no highlighted word. Tap a word to start there on the first pass and continue in context, not as isolated speech. Each word carries a Latin pronunciation hint below it: macrons mark long vowels, doubled consonants show shadda, and hints follow the reciter's actual pronunciation, such as assimilated sun letters. Final written endings are shown even where the reciter drops them when pausing at a verse end. The Tajwid guide explains the rules marked in that ayah and can toggle their colors. Text, timings, font and audio are bundled for offline use.

## Try the design

From the repository root:

```sh
python3 -m http.server 8127 --bind 127.0.0.1 --directory Preview
```

Open <http://127.0.0.1:8127/>. The offline browser walkthrough opens paused on the player for design purposes; the actual CarPlay interface starts in a list. The walkthrough is illustrative, and Apple controls the final CarPlay layout.

Open [AyahLoop.xcodeproj](AyahLoop.xcodeproj) in Xcode and run the AyahLoop scheme on an iPhone simulator. The app bundles the same audio as the walkthrough. The checked-in project can optionally be regenerated with `xcodegen generate`; regeneration overwrites project signing edits.

## Audio and rights

Recitations are by Mishary Rashid Alafasy, from [Al Quran Cloud](https://alquran.cloud/cdn), edition `ar.alafasy`, source numbers 1-7 and 6222-6236. Its [terms](https://alquran.cloud/terms-and-conditions) permit personal and educational download and embedding; copyright remains with the reciter. Verify recitation and distribution rights before public release.

Arabic: [Tanzil Project](https://tanzil.net/), [Uthmani 1.0.2](https://github.com/cpfair/quran-tajweed/files/7281388/quran-uthmani.txt) ([terms](https://tanzil.net/docs/Text_License)). Readings.json preserves the original notice and verbatim words of the recorded ayahs; introductory basmalas not in the recordings of 112:1, 113:1 and 114:1 aren't shown. Al-Fatihah 1:1 is the basmala.

Collin Fair's [quran-align](https://github.com/cpfair/quran-align/releases/tag/release-2016-11-24) (Alafasy_128kbps) and [quran-tajweed](https://github.com/cpfair/quran-tajweed/tree/496f71cd191da00fa2a37ded79dbbddb033bb0ad) data are [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Excerpts for the four surahs pair timestamps with per-word UTF-16 rule ranges. Joined rules can span words. Word boundaries are approximate; markings illustrate selected rules, not a substitute for a teacher. The Latin transliteration is prepared for this app, cross-checked against [quran.com](https://quran.com) word-by-word transliteration. [Amiri Quran](https://github.com/aliftype/amiri) is bundled under the [SIL Open Font License](AyahLoop/AmiriQuran-OFL.txt).

## CarPlay entitlement and testing

Background audio is not CarPlay approval. For the car, the checked-in `com.apple.developer.carplay-audio` Boolean declares the capability; it does not grant it. [Request CarPlay Audio](https://developer.apple.com/contact/carplay) if needed. After Apple approval, choose your own bundle ID instead of `org.example.AyahLoop`, enable CarPlay Audio on that App ID, generate a matching profile and select your team and profile with manual signing. [Apple's signing steps](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development). Use the [audio templates](https://developer.apple.com/documentation/carplay/audio) only. On Xcode 27, run on the signed USB-connected iPhone and use Device Hub > Device > CarPlay Simulator. [Testing guide](https://developer.apple.com/documentation/carplay/testing-your-app-in-carplay-simulator). Verify the locked-iPhone launch, steering-wheel controls, pauses during calls, unplug and queue end while parked; these require manual validation.

Suggested entitlement description (not submitted):

> Ayah Loop plays offline Quran recitations. Drivers can resume a surah or choose a recording, then use system Now Playing and vehicle media controls. A practice version plays each ayah twice with a matching interval of silence. Standard listening plays it once. No verse text, quizzes, speech recording, or phone interaction are needed in CarPlay.
