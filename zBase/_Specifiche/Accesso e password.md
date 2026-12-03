---
area: Accesso e password
progetto: zBase
aggiornato: 2026-11-01
rilascio: OUT/20261101-specifiche-vive-zpack/007
---

# Accesso e password

Questa specifica descrive come un programma costruito su zPack fa entrare l'utente: la scelta della connessione, la verifica di utente e password, il secondo fattore, il cambio della password scaduta, la modalità amministratore e il file delle connessioni `.Sec`. Il codice sta in `zBase\zSystem.pas` (classi `TzSecurity`, `TLoginParams`, `TzConnection`, funzione `AdminPasswordOk`, procedura `TzSystem.CheckAdmin`), con le finestre in `zSecurityLoginFrm.pas` (accesso), `zSecurityPasswordFrm.pas` (cambio password) e `zSecurityFrm.pas` (editor delle connessioni). Lo usano WT e Gesty allo stesso modo: `ConfigModule.pas` chiama `zSystem.Login(true, false, ...)` all'avvio, `MainForm.pas` offre il cambio password e la modalità amministratore (`Config.zSystem.CheckAdmin`), `BaseFrm.pas` apre la form di sistema solo all'amministratore. Le regole sulla password (lunghezza, scadenza, blocco dopo troppi errori) non stanno nel client: le applicano le procedure del database `USR_LOGIN` e `USR_CAMBIA_PASSWORD`. Il secondo fattore è descritto in `Doppio fattore.md` (ZBASE-TOT-001 e seguenti), il controllo delle fasce orarie in `Fasce orarie.md`. Descrive il comportamento atteso, non il codice.

**Come funziona.** `TzSecurity.Login` carica le connessioni dal file `.Sec`, prova prima l'accesso con i parametri della riga di comando (`User`, `Db`, `Password`) e, se non riesce, apre la finestra di accesso con l'ultimo utente e l'ultima connessione letti dal file `.login`. La verifica (`doLogin`) apre il database con l'utente Firebird della connessione, sempre lo stesso per tutti gli utenti del programma, e chiama `USR_LOGIN`, che risponde con sessione, utente, scadenza della password, amministratore, richiesta del secondo fattore, eventuale server LDAP. Se serve il secondo fattore lo si chiede prima di leggere permessi, autorizzazioni, azioni automatiche e collegamenti; se la password è scaduta si chiede il cambio. Ogni rifiuto chiude il programma con `TerminateApplication`. La sicurezza reale sta quindi nel database: il client mostra le finestre e raccoglie le risposte.

**Test che coprono quest'area.** `Test.zSystem.FileLogin` (3 prove) copre solo il file `.login`: con il file in sola lettura `ScriviFileLogin` restituisce `False` senza eccezioni e `SaveLastUserAndConnection` non solleva (Mantis #286); con il file scrivibile utente e connessione si salvano nella sezione del nome del computer. Non c'è nessuna prova della verifica della password, del cambio password, della modalità amministratore né del file `.Sec`.

## ZBASE-ACC-001 Ordine dell'accesso
`TzSecurity.Login(AllowParams)` esegue, nell'ordine: `LoadZip` (connessioni dal `.Sec`), azzeramento di `LoginParams`, evento `BeforeLogin`, accesso con i parametri della riga di comando se `AllowParams` è vero e `User` e `Db` sono entrambi valorizzati, altrimenti finestra di accesso; poi secondo fattore se `USR_LOGIN` lo ha chiesto (`OTP`), lettura dei permessi di sistema, `LoadAuthorizations`, `LoadAutoruns`, `LoadHyperLinks`, evento `AfterLogin`; per ultimo il cambio della password se è scaduta. Se l'utente rinuncia alla finestra di accesso, sbaglia il secondo fattore o non cambia la password scaduta, il programma viene chiuso con `TerminateApplication`: `Login` esce subito, restituisce `False` e, se l'accesso era già riuscito, lo annulla (`LoggedIn` falso), quindi non si caricano autorizzazioni né azioni automatiche, non scatta `AfterLogin` e `TzSystem.Login` non esegue la richiamata dell'applicazione. A accesso completo restituisce `True`.

### Scenario: accesso ordinario
- **Dato** un utente senza secondo fattore e con la password valida
- **Quando** digita utente e password giusti nella finestra di accesso
- **Allora** `LoginParams.LoggedIn` è vero, `SessionID` e `UserID` sono quelli restituiti da `USR_LOGIN`
- **E** autorizzazioni, azioni automatiche e collegamenti sono caricati prima di `AfterLogin`

### Scenario: rinuncia
- **Dato** la finestra di accesso aperta
- **Quando** l'utente preme Annulla
- **Allora** il programma viene chiuso

### Scenario: secondo fattore sbagliato
- **Dato** un utente con il secondo fattore, che ha superato utente e password
- **Quando** sbaglia o annulla la verifica del secondo fattore
- **Allora** `LoggedIn` è falso, `AfterLogin` non scatta, la richiamata dell'applicazione non viene eseguita e il programma viene chiuso

## ZBASE-ACC-002 Verifica di utente e password
`doLogin` cerca la connessione per nome nella collezione `zConnections` (se manca solleva «Connessione non definita.»), apre il database con `dbUser` e `dbPassword` della connessione e chiama `USR_LOGIN` con `APP` (nome dell'applicazione), `USER_NAME`, `PASSWORD_` e, se la procedura li prevede, `COMPUTER_NAME` e `COMPUTER_USER_NAME`. Ogni rifiuto arriva come eccezione del database: la transazione viene annullata, il database scollegato e l'eccezione rilanciata. A verifica riuscita, utente e connessione si salvano nel file `.login`.

Con `ExecuteLoginSP` falso (proprietà pubblicata, vera per costruzione) `USR_LOGIN` non viene chiamata: l'utente entra come amministratore con `SessionID` e `UserID` uguali a 1 e scadenza della password al 31/12/9999.

### Scenario: password errata
- **Dato** un utente esistente
- **Quando** digita una password sbagliata
- **Allora** `USR_LOGIN` solleva l'errore, il database viene scollegato e la finestra resta aperta con il messaggio dell'errore

### Scenario: connessione sconosciuta
- **Dato** un nome di connessione che non esiste nel `.Sec`
- **Quando** si chiama `doLogin`
- **Allora** solleva «Connessione non definita.»

## ZBASE-ACC-003 Utenti di Active Directory
Se `USR_LOGIN` restituisce un `HOST_LDAP` non vuoto, utente e password digitati si verificano su quel server con `ActiveDirectoryAuthenticate`, dentro la stessa transazione di `USR_LOGIN`: password vuota dà «Password non valida. (AD)», credenziali rifiutate danno «Utente/Password non validi. (AD)», e in entrambi i casi la transazione viene annullata, quindi la sessione aperta da `USR_LOGIN` non resta nel database.

### Scenario: password vuota con LDAP
- **Dato** un utente con server LDAP configurato
- **Quando** accede con la password vuota
- **Allora** l'accesso fallisce con «Password non valida. (AD)»

## ZBASE-ACC-004 Accesso da riga di comando
Con `AllowParams` vero (WT e Gesty all'avvio) e i parametri `User` e `Db` valorizzati, l'accesso si tenta senza finestra con la password del parametro `Password`. È pensato per Terminal Server. Se i parametri mancano o l'accesso non riesce, si passa alla finestra; il motivo del rifiuto va nel registro, non a video. La password sulla riga di comando resta visibile a chi vede i processi del computer (DIV-ACC-6).

### Scenario: parametri completi
- **Dato** il programma avviato con `User=MARIO Db=Produzione Password=...`
- **Quando** le credenziali sono giuste
- **Allora** l'utente entra senza vedere la finestra di accesso

### Scenario: parametri sbagliati
- **Dato** il programma avviato con `User`, `Db` e una `Password` sbagliata
- **Quando** `USR_LOGIN` rifiuta l'accesso
- **Allora** si apre la finestra di accesso e il rifiuto è nel registro come avviso

## ZBASE-ACC-005 Finestra di accesso
La finestra elenca le connessioni del `.Sec`, propone l'ultimo utente e l'ultima connessione del computer (file `.login`) e mette il cursore sulla password se l'utente è già noto. Senza una connessione scelta risponde «Selezionare una connessione.» e non tenta l'accesso. La password è mascherata con `*` e ha il pulsante per mostrarla. Prima di aprirsi nasconde la schermata di avvio di `zz.SplashWait` e la rimette dopo, sullo stesso monitor, anche se l'accesso fallisce. Ogni rifiuto del database si mostra con il gestore delle eccezioni dell'applicazione e la finestra resta aperta con «Utente/Password non validi»; al terzo tentativo non riuscito (`AttemptNumber = 3`) compare «Troppi tentativi di accesso non riusciti: il programma viene chiuso.» e il programma si chiude. Il blocco dell'utente dopo troppi errori resta del database (`USR_LOGIN`).

### Scenario: nessuna connessione scelta
- **Dato** la finestra di accesso con l'elenco delle connessioni vuoto o senza selezione
- **Quando** l'utente preme OK
- **Allora** compare «Selezionare una connessione.» e non parte nessuna verifica

### Scenario: tre tentativi sbagliati
- **Dato** la finestra di accesso
- **Quando** l'utente sbaglia la password tre volte
- **Allora** dopo il terzo messaggio del database compare «Troppi tentativi di accesso non riusciti: il programma viene chiuso.» e il programma si chiude

## ZBASE-ACC-006 File .login
Accanto all'eseguibile, con estensione `.login`, un file INI ricorda per ogni computer (sezione = nome del computer) `UserName`, `Connection`, `Skin` e `SkinPalette`. È un file di comodità: se non è scrivibile la scrittura fallisce in silenzio (avviso nel registro) e l'accesso prosegue. Contiene il nome dell'utente, mai la password.

### Scenario: file in sola lettura
- **Dato** il file `.login` in sola lettura
- **Quando** si chiama `TzSecurity.ScriviFileLogin('Skin', 'PROVA')`
- **Allora** il risultato è `False`, nessuna eccezione, e il valore non è scritto

### Scenario: accesso riuscito con file scrivibile
- **Dato** il file `.login` scrivibile
- **Quando** `SaveLastUserAndConnection('PROVA', 'Codebri')`
- **Allora** la sezione del computer contiene `UserName=PROVA` e `Connection=Codebri`

## ZBASE-ACC-007 Password scaduta e cambio password
`LoginParams.PasswordExpired` è vero quando `DATA_SCADENZA_PASSWORD` di `USR_LOGIN` è minore o uguale alla data di oggi. In quel caso, a fine accesso, si apre la finestra di cambio password; se l'utente non la cambia, il programma si chiude. `ChangePassword` (chiamata anche dal menu di WT e Gesty) non apre niente e restituisce `True` se la password in memoria è vuota, cioè per gli utenti verificati dal dominio. La finestra chiede vecchia password, nuova e conferma (al massimo 50 caratteri ciascuna), controlla che la conferma coincida con la nuova («La conferma non coincide con la nuova password»), confronta la vecchia con quella usata all'accesso distinguendo maiuscole e minuscole e passa le due password a `USR_CAMBIA_PASSWORD` (`USER_ID`, `OLD_PASSWORD`, `NEW_PASSWORD`), che applica le regole sulla password; a cambio riuscito la password in memoria diventa la nuova e `PasswordExpired` torna falso. Il pulsante OK si abilita solo con i tre campi pieni. Al terzo tentativo non riuscito compare «Troppi tentativi: la password non e' stata modificata» e la finestra si chiude come annullata.

### Scenario: conferma diversa
- **Dato** la finestra di cambio password con la vecchia password giusta
- **Quando** la conferma è diversa dalla nuova password
- **Allora** compare «La conferma non coincide con la nuova password», `USR_CAMBIA_PASSWORD` non viene chiamata e la password non cambia

### Scenario: vecchia password sbagliata
- **Dato** la finestra di cambio password
- **Quando** la vecchia password digitata è diversa da quella dell'accesso
- **Allora** compare «Password errata» e la password non cambia

### Scenario: rifiuto del database
- **Dato** una nuova password che non rispetta le regole di `USR_CAMBIA_PASSWORD`
- **Quando** l'utente conferma
- **Allora** l'errore del database viene mostrato e la finestra resta aperta

## ZBASE-ACC-008 Permessi di sistema e autorizzazioni
Dopo l'accesso (e dopo il secondo fattore, se richiesto, perché prima il contesto del database non ha ancora l'utente) si leggono `USR_CAN_CREATE_SYSTEM_USER()`, `USR_CAN_EDIT_RESTRICTIONS()` e `USR_CAN_EDIT_HELP()`. Le autorizzazioni (`USR_UTENTI_AUTHORIZATIONS_GET`), le azioni da eseguire all'avvio (`USR_UTENTI_AUTORUN_GET`, confrontate in maiuscolo con la `Caption` delle azioni visibili e abilitate) e i collegamenti (`USR_GET_USER_HYPERLINKS`) si caricano in `LoginParams`. `TzSystem.Authorizhed(Nome)` è vero se l'autorizzazione è nell'elenco oppure, con `TrueIdAdmin` vero (predefinito), se l'utente è amministratore. `CanCreateUser` e `CanEditRestrictions` sono veri anche per l'amministratore.

### Scenario: amministratore e autorizzazione mancante
- **Dato** un utente amministratore senza l'autorizzazione `EXPORT`
- **Quando** si chiama `Authorizhed('EXPORT')`
- **Allora** il risultato è vero

## ZBASE-ACC-009 Modalità amministratore
`IsAdmin` vale `ADMIN_USER` di `USR_LOGIN` ed è disattivabile con `TzSystem.IsAdminDisabled`. Si può accendere durante la sessione con `TzSystem.CheckAdmin`, che chiede una password e la confronta con `AdminPasswordOk`, cioè con la costante `AdminPwd` del sorgente, uguale per tutte le installazioni; `ResetAdmin` la spegne, `ForceAdmin` la imposta da codice. In WT e Gesty `CheckAdmin` si raggiunge con Ctrl+F12 (con Maiuscolo anche la form di sistema) e dalle voci di menu «Sistema»; con la stessa costante, un doppio clic sull'icona della finestra di accesso apre l'editor delle connessioni prima di qualunque accesso. L'amministratore vede tutto in piena scrittura (`Restrizioni.md`, ZBASE-RES-004). Le catture della form (copia dell'immagine in WT, immagini della guida in Gesty) nascondono le parti da amministratore con `IsAdminDisabled` e poi rimettono lo stato di prima, senza cambiare chi è amministratore: fino al rilascio `OUT/20261101-specifiche-vive-zpack/006` finivano con `ForceAdmin(True)` e rendevano amministratore chiunque le usasse. Vedi DIV-ACC-1.

### Scenario: Ctrl+F12
- **Dato** un utente non amministratore collegato
- **Quando** preme Ctrl+F12 e digita la password di `AdminPwd`
- **Allora** `IsAdmin` diventa vero e le restrizioni della form vengono riapplicate in piena scrittura

### Scenario: cattura della form
- **Dato** un utente non amministratore
- **Quando** copia l'immagine della form (WT) o genera le immagini della guida (Gesty)
- **Allora** al termine `IsAdmin` è ancora falso

## ZBASE-ACC-010 File delle connessioni (.Sec)
Le connessioni stanno nel file `.Sec` accanto all'eseguibile (o in `FileName`, se impostato): un archivio zip con il membro `Connections` i cui elementi sono cifrati con la cifratura zip classica e la password costante `zSecurityZipPassword`. Ogni connessione ha `ServerName`, `Protocol`, `DataBase`, `dbUser`, `dbPassword` (predefiniti SYSDBA e `masterkey`), `SqlRole`, `CharacterSet`, `ClientLibrary`, `Params`. Un file scritto prima della cifratura si legge ancora e si cifra al primo salvataggio; prima di ogni salvataggio si copia il file in `BackupLZ\` con data e ora nel nome. Proprietà ormai tolte (`ActiveDirectory`, `Db_Path_UNC`) vengono saltate con un avviso nel registro, il membro `TzFtpSettings` sparisce al primo salvataggio. Nel registro i parametri della connessione vanno con tutte le voci che contengono «password» coperte. L'editor (`zSecurityFrm`) aggiunge una connessione per ogni `.fdb` o `.gdb` trascinato da Esplora risorse (cartelle esplorate con le sottocartelle) e prova la connessione selezionata con un driver nuovo a ogni prova.

### Scenario: file non cifrato di una versione precedente
- **Dato** un `.Sec` scritto prima della cifratura
- **Quando** il programma lo carica e poi lo salva
- **Allora** le connessioni si leggono e il nuovo file ha i membri cifrati, con la copia del vecchio in `BackupLZ\`

### Scenario: trascinamento di una cartella
- **Dato** una cartella con due file `.fdb` e un `.txt`
- **Quando** la si trascina sull'editor delle connessioni
- **Allora** nascono due connessioni sul server `localhost`, ciascuna chiamata `nome.fdb (in percorso)`

## ZBASE-ACC-011 Etichetta della connessione
Ogni connessione può avere un testo `Etichetta` e un colore `ColoreEtichetta`, entrambi facoltativi e modificabili nell'editor delle connessioni, che servono a far capire a colpo d'occhio se si lavora sul database di produzione o su uno di prova. Stanno sulla connessione e non nel database, perché una copia del database di produzione portata in prova si porterebbe dietro l'etichetta sbagliata. Con i valori predefiniti (testo vuoto, colore `clNone`) non si scrivono nel `.Sec`, quindi un file senza etichette resta leggibile dagli eseguibili precedenti, e un `.Sec` vecchio si legge con l'etichetta vuota. Dopo l'accesso, se il testo non è vuoto, la finestra principale lo mostra in tre punti (`zEtichettaConnessione.pas`, chiamata da `AggiornaStatusBar` della `MainForm` di ogni programma):
- una banda a tutta larghezza sotto il ribbon e le barre, sopra l'area delle form figlie, con il testo grande in grassetto sul colore della connessione (ambra se il colore non è impostato) e il testo in nero o in bianco secondo quanto lo sfondo è chiaro;
- il titolo della finestra, preceduto dal testo fra parentesi quadre: si vede anche sulla barra delle applicazioni e con Alt+Tab;
- il pannello della barra di stato che indica il database o la connessione, con lo stesso colore. Il pannello è disegnato a mano (evento `OnDrawPanel`) perché lo skin della barra ignora il colore del pannello e cambiare solo il colore del carattere lascerebbe il testo illeggibile.

Con il testo vuoto la finestra resta com'era; una nuova connessione senza etichetta toglie banda, prefisso e colore. La schermata di accesso non mostra l'etichetta. I programmi che riassegnano il titolo dopo l'accesso (in WT il ridimensionamento per l'amministratore) usano `TzEtichettaConnessione.Titolo` per non perdere il prefisso.

### Scenario: connessione di prova
- **Dato** una connessione con `Etichetta` «DATABASE DI TEST» e colore non impostato
- **Quando** l'utente accede con quella connessione
- **Allora** sotto i menu compare la banda ambra con il testo, il titolo comincia con «[DATABASE DI TEST] » e il pannello del database è ambra

### Scenario: connessione senza etichetta
- **Dato** una connessione con `Etichetta` vuota
- **Quando** l'utente accede
- **Allora** non compaiono né banda, né prefisso nel titolo, né colori nella barra di stato

## Divergenze note

Punti in cui il codice di oggi non mantiene ciò che i requisiti dicono, o in cui un comportamento sembra dimenticato. Non sono stati corretti: si decidono nella voce R-200 di `Attivita Rinviate.md`. Quelle marcate «dedotta» vengono dalla lettura del codice, senza prova eseguita.

| Codice | Divergenza | Conseguenza |
|---|---|---|
| DIV-ACC-1 🔴 (dedotta) | La password di amministratore è una costante del sorgente (`AdminPwd: integer = 10299` in `zSystem.pas`), uguale per ogni installazione, confrontata in chiaro da `AdminPasswordOk` | Chiunque la conosca diventa amministratore da Ctrl+F12 in WT e Gesty: vede ogni form senza restrizioni (ZBASE-RES-004), apre la form di sistema e il dizionario LZ; dalla finestra di accesso, senza neppure entrare, apre l'editor delle connessioni con utente e password Firebird in chiaro |
| DIV-ACC-2 🔴 (dedotta) | Il `.Sec` è cifrato con la cifratura zip classica e una password scritta nel sorgente (`zSecurityZipPassword`); il commento lo dichiara: serve contro l'editor di testo, non contro chi ha i sorgenti. Ogni utente del programma si collega a Firebird con le stesse credenziali, salvate lì | Chi ha in mano il file `.Sec` può ricavare utente e password Firebird e collegarsi con un altro strumento, aggirando password personali, secondo fattore, fasce orarie e restrizioni, che vivono tutti nel client o nelle procedure chiamate dal client |
| DIV-ACC-6 🟡 (dedotta) | Accesso da riga di comando: la password passa in chiaro come parametro, visibile nell'elenco dei processi e nei collegamenti. Il ripiego sulla finestra con credenziali errate è corretto dal rilascio `OUT/20261101-specifiche-vive-zpack/007` | Esposizione della password sul computer condiviso. Lasciata documentata (rilascio `OUT/20261101-specifiche-vive-zpack/013`): l'accesso da riga di comando serve a Terminal Server e ai collegamenti già in uso presso i clienti; un'alternativa (variabile d'ambiente, file con permessi) cambierebbe il modo di avviare il programma e va concordata |
| DIV-ACC-7 🟡 (dedotta) | `ChangePassword` considera «utente del dominio» chiunque abbia la password in memoria vuota e restituisce `True` senza cambiarla. Il confronto della vecchia password senza distinguere maiuscole e minuscole è corretto dal rilascio `OUT/20261101-specifiche-vive-zpack/007` | Un utente con password vuota e scaduta entra senza cambiarla. Lasciata documentata (rilascio `OUT/20261101-specifiche-vive-zpack/013`): la password in memoria vuota è anche il segno degli utenti che accedono con il dominio Windows, per i quali il cambio non spetta al programma; distinguerli dagli utenti con password vuota richiede una scelta sul metodo di verifica (`USR_LOGIN`), non una correzione del client |
| DIV-ACC-8 🟢 (dedotta) | `LoginParams.UserRole` è sempre vuoto (`SetParams` e `Clear` lo azzerano, nessuno lo valorizza), ma `WinTarif3.dpr` lo confronta con `SPORTELLO_CASSA`, `CONSEGNA_SACCHI`, `SIMULAZIONI_TIA` per aprire finestre dedicate | Quei rami di avvio di WT non si eseguono mai: codice morto che fa credere a una gestione dei ruoli. Lasciata documentata (rilascio `OUT/20261101-specifiche-vive-zpack/012`): nessun effetto in esecuzione e il ramo sta in `WinTarif3.dpr`, che si cambia solo con una decisione sul prodotto |
| DIV-ACC-10 🟢 (dedotta) | `TzSecurity.Lock` e `UnlockHook` non sono chiamati da nessuno; la finestra di sblocco (`zSecurityDoUnlock`) non assegna `CheckUserFunc` e non ha una connessione selezionata, quindi OK risponderebbe «Selezionare una connessione.» o chiamerebbe una funzione nulla | Codice morto che sembra offrire il blocco della sessione, ma non funzionerebbe se qualcuno lo usasse. Lasciata documentata (rilascio `OUT/20261101-specifiche-vive-zpack/012`): nessuno lo chiama, nessun effetto |
| DIV-ACC-11 🟢 (dedotta) | La password dell'utente resta in chiaro in `LoginParams.UserPassword` per tutta la sessione, solo per il confronto del cambio password | Un'immagine della memoria del processo, o un registro che la stampasse, la espone. Lasciata documentata (rilascio `OUT/20261101-specifiche-vive-zpack/012`): serve al confronto del cambio password e un rimedio (tenere solo un'impronta) richiede un controllo diverso dal server; il registro oggi non la stampa |
