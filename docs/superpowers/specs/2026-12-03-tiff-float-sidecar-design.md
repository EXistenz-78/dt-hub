# TIFF float accanto al PNG — design breve

## Scopo
Come JPEG+RAW nelle fotocamere: conservare, oltre al PNG a 8 bit, l'uscita del VAE prima della
riduzione a 8 bit, per la post-produzione (Photoshop, Affinity, Krita, GIMP).

## Obiettivi
- Opzione "Salva anche TIFF float", spenta di default.
- PNG invariato (resta il file di riferimento per metadati e galleria).
- TIFF RGB float a 32 bit, sRGB **lineare**, stesso nome e stessa cartella del PNG.
- RGB: `v = (x + 1) / 2`, poi decodifica sRGB → lineare estesa col segno, senza clamp. Alpha float, non convertito.
- Badge in galleria sulle immagini in doppio formato.
- Cestinando l'immagine va nel cestino anche il TIFF.

## Modifiche dopo la prova (3 dicembre 2026)
- Il badge dice `+TIFF`.
- L'opzione sta nella card Output delle impostazioni avanzate di Generazione (sempre visibile), non nelle Preferenze.
- Trascinamento, «usa come immagine» e Moodboard inviano il PNG (invariato).

## Non obiettivi
- Video.
- Precisione piena in ingresso: start image e moodboard restano a 8 bit.
- Modifiche al server.
- Recupero di immagini già salvate.

## Vincoli
- Tutto lato DT Hub: il tensore FP16 arriva già dal server; la riduzione a 8 bit avviene in
  `TensorCodec.dtTensorToCGImage` (pacchetto DrawThings-Swift).
- Un errore nel salvare il TIFF non deve far perdere il PNG.

## Approcci considerati
- PNG 16 bit al posto del PNG 8 bit: cambia il file principale, perde i fuori intervallo. Scartato.
- EXR: di norma lineare, richiede una conversione e i programmi lo trattano in modo diverso. Scartato.
- TIFF 16 bit float: metà peso, ma `(x + 1) / 2` arrotonda. Scartato.
- **TIFF 32 bit float come file aggiuntivo (scelto).** Circa 12 MB a 1024², 50 MB a 2048².

## Da verificare
- Primo passo: file di prova a 32 bit aperto in Photoshop e Affinity.
- Compressione senza perdita disponibile in ImageIO.
- Se il server limita i valori a -1…+1 prima di spedirli; se il suo formato compresso è senza perdita.
- Percorso del motore locale: arriva lo stesso tensore float?
- Cosa fare per i risultati ricomposti nell'app (Local Edit, plugin): calcolati a 8 bit, quindi
  proposta: nessun TIFF.

## Esito delle prove (3 dicembre 2026)
- Una generazione reale (Krea 2 Turbo 8 bit, 512×512, scena ad alto contrasto, server atelier-fork-f4d03b02):
  min -0,9951, max 0,9990, nessun valore fuori da -1…1. Un solo campione, un solo modello.
- Nel sorgente del fork alcuni decoder limitano esplicitamente i valori (`FirstStage.swift`, es. quello trasparente);
  non verificato quale limiti per ogni famiglia. Aspettarsi dal TIFF più precisione, non recupero di luci/ombre.
- Il tensore finale arriva compresso con fpzip (0xf7217). Non verificato se la precisione usata sia senza perdita.
- Il motore locale non esiste in DT Hub: le immagini arrivano solo dal server.
- Photoshop: un TIFF float con valori codificati sRGB viene letto come lineare (toni sbagliati). Con valori lineari
  l'utente lo vede praticamente uguale al PNG, e le sfumature restano senza scalini. Affinity non provato.

## Lasciato a chi implementa
Dove mettere l'opzione, aspetto del badge, come far arrivare il tensore fino al salvataggio.
