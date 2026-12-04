# Redline design

One warm desk, one white page, one red margin line. Dark and light mode are both first class. The look serves one job: read the ask, draw, and send ("Legal pad").

## Principles

- **Taps, Pencil and voice. Nothing else.** The app never shows a keyboard. Pairing is a QR scan or a link. Words come from speech, and the agent cleans them up from context.
- **Red is thin.** Red is a line, an outline or ink: the margin line, step outlines, timeline dots, the waveform. Only two things are filled red: Send and the selected step number.
- **Paper on a desk.** The image to review sits on a white page. The app around it is a warm desk (`bg`). The page stays white in dark mode, because the ink must look the same as in the annotated PNG.
- **The ask is one tap behind the title.** The title stays on screen while you draw. The note opens in a popover when you tap the title.
- **Margin numbers, not badges.** Step numbers live in the margin rail, never on the page. A number appears only after its mark settles.
- **Quiet chrome.** Chrome floats on the desk as 34 pt circles with a 1 pt border and no shadow.

## Color tokens

Defined in `ios/Redline/Theme.swift` as adaptive `Color`s. Use only these.

| Token | Use |
|---|---|
| `bg` | The desk: every screen background |
| `surface` | Cards, chrome circles, voice capsule, step card, sheets |
| `surfaceRaised` | Same value, for floating layers |
| `surfaceSunken` | Pressed state, skeleton fill |
| `separator` | Hairlines, card borders |
| `track` | Timeline track |
| `text` | Primary text, replay button |
| `textSecondary` | Meta, labels, idle tool icons |
| `textTertiary` | Same as secondary |
| `accent` | Margin line, outlines, red text, dots, waveform |
| `accentInk` | Small red text on `bg` or `surface` (cluster badges, step labels over 2 characters, inbox scribbles): `C42B24` light, `F0675D` dark, at least 4.7:1 on both |
| `accentFill` | Send, selected step number (white text; `EC4A3F` fails contrast) |
| `onAccent` | Text on `accentFill` |
| `voiceOutline` | Dashed outline of voice steps (`8A8478` light, `7A7569` dark: 3:1 on `bg`) |
| `voiceInk` | Number of voice steps and their small labels (`6A665C` light: 4.76:1 on `bg`) |
| `success` | Status |
| `warning` | Status |
| `danger` | Errors, delete |
| `paper` | The page, always white |
| `shadow` | Shadow color |

A status always shows a dot and a word, never color alone. A done review shows "Sent" with its dot next to the title in portrait, and in the meta line in landscape. The Pencil ink is `accent` light in both modes.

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
| `stepNumber` | Permanent Marker | fixed |
| `stepLabel` | Permanent Marker | `.headline` |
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
- Chrome buttons (Back, tools, Send, Fit, replay controls, the mic and rail numbers) share one press style: they dim to 60% and scale to 0.96 in 120 ms. Reduce Motion keeps the dim and drops the scale. Inbox cards scale to 0.98.
- Content fades in, it never moves in: the page fades over its skeleton in 200 ms, and a thumbnail fades only when it was not in the memory cache. Ink, scroll and zoom are never animated by the app. Inbox cards fade and scale in when the list changes.
- The voice notch on a rail number pops in with one `.snappy` scale of 250 ms and a 250 ms ring. Zoom uses UIScrollView physics. Double-tap toggles between fit and 2x around the tap point. A document fits to width. With Reduce Motion on, every zoom jumps without animation.
- Haptics: `.selection` when you open a review, select a step, or scrub the timeline playhead across a step or snap to one, `.success` when Send works, `.error` when it fails, and a light impact on undo and redo. The generators are prepared when a review opens.
- Respect Reduce Motion. Swap motion for a cross-fade.

## Components

- **Margin:** a 2 pt `accent` line and a 1 pt line at 35% opacity. They start below the top safe area, so they never cross the status bar (x 44 and 48 landscape, 28 and 32 portrait, 16 single on iPhone). The step numbers sit on it as 30 pt circles. The canvas clips at the rail: its frame starts 4 pt right of the rail circles (x 64 landscape, 46 portrait, plus the leading safe area), so a zoomed page never covers the margin. It also clips below the top chrome (6 pt above the page's fit top) and above the timeline band (66 pt plus the bottom safe area), so the title, tools and timeline always sit on the desk.
- **Document mode:** a review with `kind: "document"`, or an image taller than 1.6 times its width, reads like a PDF. It fits to width, never zooms out below width, starts at the top and scrolls down. A page taller than 8000 px renders as tiles, so memory and the GPU texture limit hold. On iPad the hand in the tool row lets the Pencil scroll the page. While you scroll, a "2 / 5" capsule in `meta` shows below the top chrome and fades out 1.5 s after the scroll stops. The inbox card shows the top of the first sheet and adds "5 pages" to the meta.
- **Toast:** a 44 pt `floating` capsule with the message and an optional action. The action is a 44 pt target in `text`, weight 600. VoiceOver hears a delete toast as "Deleted step N. Undo available."
- **Page canvas:** one VoiceOver element, "Page, drawing canvas", with the hint "Draw with Apple Pencil to mark the page". The rail and chrome stay separate elements.
- **Orientation hint:** a toast, once per review and at most 3 times per kind, on iPad: "Documents read best in portrait" for a document in landscape, and "Pages read best in landscape" for an image in portrait. It goes away after 3 s. The app never forces a rotation.
- **Margin rail:** one circle per step. Mark steps have a solid `accent` outline. Voice steps have a dashed `voiceOutline`. The selected step is filled `accentFill`. Unselected numbers take the kind colour: `accent` for mark steps, `voiceInk` for voice steps. Small labels (cluster badges and labels over 2 characters) use `accentInk` or `voiceInk`, so they pass 4.5:1. `RailLayout.plan` places them: each at its mark, voice steps between marks, never closer than 38 pt. Numbers follow the page under zoom and scroll, and only numbers on screen render. Numbers that would overlap at the 38 pt pitch collapse into one cluster badge such as "12–17" in Marker. A tap on the badge zooms in until its numbers spread out; at the zoom limit, each tap selects the next step in the cluster.
- **Step card:** a compact margin note. It opens on a tap of a rail number or a timeline dot. It hugs its content: 220 pt wide at least, 330 pt at most (the free width on iPhone), and as tall as its words. The header shows "Step N" on the left and the start time in `textTertiary` on the right. The words follow. They scroll when the card would pass 40% of the screen height, and the header and footer stay fixed. A step with no words and no summary shows no words block. A 44 pt action row closes the card, 4 pt under the words and with no hairline: two 44 pt icon buttons in `textSecondary` at the bottom right, a mic for the voice action and then a trash for delete, so the trash is not the first thing under the words. A review that is done shows neither. VoiceOver hears the mic as "Add spoken words to this step" when the step has no words and "Say this step again" when it has words, and the trash as "Delete step". While it records, the mic becomes `stop.fill` in `accent` ("Stop recording", or "Stop and keep the new words" for the step being re-said). While another step is re-said, the mic dims to 40% and does nothing. This holds for any recording: when the reviewer opens a card while voice notes record, its voice action shows stop and stops the recording. It opens with "Step N" centred on the rail number, and flips above the number near the bottom. The zoom leaves room for the card on the left, so the selected mark shows beside it. While the card is open the page scrolls past its left edge by the card's width, so even a mark at the left edge shows whole beside the card, and the page scrolls back inside its bounds when the card closes. It closes on an outside tap, the same number, a stroke or recording.
- **Title cluster:** a Back circle, the title and "project, agent". Tap opens the full request in a popover.
- **Tools:** the pen (`applepencil.tip` in `accent`; a second tap shows the system palette), highlighter, eraser, undo (redo in its long-press menu) and Send with the loop glyph. Portrait keeps the pen, undo and Send. In a document review on iPad, a hand (`hand.draw`) sits left of the pen, in portrait and landscape. One tap on it starts scroll mode: the Pencil pans the page and draws nothing, the hand shows as selected and the pen as unselected. One tap on the hand again, or on the pen, highlighter or eraser, returns to drawing. That tap only switches mode and does not open the palette. A long press on the pen (0.5 s) also switches between draw and scroll mode, with a selection haptic, and the tap that ends it does nothing else. VoiceOver offers the switch as a custom action on the pen. Fingers scroll in both modes. A new review always starts in draw mode. Image reviews have no hand and no long press. The ink canvases are viewport-sized and follow the scroll view's zoom with their own `zoomScale`, so strokes stay vector-sharp at any zoom.
- **Timeline:** a thin scrubber: replay button, a 2 pt track with progress, one dot per step and the time (on iPad in both orientations, on iPhone only in landscape). The Fit capsule and the "Show timeline" strip keep a 44 pt hit area. Past 30 steps the dots become 1.5 pt ticks. The whole 44 pt track takes the touch: a tap selects the nearest step, and a drag moves the playhead and snaps to the nearest step on release. During replay the camera follows each mark step with a 350 ms ease, no tighter than 2.5× fit; voice steps keep the framing, and a pause stays put. When replay ends, the camera returns to fit with the same 350 ms ease. With Reduce Motion it returns without animation. The finger wins over the camera: it never moves while you pan, pinch or the page still glides, and after a pan, pinch, double-tap or Fit it stays where you put it until the next Play or step jump. A cancelled drag ends like a released one. With VoiceOver, the track adjusts one step per swipe. While you draw or record it fades and drops 12 pt, and it returns 1.2 s after the last stroke. During replay an xmark at its right end closes replay, returns to fit and restores live drawing; its slot is always reserved, so the track does not move when replay starts.
- **Voice capsule:** idle, a 44 pt mic circle at the right edge. While recording, one 44 pt `surface` pill at the bottom centre: the voice glyph (three bars), the live words on one line truncated from the head, and a stop glyph. The glyph is a live level meter. While you talk, the bars follow the input level, from 40% to full height, and the middle bar stays tallest. The live bars are 10, 14 and 11 units tall, not the 5, 14 and 9 of the resting glyph, so the first bar moves as much as the others. In silence the bars shrink to three dots at reduced opacity, and they grow back when you talk again. With Reduce Motion on, nothing moves: the full glyph and the three dots cross-fade.
- **Gallery:** the inbox is a grid under a "Redline" wordmark, with "Red" in `accent`. Words: a request is a **review**, and its image is the **page**. Beside the wordmark, on its baseline, "N to review" in `scribble` and `accent` sits on a short hand-drawn wavy underline 3 pt under the baseline ("all clear" in `textSecondary` when nothing waits). A filter on a row shows a chip with its name and an ×, and a tap clears it. The filter is a 44 pt icon button (`line.3.horizontal.decrease`) that shows only when there is more than one project or agent. Each "To review" card is one `surface` frame with a hairline border and the card radius: the page on top, then the title and meta. It has a 3 × 28 pt `accent` tick on the left edge, and a "new" scribble until first opened or a "draft" scribble while a draft exists. The scribble is `accentInk` on a small `surface` backing with the thumb radius, so it passes 4.5:1 on any page. A draft card draws the saved ink over its page. Titles clamp to 2 lines. Thumbnails come from the item's `thumbUrl` at card width × screen scale (the full `imageUrl` when it is missing), go through a 256 MB `URLCache`, and decode at card size into an `NSCache` with a 48 MB cost limit. The inbox polls every 5 s with `If-None-Match`; a 304 changes nothing. One failed poll shows no error, a second one does. The filter opens a custom `floating` panel: "Project" and "Agent" labels in `textTertiary`, 44 pt rows with the pending count and a thin `accent` checkmark. The panel scrolls when it would pass the screen. Reviewed pages are a quiet 55% thumbnail grid under a "Reviewed" rule. It shows the latest 12, with "Show all N" below.
- **Send:** one POST per tap; Send stays disabled while it runs and after it succeeds. If it fails, the draft is saved and the alert says so. If the review was deleted on the server, the alert says that and offers "Back to inbox". An open review stays open when it leaves the server.
- **Drafts:** leaving a pending review (back, background, or opening another) saves the drawing, the spoken words and the stroke ids to `drafts/<id>/` in Application Support. Opening the review restores them. Send, delete, and a review that leaves the server clear the draft. A draft with no strokes and no words is deleted.
- **Primary button:** an `accentFill` capsule with an `onAccent` label. Secondary is `surface` with a border.
- **Settings cards:** a status line with a text action on the right, a hairline, then a detail line with an SF Symbol.
- **Onboarding:** Welcome, Connect (one setup card with the installer and two Copy buttons), Permissions, then Try it: the sample review with one hint card at the top and a Skip link.
- **Pencil double-tap:** records voice by default. Any start of recording (double-tap, mic, or a card's voice action) closes the tool palette, so the voice pill shows. Settings offers "Use system setting". Redline keeps the double-tap with the palette open and turns off the palette's own double-tap, so one tap does one thing. With "Use system setting", the palette handles the tap alone.
- **Skeleton:** `surfaceSunken` blocks with a gentle opacity pulse. Never a centred spinner.

## Icon

The source is `design/icon/icon.ts`, which generates the SVGs. A script renders every size, including the iOS dark and tinted variants. The icon is a graphite squircle with one tapered red stroke that ends in a small loop.
