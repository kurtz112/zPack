// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.Services;

// Servizi del server Firebird per la libreria: salvataggio, ripristino,
// verifica, riparazione, pulizia, statistiche, messa fuori linea e in linea,
// proprieta' del database e del server, creazione ed eliminazione del
// database (fase 6 dell'architettura riusabile).
//
// Viene da zFbExpert.Services (a sua volta estratto da GestyTools.Connection),
// con due cose in piu' prese da GestyTools:
//   - il criterio di protezione del ripristino lo passa il chiamante
//     (RestoreGuard): GestyTools rifiuta il database di produzione della sua
//     configurazione, zFbExpert chiede conferma sopra un database registrato.
//     La libreria non decide che cosa sia "produzione": non lo sa;
//   - i database nati da un ripristino di questo oggetto si ricordano
//     (WasRestoredHere), come FCopieRipristinate di GestyTools, che pretende
//     di anonimizzare solo una copia appena ripristinata.
//
// I servizi girano SUL SERVER: i percorsi dei file di salvataggio e dei
// database sono quelli visti dal server, non dalla postazione.
//
// I componenti di servizio vanno agganciati al collegamento di driver della
// connessione su cui operano (TzFbConnection.DriverLink): con un altro
// lavorerebbero con una libreria client diversa da quella con cui il
// database e' collegato.
//
// Le letture di MON$DATABASE sono dati di esecuzione, non metadati: stanno
// qui e non nel package META (analisi, sezione 2.2).

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  FireDAC.Stan.Intf,
  FireDAC.Phys.Intf,
  FireDAC.Phys,
  FireDAC.Phys.FB,
  FireDAC.Phys.FBDef,
  FireDAC.Phys.IBBase,
  FireDAC.Phys.IBWrapper,
  zFb.Registry,
  zFb.Connection,
  zFb.Session;

type
  // Un'operazione rifiutata dal criterio di protezione o dai controlli della
  // libreria, prima di toccare il server.
  EzFbServiceRefused = class(Exception);

  TzFbServiceMessageEvent = procedure(Sender: TObject; const Text: string) of object;

  // Criterio di protezione del ripristino, deciso da chi usa la libreria:
  // False rifiuta il ripristino su DatabaseName, con il motivo in Reason.
  TzFbRestoreGuard = reference to function(const DatabaseName: string; out Reason: string): Boolean;

  TzFbBackupSettings = record
    Options: TIBBackupOptions;
    // Firebird 5: lavoratori in parallelo, 0 = quelli del server
    ParallelWorkers: Integer;
    Verbose: Boolean;
    class function Default: TzFbBackupSettings; static;
  end;

  TzFbRestoreSettings = record
    Options: TIBRestoreOptions;
    // 0 = quella del salvataggio
    PageSize: LongWord;
    // 0 = quelli del salvataggio
    PageBuffers: LongWord;
    ParallelWorkers: Integer;
    Verbose: Boolean;
    class function Default: TzFbRestoreSettings; static;
  end;

  // Proprieta' del database da MON$DATABASE (Firebird 3 o successivo).
  TzFbDatabaseInfo = record
    Loaded: Boolean;
    FileName: string;
    Owner: string;
    SecurityDatabase: string;
    PageSize: Integer;
    Pages: Int64;
    OdsMajor: Integer;
    OdsMinor: Integer;
    SqlDialect: Integer;
    OldestTransaction: Int64;
    OldestActive: Int64;
    OldestSnapshot: Int64;
    NextTransaction: Int64;
    PageBuffers: Int64;
    SweepInterval: Int64;
    // 0 in linea, 1 multi, 2 single, 3 full (MON$SHUTDOWN_MODE)
    ShutdownMode: Integer;
    ReadOnly: Boolean;
    ForcedWrites: Boolean;
    ReserveSpace: Boolean;
    CreationDate: TDateTime;
    function SizeBytes: Int64;
    function OdsCaption: string;
    function ShutdownCaption: string;
    function Online: Boolean;
  end;

  // Proprieta' del server dal gestore dei servizi.
  TzFbServerInfo = record
    Loaded: Boolean;
    Version: string;
    ImplementationName: string;
    ServerPath: string;
    LockPath: string;
    MessagePath: string;
    SecurityDatabase: string;
    Attachments: Integer;
    Databases: Integer;
    DatabaseNames: TArray<string>;
    // richieste rifiutate dal server, una per riga; vuoto = tutto letto
    Errors: string;
  end;

  TzFbServices = class(TComponent)
  private
    FDriverLink: TFDPhysFBDriverLink;
    FRegistration: TzFbDatabaseRegistration;
    FRestoreGuard: TzFbRestoreGuard;
    FRestored: TStringList;
    FOnMessage: TzFbServiceMessageEvent;
    procedure Configure(Service: TFDIBService);
    procedure ServiceProgress(ASender: TFDPhysDriverService; const AMessage: string);
    function NewConfig: TFDIBConfig;
  protected
    procedure Log(const Text: string);
  public
    // La registrazione viene copiata: i servizi non dipendono dalla vita
    // dell'oggetto del registro (come TzFbConnection).
    constructor Create(aOwner: TComponent; aDriverLink: TFDPhysFBDriverLink; aRegistration: TzFbDatabaseRegistration); reintroduce;
    // Sul database della connessione, con il suo collegamento di driver.
    constructor CreateFor(aOwner: TComponent; aConnection: TzFbConnection);
    destructor Destroy; override;

    // gbak -b: BackupFileName e' il percorso visto dal server.
    procedure Backup(const BackupFileName: string); overload;
    procedure Backup(const BackupFileName: string; const Settings: TzFbBackupSettings); overload;

    // gbak -c / -rep: prima il criterio di protezione (RestoreGuard), poi il
    // controllo che il file di salvataggio non sia il database stesso. Il
    // database di destinazione non deve essere collegato da nessuno.
    procedure Restore(const BackupFileName, DatabaseName: string); overload;
    procedure Restore(const BackupFileName, DatabaseName: string; const Settings: TzFbRestoreSettings); overload;

    // True se DatabaseName e' nato da un Restore di questo oggetto.
    function WasRestoredHere(const DatabaseName: string): Boolean;

    // gfix -v -full / -mend / -sweep; gstat
    procedure Validate;
    procedure Repair;
    procedure Sweep;
    procedure Statistics(const TableName: string = '');

    // gfix -shut / -online
    procedure Shutdown(const Mode: TIBShutdownMode; const TimeoutSeconds: LongWord);
    procedure Online;

    // gfix -buffers / -housekeeping / -write / -mode
    procedure SetPageBuffers(const Value: LongWord);
    procedure SetSweepInterval(const Value: LongWord);
    procedure SetForcedWrites(const Value: Boolean);
    procedure SetReadOnly(const Value: Boolean);

    // Versione, percorsi e uso del server, dal gestore dei servizi.
    function ReadServerInfo: TzFbServerInfo;

    // Proprieta' del database collegato, da MON$DATABASE, in una transazione
    // propria e breve: dentro la stessa transazione le tabelle MON$
    // restituirebbero sempre la prima lettura.
    class function ReadDatabaseInfo(Connection: TzFbConnection): TzFbDatabaseInfo; static;

    // Percorso del file aperto dal server (MON$DATABASE_NAME): smaschera
    // alias, percorsi relativi e scritture diverse dello stesso file.
    class function ResolvedDatabaseName(Connection: TzFbConnection): string; static;

    // Crea il database della registrazione (OpenMode=Create) e chiude il
    // collegamento. Charset vuoto = quello della registrazione; e' anche il
    // set di caratteri predefinito del database.
    class procedure CreateDatabase(DriverLink: TFDPhysFBDriverLink; Registration: TzFbDatabaseRegistration; const PageSize: Integer = 16384; const Charset: string = ''); static;

    // Elimina il file del database della registrazione (DROP DATABASE). Il
    // database non deve essere collegato da nessuno. Non chiede conferma:
    // la chiede il chiamante.
    class procedure DropDatabase(DriverLink: TFDPhysFBDriverLink; Registration: TzFbDatabaseRegistration); static;

    // Percorso per i confronti: maiuscolo, separatori di Windows, senza
    // spazi in testa e in coda.
    class function NormalizedPath(const Path: string): string; static;

    property Registration: TzFbDatabaseRegistration read FRegistration;
    property DriverLink: TFDPhysFBDriverLink read FDriverLink;
    property RestoreGuard: TzFbRestoreGuard read FRestoreGuard write FRestoreGuard;
    property OnMessage: TzFbServiceMessageEvent read FOnMessage write FOnMessage;
  end;

// Dimensioni di pagina ammesse da Firebird 5 (e da TIBPageSize di FireDAC,
// che la passa come numero in isc_dpb_page_size), per gli elenchi di scelta.
const
  FirebirdPageSizes: array [0 .. 3] of Integer = (4096, 8192, 16384, 32768);

implementation

uses
  Data.DB,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  FireDAC.DatS,
  FireDAC.DApt.Intf,
  FireDAC.DApt,
  FireDAC.Comp.DataSet,
  FireDAC.Comp.Client,
  FireDAC.Stan.Util;

const
  SqlDatabaseInfo = 'SELECT' + sLineBreak + //
    '    MON$DATABASE.MON$DATABASE_NAME,' + sLineBreak + //
    '    MON$DATABASE.MON$OWNER,' + sLineBreak + //
    '    MON$DATABASE.MON$SEC_DATABASE,' + sLineBreak + //
    '    MON$DATABASE.MON$PAGE_SIZE,' + sLineBreak + //
    '    MON$DATABASE.MON$PAGES,' + sLineBreak + //
    '    MON$DATABASE.MON$ODS_MAJOR,' + sLineBreak + //
    '    MON$DATABASE.MON$ODS_MINOR,' + sLineBreak + //
    '    MON$DATABASE.MON$SQL_DIALECT,' + sLineBreak + //
    '    MON$DATABASE.MON$OLDEST_TRANSACTION,' + sLineBreak + //
    '    MON$DATABASE.MON$OLDEST_ACTIVE,' + sLineBreak + //
    '    MON$DATABASE.MON$OLDEST_SNAPSHOT,' + sLineBreak + //
    '    MON$DATABASE.MON$NEXT_TRANSACTION,' + sLineBreak + //
    '    MON$DATABASE.MON$PAGE_BUFFERS,' + sLineBreak + //
    '    MON$DATABASE.MON$SWEEP_INTERVAL,' + sLineBreak + //
    '    MON$DATABASE.MON$SHUTDOWN_MODE,' + sLineBreak + //
    '    MON$DATABASE.MON$READ_ONLY,' + sLineBreak + //
    '    MON$DATABASE.MON$FORCED_WRITES,' + sLineBreak + //
    '    MON$DATABASE.MON$RESERVE_SPACE,' + sLineBreak + //
    '    MON$DATABASE.MON$CREATION_DATE' + sLineBreak + //
    'FROM' + sLineBreak + //
    '    MON$DATABASE';

// TzFbBackupSettings

class function TzFbBackupSettings.Default: TzFbBackupSettings;
begin
  Result.Options := [];
  Result.ParallelWorkers := 0;
  Result.Verbose := True;
end;

// TzFbRestoreSettings

class function TzFbRestoreSettings.Default: TzFbRestoreSettings;
begin
  Result.Options := [];
  Result.PageSize := 0;
  Result.PageBuffers := 0;
  Result.ParallelWorkers := 0;
  Result.Verbose := True;
end;

// TzFbDatabaseInfo

function TzFbDatabaseInfo.SizeBytes: Int64;
begin
  Result := Pages * PageSize;
end;

function TzFbDatabaseInfo.OdsCaption: string;
begin
  Result := Format('%d.%d', [OdsMajor, OdsMinor]);
end;

function TzFbDatabaseInfo.Online: Boolean;
begin
  Result := ShutdownMode = 0;
end;

function TzFbDatabaseInfo.ShutdownCaption: string;
begin
  case ShutdownMode of
    0:
      Result := 'In linea';
    1:
      Result := 'Fuori linea (multi: SYSDBA e proprietario)';
    2:
      Result := 'Fuori linea (single: un solo collegamento)';
    3:
      Result := 'Fuori linea (full: nessun collegamento)';
  else
    Result := Format('Stato %d', [ShutdownMode]);
  end;
end;

// TzFbServices

constructor TzFbServices.Create(aOwner: TComponent; aDriverLink: TFDPhysFBDriverLink; aRegistration: TzFbDatabaseRegistration);
begin
  inherited Create(aOwner);

  Assert(Assigned(aDriverLink));
  Assert(Assigned(aRegistration));

  FDriverLink := aDriverLink;

  FRegistration := TzFbDatabaseRegistration.Create;
  FRegistration.Assign(aRegistration);

  FRestored := TStringList.Create;
  FRestored.Sorted := True;
  FRestored.Duplicates := dupIgnore;
end;

constructor TzFbServices.CreateFor(aOwner: TComponent; aConnection: TzFbConnection);
begin
  Create(aOwner, aConnection.DriverLink, aConnection.Registration);
end;

destructor TzFbServices.Destroy;
begin
  FreeAndNil(FRestored);
  FreeAndNil(FRegistration);

  inherited;
end;

procedure TzFbServices.Log(const Text: string);
begin
  if Assigned(FOnMessage) then
    FOnMessage(Self, Text);
end;

procedure TzFbServices.ServiceProgress(ASender: TFDPhysDriverService; const AMessage: string);
begin
  Log(AMessage);
end;

procedure TzFbServices.Configure(Service: TFDIBService);
begin
  // il collegamento di driver della connessione: decide quale libreria
  // client usa il servizio
  Service.DriverLink := FDriverLink;

  Service.UserName := FRegistration.UserName;
  Service.Password := FRegistration.Password;
  Service.OnProgress := ServiceProgress;

  if FRegistration.Embedded then
    Service.Protocol := ipLocal
  else
  begin
    Service.Protocol := ipTCPIP;
    Service.Host := FRegistration.ServerName;
    Service.Port := FRegistration.Port;
  end;
end;

class function TzFbServices.NormalizedPath(const Path: string): string;
begin
  Result := UpperCase(Trim(Path)).Replace('/', '\');
end;

// ---------------------------------------------------------------------------
// Salvataggio e ripristino
// ---------------------------------------------------------------------------

procedure TzFbServices.Backup(const BackupFileName: string);
begin
  Backup(BackupFileName, TzFbBackupSettings.Default);
end;

procedure TzFbServices.Backup(const BackupFileName: string; const Settings: TzFbBackupSettings);
var
  Service: TFDIBBackup;
begin
  if Trim(BackupFileName) = '' then
    raise EzFbServiceRefused.Create('Salvataggio: percorso del file non indicato.');

  if SameText(NormalizedPath(BackupFileName), NormalizedPath(FRegistration.DatabaseName)) then
    raise EzFbServiceRefused.Create('Salvataggio rifiutato: il file di salvataggio coincide con il database (' + BackupFileName + ').');

  Service := TFDIBBackup.Create(nil);
  try
    Configure(Service);

    Service.Database := FRegistration.DatabaseName;
    Service.BackupFiles.Clear;
    Service.BackupFiles.Add(BackupFileName);
    Service.Verbose := Settings.Verbose;
    Service.Options := Settings.Options;
    Service.ParallelWorkers := Settings.ParallelWorkers;

    Log('Salvataggio di ' + Service.Database + ' su ' + BackupFileName);

    Service.Backup;

    Log('Salvataggio completato.');
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.Restore(const BackupFileName, DatabaseName: string);
begin
  Restore(BackupFileName, DatabaseName, TzFbRestoreSettings.Default);
end;

procedure TzFbServices.Restore(const BackupFileName, DatabaseName: string; const Settings: TzFbRestoreSettings);
var
  Service: TFDIBRestore;
  Reason: string;
begin
  if Trim(BackupFileName) = '' then
    raise EzFbServiceRefused.Create('Ripristino: file di salvataggio non indicato.');

  if Trim(DatabaseName) = '' then
    raise EzFbServiceRefused.Create('Ripristino: database di destinazione non indicato.');

  if SameText(NormalizedPath(BackupFileName), NormalizedPath(DatabaseName)) then
    raise EzFbServiceRefused.Create('Ripristino rifiutato: il file di salvataggio e il database di destinazione coincidono (' + DatabaseName + ').');

  // il criterio di chi usa la libreria, prima di toccare il server: un
  // ripristino sul database sbagliato lo distrugge prima ancora di finire
  if Assigned(FRestoreGuard) then
  begin
    Reason := '';

    if not FRestoreGuard(DatabaseName, Reason) then
    begin
      if Reason = '' then
        Reason := 'rifiutato dal criterio di protezione';

      raise EzFbServiceRefused.Create('Ripristino su ' + DatabaseName + ' rifiutato: ' + Reason + '.');
    end;
  end;

  Service := TFDIBRestore.Create(nil);
  try
    Configure(Service);

    Service.Database := DatabaseName;
    Service.BackupFiles.Clear;
    Service.BackupFiles.Add(BackupFileName);
    Service.Verbose := Settings.Verbose;
    Service.Options := Settings.Options;
    Service.PageSize := Settings.PageSize;
    Service.PageBuffers := Settings.PageBuffers;
    Service.ParallelWorkers := Settings.ParallelWorkers;

    Log('Ripristino di ' + BackupFileName + ' su ' + DatabaseName);

    Service.Restore;

    Log('Ripristino completato.');
  finally
    FreeAndNil(Service);
  end;

  // da qui il percorso e' un database nato da un ripristino di questo
  // oggetto; l'elenco muore con lui
  FRestored.Add(NormalizedPath(DatabaseName));
end;

function TzFbServices.WasRestoredHere(const DatabaseName: string): Boolean;
begin
  Result := FRestored.IndexOf(NormalizedPath(DatabaseName)) >= 0;
end;

// ---------------------------------------------------------------------------
// Verifica, riparazione, pulizia, statistiche
// ---------------------------------------------------------------------------

procedure TzFbServices.Validate;
var
  Service: TFDIBValidate;
begin
  Service := TFDIBValidate.Create(nil);
  try
    Configure(Service);

    Service.Database := FRegistration.DatabaseName;
    Service.Options := [roValidateFull];

    Log('Verifica di ' + Service.Database);

    Service.CheckOnly;

    Log('Verifica completata.');
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.Repair;
var
  Service: TFDIBValidate;
begin
  Service := TFDIBValidate.Create(nil);
  try
    Configure(Service);

    Service.Database := FRegistration.DatabaseName;
    Service.Options := [roValidateFull, roMendRecords];

    Log('Riparazione di ' + Service.Database);

    Service.Repair;

    Log('Riparazione completata. Un salvataggio e ripristino completo resta il modo corretto di chiudere una riparazione.');
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.Sweep;
var
  Service: TFDIBValidate;
begin
  Service := TFDIBValidate.Create(nil);
  try
    Configure(Service);

    Service.Database := FRegistration.DatabaseName;

    Log('Pulizia di ' + Service.Database);

    Service.Sweep;

    Log('Pulizia completata.');
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.Statistics(const TableName: string);
var
  Service: TFDIBValidate;
begin
  Service := TFDIBValidate.Create(nil);
  try
    Configure(Service);

    Service.Database := FRegistration.DatabaseName;

    if TableName = '' then
      Log('Statistiche di ' + Service.Database)
    else
      Log('Statistiche di ' + TableName + ' in ' + Service.Database);

    // le statistiche non hanno un componente proprio: arrivano da Analyze,
    // l'equivalente di gstat, come messaggi di avanzamento
    Service.Analyze(TableName);

    Log('Statistiche completate.');
  finally
    FreeAndNil(Service);
  end;
end;

// ---------------------------------------------------------------------------
// Messa fuori linea e proprieta' del database
// ---------------------------------------------------------------------------

function TzFbServices.NewConfig: TFDIBConfig;
begin
  Result := TFDIBConfig.Create(nil);
  try
    Configure(Result);
    Result.Database := FRegistration.DatabaseName;
  except
    FreeAndNil(Result);
    raise;
  end;
end;

procedure TzFbServices.Shutdown(const Mode: TIBShutdownMode; const TimeoutSeconds: LongWord);
var
  Service: TFDIBConfig;
begin
  Service := NewConfig;
  try
    Log('Messa fuori linea di ' + Service.Database);

    Service.ShutdownDB(Mode, TimeoutSeconds);

    Log('Database fuori linea: solo SYSDBA e il proprietario possono collegarsi.');
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.Online;
var
  Service: TFDIBConfig;
begin
  Service := NewConfig;
  try
    Log('Rimessa in linea di ' + Service.Database);

    Service.OnlineDB;

    Log('Database in linea.');
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.SetPageBuffers(const Value: LongWord);
var
  Service: TFDIBConfig;
begin
  Service := NewConfig;
  try
    Service.SetPageBuffers(Value);

    Log(Format('Buffer di pagina impostati a %d.', [Value]));
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.SetSweepInterval(const Value: LongWord);
var
  Service: TFDIBConfig;
begin
  Service := NewConfig;
  try
    Service.SetSweepInterval(Value);

    Log(Format('Intervallo di pulizia automatica impostato a %d transazioni (0 = spenta).', [Value]));
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.SetForcedWrites(const Value: Boolean);
var
  Service: TFDIBConfig;
begin
  Service := NewConfig;
  try
    if Value then
    begin
      Service.SetWriteMode(wmSync);
      Log('Scrittura sincrona (forced writes) accesa.');
    end
    else
    begin
      Service.SetWriteMode(wmAsync);
      Log('Scrittura sincrona (forced writes) spenta: piu'' veloce, ma un''interruzione di corrente puo'' danneggiare il database.');
    end;
  finally
    FreeAndNil(Service);
  end;
end;

procedure TzFbServices.SetReadOnly(const Value: Boolean);
var
  Service: TFDIBConfig;
begin
  Service := NewConfig;
  try
    if Value then
    begin
      Service.SetAccessMode(amReadOnly);
      Log('Database in sola lettura.');
    end
    else
    begin
      Service.SetAccessMode(amReadWrite);
      Log('Database in lettura e scrittura.');
    end;
  finally
    FreeAndNil(Service);
  end;
end;

// ---------------------------------------------------------------------------
// Proprieta' del server e del database
// ---------------------------------------------------------------------------

function TzFbServices.ReadServerInfo: TzFbServerInfo;
var
  Version: TIBInfo.TVersion;
  Config: TIBInfo.TConfig;
  Usage: TIBInfo.TUsage;
  Risultato: TzFbServerInfo;

  // Un componente nuovo per ogni richiesta: provato sul banco il
  // 2026-11-14, sullo stesso TFDIBInfo la versione si legge e le richieste
  // successive tornano "user name and password are not defined".
  // Le richieste restano separate: un server puo' rifiutarne una
  // (permessi, versione) e rispondere alle altre.
  procedure Chiedi(const Cosa: string; Richiesta: TProc<TFDIBInfo>);
  var
    Service: TFDIBInfo;
  begin
    Service := TFDIBInfo.Create(nil);
    try
      Configure(Service);
      // le informazioni del server non scrivono messaggi di avanzamento
      Service.OnProgress := nil;

      try
        Richiesta(Service);
        Risultato.Loaded := True;
      except
        on E: Exception do
          Risultato.Errors := Risultato.Errors + Cosa + ': ' + E.Message + sLineBreak;
      end;
    finally
      FreeAndNil(Service);
    end;
  end;

begin
  Risultato := Default(TzFbServerInfo);

  Chiedi('versione',
    procedure(Service: TFDIBInfo)
    begin
      Service.GetVersion(Version);
    end);
  Risultato.Version := Version.FServerStr;
  Risultato.ImplementationName := Version.FImplementation;

  Chiedi('configurazione',
    procedure(Service: TFDIBInfo)
    begin
      Service.GetConfig(Config);
    end);
  Risultato.ServerPath := Config.FServerPath;
  Risultato.LockPath := Config.FLockPath;
  Risultato.MessagePath := Config.FMessagePath;
  Risultato.SecurityDatabase := Config.FSecurityDBFile;

  Chiedi('uso',
    procedure(Service: TFDIBInfo)
    begin
      Service.GetUsage(Usage);
    end);
  Risultato.Attachments := Usage.FAttachments;
  Risultato.Databases := Usage.FDatabases;
  Risultato.DatabaseNames := Usage.FDBNames;

  Risultato.Errors := Risultato.Errors.Trim;
  Result := Risultato;
end;

class function TzFbServices.ReadDatabaseInfo(Connection: TzFbConnection): TzFbDatabaseInfo;
var
  Transaction: TFDTransaction;
  Query: TFDQuery;

  function Testo(const Campo: string): string;
  begin
    Result := Trim(Query.FieldByName(Campo).AsString);
  end;

  function Intero(const Campo: string): Int64;
  begin
    if Query.FieldByName(Campo).IsNull then
      Result := 0
    else
      Result := Query.FieldByName(Campo).AsLargeInt;
  end;

begin
  Result := Default(TzFbDatabaseInfo);

  if not Assigned(Connection) or not Connection.Connected then
    Exit;

  Transaction := TFDTransaction.Create(nil);
  Query := TFDQuery.Create(nil);
  try
    Transaction.Connection := Connection.Database;
    Transaction.Options.Isolation := xiReadCommitted;
    Transaction.Options.ReadOnly := True;
    Transaction.Options.AutoCommit := False;

    Query.Connection := Connection.Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := SqlDatabaseInfo;

    Transaction.StartTransaction;
    try
      Query.Open;

      if not Query.IsEmpty then
      begin
        Result.FileName := Testo('MON$DATABASE_NAME');
        Result.Owner := Testo('MON$OWNER');
        Result.SecurityDatabase := Testo('MON$SEC_DATABASE');
        Result.PageSize := Intero('MON$PAGE_SIZE');
        Result.Pages := Intero('MON$PAGES');
        Result.OdsMajor := Intero('MON$ODS_MAJOR');
        Result.OdsMinor := Intero('MON$ODS_MINOR');
        Result.SqlDialect := Intero('MON$SQL_DIALECT');
        Result.OldestTransaction := Intero('MON$OLDEST_TRANSACTION');
        Result.OldestActive := Intero('MON$OLDEST_ACTIVE');
        Result.OldestSnapshot := Intero('MON$OLDEST_SNAPSHOT');
        Result.NextTransaction := Intero('MON$NEXT_TRANSACTION');
        Result.PageBuffers := Intero('MON$PAGE_BUFFERS');
        Result.SweepInterval := Intero('MON$SWEEP_INTERVAL');
        Result.ShutdownMode := Intero('MON$SHUTDOWN_MODE');
        Result.ReadOnly := Intero('MON$READ_ONLY') = 1;
        Result.ForcedWrites := Intero('MON$FORCED_WRITES') = 1;
        Result.ReserveSpace := Intero('MON$RESERVE_SPACE') = 1;

        if not Query.FieldByName('MON$CREATION_DATE').IsNull then
          Result.CreationDate := Query.FieldByName('MON$CREATION_DATE').AsDateTime;

        Result.Loaded := True;
      end;

      Query.Close;
    finally
      if Transaction.Active then
        Transaction.Commit;
    end;
  finally
    FreeAndNil(Query);
    FreeAndNil(Transaction);
  end;
end;

class function TzFbServices.ResolvedDatabaseName(Connection: TzFbConnection): string;
begin
  Result := NormalizedPath(ReadDatabaseInfo(Connection).FileName);
end;

// ---------------------------------------------------------------------------
// Creazione ed eliminazione del database
// ---------------------------------------------------------------------------

procedure ApplicaParametri(Connessione: TFDConnection; DriverLink: TFDPhysFBDriverLink; Registration: TzFbDatabaseRegistration; const Charset: string);
begin
  Connessione.LoginPrompt := False;
  Connessione.Params.Clear;

  // come TzFbConnection.ApplyConnectionParams: ActualDriverID e non
  // DriverID, perche' il collegamento di fabbrica ha DriverID vuoto
  Connessione.Params.Add('DriverID=' + DriverLink.ActualDriverID);
  Connessione.Params.Add('Database=' + Registration.DatabaseName);
  Connessione.Params.Add('User_Name=' + Registration.UserName);
  Connessione.Params.Add('Password=' + Registration.Password);
  Connessione.Params.Add('CharacterSet=' + Charset);

  if Registration.Role <> '' then
    Connessione.Params.Add('RoleName=' + Registration.Role);

  if Registration.Embedded then
    Connessione.Params.Add('Protocol=Local')
  else
  begin
    Connessione.Params.Add('Protocol=TCPIP');
    Connessione.Params.Add('Server=' + Registration.ServerName);
    Connessione.Params.Add('Port=' + Registration.Port.ToString);
  end;
end;

class procedure TzFbServices.CreateDatabase(DriverLink: TFDPhysFBDriverLink; Registration: TzFbDatabaseRegistration; const PageSize: Integer; const Charset: string);
var
  Connessione: TFDConnection;
  SetDiCaratteri: string;
  Ammessa: Boolean;
  Dimensione: Integer;
begin
  if Trim(Registration.DatabaseName) = '' then
    raise EzFbServiceRefused.Create('Creazione del database: percorso non indicato.');

  Ammessa := False;

  for Dimensione in FirebirdPageSizes do
    if Dimensione = PageSize then
      Ammessa := True;

  if not Ammessa then
    raise EzFbServiceRefused.Create(Format('Creazione del database: dimensione di pagina %d non ammessa.', [PageSize]));

  SetDiCaratteri := Trim(Charset);

  if SetDiCaratteri = '' then
    SetDiCaratteri := Trim(Registration.Charset);

  if SetDiCaratteri = '' then
    SetDiCaratteri := 'UTF8';

  Connessione := TFDConnection.Create(nil);
  try
    ApplicaParametri(Connessione, DriverLink, Registration, SetDiCaratteri);

    // OpenMode=Create e non OpenOrCreate: un file che esiste gia' non si
    // apre al posto di quello nuovo, si segnala. Con Firebird 2.5 o
    // successivo FireDAC chiama isc_create_database e passa CharacterSet
    // anche come isc_dpb_set_db_charset, cioe' set predefinito del database;
    // PageSize va scritto esplicito, altrimenti vale quello del server
    Connessione.Params.Add('OpenMode=Create');
    Connessione.Params.Add('PageSize=' + PageSize.ToString);
    Connessione.Params.Add('SQLDialect=3');

    Connessione.Connected := True;
    Connessione.Connected := False;
  finally
    FreeAndNil(Connessione);
  end;
end;

class procedure TzFbServices.DropDatabase(DriverLink: TFDPhysFBDriverLink; Registration: TzFbDatabaseRegistration);
var
  Connessione: TFDConnection;
begin
  if Trim(Registration.DatabaseName) = '' then
    raise EzFbServiceRefused.Create('Eliminazione del database: percorso non indicato.');

  Connessione := TFDConnection.Create(nil);
  try
    ApplicaParametri(Connessione, DriverLink, Registration, Registration.Charset);

    Connessione.Connected := True;

    // DROP DATABASE elimina il file del collegamento aperto: il server lo
    // rifiuta se ci sono altri collegamenti
    Connessione.ExecSQL('DROP DATABASE');

    // dopo DROP DATABASE il collegamento non esiste piu': chiudere la
    // connessione puo' segnalare un errore che non conta
    try
      Connessione.Connected := False;
    except
      on Exception do
        ;
    end;
  finally
    FreeAndNil(Connessione);
  end;
end;

end.
