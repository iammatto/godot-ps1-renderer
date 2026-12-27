# Godot PS1 Renderer

A drop-in add-on for Godot 4.7 that draws your scene the way a PlayStation would.

It is not a look-alike filter. The shader carries out the console's own integer
arithmetic, so the warping, wobble, sorting errors and dither appear by themselves.
It works on ordinary Godot scenes and Blender models, with no code needed.

![Example scene](docs/images/example.png)

- [The distortions](#the-distortions)
- [Install](#install)
- [Use it without code](#use-it-without-code)
- [Use it from code](#use-it-from-code)
- [The television](#the-television)
- [Limits](#limits) and [fixes for common problems](#if-something-looks-wrong)
- [How it works](#how-it-works)
- **[Guide: making PS1-style models and places](addons/ps1_kit/docs/GUIDE.md)**

**Try it:** open the `example` folder in Godot and press Play. Fly with WASD and the
mouse, and press 1 to 5 to switch each effect off and on. Keys 6 to 9
change the television, its cable, the shape of the picture and its resolution, and 0 shows the
framerate, which is not capped.

If Godot says it cannot find `PS1Stage`, see
[the example's link to the add-on](#the-examples-link-to-the-add-on).

## The distortions

Each picture shows the same view with one effect off and on. The names are settings on
the **PS1Stage** node, and all of them are on by default.

### Texture warping: `affine_textures` (key 1)

![Texture warping](docs/images/warping.gif)

The console's graphics chip is never told how far away anything is, so it spreads a
texture evenly across the *screen* instead of across the surface. Straight planks bend,
with a crease along the diagonal where the two triangles of each quad meet. The bend
changes as you move. Near-polygon splitting is off here, to show the effect at full
strength.

### Vertex wobble: `integer_vertices` (key 2)

![Vertex wobble](docs/images/wobble.gif)

Corners can only land on whole pixels. As the camera drifts, each one jumps to the next
pixel at a different moment, so shapes shiver. Enlarged three times.

### Dither: `dither` (key 3)

![Dither](docs/images/dither.png)

The picture has only 32 levels each of red, green and blue. A repeating 4x4 pattern
breaks up the bands that causes. Enlarged about five times.

### Sorting errors: `polygon_sorting` (key 4)

![Sorting errors](docs/images/sorting.png)

There is no depth buffer. Whole polygons are drawn from back to front by their average
distance, so a large floor polygon can cover a shoe standing on it. The usual cure is to draw the
floor first, which you do here by putting it in the `ps1_ground` group. It was left
out of the group for this picture.

### Dropped polygons

![Dropped polygons](docs/images/size-limit.png)

The chip skips any polygon larger than 1023x511 pixels, so big ones vanish when you get
close. This one has no switch: keep polygons small, and leave splitting on.

### The games' own remedy: `split_near` (key 5)

![Splitting near polygons](docs/images/splitting.png)

This is not a hardware effect. PS1 games cut nearby polygons into smaller pieces to keep
the warping under control, and so does the add-on. Raise `split_full` and `split_half`
for a steadier picture, or lower them for a wilder one.

## Install

1. Copy the `addons/ps1_kit` folder into your project's `addons` folder. There is no
   plugin to enable.
2. In **Project > Project Settings > Display > Window**, turn on Advanced Settings and set:

   | Setting | Value |
   |---|---|
   | Viewport Width, Height | `320`, `240` |
   | Window Width Override, Height Override | `1280`, `960` |
   | Stretch Mode | `viewport` |
   | Stretch Aspect | `keep` |

The Compatibility and Forward+ renderers give the exact result. Mobile stores colors
differently and lands within 2/255 of it. Tested on macOS only so far.

### The example's link to the add-on

Godot only sees files inside the folder that holds `project.godot`, which here is
`example`. So that the repository has just one copy of the add-on, `example/addons` is a
symbolic link to the `addons` folder next to it.

- **macOS and Linux:** nothing to do.
- **Windows:** the link can arrive as a small text file called `addons`, both from a ZIP
  download and from Git when symbolic links are turned off. The example then fails with
  errors about `PS1Stage`. To fix it, delete `example/addons` and copy the whole `addons`
  folder into `example`. Do not commit that copy.
- **Changing the add-on:** edits made through the example change the real files in
  `addons`, because they are the same files.

This only concerns the example. Your own project gets a normal copy of `addons/ps1_kit`.

### Widescreen and native resolution

| For | Change |
|---|---|
| 16:9 | Viewport Width `426`, and `screen` on the PS1Stage to `426x240`. Pixels stay square and the same size, and you see more at the sides |
| Native resolution | Stretch Mode `canvas_items`. Polygons are filled in at the window's resolution |

Native resolution keeps the distortions: corners still land on the 240-line grid, so shapes
wobble as before. Turn off `integer_vertices` if you want them steady. The dither shrinks with
the pixels until it is hard to see. Neither is something the console could do.

The editor's Game tab cannot change size, so a 16:9 picture gets black bars if the project's
window is 4:3. The example opens in its own window instead (`window/size/mode.editor_hint=2` in
its `project.godot`). In your own project, turn off **Embed Game on Next Play** in the Game tab.

Both can be changed while the game runs. See `_set_picture()` in
[`example/fly_camera.gd`](example/fly_camera.gd).

## Use it without code

1. Add a **PS1Stage** node to your 3D scene.
2. Put your models and lights under it. Keep the camera wherever you like.
3. Run the scene.

The editor shows your models as usual. When the scene starts, every
`MeshInstance3D` under the stage is converted and every light is baked into
vertex colors. Collision, scripts and animation of whole objects keep working.

Groups change how a node, and everything under it, is treated:

| Group | Effect |
|---|---|
| `ps1_ground` | Floor. Always drawn behind objects. **Every floor needs this or the next one** |
| `ps1_ground_upper` | Raised floor: behind objects, in front of `ps1_ground` |
| `ps1_sky` | Behind everything, and follows the camera |
| `ps1_decal` | Poster, stain, door: wins against the surface it lies on |
| `ps1_unlit` | Ignores lights (as does an Unshaded material) |
| `ps1_nofog` | Ignores fog |
| `ps1_skip` | Left alone, drawn by Godot |

What is read from a `StandardMaterial3D`: albedo texture and color, UV1 scale and
offset, Cull Disabled (two-sided) and Blend Mode Add (glows). Texels more than half
transparent are cut out. Vertex colors are used if the mesh has them.

### Stage settings

| Setting | Meaning |
|---|---|
| `focal_length` | Zoom. 208 is a 60 degree vertical view. It overrides the camera's own FOV |
| `max_polygon` | Longer polygons are cut up when converted, in meters |
| `max_texture_size` | Larger images are shrunk to this |
| `ambient` | White leaves textures as painted. Darken it so lamps show |
| `fog_color`, `fog_start`, `fog_end` | Fog in meters. `fog_end` 0 turns it off |
| `split_near`, `split_full`, `split_half` | How soon polygons are cut finer near the camera. Larger distances mean less warping |
| `affine_textures`, `integer_vertices`, `dither`, `polygon_sorting` | Switch each hardware quirk off to compare |
| `texture_folder` | Images you want to use by name from code |
| `screen` | Must equal the viewport size |

## Use it from code

```gdscript
@onready var stage: PS1Stage = $PS1Stage   # an ancestor or anywhere in the scene

func _ready() -> void:
	var b := stage.batch()
	# A wall 8 m wide and 4 m high out of 2 m tiles, lit by the scene's lights.
	b.tiles(Vector3(-4, 4, -5), Vector3(8, 0, 0), Vector3(0, -4, 0), Vector2i(4, 2), "brick", stage.light_at)
	b.box(Vector3(1, 1, 1), Vector3(2, 0.5, -3), "crate")
	stage.add_child(b.build())
```

`"brick"` is `brick.png` in the stage's `texture_folder`. Put the script on a node
**under** the stage, or call `stage.batch()` after the stage has entered the tree.

| `PS1Batch` | |
|---|---|
| `quad(corners, texture, uv, colors, grid, flags, layer, bias)` | One polygon. Corners seen from the front: top-left, top-right, bottom-left, bottom-right |
| `quad_uv(...)` | The same with a UV per corner. Repeat the last corner for a triangle |
| `tiles(corner, across, down, count, texture, light, layer, bias)` | A floor or wall of repeated tiles |
| `box(size, at, texture, color, bottom)` | A box |
| `tube(rings, sides, front, back, tint, ...)` | A tapered body part |
| `build(additive)` | The finished `MeshInstance3D` |

Colors are `Vector3i` from 0 to 255 and multiply the texture: 128 leaves it
unchanged, 255 doubles it. A texture named `""` gives plain vertex colors.

**A big polygon needs a `grid`**, such as `PS1Batch.cells(width, height)` or
`Vector2i(4, 4)`. With the default 1x1 it cannot split, and it vanishes when it
gets near the camera or fills too much of the screen.

**Spawning during play.** Convert once, then copy; copies share their polygons.

```gdscript
var enemy := preload("res://enemy.glb").instantiate()
stage.add_child(enemy)
stage.convert_tree(enemy)
var another := enemy.duplicate()
stage.add_child(another)
```

Each `convert_tree()` or `batch()` adds polygons that stay until the stage is
freed, so do not rebuild a mesh every frame.

## The television

![Without and with the television](docs/images/crt.png)

Add a **PS1Crt** node anywhere in the scene to see the game on a simulated 1990s television.
It needs no other setup and works on menus too. It is separate from the console: the
PlayStation's own picture stays exact, and turning `enabled` off gives it back.

It is not a blur with dark lines on top. It follows the signal down the cable and the beam
onto the phosphor:

- **No dark lines on a home set.** Its beam was wide enough for the lines to merge. Only the
  `PROFESSIONAL` model shows them.
- **Uneven bloom.** Each color's beam widens with its own current, red the most, and stray
  electrons leave a haze without color.
- **Real composite video**, built from the console's clocks. It smears color and blends the
  dither.

| Setting | Meaning |
|---|---|
| `model` | `HOME`, or `PROFESSIONAL`: a studio monitor with dark gaps between the lines. It ignores the beam, tube and `curvature` settings |
| `cable` | `COMPOSITE` (as sold), `S_VIDEO`, or `RGB` (sharpest) |
| `spot_size`, `spot_growth` | Beam width in the dark, and how much brightness adds. |
| `blue_saturation`, `breathing` | Blue falling behind when bright; the picture swelling on bright frames |
| `glare`, `curvature`, `corner` | The glass. `glare` 1 is the measured amount |
| `tube_inches`, `mask`, `mask_pitch`, `mask_strength` | The colored stripes. They only show in large windows |
| `white` | `D65`, or the bluer `D93` of Japanese sets |

At native resolution the television still gets 240 lines, as it must, but they are smoother.

Sources, estimates and what was left out: **[docs/CRT.md](addons/ps1_kit/docs/CRT.md)**.

## Limits

- **Characters must be separate rigid parts.** Skinned meshes and shape keys keep
  their rest pose, with a warning. See the
  [guide](addons/ps1_kit/docs/GUIDE.md).
- Only `MeshInstance3D` is converted, not CSG, GridMap, MultiMesh, sprites or
  particles.
- Lights are baked once, at the start. A moving object keeps the light of the spot
  it started in, and there are no shadows.
- Objects closer than about 0.4 m are clipped (half the focal length, in 1/256 m
  units), and nothing should be further than 256 m away.
- Things drawn by Godot (`ps1_skip`, sprites, particles) do not sort properly
  against PS1 polygons, which write their own ordering-table depth.
- Texture memory is the console's 1 MB, less two frame buffers: 352 textures of
  64x64, or 88 of 128x128. `stage.buffer.vram.used()` tells you how full it is.
- One picture shape at a time: the shader always fills the viewport with `screen`.

## If something looks wrong

| You see | Do this |
|---|---|
| Feet or wheels sink into the floor | Put the floor in `ps1_ground` |
| A surface vanishes up close | Give it a `grid` (code), or lower `max_polygon` |
| A poster flickers or is missing | Put it in `ps1_decal`, or pass `bias` 32 |
| Something far away shows through a wall | Use smaller polygons on the wall |
| Everything is far too warped | Lower `max_polygon`, raise `split_full` and `split_half` |
| Blocky, wrong colors in a texture | Reimport it with Compress Mode `Lossless` and Detect 3D `Disabled` |
| A model is black | Raise `ambient`, or check that its normals point outwards |
| "No texture called..." | The name is the file name without its extension, in `texture_folder` |

## How it works

| Cause in the hardware | What you see | In [`ps1_core.gdshaderinc`](addons/ps1_kit/shaders/ps1_core.gdshaderinc) |
|---|---|---|
| The GPU gets X, Y, U, V and color but no depth, so it steps U and V evenly per pixel | Textures bend | `dda_setup`, `dda_eval` |
| Quads are drawn as triangles (0,1,2) and (1,2,3) | A crease along the diagonal | `tri`, `in_uv` |
| The geometry unit outputs whole pixels, using 1.3.12 matrices and a table-based divider | Vertices wobble | `gte_rotate`, `gte_divide`, `gte_project` |
| No Z-buffer: whole polygons are sorted by average depth | Polygons pop in front of each other | `otz` |
| 4-bit palettes, texel x color, 4x4 dither, 15-bit output | Banding and crosshatch | `gpu_texel`, `gpu_shade` |

A PS1 works on whole polygons but a vertex shader sees one vertex, so converted
meshes hold only ids, and each vertex reads its full polygon from a data texture
(`ps1_buffer.gd`). Textures are packed into an emulated VRAM (`ps1_vram.gd`).
That is why the shaders cannot simply be put on an ordinary mesh.

No existing PS1 shader was used. The behavior comes from the
[psx-spx GPU](https://psx-spx.consoledev.net/graphicsprocessingunitgpu/) and
[GTE](https://psx-spx.consoledev.net/geometrytransformationenginegte/)
documentation. Interpolation precision is not covered there and follows
[MiSTer's PSX core](https://github.com/MiSTer-devel/PSX_MiSTer),
[DuckStation](https://github.com/stenzek/duckstation) and
[Mednafen](https://github.com/libretro-mirrors/mednafen-git).
Five views of the example scene were compared with a separate software version of
the same arithmetic, without additive glows: every pixel was identical. It has not
been compared with a console directly.

## License

[MIT](LICENSE). That covers the example's models and textures too.
