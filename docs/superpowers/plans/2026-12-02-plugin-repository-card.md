# Card «Disponibili nel repository» nelle Preferenze › Plug-in: piano di implementazione

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** dalle Preferenze › Plug-in installare un plug-in non installato o aggiornarne uno, scegliendolo
dall'elenco del repository, senza scaricare e trascinare a mano.

**Architecture:** una funzione pura (`PluginCatalog`) trasforma il manifest della release `latest` e le versioni
installate in righe con uno stato; `UpdateController` espone l'elenco e installa una voce riusando il percorso degli
aggiornamenti (download, sha256, controllo dell'identità, installazione); la vista mostra le righe.

**Tech Stack:** Swift, SwiftUI, Swift Testing, pacchetto `Packages` (HubCore).

**Spec:** [docs/superpowers/specs/2026-12-02-plugin-repository-card-design.md](../specs/2026-12-02-plugin-repository-card-design.md)

## Global Constraints

- Nessun nuovo canale: l'elenco è `dthub-release.json` della release `latest` (già letto da `UpdateChecker`).
- «Aggiungi…» e il trascinamento restano invariati; il cestino della riga dei plug-in installati resta.
- Un plug-in con contratto non supportato non si installa (pulsante disattivato, «Richiede un'app più recente»).
- Testi in italiano e inglese in `App/Localizable.xcstrings`; il codice in inglese.
- Il test con rete vera non esiste: tutto con `UpdateChecker`/`UpdateInstaller` finti, come `UpdateControllerTests`.
- La versione dell'app non si alza (si fa alla pubblicazione).

## Review Focus

1. Un plug-in più recente di quello del repository, o alla stessa versione: nessun pulsante (mai un «downgrade»).
2. Manifest assente o rete spenta: la card lo dice, l'elenco precedente non sparisce, le Preferenze funzionano.
3. Download con sha256 sbagliato o bundle con altro id: nessuna installazione, errore sulla riga.
4. Installare una voce mentre un'altra è in corso (o un aggiornamento dell'app): non parte, niente stato sporco.
5. Installare dalla card toglie la voce dalle offerte della finestra di aggiornamento (nessun doppione).

---

### Task 1: le righe della card (`PluginCatalog`)

**Files:**
- Create: `Packages/Sources/HubCore/Updates/PluginCatalog.swift`
- Test: `Packages/Tests/HubCoreTests/PluginCatalogTests.swift`

**Interfaces:**
- Produces:
  - `public enum PluginCatalogState: Equatable, Sendable { case notInstalled; case updatable(installed: String); case upToDate(installed: String); case needsNewerApp }`
  - `public struct PluginCatalogRow: Identifiable, Equatable, Sendable { public let item: ReleaseItem; public let state: PluginCatalogState; public var id: String { item.id } }`
  - `PluginCatalog.rows(plugins: [ReleaseItem], installed: [String: String], supportedContracts: Set<Int>) -> [PluginCatalogRow]`, ordinate per nome con `localizedStandardCompare`.

- [ ] **Step 1: test** (`PluginCatalogTests`, con `ReleaseItem` costruiti a mano): non installato → `.notInstalled`;
  installato 1, repository 2 → `.updatable(installed: "1")`; installato 2, repository 2 → `.upToDate`; installato 3,
  repository 2 → `.upToDate` (mai downgrade); contratto 9 non supportato e non installato → `.needsNewerApp`; contratto
  non supportato ma già alla versione del repository → `.upToDate`; contratto non supportato con versione installata più
  vecchia → `.needsNewerApp`; ordine per nome («Batch Plus» prima di «LoRA Advisor»); `contract == nil` vale supportato.
- [ ] **Step 2:** `cd Packages && swift test --filter PluginCatalogTests` → non compila / rosso.
- [ ] **Step 3:** implementare `PluginCatalog.rows`; il confronto usa `PluginVersion` come `UpdatePlan`.
- [ ] **Step 4:** stesso comando → verde.
- [ ] **Step 5:** commit `Plug-ins: the rows of the repository card`.

### Task 2: `UpdateController` offre l'elenco e installa una voce

**Files:**
- Modify: `Packages/Sources/HubCore/Updates/UpdateController.swift`
- Test: `Packages/Tests/HubCoreTests/UpdateControllerTests.swift`

**Interfaces:**
- Consumes: `PluginCatalog` (Task 1), il `Rig` esistente dei test.
- Produces (su `UpdateController`):
  - `public private(set) var repository: [ReleaseItem]` (i plug-in dell'ultimo manifest letto; vuoto prima)
  - `public private(set) var repositoryAvailable: Bool?` (nil prima di un controllo; `false` se l'ultimo non ha dato un manifest; `true` se sì; l'elenco precedente resta)
  - `public func loadRepository() async` (controllo silenzioso, come `checkOnLaunch` ma sempre)
  - `public var supportedContracts: Set<Int>` non serve: si usa `PluginContract.supported`
  - `public func installFromRepository(_ id: String) async` (installa o aggiorna un plug-in dell'elenco; non fa nulla se manca nell'elenco, se il contratto non è supportato, se non è più nuovo di quello installato, se un'installazione è in corso)

- [ ] **Step 1: test** (Rig, `installedPlugins` e `answer` impostabili):
  - `loadRepositoryFillsTheList`: dopo `loadRepository` `repository.map(\.id) == ["a","b"]` e `repositoryAvailable == true`;
  - `theListSurvivesAFailedReload`: poi `answer = .failed`, `loadRepository` → `repositoryAvailable == false`, `repository` invariato;
  - `aNotInstalledPluginIsInstalledFromTheList`: `installedPlugins = [:]`, `installFromRepository("a")` → `installed == ["A.dthubplugin"]`, `message` = `.results` con un solo `a` senza errore;
  - `anOlderPluginIsUpdatedFromTheList` (installato "1");
  - `aWrongChecksumInstallsNothing`: `badAssets = ["A.dthubplugin.zip"]` → `installed` vuoto, errore `.checksum` nei risultati;
  - `anItemNotNewerOrNotInTheListIsIgnored`: installato "2" → niente; id sconosciuto → niente;
  - `anInstallFromTheListRemovesTheOfferOfTheUpdateWindow`: dopo `checkNow` c'è l'offerta `a`; `installFromRepository("a")` → l'offerta sparisce;
  - `nothingStartsWhileAnInstallRuns`: `slowDownload`, due chiamate insieme → un solo `a` installato.
- [ ] **Step 2:** `swift test --filter UpdateControllerTests` → rosso.
- [ ] **Step 3:** in `check` aggiornare `repository`/`repositoryAvailable` (manifest → elenco e `true`; `.noInformation` e `.unreachable` → `false`, elenco invariato); estrarre dal corpo di `install(_:)` il ciclo
  sugli `UpdateOffer` in `private func run(_ ordered: [UpdateOffer]) async` (stessa logica, stessi risultati), e far
  chiamare `install(_:)` e `installFromRepository(_:)` a quello; quest'ultimo costruisce
  `UpdateOffer(item:, installed: installedPlugins()[id] ?? "")` dal manifest con le condizioni dette sopra.
- [ ] **Step 4:** `swift test` in `Packages` → tutto verde (anche i test esistenti degli aggiornamenti).
- [ ] **Step 5:** commit `Plug-ins: install or update one from the repository list`.

### Task 3: la card nelle Preferenze

**Files:**
- Modify: `App/Plugins/PluginsPreferencesView.swift`, `App/Preferences/PreferencesView.swift`, `App/Localizable.xcstrings`, `README.md` (voce), `Plugins/README.md` se parla dell'installazione
- Create: nessuno

**Interfaces:**
- Consumes: `UpdateController.repository`, `.repositoryAvailable`, `.loadRepository()`, `.installFromRepository(_:)`, `.state`, `.message`, `PluginCatalog.rows` (Task 1–2) e `plugins.entries` per le versioni installate (come in `DTHubApp.swift`: senza i `broken:` e senza versione vuota).

- [ ] **Step 1:** `PluginsPreferencesView(plugins:, updates:)`; `PreferencesView` passa `updates`. Sezione «Disponibili nel
  repository» sopra «Aggiungi…»: una riga per `PluginCatalog.rows`: nome e versione del repository, stato in parole
  (installato x, «Richiede un'app più recente»), pulsante «Installa» / «Aggiorna a x.y» (`DSPillButtonStyle`),
  disattivato con `.needsNewerApp` o mentre `updates.state` è `.installing`; avanzamento sulla riga in corso; l'esito
  (errore in parole, via `PluginText`/`UpdateError`) sulla riga. Pulsante «Ricarica» (icona `arrow.clockwise`) e messaggio
  quando `repositoryAvailable == false` («Elenco non raggiungibile»). `.task { await updates.loadRepository() }`.
- [ ] **Step 2:** stringhe `prefs.plugins.repo.*` (titolo, installa, aggiorna, ricarica, non raggiungibile, richiede app
  più recente, installato) in italiano e inglese.
- [ ] **Step 3:** costruire: `xcodebuild -project DTHub.xcodeproj -scheme DTHub -configuration Debug -derivedDataPath build/verify build` → `BUILD SUCCEEDED`; `swift test` in `Packages` verde.
- [ ] **Step 4:** controllo a mano con una release finta: `defaults write com.exiztenz.DTHub debug.updateBaseURL <cartella con latest/download/dthub-release.json e gli zip>`
  (come per il test degli aggiornamenti), aprire l'app di verifica, installare un plug-in e aggiornarne un altro. **Non riavviare l'app se ci sono Run in corso.**
- [ ] **Step 5:** README: una riga in «Plug-ins» (installazione dall'app) ; commit `Preferences: install and update plug-ins from the repository`.
