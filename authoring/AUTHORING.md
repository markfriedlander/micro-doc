# Authoring rulebook (vendor-neutral)
Version 0.2 · 2026-12-03 (deep cards; was 0.1 · 2026-11-30). **Every card writer and fact-checker reads this, Claude or OpenAI alike.** Background is in `docs/CONTENT_STRATEGY.md`; the voice comes from the approved cards, and above all the four deep cards that set the new standard: `content/cards/MD000009.json` (the Great Wave), `MD000018.json` (Apollo 11), `MD000292.json` (Eagle) and `MD0004.json` (Plato's cave). Read all four before writing anything. The evidence behind the format is in `docs/research/MEMORY_BRIEF.md`.

## 1. What a subject is (deep cards, format 2)
Every new subject is a **deep card** (`"format": 2`). The reader **swipes up** for the next subject and **sideways** into its story. The **cover** must be complete on its own: a reader who only ever sees covers still gets the one thing worth knowing. The story is for when he's curious. Pages **reflow like an e-book** at larger text sizes, so write each beat as one page at the default size and never rely on where a line breaks. The model he pointed to is an Instagram carousel (Dig Into Culture), and the research says a first read sticks best when it does the following:
- opens with a question whose answer is the main point
- puts the gist first
- gives one idea per page
- tells a story where there is one
- uses concrete instances
- has pictures that explain
- cuts charming asides
- closes with a *why* or *how*

| Part | Field | Rule |
|---|---|---|
| Cover line | `headline` | The first beat: a plain, concrete statement or scene. **≤ 60 characters.** It may name the subject. |
| The turn | `turn` | Optional: the twist, the tension or the question the story answers. **≤ 70 characters.** The app gives it **a page of its own, right after the cover**: a beat before the story begins. So it must read well alone, and the cover must not depend on it. Its answer must be the main point, not a side detail. |
| Cover gist | `body` | **25–50 words.** The one thing worth knowing, complete on its own. Name the actual subject. `*Italics*` for titles only. |
| Story | `story` | **0–8 beats** in order, each `{"label", "text", "picture"?}`. |
| Meaning | `meaning` | Optional final page: what it adds up to, **≤ 45 words**. Interpretation is framed as interpretation. |
| Closing | `closing` | One line, **≤ 90 characters**, not wrapped in asterisks. It always gets **the last page to itself**, so it should be worth pausing on. For a subject with a story, prefer a *why* or *how* question to turn over. For a work, "Start with: …" is welcome when it's the most useful thing to say. |
| Links | `related` | Optional `[{"id", "why"}]`: other subjects it lights up, new or already in the library. The app treats every link as two-way, so naming an older subject is enough; never edit the older card. |
| Constellations | `constellations` | Optional `[{"id": "apollo-11", "name": "Apollo 11", "hub"?: true}]`: the named sets it belongs to (below). |
| Reader links | `links` | Optional `[{"kind": "read"|"watch"|"listen"|"see", "title", "url"}]`: what the **Sources** page offers, hand-picked. **1–3 "read" links at most**: the best page for a curious reader to go further, not the fact-checking record. Add a "watch" (trailer, clip) or "see" (an image we link to) when it's worth a tap. The app adds the first source, the Listen/Watch link from `experience` and a linked image's page automatically, so only add what they don't cover. |
| Category | `category` | Exactly one of: `Music, Film, Television, Literature, Art, Architecture, Design, Science, Technology, History, Philosophy, Religion, Places, Nature, Society, Living Well, Leadership` |
| Date | `date.display` | What the header shows: "1942", "c. 380 BCE", "1440s", "1936–39". Null if no date is meaningful (e.g. a country, a practice). |

**Beats**
- **One idea per beat.** If you can't give it a 1–3 word `label` ("The pigment", "Late impressions"), it's two ideas or none.
- **`text`: 30–70 words**, in one to three short paragraphs separated by a blank line (`\n\n`). Short sentences.
- **End on a small pull where it's natural** ("There was a problem. He could not find one in Japan."). Never a fake cliffhanger.
- **Name the source in the sentence when it adds trust:** "The British Museum says…", "Analysis at the Met found…". Every factual claim in every beat still maps to a `sources` entry with a verbatim quote (§3). In `supports`, name the beat label.
- **Coherence beats charm.** A lovely aside that isn't the point costs memory for the point. Cut it or make it the point.
- **One concrete instance per claim** on the same page. **One distinctive detail per subject that *is* the point.** Vary openings so subjects don't blur into one rhythm.
- **Scene-setting in the present tense is fine** ("Edo, now Tokyo, around 1831."). Tell events in order.

**How much depth. The subject decides, never a target, and shorter is the default** (owner, 2026-12-19). Ask how many distinct ideas this subject honestly holds, and give it one beat per idea: none for some, two for others, more where a concept needs room to be explained. There is no typical number. The library drifted to 6–7 beats for almost everything; the owner finds shorter cards read better, and varied length keeps every next subject a surprise. Works and places often need only a page or two beyond the cover, sometimes none; ideas, discoveries and practices may need more. Across a batch, lengths should genuinely differ. `meaning` is optional: leave it out when the story already lands.
- **Test every beat:** would the reader miss this page if it were gone? If not, cut it. Cutting a weak beat is as good an edit as adding a strong one.
- **A subject with nothing more to tell stays a cover** (0 beats). Don't pad toward a length.
- **If a subject seems to want more than 8 beats**, it's probably a constellation: split it into a hub and satellites (below).
- Arcs that often fit, as prompts, not quotas:
  - `work`: the making, how it was made, what to notice, how it was received, why it lasts
  - `moment` / `discovery`: the situation, the stakes, what happened, the hinge, what changed
  - `idea`: the question, the idea, one worked example, the strongest objection, why it endures
  - `person`: a life told through one decisive choice
  - `practice`: the claim, a worked example, the honest evidence, how to try it
  - `place`: what makes it singular, how it came to be, what to look for

**Constellations (weaving).**
- Some subjects anchor a **constellation**: a hub plus satellites, each a full subject of its own (Apollo 11 → Eagle, Armstrong, Tranquility Base…).
- Satellites stand alone, list each other in `related`, and may link in the text with `[Neil Armstrong](MD000293)`; the app makes it tappable.
- Link only subjects that exist or are assigned in the same batch.
- Every member carries `"constellations": [{"id", "name"}]`; the hub also has `"hub": true`. The id is a stable lowercase slug, and the name is short (≤ 40 characters). A later pack **joins** an existing constellation just by using the same id; the app merges membership across packs when the library loads, so earlier cards are never edited. Fellow members count as related automatically.
- The reading order deals members days apart, so each revives the others. On the closing page, "More like this" brings a few unread relatives (related or fellow members, either direction) up next, only when the reader taps it.

**Returning cards.** A subject the reader has finished may return as its drawing and title with "What do you remember?". Write so the drawing and the cover gist are what he'd hope to keep: they are the recall cue and the answer.

**What a card is for (the owner's words, 2026-12-01):** cards should hold his attention by being *aesthetically pleasing, calming and memorable*. **A card that reads well and sticks beats a short one.**

**Older cards** (no `format`, or `"format": 1`) are single screens with a ≤ 36-character headline and a 30–70-word body. They still validate and ship, and will gain stories over time. Don't write new ones.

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
Every card should have a purposeful image. **We keep only images we may freely use** (public domain, CC0, CC BY/BY-SA with credit, US-government works such as NASA). Anything else (album and book covers, film and TV posters, modern photographs, museum photos with unclear rights) is **linked, not kept**: set `image.status` to `"linked"`, `file` to null, and `link` to a stable page where the reader can see it (the album's Apple Music page, the museum's object page, the Wikimedia file page), with `description` and `credit`. The app shows the card's drawing and offers the image as **See** on the Sources page. (Owner ruling, 2026-12-07; it replaces the earlier personal-use rule.) The rules, in order:
1. **The real thing.** The actual painting, album cover, building or photograph of the place. Good sources:
   - Museum open-access collections (Art Institute of Chicago API, National Gallery of Art, the Met, Rijksmuseum)
   - Wikimedia Commons (record the licence and author shown on the file page)
   - iTunes Search API artwork for album covers (`artworkUrl100`, with `100x100` replaced by `1200x1200`)
   - Official press images
2. **For ideas, practices and discoveries:** a simple original **diagram** in the house style is welcome. See `content/cards/MD0002.json` and its `assets/MD0002.svg`. It should be monochrome, thin strokes, no colour and no text other than a small uppercase label, and use `currentColor` so the app can tint it for paper or dark mode. Set `image.status` to `"diagram"`.
   - **Films, TV, books, albums:** their posters and covers are copyrighted, so **link** to them (status `"linked"`): the Apple Music album page, the publisher's or studio's page, or the English Wikipedia file page. Never download them.
3. **Never** use a generated or drawn picture *in place of* a real work, building or person.
4. If you can't find a suitable real image, set `image.status` to `"missing"` and explain in `image.notes`. The card can still ship and will use a text-only layout.

**Provenance fields (all required for obtained images):** `description, creator, source_page` (the page describing the image) `, file_url` (the exact file you downloaded) `, license, credit` (the attribution line to show) `, accessed` (YYYY-MM-DD) `, modifications` (e.g. "downscaled to 2000 px with sips; no crop") `, restrictions` (null if none; e.g. "attribution required if redistributed", "personal use only"). The computed fields `sha256, width, height, bytes` are filled by `python3 tools/image_meta.py content/cards <ID>`, so never type them by hand.

Save images as `content/assets/<CARD_ID>.<jpg|png|svg>`, using **the largest original the source offers**, ideally ≥ 1000 px on the long edge, and ≤ 2400 px (downscale with `sips -Z 2000`). **Never upscale.** A smaller honest original beats a blurry enlargement. If only a small file exists, use it and say so in `modifications`. Record the provenance fields in §6 and the SHA-256 (`shasum -a 256`). **Personal-use policy:** copyrighted images (album covers, photos) are acceptable for this private library. Record the rights honestly regardless.

**Story pictures (deep cards).** A beat may carry one picture when seeing it carries that beat's idea (a second impression of a print, a landing-site map, a diagram of the cave), at most two or three per subject:
- `"picture": {"kind": "drawing", "file": "<ID>-b<N>.svg", "description": "…"}`: a new house-style drawing (§5a), or
- `"picture": {"kind": "image", "file": "<ID>-b<N>.jpg", "description", "creator", "source_page", "file_url", "license", "credit", "accessed", "modifications", "restrictions", "sha256", "width", "height", "bytes"}`: a real image with the same provenance as the cover. `tools/image_meta.py` only fills the cover's block, so compute these fields yourself.

## 5a. The drawing (every card, alongside its image)
The owner is trying a library-wide **Drawings** mode, so every card also gets an original house-style drawing, even when it has a real photograph. Save it as `content/assets/<ID>-drawing.svg` and add `"drawing": {"file": "<ID>-drawing.svg", "description": "<what it shows>"}` to the card.
- **The style** (study `content/assets/MD0002.svg`, `MD000014.svg`, `MD000022.svg`, `MD000024.svg`): monochrome line art, `stroke="currentColor"`, `fill="none"` (small solid accents may use `fill="currentColor"`), main lines 1.5 wide and finer detail 1, generous empty space, and one small uppercase caption (below). Calm, precise, a little witty. No colour, gradients, photos, embedded images, scripts or external references.
- **The size, the same for every drawing** (owner, 2027-01-01): always `viewBox="0 0 200 150"`. The drawing itself sits in the middle of x 15–185 and y 15–120, usually about 150 wide or 90 tall, so that one drawing isn't tiny beside the next. Nothing but the caption goes below y 125.
- **The caption**, always on the same line: `<text x="100" y="142" text-anchor="middle" font-family="monospace" font-size="7.5" letter-spacing="2" fill="currentColor" stroke="none">`. The app sets every caption there itself, unless the drawing is in the way.
- **The phone draws the SVG itself**, and knows only path, line, polyline, polygon, circle, ellipse, rect, text and g. No clips, masks or definitions; white can't cover anything, so stop a line where it goes behind a shape. `tools/build_library.py` refuses a drawing the phone can't draw.
- **The subject**: an *interpretation* that captures the card's idea, not a copy of the artwork. For *Nighthawks*: the diner's long window as a lit rectangle on a dark corner, three tiny figures. For an album: a motif from its sound or story. For a country: a defining shape or symbol. For a practice: the mechanism as a diagram.
- It must never pass as the real work. It's a drawing *about* it.
- **Pictures must explain, not decorate.** Draw the subject's central idea (the structure, the moment, the gesture, the mechanism), not a generic emblem.

## 6. File format
One JSON file per card: `content/cards/<ID>.json` (UTF-8, 2-space indent). Use only the IDs assigned to your batch.

```json
{
  "id": "MD000006",
  "subject": { "title": "The Twilight Zone", "canon_ref": "canon.txt:4 The Twilight Zone (1959 TV series)" },
  "kind": "work",
  "category": "Television",
  "date": { "display": "1959", "kind": "premiered", "start": 1959, "end": null, "approximate": false, "era": "CE" },
  "format": 2,
  "headline": "…",
  "turn": "…",
  "body": "…",
  "story": [ { "label": "…", "text": "…\n\n…" }, { "label": "…", "text": "…", "picture": { "kind": "drawing", "file": "MD000006-b2.svg", "description": "…" } } ],
  "meaning": "…",
  "closing": "…",
  "related": [ { "id": "MD000007", "why": "…" } ],
  "constellations": [ { "id": "apollo-11", "name": "Apollo 11" } ],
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
2. Check every factual statement in the headline, turn, body, **every story beat** (by its label), meaning and closing, and every story picture. Flag anything unsupported, wrong, overstated or interpretation dressed up as fact.
3. Check the experience links and the image's identity.
4. Record the outcome in `content/reviews/<ID>.json` as `{id, reviewer:{vendor,agent,model}, independence:"cross_vendor"|"same_vendor", result:"pass"|"fix"|"reject", findings:[…], checked_sources:[…], date}`.

Small factual fixes may be made directly, with each change listed in findings. Rewrites go back to the writer.
