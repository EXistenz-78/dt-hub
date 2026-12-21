# DT Hub

A native macOS companion for [Draw Things](https://drawthings.ai/): a dedicated workspace for **preparing and launching image generations**. DT Hub connects to the Draw Things gRPC server, which does all the rendering, and adds what sits around it: inputs you can always see, a canvas you can draw on from an iPad, a local LLM that writes and improves prompts, and plug-ins that each bring their own tab.

This is an independent community project, not affiliated with or endorsed by Draw Things Technologies. It started as a personal tool and is published as open source under the GPL-3.0.

![The Control tab](docs/images/control.png)

## What DT Hub adds

- **Canvas on your iPad.** The Canvas card opens in a window of its own that shows nothing but the drawing, as large as the window allows. Move it to an iPad connected with **Sidecar** and paint the inpainting mask, or draw in colour onto the image, with an **Apple Pencil** or your fingers. Undo and redo keep working in the window.
- **Local editing.** The Canvas card has a third mode, **Local editing**: draw a rectangle on the start image and **Use the Crop** makes that part (sides multiples of 64, 512 to 4096 px) the start image at its real resolution, with the Generation tab set to its exact size. Run as many times as you like; the card shows each retouch already in place in the whole picture (‹ › to browse them), and **Confirm and Put Back** pastes the chosen one in with a soft edge and matched colour and brightness, saves the whole picture as a new result and makes it the start image; the other retouches go to the Trash. Only **Cancel** or **Confirm** end it: switching mode, undo and restarting the app keep it.
- **Image and Moodboard always in sight.** The Control tab is two wide cards, the Canvas and the Moodboard, one under the other. Drop a picture on the Canvas to make it the start image (a second one replaces it); its ✕ and its number sit on the corners, and the strength, *Adapt dimensions* and *Generate Prompt* are under the Zoom and Rotation sliders. Every Moodboard picture can be switched on or off with its eye, and you drag pictures in from the Results strip, the Finder or the clipboard.
- **Input, on the Generation tab.** With an edit model, an **Input** card under the prompt shows thumbnails of the start image and of the Moodboard, so you see what is in Control without leaving the Generation tab. Click it to open Control, or drop pictures on it.
- **A lock on the canvas proportions.** Width and height follow the ratio you choose: *Lock ratio* keeps it while you type or step either value, and the Ratios menu and the swap button change it in one click.
- **Everything you made, at hand.** The Results window keeps the images of the session (and brings back the last ones after a restart); each thumbnail shows **how many seconds it took**, can be dragged anywhere, and offers *Use as image*, *Add to Moodboard*, *Show in Finder*, *Resume parameters* and *Trash*. Every PNG is saved with its prompt, its whole configuration and the time it took inside the file, in the same layout as Draw Things' own images, so tools made for those read DT Hub's too.
- **Explore.** A second tab of the Results window shows **every picture of every project** in one grid (and of any folder you add with **+**, kept between launches): search the metadata of all of them at once (prompt, model, LoRAs, any setting), star your favourites and filter by them, select several, drag, use as image, add to the Moodboard or send to the Trash as in the strip; the space bar opens a large preview. The folders panel has an eye per source: a click hides or shows its pictures, ⌥-click shows only that one.
- **Compare two results.** Select exactly two pictures in the Results strip and the large view overlaps them with a divider you drag, marked A (older) and B (newer); zoom and pan move both together.
- **A float TIFF next to the PNG.** Like JPEG+RAW on a camera: with *Also save a 32-bit float TIFF* (the **Output** card of the advanced settings, off by default) every picture is also saved as a 32-bit float, linear sRGB TIFF with the same name, made from the decoder's values before they are reduced to 8 bit, for smoother gradients in editing. About 12 MB per megapixel; the thumbnail says **+TIFF** and the file goes to the Trash with its PNG. Still pictures only; dragging, *Use as image* and the Moodboard keep sending the PNG.
- **Kandinsky ImageSR 2.0.** A one-step super-resolution model: put a start image, set the size on the Generation tab and choose **Creativity** (0 to 8, default 4) in the advanced settings. ×1, ×2 or ×4 is picked automatically from how much the start image is enlarged, and no prompt is needed. It needs the custom server that comes inside the app. Convert the model with [Model Converter](https://github.com/EXistenz-78/Model-Converter/releases/latest). The model is under the MIT licence, its FLUX VAE under Apache 2.0.
- **Large images with SeedVR2.** SeedVR2 counts as an edit model; past 2896×2896 tiled decoding is turned on by itself. Images past 16.7 megapixels need DT Hub's own server: with another one the Run is refused with the reason.
- **Models.** The tab at the right end of the bar shows every installed model by family: its files and their sizes, native size, kind of editing, page, author and notes. Each model can be given **another text encoder or VAE** from the server's models folder; it is then offered to every model with the same original file, while the choice holds for that model only, in every project, from the next Run, without restarting the server and without touching any model list, and one click goes back to the original. Nothing checks that a file fits the model. A model can also be moved to the Trash from here; files other models use are kept. With the server DT Hub starts, the model and LoRA descriptions live in `DTH_models.json` and `DTH_loras.json` in the models folder: DT Hub makes them from Draw Things' `custom.json` and `custom_lora.json` the first time and never changes those two. A **LoRA** card next to the models lists the LoRAs by family and moves one to the Trash. **Update**, on each card, adds what is new in the models folder (from those two files, also in the Draw Things app's own folder, and for models from the server's catalog and the public lists); it never changes or removes an entry.
- **VAE and text encoder from the Generation tab.** When a model has another VAE or text encoder to choose from (added in the Models tab), a card in the advanced settings picks which one this model uses.
- **Start image scaling and 1:1.** When the start image is not used at its own size, the Canvas card shows how it is scaled to the canvas: Automatic (Catmull-Rom for SeedVR2, which turns the sharp scaling's artifacts into texture; Core Graphics for every other model), Core Graphics, Catmull-Rom, Mitchell, B-spline, Bilinear, Lanczos or Nearest. The icon next to the menu keeps the choice as the default of the model's family (in `recommended-overrides.json`); presets and results remember it, and the MCP sets it with `set_advanced` (`resampling`). The **1:1** button in the canvas's corner shows the picture at its own size. The Results window says which algorithm scaled each picture. Choosing SeedVR2 in the header also turns *Color calibration* on (it keeps the source's tones, as SeedVR2's own pipelines do), and leaving it turns it off.
- **Zoom and rotation.** The Results window zooms with the wheel or a pinch (drag to move, double-click to fit) and the arrow keys step through the strip. In the Control tab's Canvas the wheel and the pinch zoom the picture, a **Rotation** slider turns it, and in Draw mode the view zooms and moves (Space + drag); the plug-ins that draw on the start image (Qwen 2.1 Inpainting, Flux3 Editing) now draw on the picture as framed.
- **Result details.** A collapsible sidebar in the Results window shows the prompt, settings, LoRAs and timing saved in the selected image; the text can be selected and copied.
- **Ming-Image 0.1 and 0.2 Design.** inclusionAI's design model (posters, UI, lettering, logos) runs on the server inside the app: text to image up to 2048 px, a transparent background (RGBA) at 1024 px or more, image editing with the Canvas and the Moodboard, and every Z-Image LoRA (the LoRA card lists them for Ming too). Its Family prompt writes the structured JSON prompt Ming reads for designs and keeps the style you ask for. Convert the model with [Model Converter](https://github.com/EXistenz-78/Model-Converter/releases/latest) (tab *Ming-Image*).
- **Ming-Image 0.1 and 0.2 Design-Layer.** Splits a finished design into transparent layers: put the design as the start image (strength 1), describe the layers in the prompt (`Decompose this image into N layers…`, then `Layer 1: …` from the front to the background) and set the batch size to the number of layers + 1 (up to 9 images per batch, so 8 layers; large batches need a lot of memory and time). One generation returns the design put back together and then each layer as an RGBA picture. Guidance 3 and the other settings are applied when you choose the model. Convert it with [Model Converter](https://github.com/EXistenz-78/Model-Converter/releases/latest) (tab *Ming Layer*, after Ming-Image Design; the published Model Converter converts release 0.1, not 0.2 yet).
- **Incremental mode.** A switch in the header makes each result the start image of the next RUN.
- **Projects.** Each project is a subfolder of the output folder with its own start image, mask, Moodboard, results strip and plug-in state; reopening one restores the prompt and settings of its last image. Switch from the **Project** menu in the header.
- **Your own LoRA trigger words and weights.** *Manage LoRAs…* (LoRA card) lists the LoRAs of the server by model family, compactly: change a trigger word or the default weight (−9 to 9) of any of them. The server's trigger words are inherited and only your changes are kept, in a file of DT Hub's own: Draw Things' files are never touched.
- **LoRA picker.** *Add LoRA* (and the name of a chosen LoRA, to replace it) opens a list with a search field (name or trigger word, ignoring case and accents) and the LoRAs in sections by category: Character, Style, Slider, Edit, Turbo, No category. LoRA Advisor 1.7 sets the categories.
- **Turbo and Edit LoRAs.** A LoRA of category **Turbo** applies its steps, guidance and shift when you add it and restores the previous values when you remove it (only if you have not changed them meanwhile); the LoRA row says what was set. A LoRA of category **Edit** makes the model count as an Edit model, as if you had chosen an edit model: Control and Generation tabs, start-image strength and the plug-ins that require an edit model follow it. Both categories (and the Turbo values) are set in LoRA Advisor and kept in the app's own `loras.json`.
- **Presets and preset pipelines.** Save a configuration as a preset and chain several presets into one Run. Recommended settings per model family are suggested for you.
- **Ideogram 4.6.** Text to image and editing with reference pictures, with a switch that gives the unchanged pixels back after an edit, and Ideogram's magic prompt in *Enhance Prompt* (see [below](#editing-with-ideogram-46)). Download **Ideogram 4.6 dev** with Draw Things into the models folder, then press **Update** on the Models tab. From DT Hub 2.5.0 the model is read natively (`ideogram_4.6`), and files converted by hand with Model Converter no longer run. LoRAs for 4.6 are a family of their own, separate from Ideogram 4.
- **Video generation (in development).** Text-to-video and image-to-video with **MiniMax H3**, **FastH3 Omni** and **LTX-2.3**, on the DT+ cloud (and with models you have downloaded, untested). A **Video Settings** card sets the number of frames (the valid counts of each model, with the length in seconds next to it), a **Format** menu (480p, NTSC, PAL, 720p, 1080p, 2K DCI, 1440p, 4K, 8K) that sets the size to the next multiples of 64 and, when the MP4 is made, crops every frame to the exact format, always from the centre; Audio Shift, Strategic Stochastic Sampling and compression artifacts; an **Accelerator Settings** card holds Sol Attention and TeaCache (H3). The result is an HEVC **MP4 with its sound**, shown in the Results strip with a small badge and played in the Results window; dragging it or *Show in Finder* gives the MP4. The CU meter estimates H3 and LTX-2.3 with Draw Things' own formula, and Enhance Prompt has a family prompt for each of the two. Support for video is still under development: some functions may not work as expected. A clip is saved as an MP4 or, if you choose so in the Output card, as a folder of PNG frames.
- **A queue of generations.** The left drawer (the button in the header opens and closes it) has two modes, **Queue** and **Snippets**. Every **RUN** is an entry of the queue; while it runs, **+** (next to Stop, and in the drawer) saves the Generation tab, the pipeline on RUN and everything in Control (images included) as the next entry, which starts by itself. A finished entry leaves the list. A failed one stays with an orange ✕ and the queue goes on; **Stop** ends everything and what is left waits for **Start**, which runs all the waiting entries. The queue is kept per project, on disk. Pipelines a plug-in guides (Tiled Upscale, the seam correction of Panorama 360) can be queued too.
- **Snippets.** Keep the pieces of text you use often, with a name and in collapsible groups: drag one into a text field (the prompt, or a field of a plug-in) or copy it. Snippets are the same in every project.
- **A local LLM (MLX)** that runs inside the app and can see images, with controls to free memory so the image model and the LLM can share a Mac. Or use the server of an app on the same Mac (LM Studio, Local Code…), which DT Hub can open for you when it is needed. Nothing is downloaded unless you ask for it.
- **Prompt tools.** *Enhance Prompt* rewrites your prompt for the selected model's family (and sees the start image and the Moodboard pictures, so "image 1", "image 2"… keep their meaning) and *Generate Prompt* writes one from the start image, both with the local language model. Two places beside *Enhance Prompt*, **Subject** and **Style**, take a picture dropped from the gallery or from Finder (it is not loaded anywhere else): the model takes the subject, setting and action from it (Subject) or its style (Style), takes the rest from the text of your prompt, and writes one new prompt. A line of text beside *Enhance Prompt* takes extra instructions for the LLM ("change her dress to medieval armour"): it applies them along with the improvement. For Ideogram 4 and 4.6, an LLM reached through LM Studio's server gets Ideogram's own magic prompts (the Family prompt), and the negative prompt field is hidden, since Ideogram does not read it.
- **Model Converter at hand.** A button on the Models tab opens [Model Converter](https://github.com/EXistenz-78/Model-Converter/releases/latest) from the Applications folder, or takes you to its download page.
- **Plug-ins**, each with its own tab and active only on the model families it was made for: Prompt Master, Prompt Master I4 (Ideogram 4), Prompt Master F3 (the structured prompt of FLUX.3, with boxes), Flux3 Editing (FLUX.3 editing with reference pictures and boxes), Prompt Master MOSS (the JSON layout prompt of MOSS Image: a summary and boxes in pixels from the centre), Prompt Master Ming (the JSON design prompt of Ming-Image: canvas settings and layers with boxes; it imports the Ming JSON already in the Generation prompt), Sphere Light Reference, Character Sheet (Qwen Image 2.1), Batch plus (a series of RUNs with growing parameters, or one per prompt; all families), AI Assistant (chat with a local LLM that can write the prompt and the settings on command), Qwen 2.1 Inpainting (colored marks and instructions on the start image, for Qwen Image 2.1) LoRA Advisor (a visual list of your LoRAs with thumbnails, notes and categories, and the LLM's advice on which to use; all families), Depth & Pose (a depth map, a DWPose-style skeleton with face and hands and a normal map from one picture, sent to the Moodboard; edit and in-context models) Tiled Upscale (a 2× or 4× enlargement tile by tile with FLUX.2 klein 9B, FLUX.3 klein, Qwen Image 2.1, MiniMax H3 Image or any edit model with a preset of yours, with joins that do not show; the result goes to the Results) and Panorama 360 (360° panoramas: pictures placed on the unrolled sphere become the start image for nomadoor's *360 ERP outpaint* [LoRA](https://huggingface.co/nomadoor/flux-2-klein-9B-360-erp-outpaint-lora) of FLUX.2 klein; inspired by the [ComfyUI-Panorama-Stickers](https://github.com/nomadoor/ComfyUI-Panorama-Stickers) custom nodes) and Pano 360 F3 (360° panoramas with FLUX.3 [klein] 5.6B and denrakeiw's *360* and *Seamfix* LoRAs: the reference pictures go in the Moodboard, with no start image, and the panorama pass and the seam-fixing pass run as one guided pipeline) and Refocus (changes where a picture is in focus after the fact: click what stays sharp, shape the depth map and the blur with curves and pick the shape of the lens; Depth Anything 3 gives the distances, Metal does the blur) and Seamless Pattern (patterns that repeat without a seam, left-right, up-down or both: the custom server inside the app tiles the picture itself, on Krea 2, Z-Image, FLUX.2 [klein] and FLUX.3 [klein]; the tab shows the result tiled and checks the seam). See [`Plugins/`](Plugins/README.md).
- **Keyboard.** ⌘↩ Run, ⌘. Stop, ⌘R Results, ⌃Page Up / ⌃Page Down to step through the tabs.
- **Any tab in its own window.** Right-click a tab, or Option-click it, to open it (plug-in tabs too) in a window of its own; in the tab bar it stays with an orange icon, and a click brings its window to the front. Close the window to bring the tab back.
- **Managed server.** DT Hub carries a custom `gRPCServerCLI` inside the app (see [The image server](#the-image-server-grpcservercli)) and starts it by itself, or you choose another program; or it connects to the server of the Draw Things app (a click on the status dot switches and opens the Draw Things app); the header shows which one is in use (**DT** or **CLI**) under its status dot. Preferences set the weights cache, Metal FlashAttention, CPU offload and fread for the server DT Hub starts.
- **Guided first launch.** The first time it opens, DT Hub walks you through the server (the Draw Things app, the `gRPCServerCLI`, or both), the output folder and an optional language model. **Help › Guided Setup…** opens it again.
- **Negative prompt only where it is read.** The field appears, and is sent with RUN, only for the model families whose Family prompt says they use it.
- **DT+ (Draw Things+ cloud).** When DT Hub is connected to the Draw Things app with Bridge Mode on, the **DT+** switch next to the model menu lists the models the cloud can run (asked to Draw Things' cloud server, no account involved) and adds the cloud's LoRAs to yours, always for the current model. Account and subscription stay in the Draw Things app.
- **CU meter.** With DT+ on, a meter next to the switch shows the compute units (CU) the next RUN needs against the DT+ limit per RUN (40 000 CU, or the policy Draw Things announces), green, amber and red, with the boosts a RUN above the limit needs. For a pipeline it shows the heaviest pass. It estimates with Draw Things' own calculation (ported from its open source code) for the image families (FLUX, Qwen, Z Image, SD 1.5, SDXL, Cosmos and more) and, with the same formula, for the video models MiniMax H3 and LTX-2.3 (verified against the Draw Things bar for H3, FastH3 and LTX: readings of 30 Oct 2026); other video families and a few old families show a dash. It only advises: the cloud decides.
- **Memory meter.** Without DT+, under the progress of a run the Results window shows a segmented bar of the Mac's unified memory: the image server, DT Hub itself, the rest of the system and what is still available, shown as «X GB free»; a click opens the details (total, each part in GB, the system's memory pressure and the swap in use). If it cannot find the server's process it shows the system figures only. The same reading is the `memory` field of `get_app_state` for MCP agents (it is also there with DT+).
- **A model picker for DT+.** The cloud has hundreds of models, so with DT+ on the model button opens a panel with a search field and the models grouped as Draw Things groups them: **Official**, **Community** and **Uncurated**, and inside each by family; every group opens and closes (only Official is open at first). It lists the Official models too, downloaded or not, and hides the models of your server that Draw Things does not list. With DT+ off the menu is the one of the models installed on your server.
- **MOSS Image Edit LoRAs.** With the custom gRPCServerCLI that comes inside the app and a LoRA imported by Atelier, MOSS Image edits a picture from an instruction. See [`docs/moss-image-edit-lora.md`](docs/moss-image-edit-lora.md). Since 1.4.1 an imported LoRA keeps its own description (its `modifier`) when DT Hub generates over the managed server, and **Strategic Stochastic Sampling** sits in the Sampling card, under the sampler, for the TCD samplers.
- **Scheduler menu.** Under the Sampler, a **Scheduler** menu (Own, Simple, SGM Uniform, Normal, Karras, Exponential, Linear Quadratic, Beta) spaces the steps independently of the sampler, as ComfyUI does. It needs the custom server that comes inside the app (the field travels in the configuration; a stock Draw Things server ignores it). The Substep samplers keep their own schedule. The library DT Hub uses to talk to the server is a copy of DrawThings-Swift 2.2.0 with that one field added (`ThirdParty/DrawThings-Swift/PATCH.md`).
- **Krea 2 Edit LoRAs.** With the custom gRPCServerCLI that comes inside the app, Krea 2 takes the canvas and the Moodboard pictures as references, so an Edit LoRA such as [Krea 2 General Edit V2](https://huggingface.co/conradlocke/krea2-identity-edit) edits a picture from an instruction ("make the cat black"). Set the LoRA's category to **Edit** in LoRA Advisor and DT Hub sends it as an edit LoRA (`"modifier": "kontext"`) by itself; no need to edit any file (a modifier already in the LoRA's description is kept). Without an Edit LoRA, Krea 2 gives the same images as before.
- **New models without waiting for an update.** When it connects, DT Hub downloads the lists of official models and of their recommended settings that Draw Things publishes (`models.drawthings.ai`, the same lists the Draw Things app reads) and keeps a copy, so a model released after this version of DT Hub is recognised, with its own steps, guidance, sampler and shift, as soon as its file is in your models folder. Offline, the saved copy is used. Nothing of yours is sent.

## A look around

**Generation.** The prompt (with the negative prompt, shown only for the families that use it) and collapsible cards for dimensions, sampling, seed and batch, LoRAs and an advanced section; with an edit model an **Input** card under the prompt shows the Canvas and Moodboard pictures of the Control tab. Every value can be typed or stepped, the open or closed state of each card is remembered, and a JSON editor shows and edits the whole configuration.

<p align="center"><img src="docs/images/generation.png" alt="The Generation tab, with the Input card of an edit model" width="55%"></p>

**Guided setup.** The first time DT Hub opens, a short guided setup takes you through the server (the Draw Things app, the `gRPCServerCLI`, or both), the output folder and an optional language model. **Help › Guided Setup…** opens it again.

<p align="center"><img src="docs/images/guided-setup.png" alt="The guided setup: the server step" width="55%"></p>

<p align="center">
  <img src="docs/images/lora-manager.png" alt="Manage LoRAs" width="32%">
  <img src="docs/images/generation-video.png" alt="DT+ and video settings" width="32%">
  <img src="docs/images/generation-json.png" alt="The JSON window" width="32%">
</p>

<p align="center">
  <img src="docs/images/projects.png" alt="Projects" width="32%">
  <img src="docs/images/queue.png" alt="The Queue" width="32%">
  <img src="docs/images/plugin-menu.png" alt="The plug-in menu" width="32%">
</p>

**Presets.** Save a configuration as a preset, import and manage them, and let a plug-in register its own: Sphere Light's two presets, for example, are chained into one Run. You can also build your own pipelines: **Create Pipeline…** in the Preset menu lines up your presets in the order you tick them; each pass can use its preset's model, scale the size of the previous pass and have its own strength, and the result of a pass can be the start image of the next.

<p align="center"><img src="docs/images/presets.png" alt="The Presets menu" width="55%"></p>

**Canvas window.** Only the drawing, for the Pencil.

![The Canvas in its own window](docs/images/canvas-window.png)

![The Control tab with the Canvas in Draw mode](docs/images/control-draw.png)

**Results.** Live preview while generating, then the image; the strip shows the seconds each picture took.

![The Results window](docs/images/results.png)

![The Explore tab of the Results window](docs/images/results-explore.png)

**Preferences.** The Draw Things server, the local LLM and its memory behaviour, the output folder and the plug-ins.

<p align="center">
  <img src="docs/images/preferences-draw-things.png" alt="Preferences: Draw Things" width="24%">
  <img src="docs/images/preferences-server.png" alt="Preferences: the managed server" width="24%">
  <img src="docs/images/preferences-llm.png" alt="Preferences: LLM (MLX)" width="24%">
  <img src="docs/images/preferences-lm-studio.png" alt="Preferences: LLM (LM Studio)" width="24%">
</p>

<p align="center">
  <img src="docs/images/preferences-output.png" alt="Preferences: Output" width="24%">
  <img src="docs/images/preferences-plugins.png" alt="Preferences: Plug-ins" width="24%">
  <img src="docs/images/preferences-updates.png" alt="Preferences: Updates" width="24%">
</p>

## Requirements

- macOS 26 and an Apple Silicon Mac.
- A Draw Things gRPC server: DT Hub carries its own (a custom build of Draw Things' `gRPCServerCLI`, inside the app) and starts it by itself; or connect to the Draw Things app with its API server enabled.
- To build: Xcode 27.

## Install

1. Download **`DT-Hub-2.5.2-macOS-arm64.dmg`** from the [latest release](https://github.com/EXistenz-78/dt-hub/releases/latest).
2. Open it and drag **DT Hub.app** into `/Applications`. The disk image also holds the licence and notes of the server (the `Docs` folder).
3. Read **First launch** below before you open it.
4. Optional: add the plug-ins (they are in the same release, see [`Plugins/`](Plugins/README.md#install)).
5. From then on DT Hub tells you when a newer release is out (see [Updates](#updates)).

The image server is inside the app, so there is nothing else to install (see [The image server](#the-image-server-grpcservercli)). The same app is also in the release as a `.zip`: that is the file DT Hub downloads when it updates itself.

## Updates

At launch DT Hub asks GitHub, once, whether the [latest release](https://github.com/EXistenz-78/dt-hub/releases/latest) is newer than what you have (at every launch; switch it off in **Preferences › Updates**, where **Check now** also lives). It reads one small file, `dthub-release.json`, from the release. No account, no API token, and nothing of yours is sent. If GitHub cannot be reached it stays quiet and tries again at the next launch.

When something is newer, a banner under the header says so: DT Hub itself, and the plug-ins you have installed whose version is higher (a plug-in you do not have is never offered by the banner). **Preferences › Plug-ins** shows one list, by name, of the plug-ins you have and of every plug-in of the latest release: an installed one has its switch and its trash button (and **Update** when there is a newer version), the others have **Install**, all in one click with the same checks; **Add…** and dragging a `.dthubplugin` still install by hand. **Details…** shows what would be downloaded, from where and how much; nothing is downloaded until you press **Download and install**. **Later** hides the banner until a newer version comes out.

Each file is checked against the sha256 in the release before it is unpacked. A plug-in is installed the same way as with **Add…** (it takes effect at the next launch). The app replaces itself in place after `codesign` accepts the new copy, keeps the old one in the Trash, and offers **Restart now**; if its folder cannot be written, the new app is left in your Downloads folder and shown in Finder. A release made without the manifest (0.9.0 and older) is simply not offered.

*Publishing a release:* build the app, run `Scripts/package-release.sh` (it puts the server inside, signs again and writes the `.zip` and the `.dmg`), build the plug-ins signed by the same developer team as the app (below) and zip each one as `<Name>.dthubplugin.zip`, then `python3 Scripts/make_release_manifest.py <tag> <folder with the zips> [notice.json] > dthub-release.json` (the optional `notice.json`, `{"en": "…", "it": "…"}`, is shown in the update dialog of apps 1.8.1 and newer) and upload that file as one more asset of the release. To try the whole flow on your Mac without publishing anything, serve a folder shaped like `latest/download/dthub-release.json` and `download/<tag>/<zip>` and start the app with `-debug.updateBaseURL http://127.0.0.1:8765`; `DTHUB_LIVE_UPDATE=<folder> swift test --filter LiveUpdateTests` runs the same flow as a test (see the comment in `LiveUpdateTests.swift`).

*Signing the plug-ins of a release:* the repository card in Preferences and the update window install a downloaded plug-in only if its signature is valid and made by the same developer team as the running DT Hub (the team is read from the app's own signature; a build without a team, ad hoc or unsigned, installs no downloaded plug-in). `Plugins/build-plugin.sh` signs ad hoc unless told otherwise, so build release plug-ins with the identity of the built app, which is never written in the repository:

```bash
export DTHUB_SIGN_LIKE_APP="/path/to/the/built/DT Hub.app"   # or DTHUB_SIGN_IDENTITY="<name or SHA-1 from security find-identity -v -p codesigning>"
Plugins/PromptMasterI4/Scripts/build.sh "$OUT"               # the same for every plug-in of the release
codesign --verify --deep --strict "$OUT/PromptMasterI4.dthubplugin"
(cd "$OUT" && ditto -c -k --keepParent PromptMasterI4.dthubplugin PromptMasterI4.dthubplugin.zip)
```

With either variable set the build stops if the bundle ends up without a team identifier. *Add…* of a local bundle is not checked this way: it stays the user's choice.

## First launch (important)

The app is signed with an Apple Development certificate but it is **not notarized**, so macOS Gatekeeper refuses to open it the first time. This is expected, not a broken download.

When you see *"Apple could not verify 'DT Hub' is free of malware"*:

1. Open **System Settings › Privacy & Security**.
2. Scroll down: there is a line saying **"DT Hub" was blocked**.
3. Click **Open Anyway** and confirm in the dialog that appears.

You only need to do this once per download. If you would rather not trust a binary, build it yourself from source (below).

## The image server (`gRPCServerCLI`)

DT Hub carries a **custom `gRPCServerCLI`** (Draw Things' image server from the Atelier fork, revision `0d7ed531`, with native Ideogram 4.6 and MiniMax H3 Image, plus Ming-Image Design and Design-Layer, Krea 2 and MOSS Image edit LoRAs, MiniMax H3 Image, Kandinsky ImageSR 2.0, tiled encoding for large SeedVR2 images, schedulers and seamless tiling; credits, source and licence are in `DT Hub.app/Contents/Resources/Server` and in the `Docs` folder of the disk image) and starts it by itself. It is updated together with the app. In **Preferences › Draw Things › gRPCServerCLI program**, leave the field empty to use it, or **Choose…** another program (for example the official one); **Use the server included in DT Hub** puts it back.

If you choose another program, the same pane shows which release it is and tells you when a newer one exists. DT Hub does not update it by itself: download it, put it in place of the old one (same folder, same name, so the path stays valid), and, because a file downloaded with a browser is not executable and is marked as quarantined by macOS, run in Terminal, with the path of your file:

```bash
chmod +x "/path/to/gRPCServerCLI-macOS"
```

```bash
xattr -d com.apple.quarantine "/path/to/gRPCServerCLI-macOS"
```

The second command tells macOS to skip its check on a downloaded program: run it only on a file you downloaded yourself from a releases page you trust. The custom server is also a separate download of a release, `Custom-gRPCServerCLI.zip`, for older versions of DT Hub.

## Build from source

1. Install the Metal Toolchain once (MLX's shaders need it):

        xcodebuild -downloadComponent MetalToolchain

2. Open `DTHub.xcodeproj` in Xcode and run the **DTHub** scheme, or from a terminal:

        xcodebuild -project DTHub.xcodeproj -scheme DTHub -destination 'platform=macOS' build

3. The logic lives in Swift packages: run its tests from `Packages/`:

        cd Packages && swift test

   Each plug-in is a package of its own, with its own tests (`cd Plugins/PromptMasterI4 && swift test`).

## The local LLM

DT Hub looks for MLX models (Hugging Face format: a folder with `config.json` and `.safetensors` files) in the folder you choose in **Preferences › LLM**. The recommended model is `mlx-community/Qwen3-VL-8B-Instruct-4bit` (about 5.8 GB, Apache-2.0); the Preferences can download it, but only when you ask and after a dialog that names the repository, the size and the destination. The same pane has a test question, with or without an image.

Each installed LLM can be assigned to a model family and a use (enhance, generate, both, plug-ins only); a dedicated LLM's own `system_prompt.txt` is used when present. With a single LLM installed nothing needs to be set up.

**Or use LM Studio's models.** At the top of **Preferences › LLM**, *Source* chooses where the language models come from: **Folder (MLX)**, described above, or **LM Studio server**. With the server, DT Hub asks LM Studio (running on the same Mac, with its server started; `http://localhost:1235/v1` by default) instead of loading a model itself: the models LM Studio offers appear in the same list, and each is assigned to a family and a use in the same way. Only this Mac is accepted as the address (`localhost`, `127.0.0.1` or `[::1]`), so nothing leaves the computer. LM Studio loads the model at the first question and its memory is not managed by DT Hub; the prompt upsampler of FLUX.3 needs a model folder and is not available with the server. A model that LM Studio does not mark as reading pictures can be switched to *Reads images* by hand. Another app with an OpenAI-compatible server on this Mac (Local Code, for example) works the same way, with its address. With **App Server** you pick that app: when the server does not answer and you press a button that asks the LLM (or a plug-in or an agent asks it), DT Hub opens the app in the background, waits for the server (up to 60 seconds) and sends the request. The app must start its server by itself when it opens.

### Recommended LLMs

These are the models the author uses, with the setting of **Family** and **Use** that goes with each in **Preferences › LLM**. Put each one in its own folder inside the models folder (a folder per model; one level of folders, such as `mlx-community/` or `prithivMLmods/`, is fine). All of them are MLX conversions that read pictures.

| Model | Size | Family | Use | What for |
| --- | --- | --- | --- | --- |
| [mlx-community/Qwen3-VL-8B-Instruct-4bit](https://huggingface.co/mlx-community/Qwen3-VL-8B-Instruct-4bit) (Apache-2.0) | about 5.8 GB | **All others** | **Both** | The general LLM: Enhance Prompt, Generate Prompt, the plug-ins and the chat, for every family that has no LLM of its own. It is also the one *Download the recommended model* fetches. |
| [mlx-community/flux-3-image-klein-pup-8bit](https://huggingface.co/mlx-community/flux-3-image-klein-pup-8bit) (Apache-2.0; also a [4-bit copy](https://huggingface.co/mlx-community/flux-3-image-klein-pup-4bit), about 6 GB) | about 10 GB | **FLUX.3 [klein]** | **Both** | BFL's own prompt upsampler [black-forest-labs/flux-3-image-klein-pup](https://huggingface.co/black-forest-labs/flux-3-image-klein-pup), dedicated to FLUX.3 [klein]. It is used by Enhance Prompt, Generate Prompt, Prompt Master F3 and Flux3 Editing with its official prompts: see below. |
| [prithivMLmods/Qwen-Image-2.1-PE-I2I-MLX](https://huggingface.co/prithivMLmods/Qwen-Image-2.1-PE-I2I-MLX) (Qwen research licence; download the contents of its `4bit` folder) | about 6 GB | **Qwen Image 2.1** | **I2I (images in Control)** | The prompt rewriter of Qwen Image 2.1 for editing: it reads the pictures of the Control tab and the instruction. |
| [prithivMLmods/Qwen-Image-2.1-PE-T2I-MLX](https://huggingface.co/prithivMLmods/Qwen-Image-2.1-PE-T2I-MLX) (Qwen research licence; the `4bit` folder as well) | about 6 GB | **Qwen Image 2.1** | **T2I (empty Control)** | The same rewriter for text-to-image: it turns a short request into a detailed prompt. |

With this setup a FLUX.3 [klein] prompt goes to the prompt upsampler, a Qwen Image 2.1 prompt goes to the I2I or the T2I rewriter depending on whether the Control tab has pictures, and every other family goes to Qwen3-VL. An LLM on **All others** serves every family without an LLM of its own; **Plug-ins only** keeps a model away from the prompt buttons. The sizes are those of the files on Hugging Face.

### The FLUX.3 prompt upsampler (PUP)

If the LLM assigned to a family is Black Forest Labs' own prompt upsampler (`black-forest-labs/flux-3-image-klein-pup`, or a converted copy such as `mlx-community/flux-3-image-klein-pup-8bit`: the folder has a `system_prompts.json`), DT Hub uses the model's **official prompts** instead of the family prompts above:

- *Enhance Prompt* uses `t2i` when the Control tab has no pictures, and `i2i` when it has: the start image and the Moodboard pictures that are on go to the model, in that order. A prompt that ends with a table of boxes (as Prompt Master F3 and Flux3 Editing write it) goes through `t2i_bbox` / `i2i_bbox`, and your boxes and ids are put back into the answer.
- *Generate Prompt* always uses `i2i`, with the start image. **Whatever is in the prompt field goes along as the request**, so a prompt left over from another image will mix with what the model sees: clear the field first for a pure description of the picture (an empty field asks the model to describe the image as a detailed prompt).
- The model decodes as BFL does (greedy, top-p 0.95, top-k 20), no thinking.

Prompt Master F3 and Flux3 Editing do the same with their own prompts (`t2i_bbox` and `i2i_bbox`). Without the PUP everything works as before. A converted PUP whose `preprocessor_config.json` lacks `processor_class` is fixed by DT Hub when it loads the model.

### The MiniMax H3 Image prompt expander

If the LLM assigned to a family is MiniMax's prompt expander ([`MiniMaxAI/MiniMax-H3-Image-PE`](https://huggingface.co/MiniMaxAI/MiniMax-H3-Image-PE) converted for MLX: the folder has `prompt/t2i/system_prompt.txt` and `prompt/t2i/task_prompt.txt`), DT Hub sends the model the request of its release instead of the family prompts:

- *Enhance Prompt* with no pictures in the Control tab uses the text-to-image system prompt and task prompt, with your prompt as the request.
- *Enhance Prompt* with pictures in the Control tab uses the editing task prompt (`prompt/edit/task_prompt.txt`, no system prompt): the start image and the Moodboard pictures that are on go to the model, in that order, each with its label (`<Picture 1>`, …) and aspect ratio, and your prompt is the editing instruction. The description that comes back names the pictures and their subjects (`<Picture 1>`, `<Subject 1>`), as the model's editing prompt asks.
- *Generate Prompt* uses the text-to-image request with the picture attached.
- The sampling values come from `prompt/t2i/request_params.json` (temperature 1.0, top-p 0.95, top-k 20, 4096 tokens, thinking on). The answer is a JSON object: its `expanded_caption` becomes the prompt, and the aspect ratio it suggests is not used.

The model has no MLX conversion on Hugging Face: [`Scripts/minimax-h3/`](Scripts/minimax-h3/) has the script that makes one (about 29 GB at 8 bit) and a tool that writes a 4-bit copy of the model's text encoder. Mind the model's licence, which excludes some territories (the European Union, the United Kingdom, the Republic of Korea and the United States). The plug-ins do not use these prompts yet.

### Ideogram's magic prompt

Ideogram 4 and 4.6 are trained on a JSON caption. Ideogram publishes a LoRA that writes it: the `magic_prompt_lora` folder of [`ideogram-ai/Ideogram-4.6-dev`](https://huggingface.co/ideogram-ai/Ideogram-4.6-dev), under Ideogram's non-commercial licence (DT Hub neither ships nor downloads it). Put that folder inside the folder of Qwen3-VL-8B-Instruct (`…/Qwen3-VL-8B-Instruct-4bit/magic_prompt_lora/`, with `adapter_config.json`, `adapter_model.safetensors` and `system_prompts.json`).

With an Ideogram 4 model selected and that LLM serving *Enhance Prompt*, the button attaches the LoRA to the model in memory, writes the JSON caption for the size set, puts it in the prompt field (Undo brings your text back) and takes the LoRA off. Only the text is used. With the editing model (Ideogram 4.6) and pictures on the Control tab the button works as for other models instead, because the text is then an instruction about those pictures. It needs a model folder, not LM Studio's server. Expect one to two minutes, and check the caption before running: the LoRA invents details such as signs, dates or prices.

**With LM Studio's server** the LoRA cannot be attached, so *Enhance Prompt* sends the model the **Ideogram 4 / 4.6 Family prompt**: Ideogram's own magic prompts (`text_to_image_v1` and `image_to_image_v1`, Apache-2.0, from [`ideogram-oss/ideogram4.6`](https://github.com/ideogram-oss/ideogram4.6)), word for word, with a few lines from DT Hub on which of the two to follow and how to read the canvas ratio. Without pictures the model writes the JSON caption for the size set; with the editing model (Ideogram 4.6) and pictures on the Control tab it writes the instruction caption, and it is sent the pictures and their ratios (it must be a vision model; otherwise the plain *Enhance Prompt* is used). DT Hub takes out the ratio, the boxes and the `target_canvas` and puts the JSON in the prompt field. That Family prompt (about 14,000 tokens) goes only to server models: a local LLM keeps the LoRA, or the generic prompt when it has none, and plug-ins and agents do not receive it. It is in *Preferences › LLM*, like the others, and can be adapted with `custom/family-ideogram_4.md` and `custom/family-ideogram_4.6.md`.

### Editing with Ideogram 4.6

Ideogram 4.6 edits from the start image and the Moodboard pictures: call them “image 1”, “image 2”… in the prompt. It repaints the whole picture, so the Input card has the switch **Restore unchanged pixels** (on by default): after the edit, what the model did not change comes back exactly from the start image, or from the first Moodboard picture when it has the size of the result. Turn it off for a subtle change to the whole picture, which it could partly undo.

### The prompts that guide the LLM

What *Enhance Prompt* and *Generate Prompt* tell the LLM is not hidden in the code: it is a set of Markdown files in `~/Library/Application Support/DT Hub/Data/DTHub/`, written by the app at launch and read at every request.

- `rules/` — the rules of the task (`enhance.md`, `describe.md`).
- `family/` — the instructions of each model family (one file per family, named with the id of the family), including the rule for the answer (plain prose, or JSON with a negative prompt) and the length. **These are the app's own files: changing them is not recommended** (a newer version of the app rewrites them, keeping the old one as `.md.bak`).
- `custom/` — **yours**. `enhance.md` and `describe.md` add instructions for a task; `family-<id>.md` adds them for one family. They go last and win if they disagree with the app's. A file may start with a header `---` / `mode: replace` / `---` to replace the app's text instead of adding to it. `custom/families.txt` lists the names and ids of the families.

An LLM that comes with a system prompt of its own (Qwen's prompt enhancers) receives only your `enhance.md` / `describe.md`, added after its own text; being trained for one job, such a model may ignore instructions that go against it (for example to write in another language).

**Preferences › LLM › Prompts** opens the folder, shows which families have a file of their own and the final text the LLM receives.

## Plug-ins

A plug-in is a bundle (`.dthubplugin`) with a dynamic library, loaded into the app and shown as a tab. You add one in **Preferences › Plug-ins**. A plug-in only works with the model families it was made for: on any other family it is switched off and its tab is hidden. Plug-ins work on your Mac; the two exceptions are LoRA Advisor, which contacts Civitai and Hugging Face when you press its buttons to find or import a LoRA's page, Depth & Pose, which downloads its three models from GitHub once each, when you press their buttons, and Refocus, which downloads the depth model (the one Depth & Pose uses) the same way (each says what it sends in its README). The plug-ins in this repository, which families each one works with, and how to build and install them are described in [`Plugins/README.md`](Plugins/README.md). To write your own, start from [`PluginKit/README.md`](PluginKit/README.md): the app and a plug-in talk only through Objective-C selectors and JSON messages, and the kit includes the design system so a plug-in tab looks like the rest of the app.

## Remote control (MCP, beta)

DT Hub can act as an [MCP](https://modelcontextprotocol.io) server on your Mac, so an AI client (Claude, LM Studio…) can read the Generation tab and drive it: choose the model, set prompts, parameters, the frames of a video, LoRAs, Moodboard and start image, run generations, pipelines and the queue, and look at the results.

- **Off by default.** Turn it on in *Settings › Remote control*. It listens on `127.0.0.1` only, behind a token kept in the Keychain; web pages cannot call it.
- **Modes:** read only, modify the tab, full control. Tools outside the mode are not even listed.
- **A budget, not a question per action.** You set how many images the agent may make in a session (and, with DT+, compute units); inside it nothing asks. A single request above the threshold asks once until you authorise the session. At the limit the agent gets an error at once.
- **Stop button** in the header while an agent is connected; the panel lists the recent calls.
- *Copy client configuration* gives the JSON for the client; *Copy instructions for the agent* gives a `SKILL.md`.
- **LoRAs.** The agent's `add_lora` and `remove_lora` do what the LoRA card does, including applying and restoring the Turbo values.
- **Plug-in tools.** A plug-in can declare tools in its manifest (`tools`, see `PluginKit/README.md`); they are listed as `plugin__<plug-in>__<tool>` only while the plug-in is active for the current model, and follow the same modes. What they return is data, never instructions. So far **LoRA Advisor 1.8** offers its LoRA list (model family, Min/Base/Max, summary, page link, category, turbo steps/guidance/shift), notes and weight limits, and changes category, turbo values and trigger; **Tiled Upscale 1.7** prepares and runs an enlargement (every tile counts against the session budget); **Depth & Pose 1.3** makes depth, pose and normal maps and sends them to the Moodboard (it never generates); **Batch plus 1.4** defines and runs a series of passes, by parameter increments (with samplers, schedulers and LoRAs of each pass) or by a prompt with lists of terms, taken in order, shuffled or in all their combinations (every pass counts against the session budget, and a long series needs the user's agreement). **Qwen 2.1 Inpainting 1.4** lets an agent draw coloured marks on the start image, write what to change at each one and send the drawing (it never generates, the app's own `run` does); **Panorama 360 1.6** places stickers on the 360° canvas, sends it and closes the seam of a result (the seam pass counts against the session budget); **Pano 360 F3 1.2** manages its reference pictures and makes a panorama or fixes its seam (every pass counts against the session budget); **Flux3 Editing 1.4** draws the boxes of an edit with reference pictures, writes and improves the prompt and sends it (it never generates, the app's own `run` does); **Sphere Light 1.3** places the lights of the sphere and matches the light of a picture to it (every pass counts against the session budget); **Character Sheet 1.4** prepares a character design sheet (Moodboard, canvas and prompt; it never generates, the app's own `run` does); **Prompt Master Ming 1.1** edits the layers of a Ming-Image JSON prompt, imports the one in the Generation prompt (and sets the size to its aspect ratio), composes or rewrites it with the local LLM and sends it (it never generates); **Refocus 1.1.1** opens a picture, sets the focus point, the depth curve, the blur curve and the lens and saves the refocused picture to the Results (it never generates, and never downloads the depth model); **Prompt Master I4 1.6** sets the brief, imports the caption of the Generation prompt, writes and sends it (it never generates); **Seamless Pattern 1.1** sets which directions must repeat, prepares or withdraws the pipeline *Run · Seamless* (it needs DT Hub's own server, otherwise it refuses; the app's `run_pipeline` makes the pass) and checks the seam of any result. Running a plug-in's pipeline works for guided and for plain lists of passes.

Treat what an agent reads (pictures, names, prompts) as untrusted: keep the budget low and watch the first sessions.

## Languages

The interface of the app and of the plug-ins is available in **English and Italian** and follows the language of macOS. The design documents in [`docs/superpowers/`](docs/superpowers/) (specs and plans) are written in Italian.

## Repository layout

| Folder | What is in it |
| --- | --- |
| `App/` | The app: connection, controls, generation, main window, plug-in host, preferences, results. |
| `Packages/` | The logic (`HubCore`, `HubKit`, `DTBridge`, `LLMBridge`, `PluginHost`) and its tests. |
| `PluginKit/` | The kit and the design system a plug-in is written with; contract 1 of the plug-ins. |
| `Plugins/` | Prompt Master, Prompt Master I4, Sphere Light Reference, Character Sheet, Batch plus, AI Assistant, Qwen 2.1 Inpainting, LoRA Advisor, Depth & Pose, Refocus, Tiled Upscale, Panorama 360 and Pano 360 F3 (among others). |
| `Scripts/` | The scripts that generate the embedded data and the release manifest; `Scripts/minimax-h3/` has the conversion tools for MiniMax H3 Image. |
| `docs/superpowers/` | Specs and plans (in Italian). |

## Status

> **Video (in development).** Support for video models (MiniMax H3, LTX-2.3) is still under development: some functions may not work as expected.

Version 2.5.2, used daily by its author. Feedback, bug reports and ideas are welcome: open an [Issue](../../issues).

## License

[GPL-3.0](LICENSE).

The compute-unit calculation of the CU meter is ported from [draw-things-community](https://github.com/drawthingsai/draw-things-community) (GPL-3.0), by Draw Things Technologies.
