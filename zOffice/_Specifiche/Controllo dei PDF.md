---
area: Controllo dei PDF
progetto: zOffice
aggiornato: 2026-11-17
rilascio: OUT/20261113-protocollo-pec-stampe-massive-wt/050
---

# Controllo dei PDF

Questa specifica descrive il controllo di livello 1 di un PDF già prodotto (per esempio le stampe massive di WT prima di protocollo, firma e invio): dato un file, un flusso o un vettore di byte dice se il PDF si apre, quante pagine ha, che impronta ha, che testo contiene e se è firmato. Serve a registrare per ogni documento un esito oggettivo e a scartare subito un file rotto, invece di scoprirlo al momento dell'invio. Il codice è in `zOffice\Pdf.Controllo.pas` (record `TPdfControlloOpzioni` e `TPdfControlloEsito`, funzioni `ControllaPdf` e `ControllaPdfInMemoria`, funzioni di servizio `ImprontaSha256Pdf`); la lettura passa da `TdxPDFDocument` di DevExpress, già usato da WT in `Files.Lib.pas`. La unit non dipende da WT o da Gesty; è nuova e al momento di questa specifica nessun programma la chiama ancora.

**Come funziona.** Chi controlla prepara le opzioni con `TPdfControlloOpzioni.Predefinite` (nessun testo, nessun confronto) oppure con `ConPagineAttese(Pagine, EstraiTesto)` e chiama `ControllaPdf` con un nome di file o un flusso, oppure `ControllaPdfInMemoria`. Il controllo non solleva mai eccezioni per un file difettoso: restituisce un esito con `Apribile` falso e `MessaggioErrore`. Così un ciclo su centinaia di documenti non si ferma al primo file rotto e l'errore resta registrabile per documento.

**Test che coprono quest'area.** `zPack\_UnitTest\_src\Test.Pdf.Controllo.pas`: `TTestPdfControllo` (21 prove, su PDF costruiti in memoria e su due PDF reali di `D:\AI\SRC\PDF`, uno non firmato e uno firmato).

## ZOFF-CTL-001 Apertura del file
Il file si legge una sola volta in memoria e si apre con un `TdxPDFDocument` creato per quel controllo e sempre liberato, anche dopo un errore. `Apribile` è vero solo se DevExpress carica il documento e questo ha almeno una pagina. Sono non apribili, con il messaggio che dice la causa: file vuoto («File vuoto»), file inesistente («File non trovato: …»), file illeggibile («File non leggibile: …»), file che DevExpress rifiuta (testo, byte casuali, PDF cifrato senza password: si fa un solo tentativo), documento senza pagine («Il documento non contiene pagine»). Un file non apribile ha comunque dimensione e impronta, tranne quando non si riesce a leggerlo affatto.

### Scenario: file vuoto
- **Dato** un file di zero byte
- **Quando** lo si controlla
- **Allora** `Apribile` è falso, il messaggio è «File vuoto» e `NumeroPagine` è 0

### Scenario: file che non è un PDF
- **Dato** un file di solo testo
- **Quando** lo si controlla
- **Allora** `Apribile` è falso, `MessaggioErrore` non è vuoto e l'impronta è presente

## ZOFF-CTL-002 Numero di pagine e confronto con le attese
`NumeroPagine` è il numero di pagine del documento. Se si chiede il confronto (`ConfrontaPagine`, `PagineAttese`), `PagineCorrispondono` è vero solo se il numero coincide; in caso contrario `MessaggioErrore` dice «Pagine trovate N, attese M» e `Valido` è falso anche se il file è apribile. Senza confronto richiesto `PagineCorrispondono` è sempre vero. `Valido` è vero quando il file è apribile e le pagine corrispondono.

### Scenario: pagine attese diverse
- **Dato** un PDF di 2 pagine e 3 pagine attese
- **Quando** lo si controlla
- **Allora** `Apribile` è vero, `PagineCorrispondono` e `Valido` sono falsi e il messaggio cita «trovate 2» e «attese 3»

## ZOFF-CTL-003 Impronta SHA-256
`ImprontaSha256` è lo SHA-256 dei byte del file, in esadecimale minuscolo di 64 caratteri. Stessi byte danno la stessa impronta; un contenuto diverso ne dà una diversa. L'impronta serve a dimostrare, più avanti nella catena, che il file protocollato o inviato è quello controllato. `ImprontaSha256Pdf` la calcola anche da sola, per byte o per nome di file; provata con i vettori ufficiali FIPS 180-4 («abc» e messaggio vuoto).

### Scenario: impronta stabile
- **Dato** lo stesso PDF controllato due volte, da file e da flusso
- **Quando** si confrontano gli esiti
- **Allora** impronta, pagine e testo coincidono

## ZOFF-CTL-004 Testo estratto
Con `EstraiTesto` il testo di tutte le pagine si legge da DevExpress (`PageInfo[i].Text`), una pagina dopo l'altra separate da una riga vuota, e si libera il contenuto di ogni pagina dopo la lettura. `TestoContiene(Frammento, IgnoraMaiuscole)` cerca il frammento nel testo contando come un solo spazio qualsiasi sequenza di spazi e a capo, perché l'estrazione dei PDF non conserva gli a capo di chi li ha prodotti; è falso se il testo non è stato estratto. È la base dei controlli a campione di livello 2 (il PDF contiene i dati del destinatario giusto). Se l'estrazione fallisce il file resta apribile, `TestoEstratto` è falso e `MessaggioTesto` dice la causa.

### Scenario: frammento atteso
- **Dato** un PDF che contiene «Protocollo 1234/2026 Rossi Mario»
- **Quando** lo si controlla con il testo e si cerca «ROSSI MARIO» ignorando le maiuscole
- **Allora** `TestoContiene` è vero; senza ignorare le maiuscole è falso

## ZOFF-CTL-005 Documento firmato
`Firmato` è vero se `SignatureOptions.IsDocumentSigned` di DevExpress lo dice, `NumeroFirme` è `EmbeddedSignatureCount`. Il controllo dice soltanto che il documento contiene firme digitali: non ne verifica la validità crittografica né il certificato. Se la lettura delle firme fallisce `Firmato` è falso e `MessaggioFirma` dice la causa, senza togliere il resto dell'esito.

### Scenario: documento firmato vero
- **Dato** un PDF con firma `adbe.pkcs7.detached` (`D:\AI\SRC\PDF\word\16020\0000016020.PDF`)
- **Quando** lo si controlla
- **Allora** `Firmato` è vero e `NumeroFirme` è almeno 1

## ZOFF-CTL-006 Limiti dichiarati
- Il file si carica per intero in memoria (due copie durante il controllo): per file di centinaia di megabyte conviene un controllo alla volta.
- Il comportamento sui PDF troncati o con la tabella dei riferimenti rovinata è quello di DevExpress, che può recuperare un file danneggiato: un PDF troncato risulta non valido solo se il recupero fallisce o se si chiedono le pagine attese; con le pagine attese diverse, `Valido` è falso in ogni caso.
- Un PDF cifrato che richiede una password non si apre e dà `Apribile` falso.
- La validità crittografica delle firme, la scadenza dei certificati e la conformità PDF/A o PDF/UA non si controllano.
- Il controllo di livello 3 (miniature guardate dall'operatore) non è di questa unit.
