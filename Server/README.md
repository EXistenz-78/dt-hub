# Custom gRPCServerCLI (Kandinsky ImageSR 2.0, Ming-Image Design and Design-Layer, Krea 2 Edit, MOSS Image Edit, MiniMax H3 Image, schedulers)

This is a custom build of `gRPCServerCLI` (the Draw Things image server), so that [DT Hub](https://github.com/EXistenz-78/dt-hub) can use things the official server does not have:

- **Ideogram 4.6 dev** (new, text to image and editing; see below), and the corrected colours of Ideogram 4 / 4 Fast.
- **Ming-Image 0.1 Design** (`ming_image`): text to image, transparent (RGBA) output, image editing with reference pictures, and Z-Image LoRAs (new in this build, see below).
- **Ming-Image 0.1 Design-Layer** (new): splits a flat design into transparent layers (see below).
- **Krea 2 Edit LoRAs** with reference pictures, for example [Krea 2 General Edit V2](https://huggingface.co/conradlocke/krea2-identity-edit).
- **MOSS Image Edit LoRAs** with reference pictures (see `MOSS-Image-Edit-LoRA-guide.md` in the DT Hub release).
- **MiniMax H3 Image** (`minimax_h3_image`).
- **Kandinsky ImageSR 2.0** (`kandinsky_sr`, new in this build, see below): one-step image restoration and upscaling, no prompt.
- **Schedulers** (Simple, SGM Uniform, Normal, Karras, Exponential, Linear Quadratic, Beta) and the ComfyUI samplers of the fork, chosen per request: DT Hub's Scheduler menu under the Sampler.
- **Safer file upload** (`--no-file-upload` turns it off) and checked LoRA names, from the fork.

## Model and LoRA descriptions: `DTH_models.json` and `DTH_loras.json`

This build reads the descriptions of imported models and LoRAs only from `DTH_models.json` and `DTH_loras.json` in the models folder (that one only, not `~/Documents/Models`), **never from Draw Things' `custom.json` or `custom_lora.json`**. DT Hub makes the two files before it starts the server. If you run this program on its own, without them it knows only the models built into the engine: copy your `custom.json` / `custom_lora.json` under those names.

A card with `"dth_source": "server"` is a copy DT Hub took from the server itself: for a model built into the engine the server ignores it and uses its own, newer description.

## Documents folder

This build uses only the models folder it is started with: it never lists, reads or creates `~/Documents/Models`, so macOS does not ask for access to the Documents folder. Put your model files in the folder you give it.

## Ideogram 4.6 dev (new)

[Ideogram 4.6 dev](https://huggingface.co/ideogram-ai/Ideogram-4.6-dev) (Ideogram, its own non-commercial licence; commercial use only below US$1,000,000 of yearly revenue and on the licence's conditions) is run with the engine's Ideogram 4 graph: its model version is `ideogram_4`, and a file that holds the reference projector (`__ref_proj__`) is recognised as 4.6. Text to image and editing.

- **Converting the model:** [Model Converter](https://github.com/EXistenz-78/Fibo-Converter/releases/latest) 1.7, tab *Ideogram 4.6*. It writes `ideogram_4_6_dev_i8x.ckpt` (about 9 GB) or `_f16.ckpt` (about 19 GB) and the `custom.json` entry, which DT Hub imports into `DTH_models.json`. The text encoder (`qwen_3_vl_8b_instruct_q8p.ckpt`) and the VAE (`flux_2_vae_f16.ckpt`) are Ideogram 4's.
- **Settings:** 12 steps, guidance 1, Shift 1, DDIM Trailing. The step spacing is Ideogram's own (logit-normal, shifted with the resolution), so Resolution Dependent Shift changes nothing.
- **Time and memory:** on a Mac Studio, about 1.5 minutes at 1024 px and 8 minutes at 2048 px with the 8-bit file.
- **Editing:** the model entry carries `"modifier": "kontext"`. The start image, then the Moodboard pictures that are on, are the references (“image 1”, “image 2”… in the prompt): each keeps its proportions, with sides multiple of 32, no larger than the output, and 20480 tokens in all. Guidance has no effect with references. Putting back the unchanged pixels is done by DT Hub, not by the server.
- **Ideogram 4 and 4 Fast:** their VAE statistics were in the wrong order (upstream fix `fb309a61`), so the same seed now gives slightly different colours than with earlier builds.

## Ming-Image (new)

[Ming-Image 0.1 Design](https://huggingface.co/inclusionAI/Ming-Image-0.1-Design) (inclusionAI, MIT) is a 6B design model (posters, UI, lettering, logos) with a Ling MoE text encoder, a Qwen2.5 vision tower for editing and a 4-channel VAE that can give a transparent background. The patch adds `ModelVersion.mingImage` and everything to run it: the text encoder (with the MoE routing), the DiT conditioning (Z-Image's graph), the 4-channel VAE, editing with reference pictures (the canvas and the Moodboard: the vision tower reads them for the text side, the VAE adds them to the image tokens), the converters for the ComfyUI files of [Comfy-Org/Ming-Image](https://huggingface.co/Comfy-Org/Ming-Image) and its 8-bit S rule. Each part was checked against a PyTorch reference written from inclusionAI's code.

- **Converting the model:** use [Model Converter](https://github.com/EXistenz-78/Fibo-Converter/releases/latest), tab *Ming-Image*. It writes the files with the names the engine looks for and the `custom.json` entry (with the activation scaling below), which DT Hub imports into `DTH_models.json`.
- **Settings:** 12 steps, DDIM Trailing, guidance 1, shift about 3.86; 1024 or 2048 pixels on the long side. Transparency needs 1024 px or more and a prompt that asks for it ("RGBA, 4-channel, transparent background").
- **Activation scaling:** in FP16 the model overflows (a black image, no result) when image and text tokens grow, for example above 1216 px with a long prompt. The model's entry must carry Z-Image Base's `activation_*_scaling` (Model Converter writes it).
- **Z-Image LoRAs:** Ming's DiT is Z-Image's graph with the same weight names, so a Z-Image LoRA runs on Ming as its own (`LoRAZoo.versionForModel(_:runningWith:)`). Its text-encoder part is not used.

## Ming-Image Design-Layer (new)

[Ming-Image 0.1 Design-Layer](https://huggingface.co/inclusionAI/Ming-Image-0.1-Design-Layer) (inclusionAI, MIT) takes a finished design (the start image) and a plan of its layers, and returns each layer as a transparent (RGBA) picture. Its DiT is Design's with learned padding tokens; its text encoder is Design's with a different connector, projections and query tokens (the language model and the vision tower are the same).

- **How it runs:** one generation returns *batch size* pictures: the first is the whole design put back together, the others are the layers from the front to the back. So for N layers set the batch size to N + 1 (up to 16). The engine denoises all of them as one sequence (`frames` in Z-Image's graph, the picture to split after them), with the learned padding, and guides against an all-zero caption as inclusionAI's pipeline does.
- **Prompt:** `Decompose this image into N layers with the following specifications:` then `Number of layers: N` and one line per layer, `Layer 1: <the front one>` to `Layer N: <the background>`.
- **Settings:** 12 steps, DDIM Trailing, shift about 3.86, **guidance 3** (inclusionAI's 2.0 on Draw Things' scale), strength 1, 1024 px at the design's aspect ratio.
- **Converting the model:** [Model Converter](https://github.com/EXistenz-78/Fibo-Converter/releases/latest), tab *Ming Layer*, after Ming-Image Design: it converts the Layer model and builds the Layer text encoder from Design's, taking only the parts that differ.
- **Guidance for Ming-Image in general:** with a guidance other than 1, Ming-Image now runs a second pass against an all-zero caption (before, guidance was ignored). Design at guidance 1 is unchanged.

## Scheduler

The fork's engine spaces the steps with ComfyUI's schedulers independently of the sampler, but only for local use. The patch in `krea2-edit.patch` carries the choice over gRPC: `GenerationConfiguration` gets an appended field `scheduler` (0 the sampler's own, 1 simple, 2 sgm_uniform, 3 normal, 4 karras, 5 exponential, 6 linear_quadratic, 7 beta), and the server runs the request on a copy of the generator that has it. A client or server without the field sees 0, so nothing changes for them. The Substep samplers and Stable Cascade keep their own schedule; MiniMax H3 Image ignores Shift, as in ComfyUI.

## Seamless tile (new)

`GenerationConfiguration` gets an appended field `seamlessTile` (0 off, 1 left-right, 2 up-down, 3 both): the sampler and decoder wrap around the picture edges on those axes, so the result tiles with no visible seam. It works for Z-Image, FLUX.2, FLUX.3 and Krea 2; the size must be a multiple of 16 px, and the picture is decoded whole (no tiled decoding). A client or server without the field sees 0, so nothing changes for them.

## Kandinsky ImageSR 2.0 (new)

[Kandinsky ImageSR 2.0](https://huggingface.co/kandinskylab/Kandinsky-ImageSR-2.0) (Kandinsky Lab, MIT; FLUX.1 schnell VAE, Apache 2.0) is a one-step, prompt-free image super-resolution model: an 8B self-attention DiT with its text conditioning and timestep baked into tables. The patch adds `ModelVersion.kandinskySR` (`kandinsky_sr`) and a generator of its own, outside the sampler loop. The DiT was checked against a PyTorch reference built from the official code.

- **How it runs:** the start image arrives already at the target size (the client upscales it; the server only restores it) and is processed in 1024 px tiles with a stride of 768 px, one DiT step each, blended with a Hanning window that does not fade at the picture edges. A side under 1024 px is padded and cropped back. The VAE uses the scaling factor 0.3611 and no shift, and decodes in FP32 (FP16 loses fine detail). Stop takes effect between tiles.
- **Strength is the timestep:** `strength` is not a denoising strength here but one of the 26 baked values from 0.005 to 0.38 (the nearest one within 0.0005); the server refuses any other. DT Hub sets it from its **Creativity** control (0 to 8, default 4) and the upscale factor (x1, x2, x4), for example 0.05, 0.15 and 0.244 at the default.
- **Ignored:** prompt, negative prompt, sampler, LoRA, controls and mask. A start image is required.
- **Files:** `kandinsky_image_sr_2_0_f16.ckpt` (about 8 GB) or `kandinsky_image_sr_2_0_i8x.ckpt` (8-bit S, about 4 GB), with `flux_1_vae_f16.ckpt`. They are made from the official transformer with `ModelConverter --kandinsky-sr`, then `QuantI8x -m kandinsky_sr` for 8-bit.
- **Memory and time:** the peak is about 13 GB (f16) or 9 GB (i8x) with 1024 px tiles, nearly the same at any picture size. On a 64 GB Apple Silicon Mac, f16 took about 5 seconds per tile after the first (4096x3072: 20 tiles, about 100 seconds).

## Krea 2 Edit (new)

The patch in `krea2-edit.patch` lets Krea 2 take reference pictures (the canvas and the Moodboard images) the way the ComfyUI node pack [comfyui-krea2edit](https://github.com/lbouaraba/comfyui-krea2edit) does: each picture is encoded by the VAE and added to the model's token sequence next to the image being generated, aligned with it. Without a reference picture, Krea 2 behaves exactly as before (the same prompt, settings and seed give the same image).

What it does **not** do (the text encoder does not see the picture, no `ref_boost`, no placement options): an edit like "make the cat black" works; instructions that depend on understanding the scene may work less well than in ComfyUI. A Moodboard picture is centre-cropped to the aspect ratio of the output, so choose an output size with the same ratio as your picture to keep it whole (the canvas picture is scaled to the output size by Draw Things before the engine sees it).

To use a Krea 2 Edit LoRA, set its category to **Edit** in DT Hub's LoRA Advisor (DT Hub 1.7.1 or later): DT Hub then sends it with the modifier it needs. With an older DT Hub or another client, its entry in the LoRA list the server reads must have `"modifier": "kontext"`, like this:

```
{ "file": "krea2_general_edit_v2_lora_f16.ckpt", "name": "K2 General Edit v2", "prefix": "", "version": "krea_2", "is_lo_ha": false, "modifier": "kontext" }
```

With the manual entry, restart DT Hub. Put the picture in the DT Hub Moodboard or Canvas; recommended settings for General Edit V2: Krea 2 Turbo, 8 steps, guidance 1. Use one Edit LoRA at a time.

## FLUX.2 with reference pictures and guidance above 1 (fix)

Part of `krea2-edit.patch` (its last hunks, in `UNetProtocol.swift`). In the engine's revision `f4d03b02`, a FLUX.2 model that guides with CFG (the Base models at guidance above 1) aborted the whole server (`_ccv_cnnp_concat_build` assertion, `SIGABRT`) as soon as the request had a start image or a Moodboard picture: CFG runs the unconditional and the conditional branch one after the other with half of the batch each, but the reference latents kept the whole batch, so the two did not fit. The patch gives each branch the first half of the reference latents (both halves are the same picture), when compiling the graph and at each step. The distilled FLUX.2 models (guidance 1) were never affected. It is not tied to any plug-in.

## Credits

**The engine work (MOSS edit LoRAs, MiniMax H3 Image and the rest of the fork) is by ianiv, the author of [Atelier](https://github.com/ianiv/Atelier).** The Krea 2 Edit, scheduler, seamless tile, Ming-Image and Kandinsky ImageSR patches are by the DT Hub author. This is not an official Draw Things build and not an Atelier release.

- Source: <https://github.com/ianiv/draw-things-community>, branch `atelier-engine`, revision `f4d03b02` (22 November 2026) **plus** `krea2-edit.patch` (in this folder).
- That fork comes from Draw Things' community repository, <https://github.com/drawthingsai/draw-things-community>.
- This revision is newer than the previous DT Hub engine (`8f899411`): it brings the upload checks and `--no-file-upload`, schedulers and four ComfyUI samplers, H3 Image fixes, a fix for masks at few steps, and upstream's Inkling 2 Small and GLM 5.3. `krea2-edit.patch` holds the Krea 2 patch, the scheduler patch, the Ming-Image patch (Design and Design-Layer), the seamless tile patch, the Kandinsky ImageSR patch, tiled VAE encoding for SeedVR2 pictures past 16.7 megapixels, and the SwiftPM targets of the conversion tools (`ModelConverter`, with the Qwen Image 2.1 VAE and Kandinsky ImageSR conversions, and `QuantI8x`) that Model Converter bundles.
- License: **GPL-3.0**, see `LICENSE.md`. The source of exactly this binary is the revision above with the patch applied; to rebuild it:

```
git init engine && cd engine
git remote add origin https://github.com/ianiv/draw-things-community
git fetch --depth 1 origin f4d03b02
git checkout FETCH_HEAD
git apply ../krea2-edit.patch      # path to the patch of this folder
swift build -c release --product gRPCServerCLI
```

(Xcode needed; the program is `.build/release/gRPCServerCLI`, with the `*.bundle` folders next to it.)

## Use

**DT Hub 1.8.0 and later carry this server inside the app** (`DT Hub.app/Contents/Helpers`), and use it when **Preferences › Draw Things › gRPCServerCLI program** is empty. Nothing to download or set up.

To run it on its own, or with an older DT Hub (`Custom-gRPCServerCLI.zip` of an earlier release):

1. Keep `gRPCServerCLI-macOS` and the four `*.bundle` folders together.
2. If macOS blocks it: `xattr -dr com.apple.quarantine <folder>` and `chmod +x <folder>/gRPCServerCLI-macOS`.
3. In DT Hub: **Preferences › Draw Things**, mode **Start gRPCServerCLI**, set **gRPCServerCLI program** to that file and restart the server.

Apple Silicon only. Tried by the DT Hub author on macOS 26: Krea 2 Turbo with the General Edit V2 LoRA recolours a picture and keeps the scene; Krea 2 without an Edit LoRA gives the same image as the previous engine for the same prompt, settings and seed. MiniMax H3 Image, MOSS Image edit and Krea 2 Edit were tried by the DT Hub author with this engine before the scheduler field was added. Ming-Image was tried by the DT Hub author: text to image up to 2048 px, transparent output at 1024 px, editing with a reference picture, and a Z-Image LoRA with and without a reference.
