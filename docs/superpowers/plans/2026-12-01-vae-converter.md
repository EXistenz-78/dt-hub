# Scheda VAE in Model Converter: piano di implementazione

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** convertire un VAE `safetensors` (MiniMax H3 Image o Qwen Image 2.1) in un `ckpt` che la scheda Modelli di
DT Hub può scegliere.

**Architecture:** il lavoro di conversione sta nello strumento `ModelConverter` del motore (H3 c'è già, Qwen 2.1 si
aggiunge); Model Converter controlla il file, lancia lo strumento in una cartella di lavoro e sposta il risultato nella
cartella dei modelli.

**Tech Stack:** Swift, SwiftUI, Swift Testing / XCTest secondo il repository, motore Draw Things (NNC).

**Spec:** [docs/superpowers/specs/2026-12-01-scheda-modelli-design.md](../specs/2026-12-01-scheda-modelli-design.md),
sezione «Model Converter».

Percorsi: `APP` = `/Users/existenz/Software developement/Fibo Converter` (ramo `main`);
`FORK` = `/Users/existenz/Software developement/DT Hub/Developer-krea2/fork-ming-layer` (ramo `seedvr2-tiled-encode`).

## Global Constraints

- Risultato: `<nome>_vae_f16.ckpt` nella cartella dei modelli. `custom.json` non si tocca. Mai sovrascrivere un file.
- Famiglie: solo **MiniMax H3 Image** e **Qwen Image 2.1**.
- I file di origine non si modificano; i VAE originali della cartella dei modelli si leggono soltanto.
- In `FORK` si lavora su un ramo nuovo `qwen21-vae-converter`; `Package.resolved` (già modificato) non si include.
- Il server di DT Hub non cambia.
- Testi dell'app in inglese, come le altre schede.
- **Nessuna generazione se ci sono Run in corso o la coda lavora; chiedere prima.**

## Review Focus

1. Famiglia scelta sbagliata (file H3 come Qwen o viceversa), file non VAE o troncato: rifiutato prima di convertire,
   con una frase che dice perché (test, Task 3).
2. Nome già usato, o che coincide con un VAE ufficiale: rifiutato, niente viene sovrascritto (test, Task 3).
3. Nome con spazi, maiuscole, accenti o barre: diventa un nome di file sicuro (test, Task 3).
4. Conversione interrotta o fallita: nessun file parziale nella cartella dei modelli (test, Task 3).
5. Un peso mancante o di forma diversa nel file Qwen: errore che lo nomina, nessun file scritto (Task 1).

---

### Task 1: la conversione Qwen Image 2.1 nel motore

**Files (FORK):**
- Modify: `Apps/ModelConverter/Converter.swift`

**Interfaces:**
- Produces: `ModelConverter -f <file> -n <nome> -o <cartella> --qwen-image-2-1-vae` scrive
  `<nome pulito>_f16.ckpt` con le tabelle `__encoder__[…]` e `__decoder__[…]` (226 tensori).

Corrispondenza dei nomi (file → motore; `{w,b}` = `weight`, `bias`):

| File | Motore |
|---|---|
| `encoder.conv1` | `encoder_conv_in` |
| `encoder.head.0.gamma`, `encoder.head.2` | `encoder_norm_out`, `encoder_conv_out` |
| `conv1`, `conv2` | `quant_conv` (encoder), `post_quant_conv` (decoder) |
| `decoder.conv1` | `decoder_conv_in` |
| `decoder.head.0.gamma`, `decoder.head.2` | `decoder_norm_out`, `decoder_conv_out` |
| `{e,d}.middle.0`, `middle.2` `residual.{0.gamma,2,3.gamma,6}` | `{…}_mid_block_resnets_{0,1}_{norm1,conv1,norm2,conv2}` |
| `{e,d}.middle.1.{norm.gamma,to_qkv,proj}` | `{…}_mid_block_attentions_0_{norm,to_qkv,proj}` |
| `encoder.downsamples.i.downsamples.j.residual.…`, j < 2 | `encoder_down_blocks_i_resnets_j_…` |
| `decoder.upsamples.i.upsamples.j.residual.…`, j < 3 | `decoder_up_blocks_i_resnets_j_…` |
| `….j.shortcut` | `…_resnets_j_conv_shortcut` |
| `….resample.1` (ultimo j del blocco) | `…_downsampler_resample_1` / `…_upsampler_resample_1` |
| `….time_conv` (12 tensori) | non si scrive (solo video) |

Forme: le convoluzioni `[out, in, 1, k, k]` diventano `[out, in, k, k]`; ogni `gamma` diventa `[1, C, 1, 1]`.
Nomi delle tabelle come in `convertMingVAE`: `__encoder__[t-<nome>-0-<0 peso | 1 bias>]`.

- [ ] **Step 1:** ramo `qwen21-vae-converter`; aggiungere il flag e `convertQwenImage2_1VAE()` accanto a
  `convertMingVAE()`. Alla fine controlla: ogni peso del file usato salvo i `time_conv`, 226 scritti; un peso mancante
  o in più è un errore che lo nomina e il file parziale si cancella.
- [ ] **Step 2:** `swift build -c release --product ModelConverter` → `Build complete`.
- [ ] **Step 3:** convertire `texture_fix_vae_for_qwen_image_2.1_bf16.safetensors` in una cartella temporanea.
  Atteso: 226 tensori scritti, 12 non usati (tutti `time_conv`).
- [ ] **Step 4:** commit `ModelConverter: Qwen Image 2.1 VAE from its original safetensors`.

### Task 2: i due VAE controllati contro gli ufficiali

**Files:** nessuno nel repository (un piccolo programma di confronto nello scratchpad).

- [ ] **Step 1:** convertire anche `ostris_h3_image_vae_fp16.safetensors` con `--h3-image-vae` nella cartella
  temporanea.
- [ ] **Step 2:** confrontare, tensore per tensore, i due risultati con `qwen_image_2.1_vae_f16.ckpt` e
  `minimax_h3_image_vae_f16.ckpt`: stessi nomi, stesse forme, e per ciascuno la differenza relativa. Atteso: elenco dei
  nomi identico; molti tensori uguali o quasi (le parti non riaddestrate, probabilmente l'encoder) e nessuno scorrelato
  come lo sarebbe un peso messo nel posto sbagliato (correlazione > 0,9 dove la forma ha più di 100 valori).
  Un tensore scorrelato = corrispondenza sbagliata: fermarsi, superpowers:systematic-debugging.

### Task 3: la scheda VAE

**Files (APP):**
- Create: `Sources/FiboCore/VAEConversion.swift`, `Sources/FiboConverter/VAEView.swift`
- Modify: `Sources/FiboConverter/ContentView.swift`, `Scripts/build-app.sh` (versione 1.5, ricostruisce gli strumenti)
- Test: `Tests/FiboCoreTests/VAEConversionTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `enum VAEFamily: CaseIterable { case h3Image, qwenImage21 }` (`flag`: `--h3-image-vae`, `--qwen-image-2-1-vae`)
  - `VAEConversion.fileName(for name: String) -> String?` → `<pulito>_vae_f16.ckpt` (minuscole, `a–z 0–9 . - _`, il
    resto `_`; un `_vae` o `_vae_f16.ckpt` già scritto non si ripete; nil se non resta niente)
  - `VAEConversion.problem(input: URL, family:, name:, models: URL) -> String?`
  - `struct VAEJob { input; name; family; models; work; helpers }`, `VAEConversion.steps(_:) -> [WorkStep]`

- [ ] **Step 1: test** (file finti con la sola intestazione safetensors, strumento finto come negli altri test):
  nomi (`"Texture Fix/è"` → `texture_fix___vae_f16.ckpt`, `"x_vae"` → `x_vae_f16.ckpt`, `"  "` → nil); problemi:
  famiglia sbagliata nei due versi, file non safetensors, file inesistente, nome di un file già presente, nome di un VAE
  ufficiale (`minimax_h3_image`, `qwen_image_2.1`) anche se assente; passi: lo strumento riceve il flag giusto e la
  cartella di lavoro, il `.ckpt` (e l'eventuale `-tensordata`) arriva col nome scelto, un fallimento non lascia nulla
  nella cartella dei modelli.
- [ ] **Step 2:** rossi. **Step 3:** implementare. Riconoscimento: H3 ha `decoder.register_tokens` ed
  `encoder.down.0.block.0.norm1.weight`; Qwen 2.1 ha `decoder.upsamples.0.upsamples.0.residual.2.weight` e
  `conv2.weight` di forma `[64, 64, 1, 1, 1]`. La vista segue `H3View`: nota sulla licenza del VAE scelto (quella del
  modello d'origine), file, famiglia, nome (proposto dal nome del file), cartella dei modelli, `RunBox`; alla fine dice
  di aggiornare il catalogo in DT Hub.
- [ ] **Step 4:** `swift test` verde; `Scripts/build-app.sh` → `Built build/Model Converter.app`.
- [ ] **Step 5:** commit `VAE tab: converts a MiniMax H3 Image or Qwen Image 2.1 VAE`.

### Task 4: conversioni vere, prova delle immagini, documenti

**Files (APP):** `Third-party/*.patch`, `NOTICE.md`, `README.md`; in DT Hub: la spec e il piano di revisione.

- [ ] **Step 1:** con l'app costruita convertire i due VAE nella cartella dei modelli
  (`ostris_h3_image`, `texture_fix_qwen_image_2.1`).
- [ ] **Step 2:** controllare Run e coda e **chiedere all'utente**; poi per ciascun modello due generazioni piccole con
  lo stesso seed, VAE originale e VAE convertito, con un programma di prova sul server acceso (come per l'encoder).
  Atteso: immagini corrette e vicine, con differenze di resa; colori sbagliati, rumore o blocchi = conversione errata.
- [ ] **Step 3:** esportare in `Third-party/` le patch del motore che mancano rispetto a `NOTICE.md` (`git format-patch`,
  numerate di seguito), aggiornare `NOTICE.md` e `README.md` (scheda VAE, 1.5).
- [ ] **Step 4:** commit `Docs: the VAE tab and the engine patches`; in DT Hub segnare l'intervento E concluso.
