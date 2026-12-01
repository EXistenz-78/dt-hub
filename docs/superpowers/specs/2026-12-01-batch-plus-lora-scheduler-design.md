# Batch Plus: LoRA e scheduler per passaggio

Interventi C e D del piano `2026-12-01-revisione-generale.md`.

## Intento

Richiesta dell'utente: «menù Lora per scegliere diversi lora per ogni passaggio» e «menu scheduler». Serve a confrontare
LoRA e scheduler diversi in una sola serie.

## Comportamento

Tutto sta nella modalità **Parametri**; la modalità Prompt non cambia.

### LoRA per passaggio

- Nuova sezione «LoRA per passaggio» nella card Parametri: una riga per ogni passaggio, con il pulsante «+» e i LoRA
  scelti.
- Il «+» apre un elenco con ricerca dei LoRA della famiglia del modello scelto e di quelli di famiglia sconosciuta, con la
  categoria di LoRA Advisor. Un passaggio può avere più LoRA, non due volte lo stesso.
- Ogni LoRA scelto ha il suo peso (parte da quello di LoRA Advisor, resta entro i suoi limiti) e un pulsante per
  toglierlo. La parola trigger entra da sola.
- I LoRA della scheda Generazione restano in tutti i passaggi. Quelli scelti **si aggiungono**. Se il LoRA scelto è già
  sulla scheda, in quel passaggio vale il peso scelto, anche se la scheda ha un incremento su quel LoRA.
- Abbassando il numero dei passaggi, le scelte dei passaggi in più restano salvate e non vengono inviate.
- Un LoRA salvato che non è più nell'elenco (cambio di modello o file sparito) resta visibile, segnato, e non viene
  inviato.

### LoRA per tutti i passaggi (aggiunto dopo la prova)

Richiesta: «prima di "Passaggio 1" aggiungi "Tutti i passaggi" così si può aggiungere uno o più Lora uguali per tutti i
passaggi, e solo in questo caso anche il campo per gli incrementi di forza».

- La riga «Tutti i passaggi» ha lo stesso «+»; ogni LoRA ha il peso del primo passaggio, il campo incremento e il
  cestino. Il passaggio *k* usa *peso + (k − 1) × incremento*, tenuto nei limiti del LoRA.
- La scelta di un singolo passaggio vince su quella per tutti; quella per tutti vince sul peso (e sull'incremento) dello
  stesso LoRA sulla scheda.
- Un LoRA per tutti senza incremento, da solo, non basta a inviare la serie (le immagini sarebbero uguali).
- MCP: `all_loras` (testo JSON `[{"file","weight","increment"}]`, sostituisce l'elenco; `[]` lo toglie), `get_status.allPassLoras`.

### Scheduler

- Riga «Scheduler» sotto il sampler, con lo scheduler della scheda e un menù come quello dei sampler: si spuntano
  nell'ordine, al massimo uno per passaggio; i passaggi oltre l'elenco usano quello della scheda. «Proprio» (lo
  scheduler del sampler) è una voce come le altre.
- Un avviso dice quando la scelta viene ignorata: server diverso da quello personalizzato, oppure il sampler di quel
  passaggio è un Substep.

### In comune

- Una serie con soli LoRA o soli scheduler, senza incrementi, si può inviare.
- L'anteprima mostra per ogni passaggio i LoRA (con il peso) e lo scheduler.
- Le scelte si salvano per progetto; uno stato salvato prima di questa versione si carica come oggi.
- Agenti MCP: `set_batch` e `start_batch` accettano `schedulers` (numeri separati da virgole, come `samplers`) e
  `pass_loras` (testo JSON: `[{"pass":2,"file":"…","weight":0.8}]`, che sostituisce tutte le scelte; `[]` le toglie).
  `get_status` elenca i nomi degli scheduler, i LoRA disponibili e le scelte. Tutto è controllato prima di cambiare lo
  stato; `reset` azzera anche queste scelte.

## Cosa cambia nell'app

- Lo scheduler diventa un campo dei passaggi di pipeline e dei contributi (`scheduler`: numero o nome), con il segno del
  contributo sulla riga Scheduler della scheda. Vale anche per le pipeline salvate e gli strumenti MCP dell'app che usano
  quei campi.
- Il contesto per i plug-in dichiara che l'app accetta il campo (`schedulerField`), e `DTHubParameters` porta
  `scheduler`. Con un'app più vecchia Batch Plus non mostra il menù.
- Senza l'elenco dei LoRA nel contesto (app molto vecchia) la sezione LoRA non compare.

## Approcci considerati (LoRA)

1. Un LoRA per passaggio, come il menù dei sampler: rapido, niente combinazioni.
2. **Un elenco per passaggio** (scelto dall'utente): combinazioni, ciascuno col suo peso.

Aggiungere o sostituire i LoRA della scheda: si aggiungono (proposta accettata); per confrontare senza uno di essi lo si
toglie dalla scheda.

## Vincoli

- La logica (scelte, pipeline, anteprima, controlli, salvataggio) con test; testi in italiano e inglese.
- README di Batch Plus (anche «For AI agents (MCP)»), `Plugins/README.md`, `PluginKit/README.md` aggiornati.
- La versione del plug-in si alza solo alla pubblicazione.
- Non riavviare l'app mentre ci sono Run in corso.

## Lasciato a chi costruisce

Aspetto delle righe e dell'elenco dei LoRA (stile DS), come comprimere la sezione con molti passaggi.
