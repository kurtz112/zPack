// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit zFb.BackupFrame;

// Amministrazione di un database della libreria: salvataggio, ripristino,
// verifica, riparazione, pulizia, statistiche, messa fuori linea, proprietà
// del database e del server. Lo stesso in zFbExpert e poi in GestyTools
// (fasi 6 e 8 dell'architettura riusabile).
//
//   +-----------------------------+--------------------------------------+
//   | Salvataggio                 | registro dei messaggi del server     |
//   | Ripristino                  |                                      |
//   | Database (MON$DATABASE)     |                                      |
//   | Server (gestore dei servizi)|                                      |
//   +-----------------------------+--------------------------------------+
//
// Il lavoro lo fa TzFbServices di zFb.Services; qui ci sono i parametri, le
// conferme e il registro. Il criterio di protezione del ripristino lo decide
// l'ospite (RestoreGuard): zFbExpert chiede conferma sopra un database del
// suo registro, GestyTools rifiuterà il database di produzione.
//
// Le operazioni che vogliono il database libero (ripristino sullo stesso
// file, verifica, riparazione, fuori e in linea, proprietà) scollegano la
// sessione e la ricollegano alla fine; prima e dopo avvisano l'ospite
// (OnBeforeDisconnect, OnAfterReconnect), che chiude e riapre quello che
// tiene aperto sullo stesso collegamento.
//
// Modifica (2026-11-17, rilascio 043): prima di scollegare si chiede alle
// finestre della sessione di chiudere i dati aperti (TzFbSession.ReleaseData),
// come prima di un DDL: senza modifiche in sospeso chiudono in silenzio, con
// modifiche chiedono Sì/No/Annulla, e Annulla ferma l'operazione prima che la
// sessione si scolleghi. Prima FSession.Disconnect annullava in silenzio le
// modifiche non confermate delle altre finestre. Non passa da
// TzFbSessionManager.Close: chiuderebbe le finestre della sessione, compresa
// quella che ospita il frame, mentre qui la sessione si ricollega alla fine.
//
// I controlli nascono da codice e non da un .dfm, come TzFbCompareFrame.

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.ExtCtrls,
  cxControls,
  cxContainer,
  cxEdit,
  cxMemo,
  cxVGrid,
  cxSplitter,
  zFb.Session,
  zFb.Services;

type
  TzFbBackupFrame = class(TCustomPanel)
  private
    FSession: TzFbSession;
    FServices: TzFbServices;
    FRestoreGuard: TzFbRestoreGuard;
    FDatabaseInfo: TzFbDatabaseInfo;
    FServerInfo: TzFbServerInfo;
    FBusy: Boolean;
    FLastPaint: Cardinal;

    FGrid: TcxVerticalGrid;
    FGridSplitter: TcxSplitter;
    FLog: TcxMemo;

    // Salvataggio
    FRowBackupFile: TcxEditorRow;
    FRowBackupMetadataOnly: TcxEditorRow;
    FRowBackupNoGarbage: TcxEditorRow;
    FRowBackupWorkers: TcxEditorRow;
    // Ripristino
    FRowRestoreFile: TcxEditorRow;
    FRowRestoreDatabase: TcxEditorRow;
    FRowRestoreReplace: TcxEditorRow;
    FRowRestorePageSize: TcxEditorRow;
    FRowRestoreBuffers: TcxEditorRow;
    FRowRestoreWorkers: TcxEditorRow;
    // Database
    FRowDbFile: TcxEditorRow;
    FRowDbOwner: TcxEditorRow;
    FRowDbState: TcxEditorRow;
    FRowDbPageSize: TcxEditorRow;
    FRowDbPages: TcxEditorRow;
    FRowDbSize: TcxEditorRow;
    FRowDbOds: TcxEditorRow;
    FRowDbDialect: TcxEditorRow;
    FRowDbCreated: TcxEditorRow;
    FRowDbTransactions: TcxEditorRow;
    FRowDbBuffers: TcxEditorRow;
    FRowDbSweep: TcxEditorRow;
    FRowDbForcedWrites: TcxEditorRow;
    FRowDbReadOnly: TcxEditorRow;
    // Server
    FRowSrvVersion: TcxEditorRow;
    FRowSrvImplementation: TcxEditorRow;
    FRowSrvPath: TcxEditorRow;
    FRowSrvSecurity: TcxEditorRow;
    FRowSrvAttachments: TcxEditorRow;
    FRowSrvDatabases: TcxEditorRow;

    FOnBeforeDisconnect: TNotifyEvent;
    FOnAfterReconnect: TNotifyEvent;
    FOnInfoChanged: TNotifyEvent;

    procedure SetSession(const Value: TzFbSession);
    procedure SetRestoreGuard(const Value: TzFbRestoreGuard);
    procedure CreateControls;
    procedure CreateRows;
    procedure ProposeFileNames;
    procedure ShowDatabaseInfo;
    procedure ShowServerInfo;
    procedure PostGrid;

    procedure ServicesMessage(Sender: TObject; const Text: string);

    // Esegue Operation con la clessidra e il registro; un rifiuto della
    // libreria (EzFbServiceRefused) si scrive e basta, gli altri errori si
    // scrivono e risalgono all'ospite.
    function Run(const Title: string; const Disconnected: Boolean; Operation: TProc): Boolean;
    function SameAsSession(const DatabaseName: string): Boolean;

    function GetGridWidth: Integer;
    procedure SetGridWidth(const Value: Integer);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Righe del registro: con l'ora davanti, anche all'ospite se ToHost.
    procedure Log(const Text: string; const ToHost: Boolean = False);
    procedure ClearLog;

    // Rilegge le proprietà del database (MON$DATABASE) e del server.
    procedure RefreshInfo;

    // Le operazioni: False se non è stato fatto niente (annullata, rifiutata,
    // manca la sessione). Gli errori del server risalgono come eccezioni.
    function Backup: Boolean;
    function Restore: Boolean;
    function Validate: Boolean;
    function Repair: Boolean;
    function Sweep: Boolean;
    function Statistics(const TableName: string = ''): Boolean;
    function Shutdown: Boolean;
    function Online: Boolean;
    // Scrive buffer, pulizia automatica, scrittura sincrona e sola lettura
    // cambiati nel gruppo Database.
    function ApplyProperties: Boolean;
    function PropertiesChanged: Boolean;

    function CanRun: Boolean;
    function IsOnline: Boolean;

    property Session: TzFbSession read FSession write SetSession;
    property Services: TzFbServices read FServices;
    property RestoreGuard: TzFbRestoreGuard read FRestoreGuard write SetRestoreGuard;
    property DatabaseInfo: TzFbDatabaseInfo read FDatabaseInfo;
    property ServerInfo: TzFbServerInfo read FServerInfo;
    property Busy: Boolean read FBusy;
    property Grid: TcxVerticalGrid read FGrid;
    property LogMemo: TcxMemo read FLog;
    property GridWidth: Integer read GetGridWidth write SetGridWidth;

    property OnBeforeDisconnect: TNotifyEvent read FOnBeforeDisconnect write FOnBeforeDisconnect;
    property OnAfterReconnect: TNotifyEvent read FOnAfterReconnect write FOnAfterReconnect;
    property OnInfoChanged: TNotifyEvent read FOnInfoChanged write FOnInfoChanged;
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.UITypes,
  System.Variants,
  Vcl.Forms,
  Vcl.Graphics,
  Vcl.StdCtrls,
  FireDAC.Phys.IBWrapper,
  cxTextEdit,
  cxSpinEdit,
  cxDropDownEdit,
  cxCheckBox,
  zMsg,
  zFb.Host,
  zFb.VerticalGridFit;

const
  PaginaDelSalvataggio = 'quella del salvataggio';

// ---------------------------------------------------------------------------
// Costruzione
// ---------------------------------------------------------------------------

constructor TzFbBackupFrame.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 1000;
  Height := 600;

  CreateControls;
  CreateRows;

  // intestazioni sulla didascalia più lunga, appena la griglia ha la sua
  // finestra (rilascio 036)
  TzFbVerticalGridLayout.Create(FGrid).QueueFitHeaders;
end;

destructor TzFbBackupFrame.Destroy;
begin
  Session := nil;

  inherited;
end;

procedure TzFbBackupFrame.CreateControls;
begin
  // l'ordine di creazione decide l'allineamento: a sinistra i parametri, il
  // registro prende il resto
  FGrid := TcxVerticalGrid.Create(Self);
  FGrid.Name := 'Parametri';
  FGrid.Parent := Self;
  FGrid.Align := alLeft;
  FGrid.Width := 440;
  FGrid.OptionsView.RowHeaderWidth := 200;
  FGrid.OptionsBehavior.GoToNextCellOnEnter := True;

  FGridSplitter := TcxSplitter.Create(Self);
  FGridSplitter.Name := 'SplitterParametri';
  FGridSplitter.Parent := Self;
  FGridSplitter.Left := FGrid.Left + FGrid.Width + 1;
  FGridSplitter.Control := FGrid;

  FLog := TcxMemo.Create(Self);
  // senza csSetCaption il nome non diventa il testo del memo; svuotarlo
  // dopo non si può: nel costruttore il frame non ha ancora una finestra e
  // l'editor interno del memo non esiste
  FLog.ControlStyle := FLog.ControlStyle - [csSetCaption];
  FLog.Name := 'Registro';
  FLog.Parent := Self;
  FLog.Align := alClient;
  FLog.Properties.ReadOnly := True;
  FLog.Properties.ScrollBars := ssBoth;
  FLog.Properties.WordWrap := False;
  FLog.Style.Font.Name := 'Consolas';
  FLog.Style.Font.Height := -12;
end;

procedure TzFbBackupFrame.CreateRows;

  function Categoria(const Titolo: string): TcxCategoryRow;
  begin
    Result := TcxCategoryRow(FGrid.Add(TcxCategoryRow));
    Result.Properties.Caption := Titolo;
  end;

  function Riga(Gruppo: TcxCategoryRow; const Titolo, Suggerimento: string): TcxEditorRow;
  begin
    Result := TcxEditorRow(FGrid.AddChild(Gruppo, TcxEditorRow));
    Result.Properties.Caption := Titolo;
    Result.Properties.Hint := Suggerimento;
    Result.Properties.EditPropertiesClass := TcxTextEditProperties;
  end;

  function RigaLettura(Gruppo: TcxCategoryRow; const Titolo, Suggerimento: string): TcxEditorRow;
  begin
    Result := Riga(Gruppo, Titolo, Suggerimento);
    Result.Properties.EditProperties.ReadOnly := True;
  end;

  function RigaSiNo(Gruppo: TcxCategoryRow; const Titolo, Suggerimento: string): TcxEditorRow;
  var
    Proprieta: TcxCheckBoxProperties;
  begin
    Result := Riga(Gruppo, Titolo, Suggerimento);
    Result.Properties.EditPropertiesClass := TcxCheckBoxProperties;

    Proprieta := TcxCheckBoxProperties(Result.Properties.EditProperties);
    Proprieta.ValueChecked := True;
    Proprieta.ValueUnchecked := False;
    Proprieta.NullStyle := nssUnchecked;
    // il segno di spunta vale subito, senza uscire dalla cella
    Proprieta.ImmediatePost := True;

    Result.Properties.Value := False;
  end;

  function RigaNumero(Gruppo: TcxCategoryRow; const Titolo, Suggerimento: string; const Massimo: Integer): TcxEditorRow;
  var
    Proprieta: TcxSpinEditProperties;
  begin
    Result := Riga(Gruppo, Titolo, Suggerimento);
    Result.Properties.EditPropertiesClass := TcxSpinEditProperties;

    Proprieta := TcxSpinEditProperties(Result.Properties.EditProperties);
    Proprieta.MinValue := 0;
    Proprieta.MaxValue := Massimo;
    Proprieta.ValueType := vtInt;

    Result.Properties.Value := 0;
  end;

var
  Salvataggio: TcxCategoryRow;
  Ripristino: TcxCategoryRow;
  Database: TcxCategoryRow;
  Server: TcxCategoryRow;
  Pagine: TcxComboBoxProperties;
  Dimensione: Integer;
begin
  FGrid.BeginUpdate;
  try
    FGrid.ClearRows;

    Salvataggio := Categoria('Salvataggio');
    FRowBackupFile := Riga(Salvataggio, 'File sul server', 'Percorso del file di salvataggio visto dal server (.fbk)');
    FRowBackupMetadataOnly := RigaSiNo(Salvataggio, 'Solo metadati', 'Salva la struttura senza i dati');
    FRowBackupNoGarbage := RigaSiNo(Salvataggio, 'Senza pulizia', 'Non raccoglie le versioni obsolete dei record durante il salvataggio (più veloce)');
    FRowBackupWorkers := RigaNumero(Salvataggio, 'Lavoratori in parallelo', 'Firebird 5: 0 = quelli del server', 64);

    Ripristino := Categoria('Ripristino');
    FRowRestoreFile := Riga(Ripristino, 'File di salvataggio', 'Percorso del file di salvataggio visto dal server');
    FRowRestoreDatabase := Riga(Ripristino, 'Database di destinazione', 'Percorso del database da creare, visto dal server');
    FRowRestoreReplace := RigaSiNo(Ripristino, 'Sostituisce se esiste', 'Sovrascrive il database di destinazione se il file esiste già');
    FRowRestorePageSize := Riga(Ripristino, 'Dimensione di pagina', 'Dimensione di pagina del database ripristinato');
    FRowRestorePageSize.Properties.EditPropertiesClass := TcxComboBoxProperties;
    Pagine := TcxComboBoxProperties(FRowRestorePageSize.Properties.EditProperties);
    Pagine.DropDownListStyle := lsFixedList;
    Pagine.Items.Add(PaginaDelSalvataggio);

    for Dimensione in FirebirdPageSizes do
      Pagine.Items.Add(Dimensione.ToString);

    FRowRestorePageSize.Properties.Value := PaginaDelSalvataggio;
    FRowRestoreBuffers := RigaNumero(Ripristino, 'Buffer di pagina', '0 = quelli del salvataggio', 1000000);
    FRowRestoreWorkers := RigaNumero(Ripristino, 'Lavoratori in parallelo', 'Firebird 5: 0 = quelli del server', 64);

    Database := Categoria('Database');
    FRowDbFile := RigaLettura(Database, 'File', 'File aperto dal server (MON$DATABASE_NAME)');
    FRowDbOwner := RigaLettura(Database, 'Proprietario', 'Utente che ha creato il database');
    FRowDbState := RigaLettura(Database, 'Stato', 'In linea o fuori linea');
    FRowDbPageSize := RigaLettura(Database, 'Dimensione di pagina', 'Byte per pagina');
    FRowDbPages := RigaLettura(Database, 'Pagine', 'Pagine occupate dal file');
    FRowDbSize := RigaLettura(Database, 'Dimensione', 'Pagine per dimensione di pagina');
    FRowDbOds := RigaLettura(Database, 'ODS', 'Versione della struttura su disco');
    FRowDbDialect := RigaLettura(Database, 'Dialetto SQL', 'Dialetto del database');
    FRowDbCreated := RigaLettura(Database, 'Creato il', 'Data di creazione del file');
    FRowDbTransactions := RigaLettura(Database, 'Transazioni', 'Più vecchia interessante (OIT), più vecchia attiva (OAT), istantanea più vecchia (OST), prossima');
    FRowDbBuffers := RigaNumero(Database, 'Buffer di pagina', 'Pagine tenute in memoria dal server per questo database (0 = predefinito del server)', 10000000);
    FRowDbSweep := RigaNumero(Database, 'Pulizia automatica ogni', 'Transazioni fra OIT e OAT oltre le quali parte la pulizia (0 = spenta)', MaxInt);
    FRowDbForcedWrites := RigaSiNo(Database, 'Scrittura sincrona', 'Forced writes: ogni scrittura arriva al disco prima di proseguire');
    FRowDbReadOnly := RigaSiNo(Database, 'Sola lettura', 'Il database non accetta modifiche');

    Server := Categoria('Server');
    FRowSrvVersion := RigaLettura(Server, 'Versione', 'Versione del server');
    FRowSrvImplementation := RigaLettura(Server, 'Piattaforma', 'Implementazione del server');
    FRowSrvPath := RigaLettura(Server, 'Cartella', 'Cartella del server');
    FRowSrvSecurity := RigaLettura(Server, 'Database di sicurezza', 'Database degli utenti del server');
    FRowSrvAttachments := RigaLettura(Server, 'Collegamenti', 'Collegamenti aperti sul server');
    FRowSrvDatabases := RigaLettura(Server, 'Database aperti', 'Database aperti sul server');
  finally
    FGrid.EndUpdate;
  end;
end;

// ---------------------------------------------------------------------------
// Sessione
// ---------------------------------------------------------------------------

procedure TzFbBackupFrame.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  if Assigned(FSession) then
    FSession.RemoveFreeNotification(Self);

  FreeAndNil(FServices);

  FSession := Value;
  FDatabaseInfo := Default(TzFbDatabaseInfo);
  FServerInfo := Default(TzFbServerInfo);

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);

    // la registrazione si copia: i servizi restano validi anche se il
    // registro cambia mentre la finestra è aperta
    FServices := TzFbServices.CreateFor(Self, FSession);
    FServices.OnMessage := ServicesMessage;
    FServices.RestoreGuard := FRestoreGuard;
  end;

  if csDestroying in ComponentState then
    Exit;

  ProposeFileNames;
  RefreshInfo;
end;

procedure TzFbBackupFrame.SetRestoreGuard(const Value: TzFbRestoreGuard);
begin
  FRestoreGuard := Value;

  if Assigned(FServices) then
    FServices.RestoreGuard := Value;
end;

procedure TzFbBackupFrame.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and Assigned(FSession) and (AComponent = FSession) then
  begin
    FSession := nil;
    FreeAndNil(FServices);
  end;
end;

procedure TzFbBackupFrame.ProposeFileNames;
var
  Radice: string;
begin
  if not Assigned(FSession) then
    Exit;

  // percorsi visti dal server: si propone la cartella del database, che il
  // server raggiunge di sicuro
  Radice := ChangeFileExt(FSession.Registration.DatabaseName, '');

  FRowBackupFile.Properties.Value := Radice + '_' + FormatDateTime('yyyymmdd_hhnn', Now) + '.fbk';
  FRowRestoreFile.Properties.Value := FRowBackupFile.Properties.Value;
  FRowRestoreDatabase.Properties.Value := Radice + '_ripristinato.fdb';
end;

// ---------------------------------------------------------------------------
// Registro
// ---------------------------------------------------------------------------

procedure TzFbBackupFrame.Log(const Text: string; const ToHost: Boolean);
var
  Host: IzFbHost;
begin
  FLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + Text);

  // le operazioni lunghe scrivono migliaia di righe senza tornare al ciclo
  // dei messaggi: si ridisegna ogni tanto, non a ogni riga
  if GetTickCount - FLastPaint > 200 then
  begin
    // le righe lunghe dei messaggi spostano la vista a destra: si riporta
    // all'inizio della riga, dove sta l'ora
    // l'editor interno esiste solo da quando il memo ha la sua finestra
    if Assigned(FLog.InnerControl) and FLog.InnerControl.HandleAllocated then
      SendMessage(FLog.InnerControl.Handle, WM_HSCROLL, SB_LEFT, 0);

    FLog.Update;
    FLastPaint := GetTickCount;
  end;

  if ToHost then
  begin
    Host := HostOf(Owner);

    if Assigned(Host) then
      Host.Log('Amministrazione: ' + Text, llInfo);
  end;
end;

procedure TzFbBackupFrame.ClearLog;
begin
  FLog.Lines.Clear;
end;

procedure TzFbBackupFrame.ServicesMessage(Sender: TObject; const Text: string);
begin
  Log(Text);
end;

// ---------------------------------------------------------------------------
// Proprietà
// ---------------------------------------------------------------------------

procedure TzFbBackupFrame.RefreshInfo;
begin
  FDatabaseInfo := Default(TzFbDatabaseInfo);

  if Assigned(FSession) and FSession.Connected then
    try
      FDatabaseInfo := TzFbServices.ReadDatabaseInfo(FSession);
    except
      on E: Exception do
        Log('Lettura delle proprietà del database non riuscita: ' + E.Message);
    end;

  ShowDatabaseInfo;

  // il gestore dei servizi risponde anche con il database scollegato
  FServerInfo := Default(TzFbServerInfo);

  if Assigned(FServices) then
    try
      FServerInfo := FServices.ReadServerInfo;

      if FServerInfo.Errors <> '' then
        Log('Proprietà del server lette in parte: ' + FServerInfo.Errors.Replace(sLineBreak, '; '));
    except
      on E: Exception do
        Log('Lettura delle proprietà del server non riuscita: ' + E.Message);
    end;

  ShowServerInfo;

  if Assigned(FOnInfoChanged) then
    FOnInfoChanged(Self);
end;

procedure TzFbBackupFrame.ShowDatabaseInfo;

  procedure Mostra(Riga: TcxEditorRow; const Valore: Variant);
  begin
    if FDatabaseInfo.Loaded then
      Riga.Properties.Value := Valore
    else
      Riga.Properties.Value := Null;
  end;

begin
  FGrid.BeginUpdate;
  try
    Mostra(FRowDbFile, FDatabaseInfo.FileName);
    Mostra(FRowDbOwner, FDatabaseInfo.Owner);
    Mostra(FRowDbState, FDatabaseInfo.ShutdownCaption);
    Mostra(FRowDbPageSize, FDatabaseInfo.PageSize);
    Mostra(FRowDbPages, FDatabaseInfo.Pages);
    Mostra(FRowDbSize, Format('%.1n MB', [FDatabaseInfo.SizeBytes / (1024 * 1024)]));
    Mostra(FRowDbOds, FDatabaseInfo.OdsCaption);
    Mostra(FRowDbDialect, FDatabaseInfo.SqlDialect);

    if FDatabaseInfo.CreationDate > 0 then
      Mostra(FRowDbCreated, FormatDateTime('dd/mm/yyyy hh:nn', FDatabaseInfo.CreationDate))
    else
      Mostra(FRowDbCreated, '');

    Mostra(FRowDbTransactions, Format('OIT %d, OAT %d, OST %d, prossima %d', [FDatabaseInfo.OldestTransaction, FDatabaseInfo.OldestActive,
      FDatabaseInfo.OldestSnapshot, FDatabaseInfo.NextTransaction]));

    Mostra(FRowDbBuffers, FDatabaseInfo.PageBuffers);
    Mostra(FRowDbSweep, FDatabaseInfo.SweepInterval);
    Mostra(FRowDbForcedWrites, FDatabaseInfo.ForcedWrites);
    Mostra(FRowDbReadOnly, FDatabaseInfo.ReadOnly);
  finally
    FGrid.EndUpdate;
  end;
end;

procedure TzFbBackupFrame.ShowServerInfo;

  procedure Mostra(Riga: TcxEditorRow; const Valore: Variant);
  begin
    if FServerInfo.Loaded then
      Riga.Properties.Value := Valore
    else
      Riga.Properties.Value := Null;
  end;

begin
  FGrid.BeginUpdate;
  try
    Mostra(FRowSrvVersion, FServerInfo.Version);
    Mostra(FRowSrvImplementation, FServerInfo.ImplementationName);
    Mostra(FRowSrvPath, FServerInfo.ServerPath);
    Mostra(FRowSrvSecurity, FServerInfo.SecurityDatabase);
    Mostra(FRowSrvAttachments, FServerInfo.Attachments);
    Mostra(FRowSrvDatabases, string.Join('; ', FServerInfo.DatabaseNames));
  finally
    FGrid.EndUpdate;
  end;
end;

// ---------------------------------------------------------------------------
// Lettura dei parametri
// ---------------------------------------------------------------------------

function Testo(Riga: TcxEditorRow): string;
begin
  Result := Trim(VarToStr(Riga.Properties.Value));
end;

function SiNo(Riga: TcxEditorRow): Boolean;
begin
  Result := not VarIsNull(Riga.Properties.Value) and not VarIsEmpty(Riga.Properties.Value) and Boolean(Riga.Properties.Value);
end;

function Numero(Riga: TcxEditorRow): Int64;
begin
  Result := StrToInt64Def(Testo(Riga), 0);
end;

procedure TzFbBackupFrame.PostGrid;
begin
  // il valore della cella in modifica arriva alla riga solo uscendo dalla
  // cella: i comandi della ribbon non prendono il fuoco
  FGrid.HideEdit;
end;

function TzFbBackupFrame.SameAsSession(const DatabaseName: string): Boolean;
var
  Nome: string;
begin
  Nome := TzFbServices.NormalizedPath(DatabaseName);

  Result := Assigned(FSession) and ((Nome = TzFbServices.NormalizedPath(FSession.Registration.DatabaseName)) or
    (FDatabaseInfo.Loaded and (Nome = TzFbServices.NormalizedPath(FDatabaseInfo.FileName))));
end;

// ---------------------------------------------------------------------------
// Operazioni
// ---------------------------------------------------------------------------

function TzFbBackupFrame.CanRun: Boolean;
begin
  Result := Assigned(FSession) and Assigned(FServices) and not FBusy;
end;

function TzFbBackupFrame.IsOnline: Boolean;
begin
  // senza proprietà lette si dà per in linea: è il caso normale
  Result := not FDatabaseInfo.Loaded or FDatabaseInfo.Online;
end;

function TzFbBackupFrame.Run(const Title: string; const Disconnected: Boolean; Operation: TProc): Boolean;
var
  EraCollegata: Boolean;
  Cursore: TCursor;
begin
  Result := False;

  if not CanRun then
    Exit;

  PostGrid;

  if Disconnected and FSession.Connected and not FSession.ReleaseData('', '', Title + ' scollega la sessione ' + FSession.Caption + ' e la ricollega alla fine.', Self) then
  begin
    Log(Title + ' annullata: una finestra della sessione ha modifiche ai dati non confermate.', True);
    Exit;
  end;

  FBusy := True;
  Cursore := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    EraCollegata := Disconnected and FSession.Connected;

    if EraCollegata then
    begin
      if Assigned(FOnBeforeDisconnect) then
        FOnBeforeDisconnect(Self);

      FSession.Disconnect;
      Log('Sessione scollegata per ' + LowerCase(Title) + '.');
    end;

    try
      try
        Operation();
        Result := True;
      except
        on E: EzFbServiceRefused do
          Log(E.Message, True);
        on E: Exception do
        begin
          Log(Title + ' non riuscita: ' + E.Message, True);
          raise;
        end;
      end;
    finally
      if EraCollegata then
        try
          FSession.Connect;
          Log('Sessione ricollegata.');

          if Assigned(FOnAfterReconnect) then
            FOnAfterReconnect(Self);
        except
          on E: Exception do
            Log('Ricollegamento non riuscito: ' + E.Message, True);
        end;

      FLastPaint := 0;
    end;
  finally
    Screen.Cursor := Cursore;
    FBusy := False;
  end;

  if Result then
    Log(Title + ': fatto.', True);

  RefreshInfo;
end;

function TzFbBackupFrame.Backup: Boolean;
var
  Impostazioni: TzFbBackupSettings;
  NomeFile: string;
begin
  Result := False;

  if not CanRun then
    Exit;

  PostGrid;

  NomeFile := Testo(FRowBackupFile);

  Impostazioni := TzFbBackupSettings.Default;

  if SiNo(FRowBackupMetadataOnly) then
    Include(Impostazioni.Options, boMetadataOnly);

  if SiNo(FRowBackupNoGarbage) then
    Include(Impostazioni.Options, boNoGarbageCollect);

  Impostazioni.ParallelWorkers := Numero(FRowBackupWorkers);

  Result := Run('Salvataggio', False,
    procedure
    begin
      FServices.Backup(NomeFile, Impostazioni);
    end);

  // il file appena salvato è quello che si ripristina di solito
  if Result then
    FRowRestoreFile.Properties.Value := NomeFile;
end;

function TzFbBackupFrame.Restore: Boolean;
var
  Impostazioni: TzFbRestoreSettings;
  NomeFile: string;
  NomeDatabase: string;
  Stesso: Boolean;
begin
  Result := False;

  if not CanRun then
    Exit;

  PostGrid;

  NomeFile := Testo(FRowRestoreFile);
  NomeDatabase := Testo(FRowRestoreDatabase);

  Impostazioni := TzFbRestoreSettings.Default;
  Impostazioni.PageSize := StrToIntDef(Testo(FRowRestorePageSize), 0);
  Impostazioni.PageBuffers := Numero(FRowRestoreBuffers);
  Impostazioni.ParallelWorkers := Numero(FRowRestoreWorkers);

  Stesso := SameAsSession(NomeDatabase);

  if Stesso then
  begin
    // sul database della sessione il ripristino lo cancella e lo ricrea: si
    // conferma sempre, anche se l'ospite ha un suo criterio
    if not ConfirmOkCancel('Il ripristino sovrascrive il database di questa sessione:' + sLineBreak + NomeDatabase + sLineBreak + sLineBreak +
      'Tutti i dati attuali vengono sostituiti da quelli del salvataggio. Continuare?', TMsgDlgType.mtWarning) then
      Exit;

    Include(Impostazioni.Options, roReplace);
  end
  else if SiNo(FRowRestoreReplace) then
    // senza roReplace il servizio crea il database e rifiuta un file che
    // esiste già
    Include(Impostazioni.Options, roReplace);

  Result := Run('Ripristino', Stesso,
    procedure
    begin
      FServices.Restore(NomeFile, NomeDatabase, Impostazioni);
    end);
end;

function TzFbBackupFrame.Validate: Boolean;
begin
  Result := Run('Verifica', True,
    procedure
    begin
      FServices.Validate;
    end);
end;

function TzFbBackupFrame.Repair: Boolean;
begin
  Result := False;

  if not CanRun then
    Exit;

  if not ConfirmOkCancel('La riparazione modifica il database.' + sLineBreak + 'Farne una copia prima di proseguire. Continuare?', TMsgDlgType.mtWarning) then
    Exit;

  Result := Run('Riparazione', True,
    procedure
    begin
      FServices.Repair;
    end);
end;

function TzFbBackupFrame.Sweep: Boolean;
begin
  Result := Run('Pulizia', False,
    procedure
    begin
      FServices.Sweep;
    end);
end;

function TzFbBackupFrame.Statistics(const TableName: string): Boolean;
begin
  Result := Run('Lettura delle statistiche', False,
    procedure
    begin
      FServices.Statistics(TableName);
    end);
end;

function TzFbBackupFrame.Shutdown: Boolean;
begin
  Result := False;

  if not CanRun then
    Exit;

  if not ConfirmOkCancel('Portare il database fuori linea?' + sLineBreak + 'I collegamenti in corso vengono chiusi, e fino alla rimessa in linea ' +
    'possono collegarsi solo SYSDBA e il proprietario.', TMsgDlgType.mtWarning) then
    Exit;

  Result := Run('Messa fuori linea', True,
    procedure
    begin
      // smForce chiude anche le connessioni in corso: è il modo che serve
      // quando si va fuori linea per fare una copia o un aggiornamento
      FServices.Shutdown(smForce, 0);
    end);
end;

function TzFbBackupFrame.Online: Boolean;
begin
  Result := Run('Rimessa in linea', True,
    procedure
    begin
      FServices.Online;
    end);
end;

function TzFbBackupFrame.PropertiesChanged: Boolean;
begin
  PostGrid;

  Result := FDatabaseInfo.Loaded and ((Numero(FRowDbBuffers) <> FDatabaseInfo.PageBuffers) or (Numero(FRowDbSweep) <> FDatabaseInfo.SweepInterval) or
    (SiNo(FRowDbForcedWrites) <> FDatabaseInfo.ForcedWrites) or (SiNo(FRowDbReadOnly) <> FDatabaseInfo.ReadOnly));
end;

function TzFbBackupFrame.ApplyProperties: Boolean;
var
  Buffer: Int64;
  Pulizia: Int64;
  Sincrona: Boolean;
  SolaLettura: Boolean;
  Precedenti: TzFbDatabaseInfo;
begin
  Result := False;

  if not CanRun or not PropertiesChanged then
    Exit;

  Buffer := Numero(FRowDbBuffers);
  Pulizia := Numero(FRowDbSweep);
  Sincrona := SiNo(FRowDbForcedWrites);
  SolaLettura := SiNo(FRowDbReadOnly);
  Precedenti := FDatabaseInfo;

  if not Sincrona and Precedenti.ForcedWrites then
    if not ConfirmOkCancel('Spegnere la scrittura sincrona?' + sLineBreak + 'È più veloce, ma un''interruzione di corrente può danneggiare il database.',
      TMsgDlgType.mtWarning) then
      Exit;

  // la sola lettura vuole il database senza altri collegamenti: si scollega
  // la sessione per tutte, così l'ordine non conta
  Result := Run('Scrittura delle proprietà', True,
    procedure
    begin
      if Buffer <> Precedenti.PageBuffers then
        FServices.SetPageBuffers(Buffer);

      if Pulizia <> Precedenti.SweepInterval then
        FServices.SetSweepInterval(Pulizia);

      if Sincrona <> Precedenti.ForcedWrites then
        FServices.SetForcedWrites(Sincrona);

      if SolaLettura <> Precedenti.ReadOnly then
        FServices.SetReadOnly(SolaLettura);
    end);
end;

// ---------------------------------------------------------------------------
// Stato
// ---------------------------------------------------------------------------

function TzFbBackupFrame.GetGridWidth: Integer;
begin
  Result := FGrid.Width;
end;

procedure TzFbBackupFrame.SetGridWidth(const Value: Integer);
begin
  if Value > 100 then
    FGrid.Width := Value;
end;

end.
