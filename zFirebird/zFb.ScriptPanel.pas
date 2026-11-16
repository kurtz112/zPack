// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-15
// ---------------------------------------------------------------------------
unit zFb.ScriptPanel;

// Pannello di script della libreria: lo stesso in zFbExpert, e poi in
// zFbScript e GestyTools (fasi 7 e 8 dell'architettura riusabile).
//
//   +-----------+---------------------------------+
//   | struttura | editor SQL (Frame_Editor_SQL)   |
//   | dello     | con i collegamenti agli oggetti |
//   | script    |                                 |
//   +-----------+=========== divisore ============+
//   | fascia d'esito: in corso, completato, fermato |
//   | [Messaggi] [Dati] [Riga 12] [Riga 40] [Piano] [Statistiche] |
//   +-----------------------------------------------+
//
// Viene da zFbScript.Scheda (2026-10-20) e dall'editor SQL di zFbExpert
// (zFbExpert.Child.EditorSql): dal primo prende albero della struttura,
// fascia d'esito, griglia dei messaggi e una griglia per ogni SELECT dello
// script; dal secondo la SELECT singola su un cursore modificabile, il piano
// e le statistiche lette da MON$.
//
// Esecuzione (F9 dell'editor o Execute):
//  - una SELECT sola, senza selezione: si apre su un TzFbDataSet della
//    sessione, che resta modificabile quando il cursore lo permette
//    (scheda Dati);
//  - tutto il resto, o la selezione: lo esegue l'esecutore unico della
//    sessione (zFb.Script.Executor), e ogni istruzione che restituisce righe
//    diventa una scheda con la sua griglia, di sola lettura.
//
// Collegamenti: l'editor ha i suoi (zFb.SqlLinks, Ctrl+clic e F12), e anche
// i nomi dell'albero della struttura lo sono: Ctrl+doppio clic, F12 o la
// voce di menu aprono l'editor dell'oggetto, chiesto all'ospite con HostOf
// (zFb.Host). I nomi che il modello della sessione riconosce sono scritti
// nel colore dei collegamenti.
//
// I controlli nascono da codice e non da un .dfm: un frame messo inline in
// un .dfm l'IDE lo riappiattisce (nota di zFbScript.Scheda), e un pannello
// creato da codice si ospita uguale in una figlia MDI e in una scheda.
//
// Il pannello si abbona da se' agli avvisi della sessione (Subscribe): il
// completamento dell'editor e l'albero seguono i metadati ricaricati anche
// in un ospite che non lo fa.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Winapi.Messages,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  Vcl.Menus,
  Data.DB,
  FireDAC.Comp.Client,
  cxPC,
  cxSplitter,
  cxTL,
  cxInplaceContainer,
  cxGrid,
  cxGridTableView,
  cxGridCustomTableView,
  cxGridCustomView,
  cxGridPopupMenu,
  cxStyles,
  cxLabel,
  cxMemo,
  SynFunc,
  Frame_Editor_SQL,
  zMetadata,
  zFbDataSet,
  zFb.Session,
  zFb.SqlLinks,
  zFb.ResultGrid,
  zFb.Script.Structure,
  zFb.Script.Executor;

type
  // Risultato di un'istruzione dello script: righe copiate in memoria, la
  // griglia che le mostra e la scheda che la contiene.
  TzFbScriptResult = class
  public
    Sheet: TcxTabSheet;
    Grid: TzSqlResultGrid;
    Data: TFDMemTable;
    destructor Destroy; override;
  end;

  // Esito dell'ultima esecuzione
  TzFbScriptPanelState = (spsNew, spsRunning, spsSucceeded, spsErrors, spsWarning);

  TzFbScriptPanel = class(TCustomPanel)
  private
    FSession: TzFbSession;
    FEmptyMetadata: TzMetadata;
    FEditor: TFrameEditor_Sql;
    FLinks: TzFbSqlLinks;
    FState: TzFbScriptPanelState;
    FExecuting: Boolean;
    FDescription: string;
    FErrorLine: Integer;
    FOnExecuted: TNotifyEvent;
    FOnExecutionStart: TNotifyEvent;

    // albero della struttura
    FTree: TcxTreeList;
    FColumnElement: TcxTreeListColumn;
    FColumnOperation: TcxTreeListColumn;
    FColumnLine: TcxTreeListColumn;
    FColumnObject: TcxTreeListColumn;
    FTreeSplitter: TcxSplitter;
    FTreeMenu: TPopupMenu;
    FMenuGoToLine: TMenuItem;
    FMenuOpenObject: TMenuItem;
    FStructureTimer: TTimer;
    FStructureDirty: Boolean;
    FUpdatingStructure: Boolean;

    // parte bassa: fascia d'esito e schede
    FBottom: TPanel;
    FSplitter: TcxSplitter;
    FBand: TcxLabel;
    FPages: TcxPageControl;
    FMessagesSheet: TcxTabSheet;
    FMessagesGrid: TcxGrid;
    FMessagesView: TcxGridTableView;
    FColumnMessageLine: TcxGridColumn;
    FColumnMessageKind: TcxGridColumn;
    FColumnMessageText: TcxGridColumn;
    FColumnMessageFile: TcxGridColumn;
    // menu standard di DevExpress sulla griglia dei messaggi
    FMessagesPopup: TcxGridPopupMenu;
    FDataSheet: TcxTabSheet;
    FDataGrid: TzSqlResultGrid;
    FPlanSheet: TcxTabSheet;
    FPlanMemo: TcxMemo;
    FStatisticsSheet: TcxTabSheet;
    FStatisticsMemo: TcxMemo;
    FResults: TObjectList<TzFbScriptResult>;

    FStyles: TcxStyleRepository;
    FStyleError: TcxStyle;
    FStyleWarning: TcxStyle;
    FStyleBold: TcxStyle;
    FStyleLink: TcxStyle;

    // SELECT singola, piano e statistiche
    FDataSet: TzFbDataSet;
    FMonitorQuery: TFDQuery;
    FMonitorTransaction: TFDTransaction;
    FLastMilliseconds: Int64;
    FLastRows: Integer;

    procedure SetSession(const Value: TzFbSession);
    procedure SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
    procedure CreateSessionObjects;
    procedure FreeSessionObjects;
    procedure UpdateEditorMetadata;

    procedure CreateEditor;
    procedure CreateTree;
    procedure CreateBottom;
    procedure CreateMessages;
    function NewMemo(Sheet: TcxTabSheet): TcxMemo;

    procedure EditorChange(Sender: TObject);
    // comando Formatta del frame (Ctrl+D): selezione o testo intero
    procedure EditorFormat(Sender: TObject);
    procedure EditorExecute(Sender: TObject);
    procedure EditorPrepare(Sender: TObject);
    procedure EditorLineColors(Sender: TObject; Line: TSynNativeInt; var Special: Boolean; var FG, BG: TColor);

    procedure RequestStructure(const Immediately: Boolean);
    procedure StructureTimerTimer(Sender: TObject);
    procedure UpdateStructure;
    procedure TreeFocusedNodeChanged(Sender: TcxCustomTreeList; APrevFocusedNode, AFocusedNode: TcxTreeListNode);
    procedure TreeDblClick(Sender: TObject);
    procedure TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure TreeContentStyle(Sender: TcxCustomTreeList; AColumn: TcxTreeListColumn; ANode: TcxTreeListNode; var AStyle: TcxStyle);
    procedure TreeMenuPopup(Sender: TObject);
    procedure MenuGoToLineClick(Sender: TObject);
    procedure MenuOpenObjectClick(Sender: TObject);
    function NodeLine(Node: TcxTreeListNode): Integer;
    function NodeTarget(Node: TcxTreeListNode; out Target: TzFbSqlLinkTarget): Boolean;
    function OpenNodeObject(Node: TcxTreeListNode): Boolean;
    procedure ShowLine(const Line: Integer; const TakeFocus: Boolean);

    procedure PrepareExecution(const Description: string);
    procedure ExecuteSelect(const SQL: string);
    procedure ExecuteScript(const Text: string; const StartLine: Integer; const SelectionOnly: Boolean);
    procedure Band(const Text: string; const Color: TColor);
    procedure ShowFailure(const Reason: string);
    procedure ShowOutcome(const Outcome: TzFbEsitoEsecuzione);
    procedure SetState(const Value: TzFbScriptPanelState);
    procedure ClearResults;

    procedure ExecutorMessage(Sender: TObject; Tipo: TzFbTipoMessaggioScript; const NomeFile: string; Riga: Integer; const Testo: string);
    procedure ExecutorResult(Sender: TObject; const NomeFile: string; Riga: Integer; const TestoIstruzione: string; DataSet: TDataSet; Tagliato: Boolean;
      Millisecondi: Int64);
    procedure ExecutorProgress(Sender: TObject);
    procedure AddMessage(Kind: TzFbTipoMessaggioScript; const FileName: string; Line: Integer; const Text: string);
    procedure MessageContentStyle(Sender: TcxCustomGridTableView; ARecord: TcxCustomGridRecord; AItem: TcxCustomGridTableItem; var AStyle: TcxStyle);
    procedure MessageDblClick(Sender: TcxCustomGridTableView; ACellViewInfo: TcxGridTableDataCellViewInfo; AButton: TMouseButton; AShift: TShiftState;
      var AHandled: Boolean);

    procedure ReadPlanAndStatistics;
    procedure ShowStatistics(const PageReads, PageWrites, PageFetches, PageMarks, SequentialReads, IndexedReads: Int64; const Available: Boolean);

    function GetResultsHeight: Integer;
    procedure SetResultsHeight(const Value: Integer);
    function GetStructureWidth: Integer;
    procedure SetStructureWidth(const Value: Integer);
    function GetResultCount: Integer;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // F9 dell'editor: la selezione se c'e', altrimenti tutto il testo
    procedure Execute;

    // Rilegge piano e statistiche dell'ultima istruzione e mostra il piano
    procedure ReadPlan;

    procedure SetSQL(const SQL: string; const ExecuteNow: Boolean = False);
    procedure GoToLine(const Line: Integer);

    // Il testo da eseguire: la selezione se c'e', altrimenti tutto.
    // StartLine e' la riga dell'editor da cui comincia.
    function TextToExecute(out StartLine: Integer; out SelectionOnly: Boolean): string;

    // Ricostruisce subito l'albero della struttura
    procedure RefreshStructure;

    property Session: TzFbSession read FSession write SetSession;
    property Editor: TFrameEditor_Sql read FEditor;
    property Links: TzFbSqlLinks read FLinks;
    property Tree: TcxTreeList read FTree;
    property Pages: TcxPageControl read FPages;
    // cursore della SELECT singola (scheda Dati)
    property DataSet: TzFbDataSet read FDataSet;
    property Executing: Boolean read FExecuting;
    property State: TzFbScriptPanelState read FState;
    property ResultCount: Integer read GetResultCount;
    property ResultsHeight: Integer read GetResultsHeight write SetResultsHeight;
    property StructureWidth: Integer read GetStructureWidth write SetStructureWidth;
    property OnExecuted: TNotifyEvent read FOnExecuted write FOnExecuted;
    // all'avvio di uno script, prima della prima istruzione
    property OnExecutionStart: TNotifyEvent read FOnExecutionStart write FOnExecutionStart;
  end;

implementation

uses
  Winapi.Windows,
  System.Diagnostics,
  System.StrUtils,
  System.Variants,
  System.Actions,
  Vcl.ActnList,
  Vcl.Forms,
  Vcl.StdCtrls,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.DApt,
  FireDAC.Comp.DataSet,
  dxBar,
  cxGraphics,
  cxEdit,
  cxCustomData,
  cxDataStorage,
  cxTextEdit,
  zdx,
  zFb.SqlFormatter,
  zFb.Script.Splitter;

const
  // fascia d'esito, sempre con testo bianco ($00BBGGRR)
  ColorBandRunning = $00A06A3C;
  ColorBandSucceeded = $00309030;
  ColorBandError = $002020C0;
  ColorBandWarning = $000070D0;

  // colonne della griglia dei messaggi
  MessageLineIndex = 0;
  MessageKindIndex = 1;
  MessageTextIndex = 2;
  MessageFileIndex = 3;

  MessageKindNames: array [TzFbTipoMessaggioScript] of string = ('', 'esito', 'avviso', 'ERRORE', 'fine');

  // Marcatore inserito in un commento dell'istruzione di monitoraggio: serve
  // a escludere dal risultato l'istruzione stessa, che al momento della
  // lettura e' l'ultima preparata sulla connessione.
  MonitorMarker = 'zFb-piano';

  SqlPlanAndStatistics = '/* ' + MonitorMarker + ' */ ' + //
    'SELECT FIRST 1 ' + //
    '    MON$STATEMENTS.MON$EXPLAINED_PLAN, ' + //
    '    MON$RECORD_STATS.MON$RECORD_SEQ_READS, ' + //
    '    MON$RECORD_STATS.MON$RECORD_IDX_READS, ' + //
    '    MON$IO_STATS.MON$PAGE_READS, ' + //
    '    MON$IO_STATS.MON$PAGE_WRITES, ' + //
    '    MON$IO_STATS.MON$PAGE_FETCHES, ' + //
    '    MON$IO_STATS.MON$PAGE_MARKS ' + //
    'FROM ' + //
    '    MON$STATEMENTS ' + //
    '    LEFT JOIN MON$RECORD_STATS ON MON$RECORD_STATS.MON$STAT_ID = MON$STATEMENTS.MON$STAT_ID ' + //
    '    LEFT JOIN MON$IO_STATS ON MON$IO_STATS.MON$STAT_ID = MON$STATEMENTS.MON$STAT_ID ' + //
    'WHERE ' + //
    '    MON$STATEMENTS.MON$ATTACHMENT_ID = CURRENT_CONNECTION ' + //
    '    AND NOT (MON$STATEMENTS.MON$SQL_TEXT LIKE ''%' + MonitorMarker + '%'') ' + //
    'ORDER BY ' + //
    '    MON$STATEMENTS.MON$STATEMENT_ID DESC';

// ---------------------------------------------------------------------------
// TzFbScriptResult
// ---------------------------------------------------------------------------

destructor TzFbScriptResult.Destroy;
begin
  // prima la griglia, che guarda i dati
  if Assigned(Grid) then
    Grid.Detach;

  FreeAndNil(Grid);
  FreeAndNil(Sheet);
  FreeAndNil(Data);

  inherited;
end;

// ---------------------------------------------------------------------------
// Creazione
// ---------------------------------------------------------------------------

constructor TzFbScriptPanel.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 900;
  Height := 600;

  FResults := TObjectList<TzFbScriptResult>.Create(True);

  FStyles := TcxStyleRepository.Create(Self);
  FStyleError := FStyles.CreateItem(TcxStyle) as TcxStyle;
  FStyleError.TextColor := clRed;
  FStyleWarning := FStyles.CreateItem(TcxStyle) as TcxStyle;
  FStyleWarning.TextColor := $00007FBF;
  FStyleBold := FStyles.CreateItem(TcxStyle) as TcxStyle;
  FStyleBold.Font.Style := [fsBold];
  // qualificato: anche cxEdit dichiara un svFont, di un altro tipo
  FStyleBold.AssignedValues := FStyleBold.AssignedValues + [cxStyles.svFont];
  FStyleLink := FStyles.CreateItem(TcxStyle) as TcxStyle;
  FStyleLink.TextColor := clHotLight;

  // creata prima dell'editor, cosi' il pannello la libera dopo di lui: il
  // frame la guarda ma non la possiede. Senza raccolta il frame va in
  // access violation su Ctrl+Spazio dopo un "NOME." (nota di zFbScript)
  FEmptyMetadata := TzMetadata.Create(Self);

  // l'ordine di creazione decide l'allineamento: prima la parte bassa, poi
  // l'albero a sinistra, infine l'editor che prende il resto
  CreateBottom;
  CreateTree;
  CreateEditor;
  CreateMessages;

  FState := spsNew;
end;

destructor TzFbScriptPanel.Destroy;
begin
  // il timer prima di tutto: scattando a pannello mezzo distrutto
  // toccherebbe l'albero gia' liberato
  if Assigned(FStructureTimer) then
    FStructureTimer.Enabled := False;

  Session := nil;

  // i risultati prima del resto: le loro schede stanno nelle pagine, che il
  // pannello distrugge subito dopo
  FreeAndNil(FResults);

  inherited;
end;

procedure TzFbScriptPanel.CreateEditor;
var
  Pulsante: TdxBarItem;
  Link: TdxBarItemLink;
begin
  FEditor := TFrameEditor_Sql.Create(Self);
  FEditor.Name := 'EditorScript';
  FEditor.Parent := Self;
  FEditor.Align := alClient;
  FEditor.OnChange := EditorChange;
  FEditor.OnExecute := EditorExecute;
  FEditor.OnPrepare := EditorPrepare;
  // con OnFormatSQL assegnato il frame mostra il comando Formatta (Ctrl+D)
  FEditor.OnFormatSQL := EditorFormat;
  FEditor.FormatSQL.Caption := 'Formatta';
  FEditor.FormatSQL.Hint := 'Formatta il testo selezionato, o tutto lo script se non c''e'' selezione';
  FEditor.FormatSQL.ImageIndex := dx.IndiceIcona('format');
  FEditor.Editor.OnSpecialLineColors := EditorLineColors;
  FEditor.Metadata := FEmptyMetadata;

  // Ctrl+clic e F12 sui nomi del testo; la voce "Apri l'oggetto" in testa
  // al menu contestuale del frame, come AggiungiCollegamenti di zFbExpert
  FLinks := TzFbSqlLinks.Create(Self, FEditor.Editor);
  FLinks.OpenAction.ImageIndex := dx.IndiceIcona('link');

  Pulsante := FEditor.dxBarManager.AddItem(TdxBarButton);
  Pulsante.Action := FLinks.OpenAction;

  Link := FEditor.dxBarPopupMenu.ItemLinks.Insert(0);
  Link.Item := Pulsante;

  if FEditor.dxBarPopupMenu.ItemLinks.Count > 1 then
    FEditor.dxBarPopupMenu.ItemLinks[1].BeginGroup := True;
end;

procedure TzFbScriptPanel.CreateTree;
begin
  FTree := TcxTreeList.Create(Self);
  FTree.Parent := Self;
  FTree.Align := alLeft;
  FTree.Width := MulDiv(280, CurrentPPI, 96);

  FTree.OptionsView.Headers := True;
  FTree.OptionsView.ColumnAutoWidth := True;
  FTree.OptionsView.ShowRoot := False;
  FTree.OptionsData.Editing := False;
  FTree.OptionsData.Deleting := False;
  FTree.OptionsSelection.CellSelect := False;
  FTree.OptionsBehavior.Sorting := False;
  FTree.Styles.OnGetContentStyle := TreeContentStyle;
  FTree.OnFocusedNodeChanged := TreeFocusedNodeChanged;
  FTree.OnDblClick := TreeDblClick;
  FTree.OnKeyDown := TreeKeyDown;

  FColumnElement := FTree.CreateColumn;
  FColumnElement.Caption.Text := 'Struttura dello script';
  FColumnElement.Width := MulDiv(160, CurrentPPI, 96);

  FColumnOperation := FTree.CreateColumn;
  FColumnOperation.Caption.Text := 'Operazione';
  FColumnOperation.Width := MulDiv(95, CurrentPPI, 96);

  FColumnLine := FTree.CreateColumn;
  FColumnLine.Caption.Text := 'Riga';
  FColumnLine.DataBinding.ValueType := 'Integer';
  FColumnLine.Width := MulDiv(45, CurrentPPI, 96);

  // nome dell'oggetto per i collegamenti, non mostrato
  FColumnObject := FTree.CreateColumn;
  FColumnObject.Visible := False;

  FTreeMenu := TPopupMenu.Create(Self);
  FTreeMenu.Images := dx.Immagini;
  FTreeMenu.OnPopup := TreeMenuPopup;

  FMenuOpenObject := TMenuItem.Create(FTreeMenu);
  FMenuOpenObject.Caption := 'Apri l''oggetto';
  FMenuOpenObject.ShortCut := VK_F12;
  FMenuOpenObject.ImageIndex := dx.IndiceIcona('link');
  FMenuOpenObject.OnClick := MenuOpenObjectClick;
  FTreeMenu.Items.Add(FMenuOpenObject);

  FMenuGoToLine := TMenuItem.Create(FTreeMenu);
  FMenuGoToLine.Caption := 'Vai alla riga';
  FMenuGoToLine.OnClick := MenuGoToLineClick;
  FTreeMenu.Items.Add(FMenuGoToLine);

  FTree.PopupMenu := FTreeMenu;

  FTreeSplitter := TcxSplitter.Create(Self);
  FTreeSplitter.Parent := Self;
  FTreeSplitter.AlignSplitter := salLeft;
  FTreeSplitter.Control := FTree;
  FTreeSplitter.Left := FTree.Left + FTree.Width;

  FStructureTimer := TTimer.Create(Self);
  FStructureTimer.Enabled := False;
  FStructureTimer.Interval := 800;
  FStructureTimer.OnTimer := StructureTimerTimer;
end;

function TzFbScriptPanel.NewMemo(Sheet: TcxTabSheet): TcxMemo;
begin
  Result := TcxMemo.Create(Self);
  Result.Parent := Sheet;
  Result.Align := alClient;
  Result.Properties.ReadOnly := True;
  Result.Properties.ScrollBars := ssBoth;
  Result.Properties.WordWrap := False;
  Result.Style.Font.Name := 'Consolas';
end;

procedure TzFbScriptPanel.CreateBottom;
begin
  // i risultati stanno sotto con un'altezza propria, l'editor prende il
  // resto: con un'altezza fissa dell'editor, su un monitor ad alta
  // risoluzione lo script restava schiacciato in poche righe
  FBottom := TPanel.Create(Self);
  FBottom.Parent := Self;
  FBottom.Align := alBottom;
  FBottom.BevelOuter := bvNone;
  FBottom.ShowCaption := False;
  FBottom.Height := MulDiv(260, CurrentPPI, 96);

  // La fascia d'esito sta sopra le schede e resta visibile anche quando e'
  // aperto un risultato: senza, con una SELECT a meta' script non si capiva
  // se l'esecuzione era finita o si era fermata li'
  FBand := TcxLabel.Create(Self);
  FBand.Parent := FBottom;
  FBand.Align := alTop;
  FBand.AutoSize := False;
  FBand.Height := MulDiv(26, CurrentPPI, 96);
  FBand.Properties.Alignment.Vert := taVCenter;
  FBand.Style.Font.Style := [fsBold];
  FBand.Transparent := False;
  FBand.Visible := False;

  FPages := TcxPageControl.Create(Self);
  FPages.Parent := FBottom;
  FPages.Align := alClient;

  FSplitter := TcxSplitter.Create(Self);
  FSplitter.Parent := Self;
  FSplitter.AlignSplitter := salBottom;
  FSplitter.Control := FBottom;
  FSplitter.Top := FBottom.Top - 1;

  FMessagesSheet := TcxTabSheet.Create(Self);
  FMessagesSheet.PageControl := FPages;
  FMessagesSheet.Caption := 'Messaggi';

  FDataSheet := TcxTabSheet.Create(Self);
  FDataSheet.PageControl := FPages;
  FDataSheet.Caption := 'Dati';
  FDataSheet.TabVisible := False;

  FDataGrid := TzSqlResultGrid.Create(Self);
  FDataGrid.Name := 'GrigliaDati';
  FDataGrid.Parent := FDataSheet;
  FDataGrid.Align := alClient;

  FPlanSheet := TcxTabSheet.Create(Self);
  FPlanSheet.PageControl := FPages;
  FPlanSheet.Caption := 'Piano';
  FPlanMemo := NewMemo(FPlanSheet);

  FStatisticsSheet := TcxTabSheet.Create(Self);
  FStatisticsSheet.PageControl := FPages;
  FStatisticsSheet.Caption := 'Statistiche';
  FStatisticsMemo := NewMemo(FStatisticsSheet);
  FStatisticsMemo.Properties.ScrollBars := ssVertical;

  FPages.ActivePage := FMessagesSheet;
end;

procedure TzFbScriptPanel.CreateMessages;
begin
  // una griglia senza dataset, una riga per messaggio
  FMessagesGrid := TcxGrid.Create(Self);
  FMessagesGrid.Parent := FMessagesSheet;
  FMessagesGrid.Align := alClient;

  FMessagesView := FMessagesGrid.CreateView(TcxGridTableView) as TcxGridTableView;
  FMessagesGrid.Levels.Add.GridView := FMessagesView;
  FMessagesView.OptionsView.GroupByBox := False;
  FMessagesView.OptionsView.ColumnAutoWidth := True;
  FMessagesView.OptionsView.Indicator := False;
  FMessagesView.OptionsData.Editing := False;
  FMessagesView.OptionsData.Inserting := False;
  FMessagesView.OptionsData.Deleting := False;
  FMessagesView.OptionsSelection.CellSelect := False;
  // piu' righe con Maiusc/Ctrl e Ctrl+C: copia quelle scelte
  FMessagesView.OptionsSelection.MultiSelect := True;
  FMessagesView.OptionsBehavior.CellHints := True;
  FMessagesView.Styles.OnGetContentStyle := MessageContentStyle;
  FMessagesView.OnCellDblClick := MessageDblClick;

  // larghezze in pixel a 96 DPI, scalate a quelli del monitor
  FColumnMessageLine := FMessagesView.CreateColumn;
  FColumnMessageLine.Caption := 'Riga';
  FColumnMessageLine.DataBinding.ValueType := 'Integer';
  FColumnMessageLine.Width := MulDiv(55, CurrentPPI, 96);

  FColumnMessageKind := FMessagesView.CreateColumn;
  FColumnMessageKind.Caption := 'Esito';
  FColumnMessageKind.DataBinding.ValueType := 'String';
  FColumnMessageKind.Width := MulDiv(70, CurrentPPI, 96);

  FColumnMessageText := FMessagesView.CreateColumn;
  FColumnMessageText.Caption := 'Messaggio';
  FColumnMessageText.DataBinding.ValueType := 'String';
  FColumnMessageText.Width := MulDiv(600, CurrentPPI, 96);

  FColumnMessageFile := FMessagesView.CreateColumn;
  FColumnMessageFile.Caption := 'Script incluso';
  FColumnMessageFile.DataBinding.ValueType := 'String';
  FColumnMessageFile.Width := MulDiv(140, CurrentPPI, 96);

  // menu standard sulle intestazioni (ordinamento, adattamento, filtri);
  // le colonne si adattano gia' da sole alla larghezza (ColumnAutoWidth)
  FMessagesPopup := TcxGridPopupMenu.Create(Self);
  FMessagesPopup.Grid := FMessagesGrid;
  FMessagesPopup.UseBuiltInPopupMenus := True;
end;

procedure TzFbScriptPanel.EditorFormat(Sender: TObject);
begin
  FormatSqlEditor(FEditor.Editor);
end;

// ---------------------------------------------------------------------------
// Sessione
// ---------------------------------------------------------------------------

procedure TzFbScriptPanel.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  ClearResults;
  FreeSessionObjects;

  if Assigned(FSession) then
  begin
    FSession.Unsubscribe(SessionMetadataChanged);
    FSession.RemoveFreeNotification(Self);
  end;

  FSession := Value;
  FLinks.Session := Value;

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);
    FSession.Subscribe(SessionMetadataChanged);
    CreateSessionObjects;
  end;

  UpdateEditorMetadata;
end;

procedure TzFbScriptPanel.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and (AComponent = FSession) and Assigned(FSession) then
  begin
    // la sessione si sta liberando: niente Unsubscribe, la sua lista sta
    // per sparire con lei
    ClearResults;
    FreeSessionObjects;
    FSession := nil;

    if Assigned(FEditor) then
      FEditor.Metadata := FEmptyMetadata;
  end;
end;

procedure TzFbScriptPanel.SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
begin
  UpdateEditorMetadata;

  // i colori dei collegamenti dell'albero dipendono dal modello
  FTree.Invalidate;
end;

procedure TzFbScriptPanel.UpdateEditorMetadata;
begin
  if Assigned(FSession) and Assigned(FSession.Metadata) then
  begin
    // il completamento automatico dell'editor legge da qui: senza questa
    // chiamata continua a proporre gli oggetti di prima del ricaricamento
    FEditor.Metadata := FSession.Metadata;
    FEditor.BuilMetadata;
  end
  else
    FEditor.Metadata := FEmptyMetadata;
end;

procedure TzFbScriptPanel.CreateSessionObjects;
begin
  FDataSet := FSession.NewReadDataSet(Self);

  FMonitorTransaction := TFDTransaction.Create(Self);
  FMonitorTransaction.Connection := FSession.Database;
  FMonitorTransaction.Options.Isolation := xiReadCommitted;
  FMonitorTransaction.Options.ReadOnly := True;
  FMonitorTransaction.Options.AutoCommit := False;

  FMonitorQuery := TFDQuery.Create(Self);
  FMonitorQuery.Connection := FSession.Database;
  FMonitorQuery.Transaction := FMonitorTransaction;
  FMonitorQuery.SQL.Text := SqlPlanAndStatistics;
end;

procedure TzFbScriptPanel.FreeSessionObjects;
begin
  if Assigned(FDataGrid) then
    FDataGrid.Detach;

  if Assigned(FDataSheet) then
    FDataSheet.TabVisible := False;

  FreeAndNil(FMonitorQuery);
  FreeAndNil(FMonitorTransaction);
  FreeAndNil(FDataSet);
end;

// ---------------------------------------------------------------------------
// Editor
// ---------------------------------------------------------------------------

procedure TzFbScriptPanel.EditorChange(Sender: TObject);
begin
  // un testo cambiato non e' piu' quello che ha dato l'errore
  if FErrorLine > 0 then
  begin
    FErrorLine := 0;
    FEditor.Editor.Invalidate;
  end;

  RequestStructure(False);
end;

procedure TzFbScriptPanel.EditorExecute(Sender: TObject);
begin
  Execute;
end;

procedure TzFbScriptPanel.EditorPrepare(Sender: TObject);
begin
  if not Assigned(FDataSet) then
    Exit;

  FDataGrid.Detach;
  FDataSet.Active := False;
  FDataSet.Fields.Clear;
  FDataSet.SQL.Text := FEditor.SQL;
  FDataSet.Prepare;
end;

procedure TzFbScriptPanel.EditorLineColors(Sender: TObject; Line: TSynNativeInt; var Special: Boolean; var FG, BG: TColor);
begin
  if (FErrorLine > 0) and (Line = FErrorLine) then
  begin
    Special := True;
    FG := clWhite;
    BG := clRed;
  end;
end;

procedure TzFbScriptPanel.SetSQL(const SQL: string; const ExecuteNow: Boolean);
begin
  FEditor.SQL := SQL;
  RequestStructure(True);

  if ExecuteNow then
    Execute;
end;

procedure TzFbScriptPanel.GoToLine(const Line: Integer);
begin
  ShowLine(Line, True);
end;

procedure TzFbScriptPanel.ShowLine(const Line: Integer; const TakeFocus: Boolean);
begin
  if (Line < 1) or (Line > FEditor.Editor.Lines.Count) then
    Exit;

  FEditor.Editor.GotoLineAndCenter(Line);
  FEditor.Editor.Invalidate;

  if TakeFocus and FEditor.Editor.CanFocus then
    FEditor.Editor.SetFocus;
end;

function TzFbScriptPanel.TextToExecute(out StartLine: Integer; out SelectionOnly: Boolean): string;
begin
  SelectionOnly := FEditor.Editor.SelAvail;

  if SelectionOnly then
  begin
    Result := FEditor.Editor.SelText;
    StartLine := FEditor.Editor.BlockBegin.Line;
  end
  else
  begin
    Result := FEditor.SQL;
    StartLine := 1;
  end;
end;

// ---------------------------------------------------------------------------
// Albero della struttura
// ---------------------------------------------------------------------------

// Immediately: dopo aver caricato un testo, senza aspettare la pausa
procedure TzFbScriptPanel.RequestStructure(const Immediately: Boolean);
begin
  FStructureDirty := True;
  FStructureTimer.Enabled := False;

  if Immediately then
  begin
    if Showing then
      UpdateStructure;
  end
  else
    FStructureTimer.Enabled := True;
end;

procedure TzFbScriptPanel.StructureTimerTimer(Sender: TObject);
begin
  FStructureTimer.Enabled := False;

  // un pannello nascosto resta "sporco" e si aggiorna quando torna in vista
  if Showing then
    UpdateStructure;
end;

procedure TzFbScriptPanel.CMShowingChanged(var Message: TMessage);
begin
  inherited;

  if Showing and FStructureDirty and not (csDestroying in ComponentState) then
    UpdateStructure;
end;

procedure TzFbScriptPanel.RefreshStructure;
begin
  UpdateStructure;
end;

procedure TzFbScriptPanel.UpdateStructure;
var
  Nodes: TzFbStruttura;
  Node: TzFbNodoStruttura;
  Category, ObjectNode, Element, Focus: TcxTreeListNode;
  Opened: TStringList;
  FocusKey, CategoryKey: string;
  FirstTime: Boolean;
  Index, Inner: Integer;

  function CategoryName(Item: TcxTreeListNode): string;
  var
    Text: string;
  begin
    // il nome della categoria porta il conteggio, che cambia: se ne ricorda
    // il solo nome
    Text := VarToStr(Item.Values[FColumnElement.ItemIndex]);
    Result := Copy(Text, 1, Pos(' (', Text) - 1);
  end;

begin
  FStructureDirty := False;

  // Un testo che non si riesce a dividere non deve disturbare chi scrive:
  // l'albero resta com'era
  try
    Nodes := AnalizzaStruttura(FEditor.SQL);
  except
    Exit;
  end;

  FUpdatingStructure := True;
  Opened := TStringList.Create;
  FTree.BeginUpdate;
  try
    Opened.CaseSensitive := False;
    Opened.Sorted := True;
    Opened.Duplicates := dupIgnore;

    // Cosa era aperto e dove era il cursore, per ritrovarli dopo la
    // ricostruzione: un albero che si richiude a ogni tasto non si usa
    FirstTime := FTree.Root.Count = 0;
    FocusKey := '';

    if Assigned(FTree.FocusedNode) then
      FocusKey := VarToStr(FTree.FocusedNode.Values[FColumnElement.ItemIndex]);

    for Index := 0 to FTree.Root.Count - 1 do
    begin
      Category := FTree.Root.Items[Index];
      CategoryKey := CategoryName(Category);

      if Category.Expanded then
        Opened.Add(CategoryKey);

      for Inner := 0 to Category.Count - 1 do
        if Category.Items[Inner].Expanded then
          Opened.Add(CategoryKey + '|' + VarToStr(Category.Items[Inner].Values[FColumnElement.ItemIndex]));
    end;

    FTree.Clear;

    Category := nil;
    ObjectNode := nil;
    Focus := nil;

    for Node in Nodes do
    begin
      case Node.Livello of
        0:
          begin
            Category := FTree.Add;
            Element := Category;
          end;
        1:
          begin
            ObjectNode := Category.AddChild;
            Element := ObjectNode;
          end;
      else
        Element := ObjectNode.AddChild;
      end;

      Element.Values[FColumnElement.ItemIndex] := Node.Testo;
      Element.Values[FColumnOperation.ItemIndex] := Node.Operazione;
      Element.Values[FColumnLine.ItemIndex] := Node.Riga;
      Element.Values[FColumnObject.ItemIndex] := Node.Oggetto;

      if (FocusKey <> '') and (Node.Livello > 0) and (Node.Testo = FocusKey) then
        Focus := Element;
    end;

    // L'apertura si imposta ora e non alla creazione dei nodi: un nodo
    // ancora senza figli resta chiuso. Le categorie nascono aperte (e' il
    // riepilogo che si cerca), gli oggetti chiusi.
    for Index := 0 to FTree.Root.Count - 1 do
    begin
      Category := FTree.Root.Items[Index];
      CategoryKey := CategoryName(Category);
      Category.Expanded := FirstTime or (Opened.IndexOf(CategoryKey) >= 0);

      for Inner := 0 to Category.Count - 1 do
        Category.Items[Inner].Expanded := Opened.IndexOf(CategoryKey + '|' + VarToStr(Category.Items[Inner].Values[FColumnElement.ItemIndex])) >= 0;
    end;

    if Assigned(Focus) then
      Focus.Focused := True;
  finally
    FTree.EndUpdate;
    Opened.Free;
    FUpdatingStructure := False;
  end;
end;

function TzFbScriptPanel.NodeLine(Node: TcxTreeListNode): Integer;
var
  Value: Variant;
begin
  Result := 0;

  if not Assigned(Node) then
    Exit;

  Value := Node.Values[FColumnLine.ItemIndex];

  if not VarIsNull(Value) and not VarIsEmpty(Value) then
    Result := Value;
end;

function TzFbScriptPanel.NodeTarget(Node: TcxTreeListNode; out Target: TzFbSqlLinkTarget): Boolean;
var
  Name: string;
begin
  Result := False;

  if not Assigned(Node) or not Assigned(FSession) then
    Exit;

  Name := VarToStr(Node.Values[FColumnObject.ItemIndex]);

  if Name = '' then
    Exit;

  // lo script toglie le virgolette ai nomi: prima come nome normale, poi
  // come nome fra virgolette, che conserva maiuscole e minuscole
  Result := FLinks.Find(Name, Target) or FLinks.Find('"' + Name.Replace('"', '""') + '"', Target);
end;

function TzFbScriptPanel.OpenNodeObject(Node: TcxTreeListNode): Boolean;
var
  Target: TzFbSqlLinkTarget;
begin
  Result := NodeTarget(Node, Target) and FLinks.Open(Target);

  if not Result then
    MessageBeep(MB_ICONWARNING);
end;

procedure TzFbScriptPanel.TreeFocusedNodeChanged(Sender: TcxCustomTreeList; APrevFocusedNode, AFocusedNode: TcxTreeListNode);
begin
  // la ricostruzione sposta il fuoco: l'editor, mentre si scrive, non deve
  // saltare altrove
  if FUpdatingStructure or not Assigned(AFocusedNode) then
    Exit;

  ShowLine(NodeLine(AFocusedNode), False);
end;

procedure TzFbScriptPanel.TreeDblClick(Sender: TObject);
begin
  if not Assigned(FTree.FocusedNode) then
    Exit;

  // Ctrl+doppio clic apre l'oggetto, come Ctrl+clic nell'editor
  if GetKeyState(VK_CONTROL) < 0 then
    OpenNodeObject(FTree.FocusedNode)
  else
    ShowLine(NodeLine(FTree.FocusedNode), True);
end;

procedure TzFbScriptPanel.TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if not Assigned(FTree.FocusedNode) then
    Exit;

  if Key = VK_RETURN then
  begin
    ShowLine(NodeLine(FTree.FocusedNode), True);
    Key := 0;
  end
  else if Key = VK_F12 then
  begin
    OpenNodeObject(FTree.FocusedNode);
    Key := 0;
  end;
end;

procedure TzFbScriptPanel.TreeContentStyle(Sender: TcxCustomTreeList; AColumn: TcxTreeListColumn; ANode: TcxTreeListNode; var AStyle: TcxStyle);
var
  Target: TzFbSqlLinkTarget;
begin
  if not Assigned(ANode) then
    Exit;

  // le categorie in grassetto, i nomi che il modello riconosce nel colore
  // dei collegamenti
  if ANode.Level = 0 then
    AStyle := FStyleBold
  else if (AColumn = FColumnElement) and NodeTarget(ANode, Target) then
    AStyle := FStyleLink;
end;

procedure TzFbScriptPanel.TreeMenuPopup(Sender: TObject);
var
  Target: TzFbSqlLinkTarget;
begin
  FMenuOpenObject.Enabled := NodeTarget(FTree.FocusedNode, Target);
  FMenuGoToLine.Enabled := NodeLine(FTree.FocusedNode) > 0;
end;

procedure TzFbScriptPanel.MenuGoToLineClick(Sender: TObject);
begin
  ShowLine(NodeLine(FTree.FocusedNode), True);
end;

procedure TzFbScriptPanel.MenuOpenObjectClick(Sender: TObject);
begin
  OpenNodeObject(FTree.FocusedNode);
end;

// ---------------------------------------------------------------------------
// Esecuzione
// ---------------------------------------------------------------------------

procedure TzFbScriptPanel.Execute;
var
  Statements: TzFbIstruzioniScript;
  Text: string;
  StartLine: Integer;
  SelectionOnly: Boolean;
begin
  if FExecuting then
    Exit;

  if not Assigned(FSession) or not FSession.Connected then
  begin
    ShowFailure('la sessione non e'' collegata');
    Exit;
  end;

  Text := TextToExecute(StartLine, SelectionOnly);

  if Trim(Text) = '' then
    Exit;

  FEditor.ClearLog;
  FPlanMemo.Lines.Clear;
  FStatisticsMemo.Lines.Clear;

  // IsSelect del frame guarda solo la prima parola: uno script che comincia
  // con una SELECT finirebbe intero sul cursore. La SELECT singola e' un
  // testo con una sola istruzione.
  Statements := DividiScript(Text);

  if not SelectionOnly and (Length(Statements) = 1) and FEditor.IsSelect then
    ExecuteSelect(Statements[0].Testo)
  else
    ExecuteScript(Text, StartLine, SelectionOnly);

  if Assigned(FOnExecuted) then
    FOnExecuted(Self);
end;

procedure TzFbScriptPanel.ClearResults;
begin
  if Assigned(FResults) then
    FResults.Clear;
end;

procedure TzFbScriptPanel.PrepareExecution(const Description: string);
begin
  FErrorLine := 0;
  FEditor.Editor.Invalidate;

  FPages.ActivePage := FMessagesSheet;
  ClearResults;

  FDataGrid.Detach;
  FDataSheet.TabVisible := False;

  FMessagesView.DataController.RecordCount := 0;

  FDescription := Description;
  Band(Description + '...', ColorBandRunning);
  SetState(spsRunning);
end;

procedure TzFbScriptPanel.ExecuteSelect(const SQL: string);
var
  Stopwatch: TStopwatch;
begin
  PrepareExecution('SELECT su ' + FSession.Caption);
  // nella griglia dei messaggi basta la prima riga dell'istruzione
  AddMessage(tmIstruzione, '', 1, Trim(SQL).Split([#13, #10])[0]);

  Stopwatch := TStopwatch.StartNew;
  try
    FDataSet.Active := False;
    FDataSet.Fields.Clear;
    FDataSet.SQL.Text := SQL;
    FDataSet.Active := True;
  except
    on E: Exception do
    begin
      AddMessage(tmErrore, '', 1, TestoErroreScript(E));
      Band(Format('ERRORE: %s  -  %s', [TestoErroreScript(E).Replace(sLineBreak, ' '), FDescription]), ColorBandError);
      SetState(spsErrors);
      Exit;
    end;
  end;

  Stopwatch.Stop;

  FLastMilliseconds := Stopwatch.ElapsedMilliseconds;
  FLastRows := FDataSet.RecordCount;

  FDataGrid.Attach(FDataSet);
  // la modificabilita' la dichiara il cursore Firebird, non una
  // configurazione salvata: su una query estemporanea e' l'unica fonte
  FDataGrid.SetEditing(FDataSet.CanInsert, FDataSet.CanUpdate, FDataSet.CanDelete);
  FDataSheet.TabVisible := True;
  FPages.ActivePage := FDataSheet;

  AddMessage(tmEsito, '', 1, Format('%d righe - %d ms', [FLastRows, FLastMilliseconds]));
  Band(Format('COMPLETATO: %d righe  -  %s, %d ms', [FLastRows, FDescription, FLastMilliseconds]), ColorBandSucceeded);
  SetState(spsSucceeded);

  ReadPlanAndStatistics;
end;

procedure TzFbScriptPanel.ExecuteScript(const Text: string; const StartLine: Integer; const SelectionOnly: Boolean);
var
  Executor: TzFbEsecutoreScript;
  Outcome: TzFbEsitoEsecuzione;
  PreviousMessage: TzFbEventoMessaggioScript;
  PreviousResult: TzFbEventoRisultatoScript;
  PreviousProgress: TNotifyEvent;
begin
  PrepareExecution(IfThen(SelectionOnly, 'Selezione', 'Script') + ' su ' + FSession.Caption);

  // l'esecutore e' della sessione e lo usano anche le altre finestre: i
  // gestori si rimettono come erano
  Executor := FSession.ScriptExecutor;
  PreviousMessage := Executor.OnMessaggio;
  PreviousResult := Executor.OnRisultato;
  PreviousProgress := Executor.OnAvanzamento;
  Executor.OnMessaggio := ExecutorMessage;
  Executor.OnRisultato := ExecutorResult;
  Executor.OnAvanzamento := ExecutorProgress;

  FExecuting := True;

  // durante lo script gli aggiornamenti delle azioni non girano: l'ospite
  // accende qui il suo comando di interruzione
  if Assigned(FOnExecutionStart) then
    FOnExecutionStart(Self);

  try
    try
      Outcome := Executor.EseguiTesto(Text, '', StartLine, TzFbImpostazioniEsecuzione.Predefinite);
    except
      // connessione caduta o rifiutata: l'esecuzione non e' partita
      on E: Exception do
      begin
        ShowFailure(TestoErroreScript(E));
        Exit;
      end;
    end;
  finally
    FExecuting := False;
    Executor.OnMessaggio := PreviousMessage;
    Executor.OnRisultato := PreviousResult;
    Executor.OnAvanzamento := PreviousProgress;
  end;

  FLastMilliseconds := Outcome.Millisecondi;
  FLastRows := 0;

  ShowOutcome(Outcome);

  // l'errore di uno script incluso con INPUT non e' una riga di questo
  // editor
  if (Outcome.Errori > 0) and (Outcome.FileErrore = '') and (Outcome.RigaErrore > 0) then
  begin
    FErrorLine := Outcome.RigaErrore;
    ShowLine(FErrorLine, False);
  end;
end;

procedure TzFbScriptPanel.Band(const Text: string; const Color: TColor);
begin
  FBand.Caption := '  ' + Text;
  FBand.Style.Color := Color;
  FBand.Style.TextColor := clWhite;
  FBand.Visible := True;
  FBand.Update;
end;

procedure TzFbScriptPanel.ShowFailure(const Reason: string);
begin
  Band('NON ESEGUITO: ' + Reason.Replace(sLineBreak, ' '), ColorBandError);
  FPages.ActivePage := FMessagesSheet;
  SetState(spsErrors);
end;

procedure TzFbScriptPanel.ShowOutcome(const Outcome: TzFbEsitoEsecuzione);
var
  Text, Results: string;
  Color: TColor;
begin
  if Outcome.Risultati = 1 then
    Results := ', 1 risultato'
  else if Outcome.Risultati > 1 then
    Results := Format(', %d risultati', [Outcome.Risultati])
  else
    Results := '';

  // Un testo per caso, che dice in una riga se e' finito e cosa e' rimasto
  // nel database: e' la domanda che ci si fa guardando i risultati
  if Outcome.Interrotta then
  begin
    Text := Format('INTERROTTO dopo %d istruzioni: transazione annullata', [Outcome.Eseguite]);
    Color := ColorBandWarning;
  end
  else if Outcome.Errori > 0 then
  begin
    if Outcome.Fermata then
      Text := Format('FERMATO ALL''ERRORE della riga %d: transazione annullata, le istruzioni successive non sono state eseguite',
        [Outcome.RigaErrore])
    else
      Text := Format('FINITO CON %s (proseguito dopo gli errori): confermato quello che e'' riuscito',
        [IfThen(Outcome.Errori = 1, '1 ERRORE', Format('%d ERRORI', [Outcome.Errori]))]);
    Color := ColorBandError;
  end
  else if Outcome.Annullata then
  begin
    Text := Format('FINITO con QUIT: %d istruzioni eseguite%s, transazione annullata', [Outcome.Eseguite, Results]);
    Color := ColorBandWarning;
  end
  else
  begin
    Text := Format('COMPLETATO: %d istruzioni eseguite%s', [Outcome.Eseguite, Results]);
    Color := ColorBandSucceeded;
  end;

  Band(Format('%s  -  %s, %d ms', [Text, FDescription, Outcome.Millisecondi]), Color);

  if Outcome.Interrotta or (Outcome.Annullata and (Outcome.Errori = 0)) then
    SetState(spsWarning)
  else if Outcome.Errori > 0 then
    SetState(spsErrors)
  else
    SetState(spsSucceeded);

  // la scheda si sceglie a fine esecuzione: l'errore nei messaggi, se tutto
  // e' andato il primo risultato
  if (Outcome.Errori = 0) and not Outcome.Interrotta and (FResults.Count > 0) then
    FPages.ActivePage := FResults[0].Sheet
  else
    FPages.ActivePage := FMessagesSheet;
end;

procedure TzFbScriptPanel.SetState(const Value: TzFbScriptPanelState);
begin
  FState := Value;
end;

procedure TzFbScriptPanel.ExecutorMessage(Sender: TObject; Tipo: TzFbTipoMessaggioScript; const NomeFile: string; Riga: Integer; const Testo: string);
begin
  AddMessage(Tipo, NomeFile, Riga, Testo);
end;

// Fra un'istruzione e l'altra, quando il thread del server e' fermo e la
// connessione e' libera: la finestra si ridisegna e il clic su Interrompi
// arriva prima dell'istruzione successiva.
procedure TzFbScriptPanel.ExecutorProgress(Sender: TObject);
begin
  Application.ProcessMessages;
end;

procedure TzFbScriptPanel.AddMessage(Kind: TzFbTipoMessaggioScript; const FileName: string; Line: Integer; const Text: string);
var
  Index: Integer;
begin
  // l'istruzione e il suo esito stanno sulla stessa riga della griglia:
  // l'esito completa quella dell'istruzione appena aggiunta
  Index := FMessagesView.DataController.RecordCount - 1;

  if (Kind in [tmEsito, tmErrore, tmAvviso]) and (Index >= 0) and (VarToStr(FMessagesView.DataController.Values[Index, MessageKindIndex]) = '') and
    (FMessagesView.DataController.Values[Index, MessageLineIndex] = Line) then
  begin
    FMessagesView.DataController.Values[Index, MessageKindIndex] := MessageKindNames[Kind];
    FMessagesView.DataController.Values[Index, MessageTextIndex] := VarToStr(FMessagesView.DataController.Values[Index, MessageTextIndex]) + '  ->  ' +
      Text.Replace(sLineBreak, ' | ');
  end
  else
  begin
    Index := FMessagesView.DataController.AppendRecord;

    if Line > 0 then
      FMessagesView.DataController.Values[Index, MessageLineIndex] := Line;

    FMessagesView.DataController.Values[Index, MessageKindIndex] := MessageKindNames[Kind];
    FMessagesView.DataController.Values[Index, MessageTextIndex] := Text.Replace(sLineBreak, ' | ');
    FMessagesView.DataController.Values[Index, MessageFileIndex] := ExtractFileName(FileName);
  end;

  FMessagesView.DataController.FocusedRecordIndex := Index;

  if FExecuting and (Kind = tmIstruzione) and (Line > 0) then
    Band(Format('%s: riga %d...', [FDescription, Line]), ColorBandRunning);
end;

procedure TzFbScriptPanel.ExecutorResult(Sender: TObject; const NomeFile: string; Riga: Integer; const TestoIstruzione: string; DataSet: TDataSet;
  Tagliato: Boolean; Millisecondi: Int64);
var
  Item: TzFbScriptResult;
  Field: TField;
begin
  Item := TzFbScriptResult.Create;
  FResults.Add(Item);

  // le righe lette dal cursore passano in memoria: il cursore si chiude
  // subito dopo, la griglia resta consultabile finche' non si riesegue
  Item.Data := TFDMemTable.Create(nil);
  Item.Data.Data := (DataSet as TFDDataSet).Data;
  Item.Data.ResourceOptions.SilentMode := True;

  // la riga in piu' letta per sapere che ce n'erano altre
  if Tagliato then
  begin
    Item.Data.Last;
    Item.Data.Delete;
  end;

  // NUMERIC e DECIMAL con tutti i decimali della scala: un importo si
  // legge 1.234,50, non 1234,5
  for Field in Item.Data.Fields do
    if (Field is TFMTBCDField) and (TFMTBCDField(Field).Size > 0) then
      TFMTBCDField(Field).DisplayFormat := '#,##0.' + StringOfChar('0', TFMTBCDField(Field).Size)
    else if (Field is TBCDField) and (TBCDField(Field).Size > 0) then
      TBCDField(Field).DisplayFormat := '#,##0.' + StringOfChar('0', TBCDField(Field).Size);

  Item.Data.First;

  // prima del piano: le schede dei risultati stanno fra Dati e Piano
  Item.Sheet := TcxTabSheet.Create(nil);
  Item.Sheet.PageControl := FPages;
  Item.Sheet.PageIndex := FPlanSheet.PageIndex;
  Item.Sheet.Caption := Format('Riga %d (%d%s)', [Riga, Item.Data.RecordCount, IfThen(Tagliato, '+', '')]);
  Item.Sheet.Hint := TestoIstruzione;

  Item.Grid := TzSqlResultGrid.Create(nil);
  Item.Grid.Name := '';
  Item.Grid.Parent := Item.Sheet;
  Item.Grid.Align := alClient;
  Item.Grid.Attach(Item.Data);
  Item.Grid.SetEditing(False, False, False);

  // la scheda da mostrare la sceglie ShowOutcome a fine esecuzione:
  // passare a un risultato a meta' script faceva pensare che fosse finito
end;

procedure TzFbScriptPanel.MessageContentStyle(Sender: TcxCustomGridTableView; ARecord: TcxCustomGridRecord; AItem: TcxCustomGridTableItem; var AStyle: TcxStyle);
var
  Kind: string;
begin
  if not Assigned(ARecord) then
    Exit;

  Kind := VarToStr(ARecord.Values[MessageKindIndex]);

  if Kind = MessageKindNames[tmErrore] then
    AStyle := FStyleError
  else if Kind = MessageKindNames[tmAvviso] then
    AStyle := FStyleWarning
  else if Kind = MessageKindNames[tmRiepilogo] then
    AStyle := FStyleBold;
end;

procedure TzFbScriptPanel.MessageDblClick(Sender: TcxCustomGridTableView; ACellViewInfo: TcxGridTableDataCellViewInfo; AButton: TMouseButton; AShift: TShiftState;
  var AHandled: Boolean);
var
  Line: Variant;
  IncludedFile: string;
begin
  Line := ACellViewInfo.GridRecord.Values[MessageLineIndex];
  IncludedFile := VarToStr(ACellViewInfo.GridRecord.Values[MessageFileIndex]);

  // le righe degli script inclusi con INPUT non sono righe di questo
  // editor
  if VarIsNull(Line) or VarIsEmpty(Line) or (IncludedFile <> '') then
    Exit;

  ShowLine(Line, True);
  AHandled := True;
end;

// ---------------------------------------------------------------------------
// Piano di esecuzione e statistiche
//
// FireDAC non espone il piano per Firebird: si legge da MON$STATEMENTS, che
// dalla versione 3 riporta MON$EXPLAINED_PLAN. Si prende l'ultima istruzione
// preparata su questa connessione escludendo quella di monitoraggio, che
// porta il marcatore in un commento.
//
// La lettura avviene su una transazione propria, aperta e chiusa a ogni
// richiesta: dentro una stessa transazione le tabelle MON$ restituiscono
// sempre la fotografia scattata alla prima lettura.
// ---------------------------------------------------------------------------

procedure TzFbScriptPanel.ReadPlan;
begin
  ReadPlanAndStatistics;

  FPages.ActivePage := FPlanSheet;
end;

procedure TzFbScriptPanel.ReadPlanAndStatistics;
begin
  if not Assigned(FMonitorQuery) then
    Exit;

  try
    if FMonitorTransaction.Active then
      FMonitorTransaction.Commit;

    FMonitorTransaction.StartTransaction;
    try
      FMonitorQuery.Open;
      try
        if FMonitorQuery.IsEmpty then
        begin
          FPlanMemo.Lines.Text := 'Piano non disponibile per questa istruzione.';
          ShowStatistics(0, 0, 0, 0, 0, 0, False);
          Exit;
        end;

        FPlanMemo.Lines.Text := FMonitorQuery.FieldByName('MON$EXPLAINED_PLAN').AsString;

        ShowStatistics( //
          FMonitorQuery.FieldByName('MON$PAGE_READS').AsLargeInt, //
          FMonitorQuery.FieldByName('MON$PAGE_WRITES').AsLargeInt, //
          FMonitorQuery.FieldByName('MON$PAGE_FETCHES').AsLargeInt, //
          FMonitorQuery.FieldByName('MON$PAGE_MARKS').AsLargeInt, //
          FMonitorQuery.FieldByName('MON$RECORD_SEQ_READS').AsLargeInt, //
          FMonitorQuery.FieldByName('MON$RECORD_IDX_READS').AsLargeInt, //
          True);
      finally
        FMonitorQuery.Close;
      end;
    finally
      if FMonitorTransaction.Active then
        FMonitorTransaction.Commit;
    end;
  except
    on E: Exception do
    begin
      // il piano e' un di piu': su Firebird 2.5, o senza il permesso di
      // leggere le tabelle MON$, il pannello deve restare utilizzabile
      FPlanMemo.Lines.Text := 'Piano non leggibile: ' + E.Message;
      ShowStatistics(0, 0, 0, 0, 0, 0, False);
    end;
  end;
end;

procedure TzFbScriptPanel.ShowStatistics(const PageReads, PageWrites, PageFetches, PageMarks, SequentialReads, IndexedReads: Int64; const Available: Boolean);
begin
  FStatisticsMemo.Lines.BeginUpdate;
  try
    FStatisticsMemo.Lines.Clear;

    FStatisticsMemo.Lines.Add(Format('Tempo di esecuzione .... %d ms', [FLastMilliseconds]));
    FStatisticsMemo.Lines.Add(Format('Righe restituite ....... %d', [FLastRows]));

    if not Available then
    begin
      FStatisticsMemo.Lines.Add('');
      FStatisticsMemo.Lines.Add('Contatori del server non disponibili.');
      Exit;
    end;

    FStatisticsMemo.Lines.Add('');
    FStatisticsMemo.Lines.Add(Format('Letture sequenziali .... %d', [SequentialReads]));
    FStatisticsMemo.Lines.Add(Format('Letture da indice ...... %d', [IndexedReads]));
    FStatisticsMemo.Lines.Add('');
    FStatisticsMemo.Lines.Add(Format('Pagine lette ........... %d', [PageReads]));
    FStatisticsMemo.Lines.Add(Format('Pagine scritte ......... %d', [PageWrites]));
    FStatisticsMemo.Lines.Add(Format('Pagine recuperate ...... %d', [PageFetches]));
    FStatisticsMemo.Lines.Add(Format('Pagine marcate ......... %d', [PageMarks]));
  finally
    FStatisticsMemo.Lines.EndUpdate;
  end;
end;

// ---------------------------------------------------------------------------
// Proprieta'
// ---------------------------------------------------------------------------

function TzFbScriptPanel.GetResultsHeight: Integer;
begin
  Result := FBottom.Height;
end;

procedure TzFbScriptPanel.SetResultsHeight(const Value: Integer);
begin
  if Value > 0 then
    FBottom.Height := Value;
end;

function TzFbScriptPanel.GetStructureWidth: Integer;
begin
  Result := FTree.Width;
end;

procedure TzFbScriptPanel.SetStructureWidth(const Value: Integer);
begin
  if Value > 0 then
    FTree.Width := Value;
end;

function TzFbScriptPanel.GetResultCount: Integer;
begin
  Result := FResults.Count;
end;

end.
