# Esplora: mostrare e nascondere le cartelle

Approvato dall'utente il 1 dicembre 2026 (intervento B del piano `2026-12-01-revisione-generale.md`).

## Intento

«Le cartelle extra devono poter essere selezionate per vedere solo il loro contenuto, o nascoste dal pool generale.»
Forma chiesta dall'utente: un'icona occhio a sinistra del nome di ogni cartella; clic mostra o nasconde, ⌥+clic mostra
solo quella (o, se è già l'unica, nasconde lei e mostra le altre).

## Comportamento

- Il pulsante «Cartelle» apre un **pannellino** (popover) al posto del menù di oggi.
- Righe: **Progetti** (le immagini della cartella di uscita; non si rimuove), un separatore, poi le cartelle extra.
- Ogni riga: occhio (`eye` / `eye.slash`), nome; il percorso completo compare passando il mouse. Le cartelle extra hanno a
  destra il cestino arancione, che le toglie dall'elenco senza cancellare file. Senza cartelle: «Nessuna cartella aggiunta».
- **Clic** sull'occhio: mostra o nasconde le immagini di quella riga.
- **⌥+clic**: se la riga è già l'unica visibile, la nasconde e mostra tutte le altre; altrimenti mostra solo lei.
- La scelta resta salvata alla riapertura. Se qualcosa è nascosto, il pulsante «Cartelle» è acceso.
- Ricerca e «Solo preferite» agiscono sulle sole immagini visibili; la selezione perde ciò che si nasconde.
- Un'immagine dentro la cartella di uscita appartiene a Progetti. Altrimenti appartiene alla cartella extra **più
  profonda** che la contiene.
- Una cartella rimossa e aggiunta di nuovo torna visibile. Una cartella appena aggiunta è visibile.
- Se tutto è nascosto, la griglia mostra lo stato vuoto di oggi.

## Approcci considerati

1. **Popover** (scelto): permette il clic e l'⌥+clic sull'icona.
2. Menù di sistema: un'icona accanto al nome di un sottomenu non riceve un clic proprio.

## Vincoli

- La logica (appartenenza, filtro, regole dei clic, salvataggio) sta in `HubCore`, con test.
- La scelta si salva in `gallery-hidden.json`, accanto a `gallery-folders.json`, che non cambia formato.
- Testi nuovi in `App/Localizable.xcstrings` (en e it).
