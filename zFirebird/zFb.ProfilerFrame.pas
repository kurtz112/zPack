// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.ProfilerFrame;

// Profilatore di un database della libreria: editor dell'istruzione da
// misurare, elenco delle sessioni registrate e tempi per istruzione della
// sessione scelta. Lo stesso in zFbExpert (finestra Profilatore) e poi nelle
// altre applicazioni (fase 6d dell'architettura riusabile).
//
//   +---------------------------------------------------------------+
//   | istruzione da profilare (Editor, Frame_Editor_SQL)            |
//   +---------------------------------------------------------------+
//   | sessioni registrate (Sessioni)                                |
//   +---------------------------------------------------------------+
//   | tempi per istruzione della sessione scelta (Risultati)        |
//   +---------------------------------------------------------------+
//
// Il lavoro lo fa TzFbProfiler di zFb.Profiler; qui ci sono i controlli, le
// conferme e i messaggi. Dopo un'esecuzione misurata l'elenco si rilegge e
// i risultati della sessione nuova si mostrano subito.
//
// Gli errori dell'istruzione misurata vanno nel registro dell'editor, dove
// il cursore si porta sulla riga dell'errore; gli altri errori di lettura
// vanno all'ospite con OnMessage, o in una finestra di messaggio se
// OnMessage manca.
//
// I controlli nascono da codice e non da un .dfm, come TzFbMonitorFrame.

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Data.DB,
  cxControls,
  cxSplitter,
  cxGridDBTableView,
  Frame_Editor_SQL,
  zMetadata,
  zFb.Session,
  zFb.Profiler,
  zFb.ResultGrid;

type
  TzFbProfilerFrame = class(TCustomPanel)
  private
    FSession: TzFbSession;
    FProfiler: TzFbProfiler;
    FEmptyMetadata: TzMetadata;
    FEditor: TFrameEditor_Sql;
    FEditorSplitter: TcxSplitter;
    FSessionsGrid: TzSqlResultGrid;
    FSessionsSplitter: TcxSplitter;
    FResultsGrid: TzSqlResultGrid;
    FBusy: Boolean;
    FOnMessage: TzFbProfilerMessageEvent;

    procedure CreateControls;
    procedure SetSession(const Value: TzFbSession);
    procedure UpdateEditorMetadata;
    procedure EditorExecute(Sender: TObject);
    procedure SessionsCellDblClick(Sender: TObject; Column: TcxGridDBColumn; Field: TField);

    function GetEditorHeight: Integer;
    procedure SetEditorHeight(const Value: Integer);
    function GetSessionsHeight: Integer;
    procedure SetSessionsHeight(const Value: Integer);

    function SessionsOnData: Boolean;
    function ReadSessions(const ProfileIdToSelect: Int64): Boolean;
    function ReadResults(const ProfileId: Int64): Boolean;
    procedure DoMessage(const Text: string; const IsError: Boolean);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Comandi. False se non e' stato fatto niente (manca la sessione,
    // annullato, niente selezionato, errore gia' mostrato). Gli errori del
    // server nelle eliminazioni risalgono.
    function CanRefresh: Boolean;
    function RefreshSessions: Boolean;

    function CanExecuteProfiled: Boolean;
    // Profila l'istruzione dell'editor: sessione aperta, istruzione
    // eseguita, sessione chiusa e scaricata, risultati mostrati.
    function ExecuteProfiled: Boolean;

    function CanShowResults: Boolean;
    function ShowResults: Boolean;

    function CanDeleteSession: Boolean;
    function DeleteSession: Boolean;
    function CanDeleteAllSessions: Boolean;
    function DeleteAllSessions: Boolean;

    // Stacca le griglie e chiude le letture: prima di uno scollegamento.
    procedure CloseData;

    // Sessione selezionata nell'elenco.
    function SelectedProfileId(out ProfileId: Int64): Boolean;

    property Session: TzFbSession read FSession write SetSession;
    property Profiler: TzFbProfiler read FProfiler;
    property Editor: TFrameEditor_Sql read FEditor;
    property SessionsGrid: TzSqlResultGrid read FSessionsGrid;
    property ResultsGrid: TzSqlResultGrid read FResultsGrid;
    property Busy: Boolean read FBusy;

    property EditorHeight: Integer read GetEditorHeight write SetEditorHeight;
    property SessionsHeight: Integer read GetSessionsHeight write SetSessionsHeight;

    property OnMessage: TzFbProfilerMessageEvent read FOnMessage write FOnMessage;
  end;

implementation

uses
  System.UITypes,
  Vcl.Forms,
  zMsg,
  zFb.Host;

const
  AltezzaMinima = 60;

  SuggerimentoTabelle = 'Il profilatore nativo richiede Firebird 5 e crea le tabelle PLG$PROF_* alla prima sessione.';

// ---------------------------------------------------------------------------
// Costruzione
// ---------------------------------------------------------------------------

constructor TzFbProfilerFrame.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 900;
  Height := 640;

  FProfiler := TzFbProfiler.Create(Self);
  FEmptyMetadata := TzMetadata.Create(Self);

  CreateControls;
end;

destructor TzFbProfilerFrame.Destroy;
begin
  Session := nil;

  inherited;
end;

procedure TzFbProfilerFrame.CreateControls;
begin
  // tre fasce dall'alto: l'ordine lo danno i Top crescenti, le fasce alte
  // hanno il loro divisore, i risultati prendono il resto
  FEditor := TFrameEditor_Sql.Create(Self);
  FEditor.Name := 'Editor';
  FEditor.Parent := Self;
  FEditor.Top := 0;
  FEditor.Height := 220;
  FEditor.Align := alTop;
  FEditor.Readonly := False;
  FEditor.Metadata := FEmptyMetadata;
  FEditor.OnExecute := EditorExecute;

  FEditorSplitter := TcxSplitter.Create(Self);
  FEditorSplitter.Name := 'SplitterEditor';
  FEditorSplitter.Parent := Self;
  FEditorSplitter.AlignSplitter := salTop;
  FEditorSplitter.Top := FEditor.Top + FEditor.Height + 1;
  FEditorSplitter.Control := FEditor;

  FSessionsGrid := TzSqlResultGrid.Create(Self);
  FSessionsGrid.Name := 'Sessioni';
  FSessionsGrid.Parent := Self;
  FSessionsGrid.Top := FEditorSplitter.Top + FEditorSplitter.Height + 1;
  FSessionsGrid.Height := 170;
  FSessionsGrid.Align := alTop;
  FSessionsGrid.SetEditing(False, False, False);
  FSessionsGrid.OnCellDblClick := SessionsCellDblClick;

  FSessionsSplitter := TcxSplitter.Create(Self);
  FSessionsSplitter.Name := 'SplitterSessioni';
  FSessionsSplitter.Parent := Self;
  FSessionsSplitter.AlignSplitter := salTop;
  FSessionsSplitter.Top := FSessionsGrid.Top + FSessionsGrid.Height + 1;
  FSessionsSplitter.Control := FSessionsGrid;

  FResultsGrid := TzSqlResultGrid.Create(Self);
  FResultsGrid.Name := 'Risultati';
  FResultsGrid.Parent := Self;
  FResultsGrid.Align := alClient;
  FResultsGrid.SetEditing(False, False, False);
end;

// ---------------------------------------------------------------------------
// Proprieta'
// ---------------------------------------------------------------------------

procedure TzFbProfilerFrame.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  if not (csDestroying in ComponentState) then
  begin
    FSessionsGrid.Detach;
    FResultsGrid.Detach;
  end;

  if Assigned(FSession) then
    FSession.RemoveFreeNotification(Self);

  FSession := Value;
  FProfiler.Connection := Value;

  if Assigned(FSession) then
    FSession.FreeNotification(Self);

  if csDestroying in ComponentState then
    Exit;

  UpdateEditorMetadata;

  if CanRefresh then
    RefreshSessions;
end;

procedure TzFbProfilerFrame.UpdateEditorMetadata;
begin
  if Assigned(FSession) and Assigned(FSession.Metadata) then
  begin
    FEditor.Metadata := FSession.Metadata;
    FEditor.BuilMetadata;
  end
  else
    FEditor.Metadata := FEmptyMetadata;
end;

procedure TzFbProfilerFrame.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and Assigned(FSession) and (AComponent = FSession) then
  begin
    // il profilatore ha la sua notifica e libera da se' i dataset; il
    // modello dei metadati sparisce con la sessione
    FSession := nil;

    if not (csDestroying in ComponentState) then
    begin
      if Assigned(FSessionsGrid) then
        FSessionsGrid.Detach;

      if Assigned(FResultsGrid) then
        FResultsGrid.Detach;

      if Assigned(FEditor) then
        FEditor.Metadata := FEmptyMetadata;
    end;
  end;
end;

function TzFbProfilerFrame.GetEditorHeight: Integer;
begin
  Result := FEditor.Height;
end;

procedure TzFbProfilerFrame.SetEditorHeight(const Value: Integer);
begin
  if Value >= AltezzaMinima then
    FEditor.Height := Value;
end;

function TzFbProfilerFrame.GetSessionsHeight: Integer;
begin
  Result := FSessionsGrid.Height;
end;

procedure TzFbProfilerFrame.SetSessionsHeight(const Value: Integer);
begin
  if Value >= AltezzaMinima then
    FSessionsGrid.Height := Value;
end;

// ---------------------------------------------------------------------------
// Messaggi
// ---------------------------------------------------------------------------

procedure TzFbProfilerFrame.DoMessage(const Text: string; const IsError: Boolean);
var
  Host: IzFbHost;
begin
  if Assigned(FOnMessage) then
  begin
    FOnMessage(Self, Text);
    Exit;
  end;

  // senza ascoltatore gli errori si mostrano, gli esiti vanno al registro
  // dell'ospite se c'e'
  if IsError then
  begin
    ConfirmOk(Text, TMsgDlgType.mtError);
    Exit;
  end;

  Host := HostOf(Owner);

  if Assigned(Host) then
    Host.Log('Profilatore: ' + Text, llInfo);
end;

// ---------------------------------------------------------------------------
// Sessioni registrate e risultati
// ---------------------------------------------------------------------------

function TzFbProfilerFrame.CanRefresh: Boolean;
begin
  Result := Assigned(FSession) and FSession.Connected and Assigned(FProfiler.Sessions) and not FBusy;
end;

function TzFbProfilerFrame.SessionsOnData: Boolean;
begin
  Result := Assigned(FProfiler.Sessions) and (FSessionsGrid.DataSet = FProfiler.Sessions) and FProfiler.Sessions.Active;
end;

function TzFbProfilerFrame.SelectedProfileId(out ProfileId: Int64): Boolean;
var
  Campo: TField;
begin
  ProfileId := 0;
  Result := False;

  if not SessionsOnData or FProfiler.Sessions.IsEmpty then
    Exit;

  Campo := FProfiler.Sessions.FindField('PROFILE_ID');

  if not Assigned(Campo) or Campo.IsNull then
    Exit;

  ProfileId := Campo.AsLargeInt;
  Result := True;
end;

// Rilegge l'elenco; ProfileIdToSelect diverso da 0 sceglie quella sessione,
// altrimenti resta quella selezionata prima, se c'e' ancora.
function TzFbProfilerFrame.ReadSessions(const ProfileIdToSelect: Int64): Boolean;
var
  DaSelezionare: Int64;
begin
  Result := False;

  if not CanRefresh then
    Exit;

  DaSelezionare := ProfileIdToSelect;

  if DaSelezionare = 0 then
    SelectedProfileId(DaSelezionare);

  FBusy := True;
  try
    FSessionsGrid.Detach;
    FResultsGrid.Detach;

    try
      FProfiler.ReadSessions;

      if DaSelezionare <> 0 then
        FProfiler.Sessions.Locate('PROFILE_ID', DaSelezionare, []);

      FSessionsGrid.Attach(FProfiler.Sessions);
      Result := True;
    except
      on E: Exception do
        DoMessage('Lettura delle sessioni di profilatura non riuscita:' + sLineBreak + E.Message + sLineBreak + sLineBreak + SuggerimentoTabelle, True);
    end;
  finally
    FBusy := False;
  end;
end;

function TzFbProfilerFrame.RefreshSessions: Boolean;
begin
  Result := ReadSessions(0);
end;

function TzFbProfilerFrame.ReadResults(const ProfileId: Int64): Boolean;
begin
  Result := False;

  if not CanRefresh then
    Exit;

  FBusy := True;
  try
    FResultsGrid.Detach;

    try
      FProfiler.ReadResults(ProfileId);
      FResultsGrid.Attach(FProfiler.Results);
      Result := True;
    except
      on E: Exception do
        DoMessage(Format('Lettura dei risultati della sessione %d non riuscita:', [ProfileId]) + sLineBreak + E.Message, True);
    end;
  finally
    FBusy := False;
  end;
end;

function TzFbProfilerFrame.CanShowResults: Boolean;
var
  Valore: Int64;
begin
  Result := CanRefresh and SelectedProfileId(Valore);
end;

function TzFbProfilerFrame.ShowResults: Boolean;
var
  Sessione: Int64;
begin
  Result := False;

  if not CanShowResults or not SelectedProfileId(Sessione) then
    Exit;

  Result := ReadResults(Sessione);
end;

procedure TzFbProfilerFrame.SessionsCellDblClick(Sender: TObject; Column: TcxGridDBColumn; Field: TField);
begin
  ShowResults;
end;

procedure TzFbProfilerFrame.CloseData;
begin
  FSessionsGrid.Detach;
  FResultsGrid.Detach;
  FProfiler.Close;
end;

// ---------------------------------------------------------------------------
// Esecuzione misurata
// ---------------------------------------------------------------------------

function TzFbProfilerFrame.CanExecuteProfiled: Boolean;
begin
  Result := CanRefresh and not FEditor.Empty and not FProfiler.SessionActive;
end;

procedure TzFbProfilerFrame.EditorExecute(Sender: TObject);
begin
  ExecuteProfiled;
end;

function TzFbProfilerFrame.ExecuteProfiled: Boolean;
var
  Esito: TzFbProfilerOutcome;
  Riuscita: Boolean;
begin
  Result := False;

  if not CanExecuteProfiled then
    Exit;

  FEditor.ClearLog;
  Riuscita := False;

  FBusy := True;
  Screen.Cursor := crHourGlass;
  try
    try
      Esito := FProfiler.Execute(FEditor.SQL, FEditor.IsSelect);
      Riuscita := True;
    except
      on E: EzFbProfilerRefused do
        DoMessage(E.Message, True);
      // l'errore dell'istruzione va nel registro dell'editor, con il
      // cursore sulla riga indicata dal server
      on E: Exception do
        FEditor.DisplayException(E);
    end;
  finally
    Screen.Cursor := crDefault;
    FBusy := False;
  end;

  if not Riuscita then
  begin
    // la sessione e' stata chiusa e scaricata anche con l'errore
    RefreshSessions;
    Exit;
  end;

  FEditor.Log.Lines.Add(Format('Profilatura %d completata. Righe lette: %d (%d ms)', [Esito.ProfileId, Esito.Rows, Esito.Milliseconds]));
  DoMessage(Format('Sessione %d registrata.', [Esito.ProfileId]), False);

  if ReadSessions(Esito.ProfileId) then
    ReadResults(Esito.ProfileId);

  Result := True;
end;

// ---------------------------------------------------------------------------
// Eliminazione
// ---------------------------------------------------------------------------

function TzFbProfilerFrame.CanDeleteSession: Boolean;
begin
  Result := CanShowResults;
end;

function TzFbProfilerFrame.DeleteSession: Boolean;
var
  Sessione: Int64;
begin
  Result := False;

  if not CanDeleteSession or not SelectedProfileId(Sessione) then
    Exit;

  if not ConfirmOkCancel(Format('Eliminare la sessione di profilatura %d?', [Sessione]), TMsgDlgType.mtWarning) then
    Exit;

  if FProfiler.ResultsProfileId = Sessione then
    FResultsGrid.Detach;

  FProfiler.DeleteSession(Sessione);
  DoMessage(Format('Sessione %d eliminata.', [Sessione]), False);
  Result := True;

  RefreshSessions;
end;

function TzFbProfilerFrame.CanDeleteAllSessions: Boolean;
begin
  Result := CanRefresh;
end;

function TzFbProfilerFrame.DeleteAllSessions: Boolean;
begin
  Result := False;

  if not CanDeleteAllSessions then
    Exit;

  if not ConfirmOkCancel('Eliminare tutte le sessioni di profilatura registrate?', TMsgDlgType.mtWarning) then
    Exit;

  FSessionsGrid.Detach;
  FResultsGrid.Detach;

  FProfiler.DeleteAllSessions;
  DoMessage('Sessioni di profilatura eliminate.', False);
  Result := True;

  RefreshSessions;
end;

end.
