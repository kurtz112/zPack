// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.Monitor;

// Monitoraggio di un database della libreria dalle tabelle MON$ del server:
// collegamenti, transazioni, istruzioni, letture e scritture, memoria,
// tabelle, variabili di contesto, pila delle chiamate, database. In piu' i
// due comandi di servizio: interruzione di un'istruzione e chiusura di un
// collegamento.
//
// Nasce dalla SQL di zFbExpert.Child.Monitor (fase 6c dell'architettura
// riusabile) e serve a zFbExpert, poi a GestyTools, Gesty e WT al posto dei
// loro monitor (package MONITOR di Gesty, wrapper TSP_db_Monitor_Kill_* di
// WT, MON$ATTACHMENTS a mano in GestyTools). Non ha form: la parte visiva e'
// TzFbMonitorFrame di zFb.MonitorFrame.
//
// Le letture di MON$ sono dati di esecuzione, non metadati: stanno qui e non
// nel package META (analisi, sezione 2.2).
//
// Ogni lettura apre e chiude una transazione propria: dentro una stessa
// transazione le tabelle MON$ restituiscono sempre la fotografia scattata alla
// prima lettura, quindi riusarne una darebbe dati fermi. Il dataset legge
// tutte le righe prima della conferma (FetchOptions.Mode = fmAll), cosi'
// resta navigabile anche a transazione chiusa.
//
// In Firebird l'interruzione di un'istruzione e la chiusura di un
// collegamento si esprimono come DELETE sulle tabelle MON$: non e' una
// cancellazione di righe, e' un comando al server.

interface

uses
  System.SysUtils,
  System.Classes,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  FireDAC.Stan.Error,
  FireDAC.DatS,
  FireDAC.Phys.Intf,
  FireDAC.DApt.Intf,
  FireDAC.DApt,
  FireDAC.Comp.DataSet,
  FireDAC.Comp.Client,
  zFb.Connection;

type
  // Un comando rifiutato dalla libreria prima di arrivare al server.
  EzFbMonitorRefused = class(Exception);

  // Le viste del monitor, nell'ordine in cui le mostra il frame.
  TzFbMonitorView = (mvAttachments, mvTransactions, mvStatements, mvInputOutput, mvMemory, mvTables, mvContextVariables, mvCallStack, mvDatabase);
  TzFbMonitorViews = set of TzFbMonitorView;

  TzFbMonitorMessageEvent = procedure(Sender: TObject; const Text: string) of object;

  TzFbMonitor = class(TComponent)
  private
    FConnection: TzFbConnection;
    FTransaction: TFDTransaction;
    FDataSet: TFDQuery;
    FView: TzFbMonitorView;
    FUserAttachmentsOnly: Boolean;
    FLastRead: TDateTime;
    procedure SetConnection(const Value: TzFbConnection);
    procedure CreateComponents;
    procedure FreeComponents;
    procedure CheckConnected;
    procedure StartTransaction;
    procedure ExecuteServiceCommand(const SQL: string; const Value: Int64);
    function GetActive: Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;

    // Testo della lettura di una vista. UserAttachmentsOnly toglie i
    // collegamenti di sistema (garbage collector, cache, sweep) dalle viste
    // dei collegamenti e delle letture e scritture.
    class function SqlFor(const View: TzFbMonitorView; const UserAttachmentsOnly: Boolean = False): string; static;
    // Campi che identificano una riga della vista, separati da punto e
    // virgola come vuole TDataSet.Locate: servono per ritrovare la riga
    // selezionata dopo una rilettura. Vuoto per la vista del database, che ha
    // una riga sola.
    class function KeyFieldsOf(const View: TzFbMonitorView): string; static;
    class function CaptionOf(const View: TzFbMonitorView): string; static;

    // Legge la vista in una transazione nuova e breve; il dataset resta
    // aperto con tutte le righe. Gli errori del server risalgono.
    procedure Read(const View: TzFbMonitorView);
    procedure Close;

    // Identificativo del collegamento della sessione (CURRENT_CONNECTION).
    function CurrentAttachmentId: Int64;

    // Comandi di servizio. Il collegamento della sessione non si chiude da
    // qui (EzFbMonitorRefused): si scollega il database.
    procedure CancelStatement(const StatementId: Int64);
    procedure CloseAttachment(const AttachmentId: Int64);

    property Connection: TzFbConnection read FConnection write SetConnection;
    property DataSet: TFDQuery read FDataSet;
    property View: TzFbMonitorView read FView;
    property Active: Boolean read GetActive;
    property LastRead: TDateTime read FLastRead;
    property UserAttachmentsOnly: Boolean read FUserAttachmentsOnly write FUserAttachmentsOnly;
  end;

const
  AllMonitorViews = [Low(TzFbMonitorView) .. High(TzFbMonitorView)];

  // Colonna calcolata delle viste dei collegamenti: 1 sulla riga del
  // collegamento della sessione.
  MonitorCurrentAttachmentField = 'QUESTA_SESSIONE';

implementation

const
  MonitorViewCaptions: array [TzFbMonitorView] of string = ('Connessioni', 'Transazioni', 'Istruzioni', 'Letture e scritture', 'Memoria', 'Tabelle',
    'Variabili di contesto', 'Pila delle chiamate', 'Database');

  MonitorViewKeys: array [TzFbMonitorView] of string = ('MON$ATTACHMENT_ID', 'MON$TRANSACTION_ID', 'MON$STATEMENT_ID', 'MON$ATTACHMENT_ID', 'MON$STAT_ID',
    'MON$RECORD_STAT_ID', 'MON$ATTACHMENT_ID;MON$TRANSACTION_ID;MON$VARIABLE_NAME', 'MON$CALL_ID', '');

// ---------------------------------------------------------------------------
// Istruzioni di lettura
//
// Colonne qualificate col nome della tabella e nessun alias di tabella, come
// per tutta la SQL di casa. Le colonne calcolate hanno un nome proprio.
// ---------------------------------------------------------------------------

class function TzFbMonitor.CaptionOf(const View: TzFbMonitorView): string;
begin
  Result := MonitorViewCaptions[View];
end;

class function TzFbMonitor.KeyFieldsOf(const View: TzFbMonitorView): string;
begin
  Result := MonitorViewKeys[View];
end;

class function TzFbMonitor.SqlFor(const View: TzFbMonitorView; const UserAttachmentsOnly: Boolean): string;

  function SoloUtenti: string;
  begin
    if UserAttachmentsOnly then
      Result := 'WHERE' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$SYSTEM_FLAG = 0' + sLineBreak
    else
      Result := '';
  end;

const
  // MON$STATE di collegamenti e istruzioni: 0 inattivo, 1 attivo, 2 fermo
  // (l'istruzione ha un cursore aperto ma non sta leggendo)
  StatoAttivita = '    CASE %s.MON$STATE WHEN 0 THEN ''inattivo'' WHEN 1 THEN ''attivo'' WHEN 2 THEN ''fermo'' END AS STATO,' + sLineBreak;

begin
  case View of

    mvAttachments:
      Result := 'SELECT' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$ATTACHMENT_ID,' + sLineBreak + //
        '    IIF(MON$ATTACHMENTS.MON$ATTACHMENT_ID = CURRENT_CONNECTION, 1, 0) AS ' + MonitorCurrentAttachmentField + ',' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$USER,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$ROLE,' + sLineBreak + //
        Format(StatoAttivita, ['MON$ATTACHMENTS']) + //
        '    MON$ATTACHMENTS.MON$TIMESTAMP,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$REMOTE_ADDRESS,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$REMOTE_HOST,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$REMOTE_OS_USER,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$REMOTE_PROCESS,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$REMOTE_PID,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$SERVER_PID,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$CLIENT_VERSION,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$AUTH_METHOD,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$WIRE_ENCRYPTED,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$SYSTEM_FLAG' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$ATTACHMENTS' + sLineBreak + //
        SoloUtenti + //
        'ORDER BY' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$ATTACHMENT_ID';

    mvTransactions:
      Result := 'SELECT' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$TRANSACTION_ID,' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$ATTACHMENT_ID,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$USER,' + sLineBreak + //
        '    CASE MON$TRANSACTIONS.MON$STATE WHEN 0 THEN ''inattiva'' WHEN 1 THEN ''attiva'' END AS STATO,' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$TIMESTAMP,' + sLineBreak + //
        '    CASE MON$TRANSACTIONS.MON$ISOLATION_MODE' + sLineBreak + //
        '        WHEN 0 THEN ''consistency''' + sLineBreak + //
        '        WHEN 1 THEN ''snapshot''' + sLineBreak + //
        '        WHEN 2 THEN ''read committed record version''' + sLineBreak + //
        '        WHEN 3 THEN ''read committed no record version''' + sLineBreak + //
        '        WHEN 4 THEN ''read committed read consistency''' + sLineBreak + //
        '    END AS ISOLAMENTO,' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$READ_ONLY,' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$AUTO_COMMIT,' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$LOCK_TIMEOUT,' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$OLDEST_TRANSACTION,' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$OLDEST_ACTIVE' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$TRANSACTIONS' + sLineBreak + //
        '    LEFT JOIN MON$ATTACHMENTS ON MON$ATTACHMENTS.MON$ATTACHMENT_ID = MON$TRANSACTIONS.MON$ATTACHMENT_ID' + sLineBreak + //
        'ORDER BY' + sLineBreak + //
        '    MON$TRANSACTIONS.MON$TRANSACTION_ID';

    mvStatements:
      Result := 'SELECT' + sLineBreak + //
        '    MON$STATEMENTS.MON$STATEMENT_ID,' + sLineBreak + //
        '    MON$STATEMENTS.MON$ATTACHMENT_ID,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$USER,' + sLineBreak + //
        '    MON$STATEMENTS.MON$TRANSACTION_ID,' + sLineBreak + //
        Format(StatoAttivita, ['MON$STATEMENTS']) + //
        '    MON$STATEMENTS.MON$TIMESTAMP,' + sLineBreak + //
        '    MON$STATEMENTS.MON$SQL_TEXT,' + sLineBreak + //
        '    MON$STATEMENTS.MON$EXPLAINED_PLAN,' + sLineBreak + //
        '    MON$STATEMENTS.MON$STATEMENT_TIMEOUT' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$STATEMENTS' + sLineBreak + //
        '    LEFT JOIN MON$ATTACHMENTS ON MON$ATTACHMENTS.MON$ATTACHMENT_ID = MON$STATEMENTS.MON$ATTACHMENT_ID' + sLineBreak + //
        'ORDER BY' + sLineBreak + //
        '    MON$STATEMENTS.MON$STATEMENT_ID';

    mvInputOutput:
      Result := 'SELECT' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$ATTACHMENT_ID,' + sLineBreak + //
        '    IIF(MON$ATTACHMENTS.MON$ATTACHMENT_ID = CURRENT_CONNECTION, 1, 0) AS ' + MonitorCurrentAttachmentField + ',' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$USER,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$REMOTE_PROCESS,' + sLineBreak + //
        '    MON$ATTACHMENTS.MON$SYSTEM_FLAG,' + sLineBreak + //
        '    MON$IO_STATS.MON$PAGE_READS,' + sLineBreak + //
        '    MON$IO_STATS.MON$PAGE_WRITES,' + sLineBreak + //
        '    MON$IO_STATS.MON$PAGE_FETCHES,' + sLineBreak + //
        '    MON$IO_STATS.MON$PAGE_MARKS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_SEQ_READS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_IDX_READS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_INSERTS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_UPDATES,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_DELETES' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$ATTACHMENTS' + sLineBreak + //
        '    LEFT JOIN MON$IO_STATS ON MON$IO_STATS.MON$STAT_ID = MON$ATTACHMENTS.MON$STAT_ID' + sLineBreak + //
        '    LEFT JOIN MON$RECORD_STATS ON MON$RECORD_STATS.MON$STAT_ID = MON$ATTACHMENTS.MON$STAT_ID' + sLineBreak + //
        SoloUtenti + //
        'ORDER BY' + sLineBreak + //
        '    MON$IO_STATS.MON$PAGE_READS DESC';

    mvMemory:
      Result := 'SELECT' + sLineBreak + //
        '    MON$MEMORY_USAGE.MON$STAT_ID,' + sLineBreak + //
        '    MON$MEMORY_USAGE.MON$STAT_GROUP,' + sLineBreak + //
        '    MON$MEMORY_USAGE.MON$MEMORY_USED,' + sLineBreak + //
        '    MON$MEMORY_USAGE.MON$MEMORY_ALLOCATED,' + sLineBreak + //
        '    MON$MEMORY_USAGE.MON$MAX_MEMORY_USED,' + sLineBreak + //
        '    MON$MEMORY_USAGE.MON$MAX_MEMORY_ALLOCATED' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$MEMORY_USAGE' + sLineBreak + //
        'ORDER BY' + sLineBreak + //
        '    MON$MEMORY_USAGE.MON$MEMORY_USED DESC';

    mvTables:
      Result := 'SELECT' + sLineBreak + //
        '    MON$TABLE_STATS.MON$TABLE_NAME,' + sLineBreak + //
        '    MON$TABLE_STATS.MON$STAT_GROUP,' + sLineBreak + //
        '    MON$TABLE_STATS.MON$RECORD_STAT_ID,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_SEQ_READS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_IDX_READS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_INSERTS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_UPDATES,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_DELETES,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_BACKOUTS,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$RECORD_PURGES,' + sLineBreak + //
        '    MON$RECORD_STATS.MON$BACKVERSION_READS' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$TABLE_STATS' + sLineBreak + //
        '    LEFT JOIN MON$RECORD_STATS ON MON$RECORD_STATS.MON$STAT_ID = MON$TABLE_STATS.MON$RECORD_STAT_ID' + sLineBreak + //
        'ORDER BY' + sLineBreak + //
        '    MON$TABLE_STATS.MON$TABLE_NAME';

    mvContextVariables:
      Result := 'SELECT' + sLineBreak + //
        '    MON$CONTEXT_VARIABLES.MON$ATTACHMENT_ID,' + sLineBreak + //
        '    MON$CONTEXT_VARIABLES.MON$TRANSACTION_ID,' + sLineBreak + //
        '    MON$CONTEXT_VARIABLES.MON$VARIABLE_NAME,' + sLineBreak + //
        '    MON$CONTEXT_VARIABLES.MON$VARIABLE_VALUE' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$CONTEXT_VARIABLES' + sLineBreak + //
        'ORDER BY' + sLineBreak + //
        '    MON$CONTEXT_VARIABLES.MON$ATTACHMENT_ID,' + sLineBreak + //
        '    MON$CONTEXT_VARIABLES.MON$VARIABLE_NAME';

    mvCallStack:
      Result := 'SELECT' + sLineBreak + //
        '    MON$CALL_STACK.MON$CALL_ID,' + sLineBreak + //
        '    MON$CALL_STACK.MON$STATEMENT_ID,' + sLineBreak + //
        '    MON$CALL_STACK.MON$CALLER_ID,' + sLineBreak + //
        '    MON$CALL_STACK.MON$PACKAGE_NAME,' + sLineBreak + //
        '    MON$CALL_STACK.MON$OBJECT_NAME,' + sLineBreak + //
        '    MON$CALL_STACK.MON$OBJECT_TYPE,' + sLineBreak + //
        '    MON$CALL_STACK.MON$SOURCE_LINE,' + sLineBreak + //
        '    MON$CALL_STACK.MON$SOURCE_COLUMN,' + sLineBreak + //
        '    MON$CALL_STACK.MON$TIMESTAMP' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$CALL_STACK' + sLineBreak + //
        'ORDER BY' + sLineBreak + //
        '    MON$CALL_STACK.MON$CALL_ID';

    mvDatabase:
      Result := 'SELECT' + sLineBreak + //
        '    MON$DATABASE.MON$DATABASE_NAME,' + sLineBreak + //
        '    MON$DATABASE.MON$OWNER,' + sLineBreak + //
        '    MON$DATABASE.MON$PAGE_SIZE,' + sLineBreak + //
        '    MON$DATABASE.MON$PAGES,' + sLineBreak + //
        '    MON$DATABASE.MON$PAGE_BUFFERS,' + sLineBreak + //
        '    MON$DATABASE.MON$ODS_MAJOR,' + sLineBreak + //
        '    MON$DATABASE.MON$ODS_MINOR,' + sLineBreak + //
        '    MON$DATABASE.MON$SQL_DIALECT,' + sLineBreak + //
        '    MON$DATABASE.MON$SHUTDOWN_MODE,' + sLineBreak + //
        '    MON$DATABASE.MON$READ_ONLY,' + sLineBreak + //
        '    MON$DATABASE.MON$FORCED_WRITES,' + sLineBreak + //
        '    MON$DATABASE.MON$SWEEP_INTERVAL,' + sLineBreak + //
        '    MON$DATABASE.MON$OLDEST_TRANSACTION,' + sLineBreak + //
        '    MON$DATABASE.MON$OLDEST_ACTIVE,' + sLineBreak + //
        '    MON$DATABASE.MON$OLDEST_SNAPSHOT,' + sLineBreak + //
        '    MON$DATABASE.MON$NEXT_TRANSACTION,' + sLineBreak + //
        '    MON$DATABASE.MON$CREATION_DATE,' + sLineBreak + //
        '    MON$DATABASE.MON$BACKUP_STATE,' + sLineBreak + //
        '    MON$DATABASE.MON$CRYPT_STATE,' + sLineBreak + //
        '    MON$DATABASE.MON$REPLICA_MODE' + sLineBreak + //
        'FROM' + sLineBreak + //
        '    MON$DATABASE';

  else
    Result := '';
  end;
end;

// ---------------------------------------------------------------------------
// Connessione
// ---------------------------------------------------------------------------

destructor TzFbMonitor.Destroy;
begin
  Connection := nil;

  inherited;
end;

procedure TzFbMonitor.SetConnection(const Value: TzFbConnection);
begin
  if FConnection = Value then
    Exit;

  FreeComponents;

  if Assigned(FConnection) then
    FConnection.RemoveFreeNotification(Self);

  FConnection := Value;

  if Assigned(FConnection) then
  begin
    FConnection.FreeNotification(Self);
    CreateComponents;
  end;
end;

procedure TzFbMonitor.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and Assigned(FConnection) and (AComponent = FConnection) then
  begin
    // transazione e dataset stanno sul collegamento che sparisce
    FreeComponents;
    FConnection := nil;
  end;
end;

procedure TzFbMonitor.CreateComponents;
begin
  // il componente del database resta lo stesso fra uno scollegamento e il
  // ricollegamento successivo: transazione e dataset si creano una volta
  FTransaction := TFDTransaction.Create(Self);
  FTransaction.Connection := FConnection.Database;
  FTransaction.Options.Isolation := xiReadCommitted;
  FTransaction.Options.ReadOnly := False;
  FTransaction.Options.AutoCommit := False;

  FDataSet := TFDQuery.Create(Self);
  FDataSet.Connection := FConnection.Database;
  FDataSet.Transaction := FTransaction;
  // tutte le righe prima della conferma: a transazione chiusa il cursore
  // del server non c'e' piu'
  FDataSet.FetchOptions.Mode := fmAll;
  FDataSet.UpdateOptions.ReadOnly := True;
end;

procedure TzFbMonitor.FreeComponents;
begin
  FreeAndNil(FDataSet);
  FreeAndNil(FTransaction);
end;

procedure TzFbMonitor.CheckConnected;
begin
  if not Assigned(FConnection) or not Assigned(FDataSet) then
    raise EzFbMonitorRefused.Create('Monitor senza database.');

  if not FConnection.Connected then
    raise EzFbMonitorRefused.Create('Il database non e'' collegato.');
end;

procedure TzFbMonitor.StartTransaction;
begin
  if FTransaction.Active then
    FTransaction.Commit;

  FTransaction.StartTransaction;
end;

function TzFbMonitor.GetActive: Boolean;
begin
  Result := Assigned(FDataSet) and FDataSet.Active;
end;

// ---------------------------------------------------------------------------
// Lettura
// ---------------------------------------------------------------------------

procedure TzFbMonitor.Read(const View: TzFbMonitorView);
begin
  CheckConnected;

  FDataSet.Close;
  FView := View;
  FDataSet.SQL.Text := SqlFor(View, FUserAttachmentsOnly);

  StartTransaction;
  try
    FDataSet.Open;
  finally
    // la transazione si chiude subito: tenerla aperta congelerebbe la
    // fotografia delle tabelle MON$
    if FTransaction.Active then
      FTransaction.Commit;
  end;

  FLastRead := Now;
end;

procedure TzFbMonitor.Close;
begin
  if Assigned(FDataSet) then
    FDataSet.Close;

  if Assigned(FTransaction) and FTransaction.Active then
    FTransaction.Commit;
end;

function TzFbMonitor.CurrentAttachmentId: Int64;
var
  Query: TFDQuery;
begin
  CheckConnected;

  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection.Database;
    Query.Transaction := FTransaction;
    Query.SQL.Text := 'SELECT CURRENT_CONNECTION AS ATTACHMENT_ID FROM RDB$DATABASE';

    StartTransaction;
    try
      Query.Open;
      Result := Query.FieldByName('ATTACHMENT_ID').AsLargeInt;
      Query.Close;
    finally
      if FTransaction.Active then
        FTransaction.Commit;
    end;
  finally
    FreeAndNil(Query);
  end;
end;

// ---------------------------------------------------------------------------
// Comandi di servizio
// ---------------------------------------------------------------------------

procedure TzFbMonitor.ExecuteServiceCommand(const SQL: string; const Value: Int64);
var
  Command: TFDQuery;
begin
  CheckConnected;

  Command := TFDQuery.Create(nil);
  try
    Command.Connection := FConnection.Database;
    Command.Transaction := FTransaction;
    Command.SQL.Text := SQL;
    Command.ParamByName('VALORE').AsLargeInt := Value;

    StartTransaction;
    try
      Command.ExecSQL;
      FTransaction.Commit;
    except
      if FTransaction.Active then
        FTransaction.Rollback;
      raise;
    end;
  finally
    FreeAndNil(Command);
  end;
end;

procedure TzFbMonitor.CancelStatement(const StatementId: Int64);
begin
  ExecuteServiceCommand('DELETE FROM MON$STATEMENTS WHERE MON$STATEMENTS.MON$STATEMENT_ID = :VALORE', StatementId);
end;

procedure TzFbMonitor.CloseAttachment(const AttachmentId: Int64);
begin
  // chiudere il proprio collegamento lascerebbe la sessione con un
  // componente collegato a un collegamento che il server ha gia' tolto
  if AttachmentId = CurrentAttachmentId then
    raise EzFbMonitorRefused.CreateFmt('La connessione %d e'' quella di questa sessione: si chiude scollegando il database.', [AttachmentId]);

  ExecuteServiceCommand('DELETE FROM MON$ATTACHMENTS WHERE MON$ATTACHMENTS.MON$ATTACHMENT_ID = :VALORE', AttachmentId);
end;

end.
