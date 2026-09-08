# Asset provenance

Source and licence for every bundled binary asset. Kept in `docs/` rather than
beside the assets themselves because `assets/wallpapers/` and `assets/sounds/`
are declared as **directory** entries in `app/pubspec.yaml` — anything dropped
into them ships inside the app bundle, including a README.

Store submission (Phase H) needs this to be accurate. Do not add an asset
without adding its row here.

## Wallpapers — `app/assets/wallpapers/`

**All eleven wallpapers are AI-generated with ChatGPT (OpenAI).** Licensing basis
is OpenAI's terms of use, which assign ownership of output to the user. This
covers the whole set — there is no third-party stock imagery in this app.

| File | Display name | Added |
|---|---|---|
| `beach_sunset.jpg` | Beach Sunset | 2026-07-01 |
| `mountain_lake.jpg` | Mountain Lake | 2026-07-01 |
| `twilight_hills.jpg` | Twilight Hills | 2026-07-01 |
| `starry_lake.jpg` | Starry Lake | 2026-07-01 |
| `aurora_gradient.jpg` | Aurora Gradient | 2026-07-01 |
| `charcoal_ribbon.jpg` | Charcoal Ribbon | 2026-07-13 |
| `emerald_ribbon.jpg` | Emerald Ribbon | 2026-07-13 |
| `crimson_ribbon.jpg` | Crimson Ribbon | 2026-07-13 |
| `navy_ribbon.jpg` | Navy Ribbon | 2026-07-13 |
| `gold_ribbon.jpg` | Gold Ribbon | 2026-07-13 |
| `violet_ribbon.jpg` | Violet Ribbon | 2026-07-13 |

The six ribbons are 853×1844, re-encoded from the delivered PNGs to JPEG q65.
They are smooth gradients, so banding was the encoding risk rather than detail
loss — measured as low-frequency error (heavily blurred difference against the
source), it maxes at 2–4 levels out of 255 at q65 and barely improves above it.
Only film grain is being discarded. 43–97 KB each.

> **Earlier note superseded:** this file previously carried a `TODO(phase-h)`
> saying the original five wallpapers' provenance was never recorded and that
> this was a submission blocker. **Resolved 2026-07-13** — they are ChatGPT
> output like the rest. The blocker is answered; nothing is outstanding here.

### A note on what belongs here

A wallpaper must be a **dark, saturated photo**. `AppBackground` lays a 40% black
scrim over it and the board adds a further 15% tint, so a wallpaper is painted at
roughly **51% of its own value**. A deep blue at 51% is still a deep blue; a pale
colour at 51% is olive mud that looks nothing like its swatch in the settings
picker. Pale images also starve the board — the wallpaper grid palette paints
entered digits in light blue (`#4A9FE4`), which needs a dark background to read.

Five flat pastel wallpapers (AI-generated, ChatGPT, July 2026) were added and
reverted on 2026-07-13 for exactly this. Measured entered-digit contrast under
the board was **1.5:1** on the palest two, against **3.1–4.8:1** for the photos
above. See `AppWallpaper` in `app/lib/app_background.dart`.

### The legibility gate

Any new wallpaper is measured before it is wired in. Board region (square, 94% of
width, vertically centred), painted through the full `× 0.51` stack, then
**averaged per 9×9 cell** — a digit occupies one cell, so a whole-image average
would hide a cell sitting on a bright highlight. Worst cell is what counts.

Entered-digit (`#4A9FE4`) worst-cell contrast, the check that killed the pastels:

| | worst | median |
|---|---|---|
| the five photos | 1.98 – 2.72 | 3.15 – 5.42 |
| charcoal | 4.12 | 6.24 |
| emerald | 5.11 | 6.79 |
| crimson | 5.72 | 6.96 |
| navy | 5.87 | 7.10 |
| **gold** | **2.87** | 5.55 |
| violet | 5.07 | 6.90 |

Gold is the weakest of the six and still beats every photo. White gridlines and
given digits are comfortable everywhere (worst 8.18 and 6.69 respectively, both
on gold).

### ⚠️ KNOWN HOLE — the gate only ever measured the BOARD

**Open item, not a bug to fix in this commit. Recorded because the measurement
was assumed to cover the app, and it does not.** Tracked for a decision in
`CLAUDE.md` → Phase H → Deferred, because an item living only in this file will
not be looked at during submission prep.

Everything above measures **one region**: the board (square, 94% of width,
vertically centred), painted through the `× 0.51` stack, averaged per 9×9 cell.
That is the whole scope. **A wallpaper passing this gate says NOTHING about text
anywhere else in the app** — the statistics tables, the rules prose, and the
settings rows are all painted over the same wallpaper and **have never been
measured at all.**

**Observed instance: Aurora Gradient statistics-table labels — RESOLVED
(2026-07-15, physical hardware).** On the statistics screen in wallpaper mode,
the grey difficulty labels (Beginner / Easy / Medium / Hard) sit on Aurora's
pale orange-pink band and looked **barely readable on the API 36 emulator
(2026-07-14).** Re-checked on physical hardware (iPhone + Samsung A04e,
2026-07-15) they **read fine — the emulator did not reproduce on real screens** —
so Aurora ships as-is with no change. **This resolves the one observed instance;
it does NOT close the KNOWN HOLE above** — the gate still measured only the
board, and the tables / prose / settings remain unmeasured on every other wallpaper.

This is **pre-existing and has nothing to do with edge-to-edge enforcement** —
it was surfaced by that run, not caused by it. And it is consistent with what
this file already records: Aurora is one of the original five photos, whose
entered-digit worst-cell contrast is **1.98 – 2.72**, the weakest in the set and
far below all six ribbons. The board gate caught how marginal it is; nothing
was ever pointed at the tables.

**Assume Aurora is not the only wallpaper affected and the statistics table is
not the only surface affected.** Both are simply the ones that were looked at.
Widening the gate to the app's other text surfaces is real work — a new set of
regions, new foreground colours, and a decision about what to do with a
wallpaper that fails one surface but passes another. It is not attempted here.

## App icon — `app/assets/icon/`

| File | Source | Licence | Added |
|---|---|---|---|
| `app_icon.png` | AI-generated with ChatGPT (OpenAI) | OpenAI terms of use — output owned by the user | 2026-09-08 (replaced the 2026-08-23 art) |

1024×1024, 8-bit RGB, **no alpha channel** (App Store validation rejects a
1024 marketing icon containing transparency). Same licensing basis as the
eleven wallpapers above — there is no third-party stock imagery in this app.

**The artwork is a white-field 3×3 Sudoku grid** — black grid lines and black
digits (`1 2 ⋅ / 6 ⋅ 4 / 7 8 9`) on a light card, with a blue macOS-style arrow
cursor over the centre as the focal point.

> **⚠️ THIS REPLACED THE `twilight_hills`-DERIVED ART (2026-09-08), AND THE OLD
> DESCRIPTION IS GONE FOR A REASON — do not restore it from `docs/HISTORY.md`
> or from a stale memory.** The previous icon derived from the default wallpaper
> (crescent moon, layered indigo hills, right-edge sunset glow), which is why
> the adaptive background used to be `#082048` — the darkest indigo measured off
> that wallpaper. **None of that artwork remains**, so none of that reasoning
> applies; `#082048` would now paint a dark indigo rim against a white icon.

**Content sits inside the Android adaptive safe zone BY MEASUREMENT, not by
eye** — this is the property the file exists to hold, and the one to re-verify
on any future icon change:

| Measure | Value |
|---|---|
| Visible content bounds | `x 304..720`, `y 310..720` |
| Margin, each side | ~30% |
| Max content radius from centre | **257.6 px** |
| Android 61% safe circle | **312.3 px** → survives, 55 px spare |
| Centre 66.6% mask box (`171..853`) | fully inside |

The predecessor failed exactly this: its digits ran edge to edge (`x 4..1020`),
so Android's centre-crop sliced them and the icon became unrecognisable. **Any
replacement must be re-measured against the 61% circle before it is
regenerated** — a source that merely *looks* centred is not evidence.

**Adaptive background is `#FFFFFF`** (`adaptive_icon_background`, was `#082048`).
The foreground is **not** full-bleed in the adaptive layer: `ic_launcher.xml`
wraps it in `<inset android:inset="16%" />`, so the drawable covers the centre
68% of the 108dp canvas against a 72dp (66.6%) mask window — roughly 0.7dp of
cover per side. A stock mask shows no background at all, but an OEM mask that
reveals more than 72dp would expose a band. White makes that band blend
invisibly into the icon's own white field; the old indigo would have shown as a
rim. **Do not "restore" `#082048` on the grounds that the background never
shows — it very nearly does.**

> **This is a GENERATOR SOURCE, not a runtime asset.** It is deliberately NOT
> declared under `flutter: assets:` — `flutter_launcher_icons` reads it from
> disk at generation time, and declaring it would bundle 1 MB into every build
> for a file no code ever loads. It is committed so the icon set is
> reproducible from the repo alone. Regenerate with
> `dart run flutter_launcher_icons` from `app/`; config lives in
> `app/pubspec.yaml`.
>
> What actually ships is the *generated* set — `ios/Runner/Assets.xcassets/`
> `AppIcon.appiconset/` (21 slots) and `android/app/src/main/res/`
> (`mipmap-*/ic_launcher.png`, `mipmap-anydpi-v26/ic_launcher.xml`,
> `drawable-*dpi/ic_launcher_foreground.png`, `values/colors.xml`). Those are
> derived files; this master is the source of truth for all of them.

## Sounds — `app/assets/sounds/`

| File | Source | Licence |
|---|---|---|
| `applause.mp3` | Pixabay — Sound Effect by **vvqne** | Pixabay Content License — commercial use permitted, attribution not required |

Added in commit `cca141a`, where this attribution previously lived only in the
commit message.

## Fonts — `app/fonts/`

| File | Source | Licence |
|---|---|---|
| `Fraunces_72pt-Bold.ttf` | Fraunces (Google Fonts) | SIL Open Font License — `app/fonts/OFL.txt` ships alongside it |
