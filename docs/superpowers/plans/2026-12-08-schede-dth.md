# Schede DTH Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** con il server avviato da DT Hub, le schede di modelli e LoRA stanno in `DTH_models.json` e `DTH_loras.json` nella cartella modelli; DT Hub e il server interno usano quelli.

**Architecture:** un lettore/scrittore dei file in `HubKit`, l'importazione al primo avvio in `DTBridge`, il backend che registra le schede locali al posto di `CustomModelFiles`. Nel fork del server il nome del file delle schede diventa una variabile che solo `gRPCServerCLI` cambia.

**Tech Stack:** Swift 6.2, Swift Testing, SwiftPM (`Packages/`), Xcode (`DTHub.xcodeproj`), fork `draw-things-community` + `Server/krea2-edit.patch`.

**Spec:** `docs/superpowers/specs/2026-12-08-schede-dth-design.md`

## Global Constraints

- Nomi esatti: `DTH_models.json`, `DTH_loras.json`, backup `<nome>.bak`.
- Formato: array JSON di schede, chiavi snake_case, `file` univoco; scrittura atomica.
- `custom.json` e `custom_lora.json` non si scrivono mai.
- Solo server avviato da DT Hub. Collegamento a server esterno e DT+: comportamento identico a oggi.
- Agli avvii successivi nessuna lettura degli originali (unica eccezione: eliminazione di un modello, sola lettura di `custom.json`).
- Il tasto Update è fuori da questo piano. **Nessuna release** prima che Update esista.
- Testi nuovi in `App/Localizable.xcstrings`, in inglese e italiano.
- Lavoro sul ramo `schede-dth`, creato da `main`. Test: `cd Packages && swift test`. I test non toccano mai la cartella modelli dell'utente.

## Review Focus

1. Disco modelli non montato o cartella illeggibile all'avvio: non si scrive nulla (Task 2).
2. Un file `DTH_` esistente, anche vuoto o rotto, non viene mai riscritto dall'importazione (Task 2).
3. Schede rimaste in `custom.json` di modelli già eliminati non devono trattenere encoder per sempre (Task 4).
4. Voci senza `file` o duplicate negli originali: ignorate, vince la prima (Task 1).
5. Primo avvio senza rete (liste vuote): il completamento si riprova al lancio successivo (Task 2).

---

### Task 1: Lettura e scrittura dei file DTH

**Files:**
- Create: `Packages/Sources/HubKit/DTHCards.swift`
- Test: `Packages/Tests/HubKitTests/DTHCardsTests.swift`

**Interfaces (Produces):**
```swift
public enum DTHCardKind: CaseIterable, Sendable { case models, loras
  public var fileName: String      // "DTH_models.json" | "DTH_loras.json"
  public var originalName: String  // "custom.json" | "custom_lora.json"
}
public enum DTHCardsError: Error, Equatable { case unreadable(URL) }
public struct DTHCardsFile: Sendable {
  public let url: URL
  public init(folder: URL, kind: DTHCardKind)
  public static func read(_ url: URL) throws -> [String: Data]?  // nil: non esiste; throws: non è un array o non si legge
  public func read() throws -> [String: Data]?
  public func write(_ cards: [String: Data]) throws              // ordine per `file`
}
```

- [ ] **Step 1: test che falliscono.** In una cartella temporanea:
  - `missingFileIsNil`: `#expect(try file.read() == nil)`.
  - `entriesWithoutFileAreSkippedAndTheFirstWins`: input `[{"file":"a.ckpt","name":"1"},{"file":"a.ckpt","name":"2"},{"name":"x"},{"file":""}]` → chiavi `["a.ckpt"]`, `name == "1"`.
  - `brokenFileThrows`: contenuto `{` → `#expect(throws: DTHCardsError.unreadable(file.url))`.
  - `writeKeepsABackupOfThePreviousContent`: scrivi `a`, poi `b`: `DTH_models.json` contiene `b`, `DTH_models.json.bak` contiene `a`.
- [ ] **Step 2:** `swift test --filter DTHCardsTests` → FAIL (tipo inesistente).
- [ ] **Step 3:** implementa; JSON con `.prettyPrinted, .withoutEscapingSlashes`.
- [ ] **Step 4:** stesso comando → PASS.
- [ ] **Step 5:** commit `DTH cards: read and write DTH_models.json and DTH_loras.json`.

### Task 2: Importazione al primo avvio

**Files:**
- Create: `Packages/Sources/DTBridge/DTHImport.swift`
- Test: `Packages/Tests/DTBridgeTests/DTHImportTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces:
```swift
public struct DTHSources: Sendable { public init(folder: URL, appFolder: URL, supportFolder: URL) }
public struct DTHImportReport: Sendable, Equatable {
  public var unreadable: [URL]                          // originali o file DTH_ che esistono ma non si leggono
  public var unsaved: [DTHCardKind: [String: Data]]     // schede non scritte (cartella non scrivibile)
}
public enum DTHImport {
  static let pendingMarker = ".DTH_import_pending"
  public static func createIfMissing(_ sources: DTHSources) -> DTHImportReport
  static func complete(folder: URL, files: [String], server: [DTHCardKind: [String: Data]], lists: [String: Data]) throws
}
```

Regole di `createIfMissing`: per ogni `kind` il cui file DTH manca, unisce (vince la prima) `originalName` della cartella, `originalName` di `appFolder`, la cache `supportFolder/custom-models.json` o `custom-loras.json` (formato `{"version":2,"checked":[…],"models":{file: "<json come stringa>"}}`); tiene solo le schede il cui `file` esiste nella cartella; scrive il file e crea il marker. Se la cartella non esiste o non si elenca, non fa nulla. Le cache non si cancellano.

Regole di `complete`: agisce solo se c'è il marker. Aggiunge, per i `files` senza scheda, prima `server[kind]` poi `lists` (solo per `.models`, solo file senza `_lora_`). Non sostituisce schede esistenti. Toglie il marker solo se `lists` non è vuoto.

- [ ] **Step 1: test che falliscono:**
  - `folderOriginalWinsOverAppAndCache`: stesso `file` nelle tre fonti con nomi diversi → nome della cartella.
  - `legacyCacheKeepsModelsNoOriginalHas`: `kroma.ckpt` solo nella cache → presente in `DTH_models.json`.
  - `onlyFilesOnDiskAreImported`: scheda di `gone.ckpt` assente su disco → non importata.
  - `existingDTHFileIsNeverTouched`: DTH contenente `{` e poi `[]` → byte identici dopo la chiamata, nessun marker; il file rotto compare in `report.unreadable`.
  - `missingFolderWritesNothing`.
  - `unreadableOriginalIsReportedAndOthersStillImported`: `custom.json` = `{`, cache valida → `report.unreadable == [custom.json]`, scheda della cache presente.
  - `originalsAreByteIdenticalAfterImport`.
  - `completePrefersTheServerCardAndKeepsExisting`: `seed.ckpt` in `server` e `lists` → nome del server; una scheda già presente non cambia.
  - `completeWithoutListsKeepsTheMarker`: `lists: [:]` → marker presente; seconda chiamata con liste → marker assente.
- [ ] **Step 2:** `swift test --filter DTHImportTests` → FAIL.
- [ ] **Step 3:** implementa.
- [ ] **Step 4:** → PASS.
- [ ] **Step 5:** commit `DTH cards: first-launch import`.

### Task 3: Il backend usa le schede locali

**Files:**
- Create: `Packages/Sources/DTBridge/LocalCards.swift`
- Modify: `Packages/Sources/DTBridge/DrawThingsBackend.swift` (init, `fetchCatalog`, `registerCustomLoRASpecs`)
- Delete: `Packages/Sources/DTBridge/CustomModelFiles.swift`, `Packages/Tests/DTBridgeTests/CustomModelFilesTests.swift`
- Test: `Packages/Tests/DTBridgeTests/LocalCardsTests.swift`

**Interfaces:**
- Consumes: Task 1, Task 2 (`complete`).
- Produces:
```swift
public struct LocalCards: Sendable {
  public init(folder: URL, unsaved: [DTHCardKind: [String: Data]] = [:])
  func cards(_ kind: DTHCardKind) -> [String: Data]                 // file DTH, altrimenti unsaved, altrimenti vuoto
  static func markedAsEdit(_ spec: Data) -> Data?                   // spostata da CustomModelFiles, invariata
  static func registrations(files: [String], cards: [String: Data], server: [String: Data]) -> [ModelSpec]
  static func loraMetadata(echo: Data, cards: [String: Data]) -> Data  // la scheda locale sostituisce quella dell'echo
}
// DrawThingsBackend.init: `customModels: CustomModelSource?` diventa `localCards: LocalCards?`
```

Comportamento con `localCards != nil`:
- le liste pubbliche non si registrano più per i file installati;
- dopo l'echo: `DTHImport.complete` con `reply.override.models` / `.loras` e le liste (Community da `communityModels`; Official e Uncurated solo se i file di cache esistono già, letti con `LiveModelList.parseOfficial` / `parse`, senza scaricarli);
- `registrations`: scheda DTH, altrimenti quella dell'echo (così vince sullo snapshot incluso in DrawThingsClient); `VideoModelSpecs` solo per i file senza nessuna delle due;
- LoRA di un job: scheda DTH, con `markedAsEdit` per quelli in `editLoRAFiles`.

Con `localCards == nil` (server esterno, DT+) il codice di oggi resta invariato.

- [ ] **Step 1: test che falliscono:**
  - `registrationsPreferTheLocalCard`: stesso file in `cards` e `server` → nome locale; file solo in `server` → scheda del server; file in nessuno → assente.
  - `localLoRACardReplacesTheEcho`: `CatalogBuilder.build` sui metadati uniti → nome e trigger locali.
  - `unsavedCardsAreUsedWhenTheFileIsMissing`.
  - il test `anEditCategoryAddsTheKontextModifierOnlyWhereThereIsNone`, portato qui sulle schede DTH.
  - `customJSONIsIgnored`: cartella con solo `custom.json` → `cards(.models).isEmpty`.
- [ ] **Step 2:** `swift test --filter LocalCardsTests` → FAIL.
- [ ] **Step 3:** implementa e rimuovi `CustomModelFiles`.
- [ ] **Step 4:** `swift test --filter DTBridgeTests` → PASS (i test esistenti sulle liste con DT+ passano senza modifiche).
- [ ] **Step 5:** commit `Backend: local models come from the DTH cards`.

### Task 4: Eliminazione di un modello

**Files:**
- Modify: `Packages/Sources/HubCore/Models/ModelRemoval.swift`
- Test: `Packages/Tests/HubCoreTests/ModelRemovalTests.swift`

**Interfaces:** firme `plan(for:others:in:fileManager:)` e `perform(_:in:fileManager:trash:)` invariate. `Failure.unreadableList` vale per `DTH_models.json` e per `custom.json`.

- [ ] **Step 1:** i test esistenti scrivono `DTH_models.json` invece di `custom.json`. Aggiungi:
  - `anEncoderUsedByAModelOnlyInCustomJSONStays`: `custom.json` = `[{"file":"c.ckpt","autoencoder":"vae_a.ckpt"}]`, `c.ckpt` su disco → `plan.kept` contiene `vae_a.ckpt`.
  - `aStaleCustomEntryDoesNotKeepFiles`: stessa voce, `c.ckpt` assente → `vae_a.ckpt` in `plan.trash`.
  - `customJSONIsNeverWritten`: dopo `perform`, byte identici e nessun `custom.json.bak-dthub`.
  - `anUnreadableCustomJSONStopsEverything`.
- [ ] **Step 2:** `swift test --filter ModelRemovalTests` → FAIL.
- [ ] **Step 3:** implementa: elenco e riscrittura su `DTHCardsFile(kind: .models)`; da `custom.json` si aggiungono a `used` i file delle sole voci, diverse dal modello eliminato, il cui `file` esiste.
- [ ] **Step 4:** → PASS.
- [ ] **Step 5:** commit `Model removal: only DTH_models.json is changed`.

### Task 5: Collegamento nell'app

**Files:**
- Modify: `App/Connection/DrawThingsConnection.swift`
- Modify: `Packages/Sources/HubCore/Files/FolderAccess.swift`, `Packages/Tests/HubCoreTests/ModelsFolderAccessTests.swift`
- Modify: `App/Localizable.xcstrings`

**Interfaces:** consumes `DTHImport.createIfMissing`, `LocalCards`.

- [ ] **Step 1:** in `ModelsFolderAccessTests` i nomi controllati diventano `DTH_models.json` e `DTH_loras.json`; un `custom.json` illeggibile non dà `.denied`. `swift test --filter ModelsFolderAccessTests` → FAIL.
- [ ] **Step 2:** cambia `accessIncludingModelFiles` → PASS.
- [ ] **Step 3:** in `DrawThingsConnection` un solo `private func startManagedServer(_ settings: ManagedServerSettings) async` che chiama `createIfMissing` fuori dal main actor (`appFolder`: `CLILocator.drawThingsAppModelsFolder()`, `supportFolder`: `Application Support/DT Hub`), conserva il report e poi `managedServer.start`. Sostituisce le quattro chiamate dirette (`init`, `apply`, `ensureServerForRun`, `restartManagedServer`). `makeBackend` passa `LocalCards(folder: localModelsFolder, unsaved: report.unsaved)`, `nil` se `localModelsFolder` è nil.
- [ ] **Step 4:** avviso una volta sola se `unreadable` o `unsaved` non sono vuoti. Chiavi `alert.cards.title`, `alert.cards.text` (nomina i file coinvolti). Aggiorna `alert.modelsFolderDenied.text` (nomi `DTH_`) e `models.delete.unreadable` ("DTH_models.json o custom.json non è leggibile: non è stato modificato nulla.").
- [ ] **Step 5:** `swift test` → tutto PASS; `xcodebuild -project DTHub.xcodeproj -scheme DTHub -configuration Debug build` → `BUILD SUCCEEDED`.
- [ ] **Step 6:** commit `App: prepare the DTH cards before the managed server starts`.

### Task 6: Server interno

**Files:**
- Create (fuori da git): `Developer-krea2/fork-dth`
- Modify nel fork: `Libraries/ModelZoo/Sources/ModelZoo.swift`, `Libraries/ModelZoo/Sources/LoRAZoo.swift`, il sorgente di `Apps/gRPCServerCLI`
- Modify: `Server/krea2-edit.patch`, `Server/README.md`, `README.md`
- Test: `Packages/Tests/DTBridgeTests/DTHServerTests.swift`

**Interfaces (Produces):** `ModelZoo.customSpecificationsFileName` (default `"custom.json"`), `LoRAZoo.customSpecificationsFileName` (default `"custom_lora.json"`).

- [ ] **Step 1:** albero pulito, uguale a quello pubblicato:
```bash
git -C Developer-krea2/fork-f4d03b02 worktree add ../fork-dth f4d03b02
git -C Developer-krea2/fork-dth apply "$PWD/Server/krea2-edit.patch"
```
- [ ] **Step 2: test dal vivo**, attivo solo con `DTHUB_SERVER_BIN`: avvia il binario su una cartella temporanea (`<cartella> --address 127.0.0.1 --port 7899 --model-browser`), fa l'echo con `DrawThingsService` e TLS.
  - `serverReadsOnlyTheDTHFiles`: `DTH_models.json` con `{"name":"A","file":"only_dth.ckpt","prefix":"","version":"v1","default_scale":8,"text_encoder":"te.ckpt","autoencoder":"vae.ckpt"}`, `custom.json` con la stessa scheda per `only_custom.ckpt`, file `.ckpt` fittizi di 1 byte. `override.models` contiene `only_dth.ckpt` e non `only_custom.ckpt`. Idem per i LoRA con `{"name":"L","file":"only_dth_lora_f16.ckpt","prefix":"","version":"v1"}`.
  - `withoutDTHFilesOnlyTheBuiltInModelsAreKnown`: solo `custom.json` → `only_custom.ckpt` assente.
  - `everyCardOfASampleIsAccepted`, attivo con `DTHUB_DTH_SAMPLE=<file>`: copia il campione, crea un file fittizio per ogni `.ckpt` nominato, ogni `file` del campione compare in `override.models`.
- [ ] **Step 3:** con il binario di `fork-f4d03b02`, `DTHUB_SERVER_BIN=… swift test --filter DTHServerTests` → `serverReadsOnlyTheDTHFiles` FAIL.
- [ ] **Step 4:** le due letture iniziali (`filePathForCustomSpecifications("custom.json")` e `("custom_lora.json")` nei `builtinModelsAndAvailableSpecifications`) usano le variabili nuove; `gRPCServerCLI` le imposta ai nomi `DTH_` subito dopo `ModelZoo.externalUrls`, prima di ogni accesso alle specifiche. `ModelConverter` e `QuantI8x` restano sui nomi originali.
- [ ] **Step 5:** `swift build -c release --product gRPCServerCLI` in `fork-dth`; ripeti i test con il binario nuovo → PASS.
- [ ] **Step 6:** rigenera `Server/krea2-edit.patch` come diff completo rispetto a `f4d03b02` (file nuovi compresi), e verifica che si applichi a un indice pulito con `git apply --cached --check`. Aggiorna `Server/README.md` (il server legge solo `DTH_models.json` / `DTH_loras.json`; senza DT Hub i modelli importati non compaiono) e le frasi di `README.md` che parlano di `custom.json`.
- [ ] **Step 7:** commit `Server: read only the DTH cards`.

### Task 7: Prova completa su una copia

**Files:** nessuna modifica.

- [ ] **Step 1:** crea una cartella di prova su `/Volumes/LLM-VLM` con link simbolici ai `.ckpt` e `.ckpt-tensordata` e **copie** di `custom.json`, `custom_lora.json` e del tokenizer di Ming. Salva a parte le copie di `Application Support/DT Hub/custom-models.json` e `custom-loras.json`.
- [ ] **Step 2:** avvia la build di sviluppo con quella cartella e il binario di `fork-dth` scelto nelle Preferenze (cambia le impostazioni dell'app: chiedi prima all'utente e ripristinale alla fine).
- [ ] **Step 3:** verifica: `DTH_models.json` ha una scheda per ognuno dei modelli elencati, Kreamania e Kroma compresi; le copie degli originali sono identiche byte per byte.
- [ ] **Step 4:** genera con Qwen Image 2.1, con Kreamania e con un LoRA importato.
- [ ] **Step 5:** esegui `everyCardOfASampleIsAccepted` con il `DTH_models.json` prodotto → PASS.
