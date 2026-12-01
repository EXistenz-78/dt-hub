# Risultati: modalità Compare, piano di implementazione

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** con due immagini selezionate nella striscia, la vista grande le mostra sovrapposte con un cursore.

**Architecture:** la logica pura (quando si attiva, quale è A, cursore, limiti dello spostamento, caricamento) va in
`HubCore` con i test. Una vista nuova, `CompareView`, sostituisce l'immagine singola in `ResultsView.imageArea` e riusa
`ResultZoom` e il monitor della rotella.

**Tech Stack:** Swift 6.2, SwiftUI, macOS 26, Swift Testing.

**Spec:** [docs/superpowers/specs/2026-12-01-compare-risultati-design.md](../specs/2026-12-01-compare-risultati-design.md)

## Global Constraints

- Si attiva solo con esattamente due immagini selezionate, nessuna video, nessuna generazione in corso.
- A (a sinistra) è la più vecchia, B (a destra) la più recente; `session.results` è ordinato dalla più recente.
- Cursore al centro all'attivazione; entrambe le immagini a piena risoluzione dal file.
- Testi nuovi in `App/Localizable.xcstrings`, en e it, con modifiche minime al file.
- Nessun cambiamento al protocollo dei plug-in né agli strumenti MCP.
- Test: `swift test --no-parallel` in `Packages` (in parallelo alcuni test falliscono sotto carico).

## Review Focus

1. File di una delle due immagini spostato o cancellato: si usa la copia in memoria (test in Task 1).
2. Una delle due va nel Cestino mentre si confronta: il confronto si chiude (test in Task 1).
3. Proporzioni diverse: zoomando si raggiungono i bordi di entrambe, e nessuna sbuca oltre il cursore (limiti testati in
   Task 1, maschera verificata a video in Task 2).
4. Selezione cambiata mentre le immagini si caricano: non compaiono quelle vecchie (Task 2, verifica a video).
5. Cursore trascinato fuori dalla vista, o vista larga zero: resta tra 0 e 1 (test in Task 1).

---

### Task 1: logica del confronto (`HubCore`)

**Files:**
- Create: `Packages/Sources/HubCore/Session/ResultCompare.swift`
- Test: `Packages/Tests/HubCoreTests/ResultCompareTests.swift`

**Interfaces:**
- Consumes: `GeneratedImage` (`id`, `image`, `fileURL`, `videoURL`, `job.isVideo`), `PNGImageStore.image(at:maxPixel:)`.
- Produces:
  - `public struct ResultCompare: Equatable, Sendable { public let before: UUID; public let after: UUID }`
  - `public static func of(selected: Set<UUID>, newestFirst: [GeneratedImage], isRunning: Bool) -> ResultCompare?`
  - `public static func divider(x: CGFloat, width: CGFloat) -> CGFloat` (frazione 0…1; larghezza ≤ 0: 0.5)
  - `public static func panBounds(_ a: CGSize, _ b: CGSize) -> CGSize` (il massimo di ciascun lato)
  - `public static func fullImage(of result: GeneratedImage) -> CGImage` (dal file, `maxPixel: 16384`; altrimenti `result.image`)

- [ ] **Step 1: scrivere i test**

```swift
import CoreGraphics
import Foundation
import HubKit
import Testing

@testable import HubCore

struct ResultCompareTests {
  func result(file: URL? = nil, video: Bool = false, width: Int = 8) -> GeneratedImage {
    var made = GeneratedImage(
      image: testImage(width: width, height: width), job: GenerationJob(prompt: "p", model: "m.ckpt", parameters: .default),
      date: .now, fileURL: file, saveError: nil)
    if video { made.videoURL = URL(fileURLWithPath: "/tmp/clip.mp4") }
    return made
  }

  @Test func twoPicturesCompareWithTheOlderOnTheLeft() {
    let (newer, middle, older) = (result(), result(), result())
    let pair = ResultCompare.of(selected: [newer.id, older.id], newestFirst: [newer, middle, older], isRunning: false)
    #expect(pair?.before == older.id && pair?.after == newer.id)
  }

  @Test func onlyExactlyTwoPicturesCompare() {
    let all = [result(), result(), result()]
    for count in [0, 1, 3] {
      #expect(ResultCompare.of(selected: Set(all.prefix(count).map(\.id)), newestFirst: all, isRunning: false) == nil)
    }
  }

  @Test func aClipOrARunningGenerationDoesNotCompare() {
    let (picture, clip, other) = (result(), result(video: true), result())
    #expect(ResultCompare.of(selected: [picture.id, clip.id], newestFirst: [picture, clip], isRunning: false) == nil)
    #expect(ResultCompare.of(selected: [picture.id, other.id], newestFirst: [picture, other], isRunning: true) == nil)
  }

  @Test func aPictureThatLeftTheStripEndsTheComparison() {
    let (a, b) = (result(), result())
    #expect(ResultCompare.of(selected: [a.id, b.id], newestFirst: [a], isRunning: false) == nil)
  }

  @Test func theDividerStaysInsideTheView() {
    #expect(ResultCompare.divider(x: 250, width: 1000) == 0.25)
    #expect(ResultCompare.divider(x: -40, width: 1000) == 0)
    #expect(ResultCompare.divider(x: 1400, width: 1000) == 1)
    #expect(ResultCompare.divider(x: 10, width: 0) == 0.5)
  }

  @Test func thePanReachesTheEdgesOfBothShapes() {
    let bounds = ResultCompare.panBounds(CGSize(width: 400, height: 200), CGSize(width: 300, height: 500))
    #expect(bounds == CGSize(width: 400, height: 500))
  }

  @Test func thePictureIsReadWholeFromItsFile() throws {
    let url = try PNGImageStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Compare-\(UUID())"))
      .save(testImage(width: 3000, height: 1500), job: result().job, index: 0, date: .now)
    #expect(ResultCompare.fullImage(of: result(file: url)).width == 3000)
  }

  @Test func aMissingFileFallsBackToThePictureInMemory() {
    let gone = URL(fileURLWithPath: "/tmp/DTHub-gone-\(UUID()).png")
    #expect(ResultCompare.fullImage(of: result(file: gone, width: 16)).width == 16)
  }
}
```

- [ ] **Step 2:** `cd Packages && swift test --no-parallel --filter ResultCompareTests` → non compila: `ResultCompare` non esiste.
- [ ] **Step 3:** scrivere `ResultCompare` con le firme sopra. Video: `videoURL != nil || job.isVideo`.
- [ ] **Step 4:** stesso comando → 8 test verdi.
- [ ] **Step 5:** `git add` dei due file; commit `Results: the rules of the comparison of two pictures`.

### Task 2: la vista e il suo innesto

**Files:**
- Create: `App/Results/CompareView.swift`
- Modify: `App/Results/ResultsView.swift` (`imageArea`; `ZoomEventMonitor` da `private` a interno)
- Modify: `App/Localizable.xcstrings`

**Interfaces:**
- Consumes: `ResultCompare` (Task 1), `ResultZoom` (`zoom(by:at:view:fitted:)`, `pan(by:view:fitted:)`, `reset()`),
  `ZoomEventMonitor(isActive:onZoom:)`.
- Produces: `struct CompareView: View { let before: GeneratedImage; let after: GeneratedImage }`

- [ ] **Step 1: `CompareView`.** Stato proprio: le due immagini caricate (legate agli id della coppia, caricate fuori dal
  main actor con `.task(id:)`; finché mancano si mostra `result.image`), `ResultZoom`, frazione del cursore (0.5),
  ultimi valori di trascinamento e pizzico. Ogni immagine: `scaledToFit` con padding 6, poi `scaleEffect` e `offset` comuni,
  in un riquadro grande quanto la vista, **mascherato dopo lo zoom** alla sua metà (A da 0 al cursore, B dal cursore alla
  fine): così con proporzioni diverse una non sbuca dietro l'altra. Per zoom e spostamento il `fitted` è
  `ResultCompare.panBounds` delle due. Gesti: rotella (monitor), pizzico, trascinamento fuori dalla maniglia = sposta,
  doppio clic = `reset()`. Cursore: linea verticale 2 pt bianca con maniglia tonda in vetro
  (`chevron.left.chevron.right`), area di presa larga almeno 24 pt, `highPriorityGesture` che usa
  `ResultCompare.divider(x:width:)`; accessibile come elemento regolabile (passi del 10%) con etichetta
  `results.compare.handle`. Lettere `A` in basso a sinistra e `B` in basso a destra
  (letterali, capsula scura): in alto a destra c'è già il pulsante della barra laterale.
- [ ] **Step 2: innesto.** In `ResultsView`: proprietà calcolata
  `compare: (before: GeneratedImage, after: GeneratedImage)?` da `ResultCompare.of(selected: picks.ids, newestFirst: session.results, isRunning: session.isRunning)`;
  in `imageArea` il ramo del confronto viene prima di video e immagine singola, con `.id` sulla coppia così zoom e cursore
  ripartono a ogni coppia nuova.
- [ ] **Step 3: stringa** `results.compare.handle`: en «Comparison divider», it «Cursore di confronto».
- [ ] **Step 4: verifica.** `xcodebuild -project DTHub.xcodeproj -scheme DTHub -configuration Debug -derivedDataPath build build`
  → `BUILD SUCCEEDED`; `cd Packages && swift test --no-parallel` → tutto verde.
- [ ] **Step 5: prova a video** (build con il server rimesso dentro, come nelle prove precedenti): due immagini uguali di
  taglia diversa, due di proporzioni diverse, zoom e spostamento, selezione che cambia, terza immagine aggiunta, video.
- [ ] **Step 6:** commit `Results: compare two pictures with a divider`.
