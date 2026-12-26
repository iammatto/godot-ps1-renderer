# PS1 Kit

Draws a Godot 4.7 scene the way a PlayStation would. Part of
[Godot PS1 Renderer](https://github.com/iammatto/godot-ps1-renderer), where the full
instructions, settings and troubleshooting are.

1. In Project Settings > Display > Window, set the viewport to 320x240, Stretch Mode to
   `viewport` and Aspect to `keep`.
2. Add a **PS1Stage** node to your scene and put your models and lights under it.
3. Put every floor in the group `ps1_ground`, then run the scene.

Optional: add a **PS1Crt** node to see it on a simulated television, explained in
[docs/CRT.md](docs/CRT.md).

Every setting is explained in `ps1_stage.gd`, which also lists the other groups. For
building from code, see `ps1_batch.gd`.

How to design for it: [docs/GUIDE.md](docs/GUIDE.md). License: [MIT](LICENSE).
