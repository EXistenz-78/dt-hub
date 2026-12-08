# Schede proprie di DT Hub: `DTH_models.json` e `DTH_loras.json`

Data: 8 dicembre 2026. Stato: approvato l'8 dicembre 2026.

## Intento

DT Hub tiene le schede di modelli e LoRA in due file propri, nella cartella modelli. Lui lavora su quelli e il server interno legge solo quelli. I file di Draw Things (`custom.json`, `custom_lora.json`) vengono letti per importare, e mai modificati.

## Ambito

Solo i modelli locali, con il server avviato da DT Hub. Per DT+, DT Hub si collega al server gRPC ufficiale di Draw Things: lì tutto funziona come ora (cataloghi, liste pubbliche, schede mandate con la richiesta), senza leggere né scrivere file `DTH_`.

## Obiettivi

- `DTH_models.json` ha una scheda per ogni modello installato, compresi quelli che oggi non ne hanno una in `custom.json` (Qwen Image 2.1, i modelli integrati nel server, Kreamania, Kroma).
- `DTH_loras.json` fa lo stesso per i LoRA di cui esiste una scheda in qualche fonte.
- Il server interno legge le schede importate solo da questi due file, mai dagli originali.
- Al primo avvio DT Hub li crea da sé. Dopo, schede nuove arrivano solo con il tasto **Update** (passo successivo, vedi sotto).
- Eliminare un modello toglie la scheda solo da `DTH_models.json`.

## Non obiettivi

- Il tasto **Update**: si progetta quando lo aggiungeremo.
- `custom_controlnet.json`, `custom_textual_inversions.json`, `custom_upscaler.json`: invariati.
- Model Converter continua a scrivere `custom.json`.
- Collegamento a un server non avviato da DT Hub (app Draw Things, server remoto): invariato, niente file `DTH_`.
- Modificare le schede a mano da interfaccia.

## Cosa sarebbe un fallimento

- Perdere una scheda che oggi esiste (in particolare Kreamania e Kroma, presenti solo nella cache di DT Hub).
- Mandare nel Cestino un encoder o un VAE che un altro modello usa.
- Scrivere in `custom.json` o `custom_lora.json`.
- Una scheda `DTH_` che il server scarta in silenzio o che peggiora un modello integrato.

## Approcci considerati

| | Dove stanno i file | Pro | Contro |
|---|---|---|---|
| A | `Application Support/DT Hub`, percorsi passati al server con nuove opzioni | Nulla di nuovo nella cartella modelli | Legati al Mac e alla cartella scelta |
| **B (scelto)** | Cartella modelli, accanto agli originali; il server cerca i nomi `DTH_` | Le schede viaggiano col disco | DT Hub scrive in una cartella condivisa |

Se la cartella modelli è quella nel contenitore dell'app Draw Things, DT Hub scrive lì dentro i soli file `DTH_` (e i loro backup).

## Formato

Come gli originali: un array JSON di schede, chiavi snake_case, `file` come chiave univoca. Prima di ogni scrittura si salva `<nome>.bak`; la scrittura è atomica.

## Fonti e precedenza

Per ogni file `.ckpt` presente nella cartella, la scheda viene dalla prima fonte che lo descrive:

1. `custom.json` / `custom_lora.json` della cartella modelli
2. gli stessi file dell'app Draw Things
3. le cache attuali `custom-models.json` / `custom-loras.json`
4. il catalogo che il server manda nella risposta di echo (modelli integrati)
5. le liste pubbliche già scaricate da DT Hub (Community, poi Official e Uncurated se presenti)

La lista Official usa chiavi camelCase: vanno convertite.

## Comportamento

### Primo avvio (i file `DTH_` non esistono nella cartella)

1. Prima di avviare il server: crea i due file dalle sole fonti 1, 2 e 3.
2. Dopo la prima risposta di echo: aggiunge le schede mancanti dalla fonte 4, poi dalla 5.

L'ordine conta: il server fa vincere le schede `DTH_` sul suo catalogo, quindi una scheda di lista scritta prima dell'avvio coprirebbe quella di un modello integrato. I modelli presi dalle liste funzionano subito perché DT Hub manda la scheda con la richiesta.

Vale anche quando si sceglie un'altra cartella modelli che non li ha. Dopo la creazione le cache vecchie non si usano più.

### Avvii successivi

DT Hub non apre gli originali e non aggiunge schede, da nessuna fonte. Per i modelli installati usa le schede `DTH_` e il catalogo integrato del server; le liste pubbliche non riempiono più le schede mancanti.

Il controllo dei permessi all'avvio guarda la cartella e i file `DTH_`, non più `custom.json` e `custom_lora.json`.

### Eliminazione di un modello

- File nel Cestino come oggi; scheda tolta solo da `DTH_models.json`.
- Per riconoscere i file condivisi usa le schede `DTH_` **e legge, senza scrivere, `custom.json`**: un modello appena convertito e non ancora importato potrebbe usare lo stesso encoder. È un'azione chiesta dall'utente.
- La scheda resta in `custom.json`.

### Richieste di generazione

DT Hub registra le schede `DTH_` e le manda con la richiesta; vincono su liste pubbliche ed echo. La categoria "Edit" dei LoRA continua ad aggiungere `modifier: kontext` solo alla richiesta. I file sostituiti dall'utente nella scheda Models restano come oggi.

## Server interno

- `ModelZoo` e `LoRAZoo` cercano `DTH_models.json` e `DTH_loras.json`.
- Non leggono mai `custom.json` né `custom_lora.json`. Se un file `DTH_` non esiste, il server ha solo il catalogo integrato. Chi usa il binario senza DT Hub non vede i modelli importati: va scritto in `Server/README.md`.
- Le funzioni di scrittura delle schede non sono usate dal server gRPC e restano invariate.
- Aggiornare `Server/krea2-edit.patch`, `Server/README.md` e il binario incluso. Verificare prima da quale copia in `Developer-krea2` è costruito (presunta `fork-kandinsky`).

Un `gRPCServerCLI` scelto dall'utente continua a leggere gli originali; DT Hub usa comunque i file `DTH_` e manda le schede con la richiesta.

## Errori

- File `DTH_` illeggibile: non si sovrascrive e l'eliminazione di modelli si rifiuta. Avviso; il file si recupera dal `.bak`.
- Originale illeggibile o permesso negato al primo avvio: si usano le altre fonti e DT Hub lo segnala.
- Cartella non scrivibile: avviso; DT Hub lavora con le schede in memoria.

## Verifiche

- Unità: precedenza delle fonti, primo avvio, nessuna lettura degli originali agli avvii successivi, eliminazione con encoder condiviso con un modello solo in `custom.json`, originali mai scritti.
- Server: tutte le schede di un `DTH_models.json` reale vengono decodificate, nessuna scartata.
- Dal vivo, su una copia della cartella: generazione con Qwen Image 2.1, Kreamania e un LoRA importato.

## Lasciato a chi costruisce

Struttura del codice e testi dell'interfaccia.

## Passo successivo: Update

Tasto nella scheda Models, unica via per far entrare schede nuove. Si progetta a parte. Fino ad allora un modello o LoRA aggiunto dopo il primo avvio non ha scheda e, se non è integrato nel server, non è utilizzabile. Per questo non si pubblica una versione di DT Hub senza Update.
