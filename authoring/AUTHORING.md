# Authoring rulebook (vendor-neutral)
Version 0.1 · 2026-11-30. **Every card writer and fact-checker reads this, Claude or OpenAI alike.** Background is in `docs/CONTENT_STRATEGY.md`; the voice comes from the five reference cards in `content/cards/MD0001.json` … `MD0005.json`. Read all five before writing anything.

## 1. What a card is
A Micro Doc card is one complete, beautiful, accurate idea that fits on a single phone screen. Think of the best page of a great bathroom book, written by someone who has actually read the sources. It contains:

| Field | Rule |
|---|---|
| `headline` | Evocative and accurate, **≤ 36 characters**. It doesn't have to name the subject; the metadata does. ("Alone together", "Living with nature".) |
| `body` | **3–4 sentences, about 35–55 words ideal** (the owner reads at the XXXL text size; longer bodies shrink the image). Range (hard limits: 30–70 words, ≤ 420 characters).** Name the actual subject. Concrete specifics: names, dates, what to notice. Explain *why it deserves a place in a well-read person's mind*, not just what it is. `*Italics*` for titles only. |
| `closing` | One short line, **≤ 90 characters**: a thought, an invitation, something to notice or a question. Italicised by the app. Don't wrap it in asterisks. |
| `category` | Exactly one of: `Music, Film, Television, Literature, Art, Architecture, Design, Science, Technology, History, Philosophy, Religion, Places, Nature, Society, Living Well, Leadership` |
| `date.display` | What the header shows: "1942", "c. 380 BCE", "1440s", "1936–39". Omit it (null) if no date is meaningful (e.g. a country, a practice). |

**What a card is for (the owner's words, 2026-12-01):** cards should hold his attention by being *aesthetically pleasing, calming and memorable*. **A card that reads well and sticks beats a short one.** Never compress a card until it's less compelling or less memorable to save a line. The app scrolls gracefully when a card runs a little long, so length guidance is a target, not a cage.

**Voice:** vivid, compact, specific and thoughtful, never an encyclopedia summary or trivia. Keep fact and interpretation separate ("the figures *seem* emotionally distant"). No hype words (iconic, legendary, groundbreaking, masterpiece) unless the card earns them. No exclamation marks. No "In this card…". Original sentences, never paraphrased from a single source.

**Hard content rules:**
- **No invented facts, quotes, sources or links.** If you can't verify it, leave it out.
- **No spoilers for film or TV.** For classic literature, a `story` card may reveal the plot only with `"spoiler": true`.
- **Disputed science is labelled in the prose itself** ("later studies found…", "the evidence is mixed") **and** in `evidence_label`.
- **Self-help and leadership ideas** name the author and book. Present the idea fairly, then say how well it holds up.

## 2. Card kinds (`kind`)
`work` (album, film, painting, novel: context, distinctive quality, what to notice) · `idea` (one concept, so you could explain it to someone) · `discovery` (insight, how it was found, what changed) · `place` (what makes it singular, what to look for) · `person` (a life told through one decisive choice) · `moment` (an event and the hinge it turned on) · `practice` (a usable idea from a book, with an honest evidence label) · `story` (the plot of a classic; `spoiler: true`) · `myth` (what people get wrong, and what's true) · `origin` (how something everyday came to be)

`evidence_label` is **required for `practice` cards** and for any card centred on a psychological or health claim. Values: `well_supported, mixed, contested, failed_replication, philosophy_not_science, anecdotal`. Use null otherwise.

## 3. Sources and evidence (this is what makes a card trustworthy)
- **At least 2 sources per card, from at least 2 different publishers/sites,** and at least one primary or institutional. Primary sources include the museum, the archive, the author's own text, the original paper, the official site or the label. Institutional and secondary sources include Britannica, the Stanford Encyclopedia of Philosophy, university and museum pages, and major newspapers and magazines.
- Wikipedia may help you *find* sources. It may be listed, but it **never counts toward the two.**
- **Every factual claim in the body** maps to a source entry, with `supports` saying which claim and `quote` holding a **short exact passage copied verbatim from the fetched page (≤ 40 words)** that supports it. Copy and paste; never paraphrase into the quote field. A quote the checker can't find on the page fails the card. Record the page's real title, not a file name or garbled PDF text. Confirm the URL loads (no 404s).
- **Don't let the body outrun the sources.** A causal link, a ranking ("most influential") or an interpretation needs its own support, or it must be clearly framed as interpretation. The fact-checker will open the page and look for that passage.
- `url` must be HTTPS and must be the page you actually read, not a homepage or a search result. Record `accessed` as an ISO date.
- The first source is the one the reader sees as **Source**. Choose the best page for *a curious reader to go deeper*, not just the one that proves a fact.

## 3a. Be a polite visitor (never hammer a site)
- **Download every image and file with `python3 tools/fetch.py <url> <out>`**, never bare curl or wget. It takes turns per site across all agents on this Mac, waits a random 2–6 s between requests to the same site, and backs off properly on "too many requests" (HTTP 429/503).
- Reading pages: pause a few random seconds between requests to the same site. Don't fire many requests at one site in parallel. Stop after a rate limit rather than retrying in a tight loop, because tight retries reset the site's cooldown. `tools/fetch.py <url> -` prints a page politely.
- If a site keeps refusing, say so in your report and move on (or use an archive.org copy). Never try to evade a block.

## 4. Experience links (optional, verified only)
Types: `apple_music`, `youtube`, `web`. Only add one if you **confirmed the exact URL** points to the right album, track or clip:
- **Apple Music:** use the iTunes Lookup/Search API (`https://itunes.apple.com/search?term=…&entity=album`) and use the `collectionViewUrl` or `trackViewUrl` it returns. Prefer the original release over remasters or compilations when it's available.
- **YouTube:** confirm with `https://www.youtube.com/oembed?url=<video-url>&format=json` (returns the title). Prefer official channels.
- Never guess an ID. No other link types or schemes.

## 5. Images
Every card should have a purposeful image. The rules, in order:
1. **The real thing.** The actual painting, album cover, building or photograph of the place. Good sources:
   - Museum open-access collections (Art Institute of Chicago API, National Gallery of Art, the Met, Rijksmuseum)
   - Wikimedia Commons (record the licence and author shown on the file page)
   - iTunes Search API artwork for album covers (`artworkUrl100`, with `100x100` replaced by `1200x1200`)
   - Official press images
2. **For ideas, practices and discoveries:** a simple original **diagram** in the house style is welcome. See `content/cards/MD0002.json` and its `assets/MD0002.svg`. It should be monochrome, thin strokes, no colour and no text other than a small uppercase label, and use `currentColor` so the app can tint it for paper or dark mode. Set `image.status` to `"diagram"`.
   - **Films, TV, books, albums with no free image:** use the real poster or cover anyway (the owner's personal-use rule). Good sources are the iTunes Search API artwork, or the fair-use poster on English Wikipedia (`en.wikipedia.org` File pages; usually small, which is fine). A weak stand-in, like an unrelated photo of an actor, or nothing at all, is worse than the real poster at modest resolution.
3. **Never** use a generated or drawn picture *in place of* a real work, building or person.
4. If you can't find a suitable real image, set `image.status` to `"missing"` and explain in `image.notes`. The card can still ship and will use a text-only layout.

**Provenance fields (all required for obtained images):** `description, creator, source_page` (the page describing the image) `, file_url` (the exact file you downloaded) `, license, credit` (the attribution line to show) `, accessed` (YYYY-MM-DD) `, modifications` (e.g. "downscaled to 2000 px with sips; no crop") `, restrictions` (null if none; e.g. "attribution required if redistributed", "personal use only"). The computed fields `sha256, width, height, bytes` are filled by `python3 tools/image_meta.py content/cards <ID>`, so never type them by hand.

Save images as `content/assets/<CARD_ID>.<jpg|png|svg>`, using **the largest original the source offers**, ideally ≥ 1000 px on the long edge, and ≤ 2400 px (downscale with `sips -Z 2000`). **Never upscale.** A smaller honest original beats a blurry enlargement. If only a small file exists, use it and say so in `modifications`. Record the provenance fields in §6 and the SHA-256 (`shasum -a 256`). **Personal-use policy:** copyrighted images (album covers, photos) are acceptable for this private library. Record the rights honestly regardless.

## 5a. The drawing (every card, alongside its image)
The owner is trying a library-wide **Drawings** mode, so every card also gets an original house-style drawing, even when it has a real photograph. Save it as `content/assets/<ID>-drawing.svg` and add `"drawing": {"file": "<ID>-drawing.svg", "description": "<what it shows>"}` to the card.
- **The style** (study `content/assets/MD0002.svg`, `MD000014.svg`, `MD000022.svg`, `MD000024.svg`): monochrome line art, `stroke="currentColor"`, `fill="none"` (small solid accents may use `fill="currentColor"`), stroke-width about 1.5–2 on a ~200×150 viewBox, generous empty space, and at most one small uppercase label, `font-family="monospace"` (exactly that: other font lists render as sans-serif in our converter), about 7 pt, letter-spaced. Calm, precise, a little witty. No colour, gradients, photos, embedded images, scripts or external references.
- **The subject**: an *interpretation* that captures the card's idea, not a copy of the artwork. For *Nighthawks*: the diner's long window as a lit rectangle on a dark corner, three tiny figures. For an album: a motif from its sound or story. For a country: a defining shape or symbol. For a practice: the mechanism as a diagram.
- It must never pass as the real work. It's a drawing *about* it.

## 6. File format
One JSON file per card: `content/cards/<ID>.json` (UTF-8, 2-space indent). Use only the IDs assigned to your batch.

```json
{
  "id": "MD000006",
  "subject": { "title": "The Twilight Zone", "canon_ref": "canon.txt:4 The Twilight Zone (1959 TV series)" },
  "kind": "work",
  "category": "Television",
  "date": { "display": "1959", "kind": "premiered", "start": 1959, "end": null, "approximate": false, "era": "CE" },
  "headline": "…",
  "body": "…",
  "closing": "…",
  "spoiler": false,
  "evidence_label": null,
  "sources": [
    { "title": "…", "publisher": "…", "url": "https://…", "accessed": "2026-11-30",
      "supports": "Premiered on CBS in 1959", "quote": "exact short passage from the page" }
  ],
  "experience": [ { "type": "youtube", "url": "https://www.youtube.com/watch?v=…", "label": "Watch the opening" } ],
  "image": {
    "status": "obtained", "file": "MD000006.jpg", "render": "original",
    "description": "…", "creator": "…", "source_page": "https://…", "file_url": "https://…",
    "license": "…", "credit": "…", "accessed": "2026-11-30",
    "modifications": "downscaled to 2000 px with sips; no crop", "restrictions": null,
    "sha256": "(tools/image_meta.py)", "width": 0, "height": 0, "bytes": 0, "notes": null
  },
  "producer": { "vendor": "openai", "agent": "codex-cli", "model": "<model name as reported>" },
  "status": "drafted"
}
```
- `date.kind`: `released, premiered, published, painted, created, designed, built, founded, discovered, event, era, born, lived`
- `image.render`: `original` (shown as-is) or `template` (a diagram, tinted to the theme)
- `image.status`: `obtained | diagram | missing`
- `status`, as set by each role:
  - the writer sets `drafted`
  - the fact-checker sets `fact_checked` or `rejected`
  - the coordinator sets `approved`

## 6a. Durable progress (nothing is ever lost, whatever the order)
Do the work in **whatever order is most efficient**: card by card, stage by stage across the whole batch (all research, then all writing, then all images), or in parallel. The one rule: **the output of every step is written to disk the moment that step finishes**, so an interrupted agent, or a brand-new one in a new session, can see exactly where things stand and continue without redoing anything.

| Step | Saved immediately to |
|---|---|
| Research | `content/research/<ID>.md`: sources found, with exact quotes, URLs and access dates; image candidates; open questions. This is the expensive part, so never hold it only in memory. |
| Draft | `content/cards/<ID>.json` (`status: "drafted"`; image block may still be `missing`) |
| Image | `content/assets/<ID>.<ext>`, plus the card's `image` block updated |
| Fact-check | `content/reviews/<ID>.json` |
| Coordinator approval | card `status: "approved"` |

- **Progress ledger:** after every step, append one line to `content/reports/<batch-id>-progress.jsonl`:
  `{"id":"MD000006","step":"research|draft|image|validate|review","result":"done|failed|blocked","note":"…","agent":"…","time":"ISO-8601"}`
  Append only; never rewrite earlier lines.
- **On start or restart:** read the ledger and existing files, run the validator, and continue from where each card actually is. Don't redo a step whose output exists and is sound.
- The coordinator commits partial work regularly, so finished steps reach version control even if a run stops halfway.

## 7. Before you finish
Run `python3 tools/validate_cards.py content/cards` and fix **every** error. Then write a short batch report at `content/reports/<batch-id>-writer.md`. Be honest, and don't overstate. Include:
- the cards written
- anything you couldn't verify
- the images that are missing and why
- the time and tokens used if your tool reports them
- any problems you hit

Do not edit cards outside your batch, the reference cards, `docs/`, or `tools/`.

## 8. Fact-checking (a different agent from the writer)
The fact-checker sees only the card file and its sources, and never trusts the writer. For each card:
1. Open every source URL and confirm the `quote` really appears on it and really supports the claim.
2. Check every factual statement in the body, headline and closing. Flag anything unsupported, wrong, overstated or interpretation dressed up as fact.
3. Check the experience links and the image's identity.
4. Record the outcome in `content/reviews/<ID>.json` as `{id, reviewer:{vendor,agent,model}, independence:"cross_vendor"|"same_vendor", result:"pass"|"fix"|"reject", findings:[…], checked_sources:[…], date}`.

Small factual fixes may be made directly, with each change listed in findings. Rewrites go back to the writer.
