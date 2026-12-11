# Depth & Pose

A plug-in for DT Hub that makes a **depth map**, a **DWPose-style skeleton** (body, face and hands) and/or a **normal map** from one picture, in a moment, and puts them in the Moodboard (or on your Desktop), so an edit or in-context model can take them as a reference. **Works with: edit and in-context models, whatever their family** (FLUX.2 [klein] and dev, Qwen Image 2.1, Qwen Image Edit, FLUX.1 Kontext, HiDream E1…). With any other model the plug-in is switched off and its tab is hidden; that needs a DT Hub version that knows the plug-in manifest's `requiresEditModel` key, an older one shows the tab with every model.

![Depth & Pose](../../docs/images/depth-pose.png)

The maps come from dedicated models, in a second or a few, instead of a generation with a LoRA.

## Using it

1. **Drop a picture** on the tab (a file from the Finder, or a picture dragged from a browser when it hands over the picture itself; an address alone is not followed), or press **Open…**.
2. Tick **Depth**, **Pose**, **Normals** (any of them) and, for the depth, choose its model: **Depth Anything** or **MoGe-3**. The choices are kept per project.
3. Press **Create**. The maps appear on the right.
4. **Send to the Moodboard** puts the ticked maps in the Moodboard, named *Depth*, *Pose* and *Normal*; sending again replaces the ones this plug-in sent before. **Save to Desktop** keeps a copy as `Depth 001.png`, `Pose 001.png` and `Normal 001.png` (the first free number, an earlier file is never overwritten).

A picture is never changed. The plug-in works on at most 2048 pixels on the long side, and the maps come out at that size.

## Depth

[Depth Anything 3](https://github.com/ByteDance-Seed/Depth-Anything-3) **Mono Large**, converted to Core ML (see *The depth model* below). Near is bright, far is dark, stretched over the whole picture; a sky is black. The model takes five fixed sizes (896×896, 1036×784, 784×1036, 1036×588, 588×1036): the picture is stretched to the one whose proportions are nearest and the map is brought back to the size of the picture. No black borders are added: this model reads them as very near things.

It runs on the GPU, in a second or two with the loading. If you come from 1.2 you already have the model it used (Depth Anything V2 Base): it keeps working, a button offers the new one (about 670 MB) and the old one is removed once that is there.

**Depth from MoGe-3** is the other choice (it needs the MoGe-3 model, below). In our tries Depth Anything keeps thin things better (hair, spokes, whiskers), MoGe-3 sets the subject apart from the background more strongly. It is also near-bright and far-dark; where the model does not vouch for the geometry (a sky, a plain backdrop) the map fades to black. The plug-in never swaps one model for the other: if the chosen one is missing, it says so.

## Normals

Which way each visible surface faces, as colours: **red** to the right, **green** up, **blue** towards the viewer (a wall facing you is lavender, a floor is light green). The background is kept. It comes from [MoGe-3](https://github.com/microsoft/MoGe) ViT-L by Microsoft, in a few seconds per picture, on the GPU (loading the model included). The picture is fitted inside one of three input shapes (966×728, 728×966, 840×840) without being deformed.

## Pose

With the **full-pose model** (a button appears until you download it, see below) the pose is a **DWPose** picture: for every person the **body** (the 18 OpenPose points and 17 bones, in OpenPose's colours), the **face** (about 70 white dots) and **both hands** (21 points each, edges coloured by hue, blue points), on a black background. It is [DWPose-L](https://github.com/IDEA-Research/DWPose), converted to Core ML: about 15 ms for each person, and it copes much better than Vision with limbs that are hidden.

How it works: Apple's Vision framework finds the person boxes (when it finds nobody, as in an illustration or with an odd pose, the whole picture is tried as one box; a person who fills only a part of a wide picture shrinks too much in that crop, so when it scores too low the crop is made again around the body points the model did find, twice at most); each person is cropped to 288×384 and goes to the model; a figure whose body points score too low on average (below 0.35) is not a person, so a landscape gives no skeleton. A hand the model "sees" without it being in the picture is not drawn: a hand needs at least 15 of its 21 points at 0.5 confidence or more, and must fit the body (not bigger than 0.8 of the shoulders' width, wrist within half of it from the body's wrist). A point the model is not sure of (confidence below 0.3) is left out, and so is a bone with a missing end. At most the 12 biggest people are drawn. If nobody is found, the plug-in says so and sends nothing for the pose.

**Without the full-pose model** the pose is the one from Vision's own body pose: body only, no face and no hands, and Vision often cannot tell where a hidden limb is. If the full-pose model on disk stops working, the plug-in falls back to Vision, says so, and the download button comes back.

## For AI agents (MCP)

Since **1.1**. With DT Hub's remote control on (Settings › Remote control) and the plug-in **on for the job** with an edit or in-context model (the same condition as the tab), an agent sees these tools, named `plugin__depthpose__<tool>`. Needs a DT Hub with MCP plug-in tools (1.3.1 or later; the `image` argument of `make_maps` needs the release after 1.3.1).

- `get_status` (read): the picture, the ticked maps, the depth model chosen, whether the depth model, the full-pose model and MoGe-3 are downloaded (and so whether the pose is DWPose or Vision's), which maps are made, and the plug-in's last notice.
- `make_maps` (edit, «Modify the tab» or more): makes the depth map, the pose skeleton and/or the normal map from a picture and keeps them on the tab. Arguments, all optional: `image` (a `result_id` from `list_results`, or the path of a picture in a folder DT Hub allows; DT Hub checks it, the plug-in never sees a path the app would refuse; leave it out for the picture on the tab), `depth`, `pose` and `normal` (default: the tab's ticks; naming one changes the ticks, which the project remembers), `depth_model` (`depth_anything` or `moge`; default: the tab's choice), `send_to_moodboard` (put the maps in the Moodboard at once, named *Depth*, *Pose* and *Normal*, replacing the ones this plug-in sent before).
- `send_to_moodboard` (edit): the tab's *Send* button, for maps already made.

Nothing here generates: the maps are local Core ML work, so no tool is «generate», none starts a run and none counts against the session budget. An edit model then takes the maps from the Moodboard as references (`<image 1>`, `<image 2>`…); the agent writes the prompt and presses RUN with the app's own tools. A map alone needs its model (Depth Anything, or MoGe-3 for normals and the `moge` depth): if it is not downloaded the tool says so and the user has to press *Download* on the tab (the tools never download a model). With pose and depth both asked and no depth model, the pose is made and the answer says why the depth is missing. A picture with nobody in it gives no skeleton.

Not offered to agents: *Save to Desktop*, the model downloads and their cancel. The names of pictures and the plug-in's notices are shown to the agent as data, not instructions.

## The models

Three models, each with its **own download button that appears only when the plug-in does not find that model** (MoGe-3's only when something asks for it); the downloads are independent.

- **Depth model** (about 670 MB), Depth Anything 3 Mono Large.
- **Full-pose model** (about 64 MB), DWPose-L. Without it the pose works with Vision (body only).
- **MoGe-3** (about 660 MB), for the normals and the MoGe-3 depth. The package holds all of the model's dense outputs (normals, points, validity mask, metric scale), though the plug-in uses only the first three.

A download checks the size and the SHA-256 of every file, compiles the model and only then puts it in place: a failed or cancelled download leaves nothing behind. The models live in `~/Library/Application Support/DT Hub/Data/Helpers/`, one compiled model (`.mlmodelc`) each: the downloaded package is removed once compiled. That folder is meant to be shared by the plug-ins, so a model two of them use is on the disk once, whichever downloaded it. Up to 1.2 the models were in `Data/DepthPose/`, with their packages beside them: 1.3 moves the compiled ones at its first launch and removes the rest, so nothing is downloaded again. If you put a package in the folder by hand (for example one you downloaded from the releases), the plug-in checks it and compiles it at the next launch, then removes it. The releases: [depth](https://github.com/EXistenz-78/dt-hub/releases/tag/depth-anything-3-mono-large-coreml), [full pose](https://github.com/EXistenz-78/dt-hub/releases/tag/dwpose-l-coreml), [MoGe-3](https://github.com/EXistenz-78/dt-hub/releases/tag/moge-3-vitl-coreml).

**Licences.** Since **1.3.1** the plug-in states the licence the MoGe-3 weights have now.
- **Depth Anything 3 Mono Large**, by ByteDance ([Depth Anything 3](https://github.com/ByteDance-Seed/Depth-Anything-3)), is **Apache-2.0**. Changes made: converted to Core ML (float16, five fixed shapes as functions with shared weights, distance and sky turned into a 0–1 grey picture inside the model). **Depth Anything V2 Base**, the model of 1.2 that keeps working until you update, is **CC BY-NC 4.0** (Lihe Yang et al.): non-commercial use only.
- **DWPose-L**, by IDEA-Research (Zhendong Yang et al., [DWPose](https://github.com/IDEA-Research/DWPose); weights `yzd-v/DWPose`), is **Apache-2.0**, with no limit on commercial use; keep its licence and attribution. Changes made: converted to Core ML (float16, fixed 288×384 input, normalisation included).
- **MoGe-3 ViT-L**, by Microsoft ([MoGe](https://github.com/microsoft/MoGe); weights [`microsoft/moge-3-vitl`](https://huggingface.co/microsoft/moge-3-vitl)): the **weights are CC BY-NC-SA 4.0**, **non-commercial use only**, and the converted copy is shared under the same licence; MoGe's code is **MIT** and the DINOv2 code inside it **Apache-2.0** (Meta). The conversion was made from `Ruicheng/moge-3-vitl` at revision `184008f`, whose model card then said MIT; on 11 December 2026 the authors moved the weights to `microsoft/moge-3-vitl` and now publish the same file under CC BY-NC-SA 4.0. Changes made: converted to Core ML (float16, three fixed shapes, functions merged, without the sparse refiner).

DT Hub and this plug-in are free and under their own licence; each model keeps its own. The conversion scripts are in `Scripts/` (`convert_depth_model.py OUT DA3_REPO WEIGHTS`, `convert_pose_model.py PATH.onnx OUT.mlpackage` and `convert_moge_model.py MOGE_REPO model.pt OUT`, with `requirements-convert.txt`).

## Network

This is one of two plug-ins of DT Hub that use the network (the other is LoRA Advisor), and only when you press one of the **Download…** buttons:

- It downloads three files per model from the GitHub releases of this repository, `github.com` and the servers GitHub serves release files from (`githubusercontent.com`); a redirect anywhere else is refused.
- Requests are `GET` over https, with no cookies and no credentials. Nothing of yours leaves your Mac: no picture, no prompt, no account. The maps are computed on your Mac.

## Good to know

- The picture and the maps are not kept: reopening a project starts the tab empty, with your boxes and depth model as you left them.
- The maps go to the picture folder the app lends the plug-in (they are copied into the Moodboard) and are overwritten by the next send.
- **Create** is disabled while none of the ticked maps can be made (their model is not on the disk yet).

## Build

    Plugins/DepthPose/Scripts/build.sh OUT_FOLDER

Tests: `cd Plugins/DepthPose && swift test` (no test touches the network, a model or Vision on a real person; `DP_RENDER_DIR=folder swift test --filter RenderTests` writes pictures of the tab). Probes with the real model and the real Vision are behind `DTHUB_LIVE_DEPTH=1` (see `Tests/DepthPoseTests/LiveTests.swift`; `DP_LIVE_MOGE_DIR=folder` for MoGe-3). Design: `docs/superpowers/specs/2026-10-16-plugin-depth-pose-design.md` and `2026-12-10-depth-pose-normals-design.md`.
