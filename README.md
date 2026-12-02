# Micro Doc

*One thing worth knowing. Then it stops.*

Micro Doc is an offline iPhone reader of short, accurate cards, one subject to a card, for becoming better read in idle moments rather than scrolling. This repository holds the app, the whole card pipeline (validator, pack builder, image fetcher, drawing linter), the authoring rulebook, a twelve-card sample library and the DEBUG-only antenna. It is not on the App Store, so you build it yourself in Xcode for iOS 18 or later.

**Website:** https://markfriedlander.github.io/micro-doc/

## What it is

One card, one subject: a film, an album, a painting, a discovery, a moment in history, an idea, a practice. Each card has a headline, a few sentences, a closing line, a real photograph and an original house-style line drawing. One switch sets the whole library to Photographs or Drawings. There are no streaks, points, notifications, feed, accounts or analytics, and no network is needed to read. A read card is marked *seen*, never *learned*, and anything can be marked unread again.

Micro Doc was built by its owner for himself. The full library stays private because many of its images are used under fair use; the sample library here uses only public-domain images and our own drawings.

## Build it

```bash
git clone https://github.com/markfriedlander/micro-doc.git
cd micro-doc
python3 tools/build_library.py          # packs content/ into app/MicroDoc/Library/seed.microdoc
open app/MicroDoc.xcodeproj
```

In Xcode, set your own team under Signing & Capabilities, change the bundle identifier to one of yours, and run on an iPhone (iOS 18+). The sample cards install on first launch. `build_library.py` rasterises the drawings with `tools/svg2png.swift`, so it needs the Swift toolchain that comes with Xcode.

## Layout

| Path | What it is |
|---|---|
| `app/` | The SwiftUI app. Code is organised in numbered "LEGO" blocks; the master index is in `MicroDocApp.swift`. `Guide.md` is the in-app guide and the source of truth for how the app behaves. |
| `content/` | The sample library: `cards/<ID>.json`, `assets/` (images and drawings), and a small `canon.txt` of subjects for `tools/pick_subjects.py`. |
| `authoring/` | `AUTHORING.md`, the vendor-neutral rulebook every card writer and checker follows (Claude or Codex), and `COMMISSION_A_PACK.md`, the runbook for turning "write 50 cards on space" into a pack. |
| `tools/` | Validator, pack and library builders, the polite downloader, image metadata, drawing linter and rasteriser, subject picker, the antenna client, and the scripts that run OpenAI Codex as a writer, picture editor or fact-checker. |
| `AGENTS.md` | Entry point for OpenAI Codex and other non-Claude agents. |
| `docs/` | The project website (GitHub Pages). |

## Packs

A `.microdoc` file is a stored (uncompressed) ZIP holding `manifest.json` (schema `microdoc-pack-1`, version, and the sha256 and size of every file), `cards.json` and `assets/`. The app's importer validates paths, sizes and checksums, shows what the pack would add or revise, and commits atomically. The library that ships inside the app is itself a pack, installed through the same importer.

```bash
python3 tools/validate_cards.py content/cards
python3 tools/build_pack.py --title "My Pack" --all --version 1 --out packs/published
```

In the app, **My Canon → Commission a pack** copies a self-contained prompt for any capable AI agent; it returns a pack you add with AirDrop and Share → Micro Doc.

## How the studio makes cards

Writers work to `authoring/AUTHORING.md`: at least two sources that are not Wikipedia, quotes recorded word for word, the real image with full provenance (never upscaled), and an original drawing. Every card is then fact-checked by an agent from the *other* company, against sources it opens itself: Claude's cards are checked by OpenAI's Codex, and Codex's by Claude. Downloads go through `tools/fetch.py`, which takes turns per host across agents, waits between requests and backs off when asked.

## The antenna

Debug builds run a small HTTP control surface on port 8768 so a script or an AI agent can drive the app and see what it shows: state, screenshots, navigation, imports, appearance and text size. It is token-protected (the token is generated per install and kept in the Keychain), and it is compiled out of release builds. The route list is in the header of `app/MicroDoc/Antenna/LocalAPIServer.swift`; `tools/antenna.py` is the client. Tell it your device with `MICRODOC_DEVICE=<UDID>` or a one-line `tools/.device` file (`xcrun devicectl list devices` shows the UDID).

## License

MIT. See [LICENSE](LICENSE). The sample images are public domain or CC0; each card records its source and license.
