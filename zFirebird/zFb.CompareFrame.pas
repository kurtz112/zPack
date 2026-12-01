// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-27
// ---------------------------------------------------------------------------
unit zFb.CompareFrame;

// Confronto dei metadati fra due database della libreria: lo stesso in
// zFbExpert e poi in GestyTools (fasi 6 e 8 dell'architettura riusabile).
//
//   +--------------------------------------------------------------+
//   | Database di riferimento (master): [ database del registro ]   |
//   +-------------+------------------------------------------------+
//   | parametri   | script di allineamento (Frame_Editor_SQL)      |
//   | del         | con i collegamenti agli oggetti del master     |
//   | confronto   |                                                |
//   +-------------+------------------------------------------------+
//
// Session è il database da cui si apre il confronto, cioè il DETTAGLIO da
// allineare, su cui lo script si esegue; MasterSession è il modello di
// riferimento (rilascio 005: prima i ruoli erano invertiti). Il confronto
// usa i modelli già caricati, e ne legge solo i testi di procedure,
// funzioni, viste e trigger (EnsureAllSources). Il master si sceglie nella
// tendina; l'ospite può anche assegnarlo da codice.
//
// Viene da zFbExpert.Child.Comparer (che a sua volta l'aveva da zFbTools):
// la figlia di zFbExpert ne è ora l'involucro, con i comandi della ribbon.
// Il confronto è zMetadata.Comparer; il suo registro (OnLog) va nel
// riquadro dei messaggi dell'editor e all'ospite (IzFbHost.Log).
//
// Modifica (2026-11-26, compare completo fase 4): prima del confronto dice
// al Comparer se le eccezioni sono state lette su tutti e due i database
// (ExceptionsAvailable), cosi' con un META vecchio il blocco delle eccezioni
// scrive un avviso invece di ricrearle.
//
// Modifica (2026-11-26, compare completo fase 6): legge le dipendenze del
// dettaglio (EnsureDependencies, META 3.1.0) e dice al Comparer se ci sono
// (DependenciesAvailable): servono a svuotare e rimettere gli oggetti che
// usano quelli da modificare. Bastano quelle del dettaglio, che e' il
// database su cui lo script gira.
//
// Modifica (2026-11-17, rilascio 043): quando la sessione di dettaglio si
// chiude (Scollega, eliminazione della registrazione) il confronto torna a
// uno stato coerente: niente dettaglio scelto, script di allineamento tolto
// (descriveva un database che non c'è più) e una riga nei messaggi che dice
// perché. Prima lo script restava nell'editor come se valesse ancora. Se si
// chiude il master la finestra che ospita il frame si chiude con lui.
//
// Modifica (2026-11-26, dialoghi e confronto): l'elenco dei dettagli non è
// più fatto delle sole sessioni già collegate, ma di tutti i database del
// registro del gestore, tranne il master; con un solo database collegato la
// tendina restava vuota e sembrava spenta. Il database scelto e non ancora
// collegato si collega qui: tramite l'ospite (IzFbSessionOpener di zFb.Host,
// che chiede la password e legge i metadati come Collega), oppure, senza
// ospite, direttamente con il gestore. Se il collegamento non riesce o
// l'utente rinuncia, la scelta torna al dettaglio di prima. Senza registro
// (gestore creato senza) l'elenco resta quello delle sessioni. L'etichetta
// è trasparente: con lo sfondo proprio lo skin scuro la disegnava come un
// riquadro bianco con il testo chiaro, illeggibile.
//
// Modifica (2026-11-26, rilascio 003): il dettaglio scelto si collega dopo
// la chiusura della tendina (avviso WM_ZFB_APRI_DETTAGLIO alla finestra del
// frame), non dentro OnChange: la lettura dei metadati partiva con la
// tendina ancora aperta sopra la finestra. I parametri del confronto non
// stanno più in un TcxRTTIInspector, le cui tendine True/False non si
// aprivano nella figlia MDI di zFbExpert (causa non trovata nel sorgente di
// cxOI), ma in un TcxVerticalGrid con una casella di spunta per ogni
// proprietà booleana di TCompareParams, letta e scritta con la RTTI
// (BuildParamRows, ParamValueChanged): niente tendina da aprire, un clic
// cambia il valore.
//
// Modifica (2026-11-26, rilascio 004): come in zFbTools, la griglia dei
// parametri ha il menu contestuale (confronta, esegui, seleziona e
// deseleziona tutto, create, alter, drop, chiavi e vincoli) e ogni casella
// cambiata rifà il confronto poco dopo (FCompareTimer, 800 ms dall'ultima),
// se i due database sono collegati: prima la spunta non produceva niente
// finché non si premeva Confronta.
//
// Modifica (2026-11-26, rilascio 005): ruoli invertiti, come chiesto
// dall'utente: il database aperto è il dettaglio e nella tendina si sceglie
// il master. Se la registrazione del database indica un master di confronto
// (zFb.Registry.CompareMasterOf) la tendina lo preimposta e lo collega
// all'apertura (FPresetTimer, a finestra mostrata). Il menu ha anche le due
// voci di zFbTools che mancavano: Rileggi metadati (i due database, poi il
// confronto) e Ricrea procedure, viste, funzioni e trigger, che scrive in una
// cartella i file numerati con un blocco ciascuno (ExportRecreateScripts).
//
// I controlli nascono da codice e non da un .dfm, come TzFbScriptPanel: un
// frame messo inline in un .dfm l'IDE lo riappiattisce, e un pannello creato
// da codice si ospita uguale in una figlia MDI e in una scheda.

interface

uses
  Winapi.Windows,
  Winapi.Messages,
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
  cxCheckBox,
  System.Generics.Collections,
  cxSplitter,
  Frame_Editor_SQL,
  zMetadata,
  zMetadata.Comparer,
  zMetadata.Comparer.Params,
  zFb.Registry,
  zFb.Session,
  zFb.SqlLinks,
  zFb.Script.Executor,
  zFb.VerticalGridFit,
  dxBar;

const
  // avviso con cui il frame collega il master scelto dopo la chiusura
  // della tendina (rilascio 003)
  WM_ZFB_APRI_MASTER = WM_APP + 351;

type
  // proprietà booleana di un parametro del confronto (Add.Tables, ...)
  TzFbCompareParamBinding = record
    Instance: TObject;
    PropName: string;
  end;

  TzFbCompareFrame = class(TCustomPanel)
  private
    // il database aperto, da allineare (dettaglio)
    FSession: TzFbSession;
    // il database di riferimento scelto nella tendina
    FMasterSession: TzFbSession;
    // didascalia del master, per dire quale si è chiuso quando la
    // sessione è già mezza distrutta (rilascio 043)
    FMasterCaption: string;
    // master indicato dalla registrazione, collegato a finestra mostrata
    FPresetMaster: TzFbDatabaseRegistration;
    FPresetTimer: TTimer;
    FComparer: TMetadataComparer;
    FEmptyMetadata: TzMetadata;
    // impronta dell'elenco dei dettagli (registrazioni e sessioni collegate):
    // l'elenco si rifà solo quando cambia, per non perdere la scelta
    FListKey: string;
    // collegamento del dettaglio in corso: la tendina non si rifà nel mezzo
    FOpeningMaster: Boolean;
    // database scelto nella tendina, collegato dopo la sua chiusura
    // (WMApriMaster, rilascio 003)
    FPendingMaster: TzFbDatabaseRegistration;

    FTop: TPanel;
    FMasterLabel: TcxLabel;
    FMasterCombo: TcxComboBox;
    // parametri del confronto: griglia con una casella per ogni proprietà
    // booleana di TCompareParams (rilascio 003, prima TcxRTTIInspector)
    FInspector: TcxVerticalGrid;
    // riga della griglia -> oggetto e proprietà di TCompareParams
    FParamRows: TDictionary<TcxCustomRow, TzFbCompareParamBinding>;
    // menu contestuale dei parametri e voci da accendere all'apertura
    FInspectorMenu: TdxBarPopupMenu;
    FMenuCompare: TdxBarButton;
    FMenuExecute: TdxBarButton;
    FMenuReload: TdxBarButton;
    FMenuRecreate: TdxBarButton;
    FMenuBlocks: TList<TdxBarButton>;
    // confronto rifatto poco dopo un cambio dei parametri
    FCompareTimer: TTimer;
    // intestazioni dell'ispettore sulla didascalia più lunga (rilascio 036)
    FInspectorLayout: TzFbVerticalGridLayout;
    FInspectorSplitter: TcxSplitter;
    FEditor: TFrameEditor_Sql;
    FLinks: TzFbSqlLinks;

    FOnCompared: TNotifyEvent;
    FOnExecuted: TNotifyEvent;
    FOnMasterChanged: TNotifyEvent;

    procedure SetSession(const Value: TzFbSession);
    procedure SetMasterSession(const Value: TzFbSession);
    procedure PresetMaster;
    procedure PresetTimerTimer(Sender: TObject);
    procedure MenuReloadClick(Sender: TObject);
    procedure MenuRecreateClick(Sender: TObject);
    procedure RunComparer;
    procedure SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
    procedure UpdateEditorMetadata;

    procedure CreateTop;
    procedure CreateInspector;
    procedure BuildParamRows;
    procedure ParamValueChanged(Sender: TObject);
    procedure CreateEditor;
    // menu contestuale dei parametri, come in zFbTools (rilascio 004)
    procedure CreateInspectorMenu;
    procedure InspectorMenuPopup(Sender: TObject);
    procedure MenuCompareClick(Sender: TObject);
    procedure MenuExecuteClick(Sender: TObject);
    procedure MenuSelectAllClick(Sender: TObject);
    procedure MenuUnselectAllClick(Sender: TObject);
    procedure MenuAllBlocksClick(Sender: TObject);
    procedure MenuCreateClick(Sender: TObject);
    procedure MenuAlterClick(Sender: TObject);
    procedure MenuDropClick(Sender: TObject);
    procedure MenuKeysClick(Sender: TObject);
    procedure SetAllParams(const Value: Boolean);
    procedure CompareTimerTimer(Sender: TObject);

    procedure MasterComboChange(Sender: TObject);
    procedure WMApriMaster(var Message: TMessage); message WM_ZFB_APRI_MASTER;
    procedure ApriMaster;
    procedure MasterComboInitPopup(Sender: TObject);
    function ComboRegistration: TzFbDatabaseRegistration;
    procedure SelectMasterInCombo;
    function MasterListKey: string;
    function IsOwnDatabase(Registration: TzFbDatabaseRegistration): Boolean;
    function OpenSessionOf(Registration: TzFbDatabaseRegistration): TzFbSession;

    procedure ComparerLog(Sender: TObject; const Text: string);
    function TableEmpty(const TableName: string): Boolean;

    function GetInspectorWidth: Integer;
    procedure SetInspectorWidth(const Value: Integer);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Rifà l'elenco dei database master: le registrazioni del registro del
    // gestore del database aperto (o, senza registro, le sue sessioni),
    // tranne lui. Senza Force solo se registrazioni o sessioni collegate
    // sono cambiate, per non perdere la scelta dell'utente.
    procedure RefreshMasterList(const Force: Boolean = False);

    // Rilegge i metadati dei database collegati e rifà il confronto.
    procedure ReloadMetadata;

    // Scrive in Folder i file numerati di zFbTools, un blocco di istruzioni
    // per file, per ricreare procedure, viste, funzioni e trigger del
    // dettaglio. Restituisce quanti file ha scritto.
    function ExportRecreateScripts(const Folder: string): Integer;

    // Confronta il master con il dettaglio e mette lo script nell'editor.
    // False, con il motivo nei messaggi dell'editor, se manca una sessione.
    function Compare: Boolean;

    // Sceglie i blocchi del confronto e confronta subito.
    procedure SelectBlocks(const Blocks: TDDLBlocks);

    // Solo chiavi, vincoli e chiavi esterne, come zFbTools: per confrontare
    // l'integrità referenziale senza il rumore del resto. Confronta subito.
    procedure SelectKeysAndConstraints;

    // Esegue lo script dell'editor sul dettaglio, dopo la conferma
    // dell'utente se Confirm è True, e poi rilegge i metadati del
    // dettaglio. False se non ha eseguito niente.
    function ExecuteOnDetail(const Confirm: Boolean = True): Boolean;

    // Ridisegna l'ispettore dopo un cambio dei parametri fatto da codice.
    procedure RefreshInspector;

    function CanCompare: Boolean;
    function CanExecute: Boolean;

    property Session: TzFbSession read FSession write SetSession;
    property MasterSession: TzFbSession read FMasterSession write SetMasterSession;
    property Comparer: TMetadataComparer read FComparer;
    property Editor: TFrameEditor_Sql read FEditor;
    property Links: TzFbSqlLinks read FLinks;
    property Inspector: TcxVerticalGrid read FInspector;
    property MasterCombo: TcxComboBox read FMasterCombo;
    property InspectorWidth: Integer read GetInspectorWidth write SetInspectorWidth;

    property OnCompared: TNotifyEvent read FOnCompared write FOnCompared;
    property OnExecuted: TNotifyEvent read FOnExecuted write FOnExecuted;
    property OnMasterChanged: TNotifyEvent read FOnMasterChanged write FOnMasterChanged;
  end;

implementation

uses
  System.UITypes,
  System.TypInfo,
  System.Variants,
  Vcl.Forms,
  FireDAC.Comp.Client,
  System.IOUtils,
  cxShellBrowserDialog,
  zdx,
  zMsg,
  zFb.SqlNames,
  zFb.Host;

constructor TzFbCompareFrame.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 1000;
  Height := 600;

  FListKey := '';

  FComparer := TMetadataComparer.Create;
  FComparer.OnLog := ComparerLog;

  // creata prima dell'editor, così il pannello la libera dopo di lui: il
  // frame la guarda ma non la possiede (come in TzFbScriptPanel)
  FEmptyMetadata := TzMetadata.Create(Self);

  // l'ordine di creazione decide l'allineamento: in alto la scelta del
  // dettaglio, a sinistra i parametri, l'editor prende il resto
  CreateTop;
  CreateInspector;
  CreateEditor;
  // il menu usa il gestore delle barre dell'editor: va creato dopo di lui
  CreateInspectorMenu;

  // un cambio dei parametri rifà il confronto poco dopo, come in zFbTools
  // (TimerCompare): più caselle spuntate di fila danno un solo confronto
  FCompareTimer := TTimer.Create(Self);
  FCompareTimer.Enabled := False;
  FCompareTimer.Interval := 800;
  FCompareTimer.OnTimer := CompareTimerTimer;

  // il master preimpostato si collega a finestra mostrata (rilascio 005)
  FPresetTimer := TTimer.Create(Self);
  FPresetTimer.Enabled := False;
  FPresetTimer.Interval := 200;
  FPresetTimer.OnTimer := PresetTimerTimer;

  RefreshInspector;
end;

destructor TzFbCompareFrame.Destroy;
begin
  // le righe restano alla griglia, che le libera con sé; i pulsanti del
  // menu al gestore delle barre dell'editor
  if Assigned(FCompareTimer) then
    FCompareTimer.Enabled := False;

  if Assigned(FPresetTimer) then
    FPresetTimer.Enabled := False;

  FreeAndNil(FParamRows);
  FreeAndNil(FMenuBlocks);

  Session := nil;
  MasterSession := nil;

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

  FMasterLabel := TcxLabel.Create(Self);
  FMasterLabel.Name := 'lblMaster';
  FMasterLabel.Parent := FTop;
  FMasterLabel.Left := 8;
  FMasterLabel.Top := 7;
  FMasterLabel.Caption := 'Database di riferimento (master):';
  // senza sfondo proprio: sullo skin scuro era un riquadro bianco con il
  // testo chiaro dello skin (2026-11-26)
  FMasterLabel.Transparent := True;

  FMasterCombo := TcxComboBox.Create(Self);
  FMasterCombo.Name := 'cbMaster';
  FMasterCombo.Parent := FTop;
  FMasterCombo.Left := 216;
  FMasterCombo.Top := 5;
  FMasterCombo.Width := 320;
  FMasterCombo.Properties.DropDownListStyle := lsFixedList;
  FMasterCombo.Properties.OnChange := MasterComboChange;
  // l'elenco si rifà all'apertura: le sessioni si aprono e chiudono dalla
  // finestra principale mentre il confronto è aperto
  FMasterCombo.Properties.OnInitPopup := MasterComboInitPopup;
end;

procedure TzFbCompareFrame.CreateInspector;
begin
  FParamRows := TDictionary<TcxCustomRow, TzFbCompareParamBinding>.Create;

  FInspector := TcxVerticalGrid.Create(Self);
  FInspector.Name := 'Inspector';
  FInspector.Parent := Self;
  FInspector.Align := alLeft;
  FInspector.Width := 320;
  FInspector.OptionsView.RowHeaderWidth := 220;
  FInspectorLayout := TzFbVerticalGridLayout.Create(FInspector);

  BuildParamRows;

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

  // il master può essere la stessa sessione solo per errore: la notifica
  // resta se serve ancora a lui
  if Assigned(FSession) and (FSession <> FMasterSession) then
    FSession.RemoveFreeNotification(Self);

  FSession := Value;

  if Assigned(FSession) then
    FSession.FreeNotification(Self);

  // il master non può essere il database da allineare
  if Assigned(FMasterSession) and (FMasterSession = FSession) then
    MasterSession := nil;

  if not (csDestroying in ComponentState) then
  begin
    RefreshMasterList(True);
    PresetMaster;
  end;
end;

// I nomi dello script sono quelli del master: da lui vengono il
// completamento dell'editor e i collegamenti agli oggetti.
procedure TzFbCompareFrame.SetMasterSession(const Value: TzFbSession);
begin
  if FMasterSession = Value then
    Exit;

  if Assigned(FMasterSession) then
  begin
    FMasterSession.Unsubscribe(SessionMetadataChanged);

    if FMasterSession <> FSession then
      FMasterSession.RemoveFreeNotification(Self);
  end;

  FMasterSession := Value;
  FMasterCaption := '';

  if Assigned(FLinks) then
    FLinks.Session := Value;

  if Assigned(FMasterSession) then
  begin
    FMasterSession.FreeNotification(Self);
    FMasterSession.Subscribe(SessionMetadataChanged);
    FMasterCaption := FMasterSession.Caption;
  end;

  if not (csDestroying in ComponentState) then
  begin
    UpdateEditorMetadata;
    SelectMasterInCombo;

    if Assigned(FOnMasterChanged) then
      FOnMasterChanged(Self);
  end;
end;

// Il master indicato dalla registrazione del database si sceglie da sé, a
// finestra mostrata: il collegamento può chiedere la password.
procedure TzFbCompareFrame.PresetMaster;
var
  Registrazione: TzFbDatabaseRegistration;
begin
  FPresetMaster := nil;

  if not Assigned(FPresetTimer) or Assigned(FMasterSession) or not Assigned(FSession) or
    not Assigned(FSession.Manager) or not Assigned(FSession.Manager.Registry) then
    Exit;

  Registrazione := FSession.Manager.Registry.CompareMasterOf(FSession.Registration);

  if not Assigned(Registrazione) or IsOwnDatabase(Registrazione) then
    Exit;

  FPresetMaster := Registrazione;
  FPresetTimer.Enabled := True;
end;

procedure TzFbCompareFrame.PresetTimerTimer(Sender: TObject);
var
  Registrazione: TzFbDatabaseRegistration;
  Indice: Integer;
begin
  FPresetTimer.Enabled := False;

  Registrazione := FPresetMaster;
  FPresetMaster := nil;

  // l'utente ha già scelto, o la registrazione non c'è più
  if not Assigned(Registrazione) or Assigned(FMasterSession) or Assigned(FPendingMaster) or
    (FMasterCombo.ItemIndex >= 0) then
    Exit;

  Indice := FMasterCombo.Properties.Items.IndexOfObject(Registrazione);

  if Indice < 0 then
    Exit;

  // la voce si vede già durante il collegamento
  FMasterCombo.Properties.OnChange := nil;
  try
    FMasterCombo.ItemIndex := Indice;
  finally
    FMasterCombo.Properties.OnChange := MasterComboChange;
  end;

  FPendingMaster := Registrazione;
  ApriMaster;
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
    FPresetMaster := nil;
  end;

  if Assigned(FMasterSession) and (AComponent = FMasterSession) then
  begin
    FMasterSession := nil;
    // l'elenco contiene ancora la sessione che sparisce: va rifatto
    FListKey := '';

    if Assigned(FLinks) then
      FLinks.Session := nil;

    if not (csDestroying in ComponentState) then
    begin
      if Assigned(FMasterCombo) then
      begin
        FMasterCombo.Properties.OnChange := nil;
        try
          FMasterCombo.ItemIndex := -1;
        finally
          FMasterCombo.Properties.OnChange := MasterComboChange;
        end;
      end;

      // lo script veniva da un confronto con un database che non c'è più
      // (rilascio 043)
      if Assigned(FEditor) then
      begin
        FEditor.Metadata := FEmptyMetadata;

        if not FEditor.Empty then
          FEditor.SQL := '';

        // nei messaggi dell'editor e all'ospite (barra di stato)
        ComparerLog(Self, 'il database master ' + FMasterCaption + ' è stato scollegato: script di allineamento tolto. Scegliere un altro master e confrontare di nuovo.');
      end;

      FMasterCaption := '';

      if Assigned(FOnMasterChanged) then
        FOnMasterChanged(Self);
    end;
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

  if Assigned(FMasterSession) and Assigned(FMasterSession.Metadata) then
  begin
    // il completamento automatico dell'editor legge da qui
    FEditor.Metadata := FMasterSession.Metadata;
    FEditor.BuilMetadata;
  end
  else
    FEditor.Metadata := FEmptyMetadata;
end;

// ---------------------------------------------------------------------------
// Scelta del dettaglio
// ---------------------------------------------------------------------------

function TzFbCompareFrame.IsOwnDatabase(Registration: TzFbDatabaseRegistration): Boolean;
begin
  Result := Assigned(FSession) and Assigned(FSession.Registration) and Assigned(Registration) and
    ((Registration = FSession.Registration) or Registration.IsSameDatabase(FSession.Registration));
end;

// Registrazioni del registro e sessioni collegate: se una delle due cambia
// (database registrato o tolto, collegato o scollegato) l'elenco va rifatto.
function TzFbCompareFrame.MasterListKey: string;
var
  Indice: Integer;
  Manager: TzFbSessionManager;
  Builder: TStringBuilder;
begin
  Result := '';

  if not Assigned(FSession) or not Assigned(FSession.Manager) then
    Exit;

  Manager := FSession.Manager;

  Builder := TStringBuilder.Create;
  try
    if Assigned(Manager.Registry) then
      for Indice := 0 to Manager.Registry.Count - 1 do
        Builder.Append(IntToHex(NativeInt(Manager.Registry[Indice]))).Append(';');

    Builder.Append('|');

    for Indice := 0 to Manager.Count - 1 do
      if Manager[Indice].Connected then
        Builder.Append(IntToHex(NativeInt(Manager[Indice]))).Append(';');

    Result := Builder.ToString;
  finally
    FreeAndNil(Builder);
  end;
end;

procedure TzFbCompareFrame.RefreshMasterList(const Force: Boolean);
var
  Indice: Integer;
  Chiave: string;
  Manager: TzFbSessionManager;
  Registrazione: TzFbDatabaseRegistration;
  Altra: TzFbSession;
begin
  // il collegamento del master scelto apre dialoghi e cambia le sessioni:
  // l'elenco si rifà dopo
  if FOpeningMaster then
    Exit;

  if not Assigned(FSession) or not Assigned(FSession.Manager) then
  begin
    FMasterCombo.Properties.Items.Clear;
    FListKey := '';
    Exit;
  end;

  Chiave := MasterListKey;

  if not Force and (Chiave = FListKey) then
    Exit;

  FListKey := Chiave;
  Manager := FSession.Manager;

  FMasterCombo.Properties.BeginUpdate;
  try
    FMasterCombo.Properties.Items.Clear;

    if Assigned(Manager.Registry) then
    begin
      // tutti i database registrati: quello scelto si collega al bisogno
      for Indice := 0 to Manager.Registry.Count - 1 do
      begin
        Registrazione := Manager.Registry[Indice];

        if IsOwnDatabase(Registrazione) then
          Continue;

        // la didascalia non dice se il database è collegato: cambiandola
        // mentre la tendina applica la scelta, la tendina non ritroverebbe
        // più la voce e tornerebbe vuota
        FMasterCombo.Properties.Items.AddObject(Registrazione.DisplayName, Registrazione);
      end;
    end
    else
    begin
      // gestore senza registro: solo le sessioni già aperte, come prima
      for Indice := 0 to Manager.Count - 1 do
      begin
        Altra := Manager[Indice];

        if (Altra = FSession) or not Assigned(Altra.Registration) then
          Continue;

        FMasterCombo.Properties.Items.AddObject(Altra.Caption, Altra.Registration);
      end;
    end;
  finally
    FMasterCombo.Properties.EndUpdate;
  end;

  // la scelta di prima resta se quel database è ancora nell'elenco
  SelectMasterInCombo;
end;

procedure TzFbCompareFrame.SelectMasterInCombo;
var
  Indice: Integer;
  Trovato: Integer;
  Registrazione: TzFbDatabaseRegistration;
begin
  Trovato := -1;

  if Assigned(FMasterSession) and Assigned(FMasterSession.Registration) then
    for Indice := 0 to FMasterCombo.Properties.Items.Count - 1 do
    begin
      Registrazione := TzFbDatabaseRegistration(FMasterCombo.Properties.Items.Objects[Indice]);

      if (Registrazione = FMasterSession.Registration) or Registrazione.IsSameDatabase(FMasterSession.Registration) then
      begin
        Trovato := Indice;
        Break;
      end;
    end;

  // senza avvisi: MasterComboChange ricollegherebbe lo stesso database
  FMasterCombo.Properties.OnChange := nil;
  try
    FMasterCombo.ItemIndex := Trovato;
  finally
    FMasterCombo.Properties.OnChange := MasterComboChange;
  end;
end;

function TzFbCompareFrame.ComboRegistration: TzFbDatabaseRegistration;
var
  Indice: Integer;
begin
  Result := nil;

  Indice := FMasterCombo.ItemIndex;

  if (Indice >= 0) and (Indice < FMasterCombo.Properties.Items.Count) then
    Result := TzFbDatabaseRegistration(FMasterCombo.Properties.Items.Objects[Indice]);
end;

// Sessione collegata della registrazione scelta come master: quella già
// aperta, oppure una nuova, aperta dall'ospite (IzFbSessionOpener: password,
// META e metadati come Collega) o, senza ospite, dal gestore. nil se
// l'utente rinuncia; un errore di collegamento esce come eccezione.
function TzFbCompareFrame.OpenSessionOf(Registration: TzFbDatabaseRegistration): TzFbSession;
var
  Opener: IzFbSessionOpener;
begin
  Result := FSession.Manager.Find(Registration);

  if Assigned(Result) and Result.Connected then
    Exit;

  Opener := SessionOpenerOf(Owner);

  if Assigned(Opener) then
    Result := Opener.OpenRegistration(Registration)
  else
    Result := FSession.Manager.Open(Registration);

  if Assigned(Result) and not Result.Connected then
    Result := nil;
end;

// La scelta si applica dopo, con un avviso alla finestra del frame: qui la
// tendina è ancora aperta, e il collegamento (password, META, lettura dei
// metadati) la lascerebbe disegnata sopra la finestra fino alla fine
// (richiesta dell'utente del 2026-11-26, rilascio 003).
procedure TzFbCompareFrame.MasterComboChange(Sender: TObject);
var
  Registrazione: TzFbDatabaseRegistration;
begin
  Registrazione := ComboRegistration;

  if not Assigned(Registrazione) or not Assigned(FSession) or not Assigned(FSession.Manager) then
  begin
    MasterSession := nil;
    Exit;
  end;

  FPendingMaster := Registrazione;

  // fino all'avviso l'elenco non si rifà, così la voce scelta resta
  FOpeningMaster := True;

  PostMessage(Handle, WM_ZFB_APRI_MASTER, 0, 0);
end;

procedure TzFbCompareFrame.WMApriMaster(var Message: TMessage);
begin
  ApriMaster;
end;

procedure TzFbCompareFrame.ApriMaster;
var
  Registrazione: TzFbDatabaseRegistration;
  Scelta: TzFbSession;
begin
  Registrazione := FPendingMaster;
  FPendingMaster := nil;

  // più scelte di fila: vale l'ultima, già applicata
  if not Assigned(Registrazione) then
    Exit;

  // la registrazione può essere stata tolta nel frattempo
  if not Assigned(FSession) or not Assigned(FSession.Manager) or
    (Assigned(FSession.Manager.Registry) and (FSession.Manager.Registry.IndexOf(Registrazione) < 0) and
    not Assigned(FSession.Manager.Find(Registrazione))) then
  begin
    FOpeningMaster := False;
    SelectMasterInCombo;
    Exit;
  end;

  Scelta := nil;

  // il master si collega a tendina chiusa: la finestra si ridisegna prima
  Update;

  FOpeningMaster := True;
  try
    try
      Scelta := OpenSessionOf(Registrazione);
    except
      on E: Exception do
      begin
        ComparerLog(Self, 'collegamento a ' + Registrazione.DisplayName + ' non riuscito: ' + E.Message);
        ConfirmOk('Collegamento a ' + Registrazione.DisplayName + ' non riuscito:' + sLineBreak + E.Message, TMsgDlgType.mtError);
      end;
    end;
  finally
    FOpeningMaster := False;
  end;

  // senza sessione (rinuncia o errore) resta il master di prima, rimesso
  // nella tendina. L'elenco non si rifà qui, mentre la tendina sta ancora
  // applicando la scelta: lo rifà il primo aggiornamento delle azioni
  if Assigned(Scelta) then
    MasterSession := Scelta
  else
    SelectMasterInCombo;
end;

procedure TzFbCompareFrame.MasterComboInitPopup(Sender: TObject);
begin
  RefreshMasterList;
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

  if not Assigned(FSession) or not FSession.Connected then
    Exit;

  // il confronto lo chiede prima di aggiungere una colonna NOT NULL: su una
  // tabella già popolata l'istruzione fallirebbe, e va generata in due passi
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FSession.Database;
    Query.Transaction := FSession.ReadTransaction;
    // nome fra virgolette quando serve (rilascio 043)
    Query.SQL.Text := 'SELECT FIRST 1 1 AS PRESENTE FROM ' + TzFbSqlNames.Quote(TableName);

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
  Result := Assigned(FSession) and FSession.Connected and Assigned(FMasterSession) and FMasterSession.Connected;
end;

function TzFbCompareFrame.CanExecute: Boolean;
begin
  Result := CanCompare and not FEditor.Empty and not FSession.ScriptExecutor.InEsecuzione;
end;

function TzFbCompareFrame.Compare: Boolean;
var
  Cursore: TCursor;
begin
  Result := False;

  FEditor.ClearLog;

  if not Assigned(FSession) or not FSession.Connected then
  begin
    FEditor.Log.Lines.Add('Il database da allineare non è collegato.');
    Exit;
  end;

  if not Assigned(FMasterSession) or not FMasterSession.Connected then
  begin
    FEditor.Log.Lines.Add('Scegliere il database di riferimento (master).');
    Exit;
  end;

  Cursore := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    RunComparer;

    FEditor.SQL := FComparer.Script.Text;
  finally
    Screen.Cursor := Cursore;
  end;

  Result := True;

  if Assigned(FOnCompared) then
    FOnCompared(Self);
end;

// Un confronto con i parametri correnti: il risultato resta in
// FComparer.Script. I due database sono già collegati.
procedure TzFbCompareFrame.RunComparer;
begin
  if not FMasterSession.Metadata.Loaded then
    FMasterSession.LoadMetadata;

  if not FSession.Metadata.Loaded then
    FSession.LoadMetadata;

  // ZC 27.11.2026: all'apertura la sessione legge solo le righe principali
  // degli oggetti; il confronto lavora su campi, chiavi e parametri
  FMasterSession.EnsureFullMetadata;
  FSession.EnsureFullMetadata;

  // il confronto lavora sul modello intero, compreso il testo di
  // procedure, funzioni, viste e trigger, che la sessione legge solo
  // quando serve
  FMasterSession.EnsureAllSources;
  FSession.EnsureAllSources;

  // ZC 26.11.2026: eccezioni confrontate solo se lette dai due lati
  FComparer.ExceptionsAvailable := FMasterSession.ExceptionsAndRolesAvailable and FSession.ExceptionsAndRolesAvailable;

  // ZC 26.11.2026: dipendenze del dettaglio, lette solo se il blocco e' acceso
  FComparer.DependenciesAvailable := FComparer.CompareParams.Alter.Dependencies and FSession.EnsureDependencies;

  FComparer.Compare(FMasterSession.Metadata, FSession.Metadata, TableEmpty);
end;

procedure TzFbCompareFrame.ReloadMetadata;
var
  Cursore: TCursor;
begin
  if not Assigned(FSession) or not FSession.Connected then
    Exit;

  Cursore := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    FSession.RefreshMetadata;

    if Assigned(FMasterSession) and FMasterSession.Connected then
      FMasterSession.RefreshMetadata;
  finally
    Screen.Cursor := Cursore;
  end;

  if CanCompare then
    Compare;
end;

// Come in zFbTools (RicreaProcViewFuncTrigger): ogni file contiene il solo
// blocco acceso in quel passo; "210) campi calcolati.sql" nasce senza
// blocchi, per le istruzioni da scrivere a mano, e non si riscrive mai. I
// parametri scelti nella griglia tornano com'erano.
function TzFbCompareFrame.ExportRecreateScripts(const Folder: string): Integer;
var
  Cartella: string;
  Scritti: Integer;
  Cursore: TCursor;
  Parametri: TCompareParams;

  procedure Scrivi(const NomeFile: string; const Sovrascrivi: Boolean = True);
  begin
    if Sovrascrivi or not TFile.Exists(Cartella + NomeFile) then
    begin
      RunComparer;
      FComparer.Script.SaveToFile(Cartella + NomeFile, TEncoding.UTF8);
      Inc(Scritti);
    end;

    FComparer.CompareParams.Select([]);
  end;

begin
  Result := 0;

  if not CanCompare then
    Exit;

  Cartella := IncludeTrailingPathDelimiter(Folder);
  Scritti := 0;

  FCompareTimer.Enabled := False;

  Parametri := TCompareParams.Create;
  Cursore := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    Parametri.Assign(FComparer.CompareParams);
    try
      FComparer.CompareParams.Select([]);

      FComparer.CompareParams.Detail.DropTrigger := True;
      Scrivi('100) drop trigger.sql');

      FComparer.CompareParams.Detail.CommentViews := True;
      FComparer.CompareParams.Detail.CommentProcs := True;
      FComparer.CompareParams.Detail.CommentFunc := True;
      Scrivi('101) comment proc trigger view.sql');

      FComparer.CompareParams.Detail.DropProcs := True;
      Scrivi('102) drop proc.sql');

      FComparer.CompareParams.Detail.DropViews := True;
      Scrivi('103) drop view.sql');

      FComparer.CompareParams.Detail.DropPackages := True;
      Scrivi('104) drop packages.sql');

      FComparer.CompareParams.Detail.DropFuncs := True;
      Scrivi('105) drop func.sql');

      FComparer.CompareParams.Detail.DropConstraints := True;
      Scrivi('106) drop constraints.sql');

      Scrivi('210) campi calcolati.sql', False);

      FComparer.CompareParams.Master.Constraints := True;
      Scrivi('300) create constraints.sql');

      FComparer.CompareParams.Master.FuncsInterface := True;
      Scrivi('301) func intf.sql');

      FComparer.CompareParams.Master.ProcsInterface := True;
      Scrivi('302) proc intf.sql');

      FComparer.CompareParams.Master.Packages := True;
      Scrivi('303) packages.sql');

      FComparer.CompareParams.Master.Views := True;
      Scrivi('304) view.sql');

      FComparer.CompareParams.Master.FuncsImplementation := True;
      Scrivi('305) func impl.sql');

      FComparer.CompareParams.Master.ProcsImplementation := True;
      Scrivi('306) proc impl.sql');

      FComparer.CompareParams.Master.Triggers := True;
      Scrivi('307) trigger.sql');
    finally
      FComparer.CompareParams.Assign(Parametri);
      RefreshInspector;
    end;
  finally
    Screen.Cursor := Cursore;
    FreeAndNil(Parametri);
  end;

  Result := Scritti;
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

// Una categoria per ogni oggetto pubblicato di TCompareParams (Add, Alter,
// Drop, Detail, Master) e dentro una casella per ogni sua proprietà
// booleana, in ordine di nome come nell'ispettore di prima. Le righe si
// fanno una volta: l'oggetto dei parametri vive quanto il confronto.
procedure TzFbCompareFrame.BuildParamRows;
var
  Gruppi, Voci: PPropList;
  NumeroGruppi, NumeroVoci: Integer;
  IndiceGruppo, IndiceVoce: Integer;
  Gruppo: TObject;
  Categoria: TcxCategoryRow;
  Riga: TcxEditorRow;
  Casella: TcxCheckBoxProperties;
  Legame: TzFbCompareParamBinding;
begin
  FInspector.BeginUpdate;
  try
    NumeroGruppi := GetPropList(FComparer.CompareParams, Gruppi);
    try
      for IndiceGruppo := 0 to NumeroGruppi - 1 do
      begin
        if Gruppi[IndiceGruppo].PropType^.Kind <> tkClass then
          Continue;

        Gruppo := GetObjectProp(FComparer.CompareParams, Gruppi[IndiceGruppo]);

        if not Assigned(Gruppo) then
          Continue;

        Categoria := TcxCategoryRow(FInspector.Add(TcxCategoryRow));
        Categoria.Properties.Caption := string(Gruppi[IndiceGruppo].Name);

        NumeroVoci := GetPropList(Gruppo, Voci);
        try
          for IndiceVoce := 0 to NumeroVoci - 1 do
          begin
            if Voci[IndiceVoce].PropType^ <> TypeInfo(Boolean) then
              Continue;

            Riga := TcxEditorRow(FInspector.AddChild(Categoria, TcxEditorRow));
            Riga.Properties.Caption := string(Voci[IndiceVoce].Name);
            Riga.Properties.EditPropertiesClass := TcxCheckBoxProperties;

            Casella := TcxCheckBoxProperties(Riga.Properties.EditProperties);
            Casella.ValueChecked := True;
            Casella.ValueUnchecked := False;
            Casella.NullStyle := nssUnchecked;
            // la spunta vale subito, senza uscire dalla cella
            Casella.ImmediatePost := True;
            Casella.OnEditValueChanged := ParamValueChanged;

            Legame.Instance := Gruppo;
            Legame.PropName := string(Voci[IndiceVoce].Name);
            FParamRows.Add(Riga, Legame);
          end;
        finally
          FreeMem(Voci);
        end;
      end;
    finally
      FreeMem(Gruppi);
    end;
  finally
    FInspector.EndUpdate;
  end;
end;

// La casella cambiata scrive subito la sua proprietà; la riga è quella con
// il fuoco, perché la casella si spunta dentro la sua cella.
procedure TzFbCompareFrame.ParamValueChanged(Sender: TObject);
var
  Legame: TzFbCompareParamBinding;
  Valore: Variant;
begin
  if not (Sender is TcxCustomEdit) or not Assigned(FInspector.FocusedRow) then
    Exit;

  if not FParamRows.TryGetValue(FInspector.FocusedRow, Legame) then
    Exit;

  Valore := TcxCustomEdit(Sender).EditValue;

  SetOrdProp(Legame.Instance, Legame.PropName, Ord(not VarIsNull(Valore) and Boolean(Valore)));

  // il confronto si rifà poco dopo l'ultima casella cambiata (rilascio 004)
  if Assigned(FCompareTimer) then
  begin
    FCompareTimer.Enabled := False;
    FCompareTimer.Enabled := CanCompare;
  end;
end;

procedure TzFbCompareFrame.CompareTimerTimer(Sender: TObject);
begin
  FCompareTimer.Enabled := False;

  if CanCompare then
    Compare;
end;

// Tutte le caselle a Value, scritte nei parametri e nella griglia.
procedure TzFbCompareFrame.SetAllParams(const Value: Boolean);
var
  Voce: TPair<TcxCustomRow, TzFbCompareParamBinding>;
begin
  for Voce in FParamRows do
    SetOrdProp(Voce.Value.Instance, Voce.Value.PropName, Ord(Value));

  RefreshInspector;
end;

// Menu contestuale della griglia dei parametri, con le voci di zFbTools
// (dxBarPopupMenuMeta): confronta, esegui, seleziona e deseleziona tutto,
// blocchi create, alter, drop, chiavi e vincoli. Usa il gestore delle barre
// dell'editor, che è nella stessa finestra e segue lo skin.
procedure TzFbCompareFrame.CreateInspectorMenu;

  function Voce(const Titolo, Icona: string; Clic: TNotifyEvent; const InizioGruppo: Boolean = False): TdxBarButton;
  var
    Collegamento: TdxBarItemLink;
  begin
    Result := TdxBarButton(FEditor.dxBarManager.AddItem(TdxBarButton));
    Result.Caption := Titolo;
    Result.ImageIndex := dx.IndiceIcona(Icona);
    Result.OnClick := Clic;

    Collegamento := FInspectorMenu.ItemLinks.Add;
    Collegamento.Item := Result;
    Collegamento.BeginGroup := InizioGruppo;
  end;

begin
  FMenuBlocks := TList<TdxBarButton>.Create;

  FInspectorMenu := TdxBarPopupMenu.Create(Self);
  FInspectorMenu.BarManager := FEditor.dxBarManager;
  FInspectorMenu.OnPopup := InspectorMenuPopup;

  FMenuReload := Voce('Rileggi metadati', 'actions_refresh', MenuReloadClick);
  FMenuCompare := Voce('Confronta', 'bo_audit_changehistory', MenuCompareClick);
  FMenuExecute := Voce('Esegui sul dettaglio', 'actions_database__play', MenuExecuteClick);

  Voce('Seleziona tutto', 'selectall', MenuSelectAllClick, True);
  Voce('Deseleziona tutto', 'clearall', MenuUnselectAllClick);

  FMenuBlocks.Add(Voce('Tutto', 'columns', MenuAllBlocksClick, True));
  FMenuBlocks.Add(Voce('Solo create', 'actions_add', MenuCreateClick));
  FMenuBlocks.Add(Voce('Solo alter', 'edit', MenuAlterClick));
  FMenuBlocks.Add(Voce('Solo drop', 'actions_delete', MenuDropClick));
  FMenuRecreate := Voce('Ricrea procedure, viste, funzioni e trigger...', 'save', MenuRecreateClick, True);
  FMenuBlocks.Add(Voce('Chiavi e vincoli (PK/FK/Unique)', 'security_key', MenuKeysClick, True));

  FInspector.PopupMenu := FInspectorMenu;
end;

procedure TzFbCompareFrame.InspectorMenuPopup(Sender: TObject);
var
  Pulsante: TdxBarButton;
begin
  // i blocchi confrontano subito: senza i due database non servono
  FMenuCompare.Enabled := CanCompare;
  FMenuExecute.Enabled := CanExecute;
  FMenuReload.Enabled := Assigned(FSession) and FSession.Connected;
  FMenuRecreate.Enabled := CanCompare;

  for Pulsante in FMenuBlocks do
    Pulsante.Enabled := CanCompare;
end;

procedure TzFbCompareFrame.MenuReloadClick(Sender: TObject);
begin
  ReloadMetadata;
end;

procedure TzFbCompareFrame.MenuRecreateClick(Sender: TObject);
var
  Dialogo: TcxShellBrowserDialog;
  Cartella: string;
  Scritti: Integer;
begin
  Cartella := '';

  Dialogo := TcxShellBrowserDialog.Create(nil);
  try
    Dialogo.Title := 'Cartella degli script';
    Dialogo.FolderLabelCaption := 'Cartella:';

    if Dialogo.Execute then
      Cartella := Dialogo.Path;
  finally
    FreeAndNil(Dialogo);
  end;

  if Cartella = '' then
    Exit;

  // zFbTools riscriveva senza chiedere
  if TFile.Exists(IncludeTrailingPathDelimiter(Cartella) + '100) drop trigger.sql') then
    if not ConfirmOkCancel('La cartella contiene già gli script: riscriverli?', TMsgDlgType.mtWarning) then
      Exit;

  FEditor.ClearLog;

  Scritti := ExportRecreateScripts(Cartella);

  FEditor.Log.Lines.Add(Format('Script scritti in %s: %d', [Cartella, Scritti]));
end;

procedure TzFbCompareFrame.MenuCompareClick(Sender: TObject);
begin
  Compare;
end;

procedure TzFbCompareFrame.MenuExecuteClick(Sender: TObject);
begin
  ExecuteOnDetail;
end;

procedure TzFbCompareFrame.MenuSelectAllClick(Sender: TObject);
begin
  SetAllParams(True);

  if CanCompare then
    Compare;
end;

procedure TzFbCompareFrame.MenuUnselectAllClick(Sender: TObject);
begin
  SetAllParams(False);

  if CanCompare then
    Compare;
end;

procedure TzFbCompareFrame.MenuAllBlocksClick(Sender: TObject);
begin
  SelectBlocks([ddlCreate, ddlAlter, ddlDrop]);
end;

procedure TzFbCompareFrame.MenuCreateClick(Sender: TObject);
begin
  SelectBlocks([ddlCreate]);
end;

procedure TzFbCompareFrame.MenuAlterClick(Sender: TObject);
begin
  SelectBlocks([ddlAlter]);
end;

procedure TzFbCompareFrame.MenuDropClick(Sender: TObject);
begin
  SelectBlocks([ddlDrop]);
end;

procedure TzFbCompareFrame.MenuKeysClick(Sender: TObject);
begin
  SelectKeysAndConstraints;
end;

procedure TzFbCompareFrame.RefreshInspector;
var
  Voce: TPair<TcxCustomRow, TzFbCompareParamBinding>;
begin
  // i valori si rileggono dai parametri (cambiati anche da codice:
  // SelectBlocks, SelectKeysAndConstraints)
  FInspector.BeginUpdate;
  try
    for Voce in FParamRows do
      TcxEditorRow(Voce.Key).Properties.Value := GetOrdProp(Voce.Value.Instance, Voce.Value.PropName) <> 0;
  finally
    FInspector.EndUpdate;
  end;

  FInspector.FullExpand;

  // intestazioni sulla didascalia più lunga
  FInspectorLayout.QueueFitHeaders;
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
    if not ConfirmOkCancel('Eseguire lo script di allineamento su ' + FSession.Caption + '?' + sLineBreak + 'Le modifiche ai metadati non sono annullabili.', TMsgDlgType.mtWarning) then
      Exit;

  FEditor.ClearLog;

  // lo script si esegue sul DETTAGLIO, che è il database da allineare, non
  // sul master
  Cursore := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    // AUTODDL attivo, come in IBExpert: ogni oggetto creato si conferma e le
    // istruzioni successive lo vedono; al primo errore ci si ferma, e resta
    // quello che era già confermato
    Esito := FSession.ScriptExecutor.EseguiTesto(FEditor.SQL, '', 1, TzFbImpostazioniEsecuzione.Predefinite);
  finally
    Screen.Cursor := Cursore;
  end;

  FEditor.Log.Lines.Add(Format('Istruzioni eseguite: %d - errori: %d (%d ms)', [Esito.Eseguite, Esito.Errori, Esito.Millisecondi]));

  if Esito.Errori > 0 then
    FEditor.Log.Lines.Add(Format('Primo errore alla riga %d: %s', [Esito.RigaErrore, Esito.TestoErrore]));

  // i metadati del dettaglio non sono più quelli letti prima
  FSession.RefreshMetadata;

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
