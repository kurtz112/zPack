// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.CompareFrame;

// Confronto dei metadati fra due database della libreria: lo stesso in
// zFbExpert e poi in GestyTools (fasi 6 e 8 dell'architettura riusabile).
//
//   +--------------------------------------------------------------+
//   | Database da allineare (dettaglio): [ elenco delle sessioni ] |
//   +-------------+------------------------------------------------+
//   | parametri   | script di allineamento (Frame_Editor_SQL)      |
//   | del         | con i collegamenti agli oggetti del master     |
//   | confronto   |                                                |
//   +-------------+------------------------------------------------+
//
// Session e' il MASTER, cioe' il modello di riferimento; DetailSession e' il
// database da allineare, su cui lo script si esegue. Le due sessioni sono
// gia' aperte: il confronto usa i modelli gia' caricati, e ne legge solo i
// testi di procedure, funzioni, viste e trigger (EnsureAllSources). Il
// dettaglio si sceglie fra le altre sessioni del gestore della sessione
// master; l'ospite puo' anche assegnarlo da codice.
//
// Viene da zFbExpert.Child.Comparer (che a sua volta l'aveva da zFbTools):
// la figlia di zFbExpert ne e' ora l'involucro, con i comandi della ribbon.
// Il confronto e' zMetadata.Comparer; il suo registro (OnLog) va nel
// riquadro dei messaggi dell'editor e all'ospite (IzFbHost.Log).
//
// I controlli nascono da codice e non da un .dfm, come TzFbScriptPanel: un
// frame messo inline in un .dfm l'IDE lo riappiattisce, e un pannello creato
// da codice si ospita uguale in una figlia MDI e in una scheda.

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.ExtCtrls,
  cxControls,
  cxContainer,
  cxEdit,
  cxLabel,
  cxTextEdit,
  cxMaskEdit,
  cxDropDownEdit,
  cxVGrid,
  cxOI,
  cxSplitter,
  Frame_Editor_SQL,
  zMetadata,
  zMetadata.Comparer,
  zMetadata.Comparer.Params,
  zFb.Session,
  zFb.SqlLinks,
  zFb.Script.Executor;

type
  TzFbCompareFrame = class(TCustomPanel)
  private
    FSession: TzFbSession;
    FDetailSession: TzFbSession;
    FComparer: TMetadataComparer;
    FEmptyMetadata: TzMetadata;
    FSessionsInList: Integer;

    FTop: TPanel;
    FDetailLabel: TcxLabel;
    FDetailCombo: TcxComboBox;
    FInspector: TcxRTTIInspector;
    FInspectorSplitter: TcxSplitter;
    FEditor: TFrameEditor_Sql;
    FLinks: TzFbSqlLinks;

    FOnCompared: TNotifyEvent;
    FOnExecuted: TNotifyEvent;
    FOnDetailChanged: TNotifyEvent;

    procedure SetSession(const Value: TzFbSession);
    procedure SetDetailSession(const Value: TzFbSession);
    procedure SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
    procedure UpdateEditorMetadata;

    procedure CreateTop;
    procedure CreateInspector;
    procedure CreateEditor;

    procedure DetailComboChange(Sender: TObject);
    procedure DetailComboInitPopup(Sender: TObject);
    function ComboSession: TzFbSession;
    procedure SelectDetailInCombo;

    procedure ComparerLog(Sender: TObject; const Text: string);
    function TableEmpty(const TableName: string): Boolean;

    function GetInspectorWidth: Integer;
    procedure SetInspectorWidth(const Value: Integer);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Rifa' l'elenco dei database di dettaglio: le sessioni del gestore del
    // master, tranne il master. Senza Force solo se il numero di sessioni e'
    // cambiato, per non perdere la scelta dell'utente.
    procedure RefreshDetailList(const Force: Boolean = False);

    // Confronta il master con il dettaglio e mette lo script nell'editor.
    // False, con il motivo nei messaggi dell'editor, se manca una sessione.
    function Compare: Boolean;

    // Sceglie i blocchi del confronto e confronta subito.
    procedure SelectBlocks(const Blocks: TDDLBlocks);

    // Solo chiavi, vincoli e chiavi esterne, come zFbTools: per confrontare
    // l'integrita' referenziale senza il rumore del resto. Confronta subito.
    procedure SelectKeysAndConstraints;

    // Esegue lo script dell'editor sul dettaglio, dopo la conferma
    // dell'utente se Confirm e' True, e poi rilegge i metadati del
    // dettaglio. False se non ha eseguito niente.
    function ExecuteOnDetail(const Confirm: Boolean = True): Boolean;

    // Ridisegna l'ispettore dopo un cambio dei parametri fatto da codice.
    procedure RefreshInspector;

    function CanCompare: Boolean;
    function CanExecute: Boolean;

    property Session: TzFbSession read FSession write SetSession;
    property DetailSession: TzFbSession read FDetailSession write SetDetailSession;
    property Comparer: TMetadataComparer read FComparer;
    property Editor: TFrameEditor_Sql read FEditor;
    property Links: TzFbSqlLinks read FLinks;
    property Inspector: TcxRTTIInspector read FInspector;
    property DetailCombo: TcxComboBox read FDetailCombo;
    property InspectorWidth: Integer read GetInspectorWidth write SetInspectorWidth;

    property OnCompared: TNotifyEvent read FOnCompared write FOnCompared;
    property OnExecuted: TNotifyEvent read FOnExecuted write FOnExecuted;
    property OnDetailChanged: TNotifyEvent read FOnDetailChanged write FOnDetailChanged;
  end;

implementation

uses
  System.UITypes,
  Vcl.Forms,
  dxBar,
  FireDAC.Comp.Client,
  zdx,
  zMsg,
  zFb.Host;

constructor TzFbCompareFrame.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 1000;
  Height := 600;

  FSessionsInList := -1;

  FComparer := TMetadataComparer.Create;
  FComparer.OnLog := ComparerLog;

  // creata prima dell'editor, cosi' il pannello la libera dopo di lui: il
  // frame la guarda ma non la possiede (come in TzFbScriptPanel)
  FEmptyMetadata := TzMetadata.Create(Self);

  // l'ordine di creazione decide l'allineamento: in alto la scelta del
  // dettaglio, a sinistra i parametri, l'editor prende il resto
  CreateTop;
  CreateInspector;
  CreateEditor;

  RefreshInspector;
end;

destructor TzFbCompareFrame.Destroy;
begin
  if Assigned(FInspector) then
    FInspector.InspectedObject := nil;

  Session := nil;
  DetailSession := nil;

  FreeAndNil(FComparer);

  inherited;
end;

procedure TzFbCompareFrame.CreateTop;
begin
  FTop := TPanel.Create(Self);
  FTop.Name := 'pnlDettaglio';
  FTop.Parent := Self;
  FTop.Align := alTop;
  FTop.Height := 32;
  FTop.BevelOuter := bvNone;
  FTop.ShowCaption := False;

  FDetailLabel := TcxLabel.Create(Self);
  FDetailLabel.Name := 'lblDettaglio';
  FDetailLabel.Parent := FTop;
  FDetailLabel.Left := 8;
  FDetailLabel.Top := 7;
  FDetailLabel.Caption := 'Database da allineare (dettaglio):';

  FDetailCombo := TcxComboBox.Create(Self);
  FDetailCombo.Name := 'cbDettaglio';
  FDetailCombo.Parent := FTop;
  FDetailCombo.Left := 216;
  FDetailCombo.Top := 5;
  FDetailCombo.Width := 320;
  FDetailCombo.Properties.DropDownListStyle := lsFixedList;
  FDetailCombo.Properties.OnChange := DetailComboChange;
  // l'elenco si rifa' all'apertura: le sessioni si aprono e chiudono dalla
  // finestra principale mentre il confronto e' aperto
  FDetailCombo.Properties.OnInitPopup := DetailComboInitPopup;
end;

procedure TzFbCompareFrame.CreateInspector;
begin
  FInspector := TcxRTTIInspector.Create(Self);
  FInspector.Name := 'Inspector';
  FInspector.Parent := Self;
  FInspector.Align := alLeft;
  FInspector.Width := 320;
  FInspector.OptionsView.RowHeaderWidth := 220;

  FInspectorSplitter := TcxSplitter.Create(Self);
  FInspectorSplitter.Name := 'SplitterInspector';
  FInspectorSplitter.Parent := Self;
  FInspectorSplitter.Left := FInspector.Left + FInspector.Width + 1;
  FInspectorSplitter.Control := FInspector;
end;

procedure TzFbCompareFrame.CreateEditor;
var
  Pulsante: TdxBarItem;
  Link: TdxBarItemLink;
begin
  FEditor := TFrameEditor_Sql.Create(Self);
  FEditor.Name := 'Editor';
  FEditor.Parent := Self;
  FEditor.Align := alClient;
  FEditor.Readonly := False;
  FEditor.Metadata := FEmptyMetadata;

  // i nomi dello script sono quelli del master: i collegamenti aprono i suoi
  // oggetti. Voce "Apri l'oggetto" in testa al menu, come TzFbScriptPanel
  FLinks := TzFbSqlLinks.Create(Self, FEditor.Editor);
  FLinks.OpenAction.ImageIndex := dx.IndiceIcona('link');

  Pulsante := FEditor.dxBarManager.AddItem(TdxBarButton);
  Pulsante.Action := FLinks.OpenAction;

  Link := FEditor.dxBarPopupMenu.ItemLinks.Insert(0);
  Link.Item := Pulsante;

  if FEditor.dxBarPopupMenu.ItemLinks.Count > 1 then
    FEditor.dxBarPopupMenu.ItemLinks[1].BeginGroup := True;
end;

// ---------------------------------------------------------------------------
// Sessioni
// ---------------------------------------------------------------------------

procedure TzFbCompareFrame.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  if Assigned(FSession) then
  begin
    FSession.Unsubscribe(SessionMetadataChanged);
    // il dettaglio puo' essere la stessa sessione solo per errore: la
    // notifica resta se serve ancora a lui
    if FSession <> FDetailSession then
      FSession.RemoveFreeNotification(Self);
  end;

  FSession := Value;

  if Assigned(FLinks) then
    FLinks.Session := Value;

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);
    FSession.Subscribe(SessionMetadataChanged);
  end;

  // il dettaglio non puo' essere il master
  if Assigned(FDetailSession) and (FDetailSession = FSession) then
    DetailSession := nil;

  UpdateEditorMetadata;

  if not (csDestroying in ComponentState) then
    RefreshDetailList(True);
end;

procedure TzFbCompareFrame.SetDetailSession(const Value: TzFbSession);
begin
  if FDetailSession = Value then
    Exit;

  if Assigned(FDetailSession) and (FDetailSession <> FSession) then
    FDetailSession.RemoveFreeNotification(Self);

  FDetailSession := Value;

  if Assigned(FDetailSession) then
    FDetailSession.FreeNotification(Self);

  if not (csDestroying in ComponentState) then
  begin
    SelectDetailInCombo;

    if Assigned(FOnDetailChanged) then
      FOnDetailChanged(Self);
  end;
end;

procedure TzFbCompareFrame.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if Operation <> opRemove then
    Exit;

  // la sessione si sta liberando: niente Unsubscribe, la sua lista sta per
  // sparire con lei
  if Assigned(FSession) and (AComponent = FSession) then
  begin
    FSession := nil;

    if Assigned(FLinks) then
      FLinks.Session := nil;

    if Assigned(FEditor) then
      FEditor.Metadata := FEmptyMetadata;
  end;

  if Assigned(FDetailSession) and (AComponent = FDetailSession) then
  begin
    FDetailSession := nil;
    // l'elenco contiene ancora la sessione che sparisce: va rifatto
    FSessionsInList := -1;

    if Assigned(FDetailCombo) and not (csDestroying in ComponentState) then
      FDetailCombo.ItemIndex := -1;
  end;
end;

procedure TzFbCompareFrame.SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
begin
  UpdateEditorMetadata;
end;

procedure TzFbCompareFrame.UpdateEditorMetadata;
begin
  if not Assigned(FEditor) then
    Exit;

  if Assigned(FSession) and Assigned(FSession.Metadata) then
  begin
    // il completamento automatico dell'editor legge da qui
    FEditor.Metadata := FSession.Metadata;
    FEditor.BuilMetadata;
  end
  else
    FEditor.Metadata := FEmptyMetadata;
end;

// ---------------------------------------------------------------------------
// Scelta del dettaglio
// ---------------------------------------------------------------------------

procedure TzFbCompareFrame.RefreshDetailList(const Force: Boolean);
var
  Indice: Integer;
  Altra: TzFbSession;
begin
  if not Assigned(FSession) or not Assigned(FSession.Manager) then
  begin
    FDetailCombo.Properties.Items.Clear;
    FSessionsInList := -1;
    Exit;
  end;

  if not Force and (FSessionsInList = FSession.Manager.Count) then
    Exit;

  FSessionsInList := FSession.Manager.Count;

  FDetailCombo.Properties.BeginUpdate;
  try
    FDetailCombo.Properties.Items.Clear;

    for Indice := 0 to FSession.Manager.Count - 1 do
    begin
      Altra := FSession.Manager[Indice];

      if Altra = FSession then
        Continue;

      FDetailCombo.Properties.Items.AddObject(Altra.Caption, Altra);
    end;
  finally
    FDetailCombo.Properties.EndUpdate;
  end;

  // la scelta di prima resta se quella sessione e' ancora aperta
  SelectDetailInCombo;
end;

procedure TzFbCompareFrame.SelectDetailInCombo;
var
  Indice: Integer;
begin
  Indice := -1;

  if Assigned(FDetailSession) then
    Indice := FDetailCombo.Properties.Items.IndexOfObject(FDetailSession);

  // senza avvisi: DetailComboChange rimetterebbe la stessa sessione
  FDetailCombo.Properties.OnChange := nil;
  try
    FDetailCombo.ItemIndex := Indice;
  finally
    FDetailCombo.Properties.OnChange := DetailComboChange;
  end;
end;

function TzFbCompareFrame.ComboSession: TzFbSession;
var
  Indice: Integer;
begin
  Result := nil;

  Indice := FDetailCombo.ItemIndex;

  if (Indice >= 0) and (Indice < FDetailCombo.Properties.Items.Count) then
    Result := TzFbSession(FDetailCombo.Properties.Items.Objects[Indice]);
end;

procedure TzFbCompareFrame.DetailComboChange(Sender: TObject);
begin
  DetailSession := ComboSession;
end;

procedure TzFbCompareFrame.DetailComboInitPopup(Sender: TObject);
begin
  RefreshDetailList;
end;

// ---------------------------------------------------------------------------
// Confronto
// ---------------------------------------------------------------------------

procedure TzFbCompareFrame.ComparerLog(Sender: TObject; const Text: string);
var
  Host: IzFbHost;
begin
  FEditor.Log.Lines.Add(Text);

  Host := HostOf(Owner);

  if Assigned(Host) then
    Host.Log('Confronto: ' + Text, llInfo);
end;

function TzFbCompareFrame.TableEmpty(const TableName: string): Boolean;
var
  Query: TFDQuery;
begin
  Result := True;

  if not Assigned(FDetailSession) or not FDetailSession.Connected then
    Exit;

  // il confronto lo chiede prima di aggiungere una colonna NOT NULL: su una
  // tabella gia' popolata l'istruzione fallirebbe, e va generata in due passi
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FDetailSession.Database;
    Query.Transaction := FDetailSession.ReadTransaction;
    Query.SQL.Text := 'SELECT FIRST 1 1 AS PRESENTE FROM ' + TableName;

    try
      Query.Open;
      Result := Query.IsEmpty;
      Query.Close;
    except
      // tabella non ancora esistente nel dettaglio: per il confronto
      // equivale a vuota
      Result := True;
    end;
  finally
    FreeAndNil(Query);
  end;
end;

function TzFbCompareFrame.CanCompare: Boolean;
begin
  Result := Assigned(FSession) and FSession.Connected and Assigned(FDetailSession) and FDetailSession.Connected;
end;

function TzFbCompareFrame.CanExecute: Boolean;
begin
  Result := CanCompare and not FEditor.Empty and not FDetailSession.ScriptExecutor.InEsecuzione;
end;

function TzFbCompareFrame.Compare: Boolean;
var
  Cursore: TCursor;
begin
  Result := False;

  FEditor.ClearLog;

  if not Assigned(FSession) or not FSession.Connected then
  begin
    FEditor.Log.Lines.Add('Il database master non e'' collegato.');
    Exit;
  end;

  if not Assigned(FDetailSession) or not FDetailSession.Connected then
  begin
    FEditor.Log.Lines.Add('Scegliere il database da allineare (dettaglio): deve essere gia'' collegato.');
    Exit;
  end;

  Cursore := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    if not FSession.Metadata.Loaded then
      FSession.LoadMetadata;

    if not FDetailSession.Metadata.Loaded then
      FDetailSession.LoadMetadata;

    // il confronto lavora sul modello intero, compreso il testo di
    // procedure, funzioni, viste e trigger, che la sessione legge solo
    // quando serve
    FSession.EnsureAllSources;
    FDetailSession.EnsureAllSources;

    FComparer.Compare(FSession.Metadata, FDetailSession.Metadata, TableEmpty);

    FEditor.SQL := FComparer.Script.Text;
  finally
    Screen.Cursor := Cursore;
  end;

  Result := True;

  if Assigned(FOnCompared) then
    FOnCompared(Self);
end;

procedure TzFbCompareFrame.SelectBlocks(const Blocks: TDDLBlocks);
begin
  FComparer.CompareParams.Select(Blocks);

  RefreshInspector;

  Compare;
end;

procedure TzFbCompareFrame.SelectKeysAndConstraints;
begin
  FComparer.CompareParams.Select([]);

  FComparer.CompareParams.Add.TableConstraints := True;
  FComparer.CompareParams.Alter.TableConstraints := True;
  FComparer.CompareParams.Alter.TableFK := True;
  FComparer.CompareParams.Drop.TableConstraints := True;

  RefreshInspector;

  Compare;
end;

procedure TzFbCompareFrame.RefreshInspector;
begin
  // l'ispettore va staccato e riattaccato: cambiare i valori sotto di lui
  // non aggiorna le righe gia' disegnate
  FInspector.InspectedObject := nil;
  FInspector.InspectedObject := FComparer.CompareParams;
  FInspector.FullExpand;
end;

// ---------------------------------------------------------------------------
// Esecuzione dello script
// ---------------------------------------------------------------------------

function TzFbCompareFrame.ExecuteOnDetail(const Confirm: Boolean): Boolean;
var
  Esito: TzFbEsitoEsecuzione;
  Cursore: TCursor;
begin
  Result := False;

  if not CanExecute then
    Exit;

  if Confirm then
    if not ConfirmOkCancel('Eseguire lo script di allineamento su ' + FDetailSession.Caption + '?' + sLineBreak + 'Le modifiche ai metadati non sono annullabili.', TMsgDlgType.mtWarning) then
      Exit;

  FEditor.ClearLog;

  // lo script si esegue sul DETTAGLIO, che e' il database da allineare, non
  // sul master
  Cursore := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    // AUTODDL attivo, come in IBExpert: ogni oggetto creato si conferma e le
    // istruzioni successive lo vedono; al primo errore ci si ferma, e resta
    // quello che era gia' confermato
    Esito := FDetailSession.ScriptExecutor.EseguiTesto(FEditor.SQL, '', 1, TzFbImpostazioniEsecuzione.Predefinite);
  finally
    Screen.Cursor := Cursore;
  end;

  FEditor.Log.Lines.Add(Format('Istruzioni eseguite: %d - errori: %d (%d ms)', [Esito.Eseguite, Esito.Errori, Esito.Millisecondi]));

  if Esito.Errori > 0 then
    FEditor.Log.Lines.Add(Format('Primo errore alla riga %d: %s', [Esito.RigaErrore, Esito.TestoErrore]));

  // i metadati del dettaglio non sono piu' quelli letti prima
  FDetailSession.RefreshMetadata;

  Result := True;

  if Assigned(FOnExecuted) then
    FOnExecuted(Self);
end;

// ---------------------------------------------------------------------------
// Stato
// ---------------------------------------------------------------------------

function TzFbCompareFrame.GetInspectorWidth: Integer;
begin
  Result := FInspector.Width;
end;

procedure TzFbCompareFrame.SetInspectorWidth(const Value: Integer);
begin
  if Value > 50 then
    FInspector.Width := Value;
end;

end.
