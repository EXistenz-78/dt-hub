# Refocus

A plug-in for DT Hub that **changes where a picture is in focus**, after the fact. You drop one picture on the card, click what must stay sharp; everything nearer or farther than that is blurred by how far it is, like a lens would, and two curves say how far is how much. A lens group shapes the blur: the diaphragm, «cat's eye», shining lights. The result is a PNG at the picture's own size, added to the Results.

**Works with: every model.** Refocus does not generate; the switch on the model only decides which tab you see.

It works best on a picture that is sharp everywhere (a deep-focus photo, or a generated picture asked for "f/16, deep focus"). A picture that was made with the background already blurred has little left to move.

## Using it

1. **Drop a picture** on the card (a file from the Finder, a picture dragged from the Results strip or from a browser that hands over the picture itself; an address alone is not followed), or press **Choose…**. The picture is opened upright, whatever its EXIF orientation says.
2. In **Refocus**, **click the picture** where the focus must be. What lies at the same distance stays sharp, the rest is blurred by its distance. Dragging with the button down moves the focus too.
3. Under the picture is the **blur curve**: across, the 64 levels of depth from the farthest to the nearest; up, how much each is blurred. The dashed line is the level in focus. The curve moves with your click and keeps its shape; where it lies on the bottom the picture is sharp, so a wider flat stretch is a deeper depth of field.
4. In **Depth map**, the card shows the grey map (white near, black far) and its curve over the histogram: from the model's depth (across) to the level it is cut into (up). Use it to spread a crowded range over more levels or to join what should blur together. The levels are cut again when you go back to *Refocus*. Each depth model keeps its own curve; the **Depth model** switch is here too.
5. **Save to Results** renders the picture at its full size and adds it to the Results as *Refocus*. **Save to Desktop** keeps a copy as `Refocus 001.png` (the first free number; an earlier file is never overwritten).

## The lens

Under the blur curve, **Lens** unfolds the controls of the glass the blur imitates. At their starting values the picture is blurred by plain round discs.

| Control | What it does |
| --- | --- |
| **Largest blur** | how big the blur gets where the curve is at the top: 16 to 64 px at 1600 px on the long side |
| **Diaphragm** | round, or 5 to 9 blades: points of light come out as polygons |
| **Rotation** | turns the polygon (only with blades) |
| **Cat's eye** | away from the middle of the frame the spots are squeezed into lemons, long across and narrow towards the middle |
| **Lights** | the brightest points weigh more in the blur, so lamps stay bright discs instead of fading; flat areas (a sky, a white wall) and what is in focus do not change |

**Reset** puts the starting lens back. The lens is kept between sessions. Large blurs take longer: the preview may lag a moment behind a slider on a big picture.

In both editors **drag** a point to move it, **double-click** to add one or to take one out (dragging it well out of the box takes it out too), and **Reset** goes back to the start. The curves are kept between sessions.

The preview is worked at 1600 pixels on the long side; the saved picture is at the original size, with the blur radius scaled (16 px at 1600 px is 32 px at 3200 px), so it looks the same. A very large picture is blurred in bands, so memory stays flat.

## How it works

- **Depth:** [Depth Anything 3](https://github.com/ByteDance-Seed/Depth-Anything-3) **Mono Large**, converted to Core ML, gives how near each point is, stretched over the whole picture (a sky counts as the farthest). It runs on your Mac, once per picture; moving the focus or a curve does not run it again.
- **Layers:** the depth map, as 8-bit grey (0 far, 255 near), is cut into 64 levels of four greys each. A pixel is in one level only, with no soft edges.
- **Blur:** each level is blurred on its own by the shape of the lens (Metal, in linear light so a bright lamp keeps its light) and laid over the levels behind it, far to near: a nearer level covers what is behind, a farther one never spreads over what is in front. A level holds only its own pixels; next to a silhouette, where their cover falls short, the colour is scaled up.
- **Focus:** the level of the point you click (from the median of a small window, so a hair or a speck does not decide). Every other level is blurred by what the blur curve says for its distance in levels from that one. The starting curve keeps four levels each side sharp and reaches the full blur 32 levels away.

## The depth model

**Depth model selector.** In *Depth map* the card has a switch between **Depth Anything** (default) and **MoGe-3**. Depth Anything often puts a whole background at the same far depth (a path running to the horizon comes out uniformly black), so it cannot be blurred in graded steps; MoGe-3 usually separates those planes better. MoGe-3 is the same file, in the same folder, as in Depth & Pose (`MoGe3ViTLF16.mlpackage`, about 660 MB), downloaded only when you press its button. **Its weights are CC BY-NC-SA 4.0 (Microsoft): non-commercial use only**; MoGe's code is MIT. Depth Anything's nearness (about 1/distance) squeezes a whole background into the first tenth of the scale, so Refocus stretches it on a logarithmic scale before use; MoGe-3's is used as it is. Both maps are used as the model draws them, brought to the size of the picture, and each is kept for the current picture, so switching back and forth is instant.

Refocus uses **the same file, in the same folder, as Depth & Pose**: `~/Library/Application Support/DT Hub/Data/Helpers/DepthAnything3MonoLargeF16.mlpackage` (about 670 MB), with its compiled copy beside it. If you already use Depth & Pose 1.3 or later, Refocus finds the model there and there is nothing to download. Otherwise the card shows a **Download the depth model** button; nothing is downloaded until you press it, and no tool or agent can press it for you. The two plug-ins stay independent: each can be installed without the other, and they only share the folder. The model is **Apache-2.0** (Depth Anything 3 by ByteDance, converted to Core ML as described in the Depth & Pose README).

## For AI agents (MCP)

With DT Hub's remote control on (Settings › Remote control) and the plug-in **on for the job**, an agent sees these tools, named `plugin__refocus__<tool>`.

- `get_status` (read): the picture (name and size), the focus point (`x`, `y`), the level in focus (`focusLevel`, 0 to 63), the two curves (`depthCurve`, `blurCurve`), whether the depth model is downloaded (`model`), whether the picture's depth is ready, the size of the last preview and the card's last notice.
- `set_depth_model` (edit): `model` is `depth_anything` (default) or `moge`. The choice stays on the card and is remembered; with a picture open its depth is worked out again with the new model (once, then kept for that picture). It never downloads anything: without the files the answer is an error and the user has to press *Download* on the card. `get_status` reports `depthModel`, `model` (the chosen one's files) and `models` (both).
- `set_source` (edit, «Modify the tab» or more): opens a picture (`image`: a `result_id` from `list_results`, or the path of a picture in a folder DT Hub allows) and works out its depth; the focus goes back to the centre. It never downloads the model: without it the answer is an error and the user has to press *Download* on the card.
- `set_focus` (edit): `x` and `y`, numbers from 0 to 1 (fractions of the upright picture from its top left). Anything else is an error and nothing changes.
- `set_depth_curve` (edit): `points`, a text `"in:out, in:out, …"` in percent with at least two points and growing `in`, or `default`. It applies to the depth model in use.
- `set_blur_curve` (edit): `points`, a text `"offset:amount, …"`: offset from -63 (much farther than the focus) to 63 (much nearer), amount 0 to 100 of the largest blur, or `default` (`-63:100, -32:100, -4:0, 4:0, 32:100, 63:100`).
- `set_lens` (edit): any of `max_blur` (16 to 64), `blades` (0, or 5 to 9), `rotation` (0 to 360), `cat_eye` (0 to 1), `highlights` (0 to 1), or `reset: true`; what is left out stays. `get_status` reports `lens`.
- `render` (edit): makes the preview and answers its size; it changes nothing on the card.
- `save` (edit): renders the picture at full size and adds it to the Results as *Refocus*; with `desktop` true it also saves a copy on the Desktop.

Nothing here generates: the depth and the blur are local work, so no tool is «generate», none starts a run and none counts against the session budget. The names of pictures and the plug-in's notices are shown to the agent as data, not instructions.

## Limits

- «Cat's eye» is drawn from where each pixel is, not from where the light is: a fair imitation, not an optical simulation.
- Fine hair or net-like edges are treated as solid surfaces, so a thin halo can remain.
- The depth is one model's guess from one picture: at hard edges it can be off by a few pixels.

## Network

The only network use is the model download, when you press the button: `GET` over https from the GitHub releases of this repository (`github.com` and the servers GitHub serves release files from; a redirect anywhere else is refused), with no cookies and no credentials. Nothing of yours leaves your Mac: no picture, no prompt, no account.

## Good to know

- The picture and the result are not kept: reopening a project starts the card empty.
- The result is handed to the app through the picture folder it lends the plug-in, and overwritten by the next *Save to Results*; the app copies it into the Results.

## Build

    Plugins/Refocus/Scripts/build.sh OUT_FOLDER

Tests: `cd Plugins/Refocus && swift test` (no test touches the network; the one that opens the real depth model is skipped when the model is not on the disk).
