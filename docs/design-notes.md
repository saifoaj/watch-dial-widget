# Design notes

Record of the brainstorm behind the probes in `archive/probes/`. Dated 2026-11-28.

> **Superseded.** This describes a product idea that has been dropped. The project is now a
> personal clock for one watch; see the README. Kept as a record.

---

## 1. Prior art

Searched before building anything. The conclusion was that **both halves exist
separately and the bridge does not.**

### Photo → watch identified (brand, model, reference)
Crowded and effectively solved, mostly as vision-model wrappers:
[watchID / Horoview](https://www.watchid.app/), [Watch Scanner](https://apps.apple.com/us/app/watch-scanner-ai-identifier/id6761323900),
[FindWatch](https://findwatch.com/guide), [WatchPatrol](https://www.watchpatrol.net/identify/),
[The Watch Info](https://thewatchinfo.com/identify).

watchID [offers a developer API](https://www.watchid.app/business) — 100k+ references,
1M+ scans, REST with SDKs and webhooks.

### Reference → structured specs
[WatchBase DataFeed](https://watchbase.com/manuals/datafeed/1/en/topic/watch),
[Watch Reference Map](https://www.watchreferencemap.com/), [thewatchapi](https://www.thewatchapi.com/).

**Important limitation:** these return text specs plus *high-resolution reference photos*.
Photos — hands on, usually posed at 10:10, with crystal glare. No vendor sells a layered,
hands-off dial asset, because that artifact only exists inside Clockology files that humans
drew by hand.

### Hand-designed faces, including luxury lookalikes
[Clockology](https://apps.apple.com/us/app/watch-faces-and-widgets/id1575093276),
[Facer](https://www.facer.io/), WatchMaker, [Watch Faces Gallery](https://watchfaceswizard.com/)
("1,000,000 faces"). Every face is drawn by a human designer.

### Photo-in-a-clock widgets
[Photo to Clock Widget](https://play.google.com/store/apps/details?id=com.original3.phototoclockwidgetenglish),
[My Widget Clock+](https://apps.apple.com/us/app/my-widget-clock/id1546580347). Your photo
sits *behind* generic hands. No dial understanding.

### Nearest competitors in collection tracking
[WristTrack](https://apps.apple.com/us/app/wristtrack/id1642718252),
[Lugs](https://play.google.com/store/apps/details?id=com.lugsapp.lugs),
[Klokker](https://play.google.com/store/apps/details?id=fr.thorm42.klokker).

WristTrack is described as the most-downloaded app in the category at **1,000+ Google Play
downloads**. The category is small. But every one of these is a spreadsheet with a nice
skin — a list, wear counts, a value chart. None of them makes your watch *appear* on your
phone.

### IP landscape
Dial designs are actively defended. Omega has issued takedowns to watch-face communities on
trademark, copyright and design-rights grounds. Rolex [enforces aggressively](https://imslegal.com/blog/when-customization-crosses-the-line-rolex-and-trademark-enforcement)
under the Lanham Act. Existing gallery apps survive by calling things "Submariner-*inspired*"
and omitting the crown.

---

## 2. Decisions

### Scope: watches you own, not a costume shop
No browsing, no trying on watches you don't have. The app is a mirror, not a dressing room.

Gains: the IP problem largely evaporates (a person's own photo of their own property,
displayed on their own device); the product's centre of gravity moves to *collection
display*, which unlocks multi-watch rotation — the widget shows what's on your wrist today.

Costs: the mass-market audience goes away. The remaining audience is narrow but spends money,
and the incumbents are weak.

### Key: the reference. Fuel: photos.
Every dial is keyed by reference number, not by user. The first person to upload a 116610LN
does the extraction; every subsequent 116610LN owner gets it instantly.

- Cold-start solves itself and compounds — no licensing, no hand-drawing thousands of dials.
- The reference is a strong *prior* for extraction: "does this match the known 116610LN
  layout?" is constrained fitting, not open-ended reconstruction. Bad extractions can be
  auto-rejected against the spec.
- Quality ratchets. The 40th photo of a reference is better lit than the first.

The reference gives you every *fact* about a watch but no *renderable asset*. The pixels
have to come from photos; the reference tells you what they should contain.

### Fidelity: a likeness, not a carbon copy
Confirmed empirically in `dial-probe.html`. Recognition rides on roughly six features.
A spec-driven vector/geometry render that gets those right is identified correctly and
instantly, with no logo and no photographic texture.

### Rendering: geometry, not drawing
`dial-3d.html` points this way, though its own output was washed out. Applied markers on a real dial are *raised polished metal
catching a light source* — drawing them in 2D means faking light with hand-tuned gradients,
and that ceiling is structural. In 3D with PBR materials the metal behaves like metal
because it is metal in the scene.

Critically: **the same extracted spec drives both renderers.** The spec is the asset;
renderers are swappable. A better renderer in two years upgrades every watch in the library.

---

## 3. Rejected approaches

**Generative image models (Higgsfield, Flux, diffusion generally).**
[Higgsfield](https://higgsfield.ai/) specifically is a video-generation aggregator for ads
and social content — wrong tool entirely. But image generators fail this task structurally,
not on quality: you need a dial with **no hands on it**, with **legible 4px text**, that
comes out **identical every time**. Diffusion is bad at all three, and it can't produce
*your specific reference* — only a plausible luxury watch.

**Photoreal composite from the owner's photo.**
Real dial pixels, hands erased by inpainting, live hands on top. Highest fidelity, but the
occlusion problem is where models hallucinate — a smeared crown, "SUPFRLATIVE CHRONOMFTFR".
Dropped in favour of the likeness approach, which the probes showed is sufficient.

**A two-photo diff trick** (shoot twice minutes apart, diff to isolate the hands) was
designed to beat that occlusion problem, then abandoned: [SAM 3](https://fal.ai/models/fal-ai/sam-3/image/api)
now does concept segmentation from the text prompt `"watch hands"`, which solves the same
problem without the capture friction. Noted here in case the photoreal path is revisited.

**Strictly personal, no pooling.** Zero legal surface, but the app never gets easier to use
and there is no moat.

---

## 4. Services worth delegating to, if the photoreal path is revisited

| Stage | Candidate |
|---|---|
| Photo → reference | [watchID API](https://www.watchid.app/business), or any frontier vision model |
| Reference → specs | WatchBase, Watch Reference Map, thewatchapi |
| Segment the hands | [SAM 3 on fal.ai](https://fal.ai/models/fal-ai/sam-3/image/api) — text-prompt concept segmentation |
| Erase hands / fill dial | FLUX.1 Fill; Adobe Firefly (trained on licensed content only, and Adobe indemnifies commercial users against IP claims) |
| Raster → vector | [Recraft vectorize](https://replicate.com/recraft-ai/recraft-vectorize), [vectorizer.ai](https://vectorizer.ai/) |
| Model hosting | [fal.ai](https://fal.ai) (speed), [Replicate](https://replicate.com) (open-model breadth) |

---

## 5. Platform constraints

**iOS widgets cannot animate.** WidgetKit is timeline-based with a system refresh budget —
no continuous animation, no per-second redraw, no WebGL. macOS widgets inherit the same
limits. Apple does not permit third-party Apple Watch faces at all (Clockology renders
inside its own app).

This resolves cleanly rather than blocking:

- Render the 3D dial **once per reference** at high quality → a photoreal dial base with no
  hands, plus each hand as a sprite with alpha.
- The widget composites and rotates flat images, which WidgetKit does cheaply on a timeline.
- The full-screen app view runs the live 3D, with a sweeping seconds hand.

3D-quality materials inside a widget, with no 3D at runtime — and it reinforces the
reference-keyed model exactly.

---

## 6. What was not done

- No second-model cross-check on the same photo; the disagreement delta is unmeasured.
- No test on a wrist shot at an angle in poor light. Every probe used a clean press photo.
- No HDRI environment or real dial typefaces in the 3D build.
- The first version of the calendar probes rendered a maker's name and monogram, contradicting
  the no-trademark posture above. Both have been removed from the current files.
