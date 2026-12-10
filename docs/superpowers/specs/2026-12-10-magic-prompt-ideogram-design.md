# Magic prompt di Ideogram in «Migliora prompt»

Data: 10 dicembre 2026. Stato: approvato.

## Perché

Ideogram 4 e 4.6 rendono molto meglio con un prompt in JSON. Ideogram pubblica una LoRA per Qwen3-VL-8B che lo scrive. Nelle prove, con lo stesso modello di immagine, i JSON della LoRA hanno dato risultati nettamente migliori del testo breve e del Qwen senza LoRA.

«Migliora prompt» resta un comando manuale: il JSON si rivede prima di generare, si può generare senza usarlo, e Prompt Master I4 dà il controllo puntuale.

## Obiettivo e limiti

Con un modello della famiglia `ideogram_4` (4.0 e 4.6), «Migliora prompt» scrive il JSON con la LoRA, agganciata al volo al Qwen già in uso.

Fuori da questo lavoro:

- l'editing con immagini di riferimento (tappa 2, prompt `image_to_image`);
- il pulsante «Genera prompt», i plug-in e le loro richieste all'LLM;
- scaricare o distribuire la LoRA da DT Hub (licenza non commerciale di Ideogram);
- LM Studio come sorgente: non permette di agganciare LoRA.

## Strade considerate

| Strada | Pro e contro | Esito |
|---|---|---|
| LoRA agganciata al volo | un solo LLM, 1,7 GB in più su disco; codice specifico in DT Hub, nella prova più lenta | **scelta** |
| Modello fuso Qwen + LoRA | meno codice e più veloce; un secondo LLM da 9 GB, pesi riscritti a 8 bit | scartata |
| Qwen con i prompt di sistema `.txt` | nessuna LoRA; JSON poveri, 3 validi su 4 | scartata |
| Plug-in separato | il comando c'è già | scartata |

## Quando si attiva

Servono tutte e tre le condizioni. Altrimenti «Migliora prompt» si comporta come oggi.

1. La famiglia del modello di immagine è `ideogram_4`.
2. L'LLM scelto dalle assegnazioni di Impostazioni › LLM è una cartella locale. La scelta dell'LLM non cambia.
3. Dentro la sua cartella c'è `magic_prompt_lora/` con `adapter_config.json`, `adapter_model.safetensors` e `system_prompts.json` (chiavi `text_to_image_brief` e `text_to_image_caption`). File mancanti o illeggibili contano come assenti.

`generation_config.json` nella stessa sottocartella è facoltativo. Valori predefiniti: temperatura 0,7, top_p 0,8, top_k 20, massimo 4096 token.

## Cosa succede

1. DT Hub carica il Qwen come sempre e aggancia la LoRA (circa 1 secondo, 0,85 GB di memoria in bfloat16; scala = `lora_alpha / r`).
2. Prima richiesta: sistema `text_to_image_brief`, utente `Aspect ratio: L:A\nPrompt: <testo>`. Le proporzioni vengono da larghezza e altezza impostate, ridotte ai minimi termini.
3. Dalla risposta JSON si prende `prompt`.
4. Seconda richiesta: sistema `text_to_image_caption`, utente `Aspect ratio: L:A\nPrompt: <quel testo>`.
5. Dal JSON finale si tolgono `aspect_ratio` e i `bbox`. L'ordine delle chiavi resta quello dello schema Ideogram; negli elementi `type`, `text`, `desc`.
6. Il JSON, su una riga, va nel campo del prompt. Il prompt negativo non cambia. Annulla funziona come sempre.
7. La LoRA viene staccata, anche in caso di errore o interruzione.

Nessun'altra richiesta all'LLM (plug-in compresi) deve poter usare il modello mentre la LoRA è agganciata: aspetta la fine.

Lo stesso percorso vale per `enhance_prompt` via MCP.

## Casi particolari

| Caso | Comportamento |
|---|---|
| Immagine iniziale o Moodboard attive | si usa solo il testo, con una nota nuova: «Il magic prompt di Ideogram usa solo il testo: le immagini non sono state inviate.» Con un modello di editing (Ideogram 4.6, dalla tappa 2 del 10/12/2026) il magic prompt invece non si usa: si segue il Migliora prompt normale, che vede le immagini. |
| Risposta che non è il JSON atteso (una delle due richieste) | errore «nessuna risposta» già esistente; il testo resta |
| LoRA non adatta al modello (dimensioni o livelli diversi) | errore di caricamento con il motivo; il testo resta; il modello resta utilizzabile senza LoRA |
| RUN premuto durante l'operazione | vale la regola di oggi per l'LLM; il testo resta |
| Nel campo c'è già un JSON (anche di Prompt Master I4) | viene riscritto come un testo qualsiasi, riquadri compresi; Annulla lo ripristina |

Attivazione e stato di avanzamento: stesso pulsante e stessa rotellina di oggi.

## Installazione sul tuo Mac

La cartella `magic_prompt_lora` va copiata in `/Volumes/LLM-VLM/MLX/mlx-community/Qwen3-VL-8B-Instruct-4bit/`. La copio io a lavoro finito. Il modello fuso in `MLX/Ideogram/` non serve più: lo elimini tu quando vuoi.

La memoria richiesta per caricare l'LLM non cambia: la sottocartella non entra nel conteggio.

## Come si verifica

- Test senza modello: riconoscimento della cartella, condizioni di attivazione, le due richieste, pulizia del JSON, casi di errore.
- Prova con il modello vero: aggancio di tutti i 368 livelli, JSON valido, risposta identica a prima dopo il distacco.
- Da misurare nella versione normale dell'app: il tempo per prompt (nella prova, in versione di test, 72–110 secondi).

## Decisioni mie, da controllare

- La posizione della LoRA dentro la cartella del Qwen.
- Un JSON già presente nel campo viene riscritto, senza chiedere conferma.
- JSON su una riga, come nella pipeline ufficiale.

Il resto (nomi, divisione del codice) lo decide chi scrive il piano. Ideogram 4.0 non è stato provato con la LoRA.
