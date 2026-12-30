# Watch dial clock

A personal project: my own watch dial, rebuilt as a working clock for my Mac and iPhone.

It is made for one watch and one person. It is not a product, and it is not affiliated with
or endorsed by any watchmaker.

[<img src="docs/demo.jpg" width="320" alt="The watch on a Mac desktop, tilting as it is dragged">](docs/demo.mp4?raw=true)

[Download the demo](docs/demo.mp4?raw=true) (42 seconds, with sound, 10 MB).

## The Mac clock

- The dial is modelled as real relief (applied numerals, faceted markers, windows, bezel) and lit
  by simulating a studio softbox, in Metal. Nothing is a photo, and no highlight is painted on.
- The small seconds beat eight times a second, as a 28,800 vph movement does.
- The date hand points round the outer ring and jumps across the foot of the dial from the 15th to
  the 16th. Day, month and moon phase follow the calendar.
- It sits on the desktop, above the wallpaper and below your windows. Drag it anywhere;
  right-click for size, style, Open at Login and Quit.
- By default it lies on the desktop as a whole watch: lugs, crown and an alligator strap that runs
  off the top and bottom of the screen. Right-click > Style has the watch alone, or a tile as wide,
  and as round at the corners, as Apple's own desktop widgets.
- It wears a different strap every day: black, brown or navy alligator, tan, navy or taupe calfskin, or a
  steel bracelet of polished and brushed links. Each has its own grain, stitching and shine, and all seven come
  round every week. Right-click > Strap picks one for the day, or for good with the daily change switched off.
- A strap is changed in front of you: the old one unclips and slides off the screen, the next slides in and
  clicks on.
- The crown works. Drag it, or scroll over it, and the hands, date, day, month and moon run through time, with
  a tick for every step; let go and they run back to now. Right-click > Pull the Crown shows it by itself.
- Right-click > Turn It Over turns the watch on its face, as a solid thing with thickness, lugs and edges, to
  show the movement through the glass back: striped bridges, blued screws, rubies, a balance that swings four
  times a second in step with the seconds hand, and a gold rotor that hangs from its axis, swings when
  the watch leans or is dragged about, and winds the wheels it drives. The same item turns it back.
- Right-click also plays the *quantième à date sautante* as a short film. The watch lifts off the
  desktop to the middle of a blacked-out screen, a light runs round the bezel and across the dial,
  and the camera closes in as the hand goes up to 31, quickly through 1 to 10, slower
  and slower to 15, then the leap to 16 in a tenth of a second, and back to today. Click or press
  Escape to skip. With Reduce Motion on, the watch stays where it is. The menu also opens a
  guide that shows, step by step, how to bring the moon phase of the real watch back into step, with
  the exact number of presses.
- The film has sound: a click as the hand reaches each day, the movement's eight beats a second coming up as
  the camera closes in, a held breath, and a hard steel clack as the hand lands on the 16th. It is worked out
  from the film's own timeline (`app/Sources/Soundtrack.swift`); nothing is recorded.
- The light follows the day. The height of the sun is worked out for the city of the Mac's time zone, offline
  and without asking for its location. A low sun catches the steel from the left in the morning and from the
  right in the evening, and at night one cool lamp is left. In the middle of the day it is the plain studio.
- The watch leans a few degrees towards the pointer, so the reflections slide over the steel, the brushed
  dial flares and the hands shift against the dial. With Reduce Motion on it keeps still.
- Dragged about, the watch tilts the way it is carried, the more the faster: the near side grows, the side of the case
  shows, and the dial lies deeper than its bezel. Put down, it rocks once and lies level.
- Right-click > Effects switches the sound, the light, the reflections and the tilt off one by one.
- The date hand always rests exactly on today's number, and steps to the next at midnight. After the 15th
  it makes the same leap as in the film.

Build with Apple's Command Line Tools (Xcode is not needed), then open the app it reports:

```bash
app/build.sh
```

Check the time, calendar, moon, sun and sound logic:

```bash
app/test.sh
```

A short film of the clock in use, with its own sounds, drawn frame by frame over a picture of your desktop
(`app/Sources/Demo.swift`; `--at 1,2.5` draws single moments instead):

```bash
~/Library/Caches/dial-clock-build/Dial.app/Contents/MacOS/Dial --demo demo.mp4 --wall desktop.png
```

## The iPhone app and widget (parked, never run on a phone)

`phone/` is an Xcode project with a small app, which shows the whole watch, and a widget in two sizes.
Both assemble the dial from exported pictures (`app/Shared/Face.swift`). The hands turn by themselves
through [ClockHandKit](https://github.com/giljihun/ClockHandKit), which relies on a private part of
Apple's WidgetKit: fine for a personal build, not for the App Store, and an iOS update may break it.
If that happens the widget notices, and draws the right time once a minute instead.

It needs Xcode, an Apple Account added in Xcode, and `phone/Config/Local.xcconfig` with your
`DEVELOPMENT_TEAM` and a `DIAL_BUNDLE_ID` of your own. Then, with the iPhone connected:

```bash
phone/install.sh
```

With a free account Apple lets the installation run for seven days; run the script again to renew it.

## Branding

The dial is drawn **without a maker's name or emblem**. The app can read an optional signature
from `personal/`, which is ignored by git. The one exception in this repository is the demo above: it
shows my own copy, with the name that is on my watch.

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
