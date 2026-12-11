# Depth & Pose 1.3 (normal map, depth model choice) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Depth & Pose makes a normal map with MoGe-3 ViT-L, and lets the user choose Depth Anything or MoGe-3 for the depth map.

**Architecture:** A conversion script builds a Core ML package with every dense head of MoGe-3. A `MoGeEstimator` runs the model once and gives the normal map and/or the depth map; `DPState` gets a third kind of map and model, optional in its init so existing callers keep working.

**Tech Stack:** Swift 6.2 (SwiftPM, Swift Testing), Core ML; Python 3.12 + coremltools 9 for the conversion.

**Spec:** `docs/superpowers/specs/2026-12-10-depth-pose-normals-design.md`

## Global Constraints
- Work on branch `depth-pose-normals`; never add the untracked files already in the repo (`git add` by name).
- Package `MoGe3ViTLF16.mlpackage`; functions `landscape` (w896×h672), `portrait` (672×896), `square` (784×784); input `image`; outputs `normal`, `points`, `mask`, `metric_scale`.
- Normal colours: x right = red, y up = green, z to the viewer = blue.
- Compute units `.cpuAndGPU` (never the Neural Engine).
- Shape rule: width/height > 1.15 landscape, < 0.87 portrait, else square. Output at the picture's size, long side ≤ 2048.
- Moodboard name `Normal`; file `com.exiztenz.dthub.depthpose-normal.png`; Desktop prefix `Normal `; plug-in version `1.3`.
- Download base URL `https://github.com/EXistenz-78/dt-hub/releases/download/moge-3-vitl-coreml/`.
- Every new string in English and Italian (`StringsTests` checks).
- Depth model choice: `depthAnything` (default, also for old state files) or `moge`; MCP values `depth_anything`, `moge`.
- MoGe depth: shift recovery on 64×64 valid samples, then 1/z stretched between the 0.2 and 99.8 percentiles, times the mask probability; near is bright.
- No push, release or upload.
- Tests run from `Plugins/DepthPose`: `swift test`.

## Review Focus
- A state file saved by 1.2 (no `normal` key): both old choices survive, normals off.
- Only `normal` ticked and its model missing: Create disabled, the status says to download it, no empty "Done.".
- Normals ticked and missing but Depth/Pose possible: the others are made and the notice says why Normals is not.
- A new picture (or project) while the normals run: the late result is thrown away.
- Depth with MoGe-3 chosen and its model missing, Depth Anything present: Create does not silently use the other one; the notice says what is missing.
- A very wide or very tall picture (e.g. 3000×600): landscape/portrait input, padding cut away, map 2048 wide.

---

### Task 1: Conversion script and model manifest

**Files:**
- Create: `Plugins/DepthPose/Scripts/convert_moge_model.py`
- Modify: `Plugins/DepthPose/Sources/DepthPose/DPModelStore.swift` (new `extension DPModelManifest`)
- Test: `Plugins/DepthPose/Tests/DepthPoseTests/DPModelStoreTests.swift`

**Interfaces:**
- Produces: `DPModelManifest.moge3BaseURL: URL`, `.moge3PackageName: String`, `.moge3ViTLF16: [DPModelFile]` (Manifest.json, model.mlmodel, weight.bin; assets `MoGe3ViTLF16-<name>`).

- [ ] **Step 1: Write the script.** Start from `build/moge3-spike/convert_full.py` and `v3stub.py` (merge the stub into the script). Usage `python convert_moge_model.py MOGE_REPO_DIR model.pt OUT_DIR`; docstring like `convert_depth_model.py` (source commit 74fbce0, licences as in the spec, why the refiner is stubbed and why the position embedding is a constant, computed as `interpolate_pos_encoding(tokens, height, width)`). Like the depth script it prints size and SHA-256 of the three files and copies them under the asset names.
- [ ] **Step 2: Run it** with the scratch environment (Python 3.12, `requirements-convert.txt` pins plus `huggingface-hub opencv-python-headless scipy` and `utils3d_moge`; add them to `requirements-convert.txt` under a comment for this script) into `build/moge3/`.
  Expected: three SHA-256 lines, weight.bin about 660 MB.
- [ ] **Step 3: Failing test** `theNormalModelManifestNamesThreeFilesOfOnePackage`: `moge3ViTLF16.count == 3`; every `path` starts with `"MoGe3ViTLF16.mlpackage/"`; every `asset` starts with `"MoGe3ViTLF16-"`; every `sha256?.count == 64`; the weight file size > 600_000_000; `moge3BaseURL.absoluteString.hasSuffix("/moge-3-vitl-coreml/")`.
- [ ] **Step 4:** `swift test --filter DPModelStore` → FAIL (no member).
- [ ] **Step 5:** Add the extension with the sizes and hashes of Step 2. Run again → PASS.
- [ ] **Step 6:** Commit `feat(depthpose): convert MoGe-3 to Core ML and list its files` (script, requirements, manifest, test, spec, plan).

### Task 2: MoGe estimator and Core ML model

**Files:**
- Create: `Sources/DepthPose/MoGeEstimator.swift`, `Sources/DepthPose/CoreMLMoGeModel.swift`
- Modify: `Sources/DepthPose/DepthEstimator.swift` (`padded` becomes internal)
- Test: `Tests/DepthPoseTests/MoGeEstimatorTests.swift`

**Interfaces:**
- Produces:
  `struct DPGeometry { let normal: CGImage; let width: Int; let height: Int; let points: [Float] /* 3×H×W, planar x,y,z */; let mask: [Float] /* H×W */ }`
  `protocol DPGeometryModel: Sendable { func inputSize(forWidth: Int, height: Int) -> (width: Int, height: Int); func predict(_ image: CGImage) throws -> DPGeometry }`
  `struct MoGeEstimator: Sendable { var model: any DPGeometryModel; func maps(for image: CGImage, normal: Bool, depth: Bool) throws -> (normal: CGImage?, depth: CGImage?) }`
  `struct CoreMLMoGeModel: DPGeometryModel { init(compiledModel: URL); static func shape(width: Int, height: Int) -> (name: String, width: Int, height: Int) }`

- [ ] **Step 1: Failing tests** (a `FakeGeometryModel` records the input size, returns its input as `normal` and given points/mask; `depth` is nil until Task 3).
  - `theShapeFollowsTheProportions`: `shape(1600,900).name == "landscape"`, `(900,1600)` → `"portrait"`, `(1000,1000)` and `(1100,1000)` → `"square"`, `(1160,1000)` → `"landscape"`, `(860,1000)` → `"portrait"`.
  - `theMapHasThePicturesSize`: 80×60 in → 80×60 RGB out; `depth` nil when not asked.
  - `aBigPictureIsReduced`: 3000×600 in → 2048×410 out; the model saw 896×672.
  - `thePaddingIsCutAway`: uniform red 400×100 → every corner of the map is red, not black.
- [ ] **Step 2:** `swift test --filter MoGeEstimator` → FAIL.
- [ ] **Step 3:** Implement. Reuse `DepthEstimator.fit` and `padded`; crop the answer (picture, points, mask) to the fitted region; draw at the source size in sRGB without stretching. `CoreMLMoGeModel` keeps only the URL and loads in `predict` the one function the shape asks for (`.cpuAndGPU`), so one copy of the weights is in memory; input 32BGRA as in `CoreMLDepthModel`; read `normal` (32BGRA) and the Float32 arrays `points`, `mask` honouring their strides.
- [ ] **Step 4:** Run → PASS. **Step 5:** Commit `feat(depthpose): MoGe estimator`.

### Task 3: Depth from MoGe's points

**Files:**
- Create: `Sources/DepthPose/MoGeDepth.swift`
- Modify: `Sources/DepthPose/MoGeEstimator.swift`
- Test: `Tests/DepthPoseTests/MoGeDepthTests.swift`

**Interfaces:**
- Produces: `enum MoGeDepth { static func shift(points: [Float], mask: [Float], width: Int, height: Int) -> (shift: Float, focal: Float); static func map(points: [Float], mask: [Float], width: Int, height: Int) -> CGImage }` (grey, 8 bit).

The algorithm is `solve_optimal_focal_shift` of `moge/utils/geometry_numpy.py`: with `uv` the view-plane grid of the cropped region (`normalized_view_plane_uv`: u spans ±(w/diag)·(w−1)/w, v likewise), minimise over `s` the residual `f·xy/(z+s) − uv`, `f = Σ(p·uv)/Σ(p·p)` with `p = xy/(z+s)`. Sample 64×64 by nearest neighbour, valid = mask > 0.5; start at 0, Levenberg–Marquardt in one unknown; fewer than 2 valid samples → shift 0, focal 1.

- [ ] **Step 1: Failing tests.**
  - `theShiftIsRecovered`: build points from a known tilted plane (true depth 2…6), focal 1.5, shift 0.8 (`xy = uv·z/f`, stored z = z − 0.8) → shift within 0.01 of 0.8, focal within 0.01 of 1.5.
  - `nearIsBright`: on that plane the nearest row is brighter than the farthest.
  - `outsideTheMaskIsBlack`: pixels with mask 0 are 0; with mask 0.5 about half the value.
  - `nothingValidGivesABlackMapNotACrash`.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement; `maps(…, depth: true)` returns the map at the source size. **Step 4:** run → PASS.
- [ ] **Step 5:** Commit `feat(depthpose): depth map from MoGe`.

### Task 4: The tab (state, choice, send, save, view)

**Files:**
- Modify: `DPState.swift`, `DPStore.swift`, `DPMessages.swift`, `Strings.swift`, `DPView.swift`, `DepthPosePlugin.swift`
- Test: `DPStoreTests.swift`, `DPStateTests.swift`, `DPModelStoreTests.swift` untouched, `PluginTests.swift` if it checks the version

**Interfaces:**
- Consumes: `MoGeEstimator`, `DPModelManifest.moge3*`.
- Produces: `DPModelKind.moge`; `enum DPDepthSource: String, Codable { case depthAnything, moge }`; `DPSelection(depth: Bool, pose: Bool, normal: Bool = false, depthSource: DPDepthSource = .depthAnything)`; `DPState.init(..., mogeModels: DPModelStore? = nil, makeMoGe: (@Sendable (URL) throws -> MoGeEstimator)? = nil, italian:)`; `depthSource`, `depthAvailable` (follows the chosen source); `wantsNormal`, `normalImage`, `normalAvailable`, `normalModelState`, `showsNormalDownloadButton`; `select(depth:pose:normal:)` with `normal: Bool? = nil` meaning unchanged; `DPMessages.normalName`, `.normalFile`, `moodboard(depthPath:posePath:normalPath: String? = nil)`; `L.Key` `.depthModelLabel, .normal, .downloadNormalModel, .redownloadNormalModel, .normalMissing, .normalModelMissing, .normalModelDamaged`.

- [ ] **Step 1: Failing tests.**
  - Store `aStateWithoutNormalReadsAsOff`: file `{"depth":false,"pose":true}` → `DPSelection(depth: false, pose: true, normal: false)`; `theNormalChoiceIsKept`: save/load with `normal: true`.
  - State (the rig gains `normalReady: Bool = false` and a fake normal model):
    `normalAloneMakesOnlyTheNormalMap` (normalImage 80×60, depth and pose nil, detector not called);
    `normalAloneWithoutItsModelAsksToDownload` (`!canCreate`, status `.normalMissing`);
    `normalMissingBesidePoseSaysSo` (pose made, status contains `.normalModelMissing`);
    `aNewPictureThrowsAwayTheLateNormalMap`;
    `sendingPutsDepthPoseNormalInThatOrder` (three entries, names `["Depth","Pose","Normal"]`);
    `savingWritesNormal001`.
    `mogeDepthUsesTheMoGeModelOnly` (source `.moge`, Depth Anything missing: depth made); `mogeChosenButMissingDoesNotFallBack` (Depth Anything present: no depth map, status `.normalModelMissing`);
    `depthAndNormalsFromMoGeRunItOnce` (the fake model counts 1 call).
  - Store `theDepthSourceIsKept` and old files read `.depthAnything`.
  - Messages: `moodboard(depthPath: nil, posePath: nil, normalPath: "/n.png")` → one entry named `Normal`.
- [ ] **Step 2:** `swift test` → the new tests FAIL.
- [ ] **Step 3: Implement.** `canCreate` = picture, not working, and at least one ticked map that can be made. `create()` runs MoGe once, off the main actor, for whatever it is asked (normals and/or depth); a model that throws becomes `.damaged` with `.normalModelDamaged`. With nothing makeable: `.depthMissing` if depth is ticked, else `.normalMissing`. `kinds` includes `.moge` when `mogeModels != nil`; the MoGe download button shows when it is missing and either Normals is ticked or the depth source is MoGe, the Depth Anything one only when that source is chosen. In the view: third checkbox, a segmented picker Depth Anything | MoGe-3 below them (enabled with Depth ticked). Checkboxes stay enabled while a model is missing, so the choice and the download button are reachable; Create follows `canCreate`, `modelRow` for three kinds, third thumbnail; the thumbnails share the height. Wire the plug-in with `DPModelStore(files: moge3ViTLF16, packageName: moge3PackageName, baseURL: moge3BaseURL, validate:)` and `MoGeEstimator(model: CoreMLMoGeModel(compiledModel:))`; `validate` for this store must load with `.cpuAndGPU` (the default loads on all units, the Neural Engine included): add that closure.
  Strings: button "Download MoGe-3 (660 MB)" / "Scarica MoGe-3 (660 MB)".
- [ ] **Step 4:** `swift test` → PASS (old tests unchanged and green).
- [ ] **Step 5:** Commit `feat(depthpose): Normals checkbox on the tab`.

### Task 5: MCP tools

**Files:**
- Modify: `DPTools.swift`, `Plugins/README.md`, `README.md` («Plug-in tools»)
- Test: `DPToolsTests.swift`, `Packages/**/RealPluginToolsTests.swift` (find with `grep -rl RealPluginToolsTests`)

**Interfaces:**
- Consumes: Task 4.
- Produces: `make_maps` parameters `normal` (boolean) and `depth_model` (`depth_anything` | `moge`); `get_status` key `depthModelChoice`; `get_status` keys `normal`, `normalModel`, `normalMapMade`; the answer of `make_maps` has `normalMapMade` and `normalMap {width,height}`.

- [ ] **Step 1: Failing tests.** `makeMapsWithNormalMakesTheNormalMap`; `normalOnlyWithoutTheModelIsRefusedAndTheTabIsUntouched` (error text contains "660 MB" and the weights' licence; `state.image == nil`, `wantsNormal == false`); `sendToMoodboardCarriesNormal`; `statusReportsTheNormalModel` (`"normalModel": "missing"`); `depthModelMoGeIsChosenByTheAgent`; `anUnknownDepthModelIsRefused`.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement and update the three descriptions and the header comment. **Step 4:** `swift test` → PASS; run the RealPluginToolsTests case for Depth & Pose as its file says.
- [ ] **Step 5:** Commit `feat(depthpose): normals for agents`.

### Task 6: Version, docs, live check, trial build

**Files:**
- Modify: `DepthPosePlugin.swift` (version `1.3`), `Plugins/DepthPose/README.md`, `Tests/DepthPoseTests/LiveTests.swift`

- [ ] **Step 1: Live test** `theRealNormalModelSeesAFloorFacingUp`, gated on `DP_LIVE_MODEL_DIR`: normal map of `floorScene()`, pixel at (320, 460): green > 180, red within 100…156. Also a square and a portrait picture give maps of their own size; MoGe depth of `floorScene()` is brighter at the bottom than under the horizon. Save the depth of a cat-on-plain-background picture (`DP_LIVE_OUT`) and look for ragged black patches.
  Run: `DTHUB_LIVE_DEPTH=1 DP_LIVE_MODEL_DIR=<build/moge3> swift test --filter LiveTests` → PASS.
- [ ] **Step 2:** Version 1.3; README: a «Normals» section, the depth model choice (what, size, MoGe-3 by Microsoft, licences as in the spec, converted to Core ML without the refiner, colour convention), models list, MCP paragraph, network paragraph.
- [ ] **Step 3:** `swift test` → PASS. `Plugins/DepthPose/Scripts/build.sh build/depthpose-1.3` → prints the bundle path.
- [ ] **Step 4:** Commit `feat(depthpose): version 1.3`.
- [ ] **Step 5:** Stop and tell the user how to try it (install the bundle in DT Hub's plug-ins and copy the package into `~/Library/Application Support/DT Hub/Data/DepthPose/`): those two writes are the user's go-ahead, ask before doing them.
