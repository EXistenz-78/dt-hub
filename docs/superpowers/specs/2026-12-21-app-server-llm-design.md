# «App Server»: DT Hub apre il server LLM quando serve

Approvato dall'utente il 21 dicembre 2026.

## Scopo
Con «Server API» scelto in Preferenze › LLM, non dover aprire a mano l'app del server (Local Code, LM Studio) prima
di usare un tasto che chiama l'LLM.

## Comportamento
- Sezione Server API: pulsante «App Server» (NSOpenPanel su /Applications, solo app), nome dell'app scelta, ✕ per toglierla,
  nota: il server deve partire da solo all'apertura dell'app. Il percorso e' nelle impostazioni LLM (`serverAppPath`).
- Prima di ogni richiesta (Migliora Prompt, Genera Prompt, Soggetto/Stile, domanda di prova, plug-in, MCP): se il server
  non risponde e c'e' un'app scelta, DT Hub la apre nascosta, senza portarla in primo piano, riprova ogni secondo fino a
  60 s e invia la richiesta appena arrivano i modelli. Il tasto intanto mostra che sta lavorando.
- L'errore di oggi compare solo senza app scelta, se l'app non si apre o allo scadere dei 60 s.
- Il pulsante «Prova» del collegamento non apre nulla.
- Obiettivo escluso: accendere il server dentro l'app; chiuderla.

## Approcci
1. Un controllo unico nel gestore (`LanguageModelManager`), chiamato all'ingresso di ogni percorso. **Scelto**: copre anche
   il server spento dopo che la lista era stata letta.
2. Ritentare dopo l'errore in `OpenAICompatibleService`: non copre il caso piu' comune (server spento all'avvio: la lista dei
   modelli e' vuota e la richiesta non parte mai).
3. Attesa fissa di qualche secondo: o troppo corta o inutilmente lunga.
