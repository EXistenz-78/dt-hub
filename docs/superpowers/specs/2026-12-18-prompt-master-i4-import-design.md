# Prompt Master I4 1.6: importazione del prompt dalla Generazione

## Intento
Il plug-in scriveva soltanto. Ora legge anche il JSON di Ideogram 4 che sta nel prompt della Generazione, per modificarlo.
Solo il plug-in: l'app (che gia' manda `prompt` nel contesto) non cambia.

## Regole
- Valido: un oggetto JSON con almeno uno tra `high_level_description` (testo), `style_description`, `compositional_deconstruction`
  (oggetti). Testo semplice e altri JSON sono ignorati.
- L'importazione sostituisce il contenuto della scheda (descrizione, modo, liste, palette, sfondo, elementi, JSON a mano).
  Con del contenuto gia' presente il pulsante chiede conferma.
- Modo: `art_style` presente -> Art, altrimenti Photo.
- `aesthetics`, `lighting`, `photo`/`art_style`, `medium`: nuovo campo di testo per sezione. Se il testo coincide con i nomi
  inglesi di termini (stesso ordine) si spuntano i termini e il campo resta vuoto. I termini scelti si aggiungono al testo.
- Ogni campo importato risulta «scritto» (l'LLM non lo riscrive finche' non cambia).
- `bbox` non valida -> elemento senza posizione. Colori non validi scartati; massimo 16 (stile) e quello degli elementi.
- Cambiando Photo/Art il testo di Photo/Art style si svuota, come i suoi termini. Shuffle e Svuota: Shuffle tocca solo i
  termini, Svuota anche i testi.
- MCP: strumento `import_json` (edit), argomento `json` facoltativo (senza: il prompt della Generazione), come Prompt Master Ming. `set_brief` accetta i quattro testi liberi.

## Approcci
1. Campo di testo per sezione (scelto): nulla va perso, coerente con lo sfondo.
2. Solo spunte: le frasi libere andrebbero perse.
3. Smistare con l'LLM: inutile, il JSON ha gia' le chiavi separate.
