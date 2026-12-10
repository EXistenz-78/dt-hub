# Magic prompt di Ideogram in «Migliora prompt» Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Con un modello `ideogram_4`, «Migliora prompt» scrive il caption JSON agganciando al volo la LoRA magic-prompt al Qwen3-VL già in uso.

**Architecture:** `LanguageModelProfile` riconosce la sottocartella `magic_prompt_lora/`; funzioni pure in HubCore costruiscono le due richieste e ripuliscono il JSON; il servizio LLM riceve una sola chiamata «con adattatore» (aggancia, due domande, stacca); `LanguageModelManager` serializza le richieste così nessun'altra usa il modello con la LoRA.

**Tech Stack:** Swift 6.2, Swift Testing, mlx-swift-lm (`LoRALinear.from`, `LoRALayer.reverted()`), SwiftUI.

**Spec:** `docs/superpowers/specs/2026-12-10-magic-prompt-ideogram-design.md`

## Global Constraints

- Repo: DT Hub, branch `ideogram-magic-prompt` da `main`. Niente push, release o modifiche a `/Applications`.
- Famiglia: esattamente `ideogram_4`. Sottocartella: esattamente `magic_prompt_lora`.
- Chiavi di `system_prompts.json`: `text_to_image_brief`, `text_to_image_caption`, ognuna un oggetto con `text`.
- Campionamento predefinito: temperatura 0,7, top_p 0,8, top_k 20, massimo 4096 token.
- Turno utente di entrambe le richieste: `Aspect ratio: L:A\nPrompt: <testo>`.
- Pesi della LoRA in bfloat16; scala `lora_alpha / r` letta da `adapter_config.json`.
- Nota in italiano, testuale: «Il magic prompt di Ideogram usa solo il testo: le immagini non sono state inviate.»
- Non cambiare la scelta dell'LLM (`LanguageModelRouter`), `describe`, le richieste dei plug-in, `AppAgentHost.findSpecialistLLM`.
- Solo `LLMBridge` importa MLX.

## Review Focus

1. Riconoscere la cartella non deve leggere in memoria `adapter_model.safetensors` (1,7 GB): solo controllarne l'esistenza (Task 1).
2. RUN premuto tra le due richieste: la seconda non parte, la LoRA si stacca, il testo resta (Task 2 e 4).
3. Una richiesta di un plug-in durante l'operazione aspetta e non cambia modello a metà (Task 2).
4. Risposta troncata o con recinti ```` ``` ````: i recinti si tolgono, il JSON troncato è un errore (Task 1).
5. LoRA per un altro modello: nessun livello viene sostituito e il modello resta usabile (Task 4).

---

### Task 1: Riconoscere la LoRA e preparare testi e JSON

**Files:**
- Modify: `Packages/Sources/HubCore/Language/LanguageModelProfile.swift`
- Create: `Packages/Sources/HubCore/PromptAssist/IdeogramMagicPrompt.swift`
- Modify: `Packages/Sources/HubCore/PromptAssist/PromptBrief.swift` (`withoutThinking`, `withoutFences`: da `private` a interne)
- Test: `Packages/Tests/HubCoreTests/IdeogramMagicPromptTests.swift`

**Interfaces:**
- Produces:
  - `LanguageModelProfile.MagicPrompt: Equatable, Sendable { adapter: URL; briefSystem: String; captionSystem: String; temperature: Double = 0.7; topP: Double = 0.8; topK: Int = 20; maxTokens: Int = 4096 }`
  - `LanguageModelProfile.magicPrompt: MagicPrompt?` (anche parametro `magicPrompt:` dell'`init`, default nil)
  - `LanguageModelProfile.load(folder:read:exists:)` con `exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }`
  - `enum IdeogramMagicPrompt { static let family = "ideogram_4"; static func userTurn(ratio: String, prompt: String) -> String; static func brief(from answer: String) -> String?; static func caption(from answer: String) -> String? }`

- [ ] **Step 1: Write the failing tests**

```swift
struct IdeogramMagicPromptTests {
  let folder = URL(fileURLWithPath: "/m/qwen", isDirectory: true)
  let prompts = #"{"text_to_image_brief":{"text":"BRIEF"},"text_to_image_caption":{"text":"CAPTION"}}"#

  func load(_ files: [String: String], present: [String]) -> (LanguageModelProfile, read: [String]) {
    var read: [String] = []
    let profile = LanguageModelProfile.load(
      folder: folder,
      read: { url in read.append(url.lastPathComponent)
        return files.first { url.path.hasSuffix($0.key) }.map { Data($0.value.utf8) } },
      exists: { url in present.contains { url.path.hasSuffix($0) } })
    return (profile, read)
  }

  @Test func findsTheAdapterWithoutReadingItsWeights() {
    let (profile, read) = load(
      ["magic_prompt_lora/system_prompts.json": prompts, "magic_prompt_lora/adapter_config.json": #"{"r":128,"lora_alpha":32}"#],
      present: ["magic_prompt_lora/adapter_model.safetensors"])
    let magic = profile.magicPrompt
    #expect(magic?.adapter.path == "/m/qwen/magic_prompt_lora")
    #expect(magic?.briefSystem == "BRIEF" && magic?.captionSystem == "CAPTION")
    #expect(magic?.temperature == 0.7 && magic?.topP == 0.8 && magic?.topK == 20 && magic?.maxTokens == 4096)
    #expect(!read.contains("adapter_model.safetensors"))
    #expect(profile.pup == nil)
  }

  @Test(arguments: ["weights", "config", "prompts", "brokenPrompts"])
  func anIncompleteFolderCountsAsMissing(_ missing: String) {
    var files = ["magic_prompt_lora/system_prompts.json": prompts, "magic_prompt_lora/adapter_config.json": #"{"r":128,"lora_alpha":32}"#]
    var present = ["magic_prompt_lora/adapter_model.safetensors"]
    if missing == "weights" { present = [] }
    if missing == "config" { files["magic_prompt_lora/adapter_config.json"] = nil }
    if missing == "prompts" { files["magic_prompt_lora/system_prompts.json"] = nil }
    if missing == "brokenPrompts" { files["magic_prompt_lora/system_prompts.json"] = #"{"text_to_image_brief":{"text":"B"}}"# }
    #expect(load(files, present: present).0.magicPrompt == nil)
  }

  @Test func theFoldersSamplingValuesWin() {
    let (profile, _) = load(
      ["magic_prompt_lora/system_prompts.json": prompts, "magic_prompt_lora/adapter_config.json": #"{"r":128,"lora_alpha":32}"#,
       "magic_prompt_lora/generation_config.json": #"{"temperature":0.3,"top_p":0.5,"top_k":5}"#],
      present: ["magic_prompt_lora/adapter_model.safetensors"])
    #expect(profile.magicPrompt?.temperature == 0.3 && profile.magicPrompt?.topP == 0.5 && profile.magicPrompt?.topK == 5)
  }

  @Test func theUserTurnAndTheBrief() {
    #expect(IdeogramMagicPrompt.userTurn(ratio: "7:4", prompt: "gatto") == "Aspect ratio: 7:4\nPrompt: gatto")
    #expect(IdeogramMagicPrompt.brief(from: "```json\n{\"aspect_ratio\":\"1:1\",\"prompt\":\"a cat\"}\n```") == "a cat")
    #expect(IdeogramMagicPrompt.brief(from: #"{"aspect_ratio":"1:1"}"#) == nil)
    #expect(IdeogramMagicPrompt.brief(from: "a cat") == nil)
  }

  @Test func theCaptionIsCleanedAndOrdered() {
    let answer = #"{"compositional_deconstruction":{"elements":[{"desc":"a/b \"q\"","bbox":[1,2,3,4],"text":"HI","type":"text"},{"desc":"città","type":"obj"}],"background":"bg"},"aspect_ratio":"1:1","extra":1,"high_level_description":"h"}"#
    #expect(IdeogramMagicPrompt.caption(from: answer)
      == #"{"high_level_description":"h","compositional_deconstruction":{"background":"bg","elements":[{"type":"text","text":"HI","desc":"a/b \"q\""},{"type":"obj","desc":"città"}]}}"#)
  }

  @Test(arguments: [
    "", "a nice prompt", #"{"high_level_description":"h"}"#,
    #"{"high_level_description":"h","compositional_deconstruction":{"background":"b","elements":[{"type":"obj"}]}}"#,
    #"{"high_level_description":"h","compositional_deconstruction":{"background":"b","elements":[{"type":"obj","desc":"d"}"#,
  ])
  func anAnswerThatIsNotACaptionIsNothing(_ answer: String) {
    #expect(IdeogramMagicPrompt.caption(from: answer) == nil)
  }
}
```

- [ ] **Step 2: Run to verify they fail** — `cd Packages && swift test --filter IdeogramMagicPromptTests`. Expected: errori di compilazione, `magicPrompt` e `IdeogramMagicPrompt` non esistono.

- [ ] **Step 3: Implement.** In `load`, leggere con `read` solo i tre JSON sotto `magic_prompt_lora/`; il peso solo con `exists`. `adapter_config.json` vale se ha `r` e `lora_alpha` numerici. In `caption`, togliere pensiero e recinti, prendere dal primo `{` all'ultimo `}`, richiedere `high_level_description`, `compositional_deconstruction.background` ed `elements` (ognuno con `type` e `desc` stringhe), poi riscrivere con l'ordine fisso sotto; le chiavi fuori elenco spariscono. Le foglie si scrivono con `JSONSerialization` (`.fragmentsAllowed`, `.withoutEscapingSlashes`).

  - radice: `high_level_description`, `style_description`, `compositional_deconstruction`
  - `style_description`: `aesthetics`, `lighting`, `photo`, `medium`, `art_style`, `color_palette`
  - `compositional_deconstruction`: `background`, `elements`
  - elemento: `type`, `text`, `desc`, `color_palette`

- [ ] **Step 4: Run** — stesso comando. Expected: PASS. Poi `swift test --filter "LanguageModelProfile|PromptAssistant|PromptExpander|PupBoxes"`: PASS.

- [ ] **Step 5: Commit** — `git add` dei quattro file, messaggio `Magic prompt di Ideogram: riconoscimento della LoRA e pulizia del JSON`.

---

### Task 2: La chiamata «con adattatore» e le richieste in fila

**Files:**
- Modify: `Packages/Sources/HubKit/Language/LanguageModel.swift`
- Create: `Packages/Sources/HubCore/Language/SerialGate.swift`
- Modify: `Packages/Sources/HubCore/Language/LanguageModelManager.swift`
- Test: `Packages/Tests/HubCoreTests/LanguageModelAdapterTests.swift`
- Modify: `Packages/Tests/HubCoreTests/LanguageModelTests.swift` (`FakeLanguageModelService`)

**Interfaces:**
- Produces:
  - HubKit: `public struct AdapterRequest: Equatable, Sendable { public var prompt: String; public var options: LanguageModelOptions }`
  - Requisito di `LanguageModelService`: `func respond(adapter: URL, first: AdapterRequest, then next: @escaping @Sendable (String) -> AdapterRequest?) async throws -> String?` — nil quando `next` rinuncia. Default in estensione: `throw LanguageModelError.loadFailed("This source cannot attach a LoRA.")` (LM Studio).
  - `LanguageModelManager.respond(adapter:first:then:model:) async throws(LanguageModelError) -> String?`

- [ ] **Step 1: Estendere il finto servizio**: `adapterRuns: [(URL, [String])]`, due risposte in sequenza `answers: [String]`, e un `Gate` opzionale che ferma l'esecuzione tra prima e seconda domanda. Poi scrivere i test, con l'helper `folder()` e il costruttore del manager già usati in `LanguageModelManagerTests` (modello `vision-model`):

```swift
@Test func loadsTheModelAndAsksBothQuestions()        // answers ["one","two"]: risultato "two"; loads == ["vision-model"]; adapterRuns[0].1 == [primo prompt, secondo prompt costruito da "one"]
@Test func givingUpAfterTheFirstAnswerIsNil()         // next restituisce nil: risultato nil, una sola domanda
@Test func anotherQuestionWaitsForTheAdapterToFinish() // run fermo sul Gate; parte respond(to: "plugin", model: textModel); finché il Gate è chiuso: questions è vuoto e loads == ["vision-model"]; aperto il Gate: entrambe finiscono e loads == ["vision-model","text-model"]
@Test func aWaitingQuestionGivesUpWhenRunFreesTheMemory() // run fermo, seconda richiesta in coda, unload(): la seconda lancia .interrupted e non ricarica il modello
@Test func theServerSourceCannotAttach()              // un servizio senza override lancia .loadFailed
```

- [ ] **Step 2: Run to verify they fail** — `swift test --filter LanguageModelAdapterTests`. Expected: non compila, `AdapterRequest` non esiste.

- [ ] **Step 3: Implement.** `SerialGate`: `@MainActor final class` FIFO con `func enter() async` e `func leave()` (continuazioni in coda). In `LanguageModelManager`, `ask` e il nuovo percorso condividono un unico corpo: controllo immagini, `asking`, ingresso nel cancello (solo backend `.folder`), `epoch` preso prima dell'attesa e confrontato dopo (diverso → `.interrupted`), `idleTask?.cancel()`, `ensureLoaded`, domanda, `scheduleIdleUnload`. `unload()` non passa dal cancello.

- [ ] **Step 4: Run** — `swift test --filter "LanguageModel"`. Expected: PASS, compresi i test esistenti del manager.

- [ ] **Step 5: Commit** — `Magic prompt: richiesta con adattatore e richieste all'LLM in fila`.

---

### Task 3: «Migliora prompt», nota e collegamento nell'app

**Files:**
- Modify: `Packages/Sources/HubCore/PromptAssist/PromptAssistant.swift`
- Modify: `App/Generation/GenerationController.swift` (init di `PromptAssistant`, `enhancePrompt()`)
- Modify: `App/Generation/Cards/PromptCard.swift`
- Modify: `App/Localizable.xcstrings`
- Test: `Packages/Tests/HubCoreTests/PromptAssistantMagicTests.swift`

**Interfaces:**
- Consumes: Task 1 (`profile.magicPrompt`, `IdeogramMagicPrompt`), Task 2 (`AdapterRequest`, `LanguageModelManager.respond(adapter:first:then:model:)`).
- Produces:
  - `PromptAssistant.RespondWithAdapter = @MainActor (URL, AdapterRequest, @escaping @Sendable (String) -> AdapterRequest?, LanguageModelDescriptor) async throws(LanguageModelError) -> String?`
  - `init(..., respondWithAdapter: RespondWithAdapter? = nil)`; nil → percorso di oggi
  - `enhance(_:family:images:canvas: (width: Int, height: Int)? = nil)`
  - `Note.magicPromptTextOnly`; chiave `prompt.assist.note.magicPromptTextOnly`

- [ ] **Step 1: Write the failing tests.** Un profilo con `magicPrompt`, un finto `respondWithAdapter` che registra `(adapter, first, second)` rispondendo prima `{"prompt":"a cat"}` poi un caption valido con `aspect_ratio`:

```swift
@Test func ideogramWritesTheCleanedCaption()
// enhance(PromptPair(prompt:"gatto", negative:"n"), family:"ideogram_4", canvas:(1344,768))
// first == AdapterRequest(prompt:"Aspect ratio: 7:4\nPrompt: gatto", options: LanguageModelOptions(system:"BRIEF", temperature:0.7, topP:0.8, topK:20, maxTokens:4096))
// second.prompt == "Aspect ratio: 7:4\nPrompt: a cat", second.options.system == "CAPTION"
// risultato == PromptPair(prompt: <caption senza aspect_ratio>, negative:"n"); undoOffer(current: risultato) == l'originale
@Test func noCanvasMeansASquare()                 // "Aspect ratio: 1:1"
@Test func picturesStayHomeAndTheNoteSaysSo()     // images non vuoto: note == .magicPromptTextOnly, nessun URL inviato
@Test func aBadBriefOrCaptionLeavesTheText()      // brief senza "prompt" → nil e failure .emptyAnswer; caption non JSON → idem
@Test func otherFamiliesAndPlainFoldersWorkAsBefore() // family "flux2" con magicPrompt, e "ideogram_4" senza: usato respond, mai respondWithAdapter
@Test func aModelErrorIsReported()                // .interrupted → failure == .model(.interrupted)
```

Ogni test scrive le asserzioni indicate nel commento.

- [ ] **Step 2: Run to verify they fail** — `swift test --filter PromptAssistantMagicTests`. Expected: non compila.

- [ ] **Step 3: Implement.** La scelta dell'LLM resta quella di `run` (compreso il ripiego senza immagini); solo dopo la scelta, se famiglia, `magicPrompt` e `respondWithAdapter` ci sono, si prende il percorso nuovo e la nota (con immagini) è `.magicPromptTextOnly`. Rapporto con `PromptBrief.reducedRatio`, ripiego `1:1`. Il risultato non passa da `PromptBrief.parse`.

- [ ] **Step 4: App.** `GenerationController` passa `respondWithAdapter` verso `languageModel` e `canvas: (parameters.width, parameters.height)`. `PromptCard` mostra la nota nuova accanto al ramo `.imagesNotSent`. In `Localizable.xcstrings`: en «Ideogram's magic prompt uses the text only: the images were not sent.», it il testo dei Global Constraints.

- [ ] **Step 5: Run** — `swift test --filter "PromptAssistant|PupBoxes|PromptExpander|Catalog"`: PASS. Poi `xcodebuild -project ../DTHub.xcodeproj -scheme DTHub -destination 'platform=macOS' build`: `BUILD SUCCEEDED`. (Il requisito di Task 4 ha già il default: l'app compila.)

- [ ] **Step 6: Commit** — `Magic prompt: Migliora prompt scrive il JSON per Ideogram`.

---

### Task 4: Agganciare e staccare la LoRA in MLX

**Files:**
- Create: `Packages/Sources/LLMBridge/LoRAAttachment.swift`
- Modify: `Packages/Sources/LLMBridge/MLXLanguageModelService.swift`
- Test: `Packages/Tests/LLMBridgeTests/LoRAAttachmentTests.swift`, `Packages/Tests/LLMBridgeTests/LiveMagicPromptTests.swift`

**Interfaces:**
- Consumes: Task 2 (requisito `respond(adapter:first:then:)`).
- Produces:
  - `enum LoRAAttachment { static func modulePath(forKey: String) -> String?; static func attach(folder: URL, to model: Module) throws -> Int; static func detach(from model: Module) }` (`attach` restituisce i livelli sostituiti)

- [ ] **Step 1: Write the failing tests** (senza Metal):

```swift
@Test func peftNamesBecomeModulePaths() {
  #expect(LoRAAttachment.modulePath(forKey: "base_model.model.model.visual.blocks.0.attn.qkv.lora_A.weight")
    == "vision_tower.blocks.0.attn.qkv")
  #expect(LoRAAttachment.modulePath(forKey: "base_model.model.model.language_model.layers.3.mlp.up_proj.lora_A.weight")
    == "language_model.model.layers.3.mlp.up_proj")
  #expect(LoRAAttachment.modulePath(forKey: "base_model.model.model.language_model.layers.3.mlp.up_proj.lora_B.weight") == nil)
  #expect(LoRAAttachment.modulePath(forKey: "lm_head.weight") == nil)
}
```

  Test dal vivo (`.enabled(if:)` su `DTHUB_LIVE_MAGIC_PROMPT`, cartella del Qwen con la LoRA): domanda di controllo a temperatura 0; `respond(adapter:first:then:)` con i due prompt di sistema letti da `magic_prompt_lora/system_prompts.json` (il target di test non importa HubCore) e «a golden retriever on a skateboard», risultato che contiene `compositional_deconstruction`; stessa domanda di controllo → risposta identica. Secondo test: una cartella temporanea con un `adapter_config.json` e un `adapter_model.safetensors` di un livello dalle dimensioni sbagliate → `.loadFailed`, e il modello risponde ancora. Terzo test: `respond(adapter:first:then:)` in un `Task`, dopo 3 secondi `unload()` → l'operazione lancia `.interrupted` e `next` non produce una seconda richiesta.

- [ ] **Step 2: Run to verify they fail** — `swift test --filter LoRAAttachmentTests`. Expected: non compila.

- [ ] **Step 3: Implement `attach`.** Prima si costruiscono tutte le sostituzioni e si controllano (ogni chiave `lora_A` ha il suo `lora_B`, il modulo esiste ed è `Linear`, le dimensioni tornano); al primo problema si lancia `LanguageModelError.loadFailed` col nome del livello, senza aver toccato il modello. Poi:

```swift
replacements.append((name, LoRALinear.from(linear: linear, rank: a.dim(0), scale: alpha / Float(rank))))
parameters.append((name + ".lora_a", a.T.asType(.bfloat16)))
parameters.append((name + ".lora_b", b.T.asType(.bfloat16)))
// dopo il ciclo
model.update(modules: ModuleChildren.unflattened(replacements))
try model.update(parameters: ModuleParameters.unflattened(parameters), verify: .noUnusedKeys)
eval(parameters.map(\.1))
model.invalidateCompiledTraces()
```

  `detach`: ogni `LoRALayer` di `namedModules()` torna con `reverted()`, poi `invalidateCompiledTraces()`.

- [ ] **Step 4: Implement nel servizio.** Dentro `container.perform` aggancia; prima domanda; se nel frattempo è arrivato `unload` (contatore) lancia `.interrupted`; seconda domanda; stacca in ogni uscita (anche errore e cancellazione); `MLX.Memory.clearCache()`. Le due domande riusano il corpo di `respond`, sul `container` catturato all'inizio. Un modello non di visione (`visionLoadError != nil` o LLM solo testo) lancia `.loadFailed`.

- [ ] **Step 5: Run** — `swift test --filter LoRAAttachmentTests`: PASS. Poi, copiata la LoRA (Task 5, passo 1):

```bash
TEST_RUNNER_DTHUB_LIVE_MAGIC_PROMPT=/Volumes/LLM-VLM/MLX/mlx-community/Qwen3-VL-8B-Instruct-4bit xcodebuild test -scheme DTHubPackages-Package -destination 'platform=macOS' -only-testing:LLMBridgeTests/LiveMagicPromptTests
```

  Expected: `TEST SUCCEEDED`, 368 livelli.

- [ ] **Step 6: Commit** — `Magic prompt: LoRA agganciata al volo al Qwen3-VL`.

---

### Task 5: Installare la LoRA e provare nell'app

- [ ] **Step 1:** `cp -R /Volumes/LLM-VLM/Ideogram-4.6-dev/magic_prompt_lora /Volumes/LLM-VLM/MLX/mlx-community/Qwen3-VL-8B-Instruct-4bit/` (prima di Task 4 passo 5). Verificare con `ls -l` che i quattro file ci siano.
- [ ] **Step 2:** Build Release: `xcodebuild -project DTHub.xcodeproj -scheme DTHub -configuration Release -destination 'platform=macOS' -derivedDataPath build/magic build`. Expected: `BUILD SUCCEEDED`.
- [ ] **Step 3:** Provare «Migliora prompt» con un modello Ideogram nella build appena fatta e misurare il tempo, senza sostituire l'app in `/Applications`; se serve chiudere l'app dell'utente, chiederlo.
- [ ] **Step 4:** Aggiungere al `README.md`, nella sezione dei modelli linguistici, poche righe: dove mettere `magic_prompt_lora`, cosa fa, licenza non commerciale di Ideogram. Commit `README: magic prompt di Ideogram`.
