# Kandinsky ImageSR 2.0 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run Kandinsky ImageSR 2.0 (one-step, prompt-free super-resolution, ×1/×2/×4) in the custom Draw Things server and in DT Hub, with the Creativity setting and an automatic scale factor.

**Architecture:** The engine gets a new model family (`kandinsky_sr`): the 50-block self-attention DiT with baked timestep tables, the existing FLUX VAE, and the official 1024-px Hanning tiling done inside the generator. DT Hub already scales the start image to the target size before sending it, so the engine never sees the factor; DT Hub turns Creativity + factor into the `t` it sends as `strength`. Weights are converted by the existing `ModelConverter` tool (exposed in the Model Converter app).

**Tech Stack:** Swift / s4nnc (engine fork under `Developer-krea2/`), Swift Package tests (XCTest in the engine, Swift Testing/XCTest as the package already uses in DT Hub), Python + PyTorch + diffusers for the numerical reference only.

**Spec:** `docs/superpowers/specs/2026-12-02-kandinsky-imagesr-design.md` (read it first; the sections "Il modello", "Come funziona" and "Chiarimenti dopo la revisione" carry the numbers used below). Research notes: `/Users/existenz/Library/Application Support/Claude/side-session-notes/local_008e5001-c092-41b1-a6aa-942958f9ac6c/kandinsky-imagesr-ricerca.md`.

## Global Constraints

- Family id (my call, the spec leaves it open): engine `ModelVersion.kandinskySR = "kandinsky_sr"`; DT Hub family string `"kandinsky_sr"`; model file `kandinsky_sr_2.0_q8p.ckpt`/`…_i8x.ckpt` style names follow the neighbours (`seedvr2_3b_i8x.ckpt`); VAE file `flux_1_vae_f16.ckpt` already used by FLUX.
- Baked `t` values, exactly: 0.005, 0.01, 0.015, 0.02, 0.025, 0.035, 0.05, 0.07, 0.086, 0.1, 0.118, 0.134, 0.15, 0.17, 0.18, 0.1885, 0.207, 0.21, 0.2255, 0.244, 0.27, 0.278, 0.3, 0.312, 0.346, 0.38 (26). The engine takes the nearest and refuses when the distance is above 5e-4.
- Creativity tables (index 0–8, default index 4): ×1 `0.005 0.015 0.025 0.035 0.05 0.07 0.086 0.10 0.118`; ×2 `0.07 0.086 0.118 0.134 0.15 0.18 0.21 0.27 0.30`; ×4 `0.17 0.1885 0.207 0.2255 0.244 0.278 0.312 0.346 0.38`.
- Tile 1024×1024 px, latent 128×128, batch 1, stride 768 (25% overlap), VAE `scaling_factor` 0.3611 only: the official pipeline does NOT use the 0.1159 shift (encode: `mode()·scale`; decode: `latent/scale`; corrected latent = `lq − t·pred`; verified in Task 1, see `kandinsky-ref/README.md`). Numerical oracle for Swift: the `f32_*` keys of `ref_full_tile.safetensors` (BF16 and FP32 differ by ~5% rms, so BF16 keys are only a sanity check).
- Commit only the files a task names; never `docicon.psd`, `.serena/`, `Screenshot/`. No push, no `/Applications/DT Hub.app` update, no merge to `main` without the user's explicit OK. Do not touch the branch `plugin-repository-card`.
- Never start a generation while Runs or the queue are active, and ask the user before any generation. Downloading the ~8 GB weights needs the user's OK (state file name, source, size).
- DT Hub strings go in both languages (`Localizable.xcstrings`); DT Hub commits go on a branch of this worktree (`claude/vibrant-noether-918cd5` or a child), engine commits on the engine branch `kandinsky-sr`.

## Review Focus

Failure modes the spec implies that no feature task would otherwise pin; each has its test in the task named:

1. Input smaller than one tile on a side (e.g. 700×500 target): output exactly the requested size, no seam from padding (Task 2, Task 6).
2. Sizes that are not multiples of 16 or of the stride (e.g. 1000×777, 1500×1500): exact output size, every pixel covered by weight > 0 (Task 2).
3. RUN with the family chosen but no start image: a clear refusal in the app, never a black image or a crash (Task 9).
4. `strength` that is not a baked `t` (JSON editor, MCP, preset): a clear engine error naming the allowed values, not garbage output (Task 2, Task 8).
5. Stop pressed in the middle of a many-tile run: the generator stops at the next tile boundary and frees the accumulation buffer (Task 5).

---

## Part A — Engine (fork)

Work in a new worktree: `git -C "/Users/existenz/Software developement/DT Hub/Developer-krea2/fork" worktree add ../fork-kandinsky -b kandinsky-sr seedvr2-tiled-encode` (that branch holds every patch DT Hub's server carries, including seamless-tile and the SeedVR2 tiled encode). Called `$ENGINE` below. Build: `swift build -c release --product gRPCServerCLI` (long: run in the background). Tests: `swift test --filter <Name>`.

### Task 1: Numerical reference (gate: needs the user's OK to download)

**Files:**
- Create (outside the repo): `/Users/existenz/Software developement/DT Hub/Developer-krea2/kandinsky-ref/` with `make_ref.py` and the dumped `*.safetensors`
- Read: official `baked_transformer.py`, `pipeline.py`, `tiling.py` (GitHub `kandinskylab/kandinsky-image-sr`, `src/kandinsky_image_sr/`)

**Interfaces:**
- Produces: `ref_tiny.safetensors` (inputs, weights and outputs of a 2-block, `model_dim` 256, `head_dim` 64, axes (16,24,24), 3 baked timesteps, 16×16-latent DiT built from the official classes with random weights and fixed seed); `ref_full_tile.safetensors` (one real 1024×1024 tile: input pixels, `lq` latent, DiT prediction at `t`=0.05, corrected latent, decoded pixels) for ×1 and ×4 default `t`; `ref_tiling.json` (positions and window values from `tiling.py` for lengths 700, 1024, 1500, 2048, 4096).

- [ ] **Step 1: Ask the user** whether to download `transformer/diffusion_pytorch_model.safetensors` (7.93 GB) and `vae/diffusion_pytorch_model.safetensors` (167 MB) from `kandinskylab/Kandinsky-ImageSR-2.0` into `kandinsky-ref/weights/`, and to create a venv there with `torch`, `diffusers>=0.41`, `safetensors`, `kandinsky-image-sr` (none of these is installed today; only torch is). Without a yes, do Steps 2–3 (tiny reference needs no download) and plan Task 6 as visual-only, saying so in the report.
- [ ] **Step 2:** `make_ref.py --tiny` builds `KandinskyImageSRBakedTransformer3DModel` with the tiny config (random weights, fixed seed, `baked_visual_modulation=False` then `bake_visual_modulation` is CUDA-only, so fill the tables with random values directly and set `baked_visual_modulation=True` the way the config does), runs one forward on a random latent at each baked `t`, saves weights and outputs to `ref_tiny.safetensors` keyed by the official parameter names.
- [ ] **Step 3:** `make_ref.py --tiling` writes `ref_tiling.json` from `tile_positions` and `boundary_aware_window`. Expected `tile_positions(2048,1024,768)` = `[0,768,1024]`, `(1024,1024,768)` = `[0]`, `(1500,1024,768)` = `[0,476]`.
- [ ] **Step 4 (only with the download):** `make_ref.py --full` runs the real pipeline on CPU in BF16 for one 1024×1024 tile (a crop of a test photo in `kandinsky-ref/`) and writes `ref_full_tile.safetensors`.
- [ ] **Step 5:** note the file list in `kandinsky-ref/README.md`. No commit (outside the repo).

### Task 2: Timestep lookup and tiling helpers (pure Swift)

**Files:**
- Create: `$ENGINE/Libraries/SwiftDiffusion/Sources/Models/KandinskySRSupport.swift`
- Test: `$ENGINE/Libraries/SwiftDiffusion/Tests/KandinskySRSupportTests.swift`

**Interfaces:**
- Produces:
  - `public enum KandinskySRTimesteps { public static let baked: [Float]; public static func index(forStrength strength: Float) throws -> Int }` throwing `KandinskySRError.unbakedTimestep(requested: Float, allowed: [Float])`.
  - `public enum KandinskySRTiling { public static let tile = 1024; public static let stride = 768; public static func positions(length: Int, tile: Int, stride: Int) -> [Int]; public static func window(tile: Int, top: Bool, bottom: Bool, left: Bool, right: Bool) -> [Float] /* tile*tile, row-major */; public static func paddedLength(_ length: Int, tile: Int) -> Int }`

- [ ] **Step 1: Write failing tests:** `testIndexTakesNearestBakedValue` (`index(forStrength: 0.05)` == 6; `0.1885` as Float32 → 15; `0.2256` → 18), `testIndexRefusesUnbakedValue` (`0.5` and `0.0` throw `.unbakedTimestep`, message lists the 26 values), `testPositionsMatchOfficial` (`(2048,1024,768)` → `[0,768,1024]`; `(1024,..)` → `[0]`; `(700,..)` → `[0]`; `(1500,..)` → `[0,476]`; compare to `ref_tiling.json` for 4096), `testWindowIsBoundaryAware` (interior tile: `window[0]` == 0, centre ≈ 1; a `top`+`left` tile: first row first column == 1; matches `ref_tiling.json` within 1e-6), `testEveryPixelCovered` (for 1000, 1500, 1777: sum of windows over positions > 0 at every pixel, lengths below the tile padded with `paddedLength`).
- [ ] **Step 2:** `swift test --filter KandinskySRSupportTests` → FAIL (types not defined).
- [ ] **Step 3: Implement** both enums in `KandinskySRSupport.swift`; `positions` is a direct port of `tile_positions`; `window` of `boundary_aware_window`.
- [ ] **Step 4:** same command → PASS.
- [ ] **Step 5:** commit in the engine: `git add Libraries/SwiftDiffusion/Sources/Models/KandinskySRSupport.swift Libraries/SwiftDiffusion/Tests/KandinskySRSupportTests.swift` / `Kandinsky SR: baked timestep lookup and tiling helpers`.

### Task 3: The DiT graph

**Files:**
- Create: `$ENGINE/Libraries/SwiftDiffusion/Sources/Models/KandinskySR.swift`
- Test: `$ENGINE/Libraries/SwiftDiffusion/Tests/KandinskySRDiTTests.swift`

**Interfaces:**
- Consumes: Task 1 `ref_tiny.safetensors`; Task 2 nothing.
- Produces: `public struct KandinskySRConfiguration { modelDim, ffDim, blocks, headDim, axes: (Int, Int, Int), timesteps: Int; static let full: Self /* 2560, 10240, 50, 128, (32,48,48), 26 */ }` and `public func KandinskySRDiT(configuration: KandinskySRConfiguration, height: Int, width: Int /* latent size */) -> (Model, ModelWeightMapper)` plus `public func KandinskySRRotaryTable(axes: (Int, Int, Int), height: Int, width: Int) -> Tensor<Float>`, mirroring the shape of `SeedVR2DiT` in `Models/SeedVR2.swift` (read it first for the mapper convention and RoPE application).

- [ ] **Step 1: Write the failing test** `testTinyDiTMatchesReference`: load `ref_tiny.safetensors` (path from env `KANDINSKY_REF_DIR`; skip with `XCTSkip` when unset), build `KandinskySRDiT(configuration: tiny, height: 16, width: 16)`, load weights through the mapper, run each of the 3 baked timesteps, assert max abs difference to the reference output < 2e-2 in FP16 and < 1e-4 in FP32.
- [ ] **Step 2:** run → FAIL (not defined).
- [ ] **Step 3: Implement.** Per block: LayerNorm (no affine) → `x·(1+scale)+shift` with shift/scale/gate from the per-timestep `visual_modulation_table` row → self-attention (q/k/v Linear with bias, per-head RMSNorm with weight on q and k, 3D RoPE with `args` from `get_freqs`/`Kandinsky5RoPE3D`, pairs rotated as `(cos,-sin,sin,cos)`, scale_factor 1) → `x += gate·attn` → `x += xattn_bias_table[t]` → LayerNorm → modulation → Linear(dim→ff, no bias) → GELU → Linear(ff→dim, no bias) → `x += gate·ff`. Embedding: patchify `(1,2,2)` + Linear. Out layer: `time_embed_table[t]` → SiLU → Linear(→2·dim) shift/scale → LayerNorm → modulation → Linear(dim→patch·16) → unpatchify. The timestep tables are **inputs** to the graph (rows selected by the caller with `KandinskySRTimesteps.index`), not constants, so one graph serves all `t`. Keep modulation math in FP32 as the reference does.
- [ ] **Step 4:** run with `KANDINSKY_REF_DIR=…/kandinsky-ref` → PASS.
- [ ] **Step 5:** commit `Kandinsky SR: DiT graph checked against the PyTorch reference`.

### Task 4: Weight conversion (ModelConverter)

**Files:**
- Modify: `$ENGINE/Apps/ModelConverter/Converter.swift` (a new `-m kandinsky_sr` mode, like `convertMiniMaxH3ImageVAE`/`convertFibo2TextEncoder` there; note the ModelConverter target compiles only this one file, so keep helpers inside it)
- Test: `$ENGINE/Libraries/SwiftDiffusion/Tests/KandinskySRConverterTests.swift`

**Interfaces:**
- Consumes: Task 3 mapper names. Produces: CLI `ModelConverter -i <transformer.safetensors> -m kandinsky_sr -o <out.ckpt>` writing the f16 checkpoint (tables kept FP32), and the i8x quantization through the existing `QuantI8x` tool with the transformer-block rule used for the other large DiTs (`-m kandinsky_sr`).

- [ ] **Step 1: Failing test** `testMappingCoversEveryTensorOfTheTinyReference`: the tiny reference file's parameter names (official names `visual_embeddings.in_layer.*`, `visual_transformer_blocks.N.*`, `*_table`, `out_layer.*`) all map to a graph parameter and nothing is left over; a missing tensor throws an error naming it (copy the pattern of the Qwen Image 2.1 VAE validation).
- [ ] **Step 2:** run → FAIL. **Step 3:** implement the mapping (q/k/v/out layouts, per-head norm weights, tables). **Step 4:** PASS.
- [ ] **Step 5:** with the real weights (Task 1 download), convert and check the tensor count and byte size; quantize to i8x and check the file is about 4 GB. Record both numbers in `kandinsky-ref/README.md`.
- [ ] **Step 6:** commit `ModelConverter: Kandinsky ImageSR 2.0 transformer`.

### Task 5: Generator integration (one-step, tiled)

**Files:**
- Modify: `$ENGINE/Libraries/SwiftDiffusion/Sources/Samplers/Sampler.swift` (add `case kandinskySR = "kandinsky_sr"` to `ModelVersion`), every exhaustive `switch` over `ModelVersion` that already lists `.seedvr2_3b` (≈70 sites in `FirstStage.swift`, `UNetFixedEncoder.swift`, `TextEncoder.swift`, `Models/UNetProtocol.swift`, `FeaturesMatrix.swift`, `ImageGeneratorUtils.swift`, `DeviceCapability.swift`, `ModelZoo.swift`, `LocalImageGenerator.swift`: let the compiler list them with `swift build`), `Libraries/ModelZoo/Sources/ModelZoo.swift` (spec entries next to SeedVR2's at ~l.1155: name "Kandinsky ImageSR 2.0", file, `autoencoder` FLUX VAE, no text encoder, `defaultScale` 128, hugging-face link `kandinskylab/Kandinsky-ImageSR-2.0`, MIT/Apache licence in the note), `Libraries/LocalImageGenerator/Sources/LocalImageGenerator.swift` (new path)
- Create: `$ENGINE/Libraries/LocalImageGenerator/Sources/KandinskySRGenerator.swift`
- Test: `$ENGINE/Libraries/LocalImageGenerator/Tests/KandinskySRGeneratorTests.swift`

**Interfaces:**
- Consumes: Tasks 2–3. Produces: `KandinskySRGenerator.run(image: Tensor<FloatType> /* 1×H×W×3 in 0…1, target size */, strength: Float, cancelled: () -> Bool, progress: (Int, Int) -> Void) throws -> Tensor<FloatType>` called from `LocalImageGenerator` when `modelVersion == .kandinskySR`, bypassing the sampler loop (like SeedVR2's one-step handling around `LocalImageGenerator.swift:5863`; read it).

- [ ] **Step 1: Failing test** `testPlanCoversTheImageAndStopsOnCancel` with a fake DiT/VAE closure pair: for 1500×1000 the generator asks for 4 tiles at positions from `KandinskySRTiling`, returns exactly 1500×1000, calls `progress(i, 4)` per tile; with `cancelled` true after the first tile it throws `CancellationError` before the second; for 700×500 it pads to 1024 and crops back (Review Focus 1, 5).
- [ ] **Step 2:** run → FAIL. **Step 3: Implement** per tile: encode (VAE mode, not sample) → `lq·scale` per the official order → DiT with the table rows of `index(forStrength:)` → `lq − t·pred` → decode → clamp → accumulate with the window; divide by the weight sum; crop. One tile in memory at a time. A `strength` that is not baked surfaces as an error to the gRPC client with the allowed values (Review Focus 4).
- [ ] **Step 4:** make the whole fork build (`swift build -c release --product gRPCServerCLI`, background, expect many exhaustive-switch edits); run the new tests → PASS; run the existing SeedVR2/FirstStage tests to confirm nothing else changed.
- [ ] **Step 5:** commit `Kandinsky SR: model family, one-step tiled generator`.

### Task 6: Real-model checks

**Files:** none new (`kandinsky-ref/` outputs).

- [ ] **Step 1 (needs Task 1 download):** convert the weights (Task 4), run the server with a one-tile 1024×1024 input at ×1 `t`=0.05, compare the decoded tile with `ref_full_tile.safetensors` (mean abs error in 0…255 units under 2, report the number); same for ×4 `t`=0.244.
- [ ] **Step 2:** ask the user before any generation, and never with Runs or the queue active. Then run 2048×1536 ×1, 700×500 ×2, and a ≥ 4096 px side ×2 (memory: note peak RSS with `/usr/bin/time -l`). Inspect the seams at the tile joins; a visible seam or a crash is a stop-and-report, not something to paper over.
- [ ] **Step 3:** write the measured sizes, times and peak memory in `kandinsky-ref/README.md`; they decide whether strip accumulation is needed (spec "Limite di dimensione").

### Task 7: Release build and patch

**Files:**
- Modify (DT Hub): `Server/krea2-edit.patch` (regenerate from the engine branch against `f4d03b02`), `Server/README.md` (a Kandinsky ImageSR section, same style as "Seamless tile"), the engine binary under `build/server-src/Custom-gRPCServerCLI/` as the briefing describes

- [ ] **Step 1:** Release build, copy binary and the four `*.bundle` folders as in the Seamless Pattern plan Task 7. **Step 2:** regenerate the patch and check it applies on a clean checkout of `f4d03b02` (same patch-id check as that plan). **Step 3:** commit in DT Hub `Server: Kandinsky ImageSR 2.0 in the custom server`. Do not replace `/Applications` or push.

## Part B — Model Converter app (repository `/Users/existenz/Software developement/Fibo Converter`, branch from `main`)

### Task 8: Kandinsky ImageSR tab

**Files:**
- Create: `Sources/FiboCore/KandinskySRConversion.swift`, `Sources/FiboConverter/KandinskySRView.swift`, `Third-party/0021-Kandinsky-SR-….patch` (engine patch exported as the others)
- Modify: `Sources/FiboConverter/ContentView.swift` (tab), `Sources/FiboCore/VAEConversion.swift` (nothing: FLUX VAE already listed), README
- Test: `Tests/FiboCoreTests/KandinskySRConversionTests.swift`

**Interfaces:**
- Consumes: the Task 4 CLI. Produces: `public enum KandinskySRConversion { static let source: SourceFile /* repository kandinskylab/Kandinsky-ImageSR-2.0, path transformer/diffusion_pytorch_model.safetensors */; static func customJSONEntry(file: String) -> [String: Any] }` following `H3Conversion.swift` (read it: source files, `modelBase`, output names, `custom.json` entry with `"version": "kandinsky_sr"`, `"modifier": "inpainting"` like SeedVR2, autoencoder `flux_1_vae_f16.ckpt`).

- [ ] **Step 1: Failing test:** `testCustomJSONEntryNamesFamilyAutoencoderAndFile`. **Step 2:** FAIL. **Step 3:** implement conversion (download with the user's OK, convert, quantize, write `custom.json`) and the tab. **Step 4:** `swift test` in that repo PASS. **Step 5:** commit on a branch `kandinsky-sr-tab`; no merge.

## Part C — DT Hub (this worktree)

### Task 9: Creativity and factor logic (pure)

**Files:**
- Create: `Packages/Sources/HubCore/Family/KandinskySR.swift`
- Test: `Packages/Tests/HubCoreTests/KandinskySRTests.swift`

**Interfaces:**
- Produces:
  - `public enum KandinskySR { public static let family = "kandinsky_sr"; public static let defaultCreativity = 4; public enum Factor: Int, CaseIterable { case x1 = 1, x2 = 2, x4 = 4 }; public static func timestep(creativity: Int, factor: Factor) -> Double; public static func factor(sourceWidth: Double, sourceHeight: Double, targetWidth: Int, targetHeight: Int) -> Factor; public static func factor(window: PluginImageWindow?, targetWidth: Int, targetHeight: Int) -> Factor }`.
  - `factor` takes the larger of the two ratios and rounds to the nearest of 1, 2, 4 on a log scale (my call; the spec says "più vicino"); nil window → `.x1`. `creativity` clamps to 0…8.

- [ ] **Step 1: Failing tests:** `testTimestepTables` (creativity 4 → 0.05, 0.15, 0.244 for x1, x2, x4; 0 → 0.005, 0.07, 0.17; 8 → 0.118, 0.30, 0.38; 12 clamps to 8, −1 to 0), `testFactorFromSizes` (512→2048 = x4; 1024→2048 = x2; 1024→1024 = x1; 700→2048 (ratio 2.93) = x4; 1000→1300 = x1; non-square 512×1024 → 2048×2048 uses the larger ratio = x4), `testFactorFallsBackToX1WithoutWindow`, `testEveryTimestepIsABakedValue` (each of the 27 table entries is within 1e-6 of one of the 26 baked `t` listed in Global Constraints — copy the list into the test).
- [ ] **Step 2:** `cd Packages && swift test --filter KandinskySRTests` → FAIL. **Step 3:** implement. **Step 4:** PASS. **Step 5:** commit `Kandinsky SR: Creativity tables and scale factor`.

### Task 10: Family wiring in DT Hub

**Files:**
- Modify: `Packages/Sources/HubCore/Family/FamilyTraits.swift` (add `"kandinsky_sr"` to `withoutNegativePrompt`; no shift, no moodboard: check `withoutShift`/`withoutMoodboard`), `Packages/Sources/HubCore/LoRAs/EditModel.swift` and `ModelSelection.swift` (count as edit model; **not** in `seedVR2Families`, so no automatic colour calibration), `Packages/Sources/HubKit/Generation/Resampling.swift` (`factoryByFamily`: leave default Core Graphics unless the user asks otherwise), `Packages/Sources/DTBridge/ComputeUnits/ComputeUnitsEstimator.swift` (new case `kandinskySR` with a DiT count per tile × tiles), `Scripts/check-cu-families.sh` (SKIP list note if upstream has no file)
- Test: extend `FamilyTraitsTests.swift`, `EditModelTests.swift`, `ComputeUnitsEstimatorTests.swift`

**Interfaces:** Consumes Task 9 `KandinskySR.family`. Produces: nothing new for later tasks.

- [ ] **Step 1: Failing tests:** `testKandinskySRHasNoNegativePrompt`, `testKandinskySRCountsAsEditModel`, `testKandinskySRDoesNotTurnOnColorCalibration`, `testComputeUnitsGrowWithTileCount` (2048×2048 costs more than 1024×1024, and by about the tile-count ratio 9/1 within 10%).
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** PASS (whole package: `swift test` in `Packages`, background). **Step 5:** commit `Kandinsky SR: family traits, edit model, compute units`.

### Task 11: Creativity control and RUN composition

**Files:**
- Modify: `Packages/Sources/HubKit/Generation/AdvancedParameters.swift` (`public var creativity = KandinskySR.defaultCreativity` — move the constant to HubKit if HubCore imports are the wrong way round), `Packages/Sources/HubCore/Family/AdvancedField.swift` (`case creativity` in card `.upscale`, shown only when `model?.family == KandinskySR.family`, with reset), `Packages/Sources/DTBridge/JobMapper.swift` (nothing new: `strength` already comes from `job.imageStrength`), `App/Generation/GenerationController.swift` (two call sites of `JobComposer.batches`, ~l.632 and ~l.781: for this family pass `imageStrength: KandinskySR.timestep(creativity:factor:)` with `factor` from `ControlStore.startImageWindow(canvasWidth:canvasHeight:)`), the Advanced card view (grep where `colorCalibration` is shown), preset/session save of the new field, `Localizable.xcstrings` (label "Creatività"/"Creativity", help text "Quanto il modello può reinventare i dettagli… / How much the model may reinvent detail…")
- Modify: `Packages/Sources/HubCore/Generation/JobComposer.swift` (refuse a Kandinsky job without start image: add `GenerationJob` validation or a pre-RUN check where RUN is enabled — find where `usesFullStrength` is consumed)
- Test: `Packages/Tests/HubCoreTests/KandinskySRComposerTests.swift`

**Interfaces:** Consumes Task 9. Produces: the job's `imageStrength` equals the baked `t`; the result info row shows factor and `t` (extend `ResultInfo.swift` near the `.resampling` row).

- [ ] **Step 1: Failing tests:** `testCreativity4At2xSendsStrength0_15` (start image window 1024×1024, canvas 2048×2048, creativity 4 → job `imageStrength` == 0.15), `testCreativity0At1xSendsStrength0_005`, `testNoStartImageRefusesTheRun` (Review Focus 3: the RUN is disabled with an explanatory message, not sent), `testCreativityIsHiddenForOtherFamilies`, `testCreativitySurvivesPresetRoundTrip`, `testResultInfoShowsFactorAndT`.
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** PASS. **Step 5:** commit `Kandinsky SR: Creativity control and strength from factor`.

### Task 12: Live check in the app

**Files:** none.

- [ ] **Step 1:** ask the user for a time slot with no Runs or queue active, and for OK to generate. **Step 2:** with the custom server from Task 7 and the converted models in the models folder, run: a photo at ×1 (same size, Creativity 0 and 8), ×2 and ×4 (Creativity 4), one image larger than 4096 on a side; record each result's factor and `t` from the result info. **Step 3:** compare one ×4 result against the same photo through SeedVR2 7B; report both to the user with the sizes and times. **Step 4:** update `docs/superpowers/briefing-prossima-sessione.md` (one paragraph) and `README.md` of DT Hub (one line in the family list); commit `Docs: Kandinsky ImageSR 2.0`. No push, no `/Applications` update, no merge without the user's OK.
