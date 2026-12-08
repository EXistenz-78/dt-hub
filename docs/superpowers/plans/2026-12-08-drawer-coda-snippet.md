# Drawer Coda + Snippet Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (inline, in this session).

**Goal:** ogni Run è una voce della coda a cui accodare le successive; il drawer ha una seconda modalità per gli snippet.

**Architecture:** il Run parte come oggi e `QueueRunner` lo *segue* (`follow`), poi esegue la sua catena. Gli snippet sono un
modello in HubKit, uno store in HubCore e un pannello SwiftUI nello stesso contenitore della coda.

**Tech Stack:** Swift, SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-08-drawer-coda-snippet-design.md`

## Global Constraints
- Testi in `App/Localizable.xcstrings` (it/en). Nessun push, nessuna pubblicazione, `/Applications/DT Hub.app` intatta.
- Un Run si comporta come oggi (incrementale, modifica locale, pipeline, seed).

## Review Focus
- Voce `.plugin` ripristinata e poi rimossa perché riuscita: la pipeline su RUN non deve puntare a file cancellati (Task 3).
- Stop premuto durante la preparazione: la voce resta in attesa, non va in errore (Task 2).
- + premuto un istante prima della fine del Run, con cattura lenta (Task 2).
- `snippets.json` rovinato o con un elemento illeggibile: non si perde nulla (Task 1).
- Agente MCP: `queue_add` durante un Run non deve partire da solo (Task 3).

### Task 1: Snippet, modello e store
**Files:** `Packages/Sources/HubKit/Snippets/Snippet.swift`, `Packages/Sources/HubCore/Snippets/SnippetStore.swift`,
`Packages/Tests/HubCoreTests/SnippetStoreTests.swift`.
**Produces:** `Snippet{id,name,text,groupID}`, `SnippetGroup{id,name,isCollapsed}`; `SnippetStore(fileURL:)`,
`defaultFileURL`, `groups`, `snippets(in:)`, `snippet(id:)`, `save(name:text:editing:) -> Bool`, `delete(id:)`,
`move(id:to:)`, `addGroup(name:) -> UUID?`, `renameGroup(id:to:)`, `deleteGroup(id:)`, `setCollapsed(_:group:)`.
- [ ] Test: salva e rilegge; nome o testo vuoti rifiutati; modifica conserva id e gruppo; ordine alfabetico; sposta
  dentro e fuori; eliminare un gruppo lascia gli snippet; file rovinato tenuto da parte; elemento illeggibile saltato.
- [ ] Vederli fallire, implementare, vederli passare, commit.

### Task 2: Coda, catena e rimozione
**Files:** `HubCore/Queue/QueueStore.swift`, `QueueRunner.swift`, `HubCoreTests/QueueRunnerTests.swift`, `QueueStoreTests.swift`.
**Produces:** `QueueStore.insert(_:at:)`, `update(_:)`, `copyingImagesForRestore(of:)`; `QueueRunner.follow(_:finished:)`,
`reserve() -> Bool`, `enqueue(_:reserved:)`, `release()`, `noteStop()`, `runsAllPending`.
- [ ] Test: le riuscite spariscono con la cartella; le `done` lette da disco spariscono; follow riuscito/fallito/fermato;
  la catena parte, le voci ferme no; inserimento sopra le voci ferme; `noteStop` durante il Run → in attesa; + riservato
  prima della fine parte comunque; Start invariato.
- [ ] Vederli fallire, implementare, vederli passare, commit.

### Task 3: Collegare Run, header e MCP
**Files:** `App/Generation/GenerationController+Queue.swift`, `GenerationController.swift` (`stop`, `queueLink`),
`App/DTHubApp.swift`, `App/MainWindow/HeaderBar.swift`, `GenerationCommands.swift`, `App/Agent/AppAgentHost.swift`.
**Produces:** `GenerationController.runFromUser() -> Bool`, `addToQueue() async -> String?`.
- [ ] Cattura in due tempi (bozza sincrona prima del Run, istantanea del plug-in guidato dopo).
- [ ] Ripristino `.plugin` con immagini copiate in `<Queue>/restored/`.
- [ ] Header: + accanto a Stop. MCP: `queue_add` rifiutato solo con `runsAllPending`.
- [ ] Build Debug, commit.

### Task 4: Drawer a due modalità
**Files:** `App/MainWindow/LeftDrawer.swift` (nuovo), `SnippetPanel.swift` (nuovo), `QueueSidebar.swift`,
`MainWindowView.swift`, `Localizable.xcstrings`.
- [ ] Selettore ricordato (`drawer.mode`), campi Nome/Contenuto, elenco con gruppi, pop-up, trascinamento con testo e id.
- [ ] Build, test completi, commit.

### Task 5: Verifica nell'app di prova
- [ ] App Debug con server copiato e rifirmata; gli scenari del §5 della spec; correzioni con test.
