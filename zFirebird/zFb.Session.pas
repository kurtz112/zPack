// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-13
// ---------------------------------------------------------------------------
unit zFb.Session;

// Una sessione e' un database collegato (TzFbConnection) piu' il modello dei
// metadati, letto una volta e condiviso da tutte le finestre che lavorano su
// quel database: albero degli oggetti, completamento dell'editor, editor di
// oggetto, confronto.
//
// Nasce da zFbExpert.Session, con tre differenze:
// * chi vuole sapere che i metadati sono cambiati si iscrive (Subscribe) e
//   viene avvisato insieme a tutti gli altri; prima l'evento aveva un solo
//   gestore e ogni finestra aperta scavalcava la precedente;
// * il testo di procedure, funzioni, viste e trigger non si legge piu'
//   all'apertura (circa 2.500 blob su GESTY) ma quando serve, con
//   EnsureSource per un oggetto ed EnsureAllSources per tutti;
// * la versione del package META si legge al collegamento (MetaPackage), e
//   la sessione lo puo' installare o aggiornare (InstallMetaPackage) quando
//   l'ospite ha avuto la conferma dell'utente.
//
// Eccezioni e ruoli (dal 2026-11-13) stanno nel modello solo con META 3.0.0
// (ExceptionsAndRolesAvailable): LoadMetadata li legge con
// FillFirebirdExceptionsAndRoles, ReloadObject li rilegge uno alla volta.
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
    // True: il modello e' stato ricaricato per intero, ObjectName e' vuoto
    WholeModel: Boolean;
    // tipo e nome dell'oggetto cambiato, quando WholeModel e' False
    // ('PROCEDURE', 'TABLE', 'VIEW'...)
    ObjectType: string;
    ObjectName: string;
    class function Reloaded: TzFbMetadataChange; static;
    class function ForObject(const aObjectType, aObjectName: string): TzFbMetadataChange; static;
  end;

  TzFbMetadataChangedEvent = procedure(Session: TzFbSession; const Change: TzFbMetadataChange) of object;

  EzFbMetaPackageMissing = class(Exception);

  // Set di caratteri, come lo da' META.CHARACTER_SETS.
  TzFbCharacterSet = class
  public
    Id: Integer;
    Name: string;
    DefaultCollation: string;
    BytesPerCharacter: Integer;
    IsSystem: Boolean;
  end;

  // Collazione, come la da' META.COLLATIONS. Attributes e' la maschera di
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
    // testi gia' letti: chiave "tipo|nome" per i singoli oggetti, insieme
    // dei tipi letti per intero
    FSourcesLoaded: TDictionary<string, Boolean>;
    FAllSourcesLoaded: TzFbSourceKinds;
    FCharacterSets: TObjectList<TzFbCharacterSet>;
    FCollations: TObjectList<TzFbCollation>;
    procedure LoadCharacterSetsAndCollations;
    function GetCharacterSetsAvailable: Boolean;
    function IndexOfListener(const Listener: TzFbMetadataChangedEvent): Integer;
    function FindSourceItem(Kind: TzFbSourceKind; const Name: string): TzMetadataSourceCodeItem;
    function SourceKey(Kind: TzFbSourceKind; const Name: string): string;
    procedure LoadAllSourcesOf(Kind: TzFbSourceKind);
    procedure LoadOneSource(Kind: TzFbSourceKind; Item: TzMetadataSourceCodeItem);
    function GetSourceOnDemand: Boolean;
    function GetExceptionsAndRolesAvailable: Boolean;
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

    // Garantisce che il testo dell'oggetto sia nel modello. Name e' il nome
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
    // l'oggetto non esiste piu': e' stato tolto dal modello.
    function ReloadObject(const ObjectType, ObjectName: string): Boolean;

    // Valore iniziale, incremento e descrizione del generatore, da
    // META.SEQUENCE_DETAILS: META.SEQUENCES da' solo il nome. Restituisce
    // False se il package installato non ha la routine (prima della 3.0.0)
    // o il generatore non c'e'. Ensure legge una volta per sessione nel
    // modello; Read legge sempre, anche in un modello diverso.
    function EnsureSequenceDetails(const Name: string): Boolean;
    function ReadSequenceDetails(Generator: TzmdGenerator): Boolean;

    // Ascoltatori dei cambiamenti del modello. Un metodo iscritto due volte
    // viene avvisato una volta sola.
    procedure Subscribe(const Listener: TzFbMetadataChangedEvent);
    procedure Unsubscribe(const Listener: TzFbMetadataChangedEvent);
    procedure NotifyMetadataChanged(const Change: TzFbMetadataChange);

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

    // True quando il package installato ha META.OBJECT_SOURCE (3.0.0): il
    // testo di un oggetto si legge da solo; con la 2.0 EnsureSource legge
    // quello di tutti gli oggetti dello stesso tipo.
    property SourceOnDemand: Boolean read GetSourceOnDemand;

    // True quando il package installato ha META.EXCEPTIONS e META.ROLES
    // (3.0.0): solo allora il modello contiene eccezioni e ruoli. Con la 2.0
    // le due collezioni restano vuote e i loro editor non si aprono.
    property ExceptionsAndRolesAvailable: Boolean read GetExceptionsAndRolesAvailable;

    // True quando il package installato e' almeno alla versione indicata
    // (False se manca).
    function PackageAtLeast(const Version: string): Boolean;

    // Set di caratteri e collazioni del database, letti da LoadMetadata con
    // META.CHARACTER_SETS e META.COLLATIONS (3.0.0). Con la 2.0 restano
    // vuoti e CharacterSetsAvailable e' False.
    function FindCharacterSet(const Name: string): TzFbCharacterSet;
    function FindCollation(const Name: string): TzFbCollation;
    property CharacterSets: TObjectList<TzFbCharacterSet> read FCharacterSets;
    property Collations: TObjectList<TzFbCollation> read FCollations;
    property CharacterSetsAvailable: Boolean read GetCharacterSetsAvailable;
  end;

  TzFbSessionEvent = procedure(Sender: TObject; Session: TzFbSession) of object;

  TzFbSessionManager = class(TComponent)
  private
    FRegistry: TzFbDatabaseRegistry;
    FSessions: TObjectList<TzFbSession>;
    FDriverLinks: TzFbDriverLinks;
    FActiveSession: TzFbSession;
    FOnSessionOpened: TzFbSessionEvent;
    FOnSessionClosing: TzFbSessionEvent;
    FOnActiveSessionChanged: TzFbSessionEvent;
    FOnSessionStateChanged: TzFbSessionEvent;
    function GetCount: Integer;
    function GetSession(Index: Integer): TzFbSession;
    procedure SetActiveSession(const Value: TzFbSession);
    procedure SessionStateChanged(Sender: TObject);
  public
    constructor Create(aOwner: TComponent; aRegistry: TzFbDatabaseRegistry); reintroduce;
    destructor Destroy; override;

    // Apre la sessione, o restituisce quella gia' aperta sullo stesso database.
    function Open(Registration: TzFbDatabaseRegistration): TzFbSession;
    procedure Close(Session: TzFbSession);
    procedure CloseAll;
    function Find(Registration: TzFbDatabaseRegistration): TzFbSession;

    property Registry: TzFbDatabaseRegistry read FRegistry;
    property DriverLinks: TzFbDriverLinks read FDriverLinks;
    property Count: Integer read GetCount;
    property Sessions[Index: Integer]: TzFbSession read GetSession; default;
    property ActiveSession: TzFbSession read FActiveSession write SetActiveSession;

    property OnSessionOpened: TzFbSessionEvent read FOnSessionOpened write FOnSessionOpened;
    property OnSessionClosing: TzFbSessionEvent read FOnSessionClosing write FOnSessionClosing;
    property OnActiveSessionChanged: TzFbSessionEvent read FOnActiveSessionChanged write FOnActiveSessionChanged;
    property OnSessionStateChanged: TzFbSessionEvent read FOnSessionStateChanged write FOnSessionStateChanged;
  end;

implementation

uses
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

  // META.SEQUENCE_DETAILS c'e' dalla stessa versione di OBJECT_SOURCE
  SequenceDetailsVersion = '3.0.0';

  // META.EXCEPTIONS e META.ROLES, dalla stessa versione
  ExceptionsAndRolesVersion = '3.0.0';

  // META.CHARACTER_SETS e META.COLLATIONS, dalla stessa versione
  CharacterSetsVersion = '3.0.0';

function SequenceKey(const Name: string): string;
begin
  Result := 'SEQUENCE|' + UpperCase(Name);
end;

{ TzFbMetadataChange }

class function TzFbMetadataChange.Reloaded: TzFbMetadataChange;
begin
  Result.WholeModel := True;
  Result.ObjectType := '';
  Result.ObjectName := '';
end;

class function TzFbMetadataChange.ForObject(const aObjectType, aObjectName: string): TzFbMetadataChange;
begin
  Result.WholeModel := False;
  Result.ObjectType := aObjectType;
  Result.ObjectName := aObjectName;
end;

{ TzFbSession }

constructor TzFbSession.Create(aOwner: TComponent; aManager: TzFbSessionManager; aRegistration: TzFbDatabaseRegistration);
begin
  FManager := aManager;
  FListeners := TList<TzFbMetadataChangedEvent>.Create;
  FSourcesLoaded := TDictionary<string, Boolean>.Create;
  FCharacterSets := TObjectList<TzFbCharacterSet>.Create(True);
  FCollations := TObjectList<TzFbCollation>.Create(True);

  inherited Create(aOwner, aManager.DriverLinks, aRegistration);

  FMetadata := TzMetadata.Create(Self);

  FScriptExecutor := TzFbEsecutoreScript.Create(Database);
end;

destructor TzFbSession.Destroy;
begin
  // prima della connessione: la sua transazione e' agganciata a Database
  FreeAndNil(FScriptExecutor);

  // inherited chiude il collegamento e richiama BeforeDisconnect, che usa
  // il modello: elenchi liberati solo dopo
  inherited;

  FreeAndNil(FSourcesLoaded);
  FreeAndNil(FListeners);
  FreeAndNil(FCollations);
  FreeAndNil(FCharacterSets);
end;

procedure TzFbSession.AfterConnect;
begin
  inherited;

  FMetaPackage := TzFbMetaPackage.Check(Database, ReadTransaction);
end;

procedure TzFbSession.BeforeDisconnect;
begin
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

  // la transazione di lettura e' read committed: vede il package appena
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
  if not Connected then
    Connect;

  if FMetaPackage.State = mpsMissing then
    raise EzFbMetaPackageMissing.Create(FMetaPackage.Description);

  FMetadata.Clear;
  FSourcesLoaded.Clear;

  // loadBase a False: picklist, lookup e dizionario dati del package BASE
  // servono a Gesty e WT, non agli strumenti, che non li leggono da nessuna
  // parte. Su GESTY del banco BASE.DATA_DICTIONARY da sola costa 3,8 s dei
  // 5,8 s dell'intera lettura dei metadati (misura del 2026-11-13)
  FillFirebirdMetadata(FMetadata, Database, ReadTransaction, LoadSource, CallBack, False);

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

  if LoadSource then
    FAllSourcesLoaded := AllSourceKinds
  else
    FAllSourcesLoaded := [];

  FMetadata.Loaded := True;

  NotifyMetadataChanged(TzFbMetadataChange.Reloaded);
end;

procedure TzFbSession.RefreshMetadata;
begin
  LoadMetadata(False, nil);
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
begin
  Result := False;

  if not Connected or not FMetadata.Loaded then
    Exit;

  // con META 2.0 la lettura fallirebbe: eccezioni e ruoli non ci sono
  if (SameText(ObjectType, 'EXCEPTION') or SameText(ObjectType, 'ROLE')) and not ExceptionsAndRolesAvailable then
    Exit;

  // la transazione di lettura e' read committed: vede subito quello che
  // l'esecutore ha appena confermato
  Result := ReloadFirebirdObject(FMetadata, Database, ReadTransaction, ObjectType, ObjectName);

  // il testo e' stato letto con l'oggetto: EnsureSource non deve rileggerlo
  for Kind := Low(TzFbSourceKind) to High(TzFbSourceKind) do
    if SameText(SourceObjectType[Kind], ObjectType) then
      FSourcesLoaded.AddOrSetValue(SourceKey(Kind, ObjectName), True);

  // il caricatore rilegge del generatore solo il nome: i dettagli si
  // riprendono prima di avvisare, perche' gli editor li confrontano
  if Result and SameText(ObjectType, 'SEQUENCE') then
  begin
    FSourcesLoaded.Remove(SequenceKey(ObjectName));
    EnsureSequenceDetails(ObjectName);
  end;

  NotifyMetadataChanged(TzFbMetadataChange.ForObject(UpperCase(ObjectType), ObjectName));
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

procedure TzFbSession.NotifyMetadataChanged(const Change: TzFbMetadataChange);
var
  Listener: TzFbMetadataChangedEvent;
begin
  // copia dell'elenco: un ascoltatore puo' disiscriversi (o chiudere la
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
  CloseAll;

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

procedure TzFbSessionManager.Close(Session: TzFbSession);
begin
  if not Assigned(Session) then
    Exit;

  if Assigned(FOnSessionClosing) then
    FOnSessionClosing(Self, Session);

  if FActiveSession = Session then
    FActiveSession := nil;

  Session.Disconnect;
  FSessions.Remove(Session);

  if Assigned(FOnActiveSessionChanged) then
    FOnActiveSessionChanged(Self, FActiveSession);
end;

procedure TzFbSessionManager.CloseAll;
begin
  while FSessions.Count > 0 do
    Close(FSessions.Last);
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
