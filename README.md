# Watch dial clock

A personal project: my own watch dial, rebuilt as a working clock for my Mac and iPhone.

It is made for one watch and one person. It is not a product, and it is not affiliated with
or endorsed by any watchmaker.

## What it is meant to do (in progress, not in this repo yet)

- Simulates the dial as real relief (applied numerals, faceted markers, windows, bezel) lit by
  a virtual studio softbox, rather than drawing it flat.
- Runs like the movement: small seconds beat eight times a second, the date hand points round
  the outer ring and jumps across the bottom of the dial from the 15th to the 16th, and the
  day, month and moon phase follow the calendar.

## Branding

The dial is drawn **without a maker's name or emblem**. The app can read an optional signature
from `personal/`, which is ignored by git, so nothing of that kind belongs in this repository.

## Earlier probes

`archive/probes/` holds the first experiments, kept for reference:

| File | Question | Honest verdict |
|---|---|---|
| `dial-probe.html` | Can one renderer driven by a JSON spec draw distinct dials? | Yes |
| `dial-calendar.html` | Can a usable spec be read from one photo of a complete calendar? | The structure, yes. The drawing was poor, and several details were wrong. |
| `dial-3d.html` | Do real materials beat flat vectors? | Promising, but washed out and hard to read. |

Known errors in the two calendar probes: the date ring is evenly spaced (the real one leaves a
gap at the bottom), the date hand is large and blue (the real one is thin steel with a red tip),
the blue small seconds hand is missing, and the moon does not move.

The first commit of this repository contained makers' names in those probes. They have been
removed from the current files but remain visible in the git history.

[`docs/design-notes.md`](docs/design-notes.md) records the original product brainstorm, which
has since been dropped in favour of this personal build.
