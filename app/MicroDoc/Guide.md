# How Micro Doc works

Micro Doc is a private library of short cards that make you more well read. Each card is one idea, small enough to finish in a moment. Everything is on your phone and works offline.

## Reading
- **Swipe left** for the next card, **swipe right** for the previous one. That's your path through the library.
- The cards come **mixed**, so you rarely see two from the same category in a row. The order stays put between launches, and the app reopens on the card you were reading.
- After the last card there's an **end page**. The library is finite on purpose.
- A card counts as **read** once it has been on screen for about 8 seconds and you move on. "Read" means seen, not learned.

## On a card
- **Category** (top left, e.g. ART): tap it to see every card in that category.
- **Year** (e.g. 1942): tap it to see other cards from the same century.
- **Image**: tap it to see it full screen. Pinch to zoom, double-tap for 2×, swipe down or tap Done to close. The credit and licence are shown underneath.
- **Source** (bottom right): opens the card's best source inside the app. Use the Safari button there to open it fully.
- **Listen** or **Watch** (when present): opens the album, song or clip in Apple Music or YouTube.
- **MICRO DOC / 001** (bottom left): opens My Canon.
- **Press and hold the headline** to mark this card read or unread.
- If a card is a little long for your text size, the text below the headline **scrolls**, with soft fades at the edges. The headline and image stay put.

## BACK vs. swiping
- **Swiping** moves through your reading order.
- **‹ BACK** appears only after you jump to a card from a list (My Canon, a category, an era). It returns you to the card you were on before the jump, like "return from the detour". It can unwind several jumps.

## My Canon
- Cards read out of the total, subjects explored, and each category with a quiet progress bar. Tap a category to see its cards.
- **Recently read**: the last ten cards you read.
- **Library**: how many cards came from how many packs. Tap it to see each pack and its cards.
- **Pictures**: **Photographs** shows the real thing (artworks, covers, places, people). **Drawings** shows a house-style line drawing for every card that has one, and the photograph otherwise. It changes the whole library at once.
- **Add cards from a file…**: import a `.microdoc` pack (see Packs).
- **Commission a pack…**: have an AI agent write new cards for you (see Commissioning).
- **Start fresh**: marks every card unread. Your past reading is kept in history.

## Marking read and unread
- **One card**: press and hold it in any list, or press and hold its headline on the card.
- **A whole category, era or pack**: open its list and use **Mark all unread** or **Mark all read** at the bottom.
- **Everything**: My Canon → Start fresh.
- Marking a card unread never deletes anything; earlier read dates are kept.

## Packs
- New cards arrive as a **`.microdoc` file**, a sealed bundle of cards and images with a checksum on every file.
- **To add one:** AirDrop it to the phone, then in the Quick Look screen tap **Share → Micro Doc**. Or save it to Files and use My Canon → Add cards from a file….
- The app shows a **preview** (new cards, ones you already have, revised ones, conflicts) and changes nothing until you tap **Add to library**.
- **Re-adding a pack is harmless.** It just says it's already installed.
- **Damaged or unsafe files are refused** with a plain reason, and nothing changes.
- **Revised cards** (corrected or newly illustrated) arrive as updates to the cards you already have. Your reading history stays attached.
- Cards made by the studio also arrive with app updates, inside the built-in library.

## Commissioning a pack
1. My Canon → **Commission a pack…**
2. Type a topic ("space", "jazz", "the Renaissance") and choose 10, 25 or 50 cards.
3. Tap **Copy prompt**. That copies a complete set of instructions, including the voice, the rules, a list of what you already have so nothing is repeated, a reserved block of card numbers, and the exact file format with a script that builds it.
4. Paste it into an AI agent that can browse the web and create files (Claude, ChatGPT or Codex).
5. It returns a `.microdoc` file. Add it as described under Packs.

Commissioned cards skip the studio's independent cross-checks, so read them with that in mind. The studio can later bring them up to standard; they update in place.

## How the studio makes cards
- Cards are researched and written by AI agents, Claude and OpenAI's Codex, following one rulebook.
- Every studio card is **fact-checked by an agent from the other company**, against sources it actually opens, with exact quotes recorded.
- Images are the real thing where possible, with their creator, source and licence recorded. Drawings are original.
- Self-help and leadership cards carry an honest evidence label: well supported, mixed, contested, failed replication, philosophy rather than science, or anecdotal.

## Privacy
Nothing leaves your phone. No accounts, no tracking, no ads, no notifications. Your reading history is stored only on the device.
