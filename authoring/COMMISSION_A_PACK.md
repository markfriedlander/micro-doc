# Commission a pack (runbook for any single agent)
Goal: the owner says *"write 50 cards on space"* to **any one** capable agent (Claude Code, OpenAI Codex, or another). That agent turns it into a validated `.microdoc` pack he can open on his iPhone. Everything needed is in this repo; nothing depends on chat history.

Read first: `authoring/AUTHORING.md` (the rulebook) and `docs/CONTENT_STRATEGY.md` (what "well read" means here).

## 1. Plan the subjects
- List existing cards and subjects so nothing is duplicated:
  `python3 -c "import json,glob;[print(json.load(open(f))['id'],json.load(open(f))['subject']['title']) for f in sorted(glob.glob('content/cards/*.json'))]"`
- Choose subjects with a unique **angle** each. A big subject can get several cards with different angles; never write near-duplicates. Mix card kinds (work, idea, discovery, place, person, moment, practice, story, myth, origin).
- Subjects from the owner's canon get `canon_ref: "canon.txt:<line>"`. New subjects get `canon_ref: "commissioned:<topic>:<date>"`.

## 2. Allocate IDs and write the assignment
- The next free ID is one past the highest `MD000NNN` in `content/cards/` and `content/assignments/`. IDs are never reused.
- Write `content/assignments/batch-NNNN.json` in the same shape as `batch-0002.json`, with `id`, `subject`, `canon_ref`, `kind`, `category` and `angle` per card.

## 3. Research, write, find images (durable steps)
Follow AUTHORING §1–§6 and **§6a: save every step as it finishes**, logging to `content/reports/<batch>-progress.jsonl`. A run that stops is simply restarted and continues from the log.
- **Codex:** `bash tools/run_codex_batch.sh batch-NNNN`. This uses its own worktree with the sandbox on and computer use off, so a stopped run resumes when restarted.
- **Claude:** do the same steps directly or with subagents, each writing its own card files.
- After saving any image: `python3 tools/image_meta.py content/cards <ID>`

## 4. Validate
`python3 tools/validate_cards.py content/cards --batch content/assignments/batch-NNNN.json`. Fix every error. Treat warnings as editorial prompts.

## 5. Independent fact-check
A **different agent** from the writer checks every card (AUTHORING §8) and writes `content/reviews/<ID>.json`. Cross-vendor is preferred: Claude checks Codex's cards and vice versa. If only one vendor is available, use a fresh agent and record `"independence":"same_vendor"`.

## 6. Fix and approve
Apply the fixes. Small factual fixes are fine; anything the checker didn't verify needs a source you actually fetched. Set `status: "approved"` and add a `coordinator` block with the revision notes. Re-run the validator.

## 7. Build the pack
`python3 tools/build_pack.py --title "Space" --cards MD000100-MD000149`
This writes `packs/published/space-v1.microdoc`. A later revision of the same pack keeps the same `--title` and gets `--version 2`.

## 8. Deliver
AirDrop the `.microdoc` to the iPhone. iOS saves it to Files and shows Quick Look; tap **Share → Micro Doc**, which was verified working on 2026-11-30. Or save it to Files and use the same Share step. In the app, My Canon → **Add cards from a file…** also works. The app shows a preview (new, unchanged, revised, conflicting) and changes nothing until he taps **Add to library**. Reading history is never touched.

## 9. Record
Commit the cards, assets, research, reviews, reports and assignment. Then note in the batch report what was measured: time, tokens if reported, pass/fix/reject counts.
