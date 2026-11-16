// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.Profiler;

// Profilatore nativo di Firebird 5 (package di sistema RDB$PROFILER) su un
// database della libreria: avvio, arresto e annullamento della sessione di
// profilatura, esecuzione di un'istruzione misurata, lettura delle sessioni
// registrate e dei tempi per istruzione, eliminazione delle sessioni.
//
// Nasce dalla SQL di zFbExpert.Child.Profiler (fase 6d dell'architettura
// riusabile). Non ha form: la parte visiva e' TzFbProfilerFrame di
// zFb.ProfilerFrame.
//
// I risultati si leggono dalle tabelle e dalle viste che il profilatore crea
// da solo alla prima sessione scaricata (PLG$PROF_SESSIONS,
// PLG$PROF_STATEMENT_STATS_VIEW): sono dati di esecuzione, non metadati, e
// stanno qui e non nel package META. Se le tabelle non ci sono ancora la
// lettura fallisce con l'errore del server, che risale.
//
// La sessione di profilatura e' legata al collegamento che l'ha aperta:
// l'istruzione da misurare gira sullo stesso collegamento (quello della
// sessione della libreria), in una transazione propria.
//
// Ogni lettura e ogni comando apre e chiude una transazione propria e breve.
// I dataset leggono tutte le righe prima della conferma (FetchOptions.Mode =
// fmAll), cosi' restano navigabili a transazione chiusa, come in
// TzFbMonitor.
//
// RDB$PROFILER.DISCARD non c'entra con l'eliminazione di una sessione
// registrata: vuole l'identificativo di un COLLEGAMENTO e toglie dalla memoria
// le sessioni non ancora scaricate. La finestra di prima gli passava
// l'identificativo della sessione; qui una sessione registrata si elimina
// solo togliendo le sue righe da PLG$PROF_SESSIONS.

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
  EzFbProfilerRefused = class(Exception);

  TzFbProfilerMessageEvent = procedure(Sender: TObject; const Text: string) of object;

  // Esito di un'esecuzione misurata.
  TzFbProfilerOutcome = record
    ProfileId: Int64;
    // righe lette, solo per le istruzioni che restituiscono righe
    Rows: Integer;
    Milliseconds: Int64;
  end;

  TzFbProfiler = class(TComponent)
  private
    FConnection: TzFbConnection;
    FTransaction: TFDTransaction;
    FSessions: TFDQuery;
    FResults: TFDQuery;
    FResultsProfileId: Int64;
    FActiveProfileId: Int64;
    procedure SetConnection(const Value: TzFbConnection);
    procedure CreateComponents;
    procedure FreeComponents;
    procedure CheckConnected;
    procedure StartTransaction;
    function NewCommand(const SQL: string): TFDQuery;
    procedure ExecuteCommand(const SQL: string);
    function GetSessionActive: Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;

    // Testi delle letture: sessioni registrate, dalla piu' recente, e tempi
    // per istruzione della sessione :PROFILE_ID, dalla piu' lenta.
    class function SessionsSql: string; static;
    class function ResultsSql: string; static;

    // Sessione di profilatura sul collegamento della connessione.
    // StartSession restituisce l'identificativo (PROFILE_ID) e rifiuta
    // (EzFbProfilerRefused) se una sessione aperta da qui e' ancora attiva.
    // FinishSession con Flush scarica subito i dati nelle tabelle PLG$PROF_*:
    // senza, restano in memoria fino al prossimo scarico. CancelSession
    // scarta i dati della sessione corrente senza scaricarli.
    function StartSession(const Description: string): Int64;
    procedure FinishSession(const Flush: Boolean = True);
    procedure CancelSession;

    // Apre una sessione, esegue l'istruzione, chiude la sessione scaricando
    // i dati e conferma. ReturnsRows: l'istruzione restituisce righe (le
    // legge tutte, cosi' la misura comprende la lettura). Description vuota
    // = 'zFb <data e ora>'. Gli errori del server risalgono, dopo aver
    // chiuso la sessione e annullato la transazione.
    function Execute(const SQL: string; const ReturnsRows: Boolean; const Description: string = ''): TzFbProfilerOutcome;

    // Letture in una transazione nuova e breve; i dataset restano aperti
    // con tutte le righe. Gli errori del server risalgono.
    procedure ReadSessions;
    procedure ReadResults(const ProfileId: Int64);

    // Tolgono le righe registrate da PLG$PROF_SESSIONS (le tabelle di
    // dettaglio del profilatore seguono per cascata) e chiudono i dataset
    // che le mostravano.
    procedure DeleteSession(const ProfileId: Int64);
    procedure DeleteAllSessions;

    procedure Close;

    property Connection: TzFbConnection read FConnection write SetConnection;
    property Sessions: TFDQuery read FSessions;
    property Results: TFDQuery read FResults;
    // sessione dei risultati letti per ultimi, 0 se nessuna
    property ResultsProfileId: Int64 read FResultsProfileId;
    // sessione aperta con StartSession e non ancora chiusa, 0 se nessuna
    property ActiveProfileId: Int64 read FActiveProfileId;
    property SessionActive: Boolean read GetSessionActive;
  end;

implementation

uses
  System.Diagnostics;

const
  SqlSessions = 'SELECT' + sLineBreak + //
    '    PLG$PROF_SESSIONS.PROFILE_ID,' + sLineBreak + //
    '    PLG$PROF_SESSIONS.DESCRIPTION,' + sLineBreak + //
    '    PLG$PROF_SESSIONS.USER_NAME,' + sLineBreak + //
    '    PLG$PROF_SESSIONS.ATTACHMENT_ID,' + sLineBreak + //
    '    PLG$PROF_SESSIONS.START_TIMESTAMP,' + sLineBreak + //
    '    PLG$PROF_SESSIONS.FINISH_TIMESTAMP' + sLineBreak + //
    'FROM' + sLineBreak + //
    '    PLG$PROF_SESSIONS' + sLineBreak + //
    'ORDER BY' + sLineBreak + //
    '    PLG$PROF_SESSIONS.PROFILE_ID DESC';

  SqlResults = 'SELECT' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.STATEMENT_ID,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.STATEMENT_TYPE,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.PACKAGE_NAME,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.ROUTINE_NAME,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.COUNTER,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.TOTAL_ELAPSED_TIME,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.AVG_ELAPSED_TIME,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.MIN_ELAPSED_TIME,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.MAX_ELAPSED_TIME,' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.SQL_TEXT' + sLineBreak + //
    'FROM' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW' + sLineBreak + //
    'WHERE' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.PROFILE_ID = :PROFILE_ID' + sLineBreak + //
    'ORDER BY' + sLineBreak + //
    '    PLG$PROF_STATEMENT_STATS_VIEW.TOTAL_ELAPSED_TIME DESC';

  SqlStartSession = 'SELECT RDB$PROFILER.START_SESSION(:DESCRIZIONE) AS PROFILE_ID FROM RDB$DATABASE';

  // le procedure del package di sistema si chiamano dentro un blocco, come
  // faceva la finestra di prima
  SqlFinishSessionFlush = 'EXECUTE BLOCK AS BEGIN EXECUTE PROCEDURE RDB$PROFILER.FINISH_SESSION(TRUE); END';
  SqlFinishSessionNoFlush = 'EXECUTE BLOCK AS BEGIN EXECUTE PROCEDURE RDB$PROFILER.FINISH_SESSION(FALSE); END';
  SqlCancelSession = 'EXECUTE BLOCK AS BEGIN EXECUTE PROCEDURE RDB$PROFILER.CANCEL_SESSION; END';

  SqlDeleteSession = 'DELETE FROM PLG$PROF_SESSIONS WHERE PLG$PROF_SESSIONS.PROFILE_ID = :PROFILE_ID';
  SqlDeleteAllSessions = 'DELETE FROM PLG$PROF_SESSIONS';

  // RDB$PROFILER.START_SESSION: DESCRIPTION e' VARCHAR(255)
  LunghezzaDescrizione = 255;

class function TzFbProfiler.SessionsSql: string;
begin
  Result := SqlSessions;
end;

class function TzFbProfiler.ResultsSql: string;
begin
  Result := SqlResults;
end;

// ---------------------------------------------------------------------------
// Connessione
// ---------------------------------------------------------------------------

destructor TzFbProfiler.Destroy;
begin
  Connection := nil;

  inherited;
end;

procedure TzFbProfiler.SetConnection(const Value: TzFbConnection);
begin
  if FConnection = Value then
    Exit;

  FreeComponents;

  if Assigned(FConnection) then
    FConnection.RemoveFreeNotification(Self);

  FConnection := Value;
  FActiveProfileId := 0;
  FResultsProfileId := 0;

  if Assigned(FConnection) then
  begin
    FConnection.FreeNotification(Self);
    CreateComponents;
  end;
end;

procedure TzFbProfiler.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and Assigned(FConnection) and (AComponent = FConnection) then
  begin
    // transazione e dataset stanno sul collegamento che sparisce
    FreeComponents;
    FConnection := nil;
    FActiveProfileId := 0;
    FResultsProfileId := 0;
  end;
end;

procedure TzFbProfiler.CreateComponents;
begin
  FTransaction := TFDTransaction.Create(Self);
  FTransaction.Connection := FConnection.Database;
  FTransaction.Options.Isolation := xiReadCommitted;
  FTransaction.Options.ReadOnly := False;
  FTransaction.Options.AutoCommit := False;

  FSessions := TFDQuery.Create(Self);
  FSessions.Connection := FConnection.Database;
  FSessions.Transaction := FTransaction;
  FSessions.FetchOptions.Mode := fmAll;
  FSessions.UpdateOptions.ReadOnly := True;
  FSessions.SQL.Text := SqlSessions;

  FResults := TFDQuery.Create(Self);
  FResults.Connection := FConnection.Database;
  FResults.Transaction := FTransaction;
  FResults.FetchOptions.Mode := fmAll;
  FResults.UpdateOptions.ReadOnly := True;
  FResults.SQL.Text := SqlResults;
end;

procedure TzFbProfiler.FreeComponents;
begin
  FreeAndNil(FResults);
  FreeAndNil(FSessions);
  FreeAndNil(FTransaction);
end;

procedure TzFbProfiler.CheckConnected;
begin
  if not Assigned(FConnection) or not Assigned(FTransaction) then
    raise EzFbProfilerRefused.Create('Profilatore senza database.');

  if not FConnection.Connected then
    raise EzFbProfilerRefused.Create('Il database non e'' collegato.');
end;

procedure TzFbProfiler.StartTransaction;
begin
  if FTransaction.Active then
    FTransaction.Commit;

  FTransaction.StartTransaction;
end;

function TzFbProfiler.GetSessionActive: Boolean;
begin
  Result := FActiveProfileId <> 0;
end;

function TzFbProfiler.NewCommand(const SQL: string): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  Result.Connection := FConnection.Database;
  Result.Transaction := FTransaction;
  Result.SQL.Text := SQL;
end;

// Esegue un comando nella transazione gia' aperta dal chiamante.
procedure TzFbProfiler.ExecuteCommand(const SQL: string);
var
  Command: TFDQuery;
begin
  Command := NewCommand(SQL);
  try
    Command.ExecSQL;
  finally
    FreeAndNil(Command);
  end;
end;

// ---------------------------------------------------------------------------
// Sessione di profilatura
// ---------------------------------------------------------------------------

function TzFbProfiler.StartSession(const Description: string): Int64;
var
  Command: TFDQuery;
begin
  CheckConnected;

  if SessionActive then
    raise EzFbProfilerRefused.CreateFmt('La sessione di profilatura %d e'' ancora aperta: va chiusa prima di aprirne un''altra.', [FActiveProfileId]);

  Command := NewCommand(SqlStartSession);
  try
    Command.ParamByName('DESCRIZIONE').AsString := Copy(Description, 1, LunghezzaDescrizione);

    StartTransaction;
    try
      Command.Open;
      Result := Command.FieldByName('PROFILE_ID').AsLargeInt;
      Command.Close;
      FTransaction.Commit;
    except
      if FTransaction.Active then
        FTransaction.Rollback;
      raise;
    end;
  finally
    FreeAndNil(Command);
  end;

  FActiveProfileId := Result;
end;

procedure TzFbProfiler.FinishSession(const Flush: Boolean);
begin
  CheckConnected;

  StartTransaction;
  try
    if Flush then
      ExecuteCommand(SqlFinishSessionFlush)
    else
      ExecuteCommand(SqlFinishSessionNoFlush);

    FTransaction.Commit;
  except
    if FTransaction.Active then
      FTransaction.Rollback;
    raise;
  end;

  FActiveProfileId := 0;
end;

procedure TzFbProfiler.CancelSession;
begin
  CheckConnected;

  StartTransaction;
  try
    ExecuteCommand(SqlCancelSession);
    FTransaction.Commit;
  except
    if FTransaction.Active then
      FTransaction.Rollback;
    raise;
  end;

  FActiveProfileId := 0;
end;

function TzFbProfiler.Execute(const SQL: string; const ReturnsRows: Boolean; const Description: string): TzFbProfilerOutcome;
var
  Measured: TFDQuery;
  Starter: TFDQuery;
  Text: string;
  Stopwatch: TStopwatch;
begin
  Result := Default (TzFbProfilerOutcome);

  CheckConnected;

  if Trim(SQL) = '' then
    raise EzFbProfilerRefused.Create('Nessuna istruzione da profilare.');

  if SessionActive then
    raise EzFbProfilerRefused.CreateFmt('La sessione di profilatura %d e'' ancora aperta: va chiusa prima di profilare un''altra istruzione.', [FActiveProfileId]);

  Text := Description;

  if Text = '' then
    Text := 'zFb ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);

  Starter := NewCommand(SqlStartSession);
  Measured := NewCommand(SQL);
  try
    Starter.ParamByName('DESCRIZIONE').AsString := Copy(Text, 1, LunghezzaDescrizione);

    // l'istruzione si passa al server com'e': niente parametri ne' macro di
    // FireDAC, che leggerebbero i due punti e le parentesi graffe
    Measured.ResourceOptions.ParamCreate := False;
    Measured.ResourceOptions.ParamExpand := False;
    Measured.ResourceOptions.MacroCreate := False;
    Measured.ResourceOptions.MacroExpand := False;
    Measured.ResourceOptions.EscapeExpand := False;
    Measured.FetchOptions.Mode := fmAll;
    Measured.UpdateOptions.ReadOnly := True;

    StartTransaction;
    try
      Starter.Open;
      Result.ProfileId := Starter.FieldByName('PROFILE_ID').AsLargeInt;
      Starter.Close;

      try
        // stesso collegamento della sessione di profilatura, altrimenti
        // l'istruzione non viene registrata
        Stopwatch := TStopwatch.StartNew;

        if ReturnsRows then
        begin
          Measured.Open;
          Result.Rows := Measured.RecordCount;
          Measured.Close;
        end
        else
          Measured.ExecSQL;

        Result.Milliseconds := Stopwatch.ElapsedMilliseconds;
      finally
        // FINISH_SESSION(TRUE) scarica i dati raccolti in una transazione
        // autonoma: restano anche se la transazione dell'istruzione viene
        // annullata
        ExecuteCommand(SqlFinishSessionFlush);
      end;

      FTransaction.Commit;
    except
      if FTransaction.Active then
        FTransaction.Rollback;
      raise;
    end;
  finally
    FreeAndNil(Measured);
    FreeAndNil(Starter);
  end;
end;

// ---------------------------------------------------------------------------
// Letture
// ---------------------------------------------------------------------------

procedure TzFbProfiler.ReadSessions;
begin
  CheckConnected;

  FSessions.Close;

  StartTransaction;
  try
    FSessions.Open;
  finally
    if FTransaction.Active then
      FTransaction.Commit;
  end;
end;

procedure TzFbProfiler.ReadResults(const ProfileId: Int64);
begin
  CheckConnected;

  FResults.Close;
  FResultsProfileId := 0;
  FResults.ParamByName('PROFILE_ID').AsLargeInt := ProfileId;

  StartTransaction;
  try
    FResults.Open;
  finally
    if FTransaction.Active then
      FTransaction.Commit;
  end;

  FResultsProfileId := ProfileId;
end;

// ---------------------------------------------------------------------------
// Eliminazione
// ---------------------------------------------------------------------------

procedure TzFbProfiler.DeleteSession(const ProfileId: Int64);
var
  Command: TFDQuery;
begin
  CheckConnected;

  if ProfileId = FResultsProfileId then
  begin
    FResults.Close;
    FResultsProfileId := 0;
  end;

  Command := NewCommand(SqlDeleteSession);
  try
    Command.ParamByName('PROFILE_ID').AsLargeInt := ProfileId;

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

procedure TzFbProfiler.DeleteAllSessions;
begin
  CheckConnected;

  FResults.Close;
  FResultsProfileId := 0;
  FSessions.Close;

  StartTransaction;
  try
    ExecuteCommand(SqlDeleteAllSessions);
    FTransaction.Commit;
  except
    if FTransaction.Active then
      FTransaction.Rollback;
    raise;
  end;
end;

procedure TzFbProfiler.Close;
begin
  if Assigned(FResults) then
    FResults.Close;

  if Assigned(FSessions) then
    FSessions.Close;

  FResultsProfileId := 0;

  if Assigned(FTransaction) and FTransaction.Active then
    FTransaction.Commit;
end;

end.
