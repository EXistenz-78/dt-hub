# Refocus Plug-in Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A DT Hub plug-in, **Refocus**, that takes one picture and lets the user pick the focus point with a click and the depth of field with a slider, using Depth Anything 3 for the depth and Metal for the blur.

**Architecture:** A Swift package `Plugins/Refocus` modelled on `Plugins/DepthPose` (same kit/design aliases, same `DTHubPlugin` shape, `State` + `View` + `Tools`). Four independent layers: model store (copy of Depth & Pose's, same folder), depth estimator (Core ML), pure blur maths (`RFBlurPlan`), Metal renderer (`RFRenderer`). `RFState` ties them together; the view and the MCP tools both drive `RFState`.

**Tech Stack:** Swift 6.2, macOS 26, SwiftUI, Core ML, Metal (compute shader compiled from source at run time), PluginKit (`DTHubPluginKit`, `DTHubDesign`), Swift Testing/XCTest as the other plug-ins use.

**Spec:** `docs/superpowers/specs/2026-12-12-refocus-plugin-design.md`. Read it first; the study behind it is in `side-session-notes/…/reframing-prova-sharp.md` (prototype algorithm: Python, 14 levels; the Metal version may gather instead).

## Global Constraints

- Package name `Refocus`, plug-in id `com.exiztenz.dthub.refocus`, display name `Refocus`, first version `1.0`; `families: nil`, `requiresEditModel: false`.
- Module aliases `DTHubPluginKit → RefocusKit`, `DTHubDesign → RefocusDesign` (two plug-ins must not define the same classes in one process).
- Depth model: Depth Anything 3 Mono Large, Core ML, **exactly** Depth & Pose's file names, sizes, SHA-256, base URL and folder `~/Library/Application Support/DT Hub/Data/Helpers` (package `DepthAnything3MonoLargeF16.mlpackage`, compiled `.mlmodelc` beside it). Never downloaded without the user pressing the button.
- Version 1 has **one slider** (depth of field `band`, default 0.07, range 0…0.3) and a **fixed** blur radius `maxRadius` = 16 px at 1600 px on the long side (scaled with resolution). Focus point = click. Inputs: drop (image data, file URL) from Finder or the app's Results strip, or a chooser button.
- Output: a PNG at the picture's own resolution (EXIF orientation applied), added to Results with `contribute(["result": ["path","name","description"]])` and optionally saved on the Desktop.
- MCP from the start: tools `get_status` (read), `set_source`, `set_focus`, `set_depth_of_field`, `render`, `save` (edit); none generates (`startsRun` false).
- Publishing needs the user's explicit go-ahead; build signed with `DTHUB_SIGN_LIKE_APP="/Applications/DT Hub.app"`. This plan stops at a verified, unpublished build.
- Out of scope for version 1: strength slider, matting, aperture-shaped bokeh, MoGe-3, foreground blur spilling over the background.

## Review Focus

- A phone photo with EXIF rotation: the click must land where the user sees it; the saved file must be upright (Task 6, 7).
- A picture with no depth variation (flat wall, solid colour): `max n − min n ≈ 0` must give the picture unchanged, not NaN or a black frame (Task 4).
- A click on the very edge or corner, and on the sky (nearness 0): the 13×13 sample window is clamped and the result is still valid (Task 4).
- Something that is not a picture, a corrupt file or several files dropped, and a drop while the model is missing or downloading: a clear notice, no crash, state unchanged (Task 6).
- A very large picture (8192 × 6144): preview stays at ≤1600 px, the full-size render does not run out of memory or block the interface (Task 7).

---

## File Structure

`Plugins/Refocus/`
- `Package.swift`, `Scripts/build.sh`, `README.md`
- `Sources/Refocus/RefocusPlugin.swift` — `DTHubPlugin`, manifest, messages (`context`, `project`, `activate`, `tool.call`).
- `Sources/Refocus/RFModelStore.swift` — copy of `DPModelStore` + `DPModelManifest.depthAnything3` (Depth Anything 3 only).
- `Sources/Refocus/RFDepthEstimator.swift` — Core ML wrapper → `RFDepthMap`.
- `Sources/Refocus/RFBlurPlan.swift` — pure maths (circle of confusion).
- `Sources/Refocus/RFRenderer.swift` (+ `RFShader.swift` holding the Metal source as a string) — GPU blur.
- `Sources/Refocus/RFImage.swift` — load (with EXIF orientation), resize, PNG encode.
- `Sources/Refocus/RFState.swift` — state, intake, debounced render, save.
- `Sources/Refocus/RFView.swift`, `Strings.swift` — the one card.
- `Sources/Refocus/RFTools.swift` — MCP.
- `Tests/RefocusTests/…` one test file per source file, plus `PluginTests.swift`.

Work in `Plugins/Refocus`; run tests with `cd Plugins/Refocus && swift test`.

---

### Task 1: Package skeleton and manifest

**Files:**
- Create: `Plugins/Refocus/Package.swift`, `Sources/Refocus/RefocusPlugin.swift`, `Sources/Refocus/Strings.swift` (minimal), `Scripts/build.sh`, `Tests/RefocusTests/PluginTests.swift`
- Reference: copy structure from `Plugins/DepthPose/Package.swift`, `Scripts/build.sh`, `DepthPosePlugin.swift`, `Tests/DepthPoseTests/PluginTests.swift`

**Interfaces:**
- Produces: `final class RefocusPlugin: DTHubPlugin` (`@MainActor`), `manifest.id == "com.exiztenz.dthub.refocus"`, `manifest.version == "1.0"`; `RFTools.declarations: [DTHubTool]` is referenced by the manifest (empty array until Task 9).

- [ ] **Step 1: Write the failing test** in `PluginTests.swift`: `testManifest` asserts id, name `Refocus`, version `1.0`, `families == nil`, `requiresEditModel == false`; `testBuildsAView` asserts `makeViewController()` returns a controller.
- [ ] **Step 2: Run** `cd Plugins/Refocus && swift test --filter PluginTests` → FAIL (no package).
- [ ] **Step 3: Create the package** as `DepthPose`'s, with the aliases of Global Constraints; `RefocusPlugin` with `start(host:)` storing the host and `handle(_:)` returning nil for unknown messages; view is a placeholder `Text`.
- [ ] **Step 4: Run** the same command → PASS.
- [ ] **Step 5: Commit** `git add Plugins/Refocus && git commit -m "feat(refocus): package skeleton and manifest"`.

### Task 2: Model store (same folder as Depth & Pose)

**Files:**
- Create: `Sources/Refocus/RFModelStore.swift`, `Tests/RefocusTests/RFModelStoreTests.swift`
- Reference: `Plugins/DepthPose/Sources/DepthPose/DPModelStore.swift` and `Tests/…/DPModelStoreTests.swift`

**Interfaces:**
- Produces: `struct RFModelFile`, `enum RFModelManifest { static let baseURL: URL; static let packageName: String; static let depthAnything3: [RFModelFile] }`, `struct RFModelStore: Sendable` with `defaultFolder`, `packageURL`, `compiledURL`, `isPresent() -> Bool`, `install(progress:) async throws`, `installLocalPackage(from:) async throws`, `cleanUpLeftovers()`.

- [ ] **Step 1: Write failing tests** (adapted from `DPModelStoreTests`, using a temp folder and a fake package): `testPathsMatchDepthAndPose` asserts `RFModelManifest.packageName == "DepthAnything3MonoLargeF16.mlpackage"`, `baseURL.absoluteString == "https://github.com/EXistenz-78/dt-hub/releases/download/depth-anything-3-mono-large-coreml/"`, the three files' sizes (617, 1_517_182, 703_666_240) and SHA-256 equal those in `DPModelManifest.depthAnything3`, and `RFModelStore.defaultFolder.path` ends with `DT Hub/Data/Helpers`; `testIsPresentOnlyWithCompiledModel`; `testInstallLocalPackageCompilesAndMoves`; `testBadHashIsRefused`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Copy** the needed parts of `DPModelStore`/`DPModelManifest` renaming `DP`→`RF`, keeping only Depth Anything 3 (drop the V2 `previous…` code, DWPose and MoGe manifests). Do not change behaviour or constants.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(refocus): model store sharing Depth & Pose's folder`.

### Task 3: Depth estimator

**Files:**
- Create: `Sources/Refocus/RFDepthEstimator.swift`, `Tests/RefocusTests/RFDepthEstimatorTests.swift`
- Reference: `CoreMLDepthModel.swift`

**Interfaces:**
- Consumes: `RFModelStore.compiledURL`.
- Produces: `struct RFDepthMap: Sendable { let width: Int; let height: Int; var near: [Float] }` (row-major, nearness 0…1 as the model gives it, **not** re-stretched to 8 bit); `struct RFDepthShape { name; width; height }`, `static func RFDepthEstimator.shape(forWidth:height:) -> RFDepthShape` (the five shapes of `CoreMLDepthModel.shapes`); `func RFDepthEstimator.estimate(_ image: CGImage) async throws -> RFDepthMap`; `static func RFDepthEstimator.floats(fromHalf buffer: CVPixelBuffer) throws -> RFDepthMap`.

- [ ] **Step 1: Write failing tests:** `testShapePicksNearestProportions` (1600×1200→landscape 1036×784, 1200×1600→portrait, 1000×1000→square 896, 1600×900→wide, 900×1600→tall); `testHalfBufferToFloats` builds a `kCVPixelFormatType_OneComponent16Half` buffer 4×2 with known values and asserts the floats exactly; `testLive` (skips with `XCTSkip` when `RFModelStore().isPresent()` is false) estimates the 640×480 test picture in the test bundle and asserts min ≥ 0, max ≤ 1, size 1036×784.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** by copying the Depth Anything 3 branch of `CoreMLDepthModel`/`predict` (BGRA buffer, `cpuAndGPU`, `functionName = shape.name`, input `image`, output `depth`); read the half-float buffer into `[Float]` without the 8-bit stretch.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(refocus): Depth Anything 3 estimator`.

### Task 4: Blur maths (pure)

**Files:**
- Create: `Sources/Refocus/RFBlurPlan.swift`, `Tests/RefocusTests/RFBlurPlanTests.swift`

**Interfaces:**
- Produces: `enum RFBlurPlan { static let defaultBand: Float = 0.07; static let maxBand: Float = 0.3; static let referenceSide = 1600; static let referenceRadius: Float = 16; static func focusNearness(_ map: RFDepthMap, x: Int, y: Int) -> Float; static func circleOfConfusion(_ map: RFDepthMap, focusNearness: Float, band: Float, maxRadius: Float) -> [Float]; static func maxRadius(forLongSide side: Int) -> Float }`.
- Spec formulae: `d = |n − n_focus| / (max n − min n)`; `coc = clamp((d − band) / max(0.5 − band, 0.05), 0, 1) · maxRadius`, then a gaussian smoothing with σ = 2 px (never above `maxRadius`); `focusNearness` = median of the 13×13 window around (x, y), window clamped to the map; `maxRadius(forLongSide:) = referenceRadius · side / referenceSide`.

- [ ] **Step 1: Write failing tests:** `testFocusPlaneIsSharp` (ramp map, focus on pixel p: coc[p] == 0); `testInsideBandIsSharp`; `testFullBlurBeyondHalfRange` (pixel with d ≥ 0.5 → maxRadius within 1e-4 after smoothing on a flat patch); `testMonotonicWithDistance`; `testBandWidensSharpZone` (count of zero-coc pixels grows with band); `testFlatDepthGivesNoBlur` (all near equal → all zeros, no NaN); `testCornerAndSkyFocus` (focus at (0,0) and on a nearness-0 patch: window clamped, finite values); `testRadiusScalesWithSide` (3200 → 32).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** as specified; the smoothing may use `vDSP`/a separable kernel. Guard `max − min < 1e-6` → return zeros.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(refocus): circle-of-confusion maths`.

### Task 5: Metal renderer

**Files:**
- Create: `Sources/Refocus/RFShader.swift` (Metal source string), `Sources/Refocus/RFRenderer.swift`, `Tests/RefocusTests/RFRendererTests.swift`, `Tests/RefocusTests/RFReference.swift` (CPU reference, tests only)

**Interfaces:**
- Consumes: `RFDepthMap`, `RFBlurPlan.circleOfConfusion`.
- Produces: `final class RFRenderer: @unchecked Sendable { init() throws; func render(_ image: CGImage, coc: [Float], maxRadius: Float) throws -> CGImage }` (`coc` has the image's width × height; the depth map is resampled to the image size beforehand by `RFImage`, Task 6). Throws `RFRenderer.Failure.noMetal` when there is no device.
- Kernel: per output pixel, gather over the disc of radius `coc` (spiral/Poisson samples, count growing with radius, at least 1), **in linear light** (gamma 2.2 as the prototype), each sample weighted by its own coc so a sharp neighbour does not smear (weight 0 for samples whose coc < distance); pixels with coc < 0.5 are copied unchanged. Source library built with `device.makeLibrary(source:options:)` (no `.metallib` resource, so the plug-in bundle needs none).

- [ ] **Step 1: Write failing tests** (skip with `XCTSkip` without a Metal device): `testZeroCocIsIdentity` (random 64×64 image, coc all 0 → output pixels identical); `testMatchesCPUReference` (gradient+checker image 128×96, coc ramp 0…8: mean absolute difference vs `RFReference.render` < 2/255 and max < 12/255); `testSizeAndNoAlphaLoss` (output same size, alpha 255); `testLargeImageDoesNotCrash` (4096×3072 synthetic, coc 6 → returns).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** the shader and the renderer (shared texture storage, one compute pass, 8-bit BGRA in/out; convert to/from linear inside the kernel). `RFReference.render` is a straightforward CPU gather with the same sampling pattern (tests only).
- [ ] **Step 4: Run** → PASS. Also print the time of the 1600×1067 render in the test log; it must be under 100 ms on this Mac (spec anti-goal).
- [ ] **Step 5: Commit** `feat(refocus): Metal depth-of-field renderer`.

### Task 6: Picture intake and state

**Files:**
- Create: `Sources/Refocus/RFImage.swift`, `Sources/Refocus/RFState.swift`, `Tests/RefocusTests/RFImageTests.swift`, `Tests/RefocusTests/RFStateTests.swift`
- Reference: `DPImage.swift`, `DPState.swift` (`setImage(data:name:)`, `setImage(file:)`, `dropHadNoPicture()`)

**Interfaces:**
- Produces: `enum RFImage { static func load(data: Data) -> CGImage?; static func load(file: URL) -> CGImage?  /* EXIF orientation applied */; static func resized(_ image: CGImage, longSide: Int) -> CGImage?; static func resample(_ map: RFDepthMap, toWidth: Int, height: Int) -> RFDepthMap /* bicubic */; static func png(_ image: CGImage) -> Data? }`.
- `@MainActor @Observable final class RFState` with: `init(models: RFModelStore, estimate: @escaping (CGImage) async throws -> RFDepthMap, render: @escaping (CGImage, [Float], Float) throws -> CGImage)` (closures so tests need no model or GPU), `var preview: CGImage?`, `var original: CGImage?`, `var focus: CGPoint /* 0…1 in the upright picture */`, `var band: Float = RFBlurPlan.defaultBand`, `var notice: String?`, `var modelState: ModelState` (missing / downloading(Double) / ready / damaged), `func setImage(data: Data, name: String)`, `func setImage(file: URL)`, `func dropHadNoPicture()`, `func setFocus(x: Double, y: Double)`, `func setBand(_ value: Float)`, `func downloadModel() async`. Preview works on a copy with long side ≤ 1600; setting focus or band re-renders (latest wins; earlier renders are cancelled).

- [ ] **Step 1: Write failing tests:** `RFImageTests`: `testExifOrientationIsApplied` (PNG/JPEG fixture with orientation 6, 40×20 stored → loaded 20×40), `testResizedKeepsProportions`, `testResampleDepthMap`. `RFStateTests` (fake closures): `testSetImageEstimatesDepthOnce` (setFocus ×3 → one estimate, three renders requested but only the last delivered), `testNotAPictureGivesNotice` (garbage data → `notice` non-nil, `original` unchanged), `testDropWithoutModelKeepsState` (`modelState == .missing` → notice, no crash), `testFocusIsClampedTo01`, `testBandIsClampedTo0…maxBand`, `testNewPictureResetsFocusToCentre`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** `RFImage` with `CGImageSource` + `kCGImagePropertyOrientation` (use thumbnail options `kCGImageSourceCreateThumbnailWithTransform` to apply it). `RFState` renders in a `Task` stored in a property and cancelled on change.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(refocus): picture intake and state`.

### Task 7: Full-size render and saving

**Files:**
- Modify: `Sources/Refocus/RFState.swift`
- Create: `Sources/Refocus/RFSaver.swift`, `Tests/RefocusTests/RFSaverTests.swift`; extend `RFStateTests.swift`
- Reference: `DPDesktopSaver.swift`, `TUState.handOver`

**Interfaces:**
- Produces: `enum RFSaver { static func nextURL(prefix: String, in folder: URL) -> URL; static func saveToDesktop(_ png: Data, in folder: URL = desktopFolder) throws -> URL }` (same naming scheme as `DPDesktopSaver`, prefix `Refocus`); `RFState.renderFullSize() async throws -> Data` (PNG at the original's size, the depth map resampled to it, `maxRadius = RFBlurPlan.maxRadius(forLongSide:)`); `RFState.saveToResults(contribute: ([String: Any]) async -> [String: Any]?) async`; `RFState.saveToDesktop()`.
- Results message: `["result": ["path": <png in the plug-in's temp folder>, "name": "Refocus", "description": <text: focus point as %, band>]]`; `answer["problems"]` non-empty → `notice` with the first problem.

- [ ] **Step 1: Write failing tests:** `testNextURLNumbering`; `testSaveToDesktopWritesPNG` (temp folder); `testRenderFullSizeHasOriginalSize` (fake render closure records the size it was given: 3000×2000 original → called with 3000×2000 and radius 30); `testSaveToResultsSendsContribute` (fake `contribute` captures the dictionary: keys `path`, `name == "Refocus"`, file exists); `testResultsProblemBecomesNotice`; `testHugePictureRendersInTiles` (8192×6144 fake pipeline: the render closure is never given an image with more than 64 Mpixel at once — render in horizontal bands with an overlap of `ceil(maxRadius)` rows).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** The bands keep memory flat; the depth map is resampled per band. Reuse the `tempFolder` handed in by the `context` message as `TUState` does.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(refocus): full-size render, Results and Desktop`.

### Task 8: The card

**Files:**
- Create: `Sources/Refocus/RFView.swift`, `Sources/Refocus/RFFocusMapper.swift`, extend `Strings.swift`; Tests: `RFFocusMapperTests.swift`, `StringsTests.swift`
- Modify: `RefocusPlugin.swift` (view controller, actions)
- Reference: `DPView.swift` (drop, chooser, download button), `StringsTests.swift` of Depth & Pose

**Interfaces:**
- Produces: `enum RFFocusMapper { static func fraction(point: CGPoint, in viewSize: CGSize, imageSize: CGSize) -> CGPoint? }` (the picture is shown aspect-fit; clicks on the letterbox bars return nil; result is in 0…1 of the picture); `RFView(state:actions:)`.
- Layout (spec «Interfaccia»): one card; the picture with the focus marker; drop target for `.image`, `.fileURL`, `.url` (same `drop` logic as `DPView`; several providers → take the first and say so); «Choose…» button (`NSOpenPanel`, images only); beneath the picture the slider *Depth of field* bound to `state.band`; buttons *Save to Results*, *Save to Desktop*; when `modelState != .ready` the picture area shows the download button with progress.

- [ ] **Step 1: Write failing tests:** `testCentreClickMapsToHalf`; `testClickOnLetterboxIsNil` (wide picture in a square view); `testTopLeftOfPictureIsZero`; Strings: every key has a non-empty text in every language the app ships (copy the loop of `DP StringsTests`).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** the view with the design system (`DTHubDesign` card, buttons, slider style as `DPView`); wire `RefocusPlugin` actions to `RFState`.
- [ ] **Step 4: Run** → PASS; then **look at it:** build with `Plugins/Refocus/Scripts/build.sh <folder>`, install into the app as the other plug-ins are tried (see Task 10) and check drop, chooser, click and slider with a real picture.
- [ ] **Step 5: Commit** `feat(refocus): the card`.

### Task 9: MCP tools

**Files:**
- Create: `Sources/Refocus/RFTools.swift`, `Tests/RefocusTests/RFToolsTests.swift`
- Modify: `RefocusPlugin.swift` (`tool.call` → `RFTools.handle`), `Packages/Tests/PluginHostTests/RealPluginToolsTests.swift`, `docs/superpowers/specs/2026-11-08-server-mcp-design.md` (new section)
- Reference: `DPTools.swift`, `DPToolsTests.swift`

**Interfaces:**
- Produces: `enum RFTools { static let declarations: [DTHubTool]; struct Connection { var contribute: @MainActor ([String: Any]) async -> [String: Any]? }; static func handle(_ call: DTHubToolCall, state: RFState, connection: Connection) async -> Data }`.
- Tools: `get_status` (read: picture name and size, focus, band, model state, last notice), `set_source` (edit; parameter `image` with `DTHubToolParameter.imageFormat`: result_id or path), `set_focus` (edit; numbers `x`, `y` in 0…1, out of range → error), `set_depth_of_field` (edit; number `band` 0…0.3), `render` (edit; renders the preview and answers its size), `save` (edit; saves to Results, optional boolean `desktop`). Failures return `DTHubMessage.toolResult(text, isError: true)`; text from the picture's name is data.

- [ ] **Step 1: Write failing tests** (fake state closures, as `DPToolsTests`): each tool's success path; `testSetFocusOutOfRangeIsError`; `testSetBandOutOfRangeIsError`; `testRenderWithoutPictureIsError`; `testSaveSendsResult`; `testNoToolStartsARun` (all declarations have `level != .generate`).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** Add the real-bundle test to `RealPluginToolsTests.swift` in the style of the existing ones (never on the user's data: generate a synthetic picture in a temp folder). Add the spec section and the «For AI agents (MCP)» paragraph to the plug-in README (Task 10).
- [ ] **Step 4: Run** `swift test` in the package and the `PluginHostTests` target (`swift test --filter RealPluginToolsTests` in `Packages`) → PASS.
- [ ] **Step 5: Commit** `feat(refocus): MCP tools`.

### Task 10: Documentation, build and manual check

**Files:**
- Create: `Plugins/Refocus/README.md`
- Modify: `Plugins/README.md` (table row, count «Eighteen plug-ins», install link), `README.md` («Plug-in tools» row and plug-in list), `docs/superpowers/briefing-prossima-sessione.md` (section «PLUG-IN NUOVO» → built, unpublished)

- [ ] **Step 1: Write the README** (what it does, the one-card UI, the model shared with Depth & Pose and its download, «For AI agents (MCP)», limits from the spec's «Prove fatte»); add the rows to both READMEs.
- [ ] **Step 2: Run the whole package tests** `cd Plugins/Refocus && swift test` → all PASS (skips allowed only for the live model test).
- [ ] **Step 3: Build signed** `DTHUB_SIGN_LIKE_APP="/Applications/DT Hub.app" Plugins/Refocus/Scripts/build.sh <new empty folder>`; check `codesign -dvv` gives the same `TeamIdentifier` as the app.
- [ ] **Step 4: Manual check** with the app: install the bundle as the other plug-ins are installed for testing; with the Core ML model present, drop `Test vari/2026-12-11/202644-7.png`, click the woman, move the slider; compare with `strada-dof.jpg` of the study (same look, same ordering of sharp/blurred planes); try the Results-strip drag, the chooser, an 8192 px picture, a rotated phone photo, a text file.
- [ ] **Step 5: Commit** `docs(refocus): README, plug-in tables, briefing`. **Do not publish or push**: wait for the user's explicit go-ahead.

---

## Self-review

- **Spec coverage:** goals (clic + slider + anteprima viva → Tasks 5, 6, 8; save → 7; MCP → 9; shared model folder → 2), non-goals (no splat/MoGe/strength slider → Global Constraints), anti-goals (halos, latency, colours changed, silent downloads → Tasks 5 (identity + 100 ms), 2 (button only)), UI one card → 8, builder's open points (how the picture arrives → Task 6/8 copy `DPView.drop`; results contract → `contribute(["result"…])` found in `TUState.handOver`; Metal kernel choice → Task 5 gather, measured; large files → Task 7 bands).
- **Types:** `RFDepthMap`, `RFBlurPlan.circleOfConfusion`, `RFRenderer.render(_:coc:maxRadius:)`, `RFState` closures and `RFTools.Connection` are used with the same names in later tasks.
- **Proportion:** about 3× the spec's length, mostly signatures and test names; no function bodies.
