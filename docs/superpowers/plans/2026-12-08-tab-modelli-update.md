# Scheda Modelli: card LoRA, alternative condivise, Update — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Nella scheda Modelli: card LoRA con eliminazione, alternative di VAE/encoder condivise, Update per modelli e LoRA.

**Architecture:** La logica sta nei pacchetti (Update in `DTBridge`, elenco ed eliminazione LoRA e alternative in `HubCore`); l'app aggiunge solo viste e un metodo in `DrawThingsConnection`. Chi scrive i file `DTH_` passa da un lock comune.

**Tech Stack:** Swift 6.2, SwiftPM (`Packages/`), SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-08-tab-modelli-update-design.md`

## Global Constraints

- `custom.json` e `custom_lora.json` non vengono mai scritti.
- Update aggiunge soltanto: non toglie e non cambia una voce esistente.
- Cartella dell'app Draw Things letta solo con Update, o se manca un file `DTH_` (e solo per quello).
- Card LoRA e Update solo con `connection.localModelsFolder != nil`.
- File tolti sempre nel Cestino, con il loro `-tensordata`; mai un file che un modello usa.
- Backup `.bak` prima di ogni scrittura (già in `DTHCardsFile.write`).
- Testi in italiano e inglese in `App/Localizable.xcstrings`.
- Niente push, niente versione, `/Applications/DT Hub.app` non si tocca.
- Test: `swift test --package-path Packages` (con `DTHUB_SERVER_BIN=$PWD/Developer-krea2/fork-dth/.build/release/gRPCServerCLI` per i test col server).

## Review Focus

- Update premuto due volte di seguito, o mentre il catalogo si aggiorna: nessuna voce persa o doppia (Task 1, Task 2).
- Cartella dell'app inesistente o negata da macOS: Update usa le altre fonti e nomina il file illeggibile, non fallisce (Task 2).
- Senza rete e senza copie salvate delle liste: Update modelli aggiunge ciò che ha e non si blocca (Task 3).
- `model-files.json` della versione attuale: alternative e selezioni intatte dopo la conversione, anche per modelli non installati in quel momento (Task 5).
- LoRA il cui file è nominato dalla scheda di un modello: il file resta (Task 4).

---

### Task 1: Lock sulle scritture e niente ritentativo degli originali

**Files:**
- Modify: `Packages/Sources/HubKit/DTHCards.swift`, `Packages/Sources/DTBridge/DTHImport.swift`, `Packages/Sources/HubCore/Models/ModelRemoval.swift`, `App/Localizable.xcstrings` (`alert.cards.text`)
- Test: `Packages/Tests/HubKitTests/DTHCardsTests.swift`, `Packages/Tests/DTBridgeTests/DTHImportTests.swift`

**Interfaces:**
- Produces: `DTHCardsFile.exclusively<T>(_ body: () throws -> T) rethrows -> T` (static, `NSRecursiveLock`). Ogni lettura-modifica-scrittura (`createIfMissing`, `complete`, `refresh`, `ModelRemoval.perform`, e i task 2 e 4) sta lì dentro.

- [ ] **Step 1: Test che falliscono**
  - `DTHCardsTests.concurrentChangesKeepEveryCard`: 50 task in parallelo, ognuno dentro `exclusively` legge, aggiunge `{"file":"<i>.ckpt"}` e scrive → `read()!.count == 50`.
  - `DTHImportTests`: sostituire `anOriginalUnreadableAtTheFirstLaunchIsImportedLater` con `anOriginalUnreadableAtTheFirstLaunchIsNotReadAgain`: primo `createIfMissing` con `custom.json` corrotto (report.unreadable lo contiene); riparato il file, secondo giro → `DTH_models.json` identico byte per byte e `report.unreadable.isEmpty`.
  - `laterLaunchesDoNotOpenTheAppFolder`: file `DTH_` presenti, nella cartella app un `custom.json` corrotto → `report.unreadable.isEmpty`.
- [ ] **Step 2: Run** `swift test --package-path Packages --filter "DTHCardsTests|DTHImportTests"` — Expected: FAIL (`exclusively` non esiste; il secondo giro importa).
- [ ] **Step 3: Implementare.** Togliere `Pending.originals` e il ramo che reimporta (un marker vecchio con quella chiave si decodifica lo stesso). Aggiungere il lock. L'avviso `alert.cards.text` aggiunge: le voci mancanti si recuperano con Update nella scheda Modelli.
- [ ] **Step 4: Run** lo stesso comando — Expected: PASS.
- [ ] **Step 5: Commit** `DTH cards: one writer at a time, originals read only once`

### Task 2: Logica di Update

**Files:**
- Create: `Packages/Sources/DTBridge/DTHUpdate.swift`, `Packages/Tests/DTBridgeTests/DTHUpdateTests.swift`
- Modify: `DTHImport.swift` (`completed` e `serverCopy` da `private` a interni)

**Interfaces:**
- Consumes: `DTHSources`, `DTHCardsFile.exclusively`.
- Produces:
  ```swift
  public enum DTHUpdate {
    public struct Outcome: Sendable, Equatable { public var added: Int; public var unreadable: [URL] }
    static func run(_ kind: DTHCardKind, sources: DTHSources, server: [String: Data], lists: [String: Data]) throws -> Outcome
  }
  ```
  `server` e `lists` sono vuoti per `.loras`. Lancia `DTHCardsError.unreadable` se il file `DTH_` non si legge.

- [ ] **Step 1: Test che falliscono**
  - `addsFromTheFirstSourceThatDescribesTheFile`: quattro `.ckpt`, descritti rispettivamente da cartella+app (vince il nome della cartella), solo app, solo server (ha `dth_source == "server"`), solo liste → `added == 4`.
  - `neverChangesOrRemovesAnExistingCard`: voce esistente con nome diverso da `custom.json`, e una voce il cui file non c'è più → entrambe identiche, `added == 0`, nessun `.bak` creato.
  - `ignoresFilesThatAreNotInTheFolder`.
  - `loraUpdateUsesOnlyTheTwoOriginals`: server e liste passati non vuoti non contano.
  - `lorasStayOutOfTheModels`: `x_lora_f16.ckpt` descritto dalle liste → non entra in `DTH_models.json`.
  - `anUnreadableOriginalIsNamedAndTheOthersStillCount`; `aMissingAppFolderIsFine`.
  - `anUnreadableDTHFileIsLeftAlone`: lancia, byte invariati.
  - `originalsAreByteIdentical`.
  - `twiceInARowAddsOnce`.
- [ ] **Step 2: Run** `--filter DTHUpdateTests` — Expected: FAIL (tipo assente).
- [ ] **Step 3: Implementare.** File presenti = contenuto della cartella con suffisso `.ckpt`. Ordine: originale cartella, originale app, `server` (con `serverCopy`), `lists` (con `completed`). Scrive solo se `added > 0`; un file `DTH_` mancante si crea.
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** `DTH cards: update adds the new models and LoRAs`

### Task 3: Fonti vive di Update (server e liste fresche)

**Files:**
- Modify: `Packages/Sources/HubKit/Generation/CachedDownload.swift`, `Packages/Sources/DTBridge/LiveModelList.swift`, `DrawThingsBackend.swift`
- Test: `CachedDownload` e `LiveModelList` nei rispettivi file di test esistenti; `DTHServerTests`

**Interfaces:**
- Produces: `CachedDownload.refreshed() async -> Data?` (riprova il download anche se già fatto o appena fallito); `LiveModelList.refreshedSpecs() async -> [String: Data]`; `DrawThingsBackend.updateCards(_ kind: DTHCardKind, sources: DTHSources) async throws -> DTHUpdate.Outcome`.

- [ ] **Step 1: Test che falliscono**
  - `refreshedDownloadsAgain`: download contato, `data()` poi `refreshed()` → 2 chiamate, valore nuovo.
  - `refreshedKeepsTheSavedCopyWhenTheDownloadFails`.
  - `DTHServerTests.updateAddsTheServersCardBeforeTheLists`: cartella con `DTH_models.json` vuoto e il file di un modello integrato (`z_image_turbo_1.0_q8p.ckpt` più encoder e VAE), liste finte con nome diverso → la voce aggiunta ha `dth_source == "server"`.
- [ ] **Step 2: Run** — Expected: FAIL (metodi assenti).
- [ ] **Step 3: Implementare.** `updateCards` per `.models` fa l'echo (errore → `BackendError.unreachable`) e unisce le liste Community > Official > Uncurated; per `.loras` non usa né server né rete.
- [ ] **Step 4: Run** con `DTHUB_SERVER_BIN` — Expected: PASS.
- [ ] **Step 5: Commit** `Backend: update the cards from the server and fresh lists`

### Task 4: Elenco ed eliminazione dei LoRA

**Files:**
- Create: `Packages/Sources/HubCore/Models/LoRAList.swift`, `LoRARemoval.swift`, `Packages/Tests/HubCoreTests/LoRAListTests.swift`, `LoRARemovalTests.swift`
- Modify: `ModelRemoval.swift` (`files(in:)` e `read` interni, riusati)

**Interfaces:**
- Produces:
  ```swift
  public enum LoRAList {
    public struct Item: Equatable, Sendable, Identifiable { public let file, name: String }
    public struct Group: Equatable, Sendable { public let family: String?; public let loras: [Item] }
    public static func groups(_ cards: [String: Data], query: String) -> [Group]
  }
  @MainActor @Observable public final class LoRAListState {
    public private(set) var cards: [String: Data]; public var query: String
    public func reload(folder: URL)
    public func isOpen(_ group: LoRAList.Group) -> Bool   // chiusi finché l'utente non apre; aperti durante una ricerca
    public func toggle(_ group: LoRAList.Group)
  }
  public enum LoRARemoval {
    public struct Plan: Equatable, Sendable { public let file: String; public let trashesFile: Bool; public let isUsedByModel: Bool }
    public static func plan(for file: String, in folder: URL) throws -> Plan
    public static func perform(_ plan: Plan, in folder: URL, trash: (URL) throws -> Void = ...) throws
  }
  ```

- [ ] **Step 1: Test che falliscono**
  - Gruppi per `version` in ordine di nome, senza `version` per ultimi; LoRA per nome; ricerca su nome, file e famiglia.
  - Eliminazione: `.ckpt` e `-tensordata` passati a `trash`, voce tolta, `custom_lora.json` invariato.
  - File nominato da una scheda in `DTH_models.json` → `isUsedByModel`, `trash` non chiamata, voce tolta.
  - File assente → `trashesFile == false`, voce tolta.
  - `trash` che lancia → voce ancora presente.
  - `DTH_loras.json` o `DTH_models.json` illeggibile → `ModelRemoval.Failure.unreadableList`, nulla toccato.
  - Nome con `/` → mai passato a `trash`.
- [ ] **Step 2: Run** `--filter "LoRAListTests|LoRARemovalTests"` — Expected: FAIL.
- [ ] **Step 3: Implementare.** "Usato da un modello" segue la stessa regola di `ModelRemoval.plan`: schede `DTH_`, più `custom.json` della cartella per i modelli presenti.
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** `LoRAs: list them by family and remove one`

### Task 5: Alternative condivise

**Files:**
- Modify: `Packages/Sources/HubCore/Models/ModelSwapStore.swift`, `App/Models/ModelFileMenu.swift`, `App/Models/ModelCardView.swift`, `App/Models/ModelsTabView.swift`
- Test: `Packages/Tests/HubCoreTests/ModelSwapStoreTests.swift`

**Interfaces:**
- Produces (`original: String?` entra nelle firme):
  `added(_ model:, _ part:, original:) -> [String]`, `add(_:to:_:original:)`, `select(_:for:_:original:)`, `remove(_:from:_:original:)`, `revert(_:_:)`, `share(_ models: [CatalogModel])`.
- Formato di `model-files.json`: le voci per modello restano (`selected`, `added`, più `original`); chiave nuova `"shared": {parte: {originale: [file]}}`.

- [ ] **Step 1: Test che falliscono**
  - Aggiunta su `a` con originale `vae.ckpt` → `b` con lo stesso originale la elenca e non l'ha selezionata; `c` con altro originale no; encoder e VAE separati.
  - `remove` da `b` → sparisce anche in `a`, che torna all'originale.
  - `original == nil` → elenco solo di quel modello.
  - File di oggi (per modello, senza `shared`): prima di `share` ogni modello vede le sue e conserva la selezione; dopo `share` sono condivise e le selezioni intatte, anche dopo un riavvio.
  - Un modello non presente in `share` conserva voce e selezione.
  - I test esistenti, adeguati alle firme, restano verdi.
- [ ] **Step 2: Run** `--filter ModelSwap` — Expected: FAIL.
- [ ] **Step 3: Implementare.** `added` = elenco condiviso più le voci proprie non ancora convertite. L'app chiama `share(catalog.models)` quando la scheda appare e quando il catalogo cambia. `filesOfOtherModels` in `ModelCardView` usa la nuova `added` (così i file tra le alternative di altri restano).
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** `Models: share the other VAE and encoder files`

### Task 6: Interfaccia

**Files:**
- Create: `App/Models/LoRACardView.swift`
- Modify: `App/Models/ModelsTabView.swift`, `App/Connection/DrawThingsConnection.swift`, `App/Generation/GenerationController.swift` (`let lorasList = LoRAListState()`), `App/Localizable.xcstrings`, `README.md`

**Interfaces:**
- Consumes: `LoRAListState`, `LoRAList.groups`, `LoRARemoval`, `updateCards`.
- Produces: `DrawThingsConnection.updateCards(_ kind: DTHCardKind) async throws -> DTHUpdate.Outcome` (stesse `DTHSources` di `startManagedServer`, estratte in un metodo; poi `await monitor.refresh()`).

- [ ] **Step 1:** Con `localModelsFolder`, due pannelli affiancati di uguale larghezza (Modelli, LoRA), ognuno con intestazione, tasto Update, ricerca; senza, il pannello di oggi.
- [ ] **Step 2:** Righe LoRA: nome e cestino, conferma (che dice se il file resta perché usato), cestino disabilitato con `connection.isImageWorkActive()`; dopo, `reload` e `monitor.refresh()`.
- [ ] **Step 3:** Update: disabilitato mentre lavora; quello dei modelli anche se non connesso. Alla fine un avviso con il numero di voci aggiunte (o "niente di nuovo") e i file illeggibili. Il file aggiunto compare senza riavvio.
- [ ] **Step 4: Run** `xcodebuild -project DTHub.xcodeproj -scheme DTHub -configuration Debug build` e la suite completa — Expected: BUILD SUCCEEDED, tutti verdi.
- [ ] **Step 5: Commit** `Models tab: LoRA card and Update buttons`

### Task 7: Prova dal vivo

- [ ] **Step 1:** Su una copia della cartella modelli (collegamenti ai `.ckpt`, copie dei `.json`), col server nuovo: primo import; tolta la voce di `minimax_h3_ref2va_i4x.ckpt`, Update la riporta; tolto un LoRA da `DTH_loras.json`, Update lo riporta; secondo Update: 0 aggiunte.
- [ ] **Step 2:** `shasum` degli originali (cartella e app) uguali prima e dopo.
- [ ] **Step 3:** Se si può aprire la build di Debug senza toccare impostazioni e cartella vere dell'utente, guardare le due card; altrimenti dirlo.
