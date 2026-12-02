#!/bin/bash
# Run an OpenAI Codex card-writing batch non-interactively, in its own git worktree,
# on the owner's ChatGPT plan (Codex CLI bundled inside ChatGPT.app; no install needed).
#
#   bash tools/run_codex_batch.sh batch-0003
#
# Lessons baked in (2026-11-30):
#  - stdin MUST be /dev/null, or `codex exec` can sit forever at
#    "Reading additional input from stdin..." without starting.
#  - Sandbox stays on (workspace-write) with network enabled for research/images;
#    never use --dangerously-bypass-approvals-and-sandbox.
#  - Codex can't commit from inside the sandbox (git metadata lives outside the
#    worktree), so the coordinator commits its files afterwards.
#  - Computer use, browser automation and app control are switched OFF per run
#    (they triggered a macOS 'control Codex Computer Use.app' prompt on 2026-11-30).
#    Plain web search + downloads are all a card writer needs. Global config untouched.
#  - Writers must follow authoring/AUTHORING.md §6a (durable progress), so a stopped
#    run can simply be started again with the same command and it resumes.
set -euo pipefail
BATCH="${1:?usage: run_codex_batch.sh <batch-id>}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
WT="$(dirname "$REPO")/MicroDoc-codex"
CODEX="${CODEX_BIN:-/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex}"
LOGDIR="${LOGDIR:-$REPO/.codex-logs}"; mkdir -p "$LOGDIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
[ -f "$REPO/content/assignments/$BATCH.json" ] || { echo "no assignment $BATCH" >&2; exit 1; }
if [ ! -d "$WT" ]; then git -C "$REPO" worktree add -q "$WT" -b "codex/$BATCH"; fi
git -C "$WT" diff --quiet || echo "note: worktree has uncommitted files (resuming)" >&2

PROMPT="You are a card writer for Micro Doc. IMPORTANT: work through the ENTIRE assignment list in this one session; do not stop after a few cards to report. Only stop early if you hit a hard usage limit or a blocking error, and say which. Read AGENTS.md, then authoring/AUTHORING.md completely (§5 image provenance, §6a durable progress), then the approved cards in content/cards for voice. Complete every card in content/assignments/$BATCH.json. Work in whatever order is most efficient but follow §6a exactly: save research to content/research/<ID>.md, each card and image as soon as done, and append to content/reports/$BATCH-progress.jsonl after every step. If restarted, read the ledger and existing files and continue without redoing finished steps. Cards must be compelling, calming and memorable (AUTHORING §1); don't compress for length. Also create a house-style drawing for every card IN THIS ASSIGNMENT per §5a (never for cards outside the assignment) (content/assets/<ID>-drawing.svg, monochrome currentColor line art, viewBox 0 0 200 150, one label with font-family=\"monospace\") and add the \"drawing\" block to the card; do NOT render or visually inspect drawings (it is expensive); the coordinator checks style with tools/lint_drawings.py and a contact sheet. Just run python3 tools/lint_drawings.py and fix any issue it reports for your IDs. After saving any image run python3 tools/image_meta.py content/cards <ID>. producer = {\"vendor\":\"openai\",\"agent\":\"codex-cli\",\"model\":\"<your exact model name>\"}, status \"drafted\". Download images ONLY with python3 tools/fetch.py <url> <out> (it rate-limits politely); pause between page requests to the same site and never hammer a site. Never invent facts, quotes, URLs or IDs; quotes must be copied exactly from pages you fetched. Practice cards need honest evidence labels; no film/TV spoilers. Run python3 tools/validate_cards.py content/cards --batch content/assignments/$BATCH.json and fix every error. Write content/reports/$BATCH-writer.md honestly. Do NOT git commit, push or change branches. Only modify files for the card IDs in this assignment (content/cards, content/assets, content/research) plus this batch's reports; never edit or add files for other cards. If network access is blocked, stop and say so in the report."

echo "codex $BATCH started $(date)  log: $LOGDIR/$BATCH-$STAMP.jsonl"
"$CODEX" exec -C "$WT" -s workspace-write -c 'sandbox_workspace_write.network_access=true' \
  -c features.computer_use=false -c features.browser_use=false -c features.browser_use_external=false \
  -c features.in_app_browser=false -c features.apps=false \
  --json -o "$LOGDIR/$BATCH-$STAMP-last.txt" "$PROMPT" < /dev/null > "$LOGDIR/$BATCH-$STAMP.jsonl" 2>&1
echo "codex $BATCH finished $(date) exit $?"
