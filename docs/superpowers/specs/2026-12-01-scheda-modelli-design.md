# Scheda Modelli: file di ogni modello, text encoder e VAE alternativi

Intervento E del piano `2026-12-01-revisione-generale.md`. Le voci segnate **(mia)** sono scelte di chi ha scritto, da
correggere se non vanno.

## Intento

Vedere per ogni modello installato i file che lo compongono, e cambiare al volo text encoder e VAE (per esempio
un'altra quantizzazione, o un VAE alternativo) senza modificare a mano `custom.json`.

## Obiettivi, esclusioni, cosa lo farebbe fallire

- Obiettivi: leggere a colpo d'occhio file e dimensioni; scambiare encoder e VAE dal Run successivo, senza riavviare il
  server; convertire i VAE `safetensors` in `ckpt` (in Model Converter, non in DT Hub).
- Esclusi: regole automatiche di compatibilità (l'utente ha scelto la scelta manuale); modifiche a `custom.json`;
  scambio di LoRA, upscaler, refiner o degli encoder secondari; conversione dentro DT Hub.
- Fallimento: uno scambio che resta attivo senza che si veda, o che l'utente non riesce ad annullare.

## La scheda

- Icona `document.badge.gearshape.fill`, sempre all'estrema destra della barra delle schede, qualunque sia il numero di
  schede dei plug-in.
- In alto un campo di ricerca (nome, famiglia, nome dei file). **(mia)**
- Una card per ogni modello **installato** (i cui file sono sul server), da `custom.json` o dagli elenchi ufficiali,
  in un elenco che funziona come quello di LoRA Advisor:
  - le card sono **chiuse**; un clic le apre, una alla volta, e un clic sul nome le richiude;
  - le card sono raggruppate per famiglia, in sezioni richiudibili, con per prima quella del modello scelto per il Run,
    segnata come tale; durante una ricerca tutte le sezioni sono aperte **(mia)**;
  - tornando sulla scheda, l'ultima card aperta torna in cima **(mia)**;
  - aprire una card non cambia il modello del Run **(mia)**.
- **Card chiusa** **(mia)**: nome, tipo di modifica, risoluzione nativa; se ha un file cambiato è evidenziata.
- **Card aperta**:
  - file del modello, del text encoder e del VAE, ciascuno con la dimensione (compreso l'eventuale `-tensordata`);
  - gli encoder secondari (CLIP, T5), se ci sono, in sola lettura **(mia)**;
  - **risoluzione nativa** (`default_scale` × 64 px);
  - **tipo di modifica** (`modifier`: «Kontext», «Kontext KV»; niente se manca o è `none`);
  - **pagina del modello** (`hugging_face_link`, apre il browser);
  - **autore o titolare** (`copyright`);
  - «Note», richiudibile, solo se presenti, con i collegamenti cliccabili.
  Ciò che un modello non ha non compare.
- Un file non dichiarato si mostra come «predefinito del motore»; una dimensione non leggibile (server su un altro
  computer) come «—». **(mia)**

## Lo scambio

- Il menù del text encoder e quello del VAE offrono **Originale**, i file aggiunti a quel modello e **Aggiungi file…**.
- «Aggiungi file…» apre un elenco con ricerca dei file `.ckpt` **che il server ha nella cartella dei modelli** (quindi
  anche con un server remoto; un file appena convertito compare dopo l'aggiornamento del catalogo). Nessun controllo di
  compatibilità: decide l'utente. L'elenco esclude LoRA, upscaler e i file dei modelli base. **(mia)**
- Il file aggiunto diventa subito quello scelto. Un cestino lo toglie dall'elenco di quel modello senza cancellarlo.
- Una card con encoder o VAE cambiato è **evidenziata**, e lo è anche la riga cambiata. Ogni riga cambiata ha un
  **tasto di ripristino** (solo icona, il nome al passaggio del mouse) che rimette l'encoder o il VAE originale, quello di
  `custom.json` o dell'elenco ufficiale. L'elenco dei file aggiunti resta.
- Un segno sull'icona della scheda dice che il modello **scelto per il Run** ha uno scambio attivo. **(mia)**
- La scelta vale per quel modello in tutti i progetti: Run, pipeline, plug-in, agenti, dal Run successivo. Una voce in
  coda conserva la scelta che c'era quando è stata aggiunta. **(mia)**
- Se il file scelto non c'è più, si usa l'originale; la card lo segnala e al Run compare un avviso. La scelta resta
  salvata. **(mia)** l'avviso.
- Se la generazione fallisce con uno scambio attivo, il messaggio di errore lo dice. **(mia)**
- Ogni immagine salva l'encoder e il VAE alternativi usati; le informazioni del risultato li mostrano. «Riprendi
  parametri» non cambia le scelte della scheda. **(mia)** quest'ultimo punto.
- Agli agenti MCP `get_app_state` dice gli scambi attivi del modello scelto; non c'è uno strumento per cambiarli. **(mia)**
- Un refiner usa sempre i suoi file originali. **(mia)**

## Come

- DT Hub salva le scelte in `~/Library/Application Support/DT Hub/model-files.json` e, a ogni richiesta, allega la
  scheda del modello con `text_encoder` e `autoencoder` sostituiti. La libreria client tiene le schede registrate: va
  registrata **sempre** quella effettiva, anche quando si torna all'originale.
- Il server usa la scheda della richiesta al posto di `custom.json` solo per quella generazione (verificato sul codice).
- **Prima di costruire l'interfaccia**: una prova vera, con `qwen_3_vl_4b_instruct` i8x e q8p sullo stesso modello e
  con ritorno all'originale, per confermare che lo scambio ha effetto senza riavvio.
- La logica (scelte, file mancanti, scheda effettiva, dimensioni) sta nei pacchetti, con test; testi in italiano e
  inglese.

## Model Converter (seconda parte, piano a sé)

- Scheda «VAE»: file `safetensors`, nome, famiglia (**MiniMax H3 Image** o **Qwen Image 2.1**), cartella dei modelli;
  scrive `<nome>_vae_f16.ckpt`. Non tocca `custom.json`. Non sovrascrive un file esistente. **(mia)** quest'ultimo punto.
- MiniMax H3: il motore ha già l'opzione di conversione; va provata con `ostris_h3_image_vae_fp16`.
- Qwen Image 2.1: va scritta la conversione nel motore (corrispondenza dei nomi: 238 pesi nel file, 12 solo video, 226
  come nel VAE ufficiale convertito), e controllata confrontando le immagini con il VAE ufficiale.

## Approcci considerati

- **Come applicare lo scambio:** allegare la scheda alla richiesta (scelto: niente riavvio, `custom.json` intatto, vale
  anche per i modelli ufficiali) oppure riscrivere `custom.json` (cambierebbe anche Draw Things, non copre i modelli
  ufficiali).
- **Quali file offrire:** A, regole automatiche per tipo; B, solo per struttura interna (non abbina le versioni i8x e
  q8p del Qwen 8B); **C, scelta manuale (scelta dall'utente)**.

## Ordine

1. La scheda in DT Hub (utile subito con i file `ckpt` già presenti).
2. La scheda VAE di Model Converter: prima MiniMax H3, poi Qwen Image 2.1.

## Lasciato a chi costruisce

Aspetto di card, menù e segni (stile DS), disposizione a una o più colonne, formato di `model-files.json`.
