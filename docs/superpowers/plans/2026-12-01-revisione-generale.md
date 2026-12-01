# Revisione generale DT Hub e plug-in (1 dicembre 2026)

Ramo: `revisione-ui-fase1`. Richiesta dell'utente: fare subito gli interventi semplici, lasciare a un secondo passaggio
quelli invasivi. L'elenco non è chiuso: l'utente deve ancora rivedere molti plug-in.

## Regole generali (valgono anche per i plug-in non citati)

1. Card dei plug-in: header scuro `DSPanelHeader`, titolo centrato con simbolo.
2. Pulsante diventato solo simbolo: il nome resta come hint (`help` + `accessibilityLabel`).
3. Cestino sempre arancione (`DS.remove`).
4. Pulsanti che chiamano il LLM: `text.bubble.badge.sparkles.fill` tramite `DSLLMSymbol` (il simbolo è di macOS 27;
   prima: `text.bubble.fill` con una scintilla sovrapposta).

## Scelte fatte senza chiedere (correggibili)

- **Shuffle scena** chiama il LLM: porta il simbolo LLM (regola 4), non il dado.
- Shuffle, Shuffle scena e switch Foto/Arte: applicati a **tutte** le varianti Prompt Master.
- **Riassumi** e **Riassumi tutti** di LoRA Advisor: `text.line.2.summary` (la richiesta specifica vince sulla regola 4).
- **Hi Res**: limite sempre 8192; il campo `highRes` resta leggibile (preset, MCP, plug-in) ma non cambia più nulla.

## Fase 1 (subito)

Kit condiviso: `DSLLMSymbol`, pulsante a solo simbolo, pill di gruppo.

App:
- LLM: il server immagine riparte appena il LLM ha risposto (non più solo al Run).
- Simbolo LLM su Migliora prompt e Prova delle preferenze.
- Generazione: Hi Res sempre attivo, checkbox via; scambia = `rectangle.portrait.rotate`; blocco proporzioni = pulsante
  tondo `lock.rectangle`.
- Control: tra le card Canvas e Moodboard, un color picker con due pulsanti: `arrow.up.square.fill` (immagine alla
  risoluzione del canvas) e `arrow.down.square.fill` (128×128 alla Moodboard).
- Risultati: cestino arancione; Usa come immagine / Aggiungi a Moodboard / Riprendi parametri = tre simboli in una pill;
  spazio = Quick Look nella striscia; Solo preferite senza bubble.
- Metadati: leggere la «Description» di Draw Things quando manca la «UserComment».

Plug-in:
- Header uniforme (LoRA Advisor, Batch Plus con titolo PARAMETRI, Depth & Pose, AI Assistant, Qwen Inpainting,
  Sphere Light, gli altri senza header).
- Cestini arancioni; simbolo LLM.
- Prompt Master (tutte le varianti): Shuffle solo simbolo, Shuffle scena solo simbolo, switch Foto/Arte.
- Depth & Pose: via «Apri…» (lo fa il clic sul riquadro); «Manda a moodboard» = `square.and.arrow.down.on.square`;
  risultati in colonna.
- LoRA Advisor: Cerca pagine = `safari` + numero; Riassumi tutti = `text.line.2.summary` + numero; Trigger da
  controllare = `text.badge.checkmark` + numero; Aggiungi `plus.square.on.square` e Sostituisci `arrow.uturn.right.square`
  in una pill; Importa dalla pagina `square.and.arrow.down.fill` e Riassumi `text.line.2.summary` senza bubble, accanto.

Aggiunte dopo la prova dell'utente: simbolo LLM su «Genera Prompt» in Control; Seamless Pattern con due direzioni
indipendenti (`arrow.up.and.down.square.fill`, `arrow.left.and.right.square.fill`, entrambe = «entrambi», una resta
sempre accesa), «Prepara Run», «Stop», Vista come switch.

## Fase 2 (invasivi, un piano ciascuno)

| # | Intervento | Perché è in fase 2 |
|---|---|---|
| A | Modalità Compare (due immagini selezionate, slider centrale) | vista nuova: zoom, formati diversi, video |
| B | Esplora: selezionare o nascondere le cartelle extra | cambia filtro, persistenza e menu: serve scegliere il comportamento |
| C | Batch Plus: menu LoRA per passaggio | serve il catalogo LoRA al plug-in, builder, sessione salvata, strumenti MCP |
| D | Batch Plus: menu scheduler | lo scheduler non è nel protocollo dei plug-in (PluginKit + app + builder + MCP) |
| E | Tab modelli (VAE / text encoder senza custom.json) | per ultima, con brainstorming e piano dedicati |

## Verifica

Test dei pacchetti, di PluginKit e di ogni plug-in toccato; build dell'app; prova visiva dell'utente.
Versioni di app e plug-in si alzano solo alla pubblicazione.
