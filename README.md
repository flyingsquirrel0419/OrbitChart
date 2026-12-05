# OrbitChart for iPhone

An independent, offline rhythm player prototype for local ADOFAI charts, not a port of the original game. It uses an original icon, renderer and synthesized demo track. No game binaries, original music, accounts, or Workshop files are included.

## Play

1. Run the app on an iPhone. Tap **Load included demo** then **Play chart** to try Orbit Pulse.
2. For your own map, use **Import ZIP** or **Import folder** and select a pack containing a .adofai chart plus the chart's audio. A unique main.adofai or level.adofai is preferred if the pack has multiple maps.
3. Tap as the marker reaches each tile. The result screen shows hit count and best combo. Use the calibration slider if your taps consistently register late or early.

Uses Apple audio playback time for judging, with a native touch surface. Supported chart subset: basic angleData and older pathData, BPM, offset, pitch, SetSpeed, Twirl and simple midspins. Ogg Vorbis is decoded into WAV; WAV, MP3, AAC/M4A and common Apple audio formats are delegated to the system. The app does not support Opus, Workshop login/download, compound midspin events, Hold, FreeRoam, arbitrary chart code, licensed game assets or matching original visual effects. ZIP limits: 120 MiB, 3,000 entries; selected chart limit: 4 MiB; compressed audio file limit: 64 MiB. Installed demo and imports stay local; the active import is staged in temporary app storage and can be reimported.

Chart timings and hit windows are prototype behavior. Comparisons with the official game and a creator-cleared real-world community map, Safari/Files provider behavior, and bluetooth/device audio latency have not been verified.

## Build and validation

- iOS 16+, SwiftUI, AVFoundation, UIKit, zlib. Open `OrbitChart.xcodeproj` and select the OrbitChart scheme.
- macOS with an official Xcode iOS SDK: `tools/build-ipa.sh` builds an unsigned test IPA. The unsigned output requires your own signing or a sideloader.
- `swift test` covers chart timing, folder/ZIP import, Ogg decoding, demo completion, checksum and unsafe paths. `python3 tools/generate-fixtures.py` regenerates the demo and fixtures with FFmpeg installed.
- The optional GitHub workflow builds on demand; no deployment or publishing is configured.
- Validated on Linux with Swift 6.2.4; UIKit/SwiftUI app source parsed but did not compile against Apple's SDK. No IPA or iPhone run has been verified.

Format reference: [ADOFAI Expansion](https://learn.modrift.org/libs/level-format). Audio decoding uses [stb_vorbis](https://github.com/nothings/stb/blob/6b5799bae8a1fe3792691ef4b72ae26434c3e799/stb_vorbis.c) (dual public-domain/MIT terms at the end of the vendored source). A Dance of Fire and Ice is the property of its respective owners; OrbitChart is unaffiliated.
