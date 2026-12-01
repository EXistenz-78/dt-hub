# Risultati: modalità Compare

Approvato dall'utente il 1 dicembre 2026 (intervento A del piano `2026-12-01-revisione-generale.md`).

## Intento

Confrontare due risultati nella vista grande, sovrapposti, con un cursore al centro. Richiesta originale: «nella striscia
dei risultati: selezionando due immagini, si attiva una modalità compare, ovvero nella vista grande le immagini
sovrapposte e slider al centro».

## Comportamento

- Si attiva da sola quando nella striscia sono selezionate **esattamente due** immagini.
- Le due immagini occupano la stessa area: a sinistra del cursore si vede **A**, a destra **B**. Il cursore parte al centro
  e si trascina dalla maniglia. Etichette A e B negli angoli, e sulle due miniature della striscia (chiesto dopo la prova).
- **A è la più vecchia** delle due, **B la più recente** (nella striscia la più recente è prima), qualunque sia l'ordine dei clic.
- Rotella, pizzico e trascinamento muovono le due immagini **insieme** (lo zoom di oggi, `ResultZoom`); doppio clic: vista
  intera. Il cursore resta al suo posto nella finestra mentre le immagini si ingrandiscono.
- Entrambe le immagini si caricano a **piena risoluzione** dal file (la striscia tiene in memoria, per ogni risultato
  salvato, una copia ridotta a 2048 px).
- Proporzioni diverse: ognuna adattata intera e centrata, senza ritagli né deformazioni.
- Non si attiva con 1, o 3 e più immagini, se una delle due è un video, o durante una generazione.
- La barra in basso, la barra spaziatrice, ⌫ e la barra laterale si comportano come oggi con due immagini selezionate.
- Solo nella striscia dei Risultati, non in Esplora.

## Approcci considerati

1. **Dentro la vista grande, riusando lo zoom** (scelto).
2. Immagini affiancate: non è quello richiesto.
3. Finestra separata: duplicherebbe selezione e zoom.

## Vincoli

- Testi nuovi in `App/Localizable.xcstrings` (en e it).
- La logica pura (quando si attiva, quale è A, posizione del cursore) sta in `HubCore`, con test; la vista nell'app.
- Nessun cambiamento al protocollo dei plug-in né agli strumenti MCP.

## Lasciato a chi costruisce

Aspetto della maniglia e delle etichette (stile DS), margini, come tenere in memoria le due immagini caricate.
