# Drawer di sinistra: Coda unita a Run, e deposito di snippet — design

Data: 2026-12-08. Stato: da approvare. Ramo: `drawer-coda-snippet`.
Modifica `2026-10-27-coda-generazioni-design.md` (le voci riuscite non restano più in lista).

## 1. Scopo

1. Mentre una generazione è in corso si possono accodare le successive, senza aspettare la fine per premere Start.
2. Avere nel drawer un deposito di testi riusabili da trascinare nei campi di testo.

**Non si fa:** una coda globale tra progetti, categorie o ricerca negli snippet, sincronizzazione, nuovi strumenti MCP per
gli snippet. **Sarebbe un fallimento:** una lista di coda che si riempie di generazioni riuscite, o un Run che si comporta
diversamente da oggi.

## 2. Approcci

**Coda e Run**
- A. La coda si aggancia al Run in corso: il Run non compare in lista.
- **B. Ogni Run è una voce della coda** (scelto dall'utente), con la modifica: le voci riuscite spariscono.

**Come realizzare B** (scelta mia)
- Far passare Run dalla coda (cattura, ripristino sulle tab, Run): scartato, il ripristino riscrive Control e disturba
  annulla, modifica locale e modalità incrementale.
- **La coda segue il Run:** il Run parte come oggi; la coda ne registra una voce, ne aspetta la fine e prosegue.

**Snippet:** una sola via sensata: file JSON proprio e trascinamento di testo di sistema, così i campi dei plug-in lo
accettano senza modifiche.

## 3. Coda

### 3.1 Comportamento deciso dall'utente
- Ogni Run compare in lista con la rotella.
- Con una generazione in corso, **+** mette la configurazione attuale in coda dietro al Run, e parte da sola.
- Ogni voce finita bene **sparisce** (Run o Start che sia). Restano quelle interrotte.

### 3.2 Proposte mie, da confermare
| Caso | Comportamento |
|---|---|
| Voce finita con errore | Resta, con la X arancione e il motivo. |
| Stop (in alto, ⌘. o nel drawer) | Ferma tutto. La voce interrotta e quelle accodate restano in attesa. |
| Errore del Run | Le voci accodate partono lo stesso. |
| Voci già ferme in lista quando premi Run | **Non partono.** Dopo un Run partono solo le voci aggiunte con + mentre girava. Le altre aspettano Start. |
| Start | Come oggi: esegue tutte le voci in attesa; i + premuti intanto si accodano. |
| Dove sta il + | Nel drawer e, durante una generazione, anche accanto a Stop in alto. |
| + senza nulla in corso | Aggiunge e basta. |

```
Header:  … [⚙︎] [↪︎] [ + ] [ ■ Stop 12/30 ]

Drawer:  ◌ 1. un faro al tramonto…     ← il Run in corso
         ○ 2. lo stesso, di notte…     ← partirà dopo
         ○ 3. ritratto interrotto…     ← fermo, aspetta Start
```

Quando parte la voce successiva, Generazione e Control vengono riempite con il suo contenuto (come oggi con Start): le
modifiche non accodate si perdono.

### 3.3 Dettagli di realizzazione
- `QueueStore`: una voce riuscita viene rimossa con la sua cartella. Le voci `done` salvate da versioni precedenti
  vengono rimosse alla lettura. `QueueStatus.done` resta leggibile nel formato.
- `QueueRunner` ha due modi: **tutte** (Start) e **catena** (dopo un Run: solo le voci della catena, nell'ordine della
  lista). Stop svuota la catena.
- Un solo punto d'ingresso per Run (pulsante, ⌘↩, strumenti MCP): cattura la voce, chiama `generation.run()`, consegna la
  fine al runner. La cattura avviene prima del Run, perché una pipeline guidata si consuma partendo.
- Se la voce del Run non si può catturare (plug-in guidato che non supporta la coda, immagine non copiabile) **il Run parte
  lo stesso**, senza riga in lista; i + successivi si accodano comunque.
- Un + premuto prima della fine del Run entra in catena anche se la cattura finisce dopo.
- La voce del Run tiene il seed casuale come casuale: rieseguendola il seed è nuovo.
- Un `session.end` di una pipeline guidata aspetta senza limite anche quando il Run ha voci in catena.
- Clic su una voce (ricarica nelle tab) e Svuota restano disattivati mentre qualcosa è in esecuzione. È un cambio per il
  clic: oggi durante un Run semplice è permesso.
- Cambio di progetto bloccato finché la catena non è finita (come oggi per la coda).
- MCP: `queue_add` non entra nella catena (una voce dell'agente non deve partire senza essere contata nel budget) e resta
  rifiutato durante uno Start. Il lavoro di un `run` dell'agente risulta finito quando l'app torna ferma, catena
  dell'utente compresa.

## 4. Snippet

### 4.1 Il drawer
In cima al drawer un selettore **Coda | Snippet**; la scelta si ricorda. Il pulsante in alto apre e chiude il drawer come
oggi. Larghezza invariata.

```
[ Coda | Snippet ]
Nome       [______________]
Contenuto  [              ]
           [______________]
                  [ Salva ]
──────────────────────────
▾ Luci                  ⋯
    ora blu
    controluce
▸ Obiettivi             ⋯
  firma finale
[ + Nuovo gruppo ]
```

### 4.2 Richiesto dall'utente
- Due campi, Nome e Contenuto; sotto, l'elenco che mostra solo i nomi.
- Clic su uno snippet: il contenuto in un pop-up.
- Trascinando uno snippet in un campo di testo lungo se ne incolla il contenuto (nel punto in cui lo si lascia).
- Gruppi con un nome; ci si trascinano dentro gli snippet; i gruppi si chiudono e aprono.

### 4.3 Proposte mie, da confermare
- Gli snippet valgono **per tutti i progetti** (la coda resta per progetto).
- **Salva** è attivo con nome e contenuto non vuoti.
- Il pop-up ha **Copia**, **Modifica** (riporta lo snippet nei due campi; Salva lo sovrascrive; Annulla lascia stare) ed
  **Elimina** con conferma.
- Per togliere uno snippet da un gruppo lo si trascina fuori, sulla parte senza gruppo.
- Gruppi: rinomina ed elimina dal menu. Eliminando un gruppo i suoi snippet **restano**, senza gruppo.
- Ordine alfabetico per gruppi e snippet; niente riordino a mano.
- Nomi uguali ammessi.

### 4.4 Dettagli di realizzazione
- `HubKit`: `Snippet {id, name, text, groupID?}`, `SnippetGroup {id, name, isCollapsed}`, lettura tollerante.
- `HubCore`: `SnippetStore` (`@MainActor @Observable`) su `Application Support/DT Hub/snippets.json`, scrittura atomica.
  Un file illeggibile non va mai sovrascritto: viene tenuto da parte prima di scriverne uno nuovo.
- `App`: `SnippetPanel` accanto a `QueueSidebar`; il contenitore del drawer sceglie quale mostrare.
- Il trascinamento porta due rappresentazioni: testo semplice (per i campi) e un tipo privato con l'id (per i gruppi).
- Testi in `App/Localizable.xcstrings` (it/en).

## 5. Test e verifica
- `HubKit`/`HubCore`: formato e store degli snippet (aggiungi, modifica, elimina, gruppi, persistenza, file rovinato);
  `QueueStore` (rimozione delle riuscite); `QueueRunner` (catena: successo, errore, Stop, voci ferme che non partono,
  + durante Start).
- App di prova: due Run accodati con +; Stop a metà; drawer chiuso con il + in alto; trascinamento nel Prompt, nel
  negativo, in un campo di un plug-in con `TextEditor` e in uno con editor proprio; trascinamento dentro e fuori un gruppo.
- Nessuna pubblicazione e `/Applications/DT Hub.app` non si tocca.
