# Scheda Modelli: piano di implementazione (parte DT Hub)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** una scheda che mostra i file di ogni modello installato e permette di scegliere text encoder e VAE
alternativi, applicati dal Run successivo senza toccare `custom.json` né riavviare il server.

**Architecture:** il catalogo porta i dettagli di ogni modello e l'elenco dei file del server; le scelte stanno in
`ModelSwapStore` (`model-files.json`); il job porta lo scambio risolto e il backend registra la scheda del modello
effettiva prima di ogni richiesta; la scheda è una tab fissa a destra.

**Tech Stack:** Swift 6.2, SwiftUI, macOS 26, Swift Testing, DrawThings-Swift.

**Spec:** [docs/superpowers/specs/2026-12-01-scheda-modelli-design.md](../specs/2026-12-01-scheda-modelli-design.md)

Model Converter (scheda VAE) avrà un piano suo, dopo questo.

## Global Constraints

- `custom.json` non viene mai scritto.
- Scelta manuale dei file: nessuna regola di compatibilità.
- Solo il modello principale del job: refiner, encoder secondari, LoRA e upscaler restano originali.
- La scheda del modello va registrata a **ogni** job (anche tornando all'originale): il client le tiene in memoria.
- Archivio: `~/Library/Application Support/DT Hub/model-files.json`.
- Icona `document.badge.gearshape.fill`, sempre all'estrema destra della barra.
- Testi in `App/Localizable.xcstrings` (en e it), modifiche minime al file.
- Test: `swift test --no-parallel` in `Packages`; le build di verifica in `build/verify`.
- **Mai riavviare l'app o lanciare generazioni se ci sono Run in corso o la coda lavora.**

## Review Focus

1. Ritorno all'originale nella stessa sessione dell'app: la richiesta porta di nuovo i file originali (test, Task 2) e
   la scheda continua a mostrarli come originali dopo un aggiornamento del catalogo (test, Task 2).
2. File scelto cancellato o rinominato, o server cambiato: si usa l'originale, la scelta resta, l'utente è avvisato
   (test, Task 2; avviso, Task 5).
3. `model-files.json` rovinato o di un modello non più installato: l'app parte, le altre scelte restano (test, Task 2).
4. Voce in coda aggiunta prima di cambiare la scelta, e voci salvate prima di questa versione (test, Task 5).
5. Modelli senza `text_encoder`/`autoencoder` dichiarati, senza note, server remoto senza cartella locale: la card si
   mostra senza righe vuote né dimensioni inventate (test, Task 4).

---

### Task 1: dettagli dei modelli e file del server

**Files:**
- Modify: `Packages/Sources/HubKit/Catalog/ModelCatalog.swift`, `Packages/Sources/DTBridge/CatalogBuilder.swift`
- Create: `Packages/Sources/HubCore/Models/ModelFileSizes.swift`
- Test: `Packages/Tests/DTBridgeTests/ModelDetailsTests.swift`, `Packages/Tests/HubCoreTests/ModelFileSizesTests.swift`

**Interfaces:**
- Produces:
  - `HubKit.ModelDetails: Equatable, Sendable { textEncoder: String?; autoencoder: String?; extraEncoders: [String];
    nativeSize: Int?; modifier: String?; pageURL: URL?; author: String?; note: String? }`, `static let unknown`
  - `CatalogModel.details: ModelDetails` (parametro con valore predefinito; conservato da `with(source:isRemote:)` e
    da ogni ricostruzione in `CatalogBuilder`)
  - `ModelCatalog.files: [String]` (elenco del server); `ModelCatalog.addableFiles: [String]` (i `.ckpt` che non sono
    modelli base, LoRA, upscaler o restauratori; ordinati)
  - `ModelFileSizes.bytes(of file: String, in folder: URL?) -> Int?` (file più `-tensordata`)

- [ ] **Step 1: test.** Da un JSON di spec: `text_encoder`, `autoencoder`, `clip_encoder`/`t5_encoder`/
  `additional_clip_encoders` (negli extra, senza doppioni né il file del modello), `default_scale: 16` → 1024,
  `modifier: "none"` → nil, `hugging_face_link: "krea/Krea-2-Turbo"` → `https://huggingface.co/krea/Krea-2-Turbo` (un
  indirizzo completo resta com'è; uno non `https` → nil), `copyright`, `note`; campi assenti o vuoti → nil.
  `addableFiles` esclude modelli, `_lora_`, upscaler. Dimensioni: file solo, file più tensordata, mancante → nil,
  cartella nil → nil.
- [ ] **Step 2:** test rossi. **Step 3:** implementare. **Step 4:** suite verde.
- [ ] **Step 5:** commit `Catalog: the files and details of each model`.

### Task 2: scelte, job e richiesta

**Files:**
- Create: `Packages/Sources/HubKit/Generation/ModelSwap.swift`, `Packages/Sources/HubCore/Models/ModelSwapStore.swift`,
  `Packages/Sources/DTBridge/ModelSwapSpec.swift`
- Modify: `HubKit/Generation/GenerationJob.swift`, `HubCore/Generation/JobComposer.swift`,
  `DTBridge/DrawThingsBackend.swift`, `App/Generation/GenerationController.swift`, `App/DTHubApp.swift`
- Test: `HubCoreTests/ModelSwapStoreTests.swift`, `DTBridgeTests/ModelSwapSpecTests.swift`,
  `HubCoreTests` (JobComposer)

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `HubKit.ModelSwap: Codable, Equatable, Sendable { textEncoder: String?; autoencoder: String? }`, `isEmpty`
  - `enum ModelPart: String, Codable, CaseIterable { case textEncoder, vae }`
  - `@MainActor @Observable ModelSwapStore(fileURL:)`: `added(_ model: String, _ part:) -> [String]`,
    `selected(_:_:) -> String?`, `add(_ file:, to model:, _ part:, original: String?)` (aggiunge e sceglie; il file
    originale non si aggiunge), `select(_ file: String?, for:_:)`, `remove(_ file:, from:_:)`, `revert(_:_:)`,
    `resolve(model: CatalogModel, files: Set<String>) -> (swap: ModelSwap?, missing: [ModelPart: String])`
  - `GenerationJob.modelSwap: ModelSwap?` (salvato nell'immagine; lettura tollerante);
    `JobComposer.batches(..., modelSwap: ModelSwap? = nil)`
  - `ModelSwapSpec.applying(_ swap: ModelSwap?, to spec: Data) -> Data?` (cambia solo `text_encoder` e `autoencoder`)

- [ ] **Step 1: test.** Store: aggiungere sceglie; scegliere nil torna all'originale lasciando l'elenco; togliere il
  file scelto torna all'originale; persistenza; file JSON rovinato → vuoto, una voce rovinata non toglie le altre;
  `resolve` con file mancante → quella parte nil, in `missing`, scelta conservata; modello senza scelte → `(nil, [:])`.
  Spec: sostituzione, altri campi intatti, swap nil → originale, JSON non valido → nil. Composer: il job porta lo swap;
  `ModelSwap` vuoto → nil.
  Backend (funzione pura da estrarre, `effectiveSpec(original:registeredBefore:swap:)`): dopo uno swap, un job senza
  swap registra di nuovo l'originale.
- [ ] **Step 2:** rossi. **Step 3:** implementare. Il backend conserva le schede originali (`originals[file]`, preso
  **prima** di registrare una sostituzione; svuotato quando il client è ricreato), `fetchCatalog` le usa al posto di
  quelle registrate, `generate` registra dopo `registerRemoteSpec`/`registerCustomLoRASpecs` la scheda effettiva di
  `job.model`. `GenerationController` risolve lo swap nei due punti che chiamano `JobComposer.batches`.
- [ ] **Step 4:** suite verde, build in `build/verify`.
- [ ] **Step 5:** commit `Models: another text encoder or VAE, sent with each request`.

### Task 3: prova vera

**Files:** nessuno (appunti nel ledger del piano).

- [ ] **Step 1:** controllare `get_app_state` e la coda; **chiedere all'utente** di poter riaprire la build di prova e
  fare tre generazioni.
- [ ] **Step 2:** su un modello che usa `qwen_3_vl_4b_instruct_q8p` (es. Z-Image o Juggernaut Z), 512×512, stesso seed:
  originale; con `model-files.json` che sceglie `…_i8x`; di nuovo originale, senza riavviare tra la seconda e la terza.
- [ ] **Step 3:** atteso: prima e terza identiche, la seconda diversa; il log del server nomina il file i8x solo nella
  seconda. Altrimenti fermarsi e usare superpowers:systematic-debugging prima di costruire l'interfaccia. Ripristinare
  il progetto e le impostazioni dell'utente.

### Task 4: la scheda

**Files:**
- Create: `Packages/Sources/HubCore/Models/ModelsList.swift`, `App/Models/ModelsTabView.swift`,
  `App/Models/ModelCardView.swift`, `App/Models/ModelFilePicker.swift`
- Modify: `HubCore/Workspace/WorkspaceState.swift`, `App/MainWindow/WorkspaceTabBar.swift`,
  `App/MainWindow/TabWindow.swift`, `App/DTHubApp.swift`, `App/Localizable.xcstrings`
- Test: `HubCoreTests/ModelsListTests.swift`, `HubCoreTests` (WorkspaceState)

**Interfaces:**
- Consumes: Task 1, 2.
- Produces:
  - `WorkspaceTab.modelsID = "models"`, `WorkspaceState.modelsTab`: in `tabs` sempre per ultima; staccabile e
    selezionabile come le altre
  - `ModelsList` (puro): `groups(_ models:, currentFile: String?, query: String) -> [Group { family: String?;
    isCurrent: Bool; models: [CatalogModel] }]` (solo installati; la famiglia del modello scelto per prima, poi per
    nome, sconosciuta in fondo; la ricerca guarda nome, famiglia e nomi dei file), e lo stato aperto/chiuso: un solo
    modello aperto, sezioni aperte (quella corrente all'inizio, tutte durante la ricerca), ultimo aperto ricordato

- [ ] **Step 1: test.** Raggruppamento, ordine, ricerca per nome di encoder, esclusione dei modelli remoti, un solo
  aperto, modello senza dettagli, la tab Modelli resta ultima con tab di plug-in aggiunte o tolte e dopo
  `setPluginTabs`.
- [ ] **Step 2:** rossi. **Step 3:** logica, poi le viste come da spec: elenco come `LAListCard`/`LARow`; card chiusa
  (nome, tipo di modifica, risoluzione, evidenziata se `resolve` dà uno scambio o un mancante); card aperta con righe
  Modello / Text encoder / VAE (dimensione o «—»), menù Originale · aggiunti (con cestino arancione) · «Aggiungi
  file…» (popover con ricerca su `addableFiles`), tasto `arrow.uturn.backward` sulla riga cambiata, avviso per il file
  mancante, encoder secondari, risoluzione, tipo di modifica, pagina, autore, «Note» richiudibile in Markdown.
  Nella barra la tab sta **dopo** lo `Spacer`, con il punto teal quando il modello scelto ha uno scambio.
- [ ] **Step 4:** suite verde, `LocalizationCatalogTests` compresi; build.
- [ ] **Step 5:** commit `Models: the tab`.

### Task 5: coda, avvisi, risultati, agenti, documenti

**Files:**
- Modify: `HubCore/Queue/*` (voce di coda), `App/Generation/GenerationController+Queue.swift`,
  `App/Generation/GenerationController.swift`, `App/MainWindow/MainWindowView.swift`,
  `App/Generation/GenerationErrorText.swift`, `HubCore/Output/ResultInfo.swift`,
  `App/Results/ResultInfoSidebar.swift`, `HubMCP/AgentHost.swift`, `App/Agent/AppAgentHost.swift`,
  `App/Localizable.xcstrings`, `README.md`, spec MCP, piano di revisione

**Interfaces:**
- Consumes: Task 2.
- Produces: `QueueEntry.modelSwap: ModelSwap?` (nil: voce di prima, vale la scelta corrente; vuoto: originali),
  applicato ai passi che usano il modello della voce; `ResultInfo.Field.textEncoder` e `.vae`; `AgentState.modelFiles:
  [String: String]?` (`textEncoder`, `vae`, solo se scambiati).

- [ ] **Step 1: test.** Voce di coda: salva e rilegge lo swap, una voce vecchia dà nil; `ResultInfo` mostra le due
  righe solo con uno swap; `get_app_state` riporta `modelFiles` solo quando serve.
- [ ] **Step 2:** rossi. **Step 3:** implementare; avviso al Run quando `missing` non è vuoto (banner in basso, come
  quello dei plug-in); il messaggio di errore di una generazione con swap aggiunge «File alternativi in uso: …».
- [ ] **Step 4:** suite verde, build.
- [ ] **Step 5:** documenti, intervento E segnato (parte DT Hub); commit `Models: queue, notices, results and agents`.
- [ ] **Step 6: prova a video** nella build con il server dentro, solo se non ci sono Run: aprire la scheda,
  scambiare, ripristinare, aggiungere e togliere un file.
