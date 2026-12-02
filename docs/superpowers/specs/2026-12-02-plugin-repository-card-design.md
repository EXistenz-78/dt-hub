# Preferenze › Plug-in: card «Disponibili nel repository»

Richiesta dell'utente: «Card plugin in Preferenze: elenca tutti i plugin disponibili nel repository, e permette di
aggiornare (o eliminare) quelli installati o installare quelli non ancora installati, senza doverli scaricare
manualmente e trascinarli. Resta "Aggiungi..." per l'installazione manuale».

## Intento

Installare e aggiornare un plug-in dall'app, senza scaricare uno zip e trascinarlo. Le voci segnate **(mia)** sono scelte
di chi ha scritto.

## Obiettivi, esclusioni

- Obiettivi: vedere ciò che il repository offre; installare un plug-in non installato; aggiornare uno più vecchio;
  eliminarlo (il cestino della riga che c'è già).
- Esclusi: nuovi canali di distribuzione, account, controllo automatico in background (resta quello all'avvio), versioni
  precedenti dei plug-in, modifica dell'installazione manuale.
- Fallimento: un plug-in installato che non è quello dichiarato, o un file corrotto che si installa lo stesso.

## Comportamento

- L'elenco è quello di `dthub-release.json` della release `latest` (già letto per gli aggiornamenti: id, nome, versione,
  zip, sha256, contratto). Un plug-in non ancora pubblicato lì non compare.
- La card si carica **all'apertura delle Preferenze › Plug-in**, con un pulsante «Ricarica». Senza rete o senza
  manifest la card lo dice e il resto delle Preferenze funziona come oggi. **(mia)** la ricarica a ogni apertura.
- Una riga per plug-in, per nome, con la versione del repository e uno stato:
  - **non installato**: «Installa»;
  - **installato, più vecchio**: «Aggiorna a x.y» (con la versione installata);
  - **installato, aggiornato** (stessa versione o più recente): nessun pulsante;
  - **contratto non supportato** dall'app: pulsante disattivato, con «Richiede un'app più recente».
- Durante il download la riga mostra l'avanzamento; più righe una alla volta. Esito (riuscito o errore, in parole) sulla
  riga.
- Installare o aggiornare usa lo stesso percorso degli aggiornamenti: download, controllo sha256, un solo bundle, id e
  versione uguali a quelli del manifest, installazione e avviso di riavvio come oggi.
- L'eliminazione resta il cestino della lista dei plug-in installati; «Aggiungi…» e il trascinamento non cambiano.
- Un plug-in installato dall'elenco parte **attivo** come uno aggiunto a mano. **(mia)**

## Come

- `PluginCatalog` (HubCore, logica pura, con test): da manifest, versioni installate e contratti supportati, produce le
  righe con lo stato.
- `UpdateController` espone l'elenco del manifest e `installFromRepository(_ id:)`, che riusa `installOne`; il controllo
  silenzioso esiste già.
- Vista: sezione nuova in `PluginsPreferencesView`. Testi in italiano e inglese in `Localizable.xcstrings`.
- Test: stati della card (non installato, più vecchio, aggiornato, più nuovo, contratto non supportato, ordine);
  installazione di un plug-in non installato e aggiornamento, con installer finto; errore (sha256 sbagliato) senza
  installare.

## Approcci considerati

1. **Riusare il manifest della release (scelto)**: nessun servizio nuovo, stesse verifiche degli aggiornamenti.
2. Leggere l'API di GitHub per gli asset: limiti di richieste e nessuna verifica sha256.
3. Un file di catalogo a parte nel repository: da tenere allineato a mano a ogni pubblicazione.

## Lasciato a chi costruisce

Aspetto della card e delle righe (stile DS), posizione rispetto all'elenco degli installati.
