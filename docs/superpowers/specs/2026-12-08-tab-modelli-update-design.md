# Scheda Modelli: card LoRA, alternative condivise, Update

Data: 8 dicembre 2026. Stato: approvato l'8 dicembre 2026.

Segue `2026-12-08-schede-dth-design.md`, che ha introdotto `DTH_models.json` e `DTH_loras.json`.

## Intento

Gestire da DT Hub i modelli e i LoRA locali: vederli, eliminarli e far entrare le novità solo su richiesta. Con Update il lavoro sulle schede `DTH_` è completo e si può pensare a una versione.

## Ambito

Solo il server avviato da DT Hub. Con DT+ o un server esterno la scheda Modelli resta com'è oggi: niente card LoRA, niente Update. Le alternative condivise di VAE ed encoder valgono sempre, come oggi vale la scelta dei file.

## Disposizione

Due card affiancate nella scheda Modelli (mia proposta).

```
┌ Modelli ───────────────────┐  ┌ LoRA ──────────────────────┐
│          [Update] [cerca]  │  │          [Update] [cerca]  │
│ ▸ Krea 2 · 3               │  │ ▾ Krea 2 · 125             │
│ ▾ Qwen Image 2.1 · 2       │  │    nome del lora        🗑 │
│    scheda modello          │  │ ▸ Z-Image · 51             │
└────────────────────────────┘  └────────────────────────────┘
```

## Card LoRA

- Elenca tutte le voci di `DTH_loras.json`, divise per modello base (il campo `version`), con gli stessi nomi di famiglia della card Modelli. Gruppi richiudibili e ricerca.
- Per ogni LoRA: solo il nome e il cestino.
- Il cestino chiede conferma, sposta il `.ckpt` (e il suo `-tensordata`) nel Cestino del Mac e toglie la voce da `DTH_loras.json`. `custom_lora.json` non si tocca.
- Se la scheda di un modello nomina quel file, il file resta e si toglie solo la voce; la conferma lo dice.
- Se il file non c'è più, il cestino toglie la voce.
- Disabilitato mentre è in corso una generazione, come per i modelli.
- Note e categorie di LoRA Advisor restano.

## Alternative di VAE ed encoder

- L'elenco delle alternative appartiene al file originale: lo vedono tutti i modelli che hanno quello stesso VAE, o quello stesso encoder.
- La selezione resta del singolo modello. Aggiungere un'alternativa la seleziona solo per il modello da cui si aggiunge.
- Togliere un'alternativa la toglie per tutti; chi la usava torna all'originale. Il file resta su disco.
- Le alternative già aggiunte confluiscono nell'elenco condiviso, senza perdere le selezioni.
- Un modello la cui scheda non nomina il file (predefinito del motore) tiene un elenco proprio, perché non si sa con chi lo condivide.
- Le voci in coda con un'alternativa continuano a usarla finché il file esiste.
- Eliminando un modello, restano i file che compaiono tra le alternative di altri.

## Update

Aggiunge soltanto: non toglie e non cambia mai una voce esistente. Considera solo i file `.ckpt` presenti nella cartella modelli.

### Update modelli

Per ogni file senza scheda, la prima fonte che lo descrive:

1. `custom.json` della cartella modelli
2. `custom.json` dell'app Draw Things (`~/Library/Containers/com.liuliu.draw-things/Data/Documents/Models`)
3. il catalogo del server (modelli integrati), con la marcatura `dth_source: server`
4. le liste pubbliche Community, Official, Uncurated, riscaricate al momento; senza rete, le copie salvate

Il catalogo del server viene prima delle liste perché una scheda di lista coprirebbe quella integrata. Per lo stesso motivo il tasto è disabilitato finché il server non risponde. I file dei LoRA non entrano in `DTH_models.json`.

### Update LoRA

Per ogni file senza scheda: `custom_lora.json` della cartella modelli, poi quello dell'app Draw Things.

### Esito

Un messaggio dice quante voci sono state aggiunte (anche zero), e quali file non si sono potuti leggere. Le novità compaiono subito, senza riavviare il server. Se il file `DTH_` è illeggibile, Update si ferma e non lo sovrascrive.

## Quando si legge la cartella dell'app Draw Things

Solo in due casi:

- si preme uno dei due Update;
- all'avvio (o cambiando cartella modelli) manca `DTH_models.json` o `DTH_loras.json`, e solo per il file mancante.

Mai agli altri avvii. Oggi c'è un'eccezione da togliere: se al primo import un originale è illeggibile, DT Hub lo ritenta agli avvii successivi. Il ritentativo si elimina; l'avviso invita a usare Update. Conseguenza: una voce che nel frattempo è arrivata dal server o da una lista resta quella, perché Update non sostituisce.

## Approcci considerati

Per le alternative condivise:

| | Dove sta l'elenco | Pro | Contro |
|---|---|---|---|
| A | Per modello, come oggi; a video si uniscono quelli con lo stesso originale | Nessuna conversione | Eliminando un modello spariscono le alternative che aveva aggiunto lui |
| **B (scelto)** | Sotto il file originale | Una sola verità, rimozione semplice | Va convertito `model-files.json` quando il catalogo è noto |

Per il resto c'è una sola strada sensata: Update riusa le fonti e la precedenza del primo import.

## Vincoli

- `custom.json` e `custom_lora.json` non vengono mai scritti.
- Update, eliminazione e aggiornamento delle copie del server scrivono gli stessi file: non devono sovrascriversi a vicenda.
- Prima di ogni scrittura resta il backup `.bak`.

## Cosa sarebbe un fallimento

- Update che toglie o cambia una scheda esistente.
- Mandare nel Cestino un file che un modello usa.
- Leggere la cartella dell'app Draw Things a un avvio normale.
- Perdere alternative o selezioni già fatte.

## Limiti

- Un LoRA integrato nel server, scaricato dopo il primo avvio e assente da `custom_lora.json`, si può usare ma non compare nella card LoRA.
- Un LoRA senza scheda in nessuna fonte non compare.

## Verifiche

- Unità: Update solo additivo, precedenza, file assenti ignorati, originali mai scritti, nessuna lettura della cartella dell'app a un avvio con i file presenti, eliminazione di un LoRA, conversione e condivisione delle alternative.
- Dal vivo, su una copia della cartella: tolta da `DTH_models.json` la voce di `MiniMax H3 [ref2va] (4-bit S)`, Update la riporta dalla cartella dell'app.

## Lasciato a chi costruisce

Struttura del codice, testi, proporzioni delle due card.
