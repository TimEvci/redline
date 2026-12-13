# Redline design

The Waves workspace keeps the source page at full contrast on a near-black background. One coral line connects the active mark to its words.

## Principles

- Start with the page. A reviewer can draw or speak first. Let them change the words by tapping the phrase.
- Reserve the brightest coral for ink, the active target, recording and the final action.
- Keep the source colors intact. Decorative lines belong behind the controls.
- **The ask is one tap behind the title.** The title stays on screen while you draw. The note opens in a popover when you tap the title.
- Use the mark and its words as the controls. Keep the order of the feedback in the data.
- Give Pencil the page and fingers the controls. Keep the inspector beside the page in landscape and below it in portrait.

## Color tokens

Use the Waves palette in `ios/Redline/Theme.swift` for the review, practice and library. The adaptive theme below also supports settings and system sheets.

| Token | Use |
|---|---|
| `bg` | Sheet background |
| `surface` | Cards, controls and sheets |
| `surfaceRaised` | Same value, for floating layers |
| `surfaceSunken` | Pressed state, skeleton fill |
| `separator` | Hairlines, card borders |
| `text` | Primary text |
| `textSecondary` | Meta, labels, idle tool icons |
| `textTertiary` | Same as secondary |
| `accent` | Pencil ink and accents |
| `accentInk` | Small accent text |
| `accentFill` | Filled actions |
| `onAccent` | Text on `accentFill` |
| `success` | Status |
| `warning` | Status |
| `danger` | Errors, delete |
| `paper` | The page, always white |
| `shadow` | Shadow color |

Pair status colors with words or recognizable symbols. Ink keeps its light appearance when the surrounding controls change.

## Type

Bundled fonts (`ios/Redline/Fonts`), loaded as variable fonts through `PadFont` in `Theme.swift` and scaled with Dynamic Type. Use `.padFont(role)`, never `.font(.body)`. SF Mono stays for URLs, commands and branches.

| Role | Font | Scales with |
|---|---|---|
| `wordmark` | Fraunces | `.largeTitle` |
| `display` | Fraunces | `.title2` |
| `title` | Fraunces | `.headline` |
| `body` | Hanken Grotesk | `.body` |
| `button` | Hanken Grotesk | `.body` |
| `cardTitle` | Hanken Grotesk | `.subheadline` |
| `note` | Hanken Grotesk | `.subheadline` |
| `meta` | Hanken Grotesk | `.footnote` |
| `label` | Hanken Grotesk | `.footnote` |
| `scribble` | Permanent Marker | fixed |

## Spacing and shape

- A 4 pt grid: 4, 8, 12, 16, 20, 24, 32, 48.
- Screen padding: 20 on iPhone and 24 on iPad.
- Radius: 10 for fields (`field`), 14 for cards (`card`), 6 for thumbnails (`thumb`) and blocks, and capsule for the primary button. Always `.continuous`. No literal radii.
- Borders are 1 pt `separator` (`Line.border`). Floating cards use `Elevation`: `surface`, a border, and a `shadow` at 16% (45% dark), radius 15, y 12. Chrome circles have a border and no shadow.
- Icons: SF Symbols, outline, weight `.medium` (`Image.icon`). `.fill` only for transport glyphs and the on state of a toggle.
- The page has two shadows: contact (15% light, 40% dark, radius 1, y 1) and lift (16%, 45%, radius 22, y 18). A document has neither, because its sheets carry their own shadow in the capture.

## Motion and haptics

- Motion shows a state change only, in 150 to 250 ms, with `.snappy` or `.easeOut`. There are no idle animations, except the one-time draw-on of the empty-state stroke. Animated SF Symbols show state only: the waveform's variable colour runs while speech is heard, `.bounce` marks a grant or a success, `.pulse` runs while the scanner is open, and the Try it hints repeat a gentle bounce. Reduce Motion turns them all off.
- Give pressed controls immediate visual feedback. Keep Record and Stop in the same position.
- Content fades in, it never moves in: the page fades over its skeleton in 200 ms, and a thumbnail fades only when it was not in the memory cache. Ink, scroll and zoom are never animated by the app. Inbox cards fade and scale in when the list changes.
- The active connector follows zoom and scroll directly. Hide it while ink is moving or the target is outside the page.
- Use a selection haptic when a mark changes and a success or failure haptic after sending.
- Respect Reduce Motion. Swap motion for a cross-fade.

## Components

- **Document mode:** a review with `kind: "document"`, or an image taller than 1.6 times its width, reads like a PDF. It fits to width, never zooms out below width, starts at the top and scrolls down. A page taller than 8000 px renders as tiles, so memory and the GPU texture limit hold. On iPad the hand in the tool row lets the Pencil scroll the page. While you scroll, a "2 / 5" capsule in `meta` shows below the top chrome and fades out 1.5 s after the scroll stops. The inbox card shows the top of the first sheet and adds "5 pages" to the meta.
- Give removal a short Undo action. Keep the action clear of the recording controls.
- **Page canvas:** one VoiceOver element, "Page, drawing canvas", with the hint "Draw with Apple Pencil to mark the page". The rail and chrome stay separate elements.
- **Orientation hint:** a toast, once per review and at most 3 times per kind, on iPad: "Documents read best in portrait" for a document in landscape, and "Pages read best in landscape" for an image in portrait. It goes away after 3 s. The app never forces a rotation.
- Tap a mark to focus the matching words. Tap a named target to follow its connector back to the page. All feedback also reaches notes that have no ink.
- The two-target move uses distinct captured elements. Ambiguous matches keep the original words. A reviewer can swap the targets or edit the words before sending.
- **Title cluster:** a Back circle, the title and "project, agent". Tap opens the full request in a popover.
- Center drawing tools on larger iPads. Keep undo and redo within reach. The inspector toggle frees up space for close work. A second tap on the pen opens the system palette.
- Practice can show a reordered page. In a real review, compare Original and Marked. A revision requires a response from the agent.
- The waveform is transparent. Draw the connector above it and route through clear space. Stop keeps the take. Cancel keeps the ink and discards the take.
- Reviews, Drafts and Sent share a library. Search titles, projects and agents. Offer a local image and practice when the library is empty. A local image stays outside server drafts.
- Separate Preview from Send. Disable Send during delivery and protect the transition against a double tap.
- **Drafts:** leaving a pending review (back, background, or opening another) saves the drawing, the spoken words and the stroke ids to `drafts/<id>/` in Application Support. Opening the review restores them. Send, delete, and a review that leaves the server clear the draft. A draft with no strokes and no words is deleted.
- Use a tactile capsule with a small contrasting action glyph. Keep the texture subtle enough for the label to stay legible.
- **Settings cards:** a status line with a text action on the right, a hairline, then a detail line with an SF Symbol.
- **Onboarding:** three screens with one action each. Welcome shows the before and after. Try it teaches draw, Pencil double-tap to talk, and Pencil Pro squeeze to scroll, each with a tap fallback. Connect pairs T3 Code. Remember the finished tour separately from pairing, so a sign-out returns to Connect.
- Pencil double-tap starts or stops recording by default when speech is available. Respect the reviewer’s Pencil settings.
- **Skeleton:** `surfaceSunken` blocks with a gentle opacity pulse. Never a centred spinner.

## Icon

The light and dark app icons use the same wave motif as the welcome screen.
