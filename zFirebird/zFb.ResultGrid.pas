// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-15
// ---------------------------------------------------------------------------
unit zFb.ResultGrid;

// Griglia leggera su un TDataSet qualunque.
//
// Nasce come alternativa a TzDbView per i casi in cui non esiste un modello
// LZ: TzDbView richiede un TzSystem e lo usa in punti non protetti dal
// riferimento nullo (zDbView.pas righe 959, 986, 1476, 2183), quindi si porta
// dietro dizionario dei domini, configurazione salvata delle viste, scheda di
// dettaglio e permessi. Su una query estemporanea niente di tutto questo
// esiste.
//
// Qui le colonne nascono dai campi del dataset e basta. Cosa resta fuori
// rispetto a TzDbView: dizionario dei domini, filtri configurabili salvati,
// formattazione condizionale, scheda di dettaglio, permessi.
//
// Non dipende da Firebird ne' da zFbDataSet: si aggancia a un TDataSet, cosi'
// serve anche per le griglie di sola lettura sulle tabelle MON$.
//
// Dal 2026-11-13 (fase 3 dell'architettura riusabile di zFbExpert) sta in
// zPack\zFirebird: e' la stessa griglia che zFbExpert chiamava TzGrid, con le
// icone dalla lista unica dx.Immagini; le copie in zFbScript e in GestyTools
// (identiche fra loro, senza icone) passano a questa nelle fasi 7 e 8.
//
// Dal 2026-11-15 la griglia ha un TcxGridPopupMenu: sulle intestazioni, sul
// piede e sull'area di raggruppamento i menu standard di DevExpress
// (ordinamento, raggruppamento, adattamento, totali), sulle celle un menu con
// i comandi della barra. L'adattamento delle colonne, che chiede una griglia
// gia' disegnata, se la griglia non e' visibile (scheda non ancora aperta)
// si rimanda al momento in cui compare.

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Actions,
  System.IniFiles,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Dialogs,
  Vcl.ActnList,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  Vcl.Clipbrd,
  Data.DB,
  cxGraphics,
  cxControls,
  cxLookAndFeels,
  cxLookAndFeelPainters,
  cxContainer,
  cxEdit,
  cxClasses,
  cxStyles,
  cxCustomData,
  cxFilter,
  cxData,
  cxDataStorage,
  cxNavigator,
  cxDBData,
  cxTextEdit,
  cxMemo,
  cxGridLevel,
  cxGridCustomView,
  cxGridCustomTableView,
  cxGridTableView,
  cxGridDBTableView,
  cxGrid,
  cxGridCustomPopupMenu,
  cxGridPopupMenu,
  dxCore,
  dxBar,
  dxScrollbarAnnotations,
  dxDateRanges;

const
  // messaggio con cui la griglia rimanda l'adattamento delle colonne a dopo
  // il primo disegno
  WM_ZFB_ADATTA_COLONNE = WM_USER + 7301;

type
  TzSqlResultGridCellEvent =procedure(Sender: TObject; Column: TcxGridDBColumn; Field: TField) of object;

  TzSqlResultGrid = class(TFrame)
    dockTop: TdxBarDockControl;
    cxGrid: TcxGrid;
    GridView: TcxGridDBTableView;
    GridLevel: TcxGridLevel;
    DataSource: TDataSource;
    ActionList: TActionList;
    SaveDialog: TSaveDialog;
    actAdattaLarghezza: TAction;
    actRigaFiltri: TAction;
    actRicerca: TAction;
    actRaggruppamento: TAction;
    actPiePagina: TAction;
    actCopiaCella: TAction;
    actCopiaRiga: TAction;
    actImpostaNull: TAction;
    actImpostaVuoto: TAction;
    actVediValore: TAction;
    actEsportaExcel: TAction;
    actEsportaCsv: TAction;
    actEsportaHtml: TAction;
    procedure actAdattaLarghezzaExecute(Sender: TObject);
    procedure actCopiaCellaExecute(Sender: TObject);
    procedure actCopiaRigaExecute(Sender: TObject);
    procedure actEsportaCsvExecute(Sender: TObject);
    procedure actEsportaExcelExecute(Sender: TObject);
    procedure actEsportaHtmlExecute(Sender: TObject);
    procedure actImpostaNullExecute(Sender: TObject);
    procedure actImpostaVuotoExecute(Sender: TObject);
    procedure actPiePaginaExecute(Sender: TObject);
    procedure actRaggruppamentoExecute(Sender: TObject);
    procedure actRicercaExecute(Sender: TObject);
    procedure actRigaFiltriExecute(Sender: TObject);
    procedure actVediValoreExecute(Sender: TObject);
    procedure ActionListUpdate(Action: TBasicAction; var Handled: Boolean);
    procedure GridViewCellDblClick(Sender: TcxCustomGridTableView; ACellViewInfo: TcxGridTableDataCellViewInfo; AButton: TMouseButton; AShift: TShiftState; var AHandled: Boolean);
  private
    FBarManager: TdxBarManager;
    FBar: TdxBar;
    FDataSet: TDataSet;
    FOnCellDblClick: TzSqlResultGridCellEvent;
    FShowToolbar: Boolean;
    FPopupGriglia: TcxGridPopupMenu;
    FMenuCelle: TdxBarPopupMenu;
    // adattamento chiesto quando la griglia non era ancora visibile
    FAdattamentoInSospeso: Boolean;
    // vero mentre si esegue l'adattamento rimandato: evita di rimandarlo
    // ancora all'infinito
    FAdattamentoDaMessaggio: Boolean;

    procedure CreateBar;
    procedure CreaMenuContestuale;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
    procedure WMAdattaColonne(var Message: TMessage); message WM_ZFB_ADATTA_COLONNE;
    // icone delle azioni della griglia dalla lista unica dx.Immagini
    procedure AssegnaIcone;
    function FocusedColumn: TcxGridDBColumn;
    function FocusedField: TField;
    procedure SetShowToolbar(const Value: Boolean);
    function EsportaChiediNomeFile(const Descrizione, Estensione: string; out FileName: string): Boolean;
    procedure ModificaCampoFocalizzato(const Vuoto: Boolean);
  public
    constructor Create(aOwner: TComponent); override;

    // Aggancia il dataset e ricostruisce le colonne dai suoi campi.
    procedure Attach(aDataSet: TDataSet);
    procedure Detach;

    procedure RebuildColumns;
    procedure ApplyBestFit;

    // Modificabilita': la decide il chiamante, che e' l'unico a sapere se il
    // cursore e' aggiornabile. Qui non si interroga il modello dei metadati.
    procedure SetEditing(const CanInsert, CanUpdate, CanDelete: Boolean);

    // Disposizione delle colonne. Su una query estemporanea le colonne
    // cambiano a ogni esecuzione: se il ripristino non corrisponde ai campi
    // presenti, DevExpress solleva un errore, quindi LoadLayout torna False e
    // ricostruisce le colonne invece di propagarlo.
    procedure SaveLayout(const FileName, Chiave: string);
    function LoadLayout(const FileName, Chiave: string): Boolean;

    // Mostra il contenuto per esteso del campo focalizzato: serve per i campi
    // lunghi e per i BLOB di testo, illeggibili nella cella.
    procedure MostraValoreCampo(Field: TField);

    property DataSet: TDataSet read FDataSet;
    property BarManager: TdxBarManager read FBarManager;
    property Bar: TdxBar read FBar;
    // menu contestuale della griglia: chi ospita la griglia puo' aggiungere
    // voci a MenuCelle (TdxBarPopupMenu sul BarManager della griglia)
    property PopupGriglia: TcxGridPopupMenu read FPopupGriglia;
    property MenuCelle: TdxBarPopupMenu read FMenuCelle;
  published
    property ShowToolbar: Boolean read FShowToolbar write SetShowToolbar default True;
    property OnCellDblClick: TzSqlResultGridCellEvent read FOnCellDblClick write FOnCellDblClick;
  end;

implementation

uses
  System.StrUtils,
  cxExport,
  cxGridExportLink,
  zdx,
  zBaseLib,
  zMsg;

{$R *.dfm}

constructor TzSqlResultGrid.Create(aOwner: TComponent);
begin
  inherited;

  FShowToolbar := True;

  AssegnaIcone;

  CreateBar;

  CreaMenuContestuale;

  // il frame non passa da TzFbChildForm: ActionList e barra dei pulsanti,
  // creata in CreateBar, si collegano qui alla lista unica di icone
  dx.AgganciaImmagini(Self);
end;

procedure TzSqlResultGrid.AssegnaIcone;

  procedure Icona(Azione: TAction; const Nome: string);
  begin
    Azione.ImageIndex := dx.IndiceIcona(Nome);
  end;

begin
  // nomi dei file svg della lista unica dx.Immagini, senza estensione
  Icona(actAdattaLarghezza, 'bestfit');
  Icona(actRigaFiltri, 'actions_filter');
  Icona(actRicerca, 'actions_find');
  Icona(actRaggruppamento, 'group');
  Icona(actPiePagina, 'autosum');
  Icona(actCopiaCella, 'copy');
  Icona(actCopiaRiga, 'actions_copy');
  Icona(actVediValore, 'zoom');
  Icona(actImpostaNull, 'delete_dismiss');
  // emptyspace di DevExpress e' un svg senza disegno: la gomma dice "svuota"
  Icona(actImpostaVuoto, 'clear');
  Icona(actEsportaExcel, 'exporttoxlsx');
  Icona(actEsportaCsv, 'exporttocsv');
  Icona(actEsportaHtml, 'export');
end;

procedure TzSqlResultGrid.CreateBar;

  procedure Aggiungi(Action: TBasicAction; const IniziaGruppo: Boolean = False);
  var
    Pulsante: TdxBarButton;
    Collegamento: TdxBarItemLink;
  begin
    Pulsante := TdxBarButton(FBarManager.AddItem(TdxBarButton));
    Pulsante.Action := Action;

    Collegamento := FBar.ItemLinks.Add;
    Collegamento.Item := Pulsante;
    Collegamento.BeginGroup := IniziaGruppo;

    // con psStandard, che e' il valore di fabbrica, un pulsante su una barra
    // senza immagine viene disegnato come rettangolo vuoto: la didascalia non
    // viene scritta
    Collegamento.UserDefine := Collegamento.UserDefine + [udPaintStyle];
    Collegamento.UserPaintStyle := psCaptionGlyph;
  end;

begin
  FBarManager := TdxBarManager.Create(Self);
  FBarManager.Categories.Add('Griglia');

  FBar := FBarManager.Bars.Add;
  FBar.Caption := 'Griglia';
  FBar.DockingStyle := dsNone;
  FBar.Visible := True;

  dockTop.BarManager := FBarManager;
  FBar.DockControl := dockTop;

  Aggiungi(actAdattaLarghezza);
  Aggiungi(actRigaFiltri, True);
  Aggiungi(actRicerca);
  Aggiungi(actRaggruppamento);
  Aggiungi(actPiePagina);
  Aggiungi(actCopiaCella, True);
  Aggiungi(actCopiaRiga);
  Aggiungi(actVediValore);
  Aggiungi(actImpostaNull, True);
  Aggiungi(actImpostaVuoto);
  Aggiungi(actEsportaExcel, True);
  Aggiungi(actEsportaCsv);
  Aggiungi(actEsportaHtml);

  dx.InitBar(FBar);
end;

procedure TzSqlResultGrid.SetShowToolbar(const Value: Boolean);
begin
  FShowToolbar := Value;

  dockTop.Visible := Value;
end;

procedure TzSqlResultGrid.CreaMenuContestuale;
var
  Indice: Integer;
  Origine: TdxBarItemLink;
  Collegamento: TdxBarItemLink;
begin
  // menu delle celle: gli stessi pulsanti della barra, con gli stessi gruppi;
  // un TdxBarButton puo' comparire in piu' collegamenti
  FMenuCelle := TdxBarPopupMenu.Create(Self);
  FMenuCelle.BarManager := FBarManager;

  for Indice := 0 to FBar.ItemLinks.Count - 1 do
  begin
    Origine := FBar.ItemLinks[Indice];

    Collegamento := FMenuCelle.ItemLinks.Add;
    Collegamento.Item := Origine.Item;
    Collegamento.BeginGroup := Origine.BeginGroup;
  end;

  // intestazioni, piede e area di raggruppamento: menu standard di
  // DevExpress (UseBuiltInPopupMenus); celle e spazio vuoto: menu della barra
  FPopupGriglia := TcxGridPopupMenu.Create(Self);
  FPopupGriglia.Grid := cxGrid;
  FPopupGriglia.UseBuiltInPopupMenus := True;
  FPopupGriglia.RegisterPopupMenu(FMenuCelle, [gvhtCell, gvhtRecord, gvhtNone, gvhtExpandButton, gvhtRowIndicator, gvhtPreview], nil, GridView);
end;

procedure TzSqlResultGrid.CMShowingChanged(var Message: TMessage);
begin
  inherited;

  // la griglia e' appena comparsa (scheda aperta, finestra mostrata): le
  // misure delle colonne ci sono solo dopo il primo disegno, quindi
  // l'adattamento rimandato passa da un messaggio in coda
  if Showing and FAdattamentoInSospeso and HandleAllocated then
    PostMessage(Handle, WM_ZFB_ADATTA_COLONNE, 0, 0);
end;

procedure TzSqlResultGrid.WMAdattaColonne(var Message: TMessage);
begin
  if not FAdattamentoInSospeso then
    Exit;

  FAdattamentoDaMessaggio := True;
  try
    ApplyBestFit;
  finally
    FAdattamentoDaMessaggio := False;
  end;
end;

// ---------------------------------------------------------------------------
// Aggancio del dataset
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.Attach(aDataSet: TDataSet);
begin
  FDataSet := aDataSet;

  DataSource.DataSet := aDataSet;

  RebuildColumns;
end;

procedure TzSqlResultGrid.Detach;
begin
  FDataSet := nil;

  DataSource.DataSet := nil;

  GridView.ClearItems;
end;

procedure TzSqlResultGrid.RebuildColumns;
var
  Indice: Integer;
  Colonna: TcxGridDBColumn;
begin
  GridView.BeginUpdate;
  try
    GridView.ClearItems;

    if not Assigned(FDataSet) or not FDataSet.Active then
      Exit;

    GridView.DataController.CreateAllItems;

    for Indice := 0 to GridView.ColumnCount - 1 do
    begin
      Colonna := GridView.Columns[Indice];

      Colonna.Visible := True;

      // senza dizionario dei domini la didascalia e' il nome del campo reso
      // leggibile: e' quello che il codice del vecchio editor faceva a mano
      if Colonna.Caption = '' then
        Colonna.Caption := CapFirst(Colonna.DataBinding.FieldName);

      // i BLOB non si modificano nella cella: il contenuto si guarda con
      // il comando dedicato
      if Assigned(Colonna.DataBinding.Field) and Colonna.DataBinding.Field.IsBlob then
        Colonna.Options.Editing := False;
    end;
  finally
    GridView.EndUpdate;
  end;

  ApplyBestFit;
end;

procedure TzSqlResultGrid.ApplyBestFit;
begin
  if not Assigned(FDataSet) or not FDataSet.Active then
    Exit;

  if GridView.ColumnCount = 0 then
    Exit;

  // griglia non ancora visibile (scheda chiusa, finestra in costruzione):
  // le misure non ci sono, l'adattamento si fa quando compare
  // (CMShowingChanged)
  if not Showing or not cxGrid.HandleAllocated then
  begin
    FAdattamentoInSospeso := True;
    Exit;
  end;

  // senza intestazioni disegnate l'adattamento non ha nulla da misurare e su
  // alcune versioni solleva un errore di indice
  if GridView.ViewInfo.HeaderViewInfo.Count = 0 then
  begin
    FAdattamentoInSospeso := True;

    // griglia visibile ma non ancora ridisegnata dopo il cambio delle
    // colonne: si riprova una volta sola, dopo il disegno
    if not FAdattamentoDaMessaggio and HandleAllocated then
      PostMessage(Handle, WM_ZFB_ADATTA_COLONNE, 0, 0);

    Exit;
  end;

  FAdattamentoInSospeso := False;

  GridView.OptionsBehavior.BestFitMaxRecordCount := GridView.DataController.RowCount;
  GridView.ApplyBestFit(nil);
end;

procedure TzSqlResultGrid.SetEditing(const CanInsert, CanUpdate, CanDelete: Boolean);
begin
  GridView.OptionsData.Inserting := CanInsert;
  GridView.OptionsData.Editing := CanUpdate;
  GridView.OptionsData.Deleting := CanDelete;
end;

// ---------------------------------------------------------------------------
// Cella focalizzata
// ---------------------------------------------------------------------------

function TzSqlResultGrid.FocusedColumn: TcxGridDBColumn;
begin
  Result := nil;

  if GridView.Controller.FocusedItem is TcxGridDBColumn then
    Result := TcxGridDBColumn(GridView.Controller.FocusedItem);
end;

function TzSqlResultGrid.FocusedField: TField;
var
  Colonna: TcxGridDBColumn;
begin
  Result := nil;

  Colonna := FocusedColumn;

  if Assigned(Colonna) then
    Result := Colonna.DataBinding.Field;
end;

procedure TzSqlResultGrid.GridViewCellDblClick(Sender: TcxCustomGridTableView; ACellViewInfo: TcxGridTableDataCellViewInfo; AButton: TMouseButton; AShift: TShiftState; var AHandled: Boolean);
begin
  if Assigned(FOnCellDblClick) then
    FOnCellDblClick(Self, FocusedColumn, FocusedField);
end;

// ---------------------------------------------------------------------------
// Comandi di vista
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.actAdattaLarghezzaExecute(Sender: TObject);
begin
  ApplyBestFit;
end;

procedure TzSqlResultGrid.actRigaFiltriExecute(Sender: TObject);
begin
  GridView.FilterRow.Visible := not GridView.FilterRow.Visible;
end;

procedure TzSqlResultGrid.actRicercaExecute(Sender: TObject);
begin
  if GridView.Controller.IsFindPanelVisible then
    GridView.Controller.HideFindPanel
  else
    GridView.Controller.ShowFindPanel;
end;

procedure TzSqlResultGrid.actRaggruppamentoExecute(Sender: TObject);
begin
  GridView.OptionsView.GroupByBox := not GridView.OptionsView.GroupByBox;
end;

procedure TzSqlResultGrid.actPiePaginaExecute(Sender: TObject);
begin
  GridView.OptionsView.Footer := not GridView.OptionsView.Footer;
end;

// ---------------------------------------------------------------------------
// Appunti e modifica del valore
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.actCopiaCellaExecute(Sender: TObject);
var
  Colonna: TcxGridDBColumn;
begin
  Colonna := FocusedColumn;

  if not Assigned(Colonna) or not Assigned(GridView.Controller.FocusedRecord) then
    Exit;

  Clipboard.AsText := GridView.Controller.FocusedRecord.DisplayTexts[Colonna.Index];
end;

procedure TzSqlResultGrid.actCopiaRigaExecute(Sender: TObject);
var
  Indice: Integer;
  Valori: TStringList;
  Record_: TcxCustomGridRecord;
begin
  Record_ := GridView.Controller.FocusedRecord;

  if not Assigned(Record_) then
    Exit;

  Valori := TStringList.Create;
  try
    Valori.Delimiter := #9;
    Valori.StrictDelimiter := True;

    for Indice := 0 to GridView.VisibleColumnCount - 1 do
      Valori.Add(Record_.DisplayTexts[GridView.VisibleColumns[Indice].Index]);

    Clipboard.AsText := Valori.DelimitedText;
  finally
    FreeAndNil(Valori);
  end;
end;

procedure TzSqlResultGrid.ModificaCampoFocalizzato(const Vuoto: Boolean);
var
  Campo: TField;
begin
  Campo := FocusedField;

  if not Assigned(Campo) or not Assigned(FDataSet) then
    Exit;

  if not(FDataSet.State in [dsEdit, dsInsert]) then
    FDataSet.Edit;

  if Vuoto then
    Campo.AsString := ''
  else
    Campo.Clear;
end;

procedure TzSqlResultGrid.actImpostaNullExecute(Sender: TObject);
begin
  ModificaCampoFocalizzato(False);
end;

procedure TzSqlResultGrid.actImpostaVuotoExecute(Sender: TObject);
begin
  ModificaCampoFocalizzato(True);
end;

// ---------------------------------------------------------------------------
// Contenuto per esteso di un campo
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.actVediValoreExecute(Sender: TObject);
begin
  MostraValoreCampo(FocusedField);
end;

procedure TzSqlResultGrid.MostraValoreCampo(Field: TField);
var
  Finestra: TForm;
  Memo: TcxMemo;
  Testo: string;
begin
  if not Assigned(Field) then
    Exit;

  if Field.IsNull then
    Testo := '(NULL)'
  else
    try
      Testo := Field.AsString;
    except
      // BLOB binario: AsString su dati non testuali solleva, e mostrare la
      // dimensione e' piu' utile di un errore
      on E: Exception do
        Testo := Format('(contenuto binario, %d byte)', [Field.DataSize]);
    end;

  Finestra := TForm.Create(nil);
  try
    Finestra.Caption := Field.FieldName;
    Finestra.Position := poMainFormCenter;
    Finestra.Width := 700;
    Finestra.Height := 500;
    Finestra.BorderIcons := [biSystemMenu, biMaximize];

    Memo := TcxMemo.Create(Finestra);
    Memo.Parent := Finestra;
    Memo.Align := alClient;
    Memo.Properties.ReadOnly := True;
    Memo.Properties.ScrollBars := ssBoth;
    Memo.Properties.WordWrap := False;
    Memo.Style.Font.Name := 'Consolas';
    Memo.Lines.Text := Testo;

    Finestra.ShowModal;
  finally
    FreeAndNil(Finestra);
  end;
end;

// ---------------------------------------------------------------------------
// Esportazione
//
// Le procedure di cxGridExportLink lavorano direttamente sul TcxGrid: nessun
// bisogno del contorno che zDbView.Export costruisce attorno a TzDbView.
// ---------------------------------------------------------------------------

function TzSqlResultGrid.EsportaChiediNomeFile(const Descrizione, Estensione: string; out FileName: string): Boolean;
begin
  FileName := '';

  SaveDialog.Filter := Descrizione + ' (*.' + Estensione + ')|*.' + Estensione;
  SaveDialog.DefaultExt := Estensione;

  Result := SaveDialog.Execute;

  if Result then
    FileName := SaveDialog.FileName;
end;

procedure TzSqlResultGrid.actEsportaExcelExecute(Sender: TObject);
var
  FileName: string;
begin
  if not EsportaChiediNomeFile('Cartella di Excel', 'xlsx', FileName) then
    Exit;

  ExportGridToXLSX(FileName, cxGrid);
end;

procedure TzSqlResultGrid.actEsportaCsvExecute(Sender: TObject);
var
  FileName: string;
begin
  if not EsportaChiediNomeFile('Testo separato da punto e virgola', 'csv', FileName) then
    Exit;

  ExportGridToCSV(FileName, cxGrid, True, True, ';');
end;

procedure TzSqlResultGrid.actEsportaHtmlExecute(Sender: TObject);
var
  FileName: string;
begin
  if not EsportaChiediNomeFile('Pagina HTML', 'html', FileName) then
    Exit;

  ExportGridToHTML(FileName, cxGrid);
end;

// ---------------------------------------------------------------------------
// Disposizione delle colonne
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.SaveLayout(const FileName, Chiave: string);
begin
  if GridView.ColumnCount = 0 then
    Exit;

  // AReCreate a False: piu' disposizioni convivono nello stesso file,
  // distinte dal nome passato come chiave
  GridView.StoreToIniFile(FileName, False, [], Chiave);
end;

function TzSqlResultGrid.LoadLayout(const FileName, Chiave: string): Boolean;
begin
  Result := False;

  if not FileExists(FileName) then
    Exit;

  try
    GridView.RestoreFromIniFile(FileName, True, False, [], Chiave);
    Result := True;
  except
    // la documentazione DevExpress avverte che il ripristino va fatto sugli
    // stessi campi: su una query estemporanea le colonne cambiano a ogni
    // esecuzione, quindi si riparte dalle colonne nuove
    on E: Exception do
      RebuildColumns;
  end;
end;

// ---------------------------------------------------------------------------
// Stato dei comandi
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.ActionListUpdate(Action: TBasicAction; var Handled: Boolean);
var
  Attivo: Boolean;
  Campo: TField;
begin
  Attivo := Assigned(FDataSet) and FDataSet.Active;
  Campo := FocusedField;

  actAdattaLarghezza.Enabled := Attivo;
  actRicerca.Enabled := Attivo;
  actEsportaExcel.Enabled := Attivo;
  actEsportaCsv.Enabled := Attivo;
  actEsportaHtml.Enabled := Attivo;

  actCopiaCella.Enabled := Attivo and (FocusedColumn <> nil);
  actCopiaRiga.Enabled := Attivo and Assigned(GridView.Controller.FocusedRecord);
  actVediValore.Enabled := Attivo and Assigned(Campo);

  actImpostaNull.Enabled := Attivo and Assigned(Campo) and GridView.OptionsData.Editing;
  actImpostaVuoto.Enabled := actImpostaNull.Enabled;

  actRigaFiltri.Checked := GridView.FilterRow.Visible;
  actRaggruppamento.Checked := GridView.OptionsView.GroupByBox;
  actPiePagina.Checked := GridView.OptionsView.Footer;
  actRicerca.Checked := GridView.Controller.IsFindPanelVisible;
end;

end.
