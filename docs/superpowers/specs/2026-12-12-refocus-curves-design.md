# Refocus: curve per la mappa di profondità e per la sfocatura

Approvato in chat il 12/12/2026. Si appoggia al motore a livelli (64 fette, composte dal fondo).

**Perché:** la distribuzione dei piani e la quantità di sfocatura vanno regolate a occhio, come con le curve di Photoshop.

**Scheda:** selettore *Mappa di profondità | Refocus*; in entrambe l'immagine in alto e l'editor di curve sotto.
- Mappa di profondità: la mappa in grigio (dopo la curva), l'istogramma dietro la curva, la scelta DA3 / MoGe-3. La curva
  va dalla profondità del modello (0 lontano, 1 vicino; per DA3 già in scala logaritmica) al valore che viene tagliato in
  64 livelli. Parte da una retta; una per modello, ricordata.
- Refocus: in ascisse i 64 livelli (fondo → primo piano), in ordinate la sfocatura (0 … raggio massimo). Il clic sceglie il
  livello a fuoco e **la curva scorre con lui**: la forma è memorizzata relativa al livello a fuoco (scarto da -63 a +63).
  Il cursore della profondità di campo non c'è più. I livelli si ricalcolano tornando in Refocus.

**Editor:** componente SwiftUI proprio; punti trascinabili, doppio clic aggiunge o toglie, trascinare un punto fuori dal
riquadro lo toglie (restano almeno due); interpolazione cubica monotona fra i punti (la curva in sé può salire e scendere);
pulsante Ripristina.

**MCP:** `set_depth_of_field` sostituito da `set_depth_curve` e `set_blur_curve` (stringa "x:y, x:y…", `default` ripristina);
`get_status` riporta le due curve e il livello a fuoco.

**Scartato:** 64 cursori a equalizzatore (troppo stretti nella scheda); curva fissa sui livelli assoluti (il clic non
servirebbe più).

**Ordine di lavoro:** 1) modello `RFCurve` e geometria dell'editor; 2) motore e stato; 3) vista; 4) strumenti e documenti;
5) verifica, build firmata, installazione. Ogni passo con test prima del codice.
