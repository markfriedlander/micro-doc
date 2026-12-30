#!/bin/bash
# Cross-vendor fact-check: OpenAI Codex reviews cards (typically written by Claude).
#   bash tools/run_codex_review.sh batch-0004
#   bash tools/run_codex_review.sh v2-samples v2     # cards staged in content/v2/ instead of content/cards
# Same safety settings as run_codex_batch.sh (stdin closed, sandbox+network, no computer use).
# Codex writes ONLY content/reviews/<ID>.json and a progress ledger; it never edits cards.
set -euo pipefail
BATCH="${1:?usage: run_codex_review.sh <batch-id>}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
WT="$(dirname "$REPO")/MicroDoc-codex"
CODEX="${CODEX_BIN:-/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex}"
LOGDIR="$REPO/.codex-logs"; mkdir -p "$LOGDIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
git -C "$WT" checkout -q -B "codex/review-$BATCH" main
CARDS=content/cards; ASSETS=content/assets; REVIEWS=content/reviews
if [ "${2:-}" = "v2" ]; then CARDS=content/v2/cards; ASSETS=content/v2/assets; REVIEWS=content/v2/reviews; fi
# Codex sees only what is committed on main: refuse to review a batch whose cards aren't there (2026-12-19).
MISSING=$(python3 -c "import json,os,sys;ids=[c['id'] for c in json.load(open('$WT/content/assignments/$BATCH.json'))['cards']];print(' '.join(i for i in ids if not os.path.exists('$WT/$CARDS/'+i+'.json')))")
if [ -n "$MISSING" ]; then echo "NOT RUN: these cards aren't committed on main where Codex looks ($CARDS): $MISSING"; exit 1; fi
EXTRA=" The cards are in $CARDS. Deep cards (\"format\": 2, AUTHORING §1): besides headline, body and closing, check every factual statement in turn, in EVERY story beat (story[].text, by its label), and in meaning; check every story picture (story[].picture: identity, licence and credit for images; safety and fit for drawings in $ASSETS); and check that links like [Name](MDxxxxxx) point to the right subject. FIRST run python3 tools/check_quotes.py $CARDS <the batch IDs>: it matches every quote against its page mechanically (ignoring case, curly quotes, dash styles and extractor spacing). Don't report spacing, capitalisation or punctuation differences it accepts; spend your effort on whether each quote really SUPPORTS the sentence it backs (entailment), including claims implied by questions, picture descriptions and related-link reasons. Give EVERY finding a \"severity\": \"factual\" (wrong or unsupported: the reader would learn something false), \"overreach\" (stronger, more certain or broader than the source; a lost hedge; interpretation stated as fact), or \"formatting\" (a quote or metadata detail with no effect on what the reader learns). Suggested fixes describe WHAT must change and why; the writer chooses the wording, so keep suggested_fixes short and factual rather than polished prose."
PROMPT="You are an independent fact-checker for MicroDoc (cross-vendor: the cards were written by Claude; trust nothing the writer claims). Read AGENTS.md and authoring/AUTHORING.md (especially §1, §3, §3a politeness, §5, §5a, §8).$EXTRA For EVERY card listed in content/assignments/$BATCH.json: (1) fetch each source URL politely (python3 tools/fetch.py <url> - prints a page; pause between requests to the same site; never hammer) and confirm the recorded quote appears verbatim and supports its claim; (2) check every factual statement in headline, body, closing and date.display — flag wrong, unsupported, overstated, or interpretation presented as fact; (3) check evidence_label honesty on practice cards and that experience links point to the right thing; (4) check the image: does source_page depict what the card claims, and do license/creator match the file page; (5) look at the drawing SVG ($ASSETS/<ID>-drawing.svg) for safety (currentColor only, no scripts/images/external refs) and whether it fits the card. Do NOT edit cards. Write $REVIEWS/<ID>.json as soon as each card is checked: {\"id\",\"reviewer\":{\"vendor\":\"openai\",\"agent\":\"codex-cli\",\"model\":\"<your exact model>\"},\"independence\":\"cross_vendor\",\"result\":\"pass\"|\"fix\"|\"reject\",\"findings\":[{\"claim\",\"verdict\":\"supported|unsupported|wrong|overstated\",\"note\",\"source_url\"}],\"checked_sources\":[{\"url\",\"loaded\":true,\"quote_found\":true,\"note\"}],\"image_check\":{\"identity_ok\",\"license_ok\",\"note\"},\"drawing_check\":{\"safe\",\"fits\",\"note\"},\"suggested_fixes\":[\"exact replacement wording\"],\"date\":\"<today>\"} and append to content/reports/$BATCH-review-progress.jsonl. This is a long task: do NOT stop or give a final answer until EVERY card in the batch has its review file (the quote check alone fetches many pages and takes minutes; wait for it). If restarted, skip cards whose review file exists. Never invent quotes or URLs. Do NOT git commit, push, or change branches. Only write under $REVIEWS and content/reports. If network access is blocked, stop and say so."
echo "codex review $BATCH started $(date)"
"$CODEX" exec -C "$WT" -s workspace-write -c 'sandbox_workspace_write.network_access=true' \
  -c approval_policy="never" -c model_reasoning_effort="medium" -c features.computer_use=false -c features.browser_use=false -c features.browser_use_external=false \
  -c features.in_app_browser=false -c features.apps=false \
  --json -o "$LOGDIR/review-$BATCH-$STAMP-last.txt" "$PROMPT" < /dev/null > "$LOGDIR/review-$BATCH-$STAMP.jsonl" 2>&1
echo "codex review $BATCH finished $(date) exit $?"
