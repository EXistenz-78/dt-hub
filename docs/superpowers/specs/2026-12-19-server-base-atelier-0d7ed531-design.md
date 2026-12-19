# Server di DT Hub sulla base Atelier `0d7ed531`

Data: 19 dicembre 2026. Stato: da approvare.

## Scopo

Il server incluso in DT Hub è il fork Atelier `f4d03b02` più le nostre patch. Il motore ufficiale di Draw Things ora ha
Ideogram 4.6 e MiniMax H3 Image, e il fork di Atelier lo ha integrato. Si riparte da lì, per restare allineati e tenere
solo le patch che servono davvero.

## Obiettivi

- Server costruito da `ianiv/draw-things-community` revisione **`0d7ed531`** (ramo `atelier-engine`, upstream `613bfbc8`
  integrato), più le nostre patch.
- Tutto ciò che il server di oggi fa continua a funzionare: Krea 2 Edit, MOSS Edit, H3 Image, Ming-Image Design e
  Design-Layer, Kandinsky ImageSR, scheduler, seamless tile, schede `DTH_*`, nessun accesso a `~/Documents/Models`,
  VAE a tessere per SeedVR2, strumenti di conversione (`ModelConverter`, `QuantI8x`).
- Ideogram 4.6 gira sul supporto nativo (`ideogram_4.6`), con editing.

## Non obiettivi

- Aggiungere funzioni nuove del motore (snapback del motore, Self-Refine, LoKr...) all'interfaccia di DT Hub.
- Spostare sulla base nuova il ramo `converter-2` di Model Converter.
- Pubblicare: release di DT Hub e di Model Converter richiedono il via libera a parte.

Da evitare: un server che compila ma cambia in silenzio i risultati, o un'app e un server che leggono in modo diverso
il messaggio di configurazione.

## Strade considerate

| Base | Pro | Contro |
|---|---|---|
| Upstream `main` + patch Atelier (senza H3/4.6) + nostre | meno dipendenza da Atelier | si rifà a mano l'integrazione di oltre cento commit; si rischia di perdere le sue aggiunte su H3 Image e 4.6 |
| **Atelier `0d7ed531` + nostre (scelta)** | restano solo le nostre patch | si seguono le sue scelte e le sue librerie `ccv`/`s4nnc` |
| Restare su `f4d03b02` | nessun lavoro ora | la distanza cresce |

Scelta dall'utente il 19 dicembre: la seconda.

## Cosa si porta e cosa si toglie

Sorgente di partenza: il diff `f4d03b02..dthub-server` (`b0e7f77`), identico a `Server/krea2-edit.patch`.

Si toglie:

- **Ideogram 4.6 nostro** (`ae9ab49`, `c31e952`, `b0e7f77`: `Ideogram4_6References`, `Ideogram4_6Schedule`,
  `Ideogram4_6Importer`, rilevamento di `__ref_proj__`): sostituito dal nativo.
- **Correzione FLUX.2 con CFG e riferimenti** (`firstHalfOfBatch` in `UNetProtocol.swift`): Atelier la risolve alla
  fonte (`3d17e54`). Con entrambe il riferimento verrebbe dimezzato due volte con batch da 2 in su.
- **Correzione delle statistiche latenti di Ideogram 4** (`fb309a61`): già nella base.

Si porta tutto il resto, adattando in particolare:

- il caricamento delle schede `DTH_*` alle funzioni `loadAvailableSpecifications` dell'upstream;
- le liste di casi (`switch`), sommando `.mingImage` e `.kandinskySR` a `.ideogram4_6`;
- `Package.swift`: i pin di `ccv`/`s4nnc` della base, con i nostri target degli strumenti.

I file in `PreGeneratedSPM` non si uniscono a mano riga per riga: si parte da quelli della base e si aggiungono i nostri
due campi (con `flatc` se la versione coincide, altrimenti a mano come l'altra volta).

Una prova di unione (senza compilare) dà 43 file in conflitto e 172 blocchi; circa 150 nominano Ming, Kandinsky,
scheduler o seamless.

## Messaggio di configurazione

L'upstream ha aggiunto in coda a `GenerationConfiguration` cinque campi `snapback*` alle posizioni 188-196, dove oggi
stanno `scheduler` (188) e `seamless_tile` (190).

- Ordine nuovo: campi della base, poi `scheduler`, poi `seamless_tile`.
- `ThirdParty/DrawThings-Swift` riceve gli stessi campi nello stesso ordine (snapback a `false`, mai acceso: DT Hub
  continua con il suo snapback) e `PATCH.md` si aggiorna.
- Il valore esatto delle posizioni si legge dal codice generato e si controlla con un test che serializza dall'app e
  rilegge dal server.

**Server e app non sono compatibili con la coppia precedente** per scheduler e seamless: si rilasciano insieme. Chi ha
scelto un programma proprio nelle Preferenze con il vecchio server perde quelle due opzioni (o peggio, il server le
legge come snapback): va scritto nelle note di rilascio.

## Ideogram 4.6

- La versione diventa `ideogram_4.6`. `ideogram_4` resta Ideogram 4.
- Il file attuale `ideogram_4_6_dev_i8x.ckpt` **non va con il motore nuovo** (ha il proiettore dei riferimenti sotto
  `__ref_proj__` e non ha l'indicatore dei riferimenti) e **non si riconverte**: con il supporto ufficiale i pesi già
  convertiti e quantizzati si scaricano da Draw Things (`ideogram_4.6_dev_{i4x,i8x,q6p,q8p,f16}.ckpt`,
  `ideogram_4.6`, `kontext`). Si scarica l'`i8x`; il file vecchio e la sua scheda si tolgono solo dopo le prove,
  e li cancella l'utente.
- DT Hub deve prendere la scheda del modello scaricato e passarla al server (`DTH_models.json`): si verifica.
- DT Hub riconosce `ideogram_4.6` dove oggi riconosce `ideogram_4` per il 4.6: snapback (`SnapbackStep` passa a
  `ideogram_4.6` soltanto), magic prompt, stima CU, impostazioni consigliate, Family prompt, rilevamento della famiglia
  in DrawThings-Swift, Prompt Master I4 (`families`), Prompt Master (`withDedicatedPlugin`). L'elenco definitivo si fa
  cercando `ideogram_4` nel codice.
- LoRA: i LoRA di Ideogram 4 hanno versione `ideogram_4`. Come li tratta il nativo con 4.6 si legge in `LoRAZoo` e
  l'app segue il motore (decisione mia). `ideogram_4_6_turbotime_transfer_lora_f16` è un LoRA per 4.6 registrato come
  `ideogram_4`: va provato con il modello nuovo e la sua scheda aggiornata (o il LoRA reimportato).
- **Model Converter:** la scheda «Ideogram 4.6» **si toglie** (vista, `Ideogram46Conversion` e i suoi test, README),
  perché non serve più. Il resto dell'app non si tocca. La versione nuova si rilascia insieme a DT Hub (decisione mia).

## Dove si lavora

- Ramo nuovo `dthub-atelier-0d7ed531` in un nuovo worktree sotto `Developer-krea2/`. I rami e i binari di oggi non si
  toccano: sono la via di ritorno e il termine di confronto.
- Lato app: un ramo di DT Hub.
- `Server/krea2-edit.patch` e `Server/README.md` si aggiornano (la patch resta `git diff 0d7ed531`, stesso nome di file
  per non rompere i riferimenti: decisione mia).
- Il fork non si pubblica.

## Ordine dei lavori

1. Portare le patch, un gruppo alla volta, compilando dopo ognuno: target degli strumenti e schede `DTH_*`; scheduler e
   seamless; Krea 2 Edit; Ming; Kandinsky; VAE SeedVR2 a tessere.
2. Schema nella copia di DrawThings-Swift e modifiche `ideogram_4.6` nell'app.
3. Download di Ideogram 4.6 i8x da Draw Things.
4. Prove.
5. Rimozione della scheda Ideogram 4.6 da Model Converter.

## Verifica

- Test del motore presenti nel fork (Kandinsky, Ideogram 4, LoKr, H3) e `SeamlessTileTest`.
- Test dei pacchetti di DT Hub `--no-parallel` con `DTHUB_SERVER_BIN` sul server nuovo, compreso `DTHServerTests`.
- Una generazione per ciascuno, con stesso prompt, parametri e seed, server vecchio contro nuovo: H3 Image (testo e
  modifica), Ideogram 4 e 4.6 (testo e modifica), Krea 2 con e senza LoRA Edit, MOSS Edit, Ming Design e Layer,
  Kandinsky x2, FLUX.2 Base con CFG e riferimento (anche batch 2), SeedVR2 oltre 16,7 megapixel, uno scheduler diverso
  dal default, un seamless, un video H3 e uno LTX.
- Le immagini possono differire per le librerie di calcolo nuove: si accettano differenze piccole, da guardare a occhio;
  un crash, un'immagine sbagliata o un tempo/memoria nettamente peggiore ferma il passaggio. Il giudizio finale sulle
  immagini è dell'utente.

## Fatto quando

Le prove sopra passano con l'app confezionata (`Scripts/package-release.sh`) e il server nuovo, e patch e README in
`Server/` riproducono quel binario su un worktree pulito. La build in `/Applications` si aggiorna solo su richiesta.

## Lasciato a chi realizza

Come risolvere i singoli conflitti, i nomi dei commit nel fork, l'ordine dentro ogni gruppo.
