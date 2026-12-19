# Server sulla base Atelier `0d7ed531`: piano di implementazione

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** il server incluso in DT Hub gira sul fork Atelier `0d7ed531` con le nostre patch, e usa l'Ideogram 4.6 nativo.

**Architecture:** si riportano i nostri commit granulari (ramo `kandinsky-sr`, che contiene `dthub-engine`) sopra la base nuova con `cherry-pick`, a gruppi; le sole modifiche senza commit proprio (schede `DTH_*`, cartella Documenti) si riportano a mano. L'app e la copia di DrawThings-Swift si adeguano allo schema e alla versione `ideogram_4.6`.

**Tech Stack:** Swift 6.4, SwiftPM, FlatBuffers (file generati modificati a mano), gRPC.

**Spec:** `docs/superpowers/specs/2026-12-19-server-base-atelier-0d7ed531-design.md`

**Percorsi:** `HUB` = `/Users/existenz/Software developement/DT Hub`; `FORK` = `$HUB/Developer-krea2/fork-atelier-0d7` (nuovo); `OLD` = `$HUB/Developer-krea2/fork-dth` (ramo `dthub-server`, `b0e7f77`, non si tocca).

## Global Constraints

- Base: `ianiv/draw-things-community` revisione `0d7ed531`, anche se `atelier-engine` avanza.
- `scheduler` e `seamless_tile` stanno dopo `snapback_shade_match`: posizioni vtable **198** e **200**.
- DT Hub non accende mai lo snapback del motore.
- Versione modello di Ideogram 4.6: `ideogram_4.6`; `ideogram_4` resta Ideogram 4.
- Non si portano: `Ideogram4_6*`, rilevamento `__ref_proj__`, `firstHalfOfBatch`, riordino delle statistiche latenti (`fb309a61`).
- Lavoro su rami nuovi: `dthub-atelier-0d7ed531` nel fork e in DT Hub. Commit sì; niente push, merge o pubblicazione senza via libera.
- Test dei pacchetti sempre con `--no-parallel`.
- I file dei modelli dell'utente non si cancellano; prima di toccare `custom*.json` o `DTH_*.json` se ne fa copia.

## Review Focus

1. Risultato o preset salvato con `ideogram_4_6_dev_i8x.ckpt`, richiamato dopo il passaggio: avviso di modello mancante, non un altro modello scelto in silenzio (Task 9).
2. File 4.6 vecchio ancora nella cartella e selezionato: errore leggibile, il server non cade (Task 11).
3. Modello 4.6 scelto con LoRA di Ideogram 4 già in scheda: i LoRA risultano di altra famiglia e non partono in silenzio (Task 9).
4. Programma server scelto dall'utente e più vecchio: scheduler e seamless letti male; va detto nelle note di rilascio (Task 7).
5. FLUX.2 Base, CFG > 1, riferimento, batch 2: nessun crash (Task 11).

---

### Task 1: Base pulita e immagini di riferimento

**Files:** Create `FORK` (worktree), `HUB/build/atelier-0d7/reference.md` e immagini in `HUB/build/atelier-0d7/old/`.

**Produces:** `FORK` compilabile; per ogni caso di prova: modello, prompt, parametri, seed, tempo, memoria, immagine.

- [ ] **Step 1:** `df -h "$HOME"` mostra almeno 40 GB liberi.
- [ ] **Step 2:** in `OLD`: `git fetch origin 0d7ed531f427d15e67baf8ea2e756573f8d2cb60` e `git worktree add -b dthub-atelier-0d7ed531 ../fork-atelier-0d7 0d7ed531`.
- [ ] **Step 3:** in `FORK`: `swift build -c release --product gRPCServerCLI` → `Build complete`. Se fallisce la base pulita, fermarsi e riferire.
- [ ] **Step 4:** con l'app e il server di oggi (strumenti MCP `dt-hub`) generare i casi elencati nella sezione Verifica della spec e scrivere `reference.md`. Un modello che manca si segna come «non provato».

### Task 2: Strumenti di conversione, Krea 2 Edit, scheduler

**Files:** `FORK/Package.swift`, `Libraries/DataModels/Sources/config.fbs`, `Libraries/DataModels/PreGeneratedSPM/config*_generated.swift`, più quelli dei commit.

**Produces:** `GenerationConfiguration.scheduler: Int32`, vtable 198; target `ModelConverter`, `QuantI8x`.

- [ ] **Step 1:** `git cherry-pick 16e5ab2 002084e a1637c6 e37a88c`.
- [ ] **Step 2:** risolvere: liste di casi sommate (`.ideogram4_6` resta); `Package.swift` tiene i pin di `ccv`/`s4nnc` della base e aggiunge i nostri target; nei file generati si parte dalla versione della base e si aggiunge `scheduler` dopo `snapbackShadeMatch`.
- [ ] **Step 3:** `grep -n -E 'case (snapbackShadeMatch|scheduler) = ' Libraries/DataModels/PreGeneratedSPM/config_generated.swift` → `196` e `198`.
- [ ] **Step 4:** `swift build -c release --product gRPCServerCLI && swift build -c release --product ModelConverter && swift build -c release --product QuantI8x` → tre `Build complete`.
- [ ] **Step 5:** `git cherry-pick --continue` (un commit per commit originale).

### Task 3: Ming-Image

**Files:** quelli dei commit.

**Produces:** `ModelVersion.mingImage`; `LoRAZoo.versionForModel(_:runningWith:)`; batch fino a 16.

- [ ] **Step 1:** `git cherry-pick a98c727 3f1c843 f7127f2 8de24b3 7f0d43d b1f56dc`, risolvendo come nel Task 2. Le tre funzioni `loadAvailableSpecifications` restano quelle della base.
- [ ] **Step 2:** `swift build -c release --product gRPCServerCLI` → `Build complete`.

### Task 4: Seamless tile

**Produces:** `GenerationConfiguration.seamlessTile: Int8`, vtable 200.

- [ ] **Step 1:** `git cherry-pick d2ba601 fc37959 199c0ea 4155f44 bcdc18f 7614eed 726b01a`.
- [ ] **Step 2:** `grep -n -E 'case seamlessTile = ' Libraries/DataModels/PreGeneratedSPM/config_generated.swift` → `200`.
- [ ] **Step 3:** `bash Apps/SeamlessTileTest/check-call-sites.sh` → esce 0; poi `e2e.sh` con le variabili indicate nella sua intestazione → passa. Se `baseline.sha256` non torna per le librerie nuove, rigenerarla dalla base pulita (non dal ramo patchato) e annotarlo.

### Task 5: VAE SeedVR2 a tessere, convertitore Qwen VAE, Kandinsky

**Produces:** `ModelVersion.kandinskySR`; target di test `KandinskySRTests`, `KandinskySRGeneratorTests`.

- [ ] **Step 1:** `git cherry-pick 65342a1 50b93b7 19f298b f580cb6 1d489fb 41cd5cd a55c179 a2d0075 c986ec6 24d967a 7db93e1 c3c3522`.
- [ ] **Step 2:** `swift test --filter KandinskySR` → tutti verdi (i test che chiedono i pesi si saltano: annotare quali).
- [ ] **Step 3:** `swift build -c release --product gRPCServerCLI` → `Build complete`.
- [ ] **Step 4:** `swift package describe --type json` elenca i target di test; eseguire quelli di Ideogram 4, LoKr e H3 se presenti (in SwiftPM possono non esserci: annotarlo, li coprono le prove del Task 11).

### Task 6: Schede `DTH_*` e cartella Documenti

**Files:** Modify `Libraries/ModelZoo/Sources/ModelZoo.swift`, `LoRAZoo.swift`, `Apps/gRPCServerCLI/gRPCServerCLI.swift`, `Libraries/GRPC/Server/Sources/ImageGenerationServiceImpl.swift`. Test `HUB/Packages/Tests/DTBridgeTests/DTHServerTests.swift`.

**Produces:** `ModelZoo.customSpecificationsFileName`, `ModelZoo.customSpecificationsFolder: URL?`, `ModelZoo.internalModelsUrl: URL?`, `LoRAZoo.customSpecificationsFileName`; il server legge solo `DTH_models.json` e `DTH_loras.json` dalla cartella data.

- [ ] **Step 1:** il riferimento è `git -C "$OLD" diff c3c3522 b0e7f77 -- <i quattro file>`: portare solo ciò che riguarda schede, `dth_source`, cartella interna e doppio elenco dei file; ignorare gli hunk di Ideogram 4.6 e delle statistiche latenti.
- [ ] **Step 2:** `swift build -c release --product gRPCServerCLI` → `Build complete`.
- [ ] **Step 3:** in `HUB`: `DTHUB_SERVER_BIN="$FORK/.build/release/gRPCServerCLI" DTHUB_DTH_SAMPLE=/Volumes/LLM-VLM/Models/DTH_models.json swift test --no-parallel --package-path Packages --filter DTHServerTests` → tutti verdi.
- [ ] **Step 4:** commit `DT Hub: model and LoRA cards from DTH files, own models folder only`.

### Task 7: Patch, README e binario

**Files:** Modify `HUB/Server/krea2-edit.patch`, `HUB/Server/README.md`; `HUB/build/server-src/Custom-gRPCServerCLI/`.

- [ ] **Step 1:** in `HUB`: `git switch -c dthub-atelier-0d7ed531`.
- [ ] **Step 2:** `git -C "$FORK" diff 0d7ed531 -- . ':!Package.resolved' > "$HUB/Server/krea2-edit.patch"`.
- [ ] **Step 3:** su un worktree pulito di `0d7ed531`: `git apply "$HUB/Server/krea2-edit.patch" && swift build -c release --product gRPCServerCLI` → `Build complete` (patch e README riproducono il binario).
- [ ] **Step 4:** `grep -c -E 'firstHalfOfBatch|Ideogram4_6References|__ref_proj__' Server/krea2-edit.patch` → `0`.
- [ ] **Step 5:** README: revisione `0d7ed531` nelle istruzioni di build; Ideogram 4.6 nativo con i pesi scaricati da Draw Things (via conversione e `__ref_proj__`); via il paragrafo FLUX.2; nota che scheduler e seamless chiedono app e server della stessa versione. La stessa nota va in bozza in `Scripts/release-notices/` (la versione si decide alla pubblicazione).
- [ ] **Step 6:** copiare in `build/server-src/backup-f4d03b02/` il binario e i quattro `*.bundle` di oggi, poi mettere al loro posto quelli di `FORK/.build/release`.
- [ ] **Step 7:** commit `Server: Atelier 0d7ed531 plus DT Hub patches`.

### Task 8: Schema in DrawThings-Swift

**Files:** Modify `ThirdParty/DrawThings-Swift/Sources/DrawThingsClient/Generated/config_generated.swift`, `Configuration/DrawThingsConfiguration+FlatBuffer.swift`, `PATCH.md`. Test `Packages/Tests/DTBridgeTests/ConfigurationWireTests.swift` (nuovo).

**Produces:** stesse posizioni del server (188-196 snapback, 198 scheduler, 200 seamless). `DrawThingsConfiguration` non guadagna campi: snapback resta al default del generato.

- [ ] **Step 1:** test `schedulerAndSeamlessSitAfterSnapback`: serializzare una configurazione con `scheduler = 4`, `seamlessTile = 3`; rileggere il FlatBuffer e verificare `scheduler == 4`, `seamlessTile == 3`, `snapback == false`, `snapbackPixelDifference == 15.0`; e leggendo la vtable per posizione, che il campo 198 valga 4 e il 200 valga 3.
- [ ] **Step 2:** `swift test --no-parallel --package-path Packages --filter ConfigurationWireTests` → FAIL (snapback assente).
- [ ] **Step 3:** aggiungere nel generato i cinque campi `snapback*` come in `FORK` e spostare `scheduler`/`seamlessTile`. Modifica a mano: `generate.sh` vuole `flatc` 25.9.23, qui c'è 25.12.19.
- [ ] **Step 4:** stesso comando → PASS. Aggiornare `PATCH.md`; commit.

### Task 9: L'app riconosce `ideogram_4.6`

**Files:** `Packages/Sources/HubCore/PromptAssist/IdeogramMagicPrompt.swift`, `PromptAssistant.swift`, `HubCore/Generation/SnapbackStep.swift`, `DTBridge/ComputeUnits/ComputeUnitsEstimator.swift`, `Scripts/make-recommended-settings.py` e `App/Resources/RecommendedSettings.json`, `ThirdParty/DrawThings-Swift/.../Models/ModelFamily.swift`, `Plugins/PromptMasterI4/Sources/PromptMasterI4/I4Plugin.swift`, `Plugins/PromptMaster/Sources/PromptMaster/Models.swift`, e i rispettivi test.

**Produces:** `IdeogramMagicPrompt.families: Set<String> = ["ideogram_4", "ideogram_4.6"]` (al posto di `family`); `SnapbackStep.family = "ideogram_4.6"`.

- [ ] **Step 1: test che falliscono**

```swift
#expect(SnapbackStep.applies(family: "ideogram_4.6", editModel: true))
#expect(!SnapbackStep.applies(family: "ideogram_4", editModel: true))
#expect(IdeogramMagicPrompt.families == ["ideogram_4", "ideogram_4.6"])
#expect(shipped.values(forFile: "ideogram_4.6_dev_i8x.ckpt", family: "ideogram_4.6")?.steps == 12)
#expect(shipped.values(forFile: "ideogram_4.6_dev_q6p.ckpt", family: "ideogram_4.6")?.guidanceScale == 1)
#expect(!LoRAFamilies.runs(loraFamily: "ideogram_4", onModelFamily: "ideogram_4.6"))
```

Più: stima CU non nulla per `ideogram_4.6`; `ModelFamily` di `ideogram_4.6` = `.flux2`; `I4Plugin` dichiara entrambe le famiglie; `PMFamilies.withDedicatedPlugin` contiene `ideogram_4.6`. Si aggiornano i test di `SnapbackStepTests` e `RecommendedSettingsTests` che usano `ideogram_4` per il 4.6.

- [ ] **Step 2:** `swift test --no-parallel --package-path Packages` → falliscono i nuovi.
- [ ] **Step 3:** implementare. La stima CU segue il caso `.ideogram4_6` di `FORK/Libraries/ModelZoo/Sources/ComputeUnits.swift` (i riferimenti possono contare diversamente dal 4). Preset e impostazioni consigliate: valori di oggi del 4.6 (12 passi, guida 1, sampler 16, shift 1).
- [ ] **Step 4:** `grep -rn '"ideogram_4"' App Packages/Sources Plugins/*/Sources ThirdParty/DrawThings-Swift/Sources`: ogni riga rimasta deve riguardare Ideogram 4 o entrambi.
- [ ] **Step 5:** verificare il richiamo di un risultato con un modello assente (Review Focus 1): se oggi non c'è un test in `HubCoreTests` per `recall` con file mancante, aggiungerlo: il nome del file resta quello salvato e il modello risulta mancante.
- [ ] **Step 6:** test dei pacchetti e dei due plug-in (`swift test --no-parallel --package-path Plugins/<Nome>`) verdi; commit.

### Task 10: Modello ufficiale e LoRA (serve l'utente)

- [ ] **Step 1:** chiedere all'utente di scaricare in Draw Things «Ideogram 4.6 dev» 8 bit (`ideogram_4.6_dev_i8x.ckpt`) nella cartella modelli.
- [ ] **Step 2:** avviare DT Hub dal ramo e controllare che `DTH_models.json` abbia la scheda con `version: ideogram_4.6`, `modifier: kontext`. Se non compare, correggere l'importazione (`DTHImport`) con un test.
- [ ] **Step 3:** copia di `DTH_loras.json` e `custom_lora.json`; portare `ideogram_4_6_turbotime_transfer_lora_f16` a `ideogram_4.6` e provarlo. Se non ha effetto o dà errore, va reimportato con l'importatore nuovo: riferirlo.

### Task 11: App confezionata e confronto

**Files:** `HUB/build/atelier-0d7/new/`, `reference.md`.

- [ ] **Step 1:** test dei pacchetti completi con `DTHUB_SERVER_BIN` sul binario nuovo → verdi.
- [ ] **Step 2:** build Release e `Scripts/package-release.sh <app> build/server-src/Custom-gRPCServerCLI build/atelier-0d7/out` → zip e DMG; l'app si avvia e il suo server risponde.
- [ ] **Step 3:** ripetere i casi di `reference.md`; affiancare immagini, tempi e memoria.
- [ ] **Step 4:** Ideogram 4.6 testo ed edit sul modello ufficiale; file vecchio selezionato → errore leggibile e server ancora vivo; FLUX.2 Base CFG con riferimento a batch 2 → nessun crash.
- [ ] **Step 5:** presentare il confronto all'utente: il passaggio si decide qui.

### Task 12: Model Converter senza la scheda Ideogram 4.6

**Files** (repo `/Users/existenz/Software developement/Fibo Converter`, ramo `remove-ideogram46`): Delete `Sources/FiboCore/Ideogram46Conversion.swift`, `Sources/FiboConverter/Ideogram46View.swift`, `Tests/FiboCoreTests/Ideogram46ConversionTests.swift`; Modify `Sources/FiboConverter/ContentView.swift`, `README.md`, `Scripts/build-app.sh` (versione 2.1).

- [ ] **Step 1:** togliere file e voce `.ideogram` dalla barra laterale; README: i pesi di Ideogram 4.6 si scaricano da Draw Things.
- [ ] **Step 2:** `swift test` → verde; `grep -rn -i 'ideogram46\|4\.6' Sources Tests` → nessun riferimento alla scheda.
- [ ] **Step 3:** `Scripts/build-app.sh` → app costruita; la barra laterale non mostra Ideogram 4.6.
- [ ] **Step 4:** commit. Pubblicazione solo insieme a DT Hub, con via libera. `Third-party/` non si tocca (documenta il motore da cui sono costruiti gli strumenti).
