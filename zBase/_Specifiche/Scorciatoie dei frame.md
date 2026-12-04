---
area: Scorciatoie dei frame
progetto: zBase
aggiornato: 2026-12-03
rilascio: Ticket_Gesty/381 - [Gesty.exe - PAOLO] Relazione violata tra le tabelle Grs Imp/001
---

# Scorciatoie dei frame

Questa specifica descrive a quale frame spetta una scorciatoia da tastiera (F9 Elimina, F7 Inserisci, F6 Modifica, F5 Aggiorna, Ctrl+A e le altre azioni dei frame) quando una form contiene più frame con le stesse azioni: viste (`TzDbView`), pivot (`TzDbPivot`), grafici (`TzDbChart`), viste record (`TzDbRecordView`), calendari (`TzDbScheduler`), alberi (`TzDbTree`). Il codice è in `zBase\zFocusedAction.pas` (`IzShortCutConsumer`, `TzFocusedAction`, `FrameConsumatore`, `ScorciatoiaDiUnAltroFrame`, `CollegaBarraAlFuoco`); i sei frame dichiarano `IzShortCutConsumer`, usano `TzFocusedAction` per le azioni del proprio `.dfm` e collegano il proprio `dxBarManager` nel costruttore. Lo usano WT, Gesty e gli strumenti che costruiscono le form con questi frame. Descrive il comportamento atteso, non il codice.

**Come funziona.** Un tasto premuto arriva ai pulsanti per due strade, nell'ordine: prima l'aggancio di tastiera di DevExpress, che cerca un pulsante con quella scorciatoia nelle barre di tutti i `TdxBarManager` attivi; poi la VCL, che smista la scorciatoia fra le ActionList della form. Le due strade devono dare lo stesso risultato: la scorciatoia spetta al frame che contiene il controllo col fuoco. Il frame che la riceve la consuma anche se l'azione è disabilitata o nascosta, così il tasto non finisce a un altro frame.

**Test che coprono quest'area.** `zPack\_UnitTest\_src\Test.zFocusedAction.pas` (`TTestFocusedAction`): ZBASE-SCO-001 e 002. ZBASE-SCO-003 e 004 richiedono una form a video e un tasto premuto sulla tastiera vera: la sonda di collaudo (`zapp`) spedisce i tasti senza passare dall'aggancio di tastiera di DevExpress e non riproduce il difetto del #381 nemmeno senza correzione (prova del 2026-12-03), quindi si verificano a mano.

## ZBASE-SCO-001 Frame del fuoco
Il frame del fuoco è il frame `IzShortCutConsumer` più interno che contiene il controllo col fuoco, compreso il caso in cui il controllo sia il frame stesso. Se il controllo non sta dentro nessun frame `IzShortCutConsumer` (un campo della form, una scheda di dettaglio), o se nessun controllo ha il fuoco, il frame del fuoco non c'è. Un frame annidato dentro un altro (una vista dentro un pannello di un'altra vista) è un frame a sé: il fuoco dentro di lui è suo, non del frame che lo contiene.

### Scenario: frame annidato
- **Dato** il frame C dentro il frame A, e il fuoco in un campo di C
- **Quando** si cerca il frame del fuoco
- **Allora** è C

### Scenario: fuoco fuori dai frame
- **Dato** il fuoco in un campo della form che non sta in nessun frame
- **Quando** si cerca il frame del fuoco
- **Allora** non c'è

## ZBASE-SCO-002 La scorciatoia spetta al frame del fuoco
Una scorciatoia di un frame spetta a un altro frame quando esiste un frame del fuoco (ZBASE-SCO-001) e non è quel frame. Senza frame del fuoco vale lo smistamento normale della VCL e di DevExpress: risponde il primo pulsante o la prima azione abilitata con quella scorciatoia.

### Scenario: fuoco in un'altra vista
- **Dato** una form con la vista Risorse (con Elimina) e la vista degli allegati (senza Elimina), e il fuoco nella griglia degli allegati
- **Quando** si chiede se F9 della vista Risorse spetta a un altro frame
- **Allora** sì

### Scenario: fuoco nel proprio frame
- **Dato** il fuoco nella griglia della vista Risorse
- **Quando** si chiede se F9 della vista Risorse spetta a un altro frame
- **Allora** no

## ZBASE-SCO-003 Azioni dei frame (strada della VCL)
Le azioni del `.dfm` dei frame sono `TzFocusedAction`. Con una scorciatoia:
- fuoco in un altro frame `IzShortCutConsumer`: l'azione non risponde e il tasto resta a quel frame;
- fuoco nel proprio frame: l'azione si esegue se può; il tasto è consumato anche se l'azione è disabilitata o nascosta, salvo che nella stessa ActionList ci sia dopo di lei un'altra azione con la stessa scorciatoia (in `TzDbView` Ctrl+A appartiene sia a `EditSelectAll` sia a `actSelezionaTutto`);
- fuoco fuori da ogni frame: l'azione si comporta come una `TAction` della VCL.

Fuori dalle scorciatoie (clic su un pulsante, esecuzione da codice) l'azione si esegue come una `TAction` qualunque.

### Scenario: vista in sola lettura
- **Dato** una form con due viste, la prima modificabile e la seconda in sola lettura, e il fuoco nella seconda
- **Quando** l'utente preme F9
- **Allora** non si cancella niente: nessuna domanda di conferma, in nessuna delle due viste

## ZBASE-SCO-004 Pulsanti delle barre (strada di DevExpress)
Un pulsante della barra collegato a un'azione ne prende la scorciatoia principale (non le `SecondaryShortCuts`), e l'aggancio di tastiera di DevExpress la cerca nelle barre di tutti i `TdxBarManager` attivi, prima della VCL. Per questo ogni frame collega il proprio `dxBarManager` (`CollegaBarraAlFuoco`): quando la scorciatoia spetta a un altro frame (ZBASE-SCO-002) la barra ignora il tasto (`IgnoreKeyStroke`), nessun suo pulsante viene premuto, e il tasto prosegue verso la form, dove decide ZBASE-SCO-003. Con il fuoco nel proprio frame, o fuori da ogni frame, la barra risponde come prima. Un gestore `OnHandleKey` già assegnato al `dxBarManager` del frame resta e viene chiamato per primo; se dichiara il tasto gestito, la barra non lo ignora.

La regola nasce dal Mantis Gesty #381: nella form Risorse, con il fuoco negli allegati di un incarico (vista senza Elimina), F9 ha premuto il pulsante Elimina della vista Risorse e Gesty ha tentato di cancellare la risorsa; l'ha fermato solo una chiave esterna del database.

### Scenario: F9 negli allegati dell'incarico
- **Dato** la form Risorse con una risorsa selezionata e il fuoco nella griglia degli allegati dell'incarico, che non ha Elimina
- **Quando** l'utente preme F9
- **Allora** non compare nessuna domanda di cancellazione e la risorsa resta

### Scenario: F9 nella griglia delle risorse
- **Dato** la form Risorse con il fuoco nella griglia delle risorse
- **Quando** l'utente preme F9
- **Allora** compare la domanda "Elimino il record?" per la risorsa selezionata

### Scenario: fuoco fuori dalle viste
- **Dato** una form con una sola vista e il fuoco in un campo della form fuori dalla vista
- **Quando** l'utente preme F5
- **Allora** la vista si aggiorna, come prima della regola
