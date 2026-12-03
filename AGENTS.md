# Instructions for OpenAI Codex (and any non-Claude agent)
You are working on **MicroDoc**: a private, offline iPhone reader of short, beautiful, accurate cards that make the owner more well read. It is the anti-infinite-scroll. Claude Code is the engineering lead and coordinator for this repo. You are a card writer, or occasionally a fact-checker.

1. Read `authoring/AUTHORING.md` completely. It is the rulebook, and it is the same one Claude follows.
2. Read the four deep cards that set the standard: `content/cards/MD000009.json`, `MD000018.json`, `MD000292.json` and `MD0004.json`. Every new card is a deep card (`"format": 2`, AUTHORING §1).
3. Open your assignment in `content/assignments/` (the owner will tell you which batch). Write **only** the card IDs listed there, one file each in `content/cards/`, plus images in `content/assets/`.
4. Run `python3 tools/validate_cards.py content/cards` until it reports no errors.
5. Write your report to `content/reports/<batch-id>-writer.md`.
6. Commit your work on a branch named `codex/<batch-id>`. Do **not** push to or merge into `main`, and do not touch files outside your batch.

You need **network access** for research and image downloads. If your sandbox blocks the network, tell the owner rather than writing from memory.

Never invent facts, quotes, sources, links or IDs. A card you couldn't verify is better left as a reported gap than written anyway.
