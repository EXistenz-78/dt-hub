# DT Hub plug-ins

Eighteen plug-ins ship in this repository. Each is a Swift package of its own, with its own tests and its own README. Prompt Master, Prompt Master I4, Sphere Light, Batch plus, AI Assistant, Qwen 2.1 Inpainting, Depth & Pose, Tiled Upscale, Prompt Master F3, Panorama 360, Flux3 Editing, Prompt Master MOSS, Prompt Master Ming and Seamless Pattern keep their state per project.
A plug-in only works with the model families it was made for (Depth & Pose, with edit and in-context models): on any other model it is **switched off and its tab is hidden**,
so the tab bar only ever shows what can be used with the model you picked.

| Plug-in | Works with | What it does |
| --- | --- | --- |
| **[Prompt Master](PromptMaster/README.md)** | FLUX.1, FLUX.2 (dev, klein 9B, klein 4B), Krea 2, Qwen Image, Qwen Image 2.1, Z Image, Stable Diffusion XL (and Pony / Illustrious), Stable Diffusion 1.5, ERNIE-Image, HiDream-I1, Anima (Cosmos 2.5): **13 families** | A database of 875 curated terms (8 groups, 40 categories: photography, light, colour, style, matter) that you pick with checkboxes, plus a free description in any language. *Write prompt* sends everything to the app's local LLM together with the prompt of the selected model family (DT Hub's own Family prompt: needs DT Hub 0.1.9 or later), and the English prompt that comes back is written into the Generation tab (and into the negative prompt, for families that read one). Includes Shuffle and Shuffle scene. Since 1.5 an MCP agent can set the brief, write the prompt and apply the suggested format with the plug-in's tools; the language model follows the assignment in Preferences › LLM. |
| **[Prompt Master I4](PromptMasterI4/README.md)** | **Ideogram 4** only | Composes the fixed-order JSON caption the model was trained on. Pick terms from the database, write the texts, and place objects and lettering on a canvas with their boxes and colours; the JSON is previewed live, and the LLM can write the descriptions for you. Since 1.6 it also imports the JSON caption of the Generation prompt back into the tab. Since 1.4 an MCP agent can set the brief, write and send with the plug-in's tools, and the language model follows the assignment in Preferences › LLM. |
| **[Prompt Master F3](PromptMasterF3/README.md)** | **FLUX.3 [klein] 5.6B** | Composes the structured prompt of FLUX.3: a description of the scene, a composition sentence that names the elements with `<id>` placeholders, and the JSON list of their boxes (`[top, left, bottom, right]` on a 0–1000 grid) and descriptions. Writing an `<id>` creates its box and card; the canvas has the proportions of the Generation; the LLM can write the texts without touching the placeholders. Since 1.2 an MCP agent can set the brief, write and send with the plug-in's tools, and the language model follows the assignment in Preferences › LLM. |
| **[Sphere Light Reference](SphereLight/README.md)** | The **FLUX.2 [klein]** family (**9B** recommended, better results; 4B works too), with the [Sun Direction LoRA](https://huggingface.co/eric-venti-seeds/Sun-Direction-Lora-Flux2Klein9B) | Place lights on a sphere, render it (CPU ray tracing) and send it to Draw Things so the light, the colours and the sun direction of an image match the sphere. **Multiple and coloured lights are exclusive to this plug-in**: it pushes the LoRA beyond its original limits. Since 1.2 an MCP agent can place the lights and match the light of a picture to the sphere with the plug-in's tools (every pass counts against the session budget). |
| **[Character Sheet](CharacterSheet/README.md)** | **Qwen Image 2.1** only | Prepares a character design sheet from one picture: a base sheet (views, poses, silhouettes, expressions, details), a 4×3 expressions sheet or a 5×2 poses sheet. The picture goes to the Moodboard, the canvas is set and the prompt is written, either from a static prompt or by a local vision model (Qwen3-VL, or Qwen's PE I2I prompt enhancer). Since 1.3 an MCP agent can prepare a sheet with the plug-in's tools (it never generates: the app's own run does). **Based on [NeuroContent's workflow](https://civitai.com/models/2960750/qwen-image-21-character-design-sheet-maker-workflow?modelVersionId=3377047).** |
| **[Batch plus](BatchPlus/README.md)** | **All families** | Prepares a series of consecutive RUNs and sends it as a pipeline: either numeric parameters that grow by an increment (steps, guidance, shift, CFG-Zero\* initial steps, seed, LoRA weights, varying together), with a sampler, a scheduler and extra LoRAs of its own for each pass if wanted, or a prompt with lists of terms, taken in order, shuffled or (since 1.4) in all their combinations. Since 1.2 an MCP agent can define and start a series with the plug-in's tools (every pass counts against the session budget). |
| **[AI Assistant](AIAssistant/README.md)** | **All families** | Chat with a local LLM about the prompt and the settings; it can describe the start image and the Moodboard pictures. With the `<DO IT>` command it writes the prompt, the parameters, the strength or a pipeline into the Generation tab (you always press Run yourself). Chats are kept per project. Needs DT Hub 0.1.6 or later. |
| **[Qwen 2.1 Inpainting](QwenInpainting/README.md)** | **Qwen Image 2.1** only | Draw boxes, circles, arrows and sketches in nine colours on the start image and write what to change for each colour and tool; it sends the drawing to the Brush layer and writes the prompt, directly or through Qwen's PE I2I. Needs DT Hub 0.1.7 or later (0.9.0 to draw on the picture as framed in Canvas: zoom and rotation). Since 1.3 an MCP agent can draw the marks (as fractions of the picture), write the cards' texts and send the drawing with the plug-in's tools; the app's own run generates. |
| **[LoRA Advisor](LoRAAdvisor/README.md)** | **All families** (DT Hub 0.2.2 or later) | A visual list of your LoRAs with a thumbnail and notes each, filled in from the LoRA's page on Civitai or Hugging Face (found by name, chosen among candidates, or from a link you paste) and summarised by the local LLM; and the LLM's advice on which LoRAs of the current model's family suit a prompt or a request. Since 1.7 it also sorts LoRAs by category (character, style, slider, edit, turbo), keeps recommended steps/guidance/shift for turbo LoRAs, has the LLM read the whole page and propose trigger changes you confirm; an MCP agent can read the list (model family, Min/Base/Max, summary, page link, category, turbo values) and change notes, weights, category, turbo values and trigger with the plug-in's tools. It uses the network, only when you press its buttons. |
| **[Depth & Pose](DepthPose/README.md)** | **Edit and in-context models** (FLUX.2, Qwen Image 2.1, Qwen Image Edit, FLUX.1 Kontext…) | A depth map ([Depth Anything 3](https://github.com/ByteDance-Seed/Depth-Anything-3) Mono Large or, since 1.3, [MoGe-3](https://github.com/microsoft/MoGe)), a DWPose-style skeleton (body, face and hands, [DWPose-L](https://github.com/IDEA-Research/DWPose)) and, since 1.3, a normal map (MoGe-3) from one picture, all in Core ML, sent to the Moodboard as a reference or saved on your Desktop. Since 1.1 an MCP agent can make the maps and send them to the Moodboard with the plug-in's tools. The three models (about 670 MB, Apache-2.0; about 64 MB, Apache-2.0; about 660 MB, CC BY-NC-SA 4.0, non-commercial use only) are downloaded once each, when you press their buttons, from this repository's releases; that is its only use of the network. |
| **[Tiled Upscale](TiledUpscale/README.md)** | **Edit models: FLUX.2 [klein] 9B, FLUX.3 [klein], Qwen Image 2.1 and its Turbo, MiniMax H3 Image; any other with your own `TUP` preset** | Enlarges a picture 2× or 4× tile by tile: each overlapping tile is regenerated with a preset and a LoRA ([UltraReal v5 Pro](https://civitai.com/models/2462105?modelVersionId=3370879) for FLUX.2 klein 9B, [Qwen Image 2.1 Fix v2.0](https://huggingface.co/e-n-v-y/Qwen-Image-2.1-Fix-v2.0) for Qwen, [FLUX.3 Klein Restore LoRA](https://huggingface.co/ausboss/FLUX-3-Image-Klein-Restore-LoRA) for FLUX.3) and put back before the next, with a mask, a fade of the join and a correction of the brightness so the joins do not show. The tile size sets itself (at most three tiles along the short side), the result goes to the Results, and any tile can be picked in the preview and made again from the original, with its own instructions. Additional instructions can be added to the prompt. Sizes are kept in multiples of 64. Since 1.5 an MCP agent can prepare and run an enlargement with the plug-in's tools (every tile counts against the session budget). Needs DT Hub 0.3.6 or later. The presets are yours: the plug-in reads the saved `TUP · …` preset. |
| **[Panorama 360](Panorama360/README.md)** | **FLUX.2 [klein] 9B and 4B, Base models**; needs DT Hub 1.10.0 or later | Makes 360° panoramas with nomadoor's *360 ERP outpaint* LoRA ([9B](https://huggingface.co/nomadoor/flux-2-klein-9B-360-erp-outpaint-lora), [4B](https://huggingface.co/nomadoor/flux-2-klein-4B-360-erp-outpaint-lora)), inspired by the [ComfyUI-Panorama-Stickers](https://github.com/nomadoor/ComfyUI-Panorama-Stickers) custom nodes: place pictures on a canvas that shows the whole sphere (a photo's EXIF focal length sets its angle), look at the canvas or at the result from inside the sphere, write the place, and send the canvas (2048 × 1024, or the size you pick) as the start image with the LoRA's preset (normal, or fast with a refiner). DT Hub's own server tiles it left to right, so the panorama comes out with its seam closed (with another server, close it with the button). A Cutout takes a view, you retouch it, and it goes back as a sticker or into the panorama. One button closes the seam between the two edges of any other result. Since 1.5 an MCP agent can place the stickers, write the description, send the canvas and close the seam with the plug-in's tools (the seam pass counts against the session budget). The LoRA's download links are in its README. |
| **[Pano 360 F3](Panorama360F3/README.md)** | **FLUX.3 [klein] 5.6B**; needs DT Hub 1.10.0 or later | Makes 360° panoramas with FLUX.3 and denrakeiw's *360* and *Seamfix* LoRAs: put reference pictures in the Moodboard, write a few words, press **Send to Generation** and RUN: one pass makes the panorama, with its seam already closed when DT Hub's own server tiles it left to right. A spherical viewer shows the result and **Fix the seam** closes it otherwise. Since 1.1 an MCP agent can manage the plug-in's pictures and description and make a panorama or fix a seam with the plug-in's tools (every pass counts against the session budget). |
| **[Flux3 Editing](Flux3Editing/README.md)** | **FLUX.3 [klein] 5.6B**; needs DT Hub 0.4.0 or later (0.9.0 for the picture as framed in Canvas: zoom and rotation) | Builds the editing prompt of FLUX.3 with reference pictures: draw a box on an object of a Moodboard picture and its pair on the start image, or draw boxes on the start image to add, keep, move or remove something. The start image is shown as the output canvas, placed as in the Control tab; the pairs have their own colours, the LLM can write the texts without touching the placeholders. Since 1.3 an MCP agent can draw the boxes (as numbers on the 0–1000 grid), write and improve the text and send the prompt with the plug-in's tools; the app's own run generates. |
| **[Prompt Master MOSS](PromptMasterMOSS/README.md)** | **MOSS Image** (Base and SFT) | Builds the JSON layout prompt of MOSS Image: a summary (description, `meta`, `canvas`, palette) and a list of items with a type (object, character, text, panel, subject), a caption and a box, in pixels from the centre of the picture. Draw the boxes on a canvas, pick terms from the database, and let the LLM write the texts in English; the negative terms go to the negative field. The boxes are stored as fractions of the canvas and converted with the Generation size when you press Send. Since 1.1 an MCP agent can set the brief, write and send with the plug-in's tools, and the language model follows the assignment in Preferences › LLM. |
| **[Prompt Master Ming](PromptMasterMing/README.md)** | **Ming-Image 0.1 Design** | Builds the structured JSON design prompt of Ming-Image: `canvas_settings` (aspect ratio, ambient lighting, image style) and the layers from the background to the front, each with a description, a box (`cx, cy, w, h` as fractions), its hierarchy and relation and its colours; text layers keep their exact words. Draw the boxes on a canvas, pick terms, let the LLM compose the whole layout from an idea (with DT Hub's Ming Family prompt) or rewrite the texts in English. It **imports the Ming JSON already in the Generation prompt** as boxes and cards, texts included, and sets the Generation size to its aspect ratio. The syntax follows NidAll's [Ming Image Prompt Builder](https://github.com/NidAll/comfyui-ming-image-prompt-builder) for ComfyUI. An MCP agent can set the brief, edit the layers, import, compose, write and send with the plug-in's tools. |
| **[Seamless Pattern](SeamlessPattern/README.md)** | **Krea 2, Z-Image, FLUX.2 [klein] 9B and 4B, FLUX.3 [klein] 5.6B**, with DT Hub's own server | Makes images that repeat without a seam, in one or both directions: the server treats the picture as a torus, so the join is exact and nothing is retouched. The tab proposes the one-step pipeline *Run · Seamless* (prompt, size and LoRAs stay yours), shows the result tiled (2×2, 3×3, offset) and checks the seam of each direction (PASS / WARN / FAIL). An MCP agent can set the mode, prepare or stop the pipeline and check the seam of any result with the plug-in's tools. |
| **[Refocus](Refocus/README.md)** | **every model** (it does not generate) | Changes where a picture is in focus after the fact: drop a picture, click what must stay sharp, and shape two curves (the depth map, and how much each of 64 levels is blurred). A lens group gives the blur a polygonal diaphragm, «cat's eye» and shining lights. Depth Anything 3 (the same model file as Depth & Pose) gives the distances, a Metal shader blurs by distance, in linear light; the result is saved at the picture's own size to the Results or the Desktop. An MCP agent can open a picture, set the focus, the two curves and the lens and save, with the plug-in's tools. |

<p align="center">
  <img src="../docs/images/prompt-master.png" alt="Prompt Master" width="24%">
  <img src="../docs/images/prompt-master-i4.png" alt="Prompt Master I4" width="24%">
  <img src="../docs/images/prompt-master-f3.png" alt="Prompt Master F3" width="24%">
  <img src="../docs/images/prompt-master-moss.png" alt="Prompt Master MOSS" width="24%">
</p>

<p align="center">
  <img src="../docs/images/sphere-light.png" alt="Sphere Light Reference" width="24%">
  <img src="../docs/images/character-sheet.png" alt="Character Sheet" width="24%">
  <img src="../docs/images/batch-plus.png" alt="Batch plus" width="24%">
  <img src="../docs/images/ai-assistant.png" alt="AI Assistant" width="24%">
</p>

<p align="center">
  <img src="../docs/images/qwen-inpainting.png" alt="Qwen 2.1 Inpainting" width="24%">
  <img src="../docs/images/lora-advisor.png" alt="LoRA Advisor" width="24%">
  <img src="../docs/images/depth-pose.png" alt="Depth & Pose" width="24%">
  <img src="../docs/images/tiled-upscale.png" alt="Tiled Upscale" width="24%">
</p>

<p align="center">
  <img src="../docs/images/panorama-360.png" alt="Panorama 360" width="24%">
  <img src="../docs/images/pano-360-f3.png" alt="Pano 360 F3" width="24%">
  <img src="../docs/images/flux3-editing.png" alt="Flux3 Editing" width="24%">
</p>

## Install

Every [release](https://github.com/EXistenz-78/dt-hub/releases/latest) carries the plug-ins. Download the one you want, unzip it (you get a `.dthubplugin` bundle):

- [Prompt Master](https://github.com/EXistenz-78/dt-hub/releases/latest/download/PromptMaster.dthubplugin.zip)
- [Prompt Master I4](https://github.com/EXistenz-78/dt-hub/releases/latest/download/PromptMasterI4.dthubplugin.zip)
- [Sphere Light Reference](https://github.com/EXistenz-78/dt-hub/releases/latest/download/SphereLight.dthubplugin.zip)
- [Character Sheet](https://github.com/EXistenz-78/dt-hub/releases/latest/download/CharacterSheet.dthubplugin.zip)
- [Batch plus](https://github.com/EXistenz-78/dt-hub/releases/latest/download/BatchPlus.dthubplugin.zip)
- [AI Assistant](https://github.com/EXistenz-78/dt-hub/releases/latest/download/AIAssistant.dthubplugin.zip)
- [Qwen 2.1 Inpainting](https://github.com/EXistenz-78/dt-hub/releases/latest/download/QwenInpainting.dthubplugin.zip)
- [LoRA Advisor](https://github.com/EXistenz-78/dt-hub/releases/latest/download/LoRAAdvisor.dthubplugin.zip)
- [Depth & Pose](https://github.com/EXistenz-78/dt-hub/releases/latest/download/DepthPose.dthubplugin.zip)
- [Tiled Upscale](https://github.com/EXistenz-78/dt-hub/releases/latest/download/TiledUpscale.dthubplugin.zip)
- [Prompt Master F3](https://github.com/EXistenz-78/dt-hub/releases/latest/download/PromptMasterF3.dthubplugin.zip)
- [Flux3 Editing](https://github.com/EXistenz-78/dt-hub/releases/latest/download/Flux3Editing.dthubplugin.zip)
- [Prompt Master MOSS](https://github.com/EXistenz-78/dt-hub/releases/latest/download/PromptMasterMOSS.dthubplugin.zip)
- [Prompt Master Ming](https://github.com/EXistenz-78/dt-hub/releases/latest/download/PromptMasterMing.dthubplugin.zip)
- [Seamless Pattern](https://github.com/EXistenz-78/dt-hub/releases/latest/download/SeamlessPattern.dthubplugin.zip)
- [Refocus](https://github.com/EXistenz-78/dt-hub/releases/latest/download/Refocus.dthubplugin.zip)
- [Pano 360 F3](https://github.com/EXistenz-78/dt-hub/releases/latest/download/Panorama360F3.dthubplugin.zip)

Then, in DT Hub, open **Preferences › Plug-ins**, press **Add…**, pick the `.dthubplugin` bundle and restart the app (turning a
plug-in on or off, or removing it, takes effect at the next launch). Each plug-in then appears as a tab, and can be switched on and off
there or from the plug-in menu in the header.

Once a plug-in is installed, DT Hub offers its newer versions by itself: at launch it checks the latest release and, after you confirm in **Details…**, downloads only the plug-ins that are newer than yours (see [Updates](../README.md#updates)).

![Preferences › Plug-ins](../docs/images/preferences-plugins.png)

A plug-in runs code on your Mac with the same permissions as DT Hub: add only plug-ins you trust. Plug-ins installed from the
repository (the card in Preferences and the update window) must be signed by the same developer team as DT Hub, or they are refused.
Bundles you build yourself are signed ad hoc and are added with Add…; if macOS reports one as blocked, clear its quarantine flag with
`xattr -dr com.apple.quarantine <the .dthubplugin>` and add it again.

## Build a plug-in bundle yourself

Each plug-in has a `Scripts/build.sh` that makes the bundle. For example, for Prompt Master I4:

    Plugins/PromptMasterI4/Scripts/build.sh "$TMPDIR/pm-i4"

All of them call the one `Plugins/build-plugin.sh NAME OUT_FOLDER`, which reads the identifier and the version from the plug-in's
`DTHubManifest(...)`: a new version is written there, once. It signs ad hoc; for a release, set `DTHUB_SIGN_LIKE_APP` (or
`DTHUB_SIGN_IDENTITY`) as described under *Publishing a release* in the main README.

The bundle is `$TMPDIR/pm-i4/PromptMasterI4.dthubplugin`: add it from Preferences as above. As an alternative to the Add… button, put it
into `~/Library/Application Support/DT Hub/Plug-ins/` with the bundle identifier as its name, replacing any older version (remove it first:
`cp -R` onto an existing folder would copy *inside* it), and restart DT Hub:

    D="$HOME/Library/Application Support/DT Hub/Plug-ins/com.exiztenz.dthub.promptmasteri4.dthubplugin"
    rm -rf "$D" && cp -R "$TMPDIR/pm-i4/PromptMasterI4.dthubplugin" "$D"

Run a plug-in's tests from its folder: `cd Plugins/PromptMasterI4 && swift test`.

## Code shared by several plug-ins

Every bundle is complete on its own: nobody has to install one plug-in to use another. Code that several plug-ins need is kept
once in the repository and compiled into each of them, through a link in the plug-in's sources:

| Folder | Compiled into | What it holds |
| --- | --- | --- |
| `PromptMasterShared/Vocabulary` | the four Prompt Master plug-ins (`Shared`) | the vocabulary (types and the embedded `prompt-database.json`) and how a data file is loaded |
| `PromptMasterShared/Structured` | Prompt Master F3, I4 and MOSS (`SharedStructured`) | the session store, the «Send» button, the small views of the cards |
| `PromptMasterShared/Palette` | Prompt Master I4 and MOSS (`SharedPalette`) | the colors of a palette and their row of swatches |
| `PanoramaShared/Sources` | Panorama 360 and Pano 360 F3 (`Shared`) | the projection, the renderers (CPU and Metal), a sticker, dropping and reading pictures |

A change there reaches every plug-in that links the folder at its next build: run the tests of all of them.

### Models shared by several plug-ins

A helper model goes in `~/Library/Application Support/DT Hub/Data/Helpers/` as one compiled model (`Name.mlmodelc`), not in the
plug-in's own folder: each plug-in that uses it downloads and compiles it there if it is missing, so none depends on another and no
model is on the disk twice. Whoever shares one keeps to the same name for the same files (a new conversion gets a new name), names
its temporary download folders `.download-<pid>-…` and removes only what a dead run left. Depth & Pose's `DPModelStore` does this;
with the second plug-in that needs it, it moves to a shared folder as above.

## Writing your own

See [`../PluginKit/README.md`](../PluginKit/README.md): the contract between the app and a plug-in, the messages (`context`, `contribute`,
`llm`, `presets`…), a sample plug-in and the design system.
