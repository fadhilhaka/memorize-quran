# Hifz: design note

Hifz is a Quran listening and memorization app for iPhone and CarPlay. The phone is where you read, choose and rate. The car is where you listen and recite, with nothing to read.

## References from the Apple Design Awards

| Reference | Award | What Hifz takes from it |
|---|---|---|
| **Tide Guide** | 2026 winner, Visuals and Graphics | A full-screen background that follows the real sky. Hifz paints each screen with the sky of the current prayer period (Fajr, Duha, Asr, Maghrib, Isha) and lets one chart carry the main idea: the Hifz map of 30 juz on the Today screen. |
| **Moonlitt** | 2026 winner, Interaction | Liquid Glass surfaces and a gentle three-page onboarding with a lunar feel. Hifz uses `glassEffect` on iOS 26 for cards, the mini player and the play button, and shows the Hijri date in the header. |
| **Guitar Wiz** | 2026 winner, Inclusivity | Spoken instructions so you never have to look. Every memorization step can be announced aloud ("Ayah 3, three times", "Your turn to recite"), in English or Indonesian. |
| **grug** | 2026 winner, Delight and Fun | Calm screens that hold one idea each. Today shows one lesson, then reviews, then the map, with no settings in the way. |
| **Speechify** | 2025 winner, Inclusivity | Text that follows the voice. The reader highlights and scrolls to the ayah being recited, and a "test myself" mode blurs the text until you tap. |

## Principles

1. **No reading in the car.** CarPlay shows only short lists (Today, Surahs, Reciters) and the standard Now Playing screen. Ayah text never appears there. Spoken cues and pauses do the teaching.
2. **Decide on the phone, act in the car.** You set the range, method and repeats on the phone. In the car, one tap on "Today" starts the lesson.
3. **Rate later, safely.** A review finished in the car is saved as pending. The phone asks how it went (Again, Hard, Good, Easy) the next time you open it.
4. **The sky reaches the car too.** The now-playing artwork is drawn by the app in the colors of the current prayer period, with the surah's Arabic name.
5. **Accessible by default.** Every palette pair passes 4.5:1 contrast (checked in a unit test). Reduce Transparency swaps glass for solid fills, Increase Contrast swaps sky text for plain black or white, and all controls have VoiceOver labels.

## Memorization model

- **Methods:** ayah by ayah (each ayah repeated, then the passage joined), chain (1, 2, 1–2, 3, 1–3 …), and whole passage for review.
- **Recite-back pause:** an optional silence after each pass, as long as the ayah or 1.5 times as long, so you can say it back.
- **Daily routine:** a new lesson (sabaq), recent reviews (sabqi, under a week old) and older reviews (manzil, capped per day). Reviews are spaced with an SM-2 style schedule.
- **Order:** from An-Nas backward (the usual start with Juz 'Amma) or from Al-Fatihah forward.

The sources for the award references are Apple Newsroom's 2025 and 2026 Apple Design Award announcements.
