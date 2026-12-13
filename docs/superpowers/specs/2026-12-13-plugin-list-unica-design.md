# Preferenze › Plug-in: lista unica

**Scopo:** un plug-in installato oggi compare due volte (elenco installati e «Disponibili nel repository»). Una sola lista.

## Comportamento (approvato dall'utente)
- Una riga per plug-in, in ordine alfabetico; intestazione «Plug-in» con Ricarica.
- Installato: nome e versione, stato e ultimo avviso, switch e cestino; «Aggiorna a x.y» sulla riga quando c'è.
- Non installato: «Installa»; se richiede un'app più recente, l'avviso al posto del tasto.
- Dopo il cestino la riga resta con «Installa» se il plug-in è nel repository, altrimenti sparisce.
- Plug-in aggiunti a mano o danneggiati: nella stessa lista.
- Repository irraggiungibile o non letto: gli installati si vedono comunque, avviso in fondo.
- «Aggiungi…», trascinamento e riavvio invariati. Nessun cambio a installazione, rimozione, MCP o plug-in.

## Approcci
1. **Unione in `PluginCatalog` (HubCore), vista a una sola sezione** (scelto): testabile.
2. Unione dentro la vista: meno codice, senza test.

Ordine: alfabetico (scelto), non «installati prima», così le righe non si spostano.
