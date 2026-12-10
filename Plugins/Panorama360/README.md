# Panorama 360

A plug-in for DT Hub that makes **360° panoramas** (equirectangular, 2:1) with the *360 ERP outpaint* LoRA of FLUX.2 [klein]. You place pictures («stickers») on a canvas that shows the whole sphere unrolled, write a few words about the place, and press **Send to Generation**: the plug-in sends the canvas, with the stickers drawn on green, as the start image, and the model fills the green with the rest of the panorama.

<p align="center">
  <img src="../../docs/images/panorama-360.png" alt="Panorama 360: the canvas" width="49%">
  <img src="../../docs/images/panorama-360-sphere.png" alt="Panorama 360: the sphere view" width="49%">
</p>

**Works with:** FLUX.2 [klein] 9B and 4B, **Base** models only. Needs DT Hub 1.10.0 or later. Since **2.0**, with **DT Hub's own server** (Preferences › Draw Things: use the included server) the panorama comes out with its seam already closed, because the plug-in asks the server to tile the picture left to right. **With any other server** it works as before, without the tiling: *Send to Generation* only fills the Generation tab, you press RUN and then close the seam with [Fix the seam](#closing-the-seam). With a start image and guidance above 1, as here, the server also needs the [FLUX.2 reference fix](../../Server/README.md).

## How it works

1. **Canvas.** The picture is 2:1 and 360° wide, on `#00ff00`: **2048 × 1024** unless you change it with the size selector next to *Normal / Fast* (1024 × 512 … 8192 × 4096 in steps of 128 × 64; the size is saved with the project). Drop pictures on it (from the Finder, from a browser, or from DT Hub's Results strip: every file becomes a sticker), or press **+**. The left and right edges are the same place: a sticker that crosses the edge comes back on the other side.
2. **Stickers.** Drag one to move it, a corner to make it bigger or smaller (that changes its field of view), the round handle to turn it (Shift snaps to 45°). The arrow keys move it by 1° (Shift 5°), ⌫ deletes it, ⌘D duplicates it. The **Stickers** card lists them: drag a row to set the order of the layers (the top row is on top); its eye shows or hides a sticker and its numbers are: yaw (0 is straight ahead, positive to the right), pitch (positive is up), rotation, field of view and opacity.
3. **The size of a sticker is an angle.** A photo that carries its focal length in the EXIF data (the 35 mm equivalent, which already includes the size of the sensor) starts at the angle it really covers, so photos taken with different lenses keep their scale. Without it, or when the photo has been cropped, it starts at 60°; you can change it.
4. **Prompt.** Describe the place (light, season, style). **Improve prompt** asks the local LLM to rewrite it as a short English description (the canvas goes along as a full-size picture, so the LLM describes what must complete the parts that are not green; your text is then only a guide and the field may even be empty), **Undo** brings the old text back. The LoRA's own trigger phrase («fill the green spaces…») is added by DT Hub in front of the prompt: never write it yourself.
5. **Normal / Fast.** Normal uses the preset `PAN · 360 ERP` (the base model alone); Fast uses `PAN · 360 ERP Fast` (the same, with the KV refiner).
6. **Send to Generation** applies the preset, puts the canvas as the start image (strength 1) with its size, and proposes a pipeline of one step, *Panorama 360 · Seamless*: the same canvas and your description, **tiled left-right** (the technique of [Seamless Pattern](../SeamlessPattern/README.md); the poles of an equirectangular picture do not wrap). Press RUN in DT Hub, as many times as you like; a second **Send** replaces the canvas the pipeline reads. Without DT Hub's own server there is no pipeline: the tab is filled, the RUN is the plain one and a notice points to *Fix the seam*.

2048 × 1024 is the size to start from: at 1024 × 512 the sky holds but water and ground come out streaky. With the tiling on the server decodes the whole picture, so a very large panorama may not fit in memory.

## Looking around: the sphere view

**View** at the top of the card chooses **Plane** (the unrolled canvas above) or **Sphere**: you stand in the centre and look outwards. In the sphere view the picture is 4:3, and **Canvas | Result** (next to the **Plane | Sphere** choice, in the row above the view) says what you look at. The buttons sit on the corners of the view: **+** (add pictures) bottom left, the bin (delete all the stickers) bottom right and, in the sphere view, the crosshair top right:

- **Canvas** is your stickers on green. You can edit them from inside: drag one to move it, a corner to scale it, the round handle to turn it, exactly as on the plane. Drag the empty view to look around, the wheel or a pinch to zoom (the field of view goes from 20° to 160°), the crosshair button looks straight ahead again.
- **Result** is the picture the last RUN made, shown as a panorama, for looking only (no handles, `+` and the bin are off). It updates by itself when a RUN ends. It is off until the project has a result.
  You can also **drop any picture** (from the Finder, or from DT Hub's Results strip) on the view: it is shown as the result, and Cutout and *Fix the seam* work on it. It stays until the app tells about a newer result or you open another project. A file that cannot be read says so and changes nothing.

The view, the source and where you look are saved with the project.

## Cutout: take a piece, retouch it, put it back

In the sphere view the **Cutout** panel takes what you see as a flat 4:3 picture (**Extract**). The cutout is always taken at the **real resolution of the panorama**, with no setting: the view covers W · tan(FOV/2) / π pixels of a panorama W pixels wide (the result is read again from its file at its own size when that is wider than 4096 px; the canvas counts at the size you chose). Each side is **extended** to the next multiple of 64 and the field of view widens by the same ratio, so you get a little more picture and nothing is stretched: 2048 px seen at 90° gives 704 × 512 (94.4°), 4096 px gives 1344 × 1024 (91.7°). Below 512 × 384 or above 4096 × 3072 the size stops there and the field of view stays the one you see. Then:

1. **Use as start image** (it also sets the size of the Generation tab to the cutout's, with HiRes (beta) on when a side is above 2048) or **Add to Moodboard** send the picture to the Generation tab, so you can retouch it with an edit model; **Save…** writes a PNG.
2. Run the retouch. Before you do, **switch the 360 LoRA off** (and pick another preset): the last «Send to Generation» left it on the tab, and its trigger phrase would be put in front of your prompt. The model must keep the framing and the size. When the RUN ends its result is the retouch, and two buttons come on:
   - **Put back as a sticker** places it on the canvas exactly where the cutout was taken (same yaw, pitch and angle), so **Send to Generation** can redraw the panorama around it.
   - **Put back in the panorama** pastes it, with a soft edge, on the panorama (a retouch with more pixels than the panorama has in that spot is first brought down with a quality resize, so the paste is not stair-stepped) the cutout was taken from and sends the new panorama to DT Hub's **Results** (it becomes the latest result; the source **Result** shows it). Nothing else is generated.
3. Both buttons stay on for the same retouch until you extract again. If one is off, its tooltip says why: no cutout yet, no retouch yet, the retouch is not 4:3, its file cannot be read, or (for the panorama) there was no result when the cutout was taken.

## Closing the seam

Since 2.0 a panorama made from the canvas is already closed. **Fix the seam** stays for the others (a picture you dropped, an older result, a montage), and as a fallback; it does not use the tiling.

The left and the right edge of a panorama are the same place, and the model does not always make them meet. In the sphere view with the **Result** as the source, **Fix the seam** (Correggi giunzione) closes it:

1. The plug-in rolls the latest result by half its width, so the seam is in the middle, and paints a **green stripe** over it, as tall as the picture and **an eighth of its width** wide (256 px on a 2048 px panorama).
2. It proposes a one-pass pipeline to DT Hub ("Run · 1 pass") with the preset **`PAN · 360 ERP Fast`** and the whole panorama, stripe included, as the start image, with no mask: the 360 LoRA of the preset fills the green, as it does when you send the canvas. Press RUN. The preset is yours (model, LoRA, steps, refiner, **HiRes (beta)**, which both panorama presets have on so that a panorama of more than 2048 px, an upscaled one, is not cut to 2048 by Draw Things); the prompt is the description of the place you wrote in the card (empty if none). A plug-in cannot change the model: DT Hub uses the one chosen in its header, so pick the model your preset was saved with before pressing RUN (if they differ, the notice after the button says which one).
3. When the RUN ends the plug-in takes only the **central quarter of the width** of what the model made (twice the green, so the soft edge falls on picture the model kept) and pastes it into the original panorama with a soft edge, matching its **colour** to the panorama's on the two sides of the band, channel by channel (a band the model made paler or less saturated than the sky around it comes back to the sky's colours, not only to its brightness); everything else stays pixel for pixel as it was. It rolls the panorama back and sends it to the **Results**. The picture the model made is not saved.

The button is off, with the reason in its tooltip, when there is no result, the result is not 2:1, its sides are not both multiples of 64 (the whole picture is the pass) or it would pass 8192 px on a side. The pass is as big as the panorama, so DT Hub refuses it when it is bigger than the model takes (HiRes on in the Generation tab allows up to 8192). The name of the preset and the fractions of the green and of the band are constants at the top of `PSSeam.swift`.

**In the queue.** With the correction prepared, the **+** of DT Hub's queue sidebar keeps it as an entry: the panorama it was made from (the one at the time of the click, even if a newer result has arrived) is copied into the entry's folder. When the entry runs the plug-in makes the correction again from that copy, without touching the result shown in the tab, and DT Hub presses RUN. The plug-in must be switched on at that moment, otherwise the entry fails (orange X) and the queue goes on.

## For AI agents (MCP)

Since **1.5**. With DT Hub's remote control on (Settings › Remote control), the plug-in **on for the job** and a FLUX.2 [klein] model in the header, an agent sees these tools, named `plugin__panorama360__<tool>`. They need a project to be open in DT Hub (the stickers' pictures are copied into it).

- `get_status` (read): the stickers in layer order (1 = the bottom one: name, yaw, pitch, rotation, fov, opacity, visible), the description, the mode, the model in the header (and whether it is a Base one), whether the canvas can be sent, the newest result and whether its seam can be fixed (and why not).
- `add_sticker`, `set_sticker`, `remove_sticker`, `clear_stickers`, `set_description`, `set_size` (edit, «Modify the tab» or more): they do what the tab does. `add_sticker` takes `image` (a `result_id` from `list_results`, or a picture file in a folder DT Hub allows; DT Hub checks it) and, optionally, `yaw`, `pitch`, `rotation`, `fov` (the horizontal field of view, 5–170°) and `opacity`; `set_sticker` changes one by its layer number (and `visible`, `layer`); `set_description` writes the description and/or the mode (`normal` or `fast`); `set_size` takes the width of the panorama (2:1, 1024 to 8192 in steps of 128). Every value is checked before anything changes.
- `improve_description` and `undo_improve` (edit): *Improve prompt* and Undo. The local language model rewrites the description, looking at the canvas (seconds to minutes, no image of the budget; the tool waits up to ten minutes); the answer gives the new text as data.
- `send_panorama` (edit): **Send to Generation**: the preset of the mode, the canvas as the start image at the chosen size and the pipeline *Panorama 360 · Seamless* go to the Generation tab. **It does not generate**: the app's own `run_pipeline` makes the panorama (one image, through the usual path with the session budget and the user's confirmation threshold; the plain `run` is refused while a pipeline is selected). Without DT Hub's own server the answer says `seamless: false`: use the plain `run`, then `fix_seam`.
- `fix_seam` (generate, «Full control» only): *Fix the seam* and RUN in one call. It proposes the guided one-pass pipeline and returns a `job_id` for `wait_for_job`; when the pass ends the corrected panorama goes to the Results (`get_results` / `get_image`). One pass is one image of the budget. The model in the header must be the one of the preset `PAN · 360 ERP Fast` (the answer says which, and `set_model` sets it); `get_status` says why the seam cannot be fixed (no result, not 2:1, sides not multiples of 64, too big).

Not offered to agents: the sphere view, the Cutout and putting a retouch back, and the queue button (the app's own `queue_add` captures a prepared seam correction as usual). Picture names, the description and the plug-in's notices are shown to the agent as data, not instructions.

## The presets are yours

The first time DT Hub starts with the plug-in, it adds `PAN · 360 ERP` and `PAN · 360 ERP Fast` to the Preset menu. After that it never touches them: change them as you like (the 4B model and its LoRA, other quantisations, other steps). Values of the shipped ones:

| | `PAN · 360 ERP` | `PAN · 360 ERP Fast` |
| --- | --- | --- |
| Model | `flux_2_klein_base_9b_i8x.ckpt` | the same |
| Refiner | none | `flux_2_klein_9b_kv_i8x.ckpt`, from 0.25 |
| Steps | 30 | 16 |
| Guidance / sampler / shift | 4 / 16 / 3 (shift worked out from the size) | the same |
| LoRA | `f2_360_erp_outpaint_lora_v1_lora_f16.ckpt` at 1 | the same |

If the preset's model or LoRA is not installed, the plug-in shows what DT Hub says. If a model that is not a Base one ends up selected, a warning says that the LoRA works only with Base models.

## Credits

The idea, the LoRA and the workflow come from **nomadoor**: this plug-in is the DT Hub counterpart of the [ComfyUI-Panorama-Stickers](https://github.com/nomadoor/ComfyUI-Panorama-Stickers) custom nodes (stickers on an equirectangular canvas, a sphere viewer, the LoRA's outpaint). The author's notes on the workflow and the LoRA are on [comfyui.nomadoor.net](https://comfyui.nomadoor.net/en/notes/panorama-stickers/).

## Where to get the LoRA

By [nomadoor](https://huggingface.co/nomadoor), one for each size (put the file in Draw Things' LoRA folder, or import it from Draw Things; the name above is the one Draw Things gives it):

- FLUX.2 [klein] **9B** Base: [Hugging Face](https://huggingface.co/nomadoor/flux-2-klein-9B-360-erp-outpaint-lora). The licence follows the base model: the FLUX non-commercial licence v2.1.
- FLUX.2 [klein] **4B** Base: [Hugging Face](https://huggingface.co/nomadoor/flux-2-klein-4B-360-erp-outpaint-lora). Apache-2.0 in the model's metadata; the card asks to follow the licence of the base model.

Use the **Base** models (`flux_2_klein_base_9b…`, `flux_2_klein_base_4b…`), not the distilled ones: the LoRA hardly works with those.

## Data and credits

- The master prompt of *Improve prompt* is `~/Library/Application Support/DT Hub/Data/panorama-360/master-prompt.md`; yours goes in `custom/master-prompt.md` in the same folder.
- Each project keeps its stickers (the pictures are copied into the project, reduced to 2048 px on the long side) and its text in its own folder.
- The idea and the maths of placing pictures on the sphere come from [ComfyUI-Panorama-Stickers](https://github.com/nomadoor/ComfyUI-Panorama-Stickers) by nomadoor (MIT); the plug-in is a new implementation in Swift and Metal.

## Build

```bash
Plugins/Panorama360/Scripts/build.sh "$TMPDIR/p360"
cd Plugins/Panorama360 && swift test
```

Then add the bundle in DT Hub › Preferences › Plug-ins.
