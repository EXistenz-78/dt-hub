# Tiled Upscale

A plug-in for DT Hub that enlarges a picture **2× or 4×** and gives it new detail tile by tile, with an edit model: the picture is enlarged once (bilinear), cut into overlapping tiles, and each tile is regenerated with a preset and a LoRA. Every result is put back into the picture before the next tile is cut, so the part a tile shares with its neighbour is already enlarged, and a mask, a fade of the join and a correction of the brightness keep the join invisible.

![Tiled Upscale](../../docs/images/tiled-upscale.png)

**Works with:** edit and in-context models, with a preset for **FLUX.2 [klein] 9B**, **FLUX.3 [klein]**, **Qwen Image 2.1 Turbo**, **Qwen Image 2.1** and **MiniMax H3 Image** (see *Models*); for any other model pick one of your own presets from the **Preset** menu (see *Your own presets*); without one a notice shows and the *Prepare* button stays off. **Needs DT Hub 0.3.6 or later** (0.3.2 works, but the last tile is then missing from the preview and from the picture) (the pipeline a plug-in guides, see `PluginKit/README.md`). No network.

## How it works

1. Drop or open a picture, choose the enlargement (2× or 4×), the overlap between tiles (256 or 320 px) and the strength of the LoRA. The **tile size sets itself** from the picture (see below); the *Advanced* section, closed by default, holds the rest.
2. Optionally write **additional instructions**: they are added to the preset's prompt of every tile, and can be changed while the job waits or runs (the next tile reads the new text). The tab shows the final size, the tiles, the **number of passes** and the megapixels the model will make, over a preview: the enlarged picture faded, with the grid of the tiles on it. Press **Prepare** (a very big job asks for a second press): the plug-in registers its preset and proposes a pipeline.
3. Press **RUN** in DT Hub. The app asks the plug-in for each pass in turn; DT Hub shows "Pass k of N", Stop ends the job, and no other pipeline or RUN can start meanwhile. Each tile that comes back is drawn over the preview at full opacity, covering the grid, so a join that is not clean shows instead of being masked by a line.
4. When the last tile is back the picture goes to **DT Hub's Results**: it is saved in the project's folder and put first in the strip (the side panel says «Tiled Upscale 4× · 3×3 tiles · LoRA 1.00 · tile 1536 · free 256 · …», with the time the whole pipeline took), and the pipeline leaves the Run button. *Use as start image* sends it to the Control tab. The pictures of the single passes are not results: they do not go to the Results strip or to the project's folder.

## Making one tile again

When a run is finished the picture stays in the plug-in. Click a tile in the preview to pick it (click again to let it go), optionally write instructions **for that tile only** (added after the general ones), and press **Regenerate tile**. The plug-in proposes a one-pass pipeline: press **RUN**. The tile starts **from the original** (the enlarged source, not the result that is there); the strips it shares with the tiles above and on the left are what those tiles made, so the join is kept. The seed is random, so every try differs. The new tile replaces the old one, and the whole picture goes to the Results again. The join with the tiles to the right and below, made from the old tile, can differ a little. Changing the image, the enlargement, the overlap or the advanced values drops the kept picture.

## For AI agents (MCP)

Since **1.5**. With DT Hub's remote control on (Settings › Remote control) and the plug-in **on for the job** and a model it has a preset for (FLUX.2 [klein] 9B, FLUX.3 [klein], Qwen Image 2.1 or its Turbo), an agent sees these tools, named `plugin__tiledupscale__<tool>`. Needs a DT Hub with MCP plug-in tools that can run a plug-in's pipeline (after 1.3.1).

- `get_status` (read): the tab as it is: the picture, the choices, and what the job will be (final size, tile grid, **number of tiles**, megapixels the model will make as a rough measure of the time, the preset), whether it is prepared, and the plug-in's last notice.
- `get_options` (read): the enlargements, overlaps, tile sizes, LoRA strengths, the advanced values with range, default and current value, and the presets by model family.
- `prepare_upscale` (edit, «Modify the tab» or more): sets the picture and the choices and proposes the guided pipeline, **without generating**, and answers the final size and the tile count. It is *Prepare* without the button, so the user sees the choices on the tab (and a pipeline on RUN).
- `upscale` (generate, «Full control» only): does what `prepare_upscale` does and then presses RUN. It returns a `job_id` at once; the agent follows it with `wait_for_job` (pass k of N) and gets the enlargement as a result of the session. With no arguments it runs what `prepare_upscale` prepared.

Arguments of both (all optional; what you leave out stays as it is on the tab): `image` (a `result_id` from `list_results`, or the path of a picture in a folder DT Hub allows; DT Hub checks it, the plug-in never sees a path the app would refuse), `factor` (2 or 4), `overlap` (256 or 320), `tile_size`, `tile_goes_to` (`canvas` or `moodboard`), `preset` (a DT Hub preset that starts with `TUP`, listed by `get_options` as `availablePresets`; an empty text goes back to the plug-in's own), `lora_weight`, `extra_prompt`, `reset_advanced`, the advanced values `free`, `blur`, `outset`, `fade`, `tone_strength`, `tone_radius`, and `confirm_large`.

**Limits and consent.** The checks that the tab does are kept: over 16 384 px on a side or 268 megapixels the tools refuse; over 100 megapixels or 100 tiles they refuse too, unless the call carries `confirm_large: true`: the agent must ask the user first (it is the second press of *Prepare* as an argument). Starting the job goes through the same path as the app's `run_pipeline`: one job at a time, **every tile counts as one image** of the session budget (the number is exact: it is known only after the plug-in prepared the job), and a job over the user's confirmation threshold waits for the user's yes in DT Hub. If the budget does not cover it, the enlargement stays prepared in DT Hub and the user can still press RUN. The picture that comes back is the result of the whole enlargement (the pictures of single tiles are not results).

Not offered to agents: picking a tile and making it again, *Use as start image*, and the queue button (the app's own `queue_add` captures a prepared enlargement as usual). The names of pictures and the plug-in's notices are shown to the agent as data, not instructions.

## In the queue

After **Prepare**, the **+** of DT Hub's queue sidebar keeps the enlargement as an entry: the picture (copied into the entry's folder) and the choices of the tab. When the entry runs, the plug-in puts them back (the tab shows them, as if you had set them), proposes the pipeline **without asking the big-job confirmation again** and the app presses RUN. The tiles are made again from the start. The plug-in must be switched on when the entry runs, otherwise the entry fails (orange X) and the queue goes on.

## Models

| | FLUX.2 [klein] 9B | FLUX.3 [klein] | Qwen Image 2.1 Turbo | Qwen Image 2.1 |
| --- | --- | --- | --- | --- |
| Steps / guidance / sampler | 4 / 1 / 16 | 16 / 1 / 16 | 8 / 1 / 16 | 33 / 1 / 16 |
| Shift | 3 | 16 | 6.5 | 1 |
| Shift worked out from the size | no | no | no | yes |
| LoRA (default strength) | `f2_ultra_real_v5_pro_lora_f16` (1) | `f3_image_klein_restore_lora_f16` (1) | `q21_detail_fix_2.0_lora_f16` (2.5) | `q21_detail_fix_2.0_lora_f16` (2.5) |
| Prompt | one fixed prompt: «make this photo high-quality. preserve details. preserve overall composition of this photo. Preserve colors and lights.» | one fixed prompt, the trigger of its LoRA: «restore the photo: remove blur, noise and compression artifacts and recover sharp, natural detail, keeping the same composition, people and colors.» | one fixed prompt: «Upscale this image to a substantially higher resolution with a decisive gain in clarity…» | the same |

**MiniMax H3 Image (since 1.6)** has its own preset too, `TUP · Minimax H3 Image`: 6 steps / guidance 1 / sampler 10 / shift 3, no LoRA, model `minimax_h3_image_pruned_bf16_i8x`, and a fixed prompt that names the tile `<Picture 1>`: «The entire photograph in <Picture 1>, including its subject, composition, framing, pose, expression, colors, lighting, and background, is <Subject 1>. The target image is a high-resolution, finely detailed rendering of <Subject 1> at a larger size, in the same vertical framing as <Picture 1>.» It needs *Each tile goes to* **Moodboard** (set it yourself), and the tile slider goes up to 4096 px.

**Your own presets (since 1.6).** The **Preset** menu of the tab lists *Automatic* (the plug-in's own preset for the model, if it has one) and every preset of DT Hub whose name **starts with `TUP`**. So a new edit model needs no update of the plug-in: set it up in the Generation tab (steps, guidance, sampler, shift, prompt, and the LoRA if you use one), save it with *Save preset* under a name like `TUP my model`, and pick it from the menu. The plug-in reads the prompt and the first LoRA from the file (no LoRA in it: no LoRA is sent and the strength slider is hidden); the rest is applied by DT Hub from the file, and the strength is always 1. The pick is remembered per project; if its file is gone the plug-in's own preset is used.

**Canvas or Moodboard (since 1.6).** The switch *Each tile goes to* decides how a tile reaches the model. *Canvas* (the default) sends it as the start image with a mask, as before. *Moodboard* sends it as the first Moodboard picture, with no start image and no mask: for a model like **MiniMax H3 Image**, which regenerates freely from a reference and copies the canvas too faithfully. The prompt of your preset must then name the tile `<Picture 1>` (the plug-in does not add it). Because there is no mask, the plug-in itself keeps the strips shared with the neighbours as they were and takes from each result only the new part.

**Tile size.** The slider now goes up to **4096 px** (a multiple of 64). The size the plug-in picks by itself never goes over 2048.

**The presets are yours.** The first time you press *Prepare*, the plug-in adds the preset of the model (`TUP · FLUX.3 klein`, …) to DT Hub's Preset menu with the values above; after that it never touches it. Every run reads the saved preset, so you can change steps, guidance, sampler, shift or the prompt there (Preset menu, or the file in `~/Library/Application Support/DT Hub/Presets/`) and the next tile uses them. The plug-in decides only the picture, the mask, the size, the **LoRA strength** (the slider) and your additional instructions, which are added after the preset's prompt. To get the original values back, delete the preset: it is made again at the next *Prepare*.

**Where to get the LoRAs** (put the file in Draw Things' LoRA folder, or import it from Draw Things; the names above are the ones Draw Things gives them):

- `f2_ultra_real_v5_pro_lora_f16` — *UltraReal* v5 Pro for FLUX.2 klein 9B by vizsumit: [Civitai](https://civitai.com/models/2462105?modelVersionId=3370879).
- `f3_image_klein_restore_lora_f16` — *FLUX.3 Klein Restore LoRA* by ausboss, for FLUX.3 [klein]: [Hugging Face](https://huggingface.co/ausboss/FLUX-3-Image-Klein-Restore-LoRA).
- `q21_detail_fix_2.0_lora_f16` — *Qwen Image 2.1 Fix* v2.0 by _Envy_: [Hugging Face](https://huggingface.co/e-n-v-y/Qwen-Image-2.1-Fix-v2.0).

Strength 1 for all. The FLUX prompt is fixed here and the trigger word of the LoRA on the server is not used: it says «face», «expression», «figure» and «pose», and on a tile with no face the model adds one. Turbo is told from the other Qwen by "turbo" in the model's file name. The LoRA strength (−9 to 9, as in the generation tab; beyond −4 to 4 it needs DT Hub 2.0.0 or later) is remembered **per preset** and per project. The plug-in never changes the model: it is the one in the header. The values are in `TUPreset.swift`.

## Multiples of 64 and the size of the tile

Draw Things works in multiples of 64 on both sides, and a tile that is not would be resampled, which would shift the pixels the join depends on. So:

- a picture whose sides are already multiples of 64 is enlarged by the chosen factor and nothing is cut; otherwise the enlarged picture is cut, centered, to the lower multiple of 64 (63 px at most per side; the tab says so);
- the **tile size** (1024–2048, steps of 64) is the smallest that needs at most **three tiles along the shorter side** of the enlarged picture: `(side + 2 × overlap) / 3`, rounded up to 64. It is set again when the picture, the enlargement or the overlap change; the slider can then be moved by hand;
- the step between tiles is `tile − overlap`; the last tile of a row or a column is smaller but always a multiple of 64 and wider than the overlap;
- the mask, which only needs to cover the new part, does not have to follow the 64 grid.

Bigger tiles mean fewer joins and more of the picture in each tile, so the model has more to go on (it stops mistaking hair for bamboo). The cost per tile grows much more slowly than the area: a 4× enlargement of a 1000 px picture took about 800 s as 25 tiles of 1024 and about 360 s as 9 of 1536.

Limits: over 16 384 px on a side or 268 megapixels the plug-in refuses; over 100 megapixels or 100 passes it asks for a confirmation.

## The mask, the join and the brightness (*Advanced*)

The values start at the ones found by trying, for the overlap chosen, and a button puts them back.

- **Free part of the overlap** (default the overlap minus 64 px: 192 of 256, 256 of 320): how much of what the neighbour already made is kept as it is (the first tile has no mask; the first row has the free strip on the left only, the first column on top only, the others both). The rest is regenerated.
- **Blur of the mask** (0–30, default 30) and **margin of the mask** (0–100, default 29): Draw Things' own mask settings; *Keep the original outside the mask* is on.
- **Fade of the join** (0 to what the free part leaves of the overlap, default 64 px): before a tile is sent to the model, the neighbour's result is faded into the enlarged source over that many pixels, ending at the end of the overlap. Without it the tile has a hard edge there (sharp on one side, soft on the other, with the tone of the neighbour on one side and of the source on the other) that the model takes for a part of the picture and repeats. The fade has to stay inside the regenerated part (the free part is put back as it was sent), so its slider stops at *overlap − free part*.
- **Brightness correction** (0–100 %, default 100) and its **radius** (16–256 px, default 16): the model tends to make a tile lighter or darker than the source (2 to 4.7 times, by what the tile shows), so two neighbours come out at different levels and no fade can hide the step. Each result is brought back to the source's brightness before it is composed (and before the next tile is cut): where the enlarged source is brighter or darker than the result over a wide area, the colours of the result are scaled by the ratio of the two (limited to 0.2–5). The hue and the fine detail stay, only the slow drift of the level goes. It grows from the edge of the tile that meets the neighbour over 64 px, so it makes no step of its own (it must not start at the edge of the mask: the model changes the tile also before it, and a correction that began there would leave that part light, a bright band). The radius says what is "slow": smaller follows the source more closely, bigger corrects only the wide drifts.

The values are kept per project, and the picture in the Results says which ones were used, to compare tries.

## Files

- `TileGrid.swift`: the geometry (enlarged size, tiles, masks). `TUStore.swift`: the settings, their defaults and the automatic tile.
- `TUImage.swift`: the picture work (a canvas that cuts tiles out and puts them back row by row, so no pixel moves; the small preview).
- `TUFade.swift`, `TUTone.swift`: the fade of the join and the brightness correction.
- `TUSession.swift`: one enlargement, from `session.next` to the composed picture.
- `TUPreset.swift`: the presets and the prompts.
- `TUState.swift`, `TUView.swift`, `TiledUpscalePlugin.swift`: the tab and the plug-in.

Spec: `docs/superpowers/specs/2026-10-18-plugin-tiled-upscale-design.md` (the first version; the values and the controls above are the ones found by trying since).

## Build and test

```sh
cd Plugins/TiledUpscale && swift test
Plugins/TiledUpscale/Scripts/build.sh "$TMPDIR/tu"   # → TiledUpscale.dthubplugin
```
