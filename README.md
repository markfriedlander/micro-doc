# MicroDoc

*One thing worth knowing. Then it stops.*

MicroDoc is an offline iPhone reader of illustrated cards, one subject to a card, for becoming better read in idle moments rather than scrolling. This repository holds the app, the whole card pipeline (validator, pack builder, image fetcher, drawing linter), the authoring rulebook and the library itself. You can build it yourself in Xcode for iOS 18 or later.

**Website:** https://markfriedlander.github.io/micro-doc/

## What it is

One card, one subject: a film, an album, a painting, a discovery, a moment in history, an idea, a practice. Each card opens on a cover you can read in a moment; most have a story behind it, one idea to a page, with an original house-style line drawing and often a photograph. One switch sets the whole library to Drawings (how it starts) or Photographs. There are no streaks, points, feed, accounts or analytics, and no network is needed to read. A read card is marked *seen*, never *learned*, and anything can be marked unread again. It runs on iPhone, iPad and Mac, with a reader for Apple Watch (watchOS 26 or later), and it can read to you aloud. iCloud is optional, and off in a copy you build yourself, as it needs a container of your own.

MicroDoc was built by its owner for himself, and the library shows his taste: more than 900 cards, all here. We keep copies only of photographs that are in the public domain or freely licensed; album covers, posters and the like are links. Two things in our own copy are left out: photographs we know to be free only in some countries, and the passages quoted from sources while checking the cards (every source is still named and linked).

## Build it

```bash
git clone https://github.com/markfriedlander/micro-doc.git
cd micro-doc
python3 tools/build_library.py          # packs content/ into app/MicroDoc/Library
open app/MicroDoc.xcodeproj
```

In Xcode, set your own team under Signing & Capabilities, change the bundle identifier to one of yours, and run on an iPhone (iOS 18+). The library is a folder inside the app; with its photographs it takes several hundred megabytes. The drawings are SVG, drawn live by the app; `build_library.py` first checks that the app can draw each one, so it needs the Swift toolchain that comes with Xcode.

## Layout

| Path | What it is |
|---|---|
| `app/` | The SwiftUI app. Code is organised in numbered "LEGO" blocks; the master index is in `MicroDocApp.swift`. `Guide.md` is the in-app guide and the source of truth for how the app behaves. |
| `content/` | The library: `cards/<ID>.json`, `assets/` (photographs and drawings), `CREDITS.md` (every photograph with its maker, licence and source), and a small sample `canon.txt` of subjects for `tools/pick_subjects.py`. |
| `authoring/` | `AUTHORING.md`, the vendor-neutral rulebook every card writer and checker follows (Claude or Codex), and `COMMISSION_A_PACK.md`, the runbook for turning "write 50 cards on space" into a pack. |
| `tools/` | Validator, pack and library builders, the polite downloader, image metadata, drawing linter and checker, subject picker, and the scripts that run OpenAI Codex as a writer, picture editor or fact-checker. |
| `AGENTS.md` | Entry point for OpenAI Codex and other non-Claude agents. |
| `docs/` | The project website (GitHub Pages). |

## Packs

A `.microdoc` file is a stored (uncompressed) ZIP holding `manifest.json` (schema `microdoc-pack-1`, version, and the sha256 and size of every file), `cards.json` and `assets/`. The app's importer validates paths, sizes and checksums, shows what the pack would add or revise, and commits atomically. The library that ships inside the app is itself a pack, installed through the same importer.

```bash
python3 tools/validate_cards.py content/cards --no-quotes   # this copy leaves out the words quoted from sources
python3 tools/build_pack.py --title "My Pack" --all --version 1 --out packs/published
```

In the app, **My Canon → Commission a pack** asks for a pack on any topic. You can copy a self-contained prompt into any capable AI and bring back what it makes, or let the app ask Claude for you with your own Anthropic key. The app looks up the quoted words on the pages the cards name, and a second AI can check the pack.

## How the studio makes cards

Writers work to `authoring/AUTHORING.md`: at least two sources that are not Wikipedia, quotes recorded word for word (in our own copy), the real image with full provenance (never upscaled), and an original drawing. Cards are then fact-checked by an agent from the *other* company, against sources it opens itself: Claude's cards are checked by OpenAI's Codex, and Codex's by Claude. Downloads go through `tools/fetch.py`, which takes turns per host across agents, waits between requests and backs off when asked.

## Contact

Questions and bugs: open an issue here, or write to appsbymarkf@gmail.com. The [support page](https://markfriedlander.github.io/micro-doc/support.html) has more.

## License

The code, the card text and the drawings are MIT; see [LICENSE](LICENSE). The photographs are not ours: each is in the public domain or under the Creative Commons or other free licence named on its card and in `content/CREDITS.md`, and stays under it.
