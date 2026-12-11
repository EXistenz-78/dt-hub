# Depth & Pose 1.3: normal map con MoGe-3 e scelta del modello della depth

Approvato dall'utente il 10 dicembre 2026 (con la richiesta di tenere nel pacchetto il modello intero).

## Scopo
Terza mappa del plug-in, **Normals**, accanto a Depth e Posa: per il Moodboard e per la Scrivania. Il modello scaricato porta
anche geometria, maschera e scala, che in questa versione nessuno legge: serviranno al lavoro 3D (reframing, fuoco).

## Non obiettivi
- MoGe-3 non sostituisce Depth Anything: è un'alternativa a scelta.
- Niente rifinitura «sparsa» di MoGe-3: usa operazioni che Core ML non ha e il codice ufficiale non gira su macOS. Non tocca le
  normali.
- Niente esportazione di profondità metrica, punti o focale: la depth esce come immagine grigia.
- Nessuna pubblicazione (modello e plug-in) senza un via libera a parte.

## Strade considerate
- **MoGe-3 ViT-L, modello intero (scelta):** 660 MB, ~0,4 s su M1 Ultra; normali un po' più dettagliate (capelli) di MoGe-2 ViT-L.
- MoGe-3 ViT-L, solo normali: 638 MB. Risparmia 22 MB e butta ciò che servirà.
- MoGe-2 ViT-B: 207 MB, 0,16 s, ma volti e finestre piccole escono lisci.

## Modello (verificato in una prova il 10/12)
- Pesi ufficiali `Ruicheng/moge-3-vitl` (`model.pt`, 1,48 GB), codice `microsoft/MoGe` commit 74fbce0. Licenza dei pesi
  **CC BY-NC-SA 4.0** (solo uso non commerciale); codice MoGe MIT, codice DINOv2 incluso Apache-2.0. *Corretto l'11/12:
  alla conversione (revisione `184008f`) la scheda diceva MIT; i pesi, stesso file, ora stanno in `microsoft/moge-3-vitl`
  con CC BY-NC-SA 4.0.*
- Pacchetto `MoGe3ViTLF16.mlpackage`, fp16, tre funzioni con pesi condivisi: `landscape` 966×728, `portrait` 728×966,
  `square` 840×840.
- Ingresso `image` (RGB 0–255). Uscite: `normal` (immagine RGB: rosso a destra, verde in alto, blu verso chi guarda),
  `points` (Float32 1×3×H×W, mappa di punti a meno di uno shift su z), `mask` (Float32 1×1×H×W, 0–1),
  `metric_scale` (Float32, 1 numero).
- Contro PyTorch: normali 0,2–3° di scarto mediano, profondità ricavata dai punti entro lo 0,1 %, maschera identica.
- Gira su CPU + GPU: il compilatore del Neural Engine si è bloccato per 10 minuti nella prima prova.

## Nel plug-in
- Casella **Normali** accanto a Depth e Posa; scelta ricordata per progetto; spenta al primo avvio e negli stati salvati prima.
- Terzo pulsante di download (≈660 MB), solo se il modello manca; stessa procedura degli altri (dimensione, SHA-256,
  compilazione, niente a metà). Release `moge-3-vitl-coreml` di `EXistenz-78/dt-hub`.
- Forma d'ingresso: larghezza/altezza > 1,15 orizzontale, < 0,87 verticale, altrimenti quadrata; immagine adattata senza
  deformarla, il riempimento si taglia via. La mappa esce alla misura dell'immagine (lato lungo massimo 2048).
- Lo sfondo resta (la maschera non si applica).
- Moodboard: nome *Normal*, dopo Depth e Pose. Scrivania: `Normal 001.png`.
- MCP: `make_maps` accetta `normal`; `get_status` dice modello e mappa.

## Scelta del modello della depth (richiesta dell'11/12)
- Selettore **Depth Anything | MoGe-3** sotto le caselle, attivo con Depth spuntata; ricordato per progetto; Depth Anything al
  primo avvio e negli stati salvati prima.
- Confronto del 10/12 su sei foto: Depth Anything tiene meglio i dettagli fini (raggi, capelli, pelo), MoGe-3 stacca di più il
  soggetto dallo sfondo. Per questo restano entrambi.
- Il download di MoGe-3 è uno solo per depth e normali; con le due spuntate il modello gira una volta.
- Depth da MoGe-3: si ricava lo shift di z (minimi quadrati a una incognita su 64×64 punti validi, focale in forma chiusa, come
  `recover_focal_shift`), poi 1/z, stirato tra i percentili 0,2 e 99,8: vicino chiaro, come Depth Anything. La maschera
  moltiplica in modo graduale (niente soglia netta), per evitare le chiazze frastagliate sugli sfondi uniformi (da controllare
  dal vivo).
- MCP: `make_maps` accetta `depth_model` (`depth_anything` o `moge`); `get_status` lo dice.

## Lasciato a chi costruisce
Testi, disposizione delle tre caselle nel pannello da 320 pt, struttura dei test.

## Aggiunta dopo la revisione: Depth Anything 3 (approvata l'11 dicembre)

- La depth passa a **Depth Anything 3 Mono Large** (Apache 2.0, circa 670 MB), al posto di V2 Base. Sulle foto di prova:
  volti, ciocche e superfici riflettenti migliori; DA3-Base scartato (buca la figura cromata).
- Cinque ingressi (896×896, 1036×784, 784×1036, 1036×588, 588×1036), su GPU. La foto si **stira** al formato più vicino:
  con i bordi neri DA3 li legge come oggetti vicinissimi (correlazione scesa fino a 0,29), stirando resta sopra 0,998.
- Cielo (punteggio ≥ 0,3) nero. L'uscita è già un'immagine 0–1, come prima.
- Release `depth-anything-3-mono-large-coreml`. Chi viene dalla 1.2 continua col V2 finché non preme «Aggiorna il modello
  della depth»; a quel punto il vecchio si cancella. (Il V2 a 1372×1036 provato prima non è mai stato pubblicato.)
