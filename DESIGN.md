# Redline design

Calm and premium. Graphite surfaces, one red accent, real typography. Dark and light mode are both first class. The look serves one job: read the ask, draw, and send.

## Principles

- **Taps, Pencil and voice. Nothing else.** The app never shows a keyboard. Pairing is a QR scan or a link. Words come from speech, and the agent cleans them up from context.

- **One red.** The accent marks the primary action (Send) and the Pencil ink. Nothing else is red. A red element on screen means "this is where you act".
- **Paper on graphite.** The image to review sits on white paper. The app around it is graphite. The paper stays white in dark mode, because the ink must look the same as it does in the annotated PNG.
- **The ask stays visible.** The title and note of a review never scroll away while you draw.
- **Quiet chrome.** Use system controls and SF Symbols. Use no badges, no tiles and no decoration that carries no state.

## Color tokens

Defined in `ios/Redline/Theme.swift` as adaptive `Color`s. Use only these.

| Token | Light | Dark | Use |
|---|---|---|---|
| `bg` | `#F5F5F6` | `#111214` | Screen background |
| `surface` | `#FFFFFF` | `#1A1B1E` | Rows, cards, fields |
| `surfaceRaised` | `#FFFFFF` | `#232428` | Floating layers: voice pill, caption, toast, Fit chip, review detail |
| `surfaceSunken` | `#ECECEE` | `#0B0C0D` | Canvas backdrop around the paper, timeline lanes |
| `separator` | `#E2E2E5` | `#2A2B2F` | Hairlines |
| `text` | `#16171A` | `#EDEDEF` | Primary text |
| `textSecondary` | `#565861` | `#A3A5AC` | Notes, labels |
| `textTertiary` | `#6B6D75` | `#878991` | Timestamps, hints (still 4.5:1 on `surface`) |
| `accent` | `#E0352B` | `#F2513F` | Primary action, ink, focus |
| `onAccent` | `#FFFFFF` | `#FFFFFF` | Text on accent |
| `success` | `#2F7D55` | `#6DB48F` | "Sent" status dot |
| `warning` | `#A76A12` | `#D6A24E` | "Waiting" status dot |
| `danger` | `#C0352B` | `#E8695C` | Errors, delete |
| `paper` | `#FFFFFF` | `#FFFFFF` | The review page, always white |
| `inkTint` | `#F6D3D0` | `#4A2421` | Ink blocks on the timeline |
| `voiceTint` | `#DFE0E4` | `#2E3035` | Voice blocks on the timeline |

A status always shows a dot and a word, never color alone.

## Type

- **Display:** New York (`.serif` design), semibold. Use it for screen titles, review titles and empty-state headlines. It gives the "editor's desk" feel.
- **UI:** SF Pro (system), with Dynamic Type text styles only. Never fixed point sizes.
- **Mono:** SF Mono (`.monospaced`) for server URLs and commands.

| Role | Style |
|---|---|
| Screen title | `.largeTitle`, serif, semibold |
| Review title | `.title3`, serif, semibold |
| Row title | `.body`, semibold |
| Note | `.subheadline`, `textSecondary` |
| Meta | `.footnote`, `textTertiary`, `monospacedDigit` |
| Command | `.callout`, monospaced |

## Spacing and shape

- A 4 pt grid: 4, 8, 12, 16, 20, 24, 32, 48.
- Screen padding: 20 on iPhone and 24 on iPad.
- Radius: 10 for fields and thumbnails (`field`), 14 for cards (`card`), 6 for timeline blocks (`block`), and capsule for the primary button. Always `.continuous`. No literal radii.
- Hairlines are 0.5 pt (`Line.hairline`). Floating layers use `Elevation`: `surfaceRaised`, a hairline, and a shadow of black at 12% in light mode and 40% in dark mode, radius 16, y 6. Cards on `bg` get a hairline and no shadow.
- Icons: SF Symbols, outline, weight `.medium` (`Image.icon`). `.fill` only for transport glyphs and the on state of a toggle.
- The paper gets a soft shadow: black at 18% opacity in light mode and 50% in dark mode, radius 24, y 8.

## Motion and haptics

- Motion shows a state change only, in 150 to 250 ms, with `.snappy` or `.easeOut`. There are no idle animations, except the one-time draw-on of the empty-state stroke. The mic never pulses or blinks: the voice pill moves only with the real input level.
- Zoom uses UIScrollView physics. Double-tap toggles between fit and 2x around the tap point.
- Haptics: `.selection` when you open a review, `.success` when Send works, `.error` when it fails, and a light impact on undo and redo.
- Respect Reduce Motion. Swap motion for a cross-fade.

## Components

- **Primary button:** an accent capsule with an `onAccent` label. It has five styles: default, pressed (scale 0.97), disabled (40% opacity), loading (spinner in place of the label, same width) and focus (system focus ring).
- **Status label:** a 6 pt dot plus a word. "Waiting" uses `warning` and "Sent" uses `success`.
- **Review header:** the title (serif headline) and the note on one line sit in the nav bar. A chevron shows when there is more to read. Tap opens a popover with the full title, note, origin, branch and an "Open conversation" button. Nothing floats on the canvas. Done reviews show the status line instead of the note.
- **Item row:** a 72 by 54 thumbnail, the title (2 lines), the note (1 line), and a meta line with time, project, agent and branch. The status lives in the section header as a dot and a word. A pressed row shows a `surface` highlight.
- **Empty state:** the Redline stroke drawn once (trim animation), a serif headline, one sentence, and one next action.
- **Voice pill:** a 48 pt `surface` circle with a `mic` at the bottom of the canvas. While preparing it is a 112 by 48 capsule with eleven resting bars that pulse. While listening it opens into a capsule: an 11-bar waveform that ripples from the centre with the real input level (`LevelMeter`, smoothed with fast attack and slow decay), the live transcript, and a stop symbol. No red.
- **Timeline:** a `surface` region under the page with a hairline top border, like a video editor. The header row (48 pt) has a 32 pt `text` play circle, the selected step ("Step 2 · “words”"), "Say again" and "Delete" for the selected step, and the elapsed time in SF Pro with monospaced digits. With no step selected it reads "3 steps". Below it sit two lanes, "Ink" and "Voice", under a time ruler. Each mark step is one `inkTint` block from its first stroke to its last (at least 28 pt). Each spoken segment is one `voiceTint` block at its real time. Blocks show the step number, and voice blocks under 64 pt show only the number. Blocks use the `block` radius. The axis is the replay clock, so gaps over 2 s are compressed. A selected block gets a 1.5 pt `text` border and the others dim to 45%. The playhead is a 1.5 pt `accent` line with an 8 pt circle, shown only during replay. The ruler uses SF Pro with monospaced digits and hides a label near the playhead. Drag on empty lane space to scrub. Wider content scrolls sideways, and the playhead stays in view during play. The page shows a graphite step badge at the top right of each mark, only after the mark has settled: the Pencil is up and 1 s has passed since the last stroke. Done reviews show them at once.
- **Timeline motion:** while the Pencil draws or the mic listens, the timeline slides off the bottom (cross-fade with Reduce Motion). It comes back 1.2 s after the last stroke ends with the mic off, on a finger tap at the bottom edge, or when replay starts. The page area does not resize, so a stroke never moves under the Pencil. The Steps toolbar button minimises the timeline to a 44 pt bar (play, a mini track with step ticks, time). That choice persists per device class.
- **Pencil double-tap:** records voice by default, the same as the mic pill. Settings offers "Use system setting", which follows the iPadOS choice (eraser, last tool, or the tool palette). With the tool palette open, PencilKit owns the double-tap.
- **Tool palette:** hidden by default. The red pen draws from the first touch. The nav toggle shows the system palette, and closing it arms the red pen again.
- **Skeleton:** rows with a `surface` fill and a gentle opacity pulse. Never a centred spinner.

## Icon

The source is `design/icon/icon.ts`, which generates the SVGs. A script renders every size, including the iOS dark and tinted variants. The icon is a graphite squircle with one tapered red stroke that ends in a small loop.
