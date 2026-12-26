# Making PS1-style models and places

The shader supplies the hardware's flaws. The rest of the look comes from how
things are built. PS1 artists spent their effort working around those flaws, and
the workarounds are a large part of what we recognise as the style.

Figures marked *(hardware)* are limits of the console. The others are starting
points that worked in the game this kit was made for, not historical rules.

## The five rules

1. **Build from small, similar-sized polygons.** Big ones warp, sort badly and vanish.
2. **Put the detail in the texture, not the mesh.** Windows, faces and pockets are painted.
3. **Paint the light into the vertices.** Nothing is lit while the game runs.
4. **Animate rigid parts.** Joints overlap; skin does not stretch.
5. **Hide the distance.** Fog, darkness and corners keep the polygon count down.

## Sizes to work to

| | |
|---|---|
| Scale | 1 unit = 1 meter |
| Picture | 320x240 |
| Texture | 64x64, 15 colors plus transparent. The palette is *(hardware)* for 4-bit textures |
| Largest texture | 256x256 *(hardware)* |
| Wall or floor polygon | 2 m, one whole texture each, so about 32 texels per meter |
| Largest polygon on screen | 1023x511 pixels; anything bigger is not drawn *(hardware)* |
| Person | 186 triangles: head 36, torso and neck 34, hips 12, arms 52, legs 52 |
| Prop | 10 to 60 triangles |

A small city with cars and 25 people came to about 11,000 polygons in total, far
more than a real PS1 would hold in view, because most of it is hidden at any time.

## Textures

- **Draw at the final size.** Shrinking a photo to 64x64 works, but then sharpen it
  by hand and strengthen the few features that must read, like a window frame.
- **Keep to 15 colors.** The kit reduces anything with more, but choosing them
  yourself looks better. Spend them on brightness steps of one or two hues.
- **Add noise.** Blocky grain hides banding and makes flat walls look solid.
- **Paint shading in.** Darken under window sills, along the bottom of walls and
  into corners. The mesh has no geometry to cast those shadows.
- **Avoid straight thin lines across big polygons.** They show warping most. Brick
  and planks hide it better than a fine grid does.
- **Transparent means fully transparent.** Use hard-edged cut-outs for leaves,
  fences and hair. For light, use a glow texture on black with Blend Mode Add.
- Sizes are powers of two from 8 to 256. A 256 texture cannot repeat across a polygon.

**Import settings in Godot:** Compress Mode `Lossless`, Mipmaps off, Detect 3D >
Compress To `Disabled`. Set the material's Sampling > Filter to `Nearest` so the
editor preview matches.

## Building a place

![Warping](images/warping.png)

*Left: no warping, for comparison. Middle: the kit's defaults. Right: large
polygons that are never split. The floor bends, and one piece is too big for the
GPU and disappears.*

**Lay everything out on a grid.** Use 2 m floor squares and 2 m wall panels, 2 or 3 m
high. Each shows one whole texture. A corridor, street or room is then a handful
of textures repeated, which is how you afford variety elsewhere.

**Keep floor and wall edges lined up.** Where a large polygon meets several small
ones, whole-pixel rounding opens hairline gaps. Matching edges reduces them, though
polygons at different distances can still split differently and leave a few. A dark
sky or backdrop behind the seam makes them hard to see.

**Vary with cheap tricks.** Swap one panel in five for a dirty version. Add a poster
or stain as a decal. Turn the floor texture a quarter turn. Change vertex colors so
the same wall looks warm under a lamp and blue in shade.

**Give the player something to look at in the middle distance.** Nearby surfaces
look worst. Doorways, railings and curbs that keep the camera half a meter away
from walls do more for the picture than any setting.

### Sorting

![Sorting](images/sorting.png)

*Left: the floor is an ordinary object and covers his feet. Right: the floor is in
`ps1_ground`.*

There is no Z-buffer. A whole polygon is in front of or behind another, judged by
its average depth, so design for it:

- Put floors in `ps1_ground`, and sidewalks or platforms in `ps1_ground_upper`.
- Do not let polygons pass through each other. Butt them together.
- Keep a table's polygons about as big as those of the things standing on it.
- Put posters, doors and stains in `ps1_decal`. They are treated as 2 m nearer, so
  a person closer to the wall than that can be drawn behind them. In code you can
  give `bias` a smaller value, in steps of 1/16 m.
- A ground layer is behind *all* objects. A hill that should hide things behind it
  must be an object, made of small polygons.

### Light

Lights under the stage are baked into the corners of polygons and blended across.

- Set `ambient` to a dim color with a hue: dusk blue, sodium brown, sickly green.
- Add a few strong `OmniLight3D` lamps, 8 to 12 m in range. Warm lamps against a
  cool ambient is the quickest way to a mood.
- A lamp only shows on a surface with corners inside its pool. Use 2 m polygons
  near lamps and 4 m elsewhere.
- Make the visible bulb unshaded and add a glow card with Blend Mode Add.
- For characters built in code, take the light where they stand, as
  `example/figure.gd` does with `stage.light_at()`.

### Sky and distance

- Sky: a bowl of 8 sides with vertex colors or one repeated texture, in `ps1_sky`.
  Extend it well below the horizon. In code, give it a 4x4 `grid`.
- Fog: match `fog_color` to the sky at the horizon. For a street, begin at 10 to
  15 m and end at 40 to 60 m. For horror, much closer.
- Block long views with corners, gates and walls that turn.

## Modelling in Blender

1. **Set the scale.** Metres, 1 unit = 1 m. A person is about 1.75 m tall.
2. **Model in quads.** The converter joins triangle pairs back into quads when they
   are flat, which halves the work and puts one crease across each face. Bent quads
   become two triangles.
3. **Cut large faces** so none is longer than 2 m near the player. The stage cuts
   anything longer than `max_polygon`, but your own cuts line up better.
4. **Delete what is never seen:** undersides, backs against walls, inside faces.
5. **Unwrap.** Give each face a whole texture where you can. UVs snap to whole
   texels, so align them to pixel edges (UV > Snap Selected to Pixels). They may run
   past the edge to repeat the texture, except with 256 textures.
6. **Material:** a Principled BSDF with an Image Texture set to `Closest` in Base Color.
7. **Vertex colors** are optional. They multiply the texture, and suit shading you
   want whatever the lights do: darker under a car, or in a hood. When exporting,
   set Data > Mesh > Vertex Colors > Use Vertex Color to `Active`, or they are left out.
8. **Apply scale** (Ctrl+A > Scale). The console's matrices are too coarse for
   heavily scaled objects.
9. **Export as glTF (.glb)**, drag it into Godot, and place it under the PS1Stage.

`example/models/kiosk.glb` went through these steps: 14 polygons, 7 textures.

## Making people

A character is a tree of separate rigid pieces. Nothing is skinned.

```
hips
├── torso (with neck)
│   ├── head
│   ├── upper arm ── forearm (with hand)     x2
└── thigh ── shin (with shoe)                x2
```

**Shape**

- Each piece is a tapered tube. Limbs have 4 sides and the torso 6. The head has 5,
  so that one edge runs down the face and can be pulled forward for a nose.
- Let pieces overlap by 2 to 3 cm at each joint so that no gap opens when they
  turn. Keep the end of the inner piece narrower than the outer one, or it pokes
  through.
- Hands are mittens. Paint the fingers.
- Exaggerate a little: a slightly large head and hands read better at 320x240.

**Texture**

- Project one 64x64 image straight through from the front and one from the back. The
  seam falls down the sides, where few people look.
- Paint eyes, brows, nose shadow and mouth in strong, simple shapes a few texels
  wide. Check them at the size they will be on screen, not zoomed in.
- Make clothes interchangeable: a few heads, tops and pants combine into many people.

**Movement**

- Turn the joints and never scale or bend a piece.
- A walk needs thighs swinging in opposition, knees bending only as the leg comes
  forward, arms opposite to legs, a small hip bob, and the torso turning against
  the hips.
- For idle poses, layer slow sine waves at unrelated speeds: breathing, a sway, a
  glance. Then add one occasional gesture, such as a foot tap or a sip.

In Blender, model the pieces as separate objects, put each origin at its joint and
parent them to each other. Animate the *objects*, not an armature that deforms the
mesh. In code, `PS1Batch.tube()` builds the pieces, and `example/figure.gd` is a
complete, waving person in about 60 lines.

## Checklist

- [ ] Viewport is 320x240 with stretch mode `viewport`
- [ ] Every floor is in `ps1_ground` or `ps1_ground_upper`
- [ ] No polygon near the player is longer than about 2 m
- [ ] Textures are 64x64 with 15 colors or fewer, imported `Lossless`
- [ ] Posters and doors are in `ps1_decal`
- [ ] `ambient` is darker than white and at least one lamp is in view
- [ ] Nothing is skinned, and scales are applied
- [ ] You looked at it while moving. Wobble and warping hardly show in a still picture
