# TIFF float accanto al PNG — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Salvare, su richiesta, un TIFF float a 32 bit accanto a ogni PNG generato.

**Architecture:** La libreria DrawThings-Swift conserva i tensori finali e li sa convertire in `CGImage` float. DTBridge li annuncia con un nuovo `GenerationUpdate` prima di `.finished`; `GenerationSession` li passa all'`ImageStore`, che scrive il file gemello.

**Tech Stack:** Swift 6, CoreGraphics, ImageIO, Swift Testing, SwiftUI.

**Spec:** `docs/superpowers/specs/2026-12-03-tiff-float-sidecar-design.md`

## Global Constraints

- Opzione spenta di default. Chiave `UserDefaults`: `output.floatTIFF`.
- PNG, nome e metadati invariati. Il gemello è `<stesso nome>.tiff` nella stessa cartella.
- TIFF a 32 bit float, spazio `CGColorSpace.extendedLinearSRGB`; RGB `v = (x + 1) / 2`, poi sRGB→lineare col segno (`|v| <= 0.04045 ? |v|/12.92 : ((|v|+0.055)/1.055)^2.4`), senza clamp; alpha com'è (0…1).
- Solo immagini fisse. Nessuna modifica al server. Start image e moodboard invariati.
- Un errore sul TIFF non fa perdere il PNG.
- Il TIFF porta il tag TIFF Software = `DT Hub`.
- Libreria da modificare: `ThirdParty/DrawThings-Swift` (non `Packages/.build/checkouts`); la modifica va annotata in `PATCH.md`.
- Testi dell'interfaccia in `App/Localizable.xcstrings`, en e it (`CatalogTests`).
- Ramo `tiff-float` da `main`. I file non tracciati già presenti non si aggiungono.

## Review Focus

1. Un `.tiff` dell'utente con lo stesso nome di un PNG in una cartella extra della galleria: cestinando il PNG deve restare (Task 3).
2. TIFF non scrivibile (disco pieno, esiste già un file con quel nome): PNG salvato, file esistente intatto, errore nel log, nessun badge (Task 3).
3. Batch di N immagini o cloud in Bridge Mode: ogni PNG riceve il proprio float, non quello di un'altra immagine o di un invio intermedio (Task 4).
4. Immagine con trasparenza (tensore ARGB): alpha conservato, canali nell'ordine giusto (Task 2).
5. NaN o infinito nel tensore: scritto il grigio medio (0.21404 lineare, come il percorso a 8 bit), alpha 1 (Task 2).

Fuori portata in v1: HiDream-O1 (tensore a patch) non produce il TIFF.

---

### Task 1: Prova di apertura e di ciò che manda il server (prima di tutto)

**Files:** solo cartella temporanea, nessun file del repo.

- [ ] **Step 1:** Scrivere uno script Swift che crea `prova-float32.tiff` 1024×256, RGB 32 bit float `extendedSRGB`: gradiente da -0.1 a 1.1, tag Software `DT Hub`; e il PNG a 8 bit dello stesso gradiente.
- [ ] **Step 2:** L'utente apre i due file in Photoshop e Affinity. Atteso: stessi toni; con l'esposizione abbassata nel TIFF ricompare il dettaglio oltre il bianco. **Se non si apre o i toni differiscono: fermarsi e tornare alla spec.**
- [ ] **Step 3:** Con un server acceso, in un test temporaneo in `DrawThingsClientTests` (non committato) stampare minimo e massimo del tensore finale di una generazione, prima della conversione, e il suo identificativo di compressione (primi 4 byte: 0, 0x217, 0xf7217). Riportare i numeri all'utente: se i valori stanno esattamente in -1…1 il server probabilmente taglia, e il TIFF guadagna solo precisione. Annotare l'esito nella spec, sezione «Da verificare».

### Task 2: Libreria — tensori finali e conversione float

**Files:**
- Create: `ThirdParty/DrawThings-Swift/Sources/DrawThingsClient/Tensors/TensorFloatImage.swift`
- Modify: `.../Generation/GenerationResult.swift`, `.../Transport/DrawThingsService.swift` (`run`, circa righe 255-312), `ThirdParty/DrawThings-Swift/PATCH.md`
- Test: `ThirdParty/DrawThings-Swift/Tests/DrawThingsClientTests/TensorFloatImageTests.swift`

**Interfaces (Produces):**
- `ImageHelpers.dtTensorToFloatCGImage(_ tensorData: Data) throws -> CGImage?` — solo per tensori finali; nil se i canali non sono 3 o 4.
- `GenerationResult.tensors: [Data]` — stesso ordine di `images`; parametro d'init `tensors: [Data] = []`.

- [ ] **Step 1: Test che falliscono.** Header come in `imageToDTTensor` (17 UInt32, payload Float16, offset 68). Helper del test: costruisce il tensore da `[Float16]`, e rilegge la `CGImage` disegnandola in un contesto float `extendedLinearSRGB`.
  - `rgbIsMappedWithoutClamp`: valori `[-1.2, 0, 1.2]` → `-0.01002, 0.21404, 1.2428` (tolleranza 0.001); `bitsPerComponent == 32`.
  - `planarTensorMatchesInterleaved`: lo stesso 2×1 in NCHW e NHWC dà gli stessi pixel.
  - `argbKeepsAlpha`: pixel ARGB `[0.5, 1, -1, -1]` → rosso 1, verde 0, blu 0, alpha 0.5 (alpha non premoltiplicato nella `CGImage`: `CGImageAlphaInfo.last`).
  - `nonFiniteBecomesGray`: NaN e +inf in RGB → 0.21404 (grigio medio); in alpha → 1.
  - `latentChannelsGiveNil`: 16 canali → `nil`.
  - `truncatedTensorThrows`: payload corto → errore.
- [ ] **Step 2:** `swift test --package-path ThirdParty/DrawThings-Swift --filter TensorFloatImage` → FAIL (funzione assente).
- [ ] **Step 3:** Implementare la funzione. Riusare `TensorDecompression.decompressIfNeeded`, l'allineamento e gli stessi controlli di dimensione di `dtTensorToCGImage`. Uscita RGB `noneSkipLast` o RGBA `last`, `floatComponents`, `byteOrder32Little`.
- [ ] **Step 4:** In `run`, raccogliere i `tensor` completati accanto a `images` e passarli a `GenerationResult`. Aggiungere il paragrafo in `PATCH.md`.
- [ ] **Step 5:** `swift test --package-path ThirdParty/DrawThings-Swift` → PASS.
- [ ] **Step 6:** Commit `DrawThings-Swift: final tensors and float images`.

### Task 3: HubCore — scrittura, cestino, impostazione

**Files:**
- Create: `Packages/Sources/HubCore/Output/FloatTIFF.swift`
- Modify: `Packages/Sources/HubCore/Output/ImageStore.swift`, `Packages/Sources/HubCore/Output/OutputSettingsStore.swift` (o il file che la contiene)
- Test: `Packages/Tests/HubCoreTests/FloatTIFFTests.swift`

**Interfaces (Produces):**
- `FloatTIFF.url(besides png: URL) -> URL` (`public enum FloatTIFF`)
- `FloatTIFF.write(_ image: CGImage, besides png: URL) throws -> URL` — lancia `ImageStoreError.cannotWrite`, non sovrascrive.
- `FloatTIFF.isOurs(_ url: URL) -> Bool` (tag Software == `DT Hub`)
- `FloatTIFF.exists(besides png: URL) -> Bool` = il gemello esiste ed è nostro.
- `OutputSettingsStore.savesFloatTIFF() -> Bool`, `setSavesFloatTIFF(_:)`

- [ ] **Step 1: Test che falliscono**, in una cartella temporanea:
  - `writesTwinWithSameName`: `a.png` → `a.tiff`, 32 bit, `-0.1` e `1.1` riletti entro 0.001.
  - `neverOverwrites`: con `a.tiff` preesistente `write` lancia e i byte restano uguali.
  - `trashTakesOwnTwin`: `PNGImageStore.trash(a.png)` toglie anche il gemello nostro.
  - `trashLeavesForeignTiff`: un `a.tiff` senza tag resta.
  - `settingIsOffByDefault`: `UserDefaults(suiteName:)` nuovo → `false`.
- [ ] **Step 2:** `swift test --package-path Packages --filter FloatTIFF` → FAIL.
- [ ] **Step 3:** Implementare. Il cestino va in `ImageStore.trash`, nel ramo `png` che già toglie l'MP4; controllare `isOurs` prima di cestinare. Se la scrittura fallisce, rimuovere il file parziale creato da questa chiamata.
- [ ] **Step 4:** stesso comando → PASS.
- [ ] **Step 5:** Commit `Float TIFF twin: write, trash, setting`.

### Task 4: Dal backend al salvataggio

**Files:**
- Modify: `Packages/Sources/HubKit/Generation/GenerationJob.swift` (`GenerationUpdate`), `Packages/Sources/DTBridge/JobMapper.swift`, `Packages/Sources/DTBridge/DrawThingsBackend.swift`, `Packages/Sources/HubCore/Generation/GenerationSession.swift`, `App/Connection/DrawThingsConnection.swift` (`makeBackend`), `Packages/Tests/DTBridgeTests/LiveServerTests.swift` (nuovo case nello switch)
- Test: `Packages/Tests/DTBridgeTests/JobMapperFloatTests.swift`, `Packages/Tests/HubCoreTests/GenerationSessionTests.swift`

**Interfaces:**
- Consumes: Task 2 e Task 3.
- Produces: `case floatImages([CGImage?])` in `GenerationUpdate`, emesso subito prima di `.finished`, un elemento per immagine finale.
- `JobMapper.floatImages(for event: GenerationEvent, expected: Int, videoFPS: Double?) -> [CGImage?]?` — nil per eventi diversi da `.completed`, per i video o senza tensori; usa gli ultimi `max(1, expected)` tensori, come `finalImages`; un errore di conversione dà nil in quella posizione.
- `DrawThingsBackend.init(..., wantsFloat: @escaping @Sendable () -> Bool = { false })` — letto a ogni `generate`.

- [ ] **Step 1: Test che falliscono.**
  - `takesTheLastExpectedTensors`: 3 tensori con valori diversi, `expected: 2` → 2 immagini, nell'ordine del 2° e 3°.
  - `videoHasNoFloats`: `videoFPS: 24` → nil.
  - `sessionWritesTwinPerImage`: backend finto con `[.floatImages([f, nil]), .finished([a, b])]` e `PNGImageStore` temporaneo → solo il primo risultato ha il gemello.
  - `floatsDoNotCarryToNextBatch`: due batch, float solo nel primo → il secondo non ha gemello.
  - `twinFailureKeepsPNG`: `.tiff` che esiste già per forza (store finto o file creato prima) → `fileURL` valorizzato, `saveError == nil`.
- [ ] **Step 2:** `swift test --package-path Packages --filter 'JobMapperFloat|GenerationSession'` → FAIL.
- [ ] **Step 3:** Implementare. In `GenerationSession` tenere i float in una variabile locale al batch, passarla a `save(...)` e azzerarla; dopo il PNG riuscito chiamare `FloatTIFF.write`, con l'errore solo registrato con `Logger`. Il ramo `intermediate` ignora i float. In `makeBackend` passare `{ OutputSettingsStore().savesFloatTIFF() }`.
- [ ] **Step 4:** `swift test --package-path Packages` → PASS.
- [ ] **Step 5:** Commit `Save the float TIFF with each generated picture`.

### Task 5: Opzione nelle Preferenze e badge

**Files:**
- Modify: `App/Preferences/OutputPreferencesView.swift`, `App/Results/ResultsView.swift` (accanto a `videoBadge`), `App/Results/GalleryThumbnails.swift` (`Thumbnail.hasFloat`), `App/Results/ExploreView.swift` (overlay), `App/Localizable.xcstrings`

**Interfaces:** Consumes: `FloatTIFF.exists(besides:)`, `OutputSettingsStore`.

- [ ] **Step 1:** In Preferenze › Output un `Toggle`: chiave `prefs.output.floatTIFF` («Also save a 32-bit float TIFF» / «Salva anche un TIFF float a 32 bit»); nota `prefs.output.floatTIFF.note` («About 12 MB per megapixel. Pictures only.» / «Circa 12 MB per megapixel. Solo immagini.»).
- [ ] **Step 2:** Badge a capsula con testo `TIFF` (stesso stile del badge video) nella striscia dei risultati e nelle miniature di Esplora.
- [ ] **Step 3:** `swift test --package-path Packages --filter CatalogTests` → PASS; `xcodebuild -project DTHub.xcodeproj -scheme DTHub -configuration Debug build` → BUILD SUCCEEDED (se lo schema ha un altro nome: `xcodebuild -list`).
- [ ] **Step 4:** Prova nell'app: opzione spenta → solo PNG; accesa, batch di 2 → 2 PNG + 2 TIFF e badge; cestino → spariscono entrambi; modello con trasparenza → alpha corretto. Controllare il peso di un file a 1024².
- [ ] **Step 5:** Commit `Float TIFF option and badge`. Niente push, merge o aggiornamento di `/Applications` senza richiesta.
