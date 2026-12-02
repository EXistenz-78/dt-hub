# Kandinsky ImageSR 2.0 in DT Hub e nel server gRPC custom — design (2 dicembre 2026)

Supporto a [`kandinskylab/Kandinsky-ImageSR-2.0`](https://huggingface.co/kandinskylab/Kandinsky-ImageSR-2.0), un
super-risolutore di immagini a un passo, senza prompt, come **famiglia nuova** nel fork del motore e in DT Hub. Il lavoro tocca
tre parti: il **fork del motore** (grafo, tiling, famiglia), il **convertitore dei pesi** (Model Converter / `ModelConverter`)
e **DT Hub** (famiglia, parametro Creativity, stima, limiti). Ricerca di partenza:
`side-session-notes/local_008e5001-…/kandinsky-imagesr-ricerca.md`.

## Perché

L'utente vuole un secondo upscaler fotografico accanto a SeedVR2, da usare **soprattutto nel tab Generazione** (immagine di
partenza → un passo → immagine più nitida o più grande). In futuro lo vuole anche provare dentro il plug-in Tiled Upscale, per
vedere se dà gli stessi problemi di SeedVR2 (che dal secondo tile in poi ha difetti, probabilmente legati alle maschere). Il
modello è MIT (VAE Apache-2.0): nessun vincolo di licenza come per MiniMax H3.

## Il modello (fatti dalla scheda e dal codice ufficiale)

- Un DiT da circa 8B parametri, 7,93 GB in BF16: 50 blocchi, `model_dim` 2560, `ff_dim` 10240, `head_dim` 128 (20 teste), patch
  `1×2×2`, RoPE 3D con assi (32, 48, 48), QK RMSNorm (per testa, peso appreso), GELU nel feed-forward (senza bias), LayerNorm
  senza parametri, modulazione adaLN (shift, scale, gate) per self-attention e feed-forward. Solo self-attention: niente text
  encoder e niente cross-attention.
- Il testo (4 token a zero) e la modulazione sono **cotti in tabelle** per 26 valori fissi di `t`
  (0.005 … 0.38): per blocco `visual_modulation_table` [26, 6·2560] e `xattn_bias_table` [26, 2560]; in più `time_embed_table`
  [26, 512] e la modulazione dell'`out_layer`. Il modello **non** accetta altri `t`, vuole latenti **128×128** (tile da 1024 px)
  e batch 1.
- VAE: FLUX.1-schnell, 16 canali, `scaling_factor` 0.3611, `shift_factor` 0.1159. Già nel motore (`Autoencoder.swift`, famiglie
  Flux).
- Algoritmo di una chiamata, per ogni tile da 1024×1024 dell'immagine già alla risoluzione finale: `lq = encode(tile·2−1)·scale`
  (**verificato sul codice ufficiale il 2 dic: lo shift 0.1159 NON si sottrae in encode e NON si aggiunge in decode**; solo `scaling_factor` 0.3611); `pred = DiT(lq, t)`; `latente = lq − t·pred`; `tile = decode(latente/scale + shift)`, poi clamp.
  (I segni e l'ordine di scala e shift vanno copiati dal codice ufficiale `pipeline.py` / `baked_transformer.py`, non da questa
  nota.)
- Il tiling ufficiale: tile da 1024 in uscita, sovrapposizione 25% sul lato a bassa risoluzione, somma pesata con una finestra
  di Hanning che non attenua i lati sul bordo dell'immagine (`boundary_aware_window`), divisione per la somma dei pesi.
  Immagini più piccole di un tile: padding per replica, poi ritaglio alla misura esatta richiesta.
- Creativity 0–8 per fattore (valori di `t`, il predefinito è l'indice 4):
  - ×1: 0.005, 0.015, 0.025, 0.035, **0.05**, 0.07, 0.086, 0.10, 0.118
  - ×2: 0.07, 0.086, 0.118, 0.134, **0.15**, 0.18, 0.21, 0.27, 0.30
  - ×4: 0.17, 0.1885, 0.207, 0.2255, **0.244**, 0.278, 0.312, 0.346, 0.38
  Sono i 26 valori distinti del file di configurazione (alcuni compaiono in più righe).

## Obiettivi

1. In DT Hub, con una foto come immagine di partenza e la famiglia Kandinsky ImageSR scelta, un RUN produce l'immagine
   migliorata (×1) o ingrandita (×2, ×4) alla dimensione di destinazione, a qualunque dimensione (anche molto più di 1024 px),
   con il tiling fatto **dal motore**.
2. Il parametro **Creativity** (0–8, predefinito 4) è un controllo di DT Hub con lo stesso significato dell'originale: il
   fattore si ricava da quanto l'immagine di partenza è stata ingrandita per arrivare alla dimensione di destinazione.
3. Il fattore è calcolato **automaticamente**, senza selettore: rapporto tra la dimensione di destinazione e la porzione
   dell'immagine originale che il framing della tab Control usa (vedi sotto). Fattore arrotondato al più vicino tra 1, 2 e 4.
4. I pesi si convertono con il `ModelConverter` esistente e si usano nel server custom, quantizzati a 8 bit come per le altre
   famiglie grosse (il modello a 16 bit pesa 8 GB).
5. Lo stesso modello deve poter essere provato, in seguito, dentro Tiled Upscale (il motore deve restare utilizzabile con un
   solo tile da 1024 e con tile arbitrari).

## Non obiettivi

- Prompt, prompt negativo, LoRA, ControlNet, moodboard: il modello non li ha.
- Varianti GGUF, INT8 ConvRot, W4A8 ConvRot: sono per CUDA/ComfyUI, non servono al motore.
- Fattori diversi da ×1, ×2, ×4 con tabelle proprie; un fattore intermedio usa la tabella del più vicino.
- Più di un tile per chiamata al DiT (le tabelle cotte vogliono batch 1).
- Sistemare Tiled Upscale e i suoi problemi con SeedVR2: lavoro a parte.
- Video (Kandinsky 6.0 VSR): modello diverso.

## Anti-obiettivi (sarebbe un fallimento anche se funziona)

- Una famiglia che va solo a 1024×1024 o che si blocca/crasha oltre una certa misura, come SeedVR2 oltre 2896 px.
- Un Creativity che non ha lo stesso effetto dell'originale (per esempio uno slider unico che dà risultati diversissimi a ×1 e
  ×4).
- Cuciture visibili tra i tile.
- Toccare il comportamento di SeedVR2 o delle altre famiglie.
- Usare l'app, la coda o i server mentre l'utente ha RUN attivi (le prove di generazione si chiedono prima).

## Vincoli

- Fork del motore in `Developer-krea2/fork*` (il ramo di lavoro e la patch verso `Server/` si decidono nel piano seguendo il
  modo in cui sono stati fatti Krea 2 Edit, Seamless Pattern e Ming). Il lavoro sul motore non va a `main` di DT Hub senza OK
  dell'utente; niente push, niente aggiornamento di `/Applications/DT Hub.app` senza OK esplicito.
- L'utente parla italiano; documenti e interfaccia in italiano e inglese (catalogo stringhe come per il resto di DT Hub).
- Il ramo `plugin-repository-card` è in attesa del test dell'utente: non si tocca.
- Commit solo dei file nominati; `docicon.psd`, `.serena/`, `Screenshot/` restano fuori.

## Approcci considerati

- **A. Un solo tile da 1024 nel motore, tiling lasciato a Tiled Upscale.** Più semplice per il motore, ma lega l'uso normale a
  un plug-in che con SeedVR2 ha già problemi, e non dà all'utente quello che chiede (uso in Generazione a qualunque misura).
- **B. Tiling nel motore, come il codice ufficiale (scelto dall'utente).** Il motore riceve l'immagine alla risoluzione finale,
  la taglia in tile da 1024 con 25% di sovrapposizione, passa ogni tile al DiT e fonde con la finestra di Hanning. Più codice
  nel motore, ma è il metodo dell'autore e funziona a qualunque dimensione. Tiled Upscale potrà comunque mandare un solo tile.
- **C. Aspettare che Draw Things supporti il modello.** Nessuna indicazione che sia previsto.

Per Creativity/fattore: **A (automatico, scelto dall'utente)** invece di un selettore ×1/×2/×4 o di uno slider unico senza
fattore: DT Hub conosce già la dimensione dell'immagine di partenza e il framing, quindi il fattore è un rapporto banale.

## Come funziona (decisioni prese)

### 1. Motore

- Famiglia nuova (nome da scegliere nel piano, per esempio `kandinsky_sr`) con il grafo del DiT: embedding visivo (Linear sui
  patch `1×2×2×16`), 50 blocchi (norm senza affine → modulazione shift/scale dalla tabella → self-attention con RoPE 3D e QK
  norm → gate → bias da tabella → norm → modulazione → FF GELU → gate), `out_layer` con LayerNorm, modulazione (shift, scale)
  da `time_embed_table` e Linear a `2·2·16`. Nessun text encoder.
- Le tabelle sono parte dei pesi convertiti. Il campo `strength` della configurazione porta `t`; il motore sceglie la riga più
  vicina e **rifiuta con un errore chiaro** i valori che non coincidono con un `t` cotto (entro 1e-6).
- Il VAE è quello FLUX già presente, con scala e shift della scheda.
- Il tiling è del motore: tile 1024 × 1024 sull'immagine di partenza già alla dimensione di destinazione, passo
  `1024·0.75 = 768` pixel di uscita, finestra di Hanning che non attenua i lati sul bordo dell'immagine, padding per replica
  se un lato è sotto 1024, ritaglio finale. Ingrandire tutta l'immagine in bicubico e poi tagliare dà lo stesso risultato
  (a meno di bordi) di tagliare il tile a bassa risoluzione e ingrandirlo, perché la frazione di sovrapposizione è la stessa;
  per questo il motore non ha bisogno del fattore.
- Memoria: il VAE codifica/decodifica un tile per volta; l'accumulo è sull'immagine intera (finale). Niente decodifica a
  tile aggiuntiva sopra 2896 px come SeedVR2: il tiling già elimina il problema (da verificare con una prova a 4096+).

### 2. Convertitore

- Mappatura nomi dei pesi del transformer HF (`visual_embeddings.in_layer`, `visual_transformer_blocks.N.*`,
  `visual_modulation_table`, `xattn_bias_table`, `time_embed_table`, `out_layer.*`) verso i nomi del grafo; tabelle
  mantenute a FP32 o FP16 (da decidere con la prova numerica). Quantizzazione 8 bit con la regola dei transformer grandi già
  usata dalle altre famiglie.
- Voce nella Model Converter app (stesso schema delle altre famiglie), con il VAE FLUX già riconosciuto.
- Pesi sorgente: `transformer/diffusion_pytorch_model.safetensors` (7,93 GB) e il `vae/` del bundle (167 MB); sono sul disco
  dell'utente solo dopo il download (da chiedere prima, con dimensione).

### 3. DT Hub

- Famiglia nuova accanto a SeedVR2: senza prompt negativo (`FamilyTraits.withoutNegativePrompt`), trattata come edit
  (`EditModel`, strength sempre manuale tramite Creativity), stima delle compute units (`ComputeUnitsEstimator`: il DiT ha
  50 blocchi × 4096 token per tile; il numero di tile dipende dalla dimensione), voci del catalogo modelli, test di coerenza
  delle famiglie (`Scripts/check-cu-families.sh`).
- **Creativity**: campo avanzato con slider 0–8 (predefinito 4), visibile solo per questa famiglia. Traduce in `strength` (= `t`)
  scegliendo la tabella del fattore.
- **Fattore automatico.** DT Hub tiene la dimensione in pixel dell'immagine di partenza e il framing (`ControlStore`,
  `FramingMath.cropRect`). Il fattore è `dimensioneDestinazione / porzioneUsataDell'originale` (larghezza e altezza: si usa il
  rapporto medio, o il maggiore tra i due — da fissare nel piano), arrotondato al più vicino tra 1, 2, 4. Cade su ×1 se
  l'immagine di partenza non esiste o se manca l'informazione (ad esempio un plug-in che passa direttamente un tile già
  ingrandito).
- Il valore di `t` effettivo e il fattore usato compaiono nelle info del risultato.
- Il limite di dimensione massima (se serve) segue lo schema di `SeedVR2Limits`, ma con una soglia decisa dalla prova.

## Verifica

1. Riferimento numerico del DiT contro PyTorch su **un tile** (CPU BF16 basta, il README lo conferma), a ×1, ×2 e ×4, con il
   `t` di ogni fattore; poi il VAE FLUX già verificato, e l'immagine di un tile intero a confronto.
2. Prova del tiling: immagine più grande di un tile (per esempio 2048×1536) a ×1, controllando le giunzioni; un'immagine più
   piccola di 1024 (padding); una molto grande (≥ 4096) per la memoria.
3. Prove a schermo in DT Hub (chiedere prima di avviare generazioni e mai con RUN o coda attivi): Creativity 0, 4, 8 a ×1, ×2,
   ×4 su una foto, confronto con SeedVR2.
4. Test automatici: tabella Creativity → `t` per fattore, calcolo del fattore da dimensioni e framing, rifiuto di `t` non
   cotto, stima delle compute units, aspetto della famiglia nel catalogo.

## Lasciato a chi costruisce

- Nome interno della famiglia, nome dei file del modello, posizione della patch nel repository.
- Dettagli del grafo (modo di fare RoPE 3D e attenzione, layout dei pesi) e del formato delle tabelle.
- Larghezza/altezza: quale rapporto usare quando non coincidono (consiglio: il maggiore, arrotondato).
- Interfaccia esatta dello slider (testi, tooltip, posizione tra i campi avanzati).
- Soglia di dimensione massima e quantizzazione migliore, decise dalle prove.

## Punti da verificare nell'implementazione (non decisioni)

- Se il motore passa l'immagine di partenza già portata alla dimensione finale, e con quale interpolazione (ingrandimento
  bicubico come nel codice ufficiale o l'algoritmo scelto dall'utente nella card Canvas).
- Come la `strength` della configurazione arriva al sampler per una famiglia a un passo (SeedVR2 è il precedente).
- Che l'ordine di scala/shift del VAE e il segno di `lq − t·pred` coincidano con il codice ufficiale.
- Se i valori `t` di creativity sono esatti nel file di configurazione (tolleranza 1e-6).

## Chiarimenti dopo la revisione (scelte mie, da controllare)

- **Chi ingrandisce.** Lo fa DT Hub, come oggi per SeedVR2: l'immagine di partenza viene portata alla dimensione del canvas con
  l'algoritmo scelto dall'utente nella card Canvas (`startImageResampling`, `FramingMath`, `FramedStartImage`) e arriva al
  motore già alla dimensione finale. Il motore non ingrandisce e non conosce il fattore. Il peso dell'immagine in memoria
  e nella chiamata gRPC è lo stesso di SeedVR2 a parità di dimensione; non è un costo nuovo.
- **`t` e precisione.** `strength` arriva al motore come float32: il motore **non** confronta con tolleranza 1e-6 ma prende la
  riga cotta più vicina e rifiuta solo se la distanza supera 5e-4 (le righe cotte distano almeno 0.005). I valori che
  compaiono in più tabelle (0.07, 0.086, 0.118…) sono lo stesso `t` e quindi la stessa riga: nessuna ambiguità. Il piano
  controlla come `strength` arriva al sampler: per le altre famiglie diventa `sampler.timestep(for:)`; qui va letto come `t`
  e non convertito, quindi serve un ramo dedicato nel punto in cui il generatore calcola `initTimestep`.
- **Fattore: casi limite.** Si usa il framing dell'immagine di partenza **com'è in quel momento** (anche se è un risultato
  rimandato in partenza in modo incrementale o impostato da MCP/`dt-hub`). Se la forma del canvas è diversa da quella della
  porzione usata, si prende il maggiore dei due rapporti (larghezza, altezza). Se manca l'informazione si usa ×1, e le info
  del risultato mostrano sempre fattore e `t` effettivi, così il caso si vede.
- **Riferimento numerico.** Su questo Mac c'è Python con PyTorch ma **non** `diffusers`. Per il riferimento serve un ambiente
  Python separato (in una cartella nuova, senza toccare quello esistente) e il download di circa 8 GB di pesi: **si chiede
  all'utente prima, con dimensione e sorgente**. Senza il riferimento numerico la verifica ripiega su confronti visivi
  contro l'immagine di esempio del modello, e il piano deve dirlo.
- **Ramo e patch del motore.** Il piano si ferma a guardare la storia del fork (Krea 2 Edit, Seamless Pattern, Ming) e ne copia
  il modo; non c'è una scelta dell'utente da fare qui.
- **Limite di dimensione.** Se la prova a 4096+ mostra problemi di memoria, il piano aggiunge l'accumulo a strisce invece di un
  buffer intero; altrimenti nessun limite oltre quello della memoria del Mac, segnalato con un errore chiaro.
