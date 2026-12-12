# Refocus

A plug-in for DT Hub that **changes where a picture is in focus**, after the fact. You drop one picture on the card, click what must stay sharp and drag a slider for the depth of field; everything nearer or farther than that is blurred by how far it is, like a lens would. The result is a PNG at the picture's own size, added to the Results.

**Works with: every model.** Refocus does not generate; the switch on the model only decides which tab you see.

It works best on a picture that is sharp everywhere (a deep-focus photo, or a generated picture asked for "f/16, deep focus"). A picture that was made with the background already blurred has little left to move.

## Using it

1. **Drop a picture** on the card (a file from the Finder, a picture dragged from the Results strip or from a browser that hands over the picture itself; an address alone is not followed), or press **Choose…**. The picture is opened upright, whatever its EXIF orientation says.
2. **Click the picture** where the focus must be. What lies at the same distance stays sharp, the rest is blurred by its distance. Dragging with the button down moves the focus too.
3. Move **Depth of field**: *Shallow* keeps only the plane you clicked sharp, *Deep* keeps a deeper zone sharp. The preview follows the slider.
4. **Save to Results** renders the picture at its full size and adds it to the Results as *Refocus*. **Save to Desktop** keeps a copy as `Refocus 001.png` (the first free number; an earlier file is never overwritten).

The preview is worked at 1600 pixels on the long side; the saved picture is at the original size, with the blur radius scaled (16 px at 1600 px is 32 px at 3200 px), so it looks the same. A very large picture is blurred in bands, so memory stays flat.

## How it works

- **Depth:** [Depth Anything 3](https://github.com/ByteDance-Seed/Depth-Anything-3) **Mono Large**, converted to Core ML, gives how near each point is, stretched over the whole picture (a sky counts as the farthest). It runs on your Mac, once per picture; moving the focus or the slider does not run it again.
- **Foreground:** what is nearer than the focus is blurred over what lies behind it, even over a sharp background (a blurred flower pot softens the wall it stands against), while a blurred background never spills over a sharp subject. The radius carries a sign for this: negative is in front of the focus.
- **Blur:** a Metal compute shader gathers the neighbours of every pixel within its own circle of confusion, in linear light (so a bright lamp keeps its light), weighting each by whether it reaches that pixel. Colours are never changed where the radius is zero.
- **Focus:** the nearness at the click (the median of a small window, so a hair or a speck does not decide), compared with each pixel's; a pixel inside the depth-of-field band stays sharp, outside it the radius grows up to the maximum.

## The depth model

**Depth model selector.** The card has a switch between **Depth Anything** (default) and **MoGe-3**. Depth Anything often puts a whole background at the same far depth (a path running to the horizon comes out uniformly black), so it cannot be blurred in graded steps; MoGe-3 usually separates those planes better. MoGe-3 is the same file, in the same folder, as in Depth & Pose (`MoGe3ViTLF16.mlpackage`, about 660 MB), downloaded only when you press its button. **Its weights are CC BY-NC-SA 4.0 (Microsoft): non-commercial use only**; MoGe's code is MIT. Depth Anything's nearness (about 1/distance) squeezes a whole background into the first tenth of the scale, so Refocus stretches it on a logarithmic scale before use; MoGe-3's is used as it is. Both depth maps are made to follow the picture's edges the same way, and each is kept for the current picture, so switching back and forth is instant.

Refocus uses **the same file, in the same folder, as Depth & Pose**: `~/Library/Application Support/DT Hub/Data/Helpers/DepthAnything3MonoLargeF16.mlpackage` (about 670 MB), with its compiled copy beside it. If you already use Depth & Pose 1.3 or later, Refocus finds the model there and there is nothing to download. Otherwise the card shows a **Download the depth model** button; nothing is downloaded until you press it, and no tool or agent can press it for you. The two plug-ins stay independent: each can be installed without the other, and they only share the folder. The model is **Apache-2.0** (Depth Anything 3 by ByteDance, converted to Core ML as described in the Depth & Pose README).

## For AI agents (MCP)

With DT Hub's remote control on (Settings › Remote control) and the plug-in **on for the job**, an agent sees these tools, named `plugin__refocus__<tool>`.

- `get_status` (read): the picture (name and size), the focus point (`x`, `y`), the depth of field (`band`), whether the depth model is downloaded (`model`), whether the picture's depth is ready, the size of the last preview and the card's last notice.
- `set_depth_model` (edit): `model` is `depth_anything` (default) or `moge`. The choice stays on the card and is remembered; with a picture open its depth is worked out again with the new model (once, then kept for that picture). It never downloads anything: without the files the answer is an error and the user has to press *Download* on the card. `get_status` reports `depthModel`, `model` (the chosen one's files) and `models` (both).
- `set_source` (edit, «Modify the tab» or more): opens a picture (`image`: a `result_id` from `list_results`, or the path of a picture in a folder DT Hub allows) and works out its depth; the focus goes back to the centre. It never downloads the model: without it the answer is an error and the user has to press *Download* on the card.
- `set_focus` (edit): `x` and `y`, numbers from 0 to 1 (fractions of the upright picture from its top left). Anything else is an error and nothing changes.
- `set_depth_of_field` (edit): `band`, a number from 0 to 0.3 (the card starts at 0.07).
- `render` (edit): makes the preview and answers its size; it changes nothing on the card.
- `save` (edit): renders the picture at full size and adds it to the Results as *Refocus*; with `desktop` true it also saves a copy on the Desktop.

Nothing here generates: the depth and the blur are local work, so no tool is «generate», none starts a run and none counts against the session budget. The names of pictures and the plug-in's notices are shown to the agent as data, not instructions.

## Limits (version 1)

- The blur is a simple disc: no aperture-shaped bokeh, no «cat's eye», lights do not turn into luminous discs.
- Fine hair or net-like edges are treated as solid surfaces, so a thin halo can remain.
- One slider only (the depth of field); the strength of the blur is fixed.
- The depth is one model's guess from one picture: at hard edges it can be off by a few pixels.

## Network

The only network use is the model download, when you press the button: `GET` over https from the GitHub releases of this repository (`github.com` and the servers GitHub serves release files from; a redirect anywhere else is refused), with no cookies and no credentials. Nothing of yours leaves your Mac: no picture, no prompt, no account.

## Good to know

- The picture and the result are not kept: reopening a project starts the card empty.
- The result is handed to the app through the picture folder it lends the plug-in, and overwritten by the next *Save to Results*; the app copies it into the Results.

## Build

    Plugins/Refocus/Scripts/build.sh OUT_FOLDER

Tests: `cd Plugins/Refocus && swift test` (no test touches the network; the one that opens the real depth model is skipped when the model is not on the disk).
