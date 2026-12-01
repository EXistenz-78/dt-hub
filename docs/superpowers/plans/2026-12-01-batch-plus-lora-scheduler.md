# Batch Plus: LoRA e scheduler per passaggio, piano di implementazione

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** in Batch Plus, modalità Parametri, ogni passaggio può avere i suoi LoRA e il suo scheduler.

**Architecture:** l'app accetta `scheduler` come campo di pipeline e contributi e lo dichiara nel contesto dei plug-in.
Batch Plus salva le scelte nella sua sessione, il builder le mette nei passaggi, la vista e gli strumenti MCP le
modificano.

**Tech Stack:** Swift 6.2, SwiftUI, macOS 26, Swift Testing, PluginKit.

**Spec:** [docs/superpowers/specs/2026-12-01-batch-plus-lora-scheduler-design.md](../specs/2026-12-01-batch-plus-lora-scheduler-design.md)

## Global Constraints

- Solo modalità Parametri; Prompt invariata.
- LoRA scelti **aggiunti** a quelli della scheda; stesso file: vale il peso scelto, anche contro un incremento.
- Scheduler: al massimo uno per passaggio; i passaggi oltre l'elenco usano quello della scheda; 0 = «Proprio».
- `pass_loras`: `[{"pass":2,"file":"…","weight":0.8}]`, sostituisce tutte le scelte; `[]` le toglie.
- Testi in italiano e inglese. La versione del plug-in (1.2) non si alza.
- Test: `swift test --no-parallel` in `Packages`, `PluginKit`, `Plugins/BatchPlus`.
- **Mai riavviare l'app se ci sono Run in corso o la coda sta lavorando.**

## Review Focus

1. Stato salvato prima di questa versione, o con voci rovinate: si carica senza perdere il resto (test, Task 2).
2. Cambio di modello: i LoRA di un'altra famiglia restano salvati e segnati, non vengono inviati; tornando al modello
   di prima ritornano validi (test, Task 2).
3. App vecchia (niente `schedulerField` o `loraCatalog`): niente menù, nessuna scelta inviata, il resto funziona (test, Task 2).
4. Meno passaggi delle scelte salvate: le eccedenti non vanno nella pipeline e non fanno «contare» la serie come
   inviabile (test, Task 2).
5. Una chiamata MCP con una voce sbagliata non cambia niente (test, Task 4).

---

### Task 1: lo scheduler come campo (app e PluginKit)

**Files:**
- Modify: `Packages/Sources/HubKit/Generation/Scheduler.swift`, `HubKit/Plugin/ContributionFields.swift`,
  `HubKit/Plugin/PluginMessages.swift`, `HubCore/Plugins/PluginRegistry.swift`, `HubMCP/Tools/EditTools.swift`
- Modify: `App/Plugins/ContributionText.swift`, `App/Generation/Cards/SamplingCard.swift`, `App/Agent/AppAgentHost.swift`
- Modify: `PluginKit/Sources/DTHubPluginKit/DTHubPlugin.swift`, `PluginKit/README.md`
- Test: `Packages/Tests/HubKitTests/SchedulerFieldTests.swift` (nuovo), `PluginKit/Tests/DTHubPluginKitTests/DTHubPluginKitTests.swift`,
  `Packages/Tests/HubMCPTests/EditToolsTests.swift`

**Interfaces:**
- Produces:
  - `Scheduler.named(_ name: String) -> Scheduler?` (il nome mostrato, senza maiuscole; `own` o `default` per 0)
  - `ContributionField.scheduler`, subito dopo `.sampler`; il valore è `FieldValue.int`; in ingresso numero o nome
  - contesto JSON: `"schedulerField": true`; `DTHubContext.schedulerField: Bool?`; `DTHubParameters.scheduler: Int?`
  - `set_fields` / passi di `define_pipeline`: `scheduler` (stringa); lo stato dell'app per l'agente porta `scheduler`
    (nome, `"Own"` per 0)

- [ ] **Step 1: test.**
  - `aStepTakesTheSchedulerByNumberOrName`: `FieldOverlay(json:)` con `4`, `"karras"`, `"Own"` → `.int(4)`, `.int(4)`,
    `.int(0)`; con `99`, `"nope"`, `true` → campo assente.
  - `theSchedulerIsAppliedAndRead`: `applied(to:)` cambia `parameters.scheduler` e `value(of: .scheduler)` lo rende.
  - `aSavedPipelineKeepsTheScheduler`: un `PipelineStep` con il campo, codificato e ridecodificato, lo conserva.
  - PluginKit: un contesto con `"schedulerField":true` e `parameters.scheduler: 4` li legge; senza, nil.
  - HubMCP: `set_fields` con `{"scheduler":"Karras"}` arriva all'host come `.string("Karras")`.
- [ ] **Step 2:** i tre pacchetti → i test nuovi non compilano o falliscono.
- [ ] **Step 3:** implementare. `SamplingCard`: la riga Scheduler prende `fields: [.scheduler]`. `ContributionText`: nome
  `card.sampling.scheduler`, valore il nome o `card.sampling.schedulerOwn`. `AppAgentHost.overlayValue`: come il sampler,
  con l'errore che elenca i nomi validi. `PluginContext.schedulerField` sempre `true` dall'app. Aggiornare le due frasi
  di `PluginKit/README.md` (`parameters`/contesto e `fields`). Gli altri `switch` esaustivi li indica il compilatore.
- [ ] **Step 4:** `swift test --no-parallel` in `Packages` e `PluginKit` verdi; `xcodebuild … build` → `BUILD SUCCEEDED`.
- [ ] **Step 5:** commit `Pipelines: the scheduler is a field a pass can set`.

### Task 2: Batch Plus, la logica

**Files:**
- Modify: `Plugins/BatchPlus/Sources/BatchPlus/BatchPlusSession.swift`, `BatchPlusBuilder.swift`, `BatchPlusState.swift`,
  `SamplerNames.swift`, `Strings.swift`
- Create: `Plugins/BatchPlus/Sources/BatchPlus/SchedulerNames.swift`
- Test: `Plugins/BatchPlus/Tests/BatchPlusTests/PassChoicesTests.swift` (nuovo)

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `struct PassLoRA: Codable, Equatable { var file: String; var weight: Double }`
  - `BatchPlusSession.schedulers: [Int]`, `passLoras: [[PassLoRA]]` (indice = passaggio − 1);
    `mutating func add(_ lora: PassLoRA, toPass: Int)`, `remove(file:fromPass:)`
  - `BatchBase.scheduler: Int?`; `ParameterBatch.schedulers: [Int]`, `passLoras: [[ParameterBatch.ChosenLoRA]]`
    (`file`, `weight`, `trigger`)
  - `BatchPlusBuilder.schedulerID = "scheduler"`; `static func chosenLoRAs(_ batch:, pass: Int) -> [ParameterBatch.ChosenLoRA]`
    (pass da 0)
  - `BatchPlusState.schedulerSupported: Bool`; `availableLoRAs: [DTHubCatalogLoRA]` (famiglia del modello, poi famiglia
    sconosciuta, per nome; tutti se la famiglia è sconosciuta; vuoto senza catalogo); `hasLoRACatalog: Bool`;
    `isAvailable(_ file: String) -> Bool`; `addLoRA(_ file: String, toPass: Int)` (peso del catalogo)
  - `BatchPlusState.ignoredSchedulerPasses: (server: Bool, substep: [Int])` (passaggi da 1)
  - `SchedulerNames.names` (8 voci, indice 0 = `L.Key.schedulerOwn`), `SchedulerNames.name(_:italian:)`

La compatibilità di famiglia è quella di `LoRAFamilies.runs` dell'app, che PluginKit non espone: il plug-in offre la
stessa famiglia e quelle senza famiglia, e ripete l'unica eccezione di oggi (un modello `ming_image` usa anche i LoRA
`z_image`) in `BatchPlusState`, con un commento che indica `HubKit/Catalog/LoRAFamilies.swift`. Il test
`aLoRAOfAnotherFamilyIsKeptButNotSent` copre anche questo caso.

- [ ] **Step 1: test** in `PassChoicesTests` (stato con `UserDefaults` isolati e contesti JSON come in `BatchPlusStateTests`):
  - `eachPassSendsItsOwnLoRAsWithTheirTrigger`: 3 passaggi, A al primo, A+B al terzo → `steps[0].loras` = A con peso e
    trigger del catalogo, `steps[1]` senza `loras`, `steps[2]` = A, B.
  - `aChosenLoRAWinsOverTheIncrementOfTheSameFile`: incremento su `x.ckpt` della scheda e `x.ckpt` 0,9 al passaggio 2 →
    peso 0,9 una volta sola in pipeline, anteprima e titolo.
  - `schedulersFollowTheirOrderThenTheTabs`: `[4, 0]` su 3 passaggi con scheda 1 → `fields.scheduler` 4, 0, 1.
  - `aSeriesOfOnlyLoRAsOrOnlySchedulersCanGo`: `blocker` nil nei due casi; nome della pipeline con `LoRA` / `Scheduler`.
  - `choicesBeyondThePassesStayButAreNotSent`: scelta al passaggio 4, `count = 3` → assente dalla pipeline, presente in
    sessione, `blocker` = `noIncrements`; `count = 4` → torna. Gli scheduler si accorciano come i sampler.
  - `aLoRAOfAnotherFamilyIsKeptButNotSent`: cambio di contesto, poi ritorno.
  - `anOldAppOffersNothingAndSendsNothing`: contesto senza `schedulerField` e `loraCatalog` con scelte salvate → niente
    `scheduler` né `loras`, `schedulerSupported == false`, `hasLoRACatalog == false`.
  - `anOldOrBrokenStateStillLoads`: JSON di prima (senza le chiavi) e con `"passLoras":"x"` → il resto si carica.
  - `theWarningNamesTheIgnoredSchedulers`: `customServer:false` → `server`; sampler del passaggio 2 = 7 → `substep == [2]`;
    scelta «Proprio» (0) non genera avvisi.
  - `theChoicesSurviveAStoreRoundTrip`.
- [ ] **Step 2:** `cd Plugins/BatchPlus && swift test --no-parallel --filter PassChoicesTests` → non compila.
- [ ] **Step 3:** implementare. Il contesto aggiorna catalogo, famiglia, `schedulerField`, `customServer`; lo stato filtra
  le scelte (disponibili, scheduler supportato) in `resolved`, così builder, anteprima e `blocker` vedono la stessa cosa.
  Colonne: `scheduler` dopo `sampler`; i LoRA scelti non sono colonne numeriche, compaiono in titolo e nome.
- [ ] **Step 4:** tutta la suite del plug-in verde.
- [ ] **Step 5:** commit `Batch plus: LoRAs and schedulers of each pass`.

### Task 3: Batch Plus, la vista

**Files:**
- Modify: `Plugins/BatchPlus/Sources/BatchPlus/BatchPlusView.swift`, `Strings.swift`
- Create: `Plugins/BatchPlus/Sources/BatchPlus/PassLoRAsSection.swift`

**Interfaces:**
- Consumes: Task 2.
- Produces: `struct PassLoRAsSection: View { @ObservedObject var state: BatchPlusState }`, `SchedulerPicker`.

- [ ] **Step 1:** riga Scheduler sotto il sampler, solo se `schedulerSupported`; `SchedulerPicker` come `SamplerPicker`
  (stessa lista con spunte e numero d'ordine, resa un'unica vista usata da entrambi). Sotto, in piccolo e arancione, gli
  avvisi di `ignoredSchedulerPasses`.
- [ ] **Step 2:** `PassLoRAsSection` dopo le righe del peso LoRA, solo se `hasLoRACatalog`: gruppo richiudibile, aperto
  se i passaggi sono al massimo 6 o c'è una scelta. Per passaggio: «Passaggio k», «+» (`DSIconButton`) con popover di
  ricerca (nome, categoria; i già scelti disattivati), e per ogni LoRA scelto nome, campo peso (limiti del catalogo,
  altrimenti −4…4) e cestino arancione. I non disponibili in grigio con «non disponibile».
- [ ] **Step 3:** anteprima: scheduler per nome e, per riga, i LoRA scelti con il peso; la riga può andare su due linee.
- [ ] **Step 4:** testi in italiano e inglese (il test delle due tabelle complete resta verde); `noIncrements` diventa
  «Scegli almeno un incremento, un sampler, uno scheduler o un LoRA.» / “Choose at least an increment, a sampler, a
  scheduler or a LoRA.” Suite verde; bundle costruito con
  `sh -c 'exec zsh "$1" "$2" "$3"' build-one Plugins/build-plugin.sh BatchPlus build/revisione-ui-fase1/plugin`.
- [ ] **Step 5:** commit `Batch plus: menus for the LoRAs and the scheduler of each pass`.

### Task 4: strumenti MCP e documenti

**Files:**
- Modify: `Plugins/BatchPlus/Sources/BatchPlus/BPTools.swift`
- Modify: `Plugins/BatchPlus/README.md`, `Plugins/README.md`, `README.md` («Plug-in tools»),
  `docs/superpowers/specs/2026-11-08-server-mcp-design.md`, `docs/superpowers/plans/2026-12-01-revisione-generale.md`
- Test: `Plugins/BatchPlus/Tests/BatchPlusTests/BPToolsTests.swift`, `Packages/Tests/PluginHostTests/RealPluginToolsTests.swift`

**Interfaces:**
- Consumes: Task 2.
- Produces: parametri `schedulers` (stringa di numeri) e `pass_loras` (stringa JSON) in `set_batch` e `start_batch`;
  `get_status` con `schedulerNames`, `schedulers`, `availableLoras`, `passLoras`, `tab.scheduler`, `schedulerSupported`.

- [ ] **Step 1: test.**
  - `setBatchTakesSchedulersAndPassLoRAsAndStartSendsThem`.
  - `aWrongEntryChangesNothing`: JSON non valido, passaggio 0 o oltre, file sconosciuto, doppione nello stesso passaggio,
    peso fuori dai limiti, scheduler 99 o ripetuto, `schedulers` con app che non li supporta → errore e sessione identica.
  - `anEmptyListClearsAndResetClearsToo`.
  - `theStatusListsWhatCanBeChosen`.
  - un `pass_loras` senza `weight` usa quello del catalogo.
- [ ] **Step 2:** rossi. **Step 3:** implementare (descrizioni dei parametri complete; un solo LoRA o scheduler senza
  `mode` porta in Parametri). **Step 4:** suite del plug-in verde; test sul bundle reale:
  `DTHUB_BP_BUNDLE=<bundle> swift test --no-parallel --filter theRealBatchPlusBundle` in `Packages` → verde; poi tutta
  `Packages`.
- [ ] **Step 5:** README e spec aggiornati, C e D segnati fatti; commit `Batch plus: the tools take LoRAs and schedulers`.
- [ ] **Step 6: prova a video.** Prima `get_app_state` / coda: se c'è un Run o la coda lavora, **non riavviare** e
  dirlo all'utente. Altrimenti: build Debug con il server dentro, plug-in installato in
  `~/Library/Application Support/DT Hub/Plug-ins` (copia del precedente in `build/revisione-ui-fase1/plugin-precedenti`),
  riapertura e controllo dei due menù senza lanciare generazioni.
