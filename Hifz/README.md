# Hifz: Quran listening and memorization for iPhone and CarPlay

A SwiftUI app with a CarPlay audio scene. You browse surahs and reciters, listen with the ayah text following along, and memorize with repeats, recite-back pauses and spoken cues that work hands-free in the car. See `DESIGN.md` for the design direction and its Apple Design Award references.

> **Status:** this code was written without a Mac. Nothing here has been compiled or run yet, including the unit tests. Expect a few compile fixes on the first build.

## What's in the folder

| Path | What it is |
|---|---|
| `Packages/QuranCore` | Swift package with the logic that doesn't need UIKit: surah catalog, ayah timing lookup, repeat plans, review scheduling, storage, palette and the API client. 45 unit tests. |
| `App/` | The iPhone app: SwiftUI views, the playback engine (AVPlayer, speech cues, lock screen controls), and the CarPlay screens. |
| `backend/` | A Cloudflare Worker that holds the Quran Foundation secret and forwards content requests. |
| `project.yml` | XcodeGen spec that builds `Hifz.xcodeproj`. |

## First steps on your Mac

1. **Run the core tests.**
   ```sh
   cd Packages/QuranCore
   swift test
   ```
2. **Make the Xcode project.**
   ```sh
   brew install xcodegen
   xcodegen generate
   open Hifz.xcodeproj
   ```
   Set your team and bundle ID in `project.yml` (or in Xcode), then build for an iPhone simulator running iOS 17 or later.
3. **Set up the content proxy.** The Quran Foundation API needs an OAuth client secret, and that must never ship inside an app. Request API credentials from Quran Foundation, then:
   ```sh
   cd backend
   npm install -g wrangler
   wrangler login
   wrangler secret put QF_CLIENT_ID
   wrangler secret put QF_CLIENT_SECRET
   wrangler deploy
   ```
   If your credentials are older, set `QF_SCOPE = "content"` in `wrangler.toml`. Paste the worker's https address into the app under Settings → Content server.
4. **Try CarPlay.** In the simulator, open I/O → External Displays → CarPlay. On a real car or a device build you need the CarPlay Audio entitlement: request it at developer.apple.com/carplay, then add it to your App ID. The entitlement is already in `App/Hifz.entitlements`, so device builds fail to sign until Apple grants it. Remove that key to test on a device before then.

## Things to check before release

- **Reciter and translation IDs.** The defaults are reciter 7 (Mishari Rashid al-Afasy), translation 33 (Indonesian) and 20 (Saheeh International). Confirm them against `/resources/chapter_reciters` and `/resources/translations`.
- **Quran font.** Add a licensed Uthmani font to the app, list it under `UIAppFonts`, and set `Typography.quranFontName` in `App/Design/Theme.swift`. Until then, the system serif font shows the text.
- **Proxy access.** The worker forwards any GET under `/content/api/v4/` to anyone who knows its address. Add a shared key or rate limit before you publish the app.
- **Prelive host.** If you use prelive credentials, check the prelive API host in the Quran Foundation docs and adjust `backend/worker.js`.
- **Terms and credits.** Cached content is kept for at most 7 days, as the Quran Foundation terms ask. The Settings screen credits Quran Foundation and the selected reciter; check the wording against their attribution rules.
- **CarPlay review.** Apple's CarPlay guidelines say audio apps shouldn't show long text on the car screen. Hifz keeps ayah text on the phone only.

## How the pieces fit

- `ContentRepository` loads verses and chapter audio with per-ayah timestamps, through the proxy, and caches them on disk for a week.
- `RepeatPlanner` (in QuranCore) turns a passage and settings into a list of steps: cues, plays and pauses.
- `PlaybackEngine` runs those steps on one AVPlayer by seeking to each ayah's timestamps, speaks the cues, and updates Now Playing.
- `HifzStore` keeps progress in a JSON file that stays readable while the phone is locked, so a lesson can finish in the car.
- `CarPlayCoordinator` builds the Today, Surahs and Reciters tabs and opens Now Playing when something starts.
