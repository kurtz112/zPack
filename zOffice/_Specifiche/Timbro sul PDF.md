---
area: Timbro sul PDF
progetto: zOffice
aggiornato: 2026-11-13
rilascio: OUT/20261113-protocollo-pec-stampe-massive-wt/001
---

# Timbro sul PDF

Questa specifica descrive come zOffice appone un timbro di testo (per esempio il numero e la data di protocollo) sulla prima pagina di un PDF già esistente, senza riscriverlo: il timbro si aggiunge con un aggiornamento incrementale, cioè lasciando identici i byte del file originale e accodando in fondo solo gli oggetti nuovi o cambiati. Il codice è in `zOffice\Pdf.Timbro.pas` (record `TPdfTimbroOpzioni`, procedure `TimbraPdf` per flussi e per file, funzione `TimbraPdfInMemoria`, eccezione `EPdfTimbro`, funzioni di servizio `CodificaWinAnsi` e `LarghezzaTestoHelvetica`). La lettura e la scrittura del PDF passano da `zOffice\Pdf.Oggetti.pas`, la stessa libreria del correttore PDF/UA (`Pdf.Accessibile`): il timbro usa la sua lettura rigorosa di `TPdfDocumento` e lo scrittore `TPdfScrittoreIncrementale`. La unit non dipende da WT o da Gesty e non usa DLL; è nuova e al momento di questa specifica nessun programma la chiama ancora.

**Come funziona.** Chi vuole timbrare prepara le opzioni partendo da `TPdfTimbroOpzioni.Predefinite`, mette da una a quattro righe in `Righe` e chiama `TimbraPdf` o `TimbraPdfInMemoria`. Il PDF si legge in modo rigoroso; si cerca la prima pagina con gli attributi ereditati dai nodi `/Pages`; si calcola il riquadro del timbro nell'angolo scelto, come la pagina appare all'utente dopo `/Rotate`; si accodano il font, due flussi di contenuto e la pagina riscritta, poi una nuova sezione della tabella dei riferimenti (xref) con il trailer che punta alla precedente. Qualunque problema, nel file o nelle opzioni, solleva `EPdfTimbro` prima che si scriva un solo byte.

**Test che coprono quest'area.** `zPack\_UnitTest\_src\Test.Pdf.Timbro.pas`: `TTestPdfTimbro` (22 prove sul timbro, su PDF costruiti in memoria) e `TTestPdfOggettiIncrementale` (9 prove sulla lettura rigorosa e sullo scrittore incrementale di `Pdf.Oggetti`, comprese quelle che il modo predefinito usato dal correttore non cambi).

## ZOFF-TIM-001 Formati gestiti e rifiuti
Si timbrano i PDF con la tabella dei riferimenti classica testuale (`xref`), anche in più sezioni collegate da `/Prev`, come le scrivono l'export di FastReport, ExpressPrinting e gli aggiornamenti incrementali. Si rifiutano con `EPdfTimbro`, il cui messaggio dice la causa: file vuoto o senza intestazione `%PDF`; PDF cifrato (`/Encrypt`); tabella dei riferimenti in forma di flusso (`/Type /XRef`, PDF 1.5 e successivi); file ibrido con `/XRefStm`; file troncato o danneggiato (startxref assente o fuori dal file, sezione xref illeggibile, voce xref che non porta all'oggetto dichiarato, oggetto senza `endobj`); documento senza pagine o con la prima pagina senza `/MediaBox` propria o ereditata. Un file danneggiato non si ricostruisce: accodare un aggiornamento a un file troncato darebbe un PDF che sembra valido ma non lo è.

### Scenario: PDF cifrato
- **Dato** un PDF il cui trailer contiene `/Encrypt`
- **Quando** si chiama `TimbraPdfInMemoria`
- **Allora** viene sollevata `EPdfTimbro` con un messaggio che contiene «cifrato (/Encrypt)»

### Scenario: file troncato
- **Dato** un PDF valido tagliato a metà
- **Quando** si chiama `TimbraPdfInMemoria`
- **Allora** viene sollevata `EPdfTimbro` con un messaggio che cita startxref

## ZOFF-TIM-002 Nessun byte scritto in caso di errore
`TimbraPdf` per flussi legge tutta l'origine dalla posizione 0 e scrive nella destinazione, dalla posizione corrente, solo a timbro riuscito. `TimbraPdf` per file legge tutto il file prima di scrivere, quindi origine e destinazione possono coincidere; dopo un errore il file di destinazione non viene creato e quello di origine resta com'era. Un file di origine inesistente dà «File da timbrare non trovato».

### Scenario: destinazione intatta
- **Dato** un flusso di destinazione vuoto e un PDF troncato come origine
- **Quando** si chiama `TimbraPdf`
- **Allora** viene sollevata `EPdfTimbro` e la destinazione resta vuota

## ZOFF-TIM-003 Aggiornamento incrementale
L'uscita comincia con i byte esatti del file originale; se l'originale non finisce con un a capo se ne aggiunge uno. In coda si accodano gli oggetti scritti, una sezione xref con le sole loro voci (righe di 20 byte, in sottosezioni di numeri consecutivi) e un trailer con `/Size`, `/Root`, `/Info` e `/ID` (questi due solo se presenti nel trailer precedente) e `/Prev` uguale alla posizione della sezione xref precedente. I numeri degli oggetti nuovi partono dal primo libero dopo `/Size`. Il risultato è deterministico: stesso ingresso e stesse opzioni danno gli stessi byte, perché non si generano date né identificativi.

### Scenario: originale intatto
- **Dato** un PDF di una pagina
- **Quando** lo si timbra
- **Allora** l'uscita comincia con tutti i byte dell'originale e il nuovo trailer ha `/Prev` uguale al vecchio valore di startxref

## ZOFF-TIM-004 Posizione e misura del riquadro
Il riquadro si appoggia all'angolo scelto (`Angolo`: alto a sinistra, alto a destra, predefinito, basso a sinistra, basso a destra) alle distanze `DistanzaOrizzontaleMm` e `DistanzaVerticaleMm` dai due bordi che lo formano (predefinite 10 mm). L'angolo è quello della pagina come la vede l'utente: con `/Rotate` 90, 180 o 270 (anche negativo; un valore non multiplo di 90 si arrotonda per difetto) una matrice di trasformazione porta il riquadro nello spazio della pagina. La pagina è il `/CropBox` se c'è, altrimenti il `/MediaBox`, anche ereditati. La larghezza è quella della riga più lunga in Helvetica più due margini interni (`MargineInternoMm`, predefinito 1,5 mm); l'altezza è fatta delle righe con interlinea 1,2 volte il corpo (`DimensioneCarattere`, predefinito 9 punti) più ascendente e discendente di Helvetica e i due margini.

### Scenario: pagina ruotata
- **Dato** una pagina 595,5 × 842,25 punti con `/Rotate 90` e angolo alto a destra
- **Quando** la si timbra
- **Allora** il flusso del timbro contiene la matrice `0 1 -1 0 595.5 0 cm` e il riquadro sta nella metà destra della pagina come la vede l'utente

### Scenario: CropBox
- **Dato** una pagina con `/CropBox [100 120 400 500]` e angolo basso a sinistra
- **Quando** la si timbra
- **Allora** il timbro parte dall'angolo (100, 120) del CropBox

## ZOFF-TIM-005 Aspetto e testo
Il timbro ha un fondo bianco pieno se `FondoBianco` è vero (predefinito) e un bordo nero di spessore `SpessoreBordo` punti (predefinito 0,75; 0 = nessun bordo) tutto interno al riquadro; il testo è nero, una riga sotto l'altra, allineato a sinistra. Le righe sono da 1 a 4 e almeno una non vuota, il corpo è maggiore di zero, distanze, margine e spessore non sono negativi: altrimenti `EPdfTimbro` prima di leggere il PDF. Il testo si scrive in WinAnsi (cp1252): un carattere che non vi rientra diventa «?»; parentesi e barra rovesciata si proteggono e i codici fuori dall'ASCII stampabile si scrivono in ottale. `CodificaWinAnsi` dà i codici di un testo e `LarghezzaTestoHelvetica` la sua larghezza in punti.

### Scenario: caratteri speciali
- **Dato** le righe `Prot. (A)\B`, `Àncora € 10` e `Greco Ω`
- **Quando** si timbra
- **Allora** il flusso contiene `(Prot. \(A\)\\B) Tj`, `(\300ncora \200 10) Tj` e `(Greco ?) Tj`

## ZOFF-TIM-006 Font e risorse della pagina
Il font del timbro è l'Helvetica standard con codifica `WinAnsiEncoding`, non incorporato, aggiunto alle risorse della pagina con il primo nome libero fra `ZTimbroF1`, `ZTimbroF2`, …. Se le risorse sono scritte nella pagina si modificano nella pagina riscritta; se stanno in un oggetto a parte si riscrive quell'oggetto; se sono ereditate da un nodo `/Pages` (o mancano) la pagina riceve una copia diretta e il nodo genitore non si tocca. Un dizionario `/Font` raggiunto per riferimento, che altre pagine possono condividere, non si modifica: la pagina timbrata ne riceve una copia diretta con il font in più.

### Scenario: font condiviso
- **Dato** una pagina con `/Resources << /Font 6 0 R >>`
- **Quando** la si timbra
- **Allora** l'oggetto 6 non viene riscritto e la pagina ha un `/Font` diretto con `F1` e `ZTimbroF1`

## ZOFF-TIM-007 Contenuti della pagina
Il nuovo `/Contents` della pagina è un array: un flusso con il solo operatore `q`, i flussi originali nell'ordine (che fossero un riferimento, un array o un array per riferimento), un flusso che comincia con `Q` e contiene il timbro. Così lo stato grafico lasciato dai contenuti originali non influisce sul timbro. Il timbro è racchiuso in `/Artifact BMC … EMC`: nei PDF con struttura (PDF/UA) non entra nell'ordine di lettura. I flussi aggiunti non sono compressi.

### Scenario: contenuti in array
- **Dato** una pagina con `/Contents [4 0 R 5 0 R]`
- **Quando** la si timbra
- **Allora** `/Contents` diventa `[q, 4 0 R, 5 0 R, timbro]`

## ZOFF-TIM-008 Timbri successivi
Un PDF già timbrato si può timbrare di nuovo: il secondo aggiornamento si accoda al primo con `/Prev` verso la sua sezione xref, il font prende il nome libero successivo e gli oggetti originali restano raggiungibili lungo la catena `/Prev`.

### Scenario: due timbri
- **Dato** un PDF timbrato una volta
- **Quando** lo si timbra con una seconda riga nell'angolo basso a sinistra
- **Allora** la pagina ha cinque flussi di contenuto, i font `F1`, `ZTimbroF1` e `ZTimbroF2`, e l'uscita comincia con i byte del file originale

## ZOFF-TIM-009 Lettura rigorosa e scrittura incrementale di Pdf.Oggetti
`TPdfDocumento.Create(Dati, True)` legge la tabella dei riferimenti senza mai ricostruire il documento per scansione: segue la catena `/Prev` (la sezione più recente vince, e una sua voce libera nasconde lo stesso numero delle sezioni precedenti) e solleva `EPdfFormato` per i casi di ZOFF-TIM-001; `PosizioneXref` dà la posizione della sezione più recente. `TPdfDocumento.Create(Dati)` resta il modo predefinito del correttore PDF/UA: se la xref non si legge ricostruisce il documento per scansione e `PosizioneXref` vale -1. `TPdfScrittoreIncrementale` accetta solo un documento con una xref letta davvero e non cifrato, assegna i numeri nuovi (`NuovoNumero`), scrive oggetti nuovi o sostitutivi (`ScriviOggetto`, una volta per numero) e chiude con `Concludi` come in ZOFF-TIM-003.

### Scenario: correttore invariato
- **Dato** un PDF con startxref che non punta alla xref
- **Quando** lo si apre con `TPdfDocumento.Create(Dati)`
- **Allora** il documento si ricostruisce per scansione e gli oggetti si leggono; con `TPdfDocumento.Create(Dati, True)` invece viene sollevata `EPdfFormato`

## ZOFF-TIM-010 Limiti dichiarati
- Helvetica non è incorporato: un PDF/A timbrato non è più conforme a PDF/A (le norme chiedono tutti i font incorporati).
- Si timbra solo la prima pagina.
- Il riquadro non si adatta alla pagina: se le distanze o il testo lo fanno uscire dal bordo, esce; il testo non va a capo da solo.
- I PDF con xref compressa (PDF 1.5 e successivi con flussi di oggetti), cifrati o danneggiati non si timbrano.
- Il timbro non aggiunge firme né aggiorna la data di modifica in `/Info`.
