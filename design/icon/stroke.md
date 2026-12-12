# Icon stroke

The three `icon-*.svg` files share one filled outline of a single pen stroke on a 1024 × 1024 canvas. Use these values to redraw the stroke.

## Centerline

A Catmull-Rom spline (tension 0.5) through these control points, with 60 samples per segment. The first and last points repeat at the ends.

| x | y |
|---|---|
| 128 | 748 |
| 278 | 726 |
| 438 | 672 |
| 594 | 592 |
| 718 | 506 |
| 792 | 432 |
| 826 | 350 |
| 788 | 274 |
| 704 | 272 |
| 672 | 344 |
| 720 | 418 |
| 814 | 434 |
| 892 | 398 |

## Width

At position u from 0 (start) to 1 (end):

- ease = min(1, u / 0.09, (1 − u) / 0.12)
- body = 66 − 34u
- width = 3 + (body − 3) · sin(ease · π / 2)

Offset each sample by half the width along the normal on both sides, and close the outline.

## Fill

- Default: background gradient `#2E3034` to `#141518`, a white sheen at 8 % opacity, a blurred black shadow at 35 % opacity, and ink from `#E0352B` to `#FF5A43`.
- Dark: no background, the same ink gradient.
- Tinted: no background, white ink.
