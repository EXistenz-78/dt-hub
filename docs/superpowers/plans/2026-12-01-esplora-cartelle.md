# Esplora: mostrare e nascondere le cartelle, piano di implementazione

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** nella galleria Esplora, un occhio per riga mostra, nasconde o isola i progetti e le cartelle extra.

**Architecture:** `GalleryModel` tiene l'insieme delle fonti nascoste, lo salva e lo applica prima di `GalleryFilter`.
Il menù «Cartelle» di `ExploreView` diventa un popover in un file suo.

**Tech Stack:** Swift 6.2, SwiftUI, macOS 26, Swift Testing.

**Spec:** [docs/superpowers/specs/2026-12-01-esplora-cartelle-design.md](../specs/2026-12-01-esplora-cartelle-design.md)

## Global Constraints

- ⌥+clic: se la riga è l'unica visibile, la nasconde e mostra le altre; altrimenti mostra solo lei.
- Appartenenza: sotto la cartella di uscita = Progetti; altrimenti la cartella extra più profonda che contiene il file.
- `gallery-hidden.json` accanto a `gallery-folders.json`, che non cambia formato.
- Testi in `App/Localizable.xcstrings`, en e it, con modifiche minime al file.
- Test: `swift test --no-parallel` in `Packages`.

## Review Focus

1. Cartella sotto `/tmp` o raggiunta da un collegamento: i file trovati dalla scansione devono appartenerle (test con
   scansione vera, Task 1).
2. Due cartelle con nomi che iniziano uguale (`Foto` e `Foto 2`): nascondere l'una non nasconde l'altra (test, Task 1).
3. Cartella di uscita contenuta in una cartella extra: le immagini dei progetti restano di Progetti (test, Task 1).
4. Immagine selezionata che viene nascosta: esce dalla selezione, e ⌫ non la tocca (test, Task 1).
5. File `gallery-hidden.json` che nomina una cartella non più in elenco: non nasconde niente e non accende il pulsante
   (test, Task 1).

---

### Task 1: logica (`HubCore`)

**Files:**
- Modify: `Packages/Sources/HubCore/Gallery/GalleryModel.swift`
- Modify: `Packages/Sources/HubCore/Gallery/GalleryStores.swift`
- Test: `Packages/Tests/HubCoreTests/GalleryVisibilityTests.swift`

**Interfaces:**
- Produces:
  - `public enum GallerySource: Hashable, Sendable { case projects; case folder(URL) }`
  - `GalleryModel.sources: [GallerySource]` (`.projects`, poi le cartelle extra nell'ordine dell'elenco)
  - `GalleryModel.isVisible(_ source: GallerySource) -> Bool`
  - `GalleryModel.hidesSomething: Bool`
  - `GalleryModel.toggle(_ source: GallerySource)` e `GalleryModel.solo(_ source: GallerySource)` (la regola ⌥+clic);
    tutte e due salvano e chiamano `clampSelection()`
  - `GalleryFoldersStore.hiddenURL: URL`, `loadHidden() -> Set<String>`, `saveHidden(_:)`; la stringa vuota è Progetti,
    una cartella è il suo percorso

- [ ] **Step 1: test** in `GalleryVisibilityTests` (ambiente temporaneo come in `GalleryModelTests`, con `refresh()` vero):
  - `hidingAFolderTakesItsPicturesOutAndShowingItBringsThemBack`: un progetto e cartelle `Foto`, `Foto 2`;
    `toggle(.folder(foto))` → `visible` ha progetto e `Foto 2`, non `Foto`; di nuovo → tutte e tre.
  - `hidingProjectsLeavesTheFolders`: `toggle(.projects)` → solo le immagini delle cartelle.
  - `optionClickShowsOnlyThatSourceThenInvertsIt`: `solo(a)` → visibile solo `a` (progetti nascosti); `solo(a)` →
    nascosta solo `a`; `solo(a)` → di nuovo solo `a`.
  - `theDeepestFolderOwnsAPictureAndProjectsOwnTheOutputFolder`: cartelle extra `root` (che contiene l'uscita) e
    `root/inner`; nascondere `root` lascia le immagini dei progetti e di `inner`.
  - `aHiddenPictureLeavesTheSelection`: selezionata un'immagine, `toggle` della sua fonte → `selection.ids` vuoto.
  - `theChoiceSurvivesAModelMadeAgain`: dopo `toggle`, un modello nuovo sugli stessi file ha la stessa visibilità.
  - `aRemovedFolderIsForgotten`: nascosta, `removeFolder`, `addFolder` → visibile; `hidesSomething` falso.
  - `aHiddenEntryForAnUnknownFolderDoesNothing`: `saveHidden(["/nowhere"])` → `hidesSomething` falso, tutto visibile.
- [ ] **Step 2:** `cd Packages && swift test --no-parallel --filter GalleryVisibilityTests` → non compila (`toggle` non esiste).
- [ ] **Step 3:** implementare. Il confronto è su `url.standardizedFileURL.path` + `"/"` come prefisso, lo stesso
  standard dei percorsi di `GalleryEntry`; `visible` filtra le fonti nascoste prima di `GalleryFilter.apply`, e salta il
  calcolo se non c'è niente di nascosto. `removeFolder` toglie la cartella anche dalle nascoste.
- [ ] **Step 4:** stesso comando → 8 test verdi; poi tutta la suite verde.
- [ ] **Step 5:** commit `Explore: sources that can be hidden or shown alone`.

### Task 2: il pannellino

**Files:**
- Create: `App/Results/ExploreFoldersButton.swift`
- Modify: `App/Results/ExploreView.swift` (via `foldersMenu`)
- Modify: `App/Localizable.xcstrings`

**Interfaces:**
- Consumes: Task 1.
- Produces: `struct ExploreFoldersButton: View { @Bindable var model: GalleryModel }`

- [ ] **Step 1: la vista.** Pulsante pill «Cartelle» (`results.explore.folders`), `prominent` se `model.hidesSomething`;
  popover largo almeno 260 pt con le righe della spec, in uno `ScrollView` alto al massimo 360 pt. L'occhio è un
  `DSIconButton`; con `NSEvent.modifierFlags.contains(.option)` chiama `solo`, altrimenti `toggle`. Il cestino è un
  `DSIconButton` con `tint: DS.remove` che chiama `await model.removeFolder(url)`. Nome in grigio per le righe nascoste.
- [ ] **Step 2: stringhe.** `results.explore.projects` (Projects / Progetti), `results.explore.showHide`
  («Show or hide · ⌥-click: only this one» / «Mostra o nascondi · ⌥+clic: solo questa»); per cestino e stato vuoto si
  usano `results.explore.removeFolder` e `results.explore.noFolders`.
- [ ] **Step 3:** build dell'app → `BUILD SUCCEEDED`; suite dei pacchetti verde.
- [ ] **Step 4:** prova a video nella build con il server rimesso dentro.
- [ ] **Step 5:** commit `Explore: the folders panel with an eye per source`.
