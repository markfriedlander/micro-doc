#!/bin/bash
# Codex image pass: fill image blocks for cards with image.status "missing" in a batch.
#   bash tools/run_codex_images.sh batch-0005
# Same safety settings as the other Codex runners. Edits ONLY image blocks + asset files.
set -euo pipefail
BATCH="${1:?usage: run_codex_images.sh <batch-id>}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
WT="$(dirname "$REPO")/MicroDoc-codex"
CODEX="${CODEX_BIN:-/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex}"
LOGDIR="$REPO/.codex-logs"; mkdir -p "$LOGDIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
git -C "$WT" checkout -q -B "codex/images-$BATCH" main
PROMPT="You are the MicroDoc picture editor. Read authoring/AUTHORING.md §3a (politeness) and §5 (images) completely. For EVERY card in content/assignments/$BATCH.json whose content/cards/<ID>.json has image.status \"missing\": find the real image (the actual artwork, building, place, person, cover or poster). Films, TV, books and albums with no free image: use the real poster/cover (owner's personal-use rule): iTunes Search API artwork (replace 100x100 with 1200x1200 in artworkUrl100) or English Wikipedia's fair-use File page. Download ONLY with python3 tools/fetch.py <url> content/assets/<ID>.<jpg|png> (it rate-limits politely; never use curl; never retry in a loop). Never upscale; if >2400px run sips -Z 2000. Fill every provenance field in the image block (status obtained, render original, description, creator, source_page, file_url, license, credit, accessed, modifications, restrictions, notes null) and run python3 tools/image_meta.py content/cards <ID> (always pass the ID). Do not change any other field of any card, and do not touch cards whose image is not missing. Work through the whole list in this session. Append a line per card to content/reports/$BATCH-images.jsonl. Run python3 tools/validate_cards.py content/cards --batch content/assignments/$BATCH.json at the end. Do NOT git commit, push or change branches."
echo "codex images $BATCH started $(date)"
"$CODEX" exec -C "$WT" -s workspace-write -c 'sandbox_workspace_write.network_access=true' \
  -c approval_policy="never" -c features.computer_use=false -c features.browser_use=false -c features.browser_use_external=false \
  -c features.in_app_browser=false -c features.apps=false \
  --json -o "$LOGDIR/images-$BATCH-$STAMP-last.txt" "$PROMPT" < /dev/null > "$LOGDIR/images-$BATCH-$STAMP.jsonl" 2>&1
echo "codex images $BATCH finished $(date) exit $?"
