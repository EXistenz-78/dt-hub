# Panorama 360 Seamless e Pano 360 F3 Seamless — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Due copie sperimentali dei plug-in 360 che generano il panorama già chiuso a sinistra e a destra con `seamless: leftRight`, tenendo «Fix the seam» come ripiego.

**Architecture:** Ogni copia è un pacchetto Swift nuovo (copia di quello originale, rinominato) che riusa `PanoramaShared` tramite il symlink `Shared`. In Pano F3 la sessione guidata `generate` passa da 2 passi a 1 e il passo porta il flag. In Panorama 360 «Send to Generation» diventa una pipeline **statica** di un passo con il flag (il contratto la accetta già). L'app, il server e gli originali non si toccano.

**Tech Stack:** Swift 6.2, SwiftUI, Swift Testing (`swift test`), `PluginKit` (`DTHubPlugin`, `DTHubHost.contribute`), `Plugins/build-plugin.sh`.

**Spec:** `docs/superpowers/specs/2026-12-09-panorama-360-seamless-design.md`

**Deviazione dalla spec (una):** per Panorama 360 Seamless la spec dice «pipeline guidata»; il piano usa una pipeline **statica** (`{"pipeline": {"name", "steps": [...]}}` come fa `SPSender.prepare`). Stesso passo, stessi campi, ma Run si può premere più volte con la stessa tela (altri seed) e la coda dell'app la cattura da sola, senza una nuova classe di sessione. Se qualcosa non va nella prova, si torna alla guidata.

## Global Constraints

Lavoro nel repo `/Users/existenz/Software developement/DT Hub`, su un ramo nuovo `pano-seamless` (creato da `main`). Non si committa se l'utente non lo chiede (regola dell'utente): niente passi di commit; alla fine si chiede.

- Cartelle `Plugins/Panorama360F3Seamless` e `Plugins/Panorama360Seamless`; moduli, target e prodotti con lo stesso nome.
- Id: `com.exiztenz.dthub.panorama360f3seamless` e `com.exiztenz.dthub.panorama360seamless`; nomi nella tab «Pano 360 F3 Seamless» e «Panorama 360 Seamless»; versione `"0.1"`.
- Classi `@objc`: `Panorama360F3SeamlessEntry` e `Panorama360SeamlessEntry` (la convenzione di `build-plugin.sh` è `<NAME>Entry`).
- Alias dei moduli: `Panorama360F3SeamlessKit`/`…Design` e `Panorama360SeamlessKit`/`…Design`.
- Cartelle dati: `panorama-360-f3-seamless` e `panorama-360-seamless`.
- Strumenti MCP: prefisso derivato dall'id dal host (`plugin__panorama360f3seamless__*`, `plugin__panorama360seamless__*`): nessun codice da scrivere, ma l'id non deve collidere.
- Nomi dei preset **identici** agli originali: `PAN · 360 ERP`, `PAN · 360 ERP Fast`, `PANO F3`, `PANO F3 Seamfix`.
- Flag: stringa `"leftRight"` (mai `both`/`upDown`), solo sul passo del panorama; «Fix the seam» non lo porta mai.
- Senza `customServer == true` nel contesto il plug-in non propone nulla e mostra l'avviso (testo come `Seamless Pattern`: «… needs DT Hub's own server (Preferences › Draw Things: use the included server).»).
- Il nome della pipeline mostrato sul tasto Run finisce con «Seamless» (nessun RUN seamless nascosto).
- Test con `swift test` nella cartella di ciascuna copia; build con `Scripts/build.sh "$TMPDIR/pano"`.
- Dimensioni 2:1 e multipli di 64 come oggi (già multipli di 16).

## Review Focus

1. Server non custom o `customServer` assente (app vecchia): nessuna `contribute`, avviso visibile, tool MCP che fallisce con testo chiaro (Task 2 e 4).
2. Tela cambiata dopo «Send» in Panorama 360 Seamless: un secondo «Send» sostituisce la pipeline e usa la tela nuova, non una vecchia (Task 4).
3. Run fermato (`stopped`) o chiuso a metà in Pano F3 Seamless: nessun panorama, avviso «fermato», nessun errore; l'immagine di un'altra dimensione o illeggibile dà errore, non un risultato sbagliato (Task 2).
4. Descrizione vuota in Panorama 360 Seamless: il prompt viene mandato comunque, vuoto (l'app terrebbe quello della tab) (Task 4).
5. Le due copie installate con gli originali non si pestano: id, nome, classe di entrata, cartelle dati e nomi diversi, preset con gli stessi nomi (Task 1 e 3).

---

## File Structure

- Create `Plugins/Panorama360F3Seamless/` e `Plugins/Panorama360Seamless/`: copie complete degli originali (sorgenti, test, `Data/`, `Scripts/`, `Package.swift`, README), rinominate. Il symlink `Sources/<Name>/Shared -> ../../../PanoramaShared/Sources` resta com'è.
- Modify (nelle copie): `PFSession.swift`, `PFStateSend.swift`, `PFState.swift`, `PFTools.swift`, `Strings.swift`, `PFSessionTests.swift`, `PFStateSendTests.swift`, `PFToolsTests.swift`, `PluginTests.swift` (F3); `PSSender.swift`, `PSState.swift`, `PSTools.swift`, `Strings.swift`, `PSSenderTests.swift`, `PSToolsTests.swift`, `PluginTests.swift` (Panorama 360).
- Modify `Plugins/README.md`: una riga «experimental». Create i due `README.md` delle copie (sostituiscono quelli copiati).

---

### Task 1: Copia rinominata di Pano 360 F3

**Files:**
- Create: `Plugins/Panorama360F3Seamless/**` (copia di `Plugins/Panorama360F3`)
- Test: tutti i test copiati, rinominati

**Interfaces:**
- Produces: pacchetto `Panorama360F3Seamless` che compila e passa i test copiati con il comportamento di oggi (due passi); `PFState`, `PFSession`, `PFTools`, `PFPresets`, `PFPrompt` restano con i nomi attuali (i prefissi `PF` non cambiano: sono nomi di tipo interni a un modulo diverso).

- [ ] **Step 1: Crea il ramo e la copia**

Run: `cd "/Users/existenz/Software developement/DT Hub" && git switch -c pano-seamless && rsync -a --exclude .build --exclude .swiftpm Plugins/Panorama360F3/ Plugins/Panorama360F3Seamless/ && mv Plugins/Panorama360F3Seamless/Sources/Panorama360F3 Plugins/Panorama360F3Seamless/Sources/Panorama360F3Seamless && mv Plugins/Panorama360F3Seamless/Tests/Panorama360F3Tests Plugins/Panorama360F3Seamless/Tests/Panorama360F3SeamlessTests`
Expected: le cartelle esistono; `ls -l Plugins/Panorama360F3Seamless/Sources/Panorama360F3Seamless/Shared` mostra ancora il symlink e `ls Plugins/Panorama360F3Seamless/Sources/Panorama360F3Seamless/Shared/` elenca file (non rotto).

- [ ] **Step 2: Rinomina gli identificatori con un solo passaggio di `perl`**

In `Plugins/Panorama360F3Seamless` (sorgenti, test, `Package.swift`, `Scripts/`, `README.md` esclusi i file binari): `perl -pi -e 's/Panorama360F3(?!Seamless)/Panorama360F3Seamless/g; s/panorama360f3(?!seamless)/panorama360f3seamless/g; s/panorama-360-f3(?!-seamless)/panorama-360-f3-seamless/g'`. Poi a mano in `Panorama360F3Plugin.swift` il `DTHubManifest` diventa `name: "Pano 360 F3 Seamless", version: "0.1"` (l'id lo ha già cambiato `perl`). Tutti i nomi **dei preset** (`PANO F3`, `PANO F3 Seamfix`) restano com'erano: il comando sopra non li tocca, ma controllarlo con `grep -rn "PANO F3" Plugins/Panorama360F3Seamless/Sources | head`.
Expected: `grep -rn "Panorama360F3\b" Plugins/Panorama360F3Seamless --include=*.swift --include=*.sh --include=Package.swift` non trova nulla (la parola intera senza «Seamless»); `grep -n "id:" Plugins/Panorama360F3Seamless/Sources/Panorama360F3Seamless/Panorama360F3Plugin.swift` mostra `com.exiztenz.dthub.panorama360f3seamless`.

- [ ] **Step 3: Test di identità (scrivilo prima di eseguire: deve passare solo dopo i passi 1 e 2)**

In `Tests/Panorama360F3SeamlessTests/PluginTests.swift` aggiungi `@Test func identityDoesNotCollideWithTheOriginal()` che costruisce `Panorama360F3SeamlessPlugin(dataFolder: TestImages.tempFolder())` e verifica `manifest.id == "com.exiztenz.dthub.panorama360f3seamless"`, `manifest.name == "Pano 360 F3 Seamless"`, `manifest.version == "0.1"`, `manifest.families == ["flux3_5b"]`, `PFPrompt.folderName == "panorama-360-f3-seamless"` e `PFPresets.panoName == "PANO F3"`.

- [ ] **Step 4: Esegui i test della copia**

Run: `cd "Plugins/Panorama360F3Seamless" && swift test 2>&1 | tail -15`
Expected: tutti i test passano (stesso numero dell'originale più 1). Se un test dipende dal nome «panorama-360-f3» scritto in un percorso fisso, correggerlo con la stessa rinomina.

- [ ] **Step 5: Build del bundle**

Run: `Plugins/Panorama360F3Seamless/Scripts/build.sh "$TMPDIR/pano" && ls "$TMPDIR/pano"`
Expected: `Panorama360F3Seamless.dthubplugin`.

---

### Task 2: Pano 360 F3 Seamless — una sola passata con `seamless: leftRight`

**Files:**
- Modify: `Plugins/Panorama360F3Seamless/Sources/Panorama360F3Seamless/PFSession.swift`, `PFStateSend.swift`, `PFState.swift`, `PFTools.swift`, `Strings.swift`
- Test: `Tests/Panorama360F3SeamlessTests/PFSessionTests.swift`, `PFStateSendTests.swift`, `PFToolsTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `PFSession.passCount` vale `1` per `.generate` e `1` per `.seamOnly`.
  - `PFSession.estimate()` per `.generate` porta anche `"seamless": "leftRight"`; per `.seamOnly` no.
  - Il passo `Panorama` di `next(index: 1, …)` porta `"seamless": "leftRight"`; `next(index: 2, …)` su `.generate` dà `{"done": true}`.
  - `PFOutcome` guadagna `case native(CGImage)` (il panorama del solo passo); `end(reason:previous:)` su `.generate` con `finished` e `previous` leggibile della dimensione chiesta dà `.native(image)`; `stopped`/`closed` → `.nothing(.stopped/.closed)`; `finished` con immagine di altra dimensione → `.nothing(.wrongSize)`, illeggibile → `.nothing(.unreadable)`, senza `previous` → `.nothing(.noPicture)`.
  - `PFState.customServer: Bool?` (`@Published`, impostato da `apply(context:)` con `context.customServer`); `PFState.send(contribute:)` con `customServer != true` imposta `error = text(.needsServer)` e non chiama `contribute`.
  - Chiavi `Strings`: `needsServer`, `resultNative`; testi: EN `needsServer` = «Pano 360 F3 Seamless needs DT Hub's own server (Preferences › Draw Things: use the included server).», IT = «Pano 360 F3 Seamless ha bisogno del server di DT Hub (Preferenze › Draw Things: usa il server incluso in DT Hub).»; `resultNative` EN «Pano 360 F3 Seamless · seamless in one pass», IT «Pano 360 F3 Seamless · giunzione chiusa in un passo»; `pipelineName` EN «Pano 360 F3 · Seamless», IT uguale.

- [ ] **Step 1: Riscrivi i test della sessione (devono fallire)**

In `PFSessionTests.swift` sostituisci i test che toccano il secondo passo di `.generate` con:
`passCount_isOne_forGenerate` (`generate(...).passCount == 1`), `firstPass_carriesSeamlessLeftRight` (`pass["seamless"] as? String == "leftRight"` e, sullo stesso dizionario, i valori già verificati: preset `PANO F3`, moodboard, size, prompt `starting from <image 1>, <image 2>. foggy`), `secondPass_isDone_forGenerate` (`session.next(index: 2, previous: picture(256, 128))["done"] as? Bool == true`), `estimate_carriesSeamless_onlyForGenerate` (generate: `"seamless" == "leftRight"`, `preset == "PANO F3"`; seamOnly: nessuna chiave `seamless`), `end_finished_returnsNative` (dopo `next(index: 1…)`, `end(reason: "finished", previous: picture(256, 128))` è `.native` con immagine 256×128), `end_stopped_isNothing` (`.nothing(.stopped)`), `end_wrongSize_isNothing` (`previous: picture(200, 100)` → `.nothing(.wrongSize)`), `end_noPrevious_isNothing` (`.nothing(.noPicture)`), `end_unreadable_isNothing` (file mancante → `.nothing(.unreadable)`). I test di `.seamOnly` restano com'erano.

- [ ] **Step 2: Esegui e verifica che falliscano**

Run: `cd Plugins/Panorama360F3Seamless && swift test --filter PFSessionTests 2>&1 | tail -20`
Expected: FAIL (`.native` non esiste, `passCount` vale 2).

- [ ] **Step 3: Implementa nella sessione**

In `PFSession.swift`: aggiungi `case native(CGImage)` a `PFOutcome`; `passCount` → `.generate: 1`; `estimate()` per `.generate` aggiunge `"seamless": "leftRight"`; in `firstPass` il dizionario aggiunge `"seamless": "leftRight"`; in `next` il ramo `.generate` con `index == 2` ritorna `done` (rimuovi il codice del secondo passo per `.generate`); in `end` il ramo `.generate` usa `Self.load` su `previous.path` e confronta `previous.width/height` con `size` (come i controlli di `merged`); il ritorno «raw» di oggi (`panorama`, `given == 1`) sparisce per `.generate`; `failure(previous:)` resta per `.seamOnly`.

- [ ] **Step 4: Test dello stato e del gate server (falliscono)**

In `PFStateSendTests.swift`: nel helper di contesto aggiungi `"customServer":true`; nuovi test `send_withoutCustomServer_refusesAndDoesNotContribute` (contesto senza la chiave e con `false`: `state.error == state.text(.needsServer)`, nessuna chiamata a `contribute`), `send_proposesOnePass` (il corpo `["pipeline": …]` ha `guided == true`, `passes == 1`, `estimate.seamless == "leftRight"`, `name` che termina con «Seamless»), `sessionEnded_native_sendsResultWithNativeDescription` (il `result.description` del corpo vale `text(.resultNative)`). In `PFToolsTests.swift`: `make_panorama` risponde `"passes": 1`; con server non custom fallisce con il testo `needsServer`; `get_status`/dichiarazioni: la descrizione di `make_panorama` non dice più «two passes» e il budget dichiarato è `["make_panorama": 1, "fix_seam": 1]`.

- [ ] **Step 5: Implementa stato, strumenti e stringhe**

`PFState.swift`: proprietà `customServer: Bool?`; in `apply(context:)` `customServer = context.customServer`. `PFStateSend.swift`: all'inizio di `send(contribute:)` il gate, e in `sessionEnded` il caso `.native(let image)` scrive il risultato con descrizione `text(.resultNative)` (il ramo `.panorama(_, corrected:)` resta per `.seamOnly`). `PFTools.swift`: righe di `make_panorama` (descrizione, messaggio `confirm_large` «one pass» invece di «two passes, the second on a square…», `"passes": 1`, mappa dei budget a riga ~174 e testo «Each pass is one image…» → «One image for the budget»). `Strings.swift`: le due chiavi nuove in en e it, e `pipelineName`.

- [ ] **Step 6: Esegui tutta la suite della copia**

Run: `cd Plugins/Panorama360F3Seamless && swift test 2>&1 | tail -15`
Expected: tutti i test passano; `Fix the seam` (PFSeam*, PFStateViewer) invariato.

---

### Task 3: Copia rinominata di Panorama 360

**Files:**
- Create: `Plugins/Panorama360Seamless/**` (copia di `Plugins/Panorama360`)

**Interfaces:**
- Consumes: niente da Task 2.
- Produces: pacchetto `Panorama360Seamless` con i test copiati verdi e il comportamento di oggi; tipi `PS*` invariati.

- [ ] **Step 1: Copia**

Run: `cd "/Users/existenz/Software developement/DT Hub" && rsync -a --exclude .build --exclude .swiftpm Plugins/Panorama360/ Plugins/Panorama360Seamless/ && mv Plugins/Panorama360Seamless/Sources/Panorama360 Plugins/Panorama360Seamless/Sources/Panorama360Seamless && mv Plugins/Panorama360Seamless/Tests/Panorama360Tests Plugins/Panorama360Seamless/Tests/Panorama360SeamlessTests`
Expected: il symlink `Shared` dentro `Sources/Panorama360Seamless` si risolve (`ls` su di esso elenca file).

- [ ] **Step 2: Rinomina**

Nella cartella della copia: `perl -pi -e 's/Panorama360(?!Seamless|F3)/Panorama360Seamless/g; s/panorama360(?!seamless|f3)/panorama360seamless/g; s/panorama-360(?!-seamless|-f3)/panorama-360-seamless/g'` su sorgenti Swift, test, `Package.swift`, `Scripts/*`. Poi a mano il `DTHubManifest`: `name: "Panorama 360 Seamless", version: "0.1"`. Il nome del file `panorama-360.png` (`PSSender.startImageName`) cambia con la regola: va bene, i test lo leggono da `PSSender`. Controlla che `PanoramaShared` e i nomi dei preset (`PAN · 360 ERP`, `PAN · 360 ERP Fast`) non siano cambiati.
Expected: `grep -rn "Panorama360\b" Plugins/Panorama360Seamless --include=*.swift --include=Package.swift` non trova nulla; `PSPrompt.folderName == "panorama-360-seamless"`.

- [ ] **Step 3: Test di identità**

In `PluginTests.swift` della copia: `identityDoesNotCollideWithTheOriginal` (id `com.exiztenz.dthub.panorama360seamless`, name «Panorama 360 Seamless», version `0.1`, families `["flux2_9b", "flux2_4b"]`, `PSPrompt.folderName == "panorama-360-seamless"`, `PSPresets.normalName == "PAN · 360 ERP"`).

- [ ] **Step 4: Esegui test e build**

Run: `cd Plugins/Panorama360Seamless && swift test 2>&1 | tail -15 && Scripts/build.sh "$TMPDIR/pano" && ls "$TMPDIR/pano"`
Expected: i test passano; compare `Panorama360Seamless.dthubplugin`.

---

### Task 4: Panorama 360 Seamless — «Send to Generation» come pipeline seamless

**Files:**
- Modify: `Plugins/Panorama360Seamless/Sources/Panorama360Seamless/PSSender.swift`, `PSState.swift`, `PSTools.swift`, `Strings.swift`
- Test: `Tests/Panorama360SeamlessTests/PSSenderTests.swift`, `PSToolsTests.swift`

**Interfaces:**
- Consumes: Task 3.
- Produces:
  - `PSSender.pipelineBody(startImage: URL, description: String, mode: PanoMode) -> [String: Any]` che restituisce `["pipeline": ["name": String, "steps": [[String: Any]]]]`; un solo passo con chiavi `title` («Panorama»), `preset` (come `body`), `startImage` (`["path", "name"]` con `PSSender.startImageName`), `size` (`["width": 2048, "height": 1024]`), `strength` `1.0`, `fields` (`["prompt": descrizione tagliata]`, anche vuota), `seamless` `"leftRight"`. `PSSender.pipelineName` = «Panorama 360 · Seamless» (en e it, in `Strings` come chiave `seamlessPipelineName`).
  - `PSState.customServer: Bool?` impostato da `apply(context:)`; `PSState.send(contribute:)` con `customServer != true` → `error = text(.needsServer)`, `hasSent == false`, nessuna `contribute`. Chiave `needsServer`: EN «Panorama 360 Seamless needs DT Hub's own server (Preferences › Draw Things: use the included server).», IT «Panorama 360 Seamless ha bisogno del server di DT Hub (Preferenze › Draw Things: usa il server incluso in DT Hub).»
  - `PSState.send` contribuisce `PSSender.pipelineBody(...)` al posto di `PSSender.body(...)`; il file della tela si scrive sempre con lo stesso nome `panorama-360-seamless.png` in `tempFolder` (si sovrascrive).
  - `send_panorama` (MCP) risponde con `"pipeline": name`, `"seamless": "leftRight"` e `"next"` che dice di usare `run_pipeline` (non `run`).

- [ ] **Step 1: Scrivi i test (falliscono)**

In `PSSenderTests.swift` sostituisci i test sul corpo con preset con: `pipelineBodyHasOneSeamlessStep` (un passo; `seamless == "leftRight"`; `startImage.name == PSSender.startImageName`; `size` 2048×1024; `strength == 1`), `pipelineBodyNamesThePresetForTheMode` (normal → `PAN · 360 ERP`, fast → `PAN · 360 ERP Fast`), `thePromptIsOnlyTheDescriptionAndEmptyIsKept` (descrizione `"  a quiet harbour at dawn \n"` → `"a quiet harbour at dawn"`; descrizione vuota → `fields["prompt"] as? String == ""` presente), `pipelineNameEndsWithSeamless`. Nuovi test sullo stato con `Capture` esistente: `sendWithoutCustomServerRefuses` (contesto senza `customServer` e con `false`: `capture.bodies.isEmpty`, `state.error == state.text(.needsServer)`, `!state.hasSent`), `sendContributesThePipeline` (contesto con `"customServer":true`; `capture.bodies.count == 1`, `bodies[0]["pipeline"]` esiste e `bodies[0]["preset"] == nil`), `secondSendReplacesCanvas` (due `send` dopo aver cambiato il colore dell'adesivo: due corpi, stesso path, il file letto ha i pixel nuovi). L'helper `readyState()` mette `"customServer":true` nel contesto.

- [ ] **Step 2: Esegui e verifica che falliscano**

Run: `cd Plugins/Panorama360Seamless && swift test --filter PSSenderTests 2>&1 | tail -15`
Expected: FAIL (`pipelineBody` non esiste).

- [ ] **Step 3: Implementa**

`PSSender.swift`: aggiungi `pipelineBody` (e lascia `body` se i test di Cutout lo usano; se non è più usato, eliminalo insieme ai suoi test). `PSState.swift`: `customServer` e `apply(context:)`. Nel `send(contribute:)` (in `PSSender.swift`, estensione di `PSState`): gate server prima di tutto, nome file fisso, `contribute(PSSender.pipelineBody(...))`. `Strings.swift`: `needsServer`, `seamlessPipelineName`, e il testo di `sendDone` (o equivalente) «Ready: press RUN in DT Hub» che ora dice che la pipeline è sul tasto Run, in en e it. Aggiorna anche `PSState.warning` solo se serve a non mostrare l'avviso «non Base» doppio.

- [ ] **Step 4: Test degli strumenti (falliscono, poi passano)**

In `PSToolsTests.swift`: `send_panorama_proposesPipeline` (contesto con server custom: risposta con `sent: true`, `pipeline` e `seamless == "leftRight"`; `next` contiene `run_pipeline`), `send_panorama_withoutCustomServerFails` (errore con il testo `needsServer`). Implementa in `PSTools.send` e aggiorna la descrizione dello strumento e il testo a riga ~186 («put the canvas in the Generation tab» → «proposes the pipeline «Panorama 360 · Seamless»; the app's run_pipeline makes the panorama»).

- [ ] **Step 5: Esegui tutta la suite**

Run: `cd Plugins/Panorama360Seamless && swift test 2>&1 | tail -15`
Expected: tutti i test passano; «Fix the seam», Cutout e coda restano verdi.

---

### Task 5: README, tabella, build finale e prova nell'app

**Files:**
- Create/replace: `Plugins/Panorama360F3Seamless/README.md`, `Plugins/Panorama360Seamless/README.md`
- Modify: `Plugins/README.md`

- [ ] **Step 1: Scrivi i due README**

Brevi (non copiare quelli lunghi): una riga «**Experimental**», cosa cambia rispetto all'originale (una sola passata con `seamless: leftRight`; per Panorama 360, il tasto propone la pipeline «Panorama 360 · Seamless» e si preme Run), «Fix the seam» come ripiego, requisiti (server di DT Hub, `customServer`), limiti (decode intero: panorami grandi possono non entrare in memoria; la LoRA non è addestrata con il RoPE periodico), che i preset sono quelli dell'originale, come provare (`Scripts/build.sh "$TMPDIR/pano"`, poi Preferenze › Plug-in › Aggiungi), come confrontare (`check_seam` di Seamless Pattern su un `result_id`) e che non ci sono link di download.

- [ ] **Step 2: Riga in `Plugins/README.md`**

Dopo la riga di Pano 360 F3 aggiungi una riga per ciascuna copia, marcata `(experimental, not released)`, senza link di download e senza toccare il conteggio «Seventeen».

- [ ] **Step 3: Test e build di entrambe**

Run: `for p in Panorama360F3Seamless Panorama360Seamless; do (cd Plugins/$p && swift test 2>&1 | tail -3 && Scripts/build.sh "$TMPDIR/pano"); done`
Expected: due suite verdi e due `.dthubplugin` in `$TMPDIR/pano`.

- [ ] **Step 4: Prova a mano (non automatizzabile)**

Aggiungi i due bundle in DT Hub (Preferenze › Plug-in › Aggiungi), riavvia, scegli FLUX.3 [klein] e prova Pano F3 Seamless con una o due immagini nel Moodboard: Run deve mostrare «Pano 360 F3 · Seamless», un solo passo. Poi FLUX.2 [klein] 9B Base e Panorama 360 Seamless. Su 3-5 seed per plug-in: `check_seam` (Seamless Pattern) sul risultato e il Viewer sferico a occhio. Riporta all'utente PASS/WARN/FAIL e se le LoRA 360 reggono il RoPE periodico.

- [ ] **Step 5: Chiusura**

Mostra `git status` e chiedi all'utente se vuole il commit sul ramo `pano-seamless` (non committare prima).
