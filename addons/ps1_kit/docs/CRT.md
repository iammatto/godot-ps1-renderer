# The television

`PS1Crt` redraws the finished picture the way a 1990s television would show it. This page
says what is simulated, where each number comes from, and which numbers are estimates.

![The console's pixels, the default television, and a sharp studio monitor](images/crt-closeup.png)

*Left: the console's pixels. Middle: the `HOME` model. Right: the `PROFESSIONAL` model.*

## Why there are no dark lines

The shader has no scanline pattern in it. It adds up round spots of light, one for each
sample of each line, and the lines show only if the spots are too small to meet.

- On a consumer set they met. With the default beam, light varies between lines by 0% on
  white, about 1.5% on mid grey and 3.5% on dark grey: one step of an 8-bit display at most.
- The black gaps people remember come mostly from studio and computer monitors, which have
  a much finer beam. Choose the `PROFESSIONAL` model to get them.
- Distance hides the rest. On a 20-inch set the lines are 1.3 mm apart. From 2.5 m that is
  34 lines per degree, near the limit of the eye.

## The professional model

It follows Sony's PVM-20M4U, a studio monitor rated at 800 lines of resolution with a 0.31 mm
aperture grille. If 800 lines means that stripes this fine still show 10% contrast, the beam's
width (sigma) is 0.2 of the 240-line spacing. The same sum gives 365 lines for the home set's
0.45, an ordinary figure for a television.

- Dark gaps show between the lines, deepest in dark areas. They are clear in a
  window 960 pixels high, softer at 720, and gone by 530, where they would only make moire.
- The middle of a line is brighter than the average. A modern display cannot go above its own
  white, so full white comes out about 11% dimmer. Mid and dark tones keep their brightness.
- The grille is very fine: it starts to show in a picture about 2600 pixels wide, and needs
  twice that for full strength.
- Glare is the same as at home: the measurements were made on a color monitor. The composite
  decoder is also the same, though a studio monitor's would be better.

## Why colors do not bloom equally

Four separate things happen, and each treats the colors differently.

| What happens | Effect on color |
|---|---|
| **The spot widens with beam current**, as current^(3/8). Each gun is worked out on its own | A bright red edge spreads while the dark blue beside it stays tight |
| **Red needs the most current**, because its phosphor is the least efficient | Red spreads furthest: at full drive its spot is 9% wider than green's |
| **Electrons bounce off the shadow mask** and land on any phosphor | A haze that has lost its color. Red sends out the most |
| **Blue phosphor tires** at high current | Greys lean slightly blue next to white |

Widening a spot does not add light. The same energy covers more area, so a flat color
keeps its brightness, and a thin bright line gets softer instead of glowing more.

There is also a faint ring around bright things. Light that enters the glass at more than 41
degrees reflects off the front and lands back on the phosphor. The shader takes the ring's
shape from the Fresnel equations, and it comes out 3.5 times as wide as the glass is thick.

## The cable

The PlayStation's video clock is exactly 15 times the NTSC color subcarrier, and at 320
pixels each pixel lasts 8 clocks. `S_VIDEO` and `COMPOSITE` build the real signal from those
numbers and decode it again, so the faults arise by themselves:

- **Color smears sideways**, because it gets about a seventh of the bandwidth that
  brightness does.
- **The dither blends away.** A 1-pixel checkerboard is 3.36 MHz, right beside the 3.58 MHz
  subcarrier, so the filter that removes the subcarrier removes the dither too.
- **Fine detail shimmers with false color.** The pattern reverses 60 times a second, in step
  with the screen, so it averages out to the eye. Below 60 frames per second it cannot keep up
  and you will see it flicker. A screenshot catches only one half and looks
  worse than the game does.

If the shimmer bothers you, use `S_VIDEO` or `RGB`.

## The mask

The colored stripes follow `tube_inches` and `mask_pitch`. Each group
of three needs about 3 window pixels to show and 4 for full strength: a 20-inch tube shows them fully from a picture about 2300 pixels
wide, faintly at 1440 and not at all at 1100. In between they fade out evenly instead of
making moire. For bolder stripes in a small window, lower `tube_inches`.

A real mask blocks most of the beam, and the set makes up for it with more current. A modern
display cannot go above its own white, so the stripes get shallower as a color nears full
brightness. The picture is never darkened to make room for them.

## Where the numbers come from

These were taken from abstracts and quoted passages. The full papers and patents were not
read, so check the source before relying on a figure for something else.

| Number | Source |
|---|---|
| Spot current goes as the 8/3 power of its diameter | Morrell and others, [Color Television Picture Tubes](https://www.worldradiohistory.com/BOOKSHELF-ARH/Color-Television-Picture-Tubes-Supplement-1-Morrell-1974.pdf), 1974 |
| Red needs the most current | [RCA brochure](https://www.worldradiohistory.com/BOOKSHELF-ARH/Technology/RCA-Books/RCA-Another-Breakthrough-Color-TV.pdf) |
| Red to green 1.5, red to blue 1.6 | GTE Sylvania, [US 4,029,988](https://www.freepatentsonline.com/4029988.html). Weak: another example quoted from it has red lowest, and later tubes were closer to equal |
| A 1 cm black spot on white still shows 1/25 of the light on a color monitor, 1/89 on a monochrome one | Flynn and Badano, [Image quality degradation by light scattering in display devices](https://pmc.ncbi.nlm.nih.gov/articles/PMC3452495), 1999 |
| Mask electrons cause much of the glare in color tubes, and dominate far from the source | [AAPM report OR-03](https://www.aapm.org/pubs/reports/or_03.pdf) and Badano's related papers |
| Halo 3.5 times as wide as the glass is thick, index 1.52 | [US 4,310,784](https://patents.google.com/patent/US4310784A/en) |
| Blue saturates well before red and green | [US 5,712,691](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/5712691) |
| Bright pictures lower the high voltage and grow | [US 4,104,567](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/4104567) |
| 53.693175 MHz clock, 3412.5 clocks per line, 263 lines | psx-spx, [corrected timings](https://github.com/psx-spx/psx-spx.github.io/pull/137) |
| Phosphor colors (SMPTE-C) | [Early Television Museum](https://earlytelevision.org/Deksnis/ntsc_vs_p22.html) |
| Phosphor afterglow of 0.25 to 0.95% at 8 ms | US 5,825,124, as quoted in [this pull request](https://github.com/rzumer/hacchi/pull/69) |
| 800 lines, 0.31 mm grille, SMPTE-C phosphors | Sony PVM-20M4U at [CRT Database](https://crtdatabase.com/crts/sony/sony-pvm-20m4u) |
| Television pitch about 0.5 to 1 mm | [Monitor Dot Pitch](https://lowendmac.com/?p=43893) |

**Estimates**, chosen to be plausible because no source was found: the spot's absolute size
and how much it grows in either model, the strength of blue's saturation, how far mask electrons travel, the
glass's 12 mm thickness and tint, the 1% breathing, the stripe width, and the 0.6 MHz color
filter. Gamma is the usual 2.4.

It has not been compared with a real television.

## Left out on purpose

- **Ghost trails.** Television phosphors drop below 1% within 8 ms, so nothing is left by the
  next picture. Trails would be wrong.
- **Flicker and interlacing.** The console sent the same 240 lines every time.
- **Noise, rolling bars and static.** Those are faults, not how a working set looked.
- **Red push, convergence errors and overscan.** Real, but different on every set.

## Limits

- Only one `PS1Crt` can be on, and it draws on the main window only.
- The television always gets as many lines as the console's picture has. At native resolution
  the finer picture is averaged down to them.
- A 16:9 picture has 426 pixels of the usual length on each line. The signal is made up to
  match, because on a real 240-line signal they would leave no time for the beam to return.
- It is meant for about 240 lines. A 480-line picture works, but is drawn as progressive.
- `curvature` bends the picture but not the mouse. Set it to 0 if you have small buttons.
- `get_viewport().get_texture()` still returns the console's own picture. Use
  `get_image()` on the `PS1Crt` for the television's.

## Speed

On an M4 Pro, home set with composite cable, time added to each frame:

| Window | Picture | Added |
|---|---|---|
| 1280x960 | 320x240 | 0.5 ms |
| 3024x1800 | 320x240 | 1.1 ms |
| 3024x1800 | native resolution | 1.1 ms |

About 0.45 ms of that is the same at any window size. The settings make little difference.

- **The beam is added up in two steps**: along each line, then across the lines. Spots on one
  line differ in height, so each column keeps its brightness at the middle of the line and
  one line away, and a Gaussian is drawn through the two. Compared with adding up every spot, 99.9%
  of values are within 6 steps of 255 on a harsh test pattern, and within 4 in the example.
- **The glow is drawn at a quarter of the picture's resolution**, which is enough because it
  has no detail.
- **A picture at native resolution is averaged once**, before the cable, so it costs the
  television no more than a small one.
