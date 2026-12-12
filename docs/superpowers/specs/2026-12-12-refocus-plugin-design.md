# Plug-in Refocus: messa a fuoco e profondità di campo da una sola immagine

Data: 2026-12-12. Stato: **bozza da approvare** (nessun codice scritto). Frutto dello studio sul reframing da una singola immagine
(note in `side-session-notes/…/reframing-prova-sharp.md`).

## Perché

L'idea di partenza era ricostruire un Gaussian splat da una sola immagine per fare reframing, refocusing e luci. Lo studio (SHARP,
Depth Anything 3 e MoGe-3, anche con lo sfondo ridisegnato da FLUX.2 klein) ha mostrato che il reframing oltre 5° resta acerbo e che le
parti nascoste non si ricostruiscono in modo soddisfacente: **non si costruisce**. Resta la parte che regge: **cambiare dopo il
fatto il piano di fuoco e la profondità di campo** di un'immagine, usando la sola mappa di profondità.

Il refocus può solo aggiungere sfocatura: rende al meglio su immagini con tutto a fuoco (vedi «Prove fatte»). Le immagini AI «deep focus»
si ottengono con un prompt a grandangolo f/16 (prova riuscita con Z-Image Turbo).

## Obiettivi

- Da una immagine (trascinata o caricata da Finder, o presa dalla galleria dei Risultati di DT Hub) fare una versione con **piano di fuoco scelto con un clic** e
  **profondità di campo** regolabile con uno slider, con anteprima viva. La forza della sfocatura è fissa nella versione 1.
- Salvare il risultato come nuova immagine nei Risultati (oltre che sul Desktop, come Depth & Pose).
- **Compatibile con l'MCP dall'inizio** (regola del progetto): un agente può impostare fuoco, profondità di campo e forza, rendere e salvare.
- **Indipendente da Depth & Pose, ma nella stessa cartella dei modelli.** Il plug-in contiene una **copia del codice** di Depth & Pose che scarica e prepara
  Depth Anything 3 Mono Large (Core ML, Apache-2.0) **esattamente nello stesso percorso** (`…/DT Hub/Data/Helpers`, stessi nomi di file, stesso controllo di integrità),
  solo se non è già presente. Con entrambi i plug-in installati condividono lo stesso modello, senza doppioni. Lo scarico parte solo se l'utente preme il pulsante.

## Non obiettivi

- Niente Gaussian splat, niente reframing/parallasse, niente luci puntuali (lo studio dice: non ancora).
- Niente SHARP né altri modelli con licenza non commerciale. MoGe-3 (CC BY-NC-SA 4.0) non è nella prima versione.
- Niente video, niente batch di molte immagini (primo rilascio).

## Anti-obiettivi (sarebbe un fallimento anche se «funziona»)

- Aloni o bordi duri attorno ai soggetti; il fuoco che «salta» passando da un piano all'altro.
- Anteprima lenta (sopra ~100 ms a 1600 px) che toglie la voglia di muovere i cursori.
- Cambiare l'immagine in modo che non sia la sfocatura (colori, nitidezza del piano a fuoco, risoluzione).
- Scaricare qualcosa senza che l'utente lo sappia.

## Approcci considerati

1. **Metal + Depth Anything 3 — scelto dall'utente.** Sfocatura su GPU, anteprima in tempo reale; più lavoro. Lo stesso algoritmo del prototipo Python.
2. Solo CPU (Accelerate) + Depth Anything 3: più rapido da scrivere; a 1600 px circa 1 s per anteprima, lento sui file grandi.
3. Fusione con MoGe-3: bordi più precisi, ma secondo modello (non commerciale) e guadagno non misurato.

Il disegno tiene separati **stima della profondità** e **renderer**, così la fusione con MoGe-3 si può aggiungere in seguito.

## Come funziona (dal prototipo, da rifare in Swift/Metal)

1. **Profondità.** Depth Anything 3 (cinque forme fisse; l'immagine è stirata alla più vicina) dà una *nearness* (≈ 1/z, stirata 0..1 per
   immagine, cielo = 0), al più 1036 px. Si porta alla risoluzione di lavoro con interpolazione bicubica.
2. **Cerchio di confusione** per pixel: `d = |n − n_fuoco| / (max n − min n)`; `coc = clamp((d − banda) / max(0.5 − banda, 0.05), 0, 1) · raggio_max`,
   poi un lieve sfumo gaussiano (σ = 2 px) per evitare salti. `n_fuoco` è la mediana in un riquadro 13×13 attorno al clic.
   La nearness è lineare in 1/z, quindi `|Δ nearness|` è proporzionale alla sfocatura fisica.
3. **Sfocatura**: 14 livelli di sfocatura a disco con raggio crescente da 0 a `raggio_max`, calcolati **in luce lineare** (gamma 2,2) perché le luci
   facciano bokeh; per ogni pixel si mescolano i due livelli più vicini al suo `coc`.
4. **Parametri**: `fuoco` (x, y), `banda` (profondità di campo: mezza larghezza della zona nitida, 0 … 0.3 del range, default 0.07: **è lo slider**),
   `raggio_max` (forza della sfocatura, **fissa a 16 px a 1600 px di lato** nella versione 1, resta un parametro interno). Il raggio si scala con la risoluzione.
5. A piena risoluzione la sfocatura si rifà sul file originale con gli stessi parametri (profondità riscalata).

## Interfaccia (versione 1)

**Una sola card.**
- In alto l'immagine: si **trascina** dal Finder o dalla galleria dei Risultati di DT Hub, oppure si **carica** con un pulsante (Finder o galleria).
- **Un clic sull'immagine** sceglie il punto di messa a fuoco (marcatore) e il risultato si aggiorna.
- **Sotto, uno slider: Profondità di campo.** Nient'altro nei controlli della versione 1.
- Pulsanti: Salva nei Risultati, Salva sul Desktop.
- Se manca il modello di profondità, al posto dell'immagine un pulsante di scarico (con avanzamento), come in Depth & Pose.

## MCP (per il file `RefocusTools.swift`)

Livelli come in `DTHubTool`: `get_status` (read), `set_source` (edit), `set_focus` (edit: x, y in frazioni 0–1), `set_depth_of_field` (edit: banda), `render` (edit), `save` (edit; salva nei Risultati). Nessuno avvia una generazione (`startsRun` = falso). Struttura `Connection` con
closure, archivi isolati, controlli prima di cambiare lo stato, come in LoRA Advisor / Batch Plus / Qwen Inpainting. Una sezione nuova in
`docs/superpowers/specs/2026-11-08-server-mcp-design.md`, il paragrafo «For AI agents (MCP)» nel README del plug-in, la riga in
`Plugins/README.md` e in `README.md` («Plug-in tools»), un test sul bundle reale in `RealPluginToolsTests.swift` (mai sui dati dell'utente).

## Vincoli

- Pacchetto Swift a sé in `Plugins/Refocus/`, test propri, README proprio; si segue la struttura di `Plugins/DepthPose`.
- Funziona con **tutte le famiglie** (`families: nil`, `requiresEditModel: false`): non usa un modello generativo.
- Nuovo plug-in firmato col team dell'app (`DTHUB_SIGN_LIKE_APP`), pubblicato solo con il via libera esplicito dell'utente; la procedura di
  pubblicazione è quella di `CLAUDE.md` (plug-in nuovo: non lo offre l'aggiornamento in-app, solo la scheda repository).
- Test: la maschera di sfocatura è una funzione pura, testabile senza modello (piano a fuoco = pixel invariati; banda 0 e raggio massimo ecc.).

## Prove fatte (stato dello studio, 11–12 dic 2026)

- Immagini già sfocate (ritratto con sfondo bokeh): il refocus non può «togliere» sfocatura. Il test serve a tutto fuoco.
- Immagini a tutto fuoco (strada con gatto/donna/campanile, ritratto con pesca/occhi/faro, Z-Image Turbo, 8 step, seed 7 e 11): sfocatura
  continua e credibile con fuoco su piani diversi; con `banda` 0 / 0.07 / 0.16 e `raggio_max` 6 / 16 / 30 effetti distinti e prevedibili.
- Limiti noti, da non nascondere: la sfocatura di un primo piano non si allarga sullo sfondo nitido (manca l'alone fisico), i capelli
  sottili e i vetri sono trattati come superfici piene, il bokeh è un disco semplice.

## Da decidere o verificare dal costruttore

- Come il plug-in aggiunge un'immagine ai Risultati dell'app (cfr. Tiled Upscale, che lo fa) e come il plug-in riceve un'immagine trascinata dalla galleria dei Risultati dell'app (e dal Finder) o la sceglie con un pulsante (cfr. Depth & Pose, Tiled Upscale).
- Metal: kernel di sfocatura (a livelli come nel prototipo, oppure gather con campioni a spirale per pixel). Da misurare a 1600 px e 4096 px.
- Dimensione di lavoro dell'anteprima e dell'esportazione; gestione dei file molto grandi (8192 px).

## Miglioramenti successivi (decisi dall'utente, non nella versione 1)

- Sfocatura dei primi piani che si allarga sopra lo sfondo.
- Capelli e bordi sottili, con un matting.
- Bokeh con forma a diaframma e «cat's eye» ai bordi.
- Luci che sfocate diventano dischi luminosi.
- Profondità più precisa sui bordi, combinando MoGe-3 e Depth Anything 3.
- Velocità su immagini grandi.
- (Mia aggiunta, da confermare) forza della sfocatura regolabile o cursore unico «diaframma f/».
