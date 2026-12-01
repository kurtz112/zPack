// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-27
// ---------------------------------------------------------------------------
unit zFb.Session;

// Una sessione è un database collegato (TzFbConnection) più il modello dei
// metadati, letto una volta e condiviso da tutte le finestre che lavorano su
// quel database: albero degli oggetti, completamento dell'editor, editor di
// oggetto, confronto.
//
// Nasce da zFbExpert.Session, con tre differenze:
// * chi vuole sapere che i metadati sono cambiati si iscrive (Subscribe) e
//   viene avvisato insieme a tutti gli altri; prima l'evento aveva un solo
//   gestore e ogni finestra aperta scavalcava la precedente;
// * il testo di procedure, funzioni, viste e trigger non si legge più
//   all'apertura (circa 2.500 blob su GESTY) ma quando serve, con
//   EnsureSource per un oggetto ed EnsureAllSources per tutti;
// * la versione del package META si legge al collegamento (MetaPackage), e
//   la sessione lo può installare o aggiornare (InstallMetaPackage) quando
//   l'ospite ha avuto la conferma dell'utente.
//
// Eccezioni e ruoli (dal 2026-11-13) stanno nel modello solo con META 3.0.0
// (ExceptionsAndRolesAvailable): LoadMetadata li legge con
// FillFirebirdExceptionsAndRoles, ReloadObject li rilegge uno alla volta.
//
// I permessi (dal 2026-11-26) stanno nel modello solo con META 3.0.0
// (PrivilegesAvailable) e solo quando qualcuno li chiede (EnsurePrivileges):
// LoadMetadata non li legge, perché sono decine di migliaia di righe che
// servono soltanto al confronto e al Grant Manager.
//
// Le dipendenze fra oggetti (dal 2026-11-26) stanno nel modello solo con
// META 3.1.0 (DependenciesAvailable) e solo quando le chiede il confronto
// delle strutture (EnsureDependencies), per la stessa ragione dei permessi.
//
// Set di caratteri e collazioni (dal 2026-11-13) non sono nel modello, che
// Gesty e WT salvano su file: la sessione li tiene in due elenchi propri
// (CharacterSets, Collations), letti con META.CHARACTER_SETS e
// META.COLLATIONS solo con META 3.0.0 (CharacterSetsAvailable). Servono in
// sola lettura all'albero e alle loro finestre.
//
// Gli script si eseguono con ScriptExecutor, l'esecutore unico della
// libreria (zFb.Script.Executor) sulla connessione della sessione, in una
// transazione sua: conserva gli a capo del sorgente di procedure, trigger e
// package (dal 2026-11-13, al posto di TzFbScriptRunner di zFIB).
//
// Non apre finestre e non mostra messaggi.
//
// Letture aperte (dal 2026-11-17, rilascio 043): una finestra che tiene
// aperti i dati di un oggetto (scheda Dati di una tabella o di una vista,
// SELECT dell'editor SQL) ha una transazione di lettura aperta, e Firebird
// rifiuta il DDL su quell'oggetto ("object ... is in use"). Chi tiene dati
// aperti si iscrive con RegisterDataHolder; chi sta per eseguire DDL, o per
// scollegare la sessione, chiama prima ReleaseData, che chiede a ognuno di
// chiudere la sua lettura. La domanda all'utente (modifiche in sospeso) la
// fa chi tiene i dati, non la sessione.
//
// Apertura in due tempi (dal 2026-11-27, rilascio 003 dell'apertura lenta di
// WT): su un database grande come WT la lettura completa del modello
// (centomila righe di campi e parametri) teneva ferma la finestra per
// decine di secondi sulle macchine lente. OpenMetadata legge solo le righe
// principali degli oggetti (MetadataLevel = mlNames), quanto basta
// all'albero, e affida la lettura completa a un thread con una connessione
// sua, su un modello a parte. Finita la lettura, nel thread principale, il
// contenuto delle collezioni passa nel modello della sessione
// (TzMetadata.ExchangeContent: l'oggetto Metadata resta lo stesso, chi lo
// tiene non deve rinfrescarlo) e gli ascoltatori ricevono
// TzFbMetadataChange.DetailsLoaded. Chi ha bisogno dei dettagli (editor di
// oggetto, generatori, confronto) chiama prima EnsureFullMetadata, che
// aspetta il thread con la finestra di attesa dell'ospite
// (TzFbSessionManager.OnFullMetadataWait) o, se il thread manca o non e'
// riuscito, legge tutto come prima. LoadMetadata e RefreshMetadata leggono
// tutto subito, come prima, dopo aver fermato il thread.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  zMetadata,
  zFb.Script.Executor,
  zFb.Registry,
  zFb.Connection,
  zFb.MetaPackage;

type
  TzFbSessionManager = class;
  TzFbSession = class;

  // Tipi di oggetto il cui testo si carica su richiesta.
  TzFbSourceKind = (skProcedure, skFunction, skView, skTrigger);
  TzFbSourceKinds = set of TzFbSourceKind;

  TzFbMetadataChange = record
    // True: il modello è stato ricaricato per intero, ObjectName è vuoto
    WholeModel: Boolean;
    // tipo e nome dell'oggetto cambiato, quando WholeModel è False
    // ('PROCEDURE', 'TABLE', 'VIEW'...)
    ObjectType: string;
    ObjectName: string;
    // ZC 27.11.2026: con WholeModel, True quando al modello si sono aggiunti
    // i dettagli letti in background (DetailsLoaded): gli oggetti sono gli
    // stessi di prima, salvo quelli creati o tolti durante la lettura
    DetailsOnly: Boolean;
    class function Reloaded: TzFbMetadataChange; static;
    class function DetailsLoaded: TzFbMetadataChange; static;
    class function ForObject(const aObjectType, aObjectName: string): TzFbMetadataChange; static;
  end;

  TzFbMetadataChangedEvent = procedure(Session: TzFbSession; const Change: TzFbMetadataChange) of object;

  // ZC 27.11.2026: quanto del modello e' stato letto. mlNone: niente (prima
  // della lettura, package META mancante); mlNames: le righe principali
  // degli oggetti, i dettagli arrivano in background; mlFull: tutto
  TzFbMetadataLevel = (mlNone, mlNames, mlFull);

  // ZC 27.11.2026: attesa dei dettagli (EnsureFullMetadata): fwStart apre la
  // finestra di attesa con Text, fwProgress ne cambia il testo, fwStop la
  // chiude
  TzFbFullMetadataWaitPhase = (fwStart, fwProgress, fwStop);
  TzFbFullMetadataWaitEvent = procedure(Session: TzFbSession; Phase: TzFbFullMetadataWaitPhase; const Text: string) of object;

  // Richiesta di chiudere la lettura dei dati (rilascio 043). ObjectType e
  // ObjectName dicono l'oggetto su cui sta per girare il DDL; vuoti = tutti i
  // dati della sessione (scollegamento, DDL su un oggetto che non si
  // riconosce). Reason dice all'utente perché, se si deve chiedere. False =
  // l'utente ha risposto Annulla: chi ha chiesto non esegue niente.
  TzFbReleaseDataQuery = function(const ObjectType, ObjectName, Reason: string): Boolean of object;

  EzFbMetaPackageMissing = class(Exception);

  // Set di caratteri, come lo dà META.CHARACTER_SETS.
  TzFbCharacterSet = class
  public
    Id: Integer;
    Name: string;
    DefaultCollation: string;
    BytesPerCharacter: Integer;
    IsSystem: Boolean;
  end;

  // Collazione, come la dà META.COLLATIONS. Attributes è la maschera di
  // RDB$COLLATION_ATTRIBUTES: 1 PAD SPACE, 2 CASE INSENSITIVE, 4 ACCENT
  // INSENSITIVE.
  TzFbCollation = class
  public const
    PadSpace = 1;
    CaseInsensitive = 2;
    AccentInsensitive = 4;
  public
    Id: Integer;
    Name: string;
    CharacterSetId: Integer;
    CharacterSetName: string;
    BaseCollation: string;
    SpecificAttributes: string;
    Attributes: Integer;
    IsSystem: Boolean;
  end;

  TzFbSession = class(TzFbConnection)
  public const
    AllSourceKinds = [skProcedure, skFunction, skView, skTrigger];
  private
    FManager: TzFbSessionManager;
    FMetadata: TzMetadata;
    FScriptExecutor: TzFbEsecutoreScript;
    FMetaPackage: TzFbMetaPackageInfo;
    FListeners: TList<TzFbMetadataChangedEvent>;
    // chi tiene dati aperti sul collegamento (rilascio 043)
    FDataHolders: TList<TzFbReleaseDataQuery>;
    // testi già letti: chiave "tipo|nome" per i singoli oggetti, insieme
    // dei tipi letti per intero
    FSourcesLoaded: TDictionary<string, Boolean>;
    FAllSourcesLoaded: TzFbSourceKinds;
    FCharacterSets: TObjectList<TzFbCharacterSet>;
    FCollations: TObjectList<TzFbCollation>;
    // ZC 27.11.2026: apertura in due tempi (vedi in testa alla unit)
    FMetadataLevel: TzFbMetadataLevel;
    // TzFbFullMetadataLoader, dichiarato nell'implementation
    FFullLoader: TThread;
    // passo della lettura in background, per la barra di stato
    FFullMetadataStep: string;
    // errore dell'ultima lettura in background; vuoto se e' riuscita
    FFullMetadataError: string;
    // oggetti riletti da ReloadObject mentre il thread leggeva: il modello
    // del thread puo' averli nella forma di prima, si rileggono dopo lo
    // scambio. Voci "TIPO|NOME"
    FPendingReloads: TStringList;
    procedure LoadSessionExtras;
    procedure StartFullLoader;
    procedure CancelFullLoader;
    procedure ApplyFullMetadata;
    procedure FullLoaderStep(Loader: TThread; const Step: string);
    procedure FullLoaderFinished(Loader: TThread);
    procedure DoFullMetadataWait(Phase: TzFbFullMetadataWaitPhase; const Text: string);
    procedure DoFullMetadataStateChanged;
    function GetFullMetadataLoading: Boolean;
    function IndexOfDataHolder(const Query: TzFbReleaseDataQuery): Integer;
    procedure LoadCharacterSetsAndCollations;
    function GetCharacterSetsAvailable: Boolean;
    function IndexOfListener(const Listener: TzFbMetadataChangedEvent): Integer;
    function FindSourceItem(Kind: TzFbSourceKind; const Name: string): TzMetadataSourceCodeItem;
    function SourceKey(Kind: TzFbSourceKind; const Name: string): string;
    procedure LoadAllSourcesOf(Kind: TzFbSourceKind);
    procedure LoadOneSource(Kind: TzFbSourceKind; Item: TzMetadataSourceCodeItem);
    // trigger della tabella riletti nel modello (rilascio 041); restituisce
    // i nomi dei trigger usciti dal modello e non più nel database (rilascio
    // 042), che ReloadObject annuncia uno per uno
    function ReloadTableTriggers(const TableName: string; const TableExists: Boolean): TArray<string>;
    procedure ReloadTriggersOfTable(const TableName: string);
    function GetSourceOnDemand: Boolean;
    function GetExceptionsAndRolesAvailable: Boolean;
    function GetPrivilegesAvailable: Boolean;
    function GetDependenciesAvailable: Boolean;
  protected
    procedure AfterConnect; override;
    procedure BeforeDisconnect; override;
  public
    constructor Create(aOwner: TComponent; aManager: TzFbSessionManager; aRegistration: TzFbDatabaseRegistration); reintroduce;
    destructor Destroy; override;

    // Carica il modello dei metadati. LoadSource a False (predefinito) salta
    // il testo di procedure, viste, trigger e funzioni, che si legge poi con
    // EnsureSource o EnsureAllSources. Solleva EzFbMetaPackageMissing se il
    // database non ha il package META.
    procedure LoadMetadata(const LoadSource: Boolean = False; CallBack: TProc<string> = nil);
    procedure RefreshMetadata;

    // ZC 27.11.2026: apertura in due tempi (vedi in testa alla unit). Legge
    // le righe principali degli oggetti, eccezioni, ruoli, set di caratteri
    // e collazioni, avvisa con Reloaded e avvia la lettura completa in
    // background. Solleva EzFbMetaPackageMissing come LoadMetadata.
    procedure OpenMetadata(CallBack: TProc<string> = nil);

    // ZC 27.11.2026: garantisce il modello completo. Se la lettura in
    // background e' in corso la aspetta, con OnFullMetadataWait del
    // gestore; se manca o non e' riuscita legge tutto con LoadMetadata. Non
    // fa niente se il modello e' gia' completo o non e' mai stato letto
    // (mlNone): in quel caso il comportamento resta quello di prima.
    procedure EnsureFullMetadata;

    // Garantisce che il testo dell'oggetto sia nel modello. Name è il nome
    // del modello: per le routine di package 'PACKAGE.ROUTINE', il cui testo
    // sta nel corpo del package e resta vuoto.
    procedure EnsureSource(Kind: TzFbSourceKind; const Name: string);

    // Testo di tutti gli oggetti dei tipi indicati: serve al confronto fra
    // database e ai generatori, che lavorano sul modello intero.
    procedure EnsureAllSources(Kinds: TzFbSourceKinds = AllSourceKinds);

    // Rilegge dal database il solo oggetto indicato, testo compreso, e avvisa
    // gli ascoltatori con TzFbMetadataChange.ForObject: serve dopo una
    // modifica fatta da un editor di oggetto, al posto di rileggere tutto.
    // ObjectType: TABLE, VIEW, PROCEDURE, FUNCTION, TRIGGER, DOMAIN,
    // SEQUENCE, PACKAGE (con le sue routine), EXCEPTION e ROLE (questi due
    // solo con ExceptionsAndRolesAvailable). Restituisce False se
    // l'oggetto non esiste più: è stato tolto dal modello.
    // Una TABLE porta con sé i suoi trigger (dal 2026-11-17, rilascio 041):
    // indici e vincoli stanno già dentro la tabella del modello, i trigger in
    // un elenco a parte e si rileggono qui.
    function ReloadObject(const ObjectType, ObjectName: string): Boolean;

    // Valore iniziale, incremento e descrizione del generatore, da
    // META.SEQUENCE_DETAILS: META.SEQUENCES dà solo il nome. Restituisce
    // False se il package installato non ha la routine (prima della 3.0.0)
    // o il generatore non c'è. Ensure legge una volta per sessione nel
    // modello; Read legge sempre, anche in un modello diverso.
    function EnsureSequenceDetails(const Name: string): Boolean;
    function ReadSequenceDetails(Generator: TzmdGenerator): Boolean;

    // Permessi del database (Metadata.Privileges, dal 2026-11-26), letti con
    // META.OBJECT_PRIVILEGES solo quando servono (confronto delle strutture,
    // Grant Manager): sono decine di migliaia di righe e LoadMetadata non li
    // legge. EnsurePrivileges li legge la prima volta e poi non piu', fino al
    // prossimo LoadMetadata; ReloadPrivileges li rilegge sempre (dopo uno
    // script di GRANT o REVOKE) e avvisa gli ascoltatori con
    // TzFbMetadataChange.ForObject('PRIVILEGES', ''). Tutte e due
    // restituiscono False, senza leggere niente, se il package e' piu'
    // vecchio della 3.0.0 (PrivilegesAvailable): in quel caso i permessi del
    // modello restano vuoti con Loaded falso, e chi li usa non deve
    // scambiarli per un database senza permessi.
    function EnsurePrivileges: Boolean;
    function ReloadPrivileges: Boolean;

    // ZC 26.11.2026: dipendenze fra oggetti (Metadata.ObjectDependencies), lette
    // con META.DEPENDENCIES la prima volta che servono e poi non piu', fino
    // al prossimo LoadMetadata. False, senza leggere niente, se il package e'
    // piu' vecchio della 3.1.0 (DependenciesAvailable).
    function EnsureDependencies: Boolean;

    // Ascoltatori dei cambiamenti del modello. Un metodo iscritto due volte
    // viene avvisato una volta sola.
    procedure Subscribe(const Listener: TzFbMetadataChangedEvent);
    procedure Unsubscribe(const Listener: TzFbMetadataChangedEvent);
    procedure NotifyMetadataChanged(const Change: TzFbMetadataChange);

    // Letture aperte (rilascio 043, vedi in testa alla unit). Un metodo
    // iscritto due volte viene chiamato una volta sola. ReleaseData chiama
    // gli iscritti in ordine e si ferma al primo che risponde False
    // (Annulla); Requester è l'oggetto che chiede, che pensa da sé alla sua
    // lettura e non viene chiamato.
    procedure RegisterDataHolder(const Query: TzFbReleaseDataQuery);
    procedure UnregisterDataHolder(const Query: TzFbReleaseDataQuery);
    function ReleaseData(const ObjectType, ObjectName, Reason: string; const Requester: TObject = nil): Boolean;

    // Rilegge lo stato del package META (dopo un'installazione fatta da
    // fuori, per esempio da uno script).
    procedure RefreshMetaPackage;

    // Installa o aggiorna il package META. Va chiamata solo dopo la
    // conferma dell'utente: modifica il database.
    procedure InstallMetaPackage;

    // Serve alle finestre che lavorano su due database, come il confronto
    // dei metadati: da qui si raggiungono le altre sessioni aperte.
    property Manager: TzFbSessionManager read FManager;
    property Metadata: TzMetadata read FMetadata;
    // Esegue gli script sulla connessione della sessione, che va aperta
    // prima (Connect); una sola esecuzione alla volta (InEsecuzione).
    property ScriptExecutor: TzFbEsecutoreScript read FScriptExecutor;
    property MetaPackage: TzFbMetaPackageInfo read FMetaPackage;

    // ZC 27.11.2026: apertura in due tempi. FullMetadataLoading e' vero
    // mentre il thread legge; FullMetadataStep dice il passo (per la barra
    // di stato); FullMetadataError l'errore dell'ultima lettura in
    // background, vuoto se e' riuscita
    property MetadataLevel: TzFbMetadataLevel read FMetadataLevel;
    property FullMetadataLoading: Boolean read GetFullMetadataLoading;
    property FullMetadataStep: string read FFullMetadataStep;
    property FullMetadataError: string read FFullMetadataError;

    // True quando il package installato ha META.OBJECT_SOURCE (3.0.0): il
    // testo di un oggetto si legge da solo; con la 2.0 EnsureSource legge
    // quello di tutti gli oggetti dello stesso tipo.
    property SourceOnDemand: Boolean read GetSourceOnDemand;

    // True quando il package installato ha META.EXCEPTIONS e META.ROLES
    // (3.0.0): solo allora il modello contiene eccezioni e ruoli. Con la 2.0
    // le due collezioni restano vuote e i loro editor non si aprono.
    property ExceptionsAndRolesAvailable: Boolean read GetExceptionsAndRolesAvailable;

    // True quando il package installato ha META.OBJECT_PRIVILEGES (3.0.0)
    property PrivilegesAvailable: Boolean read GetPrivilegesAvailable;

    // ZC 26.11.2026: True quando il package installato ha META.DEPENDENCIES
    // (3.1.0)
    property DependenciesAvailable: Boolean read GetDependenciesAvailable;

    // True quando il package installato è almeno alla versione indicata
    // (False se manca).
    function PackageAtLeast(const Version: string): Boolean;

    // Set di caratteri e collazioni del database, letti da LoadMetadata con
    // META.CHARACTER_SETS e META.COLLATIONS (3.0.0). Con la 2.0 restano
    // vuoti e CharacterSetsAvailable è False.
    function FindCharacterSet(const Name: string): TzFbCharacterSet;
    function FindCollation(const Name: string): TzFbCollation;
    property CharacterSets: TObjectList<TzFbCharacterSet> read FCharacterSets;
    property Collations: TObjectList<TzFbCollation> read FCollations;
    property CharacterSetsAvailable: Boolean read GetCharacterSetsAvailable;
  end;

  TzFbSessionEvent = procedure(Sender: TObject; Session: TzFbSession) of object;
  TzFbSessionCloseQueryEvent = procedure(Sender: TObject; Session: TzFbSession; var CanClose: Boolean) of object;

  TzFbSessionManager = class(TComponent)
  private
    FRegistry: TzFbDatabaseRegistry;
    FSessions: TObjectList<TzFbSession>;
    FDriverLinks: TzFbDriverLinks;
    FActiveSession: TzFbSession;
    FOnSessionOpened: TzFbSessionEvent;
    FOnSessionClosing: TzFbSessionEvent;
    FOnSessionCloseQuery: TzFbSessionCloseQueryEvent;
    FOnActiveSessionChanged: TzFbSessionEvent;
    FOnSessionStateChanged: TzFbSessionEvent;
    // ZC 27.11.2026
    FOnFullMetadataWait: TzFbFullMetadataWaitEvent;
    FOnFullMetadataStateChanged: TzFbSessionEvent;
    function GetCount: Integer;
    function GetSession(Index: Integer): TzFbSession;
    procedure SetActiveSession(const Value: TzFbSession);
    procedure SessionStateChanged(Sender: TObject);
  public
    constructor Create(aOwner: TComponent; aRegistry: TzFbDatabaseRegistry); reintroduce;
    destructor Destroy; override;

    // Apre la sessione, o restituisce quella già aperta sullo stesso database.
    function Open(Registration: TzFbDatabaseRegistration): TzFbSession;
    // Modifica (2026-11-17, rilascio 042): con Ask vero si chiede prima a
    // OnSessionCloseQuery, che può rifiutare (una finestra con modifiche in
    // sospeso a cui l'utente risponde Annulla): la sessione allora resta
    // aperta e Close restituisce False. Prima la sessione si chiudeva lo
    // stesso e la finestra restava su una connessione chiusa. Con Ask falso
    // (distruzione del gestore, uscita dal programma) non si chiede niente
    function Close(Session: TzFbSession; const Ask: Boolean = True): Boolean;
    // si ferma alla prima sessione che rifiuta
    function CloseAll(const Ask: Boolean = True): Boolean;
    function Find(Registration: TzFbDatabaseRegistration): TzFbSession;

    property Registry: TzFbDatabaseRegistry read FRegistry;
    property DriverLinks: TzFbDriverLinks read FDriverLinks;
    property Count: Integer read GetCount;
    property Sessions[Index: Integer]: TzFbSession read GetSession; default;
    property ActiveSession: TzFbSession read FActiveSession write SetActiveSession;

    property OnSessionOpened: TzFbSessionEvent read FOnSessionOpened write FOnSessionOpened;
    // prima della chiusura, solo con Ask vero: CanClose falso la ferma
    property OnSessionCloseQuery: TzFbSessionCloseQueryEvent read FOnSessionCloseQuery write FOnSessionCloseQuery;
    property OnSessionClosing: TzFbSessionEvent read FOnSessionClosing write FOnSessionClosing;
    property OnActiveSessionChanged: TzFbSessionEvent read FOnActiveSessionChanged write FOnActiveSessionChanged;
    property OnSessionStateChanged: TzFbSessionEvent read FOnSessionStateChanged write FOnSessionStateChanged;
    // ZC 27.11.2026: finestra di attesa di EnsureFullMetadata (la sessione
    // non apre finestre); senza gestore l'attesa avviene senza segni
    property OnFullMetadataWait: TzFbFullMetadataWaitEvent read FOnFullMetadataWait write FOnFullMetadataWait;
    // ZC 27.11.2026: la lettura in background e' partita, ha cambiato passo
    // o e' finita (FullMetadataLoading, FullMetadataStep)
    property OnFullMetadataStateChanged: TzFbSessionEvent read FOnFullMetadataStateChanged write FOnFullMetadataStateChanged;
  end;

implementation

uses
  Winapi.Windows,
  Data.DB,
  FireDAC.Stan.Param,
  FireDAC.Comp.Client,
  zMetadata.Loader;

const
  // testo dell'oggetto per META.OBJECT_SOURCE
  SourceObjectType: array [TzFbSourceKind] of string = ('PROCEDURE', 'FUNCTION', 'VIEW', 'TRIGGER');

  // testo di tutti gli oggetti di un tipo, con le routine della 2.0.0
  // (LOAD_SOURCE = TRUE): nome, package, testo
  AllSourcesQuery: array [TzFbSourceKind] of string = (
    'SELECT PROCEDURE_NAME, PACKAGE_NAME, PROCEDURE_SOURCE FROM META.PROCEDURES(TRUE)',
    'SELECT FUNCTION_NAME, PACKAGE_NAME, FUNCTION_SOURCE FROM META.FUNCTIONS(TRUE)',
    'SELECT VIEW_NAME, CAST(NULL AS VARCHAR(63)), VIEW_SOURCE FROM META.VIEWS(TRUE)',
    'SELECT TRIGGER_NAME, CAST(NULL AS VARCHAR(63)), TRIGGER_SOURCE FROM META.TRIGGERS(NULL, TRUE)');

  ObjectSourceVersion = '3.0.0';

  // META.SEQUENCE_DETAILS c'è dalla stessa versione di OBJECT_SOURCE
  SequenceDetailsVersion = '3.0.0';

  // META.EXCEPTIONS e META.ROLES, dalla stessa versione
  ExceptionsAndRolesVersion = '3.0.0';

  // META.CHARACTER_SETS e META.COLLATIONS, dalla stessa versione
  CharacterSetsVersion = '3.0.0';

  // META.OBJECT_PRIVILEGES, dalla stessa versione (2026-11-26)
  PrivilegesVersion = '3.0.0';

  // ZC 26.11.2026: META.DEPENDENCIES
  DependenciesVersion = '3.1.0';

function SequenceKey(const Name: string): string;
begin
  Result := 'SEQUENCE|' + UpperCase(Name);
end;

type
  // ZC 27.11.2026: lettura completa del modello in background (vedi in testa
  // alla unit). Connessione e modello sono suoi: nel thread principale si
  // creano, nel thread si usano, e dopo WaitFor si liberano di nuovo nel
  // thread principale. I passi arrivano alla sessione con Queue (barra di
  // stato) e in Step (finestra di attesa di EnsureFullMetadata, che tiene
  // fermo il thread principale e non vedrebbe le chiamate in coda).
  TzFbFullMetadataLoader = class(TThread)
  private
    FSession: TzFbSession;
    FConnection: TzFbConnection;
    FModel: TzMetadata;
    FWithExceptionsAndRoles: Boolean;
    FErrorMessage: string;
    FStep: string;
    procedure SetStep(const Value: string);
    function GetStep: string;
  protected
    procedure Execute; override;
  public
    constructor Create(aSession: TzFbSession; const aWithExceptionsAndRoles: Boolean);
    destructor Destroy; override;
    // dal thread principale: interrompe l'istruzione in corso sul server
    procedure CancelJob;
    property Model: TzMetadata read FModel;
    // vuoto se la lettura e' riuscita; da leggere dopo WaitFor
    property ErrorMessage: string read FErrorMessage;
    property Step: string read GetStep;
  end;

constructor TzFbFullMetadataLoader.Create(aSession: TzFbSession; const aWithExceptionsAndRoles: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;

  FSession := aSession;
  FWithExceptionsAndRoles := aWithExceptionsAndRoles;

  // nel thread principale: DriverLinkFor usa un dizionario non protetto
  FConnection := TzFbConnection.Create(nil, aSession.Manager.DriverLinks, aSession.Registration);
  // niente cursore d'attesa di FireDAC da un thread secondario
  FConnection.Database.ResourceOptions.SilentMode := True;

  FModel := TzMetadata.Create(nil);
end;

destructor TzFbFullMetadataLoader.Destroy;
begin
  // ferma il thread e lo aspetta prima di liberare cio' che usa
  inherited;

  FreeAndNil(FConnection);
  FreeAndNil(FModel);
end;

procedure TzFbFullMetadataLoader.SetStep(const Value: string);
begin
  TMonitor.Enter(Self);
  try
    FStep := Value;
  finally
    TMonitor.Exit(Self);
  end;
end;

function TzFbFullMetadataLoader.GetStep: string;
begin
  TMonitor.Enter(Self);
  try
    Result := FStep;
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TzFbFullMetadataLoader.CancelJob;
begin
  // la connessione puo' essere ancora chiusa o appena chiusa: in quel caso
  // non c'e' niente da interrompere, e il thread si ferma da se' al passo
  // successivo (Terminated)
  try
    if FConnection.Connected then
      FConnection.Database.AbortJob(True);
  except
    // l'interruzione non riuscita lascia finire l'istruzione in corso
  end;
end;

procedure TzFbFullMetadataLoader.Execute;
begin
  try
    FConnection.Connect;

    // stessa lettura di TzFbSession.LoadMetadata: senza testi e senza il
    // package BASE
    FillFirebirdMetadata(FModel, FConnection.Database, FConnection.ReadTransaction, False,
      procedure(Messaggio: string)
      begin
        if Terminated then
          System.SysUtils.Abort;

        SetStep(Messaggio);

        Queue(
          procedure
          begin
            FSession.FullLoaderStep(Self, Messaggio);
          end);
      end, False);

    if not Terminated and FWithExceptionsAndRoles then
      FillFirebirdExceptionsAndRoles(FModel, FConnection.Database, FConnection.ReadTransaction);

    if Terminated then
      System.SysUtils.Abort;

    FConnection.Disconnect;
  except
    on E: Exception do
    begin
      FErrorMessage := E.Message;

      if FErrorMessage = '' then
        FErrorMessage := 'Lettura dei metadati interrotta';
    end;
  end;

  if not Terminated then
    Queue(
      procedure
      begin
        FSession.FullLoaderFinished(Self);
      end);
end;

{ TzFbMetadataChange }

class function TzFbMetadataChange.Reloaded: TzFbMetadataChange;
begin
  Result.WholeModel := True;
  Result.ObjectType := '';
  Result.ObjectName := '';
  Result.DetailsOnly := False;
end;

class function TzFbMetadataChange.DetailsLoaded: TzFbMetadataChange;
begin
  Result := Reloaded;
  Result.DetailsOnly := True;
end;

class function TzFbMetadataChange.ForObject(const aObjectType, aObjectName: string): TzFbMetadataChange;
begin
  Result.WholeModel := False;
  Result.ObjectType := aObjectType;
  Result.ObjectName := aObjectName;
  Result.DetailsOnly := False;
end;

{ TzFbSession }

constructor TzFbSession.Create(aOwner: TComponent; aManager: TzFbSessionManager; aRegistration: TzFbDatabaseRegistration);
begin
  FManager := aManager;
  FListeners := TList<TzFbMetadataChangedEvent>.Create;
  FDataHolders := TList<TzFbReleaseDataQuery>.Create;
  FSourcesLoaded := TDictionary<string, Boolean>.Create;
  FCharacterSets := TObjectList<TzFbCharacterSet>.Create(True);
  FCollations := TObjectList<TzFbCollation>.Create(True);
  // ZC 27.11.2026
  FPendingReloads := TStringList.Create;
  FPendingReloads.Duplicates := dupIgnore;
  FPendingReloads.Sorted := True;

  inherited Create(aOwner, aManager.DriverLinks, aRegistration);

  FMetadata := TzMetadata.Create(Self);

  FScriptExecutor := TzFbEsecutoreScript.Create(Database);
end;

destructor TzFbSession.Destroy;
begin
  // ZC 27.11.2026: il thread usa registrazione e gestore della sessione
  CancelFullLoader;

  // prima della connessione: la sua transazione è agganciata a Database
  FreeAndNil(FScriptExecutor);

  // inherited chiude il collegamento e richiama BeforeDisconnect, che usa
  // il modello: elenchi liberati solo dopo
  inherited;

  FreeAndNil(FSourcesLoaded);
  FreeAndNil(FListeners);
  FreeAndNil(FDataHolders);
  FreeAndNil(FCollations);
  FreeAndNil(FCharacterSets);
  FreeAndNil(FPendingReloads);
end;

procedure TzFbSession.AfterConnect;
begin
  inherited;

  FMetaPackage := TzFbMetaPackage.Check(Database, ReadTransaction);
end;

procedure TzFbSession.BeforeDisconnect;
begin
  // ZC 27.11.2026: il thread legge da una connessione sua, ma il suo modello
  // finirebbe in quello di una sessione scollegata
  CancelFullLoader;
  FMetadataLevel := mlNone;

  inherited;

  if Assigned(FMetadata) then
  begin
    FMetadata.Clear;
    FMetadata.Loaded := False;
  end;

  if Assigned(FSourcesLoaded) then
    FSourcesLoaded.Clear;

  if Assigned(FCharacterSets) then
    FCharacterSets.Clear;

  if Assigned(FCollations) then
    FCollations.Clear;

  FAllSourcesLoaded := [];
end;

procedure TzFbSession.RefreshMetaPackage;
begin
  if Connected then
    FMetaPackage := TzFbMetaPackage.Check(Database, ReadTransaction);
end;

procedure TzFbSession.InstallMetaPackage;
begin
  if not Connected then
    Connect;

  TzFbMetaPackage.Install(Database);

  // la transazione di lettura è read committed: vede il package appena
  // confermato senza bisogno di riaprirla
  RefreshMetaPackage;
end;

function TzFbSession.GetSourceOnDemand: Boolean;
begin
  Result := (FMetaPackage.State <> mpsMissing) and (TzFbMetaPackage.CompareVersions(FMetaPackage.InstalledVersion, ObjectSourceVersion) >= 0);
end;

function TzFbSession.GetExceptionsAndRolesAvailable: Boolean;
begin
  Result := (FMetaPackage.State <> mpsMissing) and (TzFbMetaPackage.CompareVersions(FMetaPackage.InstalledVersion, ExceptionsAndRolesVersion) >= 0);
end;

function TzFbSession.GetPrivilegesAvailable: Boolean;
begin
  Result := PackageAtLeast(PrivilegesVersion);
end;

function TzFbSession.EnsurePrivileges: Boolean;
begin
  if not PrivilegesAvailable then
    Exit(False);

  if FMetadata.Privileges.Loaded then
    Exit(True);

  if not Connected then
    Connect;

  FillFirebirdPrivileges(FMetadata, Database, ReadTransaction);
  Result := True;
end;

function TzFbSession.ReloadPrivileges: Boolean;
begin
  if not PrivilegesAvailable then
    Exit(False);

  if not Connected then
    Connect;

  // la transazione di lettura e' read committed: vede i GRANT appena
  // confermati
  FillFirebirdPrivileges(FMetadata, Database, ReadTransaction);
  NotifyMetadataChanged(TzFbMetadataChange.ForObject('PRIVILEGES', ''));
  Result := True;
end;

function TzFbSession.GetDependenciesAvailable: Boolean;
begin
  Result := PackageAtLeast(DependenciesVersion);
end;

function TzFbSession.EnsureDependencies: Boolean;
begin
  if not DependenciesAvailable then
    Exit(False);

  if FMetadata.ObjectDependencies.Loaded then
    Exit(True);

  if not Connected then
    Connect;

  FillFirebirdDependencies(FMetadata, Database, ReadTransaction);
  Result := True;
end;

function TzFbSession.PackageAtLeast(const Version: string): Boolean;
begin
  Result := (FMetaPackage.State <> mpsMissing) and (TzFbMetaPackage.CompareVersions(FMetaPackage.InstalledVersion, Version) >= 0);
end;

function TzFbSession.GetCharacterSetsAvailable: Boolean;
begin
  Result := PackageAtLeast(CharacterSetsVersion);
end;

procedure TzFbSession.LoadCharacterSetsAndCollations;
var
  Query: TFDQuery;
  CharacterSet: TzFbCharacterSet;
  Collation: TzFbCollation;
begin
  FCharacterSets.Clear;
  FCollations.Clear;

  Query := TFDQuery.Create(nil);
  try
    Query.Connection := Database;
    Query.Transaction := ReadTransaction;
    Query.FetchOptions.Unidirectional := True;

    Query.SQL.Text := 'SELECT CHARACTER_SET_ID, CHARACTER_SET_NAME, DEFAULT_COLLATE_NAME, BYTES_PER_CHARACTER, SYSTEM_FLAG FROM META.CHARACTER_SETS';
    Query.Open;

    while not Query.Eof do
    begin
      CharacterSet := TzFbCharacterSet.Create;
      CharacterSet.Id := Query.FieldByName('CHARACTER_SET_ID').AsInteger;
      CharacterSet.Name := Trim(Query.FieldByName('CHARACTER_SET_NAME').AsString);
      CharacterSet.DefaultCollation := Trim(Query.FieldByName('DEFAULT_COLLATE_NAME').AsString);
      CharacterSet.BytesPerCharacter := Query.FieldByName('BYTES_PER_CHARACTER').AsInteger;
      CharacterSet.IsSystem := Query.FieldByName('SYSTEM_FLAG').AsInteger <> 0;
      FCharacterSets.Add(CharacterSet);

      Query.Next;
    end;

    Query.Close;

    Query.SQL.Text := 'SELECT COLLATION_ID, COLLATION_NAME, CHARACTER_SET_ID, CHARACTER_SET_NAME, BASE_COLLATION_NAME, SPECIFIC_ATTRIBUTES, ' +
      'COLLATION_ATTRIBUTES, SYSTEM_FLAG FROM META.COLLATIONS';
    Query.Open;

    while not Query.Eof do
    begin
      Collation := TzFbCollation.Create;
      Collation.Id := Query.FieldByName('COLLATION_ID').AsInteger;
      Collation.Name := Trim(Query.FieldByName('COLLATION_NAME').AsString);
      Collation.CharacterSetId := Query.FieldByName('CHARACTER_SET_ID').AsInteger;
      Collation.CharacterSetName := Trim(Query.FieldByName('CHARACTER_SET_NAME').AsString);
      Collation.BaseCollation := Trim(Query.FieldByName('BASE_COLLATION_NAME').AsString);
      Collation.SpecificAttributes := Trim(Query.FieldByName('SPECIFIC_ATTRIBUTES').AsString);
      Collation.Attributes := Query.FieldByName('COLLATION_ATTRIBUTES').AsInteger;
      Collation.IsSystem := Query.FieldByName('SYSTEM_FLAG').AsInteger <> 0;
      FCollations.Add(Collation);

      Query.Next;
    end;
  finally
    FreeAndNil(Query);
  end;
end;

function TzFbSession.FindCharacterSet(const Name: string): TzFbCharacterSet;
var
  CharacterSet: TzFbCharacterSet;
begin
  for CharacterSet in FCharacterSets do
    if SameText(CharacterSet.Name, Name) then
      Exit(CharacterSet);

  Result := nil;
end;

function TzFbSession.FindCollation(const Name: string): TzFbCollation;
var
  Collation: TzFbCollation;
begin
  for Collation in FCollations do
    if SameText(Collation.Name, Name) then
      Exit(Collation);

  Result := nil;
end;

procedure TzFbSession.LoadMetadata(const LoadSource: Boolean; CallBack: TProc<string>);
begin
  // ZC 27.11.2026: una lettura in background in corso si ferma: questa
  // rilegge tutto, e il suo risultato sarebbe piu' vecchio
  CancelFullLoader;

  if not Connected then
    Connect;

  if FMetaPackage.State = mpsMissing then
    raise EzFbMetaPackageMissing.Create(FMetaPackage.Description);

  FMetadata.Clear;
  FSourcesLoaded.Clear;
  FMetadataLevel := mlNone;

  // loadBase a False: picklist, lookup e dizionario dati del package BASE
  // servono a Gesty e WT, non agli strumenti, che non li leggono da nessuna
  // parte. Su GESTY del banco BASE.DATA_DICTIONARY da sola costa 3,8 s dei
  // 5,8 s dell'intera lettura dei metadati (misura del 2026-11-13)
  FillFirebirdMetadata(FMetadata, Database, ReadTransaction, LoadSource, CallBack, False);

  LoadSessionExtras;

  if LoadSource then
    FAllSourcesLoaded := AllSourceKinds
  else
    FAllSourcesLoaded := [];

  FMetadata.Loaded := True;
  FMetadataLevel := mlFull;
  FFullMetadataError := '';

  NotifyMetadataChanged(TzFbMetadataChange.Reloaded);
end;

// ZC 27.11.2026: le letture che LoadMetadata e OpenMetadata fanno dopo il
// modello
procedure TzFbSession.LoadSessionExtras;
begin
  // due letture piccole, solo dove il package le ha
  if ExceptionsAndRolesAvailable then
    FillFirebirdExceptionsAndRoles(FMetadata, Database, ReadTransaction);

  // fuori dal modello: con META 2.0 gli elenchi restano vuoti
  if CharacterSetsAvailable then
    LoadCharacterSetsAndCollations
  else
  begin
    FCharacterSets.Clear;
    FCollations.Clear;
  end;
end;

procedure TzFbSession.RefreshMetadata;
begin
  LoadMetadata(False, nil);
end;

// ZC 27.11.2026: apertura in due tempi (vedi in testa alla unit)
procedure TzFbSession.OpenMetadata(CallBack: TProc<string>);
begin
  CancelFullLoader;

  if not Connected then
    Connect;

  if FMetaPackage.State = mpsMissing then
    raise EzFbMetaPackageMissing.Create(FMetaPackage.Description);

  FMetadata.Clear;
  FSourcesLoaded.Clear;
  FAllSourcesLoaded := [];
  FMetadataLevel := mlNone;

  FillFirebirdMetadataNames(FMetadata, Database, ReadTransaction, CallBack);

  LoadSessionExtras;

  FMetadata.Loaded := True;
  FMetadataLevel := mlNames;
  FFullMetadataError := '';

  NotifyMetadataChanged(TzFbMetadataChange.Reloaded);

  StartFullLoader;
end;

procedure TzFbSession.StartFullLoader;
var
  Loader: TzFbFullMetadataLoader;
begin
  CancelFullLoader;

  try
    Loader := TzFbFullMetadataLoader.Create(Self, ExceptionsAndRolesAvailable);
  except
    on E: Exception do
    begin
      // senza thread i dettagli si leggono al primo EnsureFullMetadata
      FFullMetadataError := E.Message;
      Exit;
    end;
  end;

  FPendingReloads.Clear;
  FFullMetadataStep := 'Lettura dei dettagli';
  FFullLoader := Loader;
  Loader.Start;

  DoFullMetadataStateChanged;
end;

procedure TzFbSession.CancelFullLoader;
var
  Loader: TzFbFullMetadataLoader;
begin
  if not Assigned(FFullLoader) then
    Exit;

  Loader := TzFbFullMetadataLoader(FFullLoader);
  FFullLoader := nil;

  // il thread si ferma al passo successivo; l'istruzione in corso sul
  // server la interrompe CancelJob
  Loader.Terminate;
  Loader.CancelJob;
  Loader.WaitFor;
  TThread.RemoveQueuedEvents(Loader);
  Loader.Free;

  FPendingReloads.Clear;
  FFullMetadataStep := '';

  DoFullMetadataStateChanged;
end;

// Nel thread principale, a lettura finita (FullLoaderFinished) o dentro
// EnsureFullMetadata dopo l'attesa
procedure TzFbSession.ApplyFullMetadata;
var
  Loader: TzFbFullMetadataLoader;
  Pending: TArray<string>;
  Voce: string;
  Separatore: Integer;
begin
  if not Assigned(FFullLoader) then
    Exit;

  Loader := TzFbFullMetadataLoader(FFullLoader);
  FFullLoader := nil;

  Loader.WaitFor;
  TThread.RemoveQueuedEvents(Loader);
  try
    FFullMetadataError := Loader.ErrorMessage;

    if FFullMetadataError = '' then
    begin
      // le collezioni lette dal thread passano nel modello della sessione,
      // quelle dei soli nomi nel modello del thread, che le libera
      FMetadata.ExchangeContent(Loader.Model);

      // i testi e i dettagli dei generatori letti fin qui stavano negli
      // oggetti di prima
      FSourcesLoaded.Clear;
      FAllSourcesLoaded := [];
      FMetadataLevel := mlFull;
    end;
  finally
    Loader.Free;
  end;

  Pending := FPendingReloads.ToStringArray;
  FPendingReloads.Clear;
  FFullMetadataStep := '';

  DoFullMetadataStateChanged;

  if FMetadataLevel <> mlFull then
    Exit;

  NotifyMetadataChanged(TzFbMetadataChange.DetailsLoaded);

  // gli oggetti cambiati durante la lettura (DDL dall'editor SQL o da un
  // editor di oggetto) si rileggono: il thread puo' averli letti prima
  for Voce in Pending do
  begin
    Separatore := Pos('|', Voce);
    ReloadObject(Copy(Voce, 1, Separatore - 1), Copy(Voce, Separatore + 1, MaxInt));
  end;
end;

procedure TzFbSession.FullLoaderStep(Loader: TThread; const Step: string);
begin
  if Loader <> FFullLoader then
    Exit;

  FFullMetadataStep := Step;
  DoFullMetadataStateChanged;
end;

procedure TzFbSession.FullLoaderFinished(Loader: TThread);
begin
  if Loader <> FFullLoader then
    Exit;

  ApplyFullMetadata;
end;

procedure TzFbSession.EnsureFullMetadata;
var
  Loader: TzFbFullMetadataLoader;
begin
  if (FMetadataLevel <> mlNames) or not Connected then
    Exit;

  if Assigned(FFullLoader) then
  begin
    Loader := TzFbFullMetadataLoader(FFullLoader);

    DoFullMetadataWait(fwStart, 'Lettura dei dettagli dei metadati...');
    try
      // le chiamate in coda del thread non arrivano finche' il thread
      // principale aspetta: il passo si legge da Step
      while WaitForSingleObject(Loader.Handle, 200) = WAIT_TIMEOUT do
        DoFullMetadataWait(fwProgress, Loader.Step);
    finally
      DoFullMetadataWait(fwStop, '');
    end;

    ApplyFullMetadata;
  end;

  if FMetadataLevel = mlFull then
    Exit;

  // thread mai partito o non riuscito: tutto subito, come prima
  DoFullMetadataWait(fwStart, 'Lettura dei metadati...');
  try
    LoadMetadata(False,
      procedure(Messaggio: string)
      begin
        DoFullMetadataWait(fwProgress, Messaggio);
      end);
  finally
    DoFullMetadataWait(fwStop, '');
  end;
end;

procedure TzFbSession.DoFullMetadataWait(Phase: TzFbFullMetadataWaitPhase; const Text: string);
begin
  if Assigned(FManager) and Assigned(FManager.FOnFullMetadataWait) then
    FManager.FOnFullMetadataWait(Self, Phase, Text);
end;

procedure TzFbSession.DoFullMetadataStateChanged;
begin
  // non durante la distruzione: l'ospite guarderebbe una sessione a meta'
  if csDestroying in ComponentState then
    Exit;

  if Assigned(FManager) and Assigned(FManager.FOnFullMetadataStateChanged) then
    FManager.FOnFullMetadataStateChanged(FManager, Self);
end;

function TzFbSession.GetFullMetadataLoading: Boolean;
begin
  Result := Assigned(FFullLoader);
end;

function TzFbSession.SourceKey(Kind: TzFbSourceKind; const Name: string): string;
begin
  Result := SourceObjectType[Kind] + '|' + UpperCase(Name);
end;

function TzFbSession.FindSourceItem(Kind: TzFbSourceKind; const Name: string): TzMetadataSourceCodeItem;
var
  Index: Integer;
begin
  Result := nil;

  case Kind of
    skProcedure:
      begin
        Index := FMetadata.Procedures.IndexOf(Name);
        if Index >= 0 then
          Result := FMetadata.Procedures[Index];
      end;
    skFunction:
      begin
        Index := FMetadata.Functions.IndexOf(Name);
        if Index >= 0 then
          Result := FMetadata.Functions[Index];
      end;
    skView:
      begin
        Index := FMetadata.Views.IndexOf(Name);
        if Index >= 0 then
          Result := FMetadata.Views[Index];
      end;
    skTrigger:
      begin
        Index := FMetadata.Triggers.IndexOf(Name);
        if Index >= 0 then
          Result := FMetadata.Triggers[Index];
      end;
  end;
end;

procedure TzFbSession.EnsureSource(Kind: TzFbSourceKind; const Name: string);
var
  Item: TzMetadataSourceCodeItem;
  Key: string;
begin
  if not Connected or not FMetadata.Loaded then
    Exit;

  if Kind in FAllSourcesLoaded then
    Exit;

  Key := SourceKey(Kind, Name);

  if FSourcesLoaded.ContainsKey(Key) then
    Exit;

  if not SourceOnDemand then
  begin
    // META 2.0: nessuna routine restituisce il testo di un solo oggetto,
    // si leggono tutti quelli del tipo, una volta per sessione
    EnsureAllSources([Kind]);
    Exit;
  end;

  Item := FindSourceItem(Kind, Name);

  if not Assigned(Item) then
    Exit;

  LoadOneSource(Kind, Item);

  FSourcesLoaded.AddOrSetValue(Key, True);
end;

procedure TzFbSession.LoadOneSource(Kind: TzFbSourceKind; Item: TzMetadataSourceCodeItem);
var
  Query: TFDQuery;
  PackageName: string;
  ObjectName: string;
begin
  PackageName := '';
  ObjectName := Item.Name;

  // il modello chiama le routine di package 'PACKAGE.ROUTINE'
  if Item is TzmdProcedure then
    PackageName := TzmdProcedure(Item).Package
  else
    if Item is TzmdFunction then
      PackageName := TzmdFunction(Item).Package;

  if PackageName <> '' then
    ObjectName := Copy(ObjectName, Length(PackageName) + 2, MaxInt);

  Query := TFDQuery.Create(nil);
  try
    Query.Connection := Database;
    Query.Transaction := ReadTransaction;
    Query.SQL.Text := 'SELECT OBJECT_SOURCE FROM META.OBJECT_SOURCE(:OBJECT_TYPE, :PACKAGE_NAME, :OBJECT_NAME)';
    Query.ParamByName('OBJECT_TYPE').AsString := SourceObjectType[Kind];
    Query.ParamByName('PACKAGE_NAME').AsString := PackageName;
    Query.ParamByName('OBJECT_NAME').AsString := ObjectName;
    Query.Open;

    Item.Source.Text := Trim(Query.Fields[0].AsString);
  finally
    FreeAndNil(Query);
  end;
end;

procedure TzFbSession.EnsureAllSources(Kinds: TzFbSourceKinds);
var
  Kind: TzFbSourceKind;
begin
  if not Connected or not FMetadata.Loaded then
    Exit;

  for Kind in Kinds - FAllSourcesLoaded do
  begin
    LoadAllSourcesOf(Kind);
    Include(FAllSourcesLoaded, Kind);
  end;
end;

function TzFbSession.ReloadObject(const ObjectType, ObjectName: string): Boolean;
var
  Kind: TzFbSourceKind;
  DroppedTriggers: TArray<string>;
  TriggerName: string;
begin
  Result := False;

  if not Connected or not FMetadata.Loaded then
    Exit;

  // con META 2.0 la lettura fallirebbe: eccezioni e ruoli non ci sono
  if (SameText(ObjectType, 'EXCEPTION') or SameText(ObjectType, 'ROLE')) and not ExceptionsAndRolesAvailable then
    Exit;

  // ZC 27.11.2026: il modello del thread puo' avere l'oggetto nella forma
  // di prima: si rilegge di nuovo dopo lo scambio (ApplyFullMetadata)
  if Assigned(FFullLoader) then
    FPendingReloads.Add(UpperCase(ObjectType) + '|' + ObjectName);

  // la transazione di lettura è read committed: vede subito quello che
  // l'esecutore ha appena confermato
  Result := ReloadFirebirdObject(FMetadata, Database, ReadTransaction, ObjectType, ObjectName);

  // Modifica (2026-11-17, rilascio 041): dopo un DROP TABLE i trigger della
  // tabella restavano nel modello e nell'albero, perché il caricatore
  // rilegge della tabella campi, chiavi, vincoli e indici ma non i trigger,
  // che il modello tiene in un elenco a parte
  DroppedTriggers := nil;

  if SameText(ObjectType, 'TABLE') then
    DroppedTriggers := ReloadTableTriggers(ObjectName, Result);

  // il testo è stato letto con l'oggetto: EnsureSource non deve rileggerlo
  for Kind := Low(TzFbSourceKind) to High(TzFbSourceKind) do
    if SameText(SourceObjectType[Kind], ObjectType) then
      FSourcesLoaded.AddOrSetValue(SourceKey(Kind, ObjectName), True);

  // il caricatore rilegge del generatore solo il nome: i dettagli si
  // riprendono prima di avvisare, perché gli editor li confrontano
  if Result and SameText(ObjectType, 'SEQUENCE') then
  begin
    FSourcesLoaded.Remove(SequenceKey(ObjectName));
    EnsureSequenceDetails(ObjectName);
  end;

  NotifyMetadataChanged(TzFbMetadataChange.ForObject(UpperCase(ObjectType), ObjectName));

  // Modifica (2026-11-17, rilascio 042): un editor aperto su un trigger tolto
  // insieme alla sua tabella (DROP TABLE) non sapeva di essere senza
  // oggetto, perché l'avviso era solo per la TABLE: ogni trigger uscito dal
  // modello ha il suo, come quando lo si toglie da solo con DROP TRIGGER, e
  // l'editor (TzFbObjectEditor) passa a "superato"
  for TriggerName in DroppedTriggers do
    NotifyMetadataChanged(TzFbMetadataChange.ForObject('TRIGGER', TriggerName));
end;

// I trigger della tabella escono dal modello; se la tabella c'è ancora (o è
// stata ricreata) si rileggono uno alla volta, testo compreso, con i nomi
// dati da META.TRIGGERS filtrato per tabella.
function TzFbSession.ReloadTableTriggers(const TableName: string; const TableExists: Boolean): TArray<string>;
var
  Index: Integer;
  Dropped: TStringList;
  TriggerName: string;
begin
  Result := nil;

  Dropped := TStringList.Create;
  try
    for Index := FMetadata.Triggers.Count - 1 downto 0 do
      if SameText(Trim(FMetadata.Triggers[Index].TableName), TableName) then
      begin
        Dropped.Add(FMetadata.Triggers[Index].Name);
        FSourcesLoaded.Remove(SourceKey(skTrigger, FMetadata.Triggers[Index].Name));
        FMetadata.Triggers.Delete(Index);
      end;

    if TableExists then
      ReloadTriggersOfTable(TableName);

    // usciti e non rientrati: non sono più nel database
    for TriggerName in Dropped do
      if FMetadata.Triggers.IndexOf(TriggerName) < 0 then
        Result := Result + [TriggerName];
  finally
    FreeAndNil(Dropped);
  end;
end;

procedure TzFbSession.ReloadTriggersOfTable(const TableName: string);
var
  Names: TStringList;
  Query: TFDQuery;
  TriggerName: string;
begin
  Names := TStringList.Create;
  try
    Query := TFDQuery.Create(nil);
    try
      Query.Connection := Database;
      Query.Transaction := ReadTransaction;
      Query.SQL.Text := 'SELECT TRIGGER_NAME FROM META.TRIGGERS(:PARAM_TABLE_NAME, FALSE)';
      Query.ParamByName('PARAM_TABLE_NAME').AsString := TableName;
      Query.Open;

      while not Query.Eof do
      begin
        Names.Add(Trim(Query.Fields[0].AsString));
        Query.Next;
      end;
    finally
      FreeAndNil(Query);
    end;

    for TriggerName in Names do
      if ReloadFirebirdObject(FMetadata, Database, ReadTransaction, 'TRIGGER', TriggerName) then
        FSourcesLoaded.AddOrSetValue(SourceKey(skTrigger, TriggerName), True);
  finally
    FreeAndNil(Names);
  end;
end;

function TzFbSession.ReadSequenceDetails(Generator: TzmdGenerator): Boolean;
var
  Query: TFDQuery;
begin
  Result := False;

  if not Assigned(Generator) or not Connected or (FMetaPackage.State = mpsMissing) then
    Exit;

  if TzFbMetaPackage.CompareVersions(FMetaPackage.InstalledVersion, SequenceDetailsVersion) < 0 then
    Exit;

  Query := TFDQuery.Create(nil);
  try
    Query.Connection := Database;
    Query.Transaction := ReadTransaction;
    Query.SQL.Text := 'SELECT INITIAL_VALUE, INCREMENT_VALUE, DESCRIPTION FROM META.SEQUENCE_DETAILS WHERE GENERATOR_NAME = :GENERATOR_NAME';
    Query.ParamByName('GENERATOR_NAME').AsString := Generator.Name;
    Query.Open;

    if Query.IsEmpty then
      Exit;

    Generator.InitialValue := Query.FieldByName('INITIAL_VALUE').AsLargeInt;
    Generator.Increment := Query.FieldByName('INCREMENT_VALUE').AsInteger;
    Generator.Description.Text := Trim(Query.FieldByName('DESCRIPTION').AsString);
    Generator.DetailsLoaded := True;

    Result := True;
  finally
    FreeAndNil(Query);
  end;
end;

function TzFbSession.EnsureSequenceDetails(const Name: string): Boolean;
var
  Index: Integer;
  Generator: TzmdGenerator;
begin
  Result := False;

  if not Connected or not FMetadata.Loaded then
    Exit;

  Index := FMetadata.Generators.IndexOf(Name);

  if Index < 0 then
    Exit;

  Generator := FMetadata.Generators[Index];

  if Generator.DetailsLoaded and FSourcesLoaded.ContainsKey(SequenceKey(Name)) then
    Exit(True);

  Result := ReadSequenceDetails(Generator);

  if Result then
    FSourcesLoaded.AddOrSetValue(SequenceKey(Name), True);
end;

procedure TzFbSession.LoadAllSourcesOf(Kind: TzFbSourceKind);
var
  Query: TFDQuery;
  Item: TzMetadataSourceCodeItem;
begin
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := Database;
    Query.Transaction := ReadTransaction;
    Query.FetchOptions.Unidirectional := True;
    Query.SQL.Text := AllSourcesQuery[Kind];
    Query.Open;

    while not Query.Eof do
    begin
      Item := FindSourceItem(Kind, FullMetadataName(Trim(Query.Fields[1].AsString), Trim(Query.Fields[0].AsString)));

      if Assigned(Item) then
        Item.Source.Text := Trim(Query.Fields[2].AsString);

      Query.Next;
    end;
  finally
    FreeAndNil(Query);
  end;
end;

function TzFbSession.IndexOfListener(const Listener: TzFbMetadataChangedEvent): Integer;
var
  Index: Integer;
  Candidate: TzFbMetadataChangedEvent;
begin
  for Index := 0 to FListeners.Count - 1 do
  begin
    // variabile locale: TMethod ammette solo il cast di variabile
    Candidate := FListeners[Index];

    if (TMethod(Candidate).Code = TMethod(Listener).Code) and (TMethod(Candidate).Data = TMethod(Listener).Data) then
      Exit(Index);
  end;

  Result := -1;
end;

procedure TzFbSession.Subscribe(const Listener: TzFbMetadataChangedEvent);
begin
  if not Assigned(Listener) then
    Exit;

  if IndexOfListener(Listener) < 0 then
    FListeners.Add(Listener);
end;

procedure TzFbSession.Unsubscribe(const Listener: TzFbMetadataChangedEvent);
var
  Index: Integer;
begin
  if not Assigned(FListeners) then
    Exit;

  Index := IndexOfListener(Listener);

  if Index >= 0 then
    FListeners.Delete(Index);
end;

function TzFbSession.IndexOfDataHolder(const Query: TzFbReleaseDataQuery): Integer;
var
  Index: Integer;
  Candidate: TzFbReleaseDataQuery;
begin
  for Index := 0 to FDataHolders.Count - 1 do
  begin
    // variabile locale: TMethod ammette solo il cast di variabile
    Candidate := FDataHolders[Index];

    if (TMethod(Candidate).Code = TMethod(Query).Code) and (TMethod(Candidate).Data = TMethod(Query).Data) then
      Exit(Index);
  end;

  Result := -1;
end;

procedure TzFbSession.RegisterDataHolder(const Query: TzFbReleaseDataQuery);
begin
  if not Assigned(Query) or not Assigned(FDataHolders) then
    Exit;

  if IndexOfDataHolder(Query) < 0 then
    FDataHolders.Add(Query);
end;

procedure TzFbSession.UnregisterDataHolder(const Query: TzFbReleaseDataQuery);
var
  Index: Integer;
begin
  if not Assigned(FDataHolders) then
    Exit;

  Index := IndexOfDataHolder(Query);

  if Index >= 0 then
    FDataHolders.Delete(Index);
end;

function TzFbSession.ReleaseData(const ObjectType, ObjectName, Reason: string; const Requester: TObject): Boolean;
var
  Holders: TArray<TzFbReleaseDataQuery>;
  Holder: TzFbReleaseDataQuery;
  Index: Integer;
begin
  Result := True;

  if not Assigned(FDataHolders) then
    Exit;

  // copia: una domanda tiene il ciclo dei messaggi, e intanto una finestra
  // può chiudersi e togliersi dall'elenco
  Holders := FDataHolders.ToArray;

  for Index := 0 to Length(Holders) - 1 do
  begin
    Holder := Holders[Index];

    if Assigned(Requester) and (TMethod(Holder).Data = Pointer(Requester)) then
      Continue;

    // chiusa nel frattempo
    if IndexOfDataHolder(Holder) < 0 then
      Continue;

    if not Holder(ObjectType, ObjectName, Reason) then
      Exit(False);
  end;
end;

procedure TzFbSession.NotifyMetadataChanged(const Change: TzFbMetadataChange);
var
  Listener: TzFbMetadataChangedEvent;
begin
  // copia dell'elenco: un ascoltatore può disiscriversi (o chiudere la
  // propria finestra) mentre viene avvisato
  for Listener in FListeners.ToArray do
    if IndexOfListener(Listener) >= 0 then
      Listener(Self, Change);
end;

{ TzFbSessionManager }

constructor TzFbSessionManager.Create(aOwner: TComponent; aRegistry: TzFbDatabaseRegistry);
begin
  inherited Create(aOwner);

  FRegistry := aRegistry;
  FSessions := TObjectList<TzFbSession>.Create(True);
  FDriverLinks := TzFbDriverLinks.Create(Self);
end;

destructor TzFbSessionManager.Destroy;
begin
  CloseAll(False);

  FreeAndNil(FSessions);

  inherited;
end;

function TzFbSessionManager.GetCount: Integer;
begin
  Result := FSessions.Count;
end;

function TzFbSessionManager.GetSession(Index: Integer): TzFbSession;
begin
  Result := FSessions[Index];
end;

function TzFbSessionManager.Find(Registration: TzFbDatabaseRegistration): TzFbSession;
var
  Session: TzFbSession;
begin
  Result := nil;

  for Session in FSessions do
    if Session.Registration.IsSameDatabase(Registration) then
      Exit(Session);
end;

function TzFbSessionManager.Open(Registration: TzFbDatabaseRegistration): TzFbSession;
begin
  Result := Find(Registration);

  if Assigned(Result) then
  begin
    if not Result.Connected then
      Result.Connect;

    ActiveSession := Result;
    Exit;
  end;

  Result := TzFbSession.Create(Self, Self, Registration);
  Result.OnStateChanged := SessionStateChanged;

  try
    Result.Connect;
  except
    FreeAndNil(Result);
    raise;
  end;

  FSessions.Add(Result);

  if Assigned(FOnSessionOpened) then
    FOnSessionOpened(Self, Result);

  ActiveSession := Result;
end;

function TzFbSessionManager.Close(Session: TzFbSession; const Ask: Boolean): Boolean;
var
  CanClose: Boolean;
begin
  Result := True;

  if not Assigned(Session) then
    Exit;

  if Ask and Assigned(FOnSessionCloseQuery) then
  begin
    CanClose := True;
    FOnSessionCloseQuery(Self, Session, CanClose);

    if not CanClose then
      Exit(False);
  end;

  if Assigned(FOnSessionClosing) then
    FOnSessionClosing(Self, Session);

  if FActiveSession = Session then
    FActiveSession := nil;

  Session.Disconnect;
  FSessions.Remove(Session);

  if Assigned(FOnActiveSessionChanged) then
    FOnActiveSessionChanged(Self, FActiveSession);
end;

function TzFbSessionManager.CloseAll(const Ask: Boolean): Boolean;
begin
  Result := True;

  while FSessions.Count > 0 do
    if not Close(FSessions.Last, Ask) then
      Exit(False);
end;

procedure TzFbSessionManager.SetActiveSession(const Value: TzFbSession);
begin
  if FActiveSession = Value then
    Exit;

  FActiveSession := Value;

  if Assigned(FOnActiveSessionChanged) then
    FOnActiveSessionChanged(Self, FActiveSession);
end;

procedure TzFbSessionManager.SessionStateChanged(Sender: TObject);
begin
  if Assigned(FOnSessionStateChanged) then
    FOnSessionStateChanged(Self, TzFbSession(Sender));
end;

end.
