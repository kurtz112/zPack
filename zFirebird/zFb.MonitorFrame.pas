// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.MonitorFrame;

// Monitoraggio di un database della libreria: schede delle viste MON$ sopra
// una griglia, aggiornamento a mano o a intervalli, interruzione di
// un'istruzione e chiusura di un collegamento con conferma. Lo stesso in
// zFbExpert (finestra Monitor e utenti collegati di Amministrazione) e poi in
// GestyTools, Gesty e WT al posto dei loro monitor (fasi 6c e 8
// dell'architettura riusabile).
//
//   +---------------------------------------------------------------+
//   | Connessioni | Transazioni | Istruzioni | ...   (Viste)         |
//   +---------------------------------------------------------------+
//   | griglia della vista (Griglia)                                 |
//   +---------------------------------------------------------------+
//
// Il lavoro lo fa TzFbMonitor di zFb.Monitor; qui ci sono le schede, la
// griglia, il temporizzatore e le conferme. Views sceglie le viste mostrate:
// con una sola vista e ShowTabs falso il frame e' una griglia sola, come
// quella degli utenti collegati di Amministrazione.
//
// Rileggendo la stessa vista la griglia resta agganciata al dataset: colonne,
// larghezze, ordinamento e filtri restano, e la riga selezionata si ritrova
// con la chiave della vista. Cambiando vista le colonne si rifanno.
//
// Se l'ospite scollega la sessione (operazioni di Amministrazione) chiama
// prima CloseData e alla fine Refresh. A database scollegato il
// temporizzatore salta il giro senza errori.
//
// I controlli nascono da codice e non da un .dfm, come TzFbCompareFrame e
// TzFbBackupFrame.

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.ExtCtrls,
  cxControls,
  cxPC,
  zFb.Session,
  zFb.Monitor,
  zFb.ResultGrid;

type
  TzFbMonitorFrame = class(TCustomPanel)
  private
    FSession: TzFbSession;
    FMonitor: TzFbMonitor;
    FTabs: TcxTabControl;
    FGrid: TzSqlResultGrid;
    FTimer: TTimer;
    FViews: TzFbMonitorViews;
    FTabViews: TArray<TzFbMonitorView>;
    FView: TzFbMonitorView;
    FShowTabs: Boolean;
    FUpdatingTabs: Boolean;
    FBusy: Boolean;
    FOnMessage: TzFbMonitorMessageEvent;
    FOnRefreshed: TNotifyEvent;

    procedure CreateControls;
    procedure RebuildTabs;
    procedure UpdateTabsVisible;
    procedure TabsChange(Sender: TObject);
    procedure TimerTick(Sender: TObject);

    procedure SetSession(const Value: TzFbSession);
    procedure SetViews(const Value: TzFbMonitorViews);
    procedure SetView(const Value: TzFbMonitorView);
    procedure SetShowTabs(const Value: Boolean);
    function GetAutoRefresh: Boolean;
    procedure SetAutoRefresh(const Value: Boolean);
    function GetInterval: Integer;
    procedure SetInterval(const Value: Integer);
    function GetUserAttachmentsOnly: Boolean;
    procedure SetUserAttachmentsOnly(const Value: Boolean);

    function GridOnData: Boolean;
    function SelectedInteger(const FieldName: string; out Value: Int64): Boolean;
    function IsCurrentAttachmentRow: Boolean;
    procedure DoMessage(const Text: string; const IsError: Boolean);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Rilegge la vista corrente. False se non ha letto (manca la sessione,
    // database scollegato, errore del server): l'errore va all'ospite con
    // OnMessage, o in una finestra di messaggio se OnMessage manca, e ferma
    // l'aggiornamento automatico.
    function Refresh: Boolean;
    // Stacca la griglia e chiude la lettura: prima di uno scollegamento.
    procedure CloseData;

    function CanRefresh: Boolean;

    // Riga selezionata della vista corrente.
    function SelectedAttachmentId(out AttachmentId: Int64): Boolean;
    function SelectedStatementId(out StatementId: Int64): Boolean;

    // Comandi di servizio sulla riga selezionata, con conferma. False se non
    // e' stato fatto niente (annullato, rifiutato, niente selezionato); gli
    // errori del server risalgono.
    function CanCancelStatement: Boolean;
    function CancelStatement: Boolean;
    function CanCloseAttachment: Boolean;
    function CloseAttachment: Boolean;

    property Session: TzFbSession read FSession write SetSession;
    property Monitor: TzFbMonitor read FMonitor;
    property Grid: TzSqlResultGrid read FGrid;
    property Tabs: TcxTabControl read FTabs;
    property Busy: Boolean read FBusy;

    property Views: TzFbMonitorViews read FViews write SetViews;
    property View: TzFbMonitorView read FView write SetView;
    property ShowTabs: Boolean read FShowTabs write SetShowTabs;
    property AutoRefresh: Boolean read GetAutoRefresh write SetAutoRefresh;
    // millisecondi fra due letture automatiche
    property Interval: Integer read GetInterval write SetInterval;
    property UserAttachmentsOnly: Boolean read GetUserAttachmentsOnly write SetUserAttachmentsOnly;

    property OnMessage: TzFbMonitorMessageEvent read FOnMessage write FOnMessage;
    property OnRefreshed: TNotifyEvent read FOnRefreshed write FOnRefreshed;
  end;

implementation

uses
  System.UITypes,
  System.Variants,
  Data.DB,
  Vcl.Forms,
  zMsg,
  zFb.Host;

const
  IntervalloPredefinito = 3000;
  IntervalloMinimo = 500;

// ---------------------------------------------------------------------------
// Costruzione
// ---------------------------------------------------------------------------

constructor TzFbMonitorFrame.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 900;
  Height := 500;

  FViews := AllMonitorViews;
  FView := mvAttachments;
  FShowTabs := True;

  FMonitor := TzFbMonitor.Create(Self);

  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := IntervalloPredefinito;
  FTimer.OnTimer := TimerTick;

  CreateControls;
  RebuildTabs;
end;

destructor TzFbMonitorFrame.Destroy;
begin
  FTimer.Enabled := False;
  Session := nil;

  inherited;
end;

procedure TzFbMonitorFrame.CreateControls;
begin
  // l'ordine di creazione decide l'allineamento: le schede in alto, la
  // griglia prende il resto
  FTabs := TcxTabControl.Create(Self);
  FTabs.Name := 'Viste';
  FTabs.Parent := Self;
  FTabs.Align := alTop;
  FTabs.Height := 24;
  FTabs.OnChange := TabsChange;

  FGrid := TzSqlResultGrid.Create(Self);
  FGrid.Name := 'Griglia';
  FGrid.Parent := Self;
  FGrid.Align := alClient;
  // le tabelle MON$ non si modificano: i comandi di servizio sono metodi
  FGrid.SetEditing(False, False, False);
end;

procedure TzFbMonitorFrame.RebuildTabs;
var
  Vista: TzFbMonitorView;
  Indice: Integer;
begin
  FUpdatingTabs := True;
  try
    FTabs.Tabs.BeginUpdate;
    try
      FTabs.Tabs.Clear;
      FTabViews := nil;

      for Vista := Low(TzFbMonitorView) to High(TzFbMonitorView) do
        if Vista in FViews then
        begin
          FTabs.Tabs.Add(TzFbMonitor.CaptionOf(Vista));
          FTabViews := FTabViews + [Vista];
        end;
    finally
      FTabs.Tabs.EndUpdate;
    end;

    if Length(FTabViews) = 0 then
      Exit;

    // la vista corrente resta se e' ancora fra quelle mostrate
    if not (FView in FViews) then
      FView := FTabViews[0];

    for Indice := 0 to High(FTabViews) do
      if FTabViews[Indice] = FView then
        FTabs.TabIndex := Indice;
  finally
    FUpdatingTabs := False;
  end;

  UpdateTabsVisible;
end;

procedure TzFbMonitorFrame.UpdateTabsVisible;
begin
  FTabs.Visible := FShowTabs and (Length(FTabViews) > 1);
end;

procedure TzFbMonitorFrame.TabsChange(Sender: TObject);
begin
  if FUpdatingTabs then
    Exit;

  if (FTabs.TabIndex < 0) or (FTabs.TabIndex > High(FTabViews)) then
    Exit;

  FView := FTabViews[FTabs.TabIndex];
  Refresh;
end;

// ---------------------------------------------------------------------------
// Proprieta'
// ---------------------------------------------------------------------------

procedure TzFbMonitorFrame.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  if not (csDestroying in ComponentState) then
    FGrid.Detach;

  if Assigned(FSession) then
    FSession.RemoveFreeNotification(Self);

  FSession := Value;
  FMonitor.Connection := Value;

  if Assigned(FSession) then
    FSession.FreeNotification(Self);

  if csDestroying in ComponentState then
    Exit;

  if CanRefresh then
    Refresh;
end;

procedure TzFbMonitorFrame.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and Assigned(FSession) and (AComponent = FSession) then
  begin
    // il monitor ha la sua notifica e libera da se' il dataset
    FSession := nil;

    if Assigned(FGrid) and not (csDestroying in ComponentState) then
      FGrid.Detach;
  end;
end;

procedure TzFbMonitorFrame.SetViews(const Value: TzFbMonitorViews);
begin
  if (FViews = Value) or (Value = []) then
    Exit;

  FViews := Value;

  RebuildTabs;

  if CanRefresh then
    Refresh;
end;

procedure TzFbMonitorFrame.SetView(const Value: TzFbMonitorView);
var
  Indice: Integer;
begin
  if not (Value in FViews) then
    Exit;

  if FView = Value then
    Exit;

  FView := Value;

  FUpdatingTabs := True;
  try
    for Indice := 0 to High(FTabViews) do
      if FTabViews[Indice] = Value then
        FTabs.TabIndex := Indice;
  finally
    FUpdatingTabs := False;
  end;

  if CanRefresh then
    Refresh;
end;

procedure TzFbMonitorFrame.SetShowTabs(const Value: Boolean);
begin
  FShowTabs := Value;

  UpdateTabsVisible;
end;

function TzFbMonitorFrame.GetAutoRefresh: Boolean;
begin
  Result := FTimer.Enabled;
end;

procedure TzFbMonitorFrame.SetAutoRefresh(const Value: Boolean);
begin
  FTimer.Enabled := Value;
end;

function TzFbMonitorFrame.GetInterval: Integer;
begin
  Result := FTimer.Interval;
end;

procedure TzFbMonitorFrame.SetInterval(const Value: Integer);
begin
  if Value < IntervalloMinimo then
    FTimer.Interval := IntervalloMinimo
  else
    FTimer.Interval := Value;
end;

function TzFbMonitorFrame.GetUserAttachmentsOnly: Boolean;
begin
  Result := FMonitor.UserAttachmentsOnly;
end;

procedure TzFbMonitorFrame.SetUserAttachmentsOnly(const Value: Boolean);
begin
  if FMonitor.UserAttachmentsOnly = Value then
    Exit;

  FMonitor.UserAttachmentsOnly := Value;

  if CanRefresh then
    Refresh;
end;

// ---------------------------------------------------------------------------
// Lettura
// ---------------------------------------------------------------------------

function TzFbMonitorFrame.CanRefresh: Boolean;
begin
  Result := Assigned(FSession) and FSession.Connected and Assigned(FMonitor.DataSet) and not FBusy;
end;

function TzFbMonitorFrame.GridOnData: Boolean;
begin
  Result := Assigned(FMonitor.DataSet) and (FGrid.DataSet = FMonitor.DataSet) and FMonitor.DataSet.Active;
end;

function TzFbMonitorFrame.Refresh: Boolean;
var
  StessaVista: Boolean;
  Chiavi: string;
  ValoriChiave: Variant;
begin
  Result := False;

  if not CanRefresh then
    Exit;

  FBusy := True;
  try
    StessaVista := GridOnData and (FMonitor.View = FView);
    Chiavi := TzFbMonitor.KeyFieldsOf(FView);
    ValoriChiave := Null;

    // la riga selezionata si ritrova dopo la rilettura con la chiave della
    // vista, perche' l'ordine delle righe puo' cambiare (letture e scritture)
    if StessaVista and (Chiavi <> '') and not FMonitor.DataSet.IsEmpty then
      ValoriChiave := FMonitor.DataSet.FieldValues[Chiavi];

    // un'altra vista ha altre colonne: la griglia si stacca e si rifa'
    if not StessaVista then
      FGrid.Detach;

    try
      FMonitor.Read(FView);

      if StessaVista then
      begin
        if not VarIsNull(ValoriChiave) then
          FMonitor.DataSet.Locate(Chiavi, ValoriChiave, []);
      end
      else
        FGrid.Attach(FMonitor.DataSet);

      Result := True;
    except
      on E: Exception do
      begin
        FTimer.Enabled := False;
        FGrid.Detach;
        DoMessage('Lettura del monitoraggio non riuscita: ' + E.Message, True);
      end;
    end;
  finally
    FBusy := False;
  end;

  if Result and Assigned(FOnRefreshed) then
    FOnRefreshed(Self);
end;

procedure TzFbMonitorFrame.CloseData;
begin
  FGrid.Detach;
  FMonitor.Close;
end;

procedure TzFbMonitorFrame.TimerTick(Sender: TObject);
begin
  // a database scollegato (Amministrazione lo scollega per le sue
  // operazioni) o con il frame nascosto il giro si salta
  if not CanRefresh or not Showing then
    Exit;

  Refresh;
end;

procedure TzFbMonitorFrame.DoMessage(const Text: string; const IsError: Boolean);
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
    Host.Log('Monitor: ' + Text, llInfo);
end;

// ---------------------------------------------------------------------------
// Riga selezionata
// ---------------------------------------------------------------------------

function TzFbMonitorFrame.SelectedInteger(const FieldName: string; out Value: Int64): Boolean;
var
  Campo: TField;
begin
  Value := 0;
  Result := False;

  if not GridOnData or FMonitor.DataSet.IsEmpty then
    Exit;

  Campo := FMonitor.DataSet.FindField(FieldName);

  if not Assigned(Campo) or Campo.IsNull then
    Exit;

  Value := Campo.AsLargeInt;
  Result := True;
end;

function TzFbMonitorFrame.IsCurrentAttachmentRow: Boolean;
var
  Valore: Int64;
begin
  Result := SelectedInteger(MonitorCurrentAttachmentField, Valore) and (Valore = 1);
end;

function TzFbMonitorFrame.SelectedAttachmentId(out AttachmentId: Int64): Boolean;
begin
  Result := SelectedInteger('MON$ATTACHMENT_ID', AttachmentId);
end;

function TzFbMonitorFrame.SelectedStatementId(out StatementId: Int64): Boolean;
begin
  Result := SelectedInteger('MON$STATEMENT_ID', StatementId);
end;

// ---------------------------------------------------------------------------
// Comandi di servizio
// ---------------------------------------------------------------------------

function TzFbMonitorFrame.CanCancelStatement: Boolean;
var
  Valore: Int64;
begin
  Result := CanRefresh and (FMonitor.View = mvStatements) and SelectedStatementId(Valore);
end;

function TzFbMonitorFrame.CancelStatement: Boolean;
var
  Istruzione: Int64;
begin
  Result := False;

  if not CanCancelStatement or not SelectedStatementId(Istruzione) then
    Exit;

  if not ConfirmOkCancel(Format('Interrompere l''istruzione %d?', [Istruzione]), TMsgDlgType.mtWarning) then
    Exit;

  FMonitor.CancelStatement(Istruzione);
  DoMessage(Format('Istruzione %d interrotta.', [Istruzione]), False);
  Result := True;

  Refresh;
end;

function TzFbMonitorFrame.CanCloseAttachment: Boolean;
var
  Valore: Int64;
  Sistema: Int64;
begin
  // solo dove la riga e' un collegamento, non quello della sessione e non uno
  // di sistema (cache, garbage collector, sweep: il server non li chiude)
  Result := CanRefresh and (FMonitor.View in [mvAttachments, mvInputOutput]) and SelectedAttachmentId(Valore) and not IsCurrentAttachmentRow;

  if Result and SelectedInteger('MON$SYSTEM_FLAG', Sistema) then
    Result := Sistema = 0;
end;

function TzFbMonitorFrame.CloseAttachment: Boolean;
var
  Collegamento: Int64;
begin
  Result := False;

  if not CanCloseAttachment or not SelectedAttachmentId(Collegamento) then
    Exit;

  if not ConfirmOkCancel(Format('Chiudere la connessione %d?' + sLineBreak + 'Il lavoro non confermato dell''utente collegato viene perso.', [Collegamento]),
    TMsgDlgType.mtWarning) then
    Exit;

  try
    FMonitor.CloseAttachment(Collegamento);
  except
    on E: EzFbMonitorRefused do
    begin
      DoMessage(E.Message, True);
      Exit;
    end;
  end;

  DoMessage(Format('Connessione %d chiusa.', [Collegamento]), False);
  Result := True;

  Refresh;
end;

end.
