# Panorama 360 Seamless e Pano 360 F3 Seamless — design (9 dicembre 2026)

> **10 dicembre 2026:** l'esperimento è riuscito. Il seamless è diventato la versione 2.0 di *Panorama 360* e di *Pano 360 F3*; le copie sono state rimosse.

Due plug-in **sperimentali** per DT Hub: copie di *Panorama 360* e di *Pano 360 F3* che fanno uscire il panorama
equirettangolare **già chiuso a sinistra e a destra**, con la stessa tecnica di *Seamless Pattern* (RoPE e VAE a toro, nel
server custom), senza il secondo passaggio di riparazione.

## Perché

Oggi la giunzione di un panorama si chiude dopo, con un secondo passo (Seamfix in Pano F3, banda verde in Panorama 360).
Il server sa già generare immagini che si avvolgono sulla larghezza: si vuole sapere se, applicato alle LoRA 360, il
panorama esce chiuso al primo colpo e con che qualità. È un esperimento: se non regge, si butta.

## Fonte

*Seamless Pattern* (`Plugins/SeamlessPattern`) e il server custom (`seamlessTile`, vedi `Server/README.md`). Il contratto dei
plug-in accetta `"seamless": "both" | "leftRight" | "upDown"` su un passo di pipeline, anche **guidata** (verificato:
`PipelineStep(object)` in `PluginContribution.swift` lo legge per ogni passo; `GenerationController` ricontrolla ogni passo con
`refusesSeamlessPass`). L'app non cambia.

## Obiettivi

1. **Pano 360 F3 Seamless**: una sola passata (la panorama), con `seamless: leftRight`. Niente Seamfix nel flusso normale.
2. **Panorama 360 Seamless**: "Send to Generation" propone una pipeline guidata di un passo (preset della modalità, tela verde
   come start image, 2048 × 1024, strength 1, descrizione come prompt) con `seamless: leftRight`.
3. In entrambi **«Fix the seam» resta** (come ripiego, scelta dell'utente), identico a oggi, **senza** `seamless`.
4. Il resto (Moodboard / tela con adesivi, Improve prompt, Viewer sferico, Cutout, strumenti MCP) funziona come negli originali.
5. Si può confrontare con gli originali tenendo installate entrambe le versioni.

## Non obiettivi

- Modificare i plug-in originali, l'app o il server (nessun cambio a `min_turns`, al VAE, al contratto).
- Seamless sull'asse verticale: i poli di una equirettangolare non si avvolgono. Solo `leftRight`.
- Coda (il «+» della barra laterale) per la nuova pipeline di Panorama 360 Seamless; pubblicare una release; commit nella
  release workflow. Mettere un controllo di giunzione dentro i plug-in.

## Anti-obiettivi

- Un panorama che **sembra** seamless ma non lo è senza avviso (server stock): il plug-in rifiuta di preparare e dice perché.
- Un RUN seamless "nascosto": il bottone Run deve mostrare il nome della pipeline («… · Seamless»).
- Toccare i dati o i preset degli originali.

## Vincoli

- Solo server custom di DT Hub; famiglie supportate dal server: FLUX.2 9B/4B (Panorama 360) e FLUX.3 5.6B (Pano F3): coincidono
  con quelle dei plug-in.
- Con il flag il server decodifica per intero e ignora il tiled decoding/diffusion: a 4096 px o più la memoria può non bastare
  (errore chiaro, mai un'immagine normale al posto).
- Dimensioni multiple di 16 (già multipli di 64 nei plug-in).
- Moduli Swift, classe `@objc` entry, id del manifest, cartelle dati e nomi degli strumenti MCP devono essere **diversi** da
  quelli degli originali, altrimenti i due plug-in si pestano.

## Approcci considerati (scelto: A)

- **A — Due copie separate** (scelto dall'utente): pacchetti nuovi che riusano `PanoramaShared` (symlink). Originali intatti,
  confronto affiancato, esperimento eliminabile cancellando la cartella. Costo: codice duplicato.
- **B — Interruttore dentro gli originali**: una sola base di codice, ma tocca plug-in pubblicati e raddoppia i rami da testare.
- **C — Solo Pano F3 ora, Panorama 360 poi**: più cauto, ma ritarda l'esperimento sul secondo.

## Decisioni

### Identità (mie scelte)

| | Panorama 360 Seamless | Pano 360 F3 Seamless |
| --- | --- | --- |
| Cartella / modulo | `Plugins/Panorama360Seamless` | `Plugins/Panorama360F3Seamless` |
| id manifest | `com.exiztenz.dthub.panorama360seamless` | `com.exiztenz.dthub.panorama360f3seamless` |
| Nome nella tab | Panorama 360 Seamless | Pano 360 F3 Seamless |
| Versione | 0.1 | 0.1 |
| Entry `@objc` | `Panorama360SeamlessEntry` | `Panorama360F3SeamlessEntry` |
| Dati (master prompt) | `Data/panorama-360-seamless/` | `Data/panorama-360-f3-seamless/` |
| Strumenti MCP | `plugin__panorama360seamless__*` | `plugin__panorama360f3seamless__*` |

Gli alias dei moduli del kit e del design system prendono nomi propri (`Panorama360SeamlessKit/Design`, …). Lo stato per
progetto è nella cartella del plug-in (per id): **non** condiviso con gli originali; le immagini si rimettono.

**Preset.** Le copie usano gli **stessi nomi di preset** degli originali (`PAN · 360 ERP`, `PAN · 360 ERP Fast`, `PANO F3`,
`PANO F3 Seamfix`) e li registrano come prima: l'app non tocca uno già presente, quindi chi ha gli originali condivide i preset
(e le modifiche fatte dall'utente), chi ha solo la copia li ottiene.

### Pano 360 F3 Seamless

- La sessione guidata `generate` ha **1 passo** invece di 2: il passo `Panorama` porta `"seamless": "leftRight"` oltre a preset,
  Moodboard e size. `passCount` e `estimate` valgono 1; l'estimate porta anch'esso `seamless` (così il contatore CU e il controllo
  del server vedono lo stesso passo).
- Alla fine il panorama del passo 1 va ai Risultati con la descrizione «seamless nativo».
- `fix_seam` / il bottone **Fix the seam** non cambiano (passo Seamfix da solo, senza `seamless`).
- `make_panorama` (MCP): 1 immagine di budget invece di 2.

### Panorama 360 Seamless

- «Send to Generation» (e `send_panorama` MCP) non scrive più nella tab Generazione: propone una **pipeline guidata di un passo**
  «Panorama · Seamless» (stesso meccanismo di *Fix the seam*, nuovo tipo di sessione accanto a `PSSeamSession`). Il passo ha
  preset (Normal/Fast), `startImage` = la tela (scritta in `tempFolder`), `size` 2048 × 1024, `strength` 1.0,
  `fields.prompt` = descrizione (anche vuota), `seamless: leftRight`. Premi Run come per Seamless Pattern; si può ripetere con
  un nuovo seed. A fine run il risultato resta quello normale dell'app (non serve montaggio).
- `send_panorama` continua a **non generare**; l'agente usa `run_pipeline`.
- Cutout, adesivi, queue di *Fix the seam* e il resto: invariati.
- Se `customServer` non è `true` nel contesto, il plug-in non prepara e mostra l'avviso (come Seamless Pattern).

### Prova

Criterio di riuscita: su una decina di seed per plug-in il panorama esce **senza** Fix the seam e `check_seam` di *Seamless
Pattern* (strumento MCP, su un `result_id`) dà PASS su left-right in quasi tutti; a occhio il contenuto non è peggiore
dell'originale con Fix. Se le LoRA reagiscono male al RoPE periodico (immagine degradata) l'esperimento si chiude e lo si scrive
nel README.

## Test

Ogni copia porta i test dell'originale adattati (`swift test` nella cartella), più:
- F3: la sessione `generate` dà un solo passo con `seamless == "leftRight"` e nessun passo Seamfix; `passCount == 1`; Fix the seam non porta `seamless`.
- Panorama 360: la sessione nuova dà un passo con start image, preset, size, strength, prompt e `seamless`; refuso se `customServer` è falso; `send_panorama` propone la pipeline e non scrive la tab.
- Build con `Scripts/build.sh` e prova a mano nell'app (preferenze › Plug-in › Aggiungi).

## Lasciato al costruttore

Il modo di copiare (cp senza `.build`, rinomine), i testi in italiano/inglese delle nuove stringhe (avviso server, nome
pipeline), i README delle due copie e una riga «sperimentale» nella tabella di `Plugins/README.md`, senza link di download.
