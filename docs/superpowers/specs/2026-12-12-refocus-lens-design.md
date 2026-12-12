# Refocus 1.1: obiettivo (diaframma, cat's eye, luci)

Approvato in chat il 12/12/2026.

**Perché:** la sfocatura deve sembrare fatta da un obiettivo: la forma del diaframma nelle macchie di luce, l'«occhio di
gatto» verso i bordi, le luci che diventano dischi.

**Comandi** (modalità *Refocus*, gruppo *Obiettivo*, richiudibile). I valori iniziali danno lo stesso risultato di 1.0.

| Comando | Valori | Iniziale |
| --- | --- | --- |
| Sfocatura massima | 16…64 px a 1600 sul lato lungo | 16 |
| Diaframma | cerchio, oppure 5…9 lamelle | cerchio |
| Rotazione | 0…360° (solo con le lamelle) | 0 |
| Cat's eye | 0…1 | 0 |
| Luci | 0…1 | 0 |

MCP: `set_lens`; `get_status` riporta l'obiettivo. I valori sono ricordati.

**Motore:** il disco è già sommato riga per riga. La forma diventa una tabella di estremi per riga, calcolata sulla CPU per
ogni raggio (riflessa, perché il motore raccoglie invece di spargere). Cat's eye = la forma, spostata di mezzo passo
verso il centro, intersecata con un cerchio spostato di mezzo passo verso l'esterno (il passo cresce con la distanza dal
centro dell'inquadratura intera, anche nelle fasce). Luci = prima di sfocare, in luce lineare, i pixel quasi bianchi sono
amplificati, in proporzione al raggio (a fuoco nulla cambia).

**Scartato:** scalare l'immagine per disegnare dischi grandi (grana e bordi); spargere un disco per pixel (troppo lento).

**Limite:** *Luci* non distingue una lampada da un muro bianco.

**Ordine:** 1) `RFLens` e `RFAperture`; 2) kernel e renderer; 3) stato e fasce; 4) vista, strumenti, documenti; 5) prova a
occhio e tempi; 6) build firmata. Test prima del codice.
