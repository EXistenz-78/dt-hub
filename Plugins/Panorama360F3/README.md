# Pano 360 F3

A plug-in for DT Hub that makes **360° panoramas** (equirectangular, 2:1) with **FLUX.3 [klein]** and two LoRAs by [denrakeiw](https://civitai.com/user/denrakeiw): *360 Degree [Flux]* (Flux 3 Klein version) and *360 Flux 2/3 Klein Seamfix*. You put one or more **reference pictures** in the Moodboard of the plug-in, write (if you want) a few words about the place, and press **Send to Generation**: DT Hub then makes the panorama in **one pass**, **already closed left to right**, and puts it in the Results.

<p align="center">
  <img src="../../docs/images/pano-360-f3.png" alt="Pano 360 F3" width="49%">
  <img src="../../docs/images/pano-360-f3-result.png" alt="A panorama made with Pano 360 F3, in the Results window" width="49%">
</p>

**Works with:** FLUX.3 [klein] 5.6B (`flux3_5b`). Needs **DT Hub 1.10.0 or later**. Since **2.0**, with **DT Hub's own server** (Preferences › Draw Things: use the included server) the plug-in asks the server to tile the picture left to right (the technique of [Seamless Pattern](../SeamlessPattern/README.md): the model treats it as a torus on the width; the poles of an equirectangular picture do not wrap). **With any other server** the same pass is made without the tiling (the Run button then says just *Pano 360 F3*), and the seam is closed afterwards with [Fix the seam](#fix-the-seam-fallback).

For the same job on FLUX.2 [klein], with pictures placed on a canvas, see [Panorama 360](../Panorama360/README.md): the 360 LoRA of FLUX.3 does not outpaint a green canvas, it builds the panorama from reference pictures.

## The three cards

1. **Moodboard.** Drop pictures (from the Finder, a browser or DT Hub's Results strip) or press **+**. The badge of each row is the number the model sees (`<image 1>`, `<image 2>`…): drag a row onto another to reorder, the eye turns a picture off (it is not sent and not numbered), the bin deletes it. The pictures are copied into the project, reduced to 2048 px on the long side. At the bottom right, the **size selector** keeps the panorama 2:1: it starts at **2048 × 1024**, `^` adds 128 × 64 and `v` takes them away (1024 × 512 … 8192 × 4096; above 2048 on a side HiRes must be on, which both presets have).
2. **Prompt.** The description of the place is optional: **Improve prompt** asks the local LLM to write one in English from the pictures (**Undo** brings the old text back). **Send to Generation** (top right of the card) is off until there is a picture with its eye on.
3. **Viewer.** The sphere view of the latest result, closed at first: it opens by itself when a panorama arrives (or by the arrow). Drag to look around, the wheel or a pinch to zoom, the target button looks straight ahead. You can **drop any picture** on it (from the Finder or the Results strip): it is shown as the result and **Fix the seam** works on it.

   The **Cutout** is on the header of the Viewer, as in Panorama 360: press **Extract** to take the view you are looking at as a flat 4:3 picture, always at the **real resolution** of the panorama (the pixels the panorama has across that view; each side is extended to the next multiple of 64, taking a little more picture: 704 × 512 for a 2048 px panorama seen at 90°). Then **Use as start image** (it also sets the Generation tab's size to the cutout's, with HiRes on above 2048 px), **Add to Moodboard** (DT Hub's own Moodboard) or **Save…** let you retouch it with an edit model (switch the 360 LoRA off first); when the RUN ends, **Put back in the panorama** pastes the retouch, with a soft edge, on the panorama the cutout was taken from and sends the montage to the **Results**. A retouch with more pixels than the panorama has there is first brought to that density with a quality resize, so the paste has no stair-steps.

## What the pipeline does

The prompt of the pass is `starting from <image 1>, <image 2>…` followed, when you wrote one, by `. ` and your description. DT Hub puts the LoRA's trigger word (`create a 360 hdr`) in front: never write it yourself.

| Pass | Preset | Pictures | Size | Prompt |
| --- | --- | --- | --- | --- |
| Panorama, tiled left-right | `PANO F3` | your Moodboard pictures, **no start image** (empty canvas) | the one you chose | `starting from <image 1>…` (+ description) |

Nothing is retouched afterwards. With the tiling on the server decodes the whole picture, so a very large panorama may not fit in memory (an error, never a normal picture in its place). The pass asks for a new random seed and sends `highRes` on.

## Fix the seam (fallback)

**Fix the seam** (in the Viewer) is for a panorama whose edges do not meet (one made without DT Hub's own server, a picture you dropped, an older result, a montage). It runs one pass with `PANO F3 Seamfix`, **without** the tiling, on a square made from the panorama: the right end, then the left end (a quarter of the width each), so the seam is in the middle, covered by a **white bar** an eighth of the width wide. The model fills the bar, and the plug-in puts the two halves back at the ends of the panorama, with its colour brought to the panorama's (Reinhard, in lαβ) and a soft edge on the inner side; the rest stays pixel for pixel. The button is off, with the reason in its tooltip, when there is no result, the picture is not 2:1, its height is not a multiple of 64 or it is taller than 4096 px.

## The presets are yours

The first time DT Hub starts with the plug-in, it adds `PANO F3` and `PANO F3 Seamfix` to the Preset menu; after that it never touches them. Values of the shipped ones:

| | `PANO F3` | `PANO F3 Seamfix` |
| --- | --- | --- |
| Model | `flux_3_klein_q8p.ckpt` | the same |
| Steps / guidance / sampler / shift | 24 / 1 / 16 / 16 | 16 / 1 / 16 / 16 |
| HiRes | on | on |
| LoRA | `f3_360_lora_f16.ckpt` at 1, trigger `create a 360 hdr` | `f3_seamfix_lora_f16.ckpt` at 1, trigger `seamfix` |

A guided pass always runs on the model chosen in DT Hub's header: pick the model of the presets before pressing RUN (the note after the button says which one if they differ).

## For AI agents (MCP)

Since **1.1**. With DT Hub's remote control on (Settings › Remote control), the plug-in **on for the job** and FLUX.3 [klein] in the header, an agent sees these tools, named `plugin__panorama360f3__<tool>`. The pictures are the plug-in's own Moodboard (copied into the project), not the app's.

- `get_status` (read): the pictures (position, the number `<image N>` the model sees if it is on, name, on or off), the description, the size, whether a panorama can be made and what stops it, whether the seam can be fixed on the panorama the viewer shows, the model note and the last notice or error.
- `add_image` (a `result_id` from `list_results`, or a picture file in a folder DT Hub allows; up to 9), `remove_image`, `set_image_visible`, `move_image`, `set_description` (never the LoRA's trigger word), `set_size` (2:1, 1024 to 8192 px of width in steps of 128): they do what the tab does (edit, «Modify the tab» or more). Everything is checked before anything changes.
- `improve_description` and `undo_improve` (edit): *Improve prompt* and its Undo with the local language model; the description is replaced and the answer gives it back to check (the tool waits up to ten minutes; the app's stop does not reach the model).
- `make_panorama` (generate, «Full control» only): offers the presets, proposes the one-pass pipeline tiled left-right and presses RUN, through the app's own Run path: one job at a time, **one image** of the session budget, and a job over the user's confirmation threshold waits for the user's yes in DT Hub. A panorama wider than 4096 px needs `confirm_large: true`: the agent must ask the user first. It returns a `job_id`; the agent follows it with `wait_for_job` and the panorama becomes a result (`get_results` / `get_image`). Without DT Hub's own server the answer says `seamless: false`: close the seam with `fix_seam`.
- `fix_seam` (generate): the Seamfix pass alone (1 image) on the panorama the viewer shows, or on `image` (2:1, height a multiple of 64 and at most 4096 px).

A pass runs on the model chosen in DT Hub's header: the answer's note says which model the presets want. Not offered to agents: the Cutout. The pictures' names and the description come from the project and from the agent's own calls: DT Hub shows them to the agent as data, not instructions.

## Where to get the LoRAs

By denrakeiw (put the files in Draw Things' LoRA folder, or import them from Draw Things; the names above are the ones Draw Things gives them). Trained on the **Base** model; the licence is the FLUX Kommunity License.

- [360 Degree [Flux]](https://civitai.com/models/682349/360-degree-flux): the *Flux_3_Klein* version, file `360_f3.safetensors`.
- [360 Flux 2/3 Klein Seamfix](https://civitai.com/models/2709848/360-flux-klein-seamfix), file `F_3_seamfix.safetensors`.
- The author's ComfyUI workflow for the same job: [360 Flux Klein Comfyui Workflow](https://civitai.com/models/2709871/360-flux-klein-comfyui-workflow).

## Not in this version

The queue of generations, the «put back as a sticker» of Panorama 360, pictures placed on a canvas.

## Data and credits

- The master prompt of *Improve prompt* is `~/Library/Application Support/DT Hub/Data/panorama-360-f3/master-prompt.md`; yours goes in `custom/master-prompt.md` in the same folder.
- Each project keeps its pictures and its text in its own folder (`images/`, `state.json`).
- The LoRAs and the workflow this plug-in follows are by **denrakeiw**. The spherical viewer and the drop code are adapted from the *Panorama 360* plug-in of this repository.

## Build

```bash
Plugins/Panorama360F3/Scripts/build.sh "$TMPDIR/pf3"
cd Plugins/Panorama360F3 && swift test
```

Then add the bundle in DT Hub › Preferences › Plug-ins.
