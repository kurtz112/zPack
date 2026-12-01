// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-27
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
// Non dipende da Firebird né da zFbDataSet: si aggancia a un TDataSet, così
// serve anche per le griglie di sola lettura sulle tabelle MON$.
//
// Dal 2026-11-13 (fase 3 dell'architettura riusabile di zFbExpert) sta in
// zPack\zFirebird: è la stessa griglia che zFbExpert chiamava TzGrid, con le
// icone dalla lista unica dx.Immagini; le copie in zFbScript e in GestyTools
// (identiche fra loro, senza icone) passano a questa nelle fasi 7 e 8.
//
// Dal 2026-11-15 la griglia ha un TcxGridPopupMenu: sulle intestazioni, sul
// piede e sull'area di raggruppamento i menu standard di DevExpress
// (ordinamento, raggruppamento, adattamento, totali), sulle celle un menu con
// i comandi della barra. L'adattamento delle colonne, che chiede una griglia
// già disegnata, se la griglia non è visibile (scheda non ancora aperta)
// si rimanda al momento in cui compare.
//
// Dal 2026-11-16 (richiesta dell'utente) la griglia non ha più la riga del
// filtro: si filtra dal pulsante nelle intestazioni di colonna
// (OptionsCustomize.ColumnFiltering, vero per difetto). Il comando "Riga
// filtri" resta nell'ActionList ma è nascosto.
//
// Dal 2026-11-16 chi ospita la griglia può chiedere con AttivaFiltroServer
// che filtri e ordinamento delle intestazioni riscrivano la SQL e riaprano il
// dataset sul server (zFb.GridServerFilter, GridMode). Le esportazioni in quel
// caso escono momentaneamente da GridMode, come in zDbView.Export.
//
// Dal 2026-11-16 (rilascio 034, richiesta dell'utente) i comandi di filtro di
// zDbView, con le stesse scorciatoie:
// - Filtro per valore (F3): chiede il valore proponendo quello della cella,
//   come TzDbViewFilterController.FilterByValue (testo: "inizia per", con *
//   in fondo "contiene"); sostituisce le condizioni già messe sulla colonna;
// - Filtri avanzati (F4): la finestra dei filtri di DevExpress
//   (Filtering.RunCustomizeDialog, come OpenFilterDialog di zDbView);
// - Elimina filtri (Ctrl+Backspace);
// - nel menu della cella il sottomenu "Filtra sulla cella" (uguale, diverso,
//   maggiore o uguale, minore o uguale, contiene, vuoto, non vuoto), che
//   aggiunge la condizione sul valore della cella come il sottomenu "Filtri"
//   di zDbView: "Diverso da" è l'escludi valore.
// Con il filtro sul server attivo tutti passano per il filtro della vista e
// diventano la WHERE (zFb.GridServerFilter); senza, filtrano in memoria.
// Le scorciatoie valgono solo con il fuoco dentro la griglia
// (TzResultGridShortCutAction): F3 e F4 restano all'editor SQL e alle altre
// griglie della stessa finestra.
//
// Modifica (2026-11-26): la finestra di salvataggio delle esportazioni è
// quella di DevExpress (TdxSaveFileDialog), che segue lo skin, al posto di
// TSaveDialog di Windows.
//
// Modifica (2026-11-27, richiesta dell'utente): Copia cella e Copia riga
// lavorano su tutte le righe selezionate (la griglia ha MultiSelect), non più
// solo su quella focalizzata. Le righe escono nell'ordine in cui la griglia le
// mostra, una per riga di testo: Copia cella dà la colonna focalizzata di
// ognuna, Copia riga tutte le colonne visibili separate da tabulazione. Con
// più di un valore, quelli che contengono tabulazioni, a capo o virgolette si
// racchiudono fra virgolette come fa Excel, così l'incolla non spezza le
// righe; un valore solo resta com'è. Le righe di gruppo non si copiano.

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
  dxDateRanges,
  dxShellDialogs,
  FireDAC.Comp.Client,
  zFb.GridServerFilter;

const
  // messaggio con cui la griglia rimanda l'adattamento delle colonne a dopo
  // il primo disegno
  WM_ZFB_ADATTA_COLONNE = WM_USER + 7301;

type
  TzSqlResultGridCellEvent =procedure(Sender: TObject; Column: TcxGridDBColumn; Field: TField) of object;

  // Azione della griglia con scorciatoia: la form smista i tasti fra le
  // ActionList di tutti i suoi frame prima del controllo con il fuoco, quindi
  // F3 o F4 di una griglia arriverebbero anche dall'editor SQL o da un'altra
  // griglia. Con il fuoco fuori dalla griglia che la possiede l'azione non
  // risponde alla scorciatoia e il tasto prosegue; dai menu e dai pulsanti è
  // una TAction qualunque. Owner deve essere la TzSqlResultGrid.
  TzResultGridShortCutAction = class(TAction)
  protected
    function HandleShortCut: Boolean; override;
  end;

  // condizioni del sottomenu "Filtra sulla cella"
  TzResultGridCellFilter = (rgcfEqual, rgcfNotEqual, rgcfGreaterEqual, rgcfLessEqual, rgcfContains, rgcfBlank, rgcfNotBlank);

  TzSqlResultGrid = class(TFrame)
    dockTop: TdxBarDockControl;
    cxGrid: TcxGrid;
    GridView: TcxGridDBTableView;
    GridLevel: TcxGridLevel;
    DataSource: TDataSource;
    ActionList: TActionList;
    SaveDialog: TdxSaveFileDialog;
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
    // filtro e ordinamento sul server, creato alla prima AttivaFiltroServer
    FFiltroServer: TzFbGridServerFilter;
    // comandi di filtro come in zDbView, creati da codice
    FActionFilterByValue: TzResultGridShortCutAction;
    FActionFilterDialog: TzResultGridShortCutAction;
    FActionClearFilter: TzResultGridShortCutAction;
    // sottomenu "Filtra sulla cella" e le sue voci, una per condizione:
    // fisse, le didascalie si aggiornano all'apertura del menu
    FCellFilterMenu: TdxBarSubItem;
    FCellFilterButtons: array [TzResultGridCellFilter] of TdxBarButton;

    procedure CreateFilterActions;
    procedure CreateCellFilterMenu;
    procedure CellMenuPopup(Sender: TObject);
    procedure CellFilterClick(Sender: TObject);
    procedure ActionFilterByValueExecute(Sender: TObject);
    procedure ActionFilterDialogExecute(Sender: TObject);
    procedure ActionClearFilterExecute(Sender: TObject);
    // aggiunge una condizione sulla colonna e accende il filtro; con
    // Replace toglie prima quelle già presenti sulla stessa colonna
    procedure AddColumnFilter(Column: TcxGridDBColumn; OperatorKind: TcxFilterOperatorKind; const Value: Variant; const DisplayValue: string; const Replace: Boolean);
    // chiede il valore come zDbView (TzDbViewFilterController.ChiediFiltroPerValore,
    // senza il dizionario dei domini): False se l'utente annulla o il tipo
    // non si sa chiedere
    function AskFilterValue(Field: TField; out Value: Variant; out OperatorKind: TcxFilterOperatorKind): Boolean;
    function FilterableField(Field: TField): Boolean;

    procedure FiltroServerRiaperto(Sender: TObject);
    procedure FiltroServerErrore(Sender: TObject; const Messaggio: string);
    // esegue l'esportazione con tutti i record: in GridMode la griglia ha in
    // memoria solo quelli che mostra
    procedure EsportaConTuttiIRecord(Esportazione: TProc);
    procedure CreateBar;
    procedure CreaMenuContestuale;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
    procedure WMAdattaColonne(var Message: TMessage); message WM_ZFB_ADATTA_COLONNE;
    // icone delle azioni della griglia dalla lista unica dx.Immagini
    procedure AssegnaIcone;
    function FocusedColumn: TcxGridDBColumn;
    function FocusedField: TField;
    // righe di dati da copiare: le selezionate nell'ordine della griglia, o
    // la focalizzata se la selezione non ne ha
    function RigheDaCopiare: TArray<TcxCustomGridRecord>;
    // testo di una cella per gli appunti; con Multiplo i valori con
    // tabulazioni, a capo o virgolette vanno fra virgolette
    function TestoPerAppunti(Riga: TcxCustomGridRecord; Colonna: TcxGridColumn; const Multiplo: Boolean): string;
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

    // Filtro e ordinamento della griglia applicati sul server (dal
    // 2026-11-16, zFb.GridServerFilter): da chiamare dopo Attach, con il
    // dataset aperto sulla SQL originale. Attach e Detach lo spengono.
    procedure AttivaFiltroServer(aDataSet: TFDQuery; const SqlOriginale: string; Modo: TzFbModoFiltroServer);
    procedure DisattivaFiltroServer;
    function FiltroServerAttivo: Boolean;

    // Modificabilità: la decide il chiamante, che è l'unico a sapere se il
    // cursore è aggiornabile. Qui non si interroga il modello dei metadati.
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

    // Vero se il controllo con il fuoco è la griglia o un suo editor.
    function HasFocus: Boolean;

    // Comandi di filtro, anche da codice (prove, ospiti): FilterByValue
    // chiede il valore, FilterByCell lo prende dalla cella focalizzata senza
    // chiedere.
    procedure FilterByValue;
    procedure FilterByCell(Kind: TzResultGridCellFilter);
    procedure OpenFilterDialog;
    procedure ClearFilter;

    property DataSet: TDataSet read FDataSet;
    property ActionFilterByValue: TzResultGridShortCutAction read FActionFilterByValue;
    property ActionFilterDialog: TzResultGridShortCutAction read FActionFilterDialog;
    property ActionClearFilter: TzResultGridShortCutAction read FActionClearFilter;
    property BarManager: TdxBarManager read FBarManager;
    property Bar: TdxBar read FBar;
    // menu contestuale della griglia: chi ospita la griglia può aggiungere
    // voci a MenuCelle (TdxBarPopupMenu sul BarManager della griglia)
    property PopupGriglia: TcxGridPopupMenu read FPopupGriglia;
    property MenuCelle: TdxBarPopupMenu read FMenuCelle;
    // nil finché il filtro sul server non è mai stato attivato
    property FiltroServer: TzFbGridServerFilter read FFiltroServer;
  published
    property ShowToolbar: Boolean read FShowToolbar write SetShowToolbar default True;
    property OnCellDblClick: TzSqlResultGridCellEvent read FOnCellDblClick write FOnCellDblClick;
  end;

implementation

uses
  System.StrUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.Variants,
  System.DateUtils,
  Vcl.Menus,
  cxExport,
  cxGridExportLink,
  zdx,
  zBaseLib,
  zMsg;

{$R *.dfm}

const
  TitoloFiltroPerValore = 'Filtro per valore';
  // didascalie del sottomenu "Filtra sulla cella": il %s è il valore
  DidascalieFiltroCella: array [TzResultGridCellFilter] of string = (
    'Uguale a %s',
    'Diverso da %s',
    'Maggiore o uguale a %s',
    'Minore o uguale a %s',
    'Contiene %s',
    'È vuoto',
    'Non è vuoto');
  // valore mostrato nelle didascalie al massimo
  LUNGHEZZA_VALORE_MENU = 40;

// ---------------------------------------------------------------------------
// TzResultGridShortCutAction
// ---------------------------------------------------------------------------

function TzResultGridShortCutAction.HandleShortCut: Boolean;
begin
  // come TzFocusedAction di zBase, ma più stretta: fuori dalla griglia il
  // tasto non è suo nemmeno quando il fuoco non sta in nessun frame
  // (l'editor SQL vuole F3 per "trova successivo")
  if (Owner is TzSqlResultGrid) and not TzSqlResultGrid(Owner).HasFocus then
    Exit(False);

  Result := inherited HandleShortCut;
end;

constructor TzSqlResultGrid.Create(aOwner: TComponent);
begin
  inherited;

  FShowToolbar := True;

  // niente riga del filtro (2026-11-16): filtri dalle intestazioni di colonna
  GridView.FilterRow.Visible := False;
  GridView.OptionsCustomize.ColumnFiltering := True;
  actRigaFiltri.Visible := False;

  AssegnaIcone;

  CreateFilterActions;

  CreateBar;

  CreaMenuContestuale;

  CreateCellFilterMenu;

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
  // emptyspace di DevExpress è un svg senza disegno: la gomma dice "svuota"
  Icona(actImpostaVuoto, 'clear');
  Icona(actEsportaExcel, 'exporttoxlsx');
  Icona(actEsportaCsv, 'exporttocsv');
  Icona(actEsportaHtml, 'export');
end;

procedure TzSqlResultGrid.CreateBar;

  procedure Aggiungi(Action: TBasicAction; const IniziaGruppo: Boolean = False; const SoloIcona: Boolean = False);
  var
    Pulsante: TdxBarButton;
    Collegamento: TdxBarItemLink;
  begin
    Pulsante := TdxBarButton(FBarManager.AddItem(TdxBarButton));
    Pulsante.Action := Action;

    Collegamento := FBar.ItemLinks.Add;
    Collegamento.Item := Pulsante;
    Collegamento.BeginGroup := IniziaGruppo;

    // con psStandard, che è il valore di fabbrica, un pulsante su una barra
    // senza immagine viene disegnato come rettangolo vuoto: la didascalia non
    // viene scritta. I comandi di filtro (2026-11-16) hanno l'icona e restano
    // senza didascalia apposta: con le didascalie la barra non entra più
    // nella larghezza della scheda e DevExpress ne nasconde i primi pulsanti
    // (Adatta larghezza spariva); la didascalia resta nel menu e nel
    // suggerimento, con la scorciatoia
    Collegamento.UserDefine := Collegamento.UserDefine + [udPaintStyle];

    if SoloIcona then
      Collegamento.UserPaintStyle := psStandard
    else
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
  Aggiungi(FActionFilterByValue, True, True);
  Aggiungi(FActionFilterDialog, False, True);
  Aggiungi(FActionClearFilter, False, True);
  Aggiungi(actRicerca, True);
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
  // un TdxBarButton può comparire in più collegamenti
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

  // la griglia è appena comparsa (scheda aperta, finestra mostrata): le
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
  // un dataset nuovo (o lo stesso riaperto dal chiamante) parte senza il
  // filtro sul server: chi lo vuole lo riattiva dopo Attach
  DisattivaFiltroServer;

  FDataSet := aDataSet;

  DataSource.DataSet := aDataSet;

  RebuildColumns;
end;

procedure TzSqlResultGrid.Detach;
begin
  DisattivaFiltroServer;

  FDataSet := nil;

  DataSource.DataSet := nil;

  GridView.ClearItems;
end;

procedure TzSqlResultGrid.RebuildColumns;
var
  Indice: Integer;
  Colonna: TcxGridDBColumn;
begin
  // togliere le colonne svuota filtro e ordinamento: con il filtro sul
  // server attivo non deve diventare una riapertura
  if Assigned(FFiltroServer) then
    FFiltroServer.Sospendi;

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

      // senza dizionario dei domini la didascalia è il nome del campo reso
      // leggibile: è quello che il codice del vecchio editor faceva a mano
      if Colonna.Caption = '' then
        Colonna.Caption := CapFirst(Colonna.DataBinding.FieldName);

      // i BLOB non si modificano nella cella: il contenuto si guarda con
      // il comando dedicato
      if Assigned(Colonna.DataBinding.Field) and Colonna.DataBinding.Field.IsBlob then
        Colonna.Options.Editing := False;
    end;
  finally
    GridView.EndUpdate;

    if Assigned(FFiltroServer) then
      FFiltroServer.Riprendi;
  end;

  ApplyBestFit;
end;

// ---------------------------------------------------------------------------
// Filtro e ordinamento sul server
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.AttivaFiltroServer(aDataSet: TFDQuery; const SqlOriginale: string; Modo: TzFbModoFiltroServer);
begin
  if not Assigned(FFiltroServer) then
  begin
    FFiltroServer := TzFbGridServerFilter.Create(Self, GridView);
    FFiltroServer.OnRiaperto := FiltroServerRiaperto;
    FFiltroServer.OnErrore := FiltroServerErrore;
  end;

  FFiltroServer.Attiva(aDataSet, SqlOriginale, Modo);
end;

procedure TzSqlResultGrid.DisattivaFiltroServer;
begin
  if Assigned(FFiltroServer) then
    FFiltroServer.Disattiva;
end;

function TzSqlResultGrid.FiltroServerAttivo: Boolean;
begin
  Result := Assigned(FFiltroServer) and FFiltroServer.Attivo;
end;

procedure TzSqlResultGrid.FiltroServerRiaperto(Sender: TObject);
var
  Indice: Integer;
  Scollegata: Boolean;
begin
  // le colonne si ricollegano da sole ai campi nuovi, che hanno gli stessi
  // nomi; se una resta senza campo (SQL originale che non si riapre) si
  // ricostruiscono
  Scollegata := False;

  for Indice := 0 to GridView.ColumnCount - 1 do
    if not Assigned(GridView.Columns[Indice].DataBinding.Field) then
      Scollegata := True;

  if Scollegata then
    RebuildColumns;
end;

procedure TzSqlResultGrid.FiltroServerErrore(Sender: TObject; const Messaggio: string);
begin
  ConfirmOk('Il filtro non si applica: la SQL originale è stata rimessa.' + sLineBreak + sLineBreak + Messaggio, mtError);
end;

procedure TzSqlResultGrid.EsportaConTuttiIRecord(Esportazione: TProc);
var
  FiltroAttivo: Boolean;
begin
  if not FiltroServerAttivo then
  begin
    Esportazione;
    Exit;
  end;

  // come zDbView.Export: fuori da GridMode la griglia carica tutti i record
  // del dataset, già filtrati dal server; il filtro della griglia si spegne,
  // perché fuori da GridMode filtrerebbe ancora in memoria
  FiltroAttivo := GridView.DataController.Filter.Active;

  FFiltroServer.Sospendi;
  try
    GridView.DataController.Filter.Active := False;
    GridView.DataController.DataModeController.GridMode := False;
    try
      Esportazione;
    finally
      GridView.DataController.DataModeController.GridMode := True;
      GridView.DataController.Filter.Active := FiltroAttivo;
    end;
  finally
    FFiltroServer.Riprendi;
  end;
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
// Filtri come in zDbView
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.CreateFilterActions;

  function NuovaAzione(const Titolo, Suggerimento, Icona: string; Tasto: TShortCut; Gestore: TNotifyEvent): TzResultGridShortCutAction;
  begin
    Result := TzResultGridShortCutAction.Create(Self);
    Result.ActionList := ActionList;
    Result.Caption := Titolo;
    Result.Hint := Suggerimento;
    Result.ImageIndex := dx.IndiceIcona(Icona);
    Result.ShortCut := Tasto;
    Result.OnExecute := Gestore;
  end;

begin
  // stesse scorciatoie di zDbView (actFiltroPerValore, actFiltriAvanzati,
  // actEliminaFiltri)
  FActionFilterByValue := NuovaAzione('Filtro per valore', 'Filtra la colonna sul valore chiesto, proposto dalla cella (F3)', 'filter-check', ShortCut(VK_F3, []), ActionFilterByValueExecute);
  FActionFilterDialog := NuovaAzione('Filtri avanzati...', 'Apre la finestra dei filtri (F4)', 'customfilter', ShortCut(VK_F4, []), ActionFilterDialogExecute);
  FActionClearFilter := NuovaAzione('Elimina filtri', 'Toglie tutti i filtri della griglia (Ctrl+Backspace)', 'clearfilter', ShortCut(VK_BACK, [ssCtrl]), ActionClearFilterExecute);
end;

procedure TzSqlResultGrid.CreateCellFilterMenu;
var
  Tipo: TzResultGridCellFilter;
  Indice: Integer;
  Posizione: Integer;
  Collegamento: TdxBarItemLink;
begin
  FCellFilterMenu := TdxBarSubItem(FBarManager.AddItem(TdxBarSubItem));
  FCellFilterMenu.Caption := 'Filtra sulla cella';
  FCellFilterMenu.ImageIndex := dx.IndiceIcona('actions_filter');

  for Tipo := Low(TzResultGridCellFilter) to High(TzResultGridCellFilter) do
  begin
    FCellFilterButtons[Tipo] := TdxBarButton(FBarManager.AddItem(TdxBarButton));
    FCellFilterButtons[Tipo].Caption := Trim(Format(DidascalieFiltroCella[Tipo], ['']));
    FCellFilterButtons[Tipo].Tag := Ord(Tipo);
    FCellFilterButtons[Tipo].OnClick := CellFilterClick;

    Collegamento := FCellFilterMenu.ItemLinks.Add;
    Collegamento.Item := FCellFilterButtons[Tipo];
    // vuoto e non vuoto a parte: non dipendono dal valore
    Collegamento.BeginGroup := Tipo = rgcfBlank;
  end;

  // subito dopo i comandi di filtro copiati dalla barra
  Posizione := FMenuCelle.ItemLinks.Count;

  for Indice := 0 to FMenuCelle.ItemLinks.Count - 1 do
    if FMenuCelle.ItemLinks[Indice].Item.Action = FActionClearFilter then
      Posizione := Indice + 1;

  Collegamento := FMenuCelle.ItemLinks.Insert(Posizione);
  Collegamento.Item := FCellFilterMenu;

  FMenuCelle.OnPopup := CellMenuPopup;
end;

function TzSqlResultGrid.HasFocus: Boolean;
var
  Controllo: TWinControl;
begin
  Result := False;

  Controllo := FindControl(Winapi.Windows.GetFocus);

  while Assigned(Controllo) do
  begin
    if Controllo = cxGrid then
      Exit(True);

    Controllo := Controllo.Parent;
  end;
end;

function TzSqlResultGrid.FilterableField(Field: TField): Boolean;
begin
  // i BLOB binari non si confrontano; i BLOB di testo sì, come in zDbView
  Result := Assigned(Field) and not (Field.DataType in [ftBlob, ftGraphic, ftTypedBinary, ftBytes, ftVarBytes, ftOraBlob, ftParadoxOle, ftDBaseOle, ftADT, ftArray, ftReference, ftDataSet, ftObject, ftInterface, ftIDispatch, ftVariant, ftStream]);
end;

procedure TzSqlResultGrid.CellMenuPopup(Sender: TObject);
var
  Campo: TField;
  Valore: string;
  Tipo: TzResultGridCellFilter;
  Testo: Boolean;
  Abilitato: Boolean;
begin
  Campo := FocusedField;
  Abilitato := Assigned(FDataSet) and FDataSet.Active and FilterableField(Campo) and Assigned(GridView.Controller.FocusedRecord);

  Valore := '';
  Testo := False;

  if Abilitato then
  begin
    Testo := Campo.DataType in [ftString, ftWideString, ftFixedChar, ftFixedWideChar, ftMemo, ftWideMemo, ftFmtMemo, ftGuid];

    if Campo.IsNull then
      Valore := 'NULL'
    else
      Valore := Campo.DisplayText;

    if Length(Valore) > LUNGHEZZA_VALORE_MENU then
      Valore := Copy(Valore, 1, LUNGHEZZA_VALORE_MENU) + '...';

    Valore := '"' + Valore + '"';
  end;

  FCellFilterMenu.Enabled := Abilitato;

  for Tipo := Low(TzResultGridCellFilter) to High(TzResultGridCellFilter) do
  begin
    if Tipo in [rgcfBlank, rgcfNotBlank] then
      FCellFilterButtons[Tipo].Caption := DidascalieFiltroCella[Tipo]
    else
      FCellFilterButtons[Tipo].Caption := Format(DidascalieFiltroCella[Tipo], [Valore]);

    // con la cella vuota "uguale" e "diverso" diventano vuoto e non vuoto;
    // maggiore, minore e contiene non hanno senso. Contiene solo sul testo,
    // maggiore e minore non sui memo
    case Tipo of
      rgcfGreaterEqual, rgcfLessEqual:
        FCellFilterButtons[Tipo].Enabled := Abilitato and not Campo.IsNull and not Campo.IsBlob;
      rgcfContains:
        FCellFilterButtons[Tipo].Enabled := Abilitato and Testo and not Campo.IsNull;
    else
      FCellFilterButtons[Tipo].Enabled := Abilitato;
    end;
  end;
end;

procedure TzSqlResultGrid.CellFilterClick(Sender: TObject);
begin
  if Sender is TdxBarButton then
    FilterByCell(TzResultGridCellFilter(TdxBarButton(Sender).Tag));
end;

procedure TzSqlResultGrid.AddColumnFilter(Column: TcxGridDBColumn; OperatorKind: TcxFilterOperatorKind; const Value: Variant; const DisplayValue: string; const Replace: Boolean);
var
  Filtro: TcxDBDataFilterCriteria;
  Condizione: TcxFilterCriteriaItem;
begin
  Filtro := GridView.DataController.Filter;

  // un solo avviso di cambio: con il filtro sul server una sola riapertura
  Filtro.BeginUpdate;
  try
    if Replace then
      Filtro.RemoveItemByItemLink(Column);

    Condizione := Filtro.Root.AddItem(Column, OperatorKind, Value, DisplayValue);

    // come zDbView.Filter AddFilter: senza formato l'ora diventerebbe una data
    // del 1899; con il filtro sul server le date le scrive zFb.GridServerFilter
    if Assigned(Column.DataBinding.Field) then
      case Column.DataBinding.Field.DataType of
        ftTime:
          Condizione.Criteria.DateTimeFormat := 'hh:nn';
        ftDateTime, ftTimeStamp:
          Condizione.Criteria.DateTimeFormat := 'dd.mm.yyyy hh:nn';
      end;

    Filtro.Active := True;
  finally
    Filtro.EndUpdate;
  end;
end;

function TzSqlResultGrid.AskFilterValue(Field: TField; out Value: Variant; out OperatorKind: TcxFilterOperatorKind): Boolean;
const
  TipiData = [ftDate, ftTime, ftDateTime, ftTimeStamp, ftTimeStampOffset];
var
  Etichetta: string;
  Proposto: Variant;
  Testo: string;
  Intero: Integer;
  Intero64: Int64;
  Decimale: Double;
  DataScelta: TDateTime;
  Scelte: TStringList;
begin
  Result := False;
  Value := Null;
  OperatorKind := foEqual;

  if not FilterableField(Field) then
    Exit;

  Etichetta := Field.DisplayLabel;
  Proposto := Field.Value;

  case Field.DataType of
    ftBoolean:
      begin
        Scelte := TStringList.Create;
        try
          Scelte.AddPair('S'#$00EC, 'S');
          Scelte.AddPair('No', 'N');

          Testo := 'N';
          if not VarIsNull(Proposto) and Field.AsBoolean then
            Testo := 'S';

          if not InputCombo(TitoloFiltroPerValore, Etichetta, Testo, Scelte) then
            Exit;

          Value := Testo = 'S';
        finally
          FreeAndNil(Scelte);
        end;
      end;
    ftDate:
      begin
        DataScelta := System.SysUtils.Date;
        if not VarIsNull(Proposto) then
          DataScelta := DateOf(VarToDateTime(Proposto));
        if not zMsg.InputDate(TitoloFiltroPerValore, Etichetta, DataScelta, dkDate) then
          Exit;
        Value := DataScelta;
      end;
    ftTime:
      begin
        DataScelta := System.SysUtils.Time;
        if not VarIsNull(Proposto) then
          DataScelta := TimeOf(VarToDateTime(Proposto));
        if not zMsg.InputDate(TitoloFiltroPerValore, Etichetta, DataScelta, dkTime) then
          Exit;
        Value := DataScelta;
      end;
    ftDateTime, ftTimeStamp, ftTimeStampOffset:
      begin
        DataScelta := System.SysUtils.Now;
        if not VarIsNull(Proposto) then
          DataScelta := VarToDateTime(Proposto);
        if not zMsg.InputDate(TitoloFiltroPerValore, Etichetta, DataScelta, dkDateTime) then
          Exit;
        Value := DataScelta;
      end;
    ftAutoInc, ftSmallint, ftInteger, ftWord, ftShortint, ftByte:
      begin
        Intero := 0;
        if not VarIsNull(Proposto) then
          Intero := Proposto;
        if not InputInteger(TitoloFiltroPerValore, Etichetta, Intero) then
          Exit;
        Value := Intero;
      end;
    ftLargeint, ftLongWord:
      begin
        Intero64 := 0;
        if not VarIsNull(Proposto) then
          Intero64 := Proposto;
        if not InputInt64(TitoloFiltroPerValore, Etichetta, Intero64) then
          Exit;
        Value := Intero64;
      end;
    ftFloat, ftCurrency, ftBCD, ftFMTBcd, ftSingle, ftExtended:
      begin
        Decimale := 0;
        if not VarIsNull(Proposto) then
          Decimale := Field.AsFloat;
        if not InputDouble(TitoloFiltroPerValore, Etichetta, Decimale) then
          Exit;
        Value := Decimale;
      end;
  else
    begin
      // testo, come zDbView: "inizia per", con * in fondo "contiene"; il solo
      // * equivale a togliere il filtro della colonna. Le maiuscole restano
      // come scritte: su database qualunque i dati non sono in maiuscolo
      Testo := VarToStr(Proposto);
      if not InputString(TitoloFiltroPerValore, Etichetta + ' (* in fondo per "contiene")', Testo) then
        Exit;

      Testo := Testo.Trim;
      OperatorKind := foBeginsWith;

      if Testo.EndsWith('*') then
      begin
        OperatorKind := foContains;
        Testo := Copy(Testo, 1, Length(Testo) - 1);
      end;

      if Testo <> '' then
        Value := Testo;
    end;
  end;

  Result := True;
end;

procedure TzSqlResultGrid.FilterByValue;
var
  Colonna: TcxGridDBColumn;
  Valore: Variant;
  Operatore: TcxFilterOperatorKind;
begin
  Colonna := FocusedColumn;

  if not Assigned(Colonna) or not Assigned(Colonna.DataBinding.Field) then
    Exit;

  if not AskFilterValue(Colonna.DataBinding.Field, Valore, Operatore) then
    Exit;

  // come zDbView: il valore nuovo sostituisce le condizioni della colonna;
  // un valore vuoto le toglie soltanto
  if VarIsNull(Valore) then
    GridView.DataController.Filter.RemoveItemByItemLink(Colonna)
  else
    AddColumnFilter(Colonna, Operatore, Valore, VarToStr(Valore), True);
end;

procedure TzSqlResultGrid.FilterByCell(Kind: TzResultGridCellFilter);
var
  Colonna: TcxGridDBColumn;
  Campo: TField;
  Valore: Variant;
begin
  Colonna := FocusedColumn;

  if not Assigned(Colonna) or not Assigned(GridView.Controller.FocusedRecord) then
    Exit;

  Campo := Colonna.DataBinding.Field;

  if not FilterableField(Campo) then
    Exit;

  Valore := Campo.Value;

  // una cella vuota: uguale e diverso sono vuoto e non vuoto
  if VarIsNull(Valore) then
    case Kind of
      rgcfEqual:
        Kind := rgcfBlank;
      rgcfNotEqual:
        Kind := rgcfNotBlank;
      rgcfGreaterEqual, rgcfLessEqual, rgcfContains:
        Exit;
    end;

  // le condizioni si aggiungono a quelle già presenti, in AND, come il
  // sottomenu dei filtri di zDbView: più "diverso da" escludono più valori.
  // Il valore è quello del campo, non il testo mostrato; per vuoto e non
  // vuoto Null, che l'adattatore di zFb.GridServerFilter scrive IS NULL e
  // IS NOT NULL
  case Kind of
    rgcfEqual:
      AddColumnFilter(Colonna, foEqual, Valore, Campo.DisplayText, False);
    rgcfNotEqual:
      AddColumnFilter(Colonna, foNotEqual, Valore, Campo.DisplayText, False);
    rgcfGreaterEqual:
      AddColumnFilter(Colonna, foGreaterEqual, Valore, Campo.DisplayText, False);
    rgcfLessEqual:
      AddColumnFilter(Colonna, foLessEqual, Valore, Campo.DisplayText, False);
    rgcfContains:
      AddColumnFilter(Colonna, foContains, Campo.AsString, Campo.AsString, False);
    rgcfBlank:
      AddColumnFilter(Colonna, foEqual, Null, '', False);
    rgcfNotBlank:
      AddColumnFilter(Colonna, foNotEqual, Null, '', False);
  end;
end;

procedure TzSqlResultGrid.OpenFilterDialog;
begin
  // la finestra dei filtri di DevExpress (costruttore delle condizioni su
  // tutte le colonne), come OpenFilterDialog di zDbView: senza colonna, che
  // aprirebbe il "Filtro personalizzato" di quella colonna sola. Alla
  // conferma il cambio di filtro passa per Filter.OnChanged, quindi con il
  // filtro sul server diventa la WHERE
  GridView.Filtering.RunCustomizeDialog(nil);
end;

procedure TzSqlResultGrid.ClearFilter;
begin
  GridView.DataController.Filter.Clear;
end;

procedure TzSqlResultGrid.ActionFilterByValueExecute(Sender: TObject);
begin
  FilterByValue;
end;

procedure TzSqlResultGrid.ActionFilterDialogExecute(Sender: TObject);
begin
  OpenFilterDialog;
end;

procedure TzSqlResultGrid.ActionClearFilterExecute(Sender: TObject);
begin
  ClearFilter;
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

function TzSqlResultGrid.RigheDaCopiare: TArray<TcxCustomGridRecord>;
var
  Indice: Integer;
  Riga: TcxCustomGridRecord;
  Righe: TList<TcxCustomGridRecord>;
begin
  Righe := TList<TcxCustomGridRecord>.Create;
  try
    for Indice := 0 to GridView.Controller.SelectedRecordCount - 1 do
    begin
      Riga := GridView.Controller.SelectedRecords[Indice];

      // le righe di gruppo non hanno valori di colonna
      if Assigned(Riga) and Riga.IsData then
        Righe.Add(Riga);
    end;

    // selezione vuota (fuoco su una riga di gruppo, poi spostato con i
    // tasti): resta la riga focalizzata, come prima della multiselezione
    if Righe.Count = 0 then
    begin
      Riga := GridView.Controller.FocusedRecord;

      if Assigned(Riga) and Riga.IsData then
        Righe.Add(Riga);
    end;

    // SelectedRecords segue l'ordine dei clic: gli appunti quello della
    // griglia, cioè la posizione della riga fra quelle mostrate
    Righe.Sort(TComparer<TcxCustomGridRecord>.Construct(
      function(const Prima, Seconda: TcxCustomGridRecord): Integer
      begin
        Result := Prima.Index - Seconda.Index;
      end));

    Result := Righe.ToArray;
  finally
    FreeAndNil(Righe);
  end;
end;

function TzSqlResultGrid.TestoPerAppunti(Riga: TcxCustomGridRecord; Colonna: TcxGridColumn; const Multiplo: Boolean): string;
begin
  Result := Riga.DisplayTexts[Colonna.Index];

  // come Excel: un valore con separatori dentro va fra virgolette, con le
  // virgolette interne raddoppiate, altrimenti spezza righe e colonne
  if Multiplo and ((Pos(#9, Result) > 0) or (Pos(#10, Result) > 0) or (Pos(#13, Result) > 0) or (Pos('"', Result) > 0)) then
    Result := '"' + StringReplace(Result, '"', '""', [rfReplaceAll]) + '"';
end;

procedure TzSqlResultGrid.actCopiaCellaExecute(Sender: TObject);
var
  Colonna: TcxGridDBColumn;
  Righe: TArray<TcxCustomGridRecord>;
  Riga: TcxCustomGridRecord;
  Testo: TStringBuilder;
  Multiplo: Boolean;
begin
  Colonna := FocusedColumn;

  if not Assigned(Colonna) then
    Exit;

  Righe := RigheDaCopiare;

  if Length(Righe) = 0 then
    Exit;

  Multiplo := Length(Righe) > 1;

  Testo := TStringBuilder.Create;
  try
    for Riga in Righe do
    begin
      if Testo.Length > 0 then
        Testo.Append(sLineBreak);

      Testo.Append(TestoPerAppunti(Riga, Colonna, Multiplo));
    end;

    Clipboard.AsText := Testo.ToString;
  finally
    FreeAndNil(Testo);
  end;
end;

procedure TzSqlResultGrid.actCopiaRigaExecute(Sender: TObject);
var
  Indice: Integer;
  Righe: TArray<TcxCustomGridRecord>;
  Riga: TcxCustomGridRecord;
  Testo: TStringBuilder;
  Multiplo: Boolean;
begin
  Righe := RigheDaCopiare;

  if Length(Righe) = 0 then
    Exit;

  // più di un valore: anche una riga sola con più colonne si incolla in
  // Excel cella per cella, quindi le virgolette servono già lì
  Multiplo := (Length(Righe) > 1) or (GridView.VisibleColumnCount > 1);

  Testo := TStringBuilder.Create;
  try
    for Riga in Righe do
    begin
      if Testo.Length > 0 then
        Testo.Append(sLineBreak);

      for Indice := 0 to GridView.VisibleColumnCount - 1 do
      begin
        if Indice > 0 then
          Testo.Append(#9);

        Testo.Append(TestoPerAppunti(Riga, GridView.VisibleColumns[Indice], Multiplo));
      end;
    end;

    Clipboard.AsText := Testo.ToString;
  finally
    FreeAndNil(Testo);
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
      // dimensione è più utile di un errore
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

  EsportaConTuttiIRecord(procedure begin ExportGridToXLSX(FileName, cxGrid); end);
end;

procedure TzSqlResultGrid.actEsportaCsvExecute(Sender: TObject);
var
  FileName: string;
begin
  if not EsportaChiediNomeFile('Testo separato da punto e virgola', 'csv', FileName) then
    Exit;

  EsportaConTuttiIRecord(procedure begin ExportGridToCSV(FileName, cxGrid, True, True, ';'); end);
end;

procedure TzSqlResultGrid.actEsportaHtmlExecute(Sender: TObject);
var
  FileName: string;
begin
  if not EsportaChiediNomeFile('Pagina HTML', 'html', FileName) then
    Exit;

  EsportaConTuttiIRecord(procedure begin ExportGridToHTML(FileName, cxGrid); end);
end;

// ---------------------------------------------------------------------------
// Disposizione delle colonne
// ---------------------------------------------------------------------------

procedure TzSqlResultGrid.SaveLayout(const FileName, Chiave: string);
begin
  if GridView.ColumnCount = 0 then
    Exit;

  // AReCreate a False: più disposizioni convivono nello stesso file,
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
  actCopiaRiga.Enabled := Attivo and (Assigned(GridView.Controller.FocusedRecord) or (GridView.Controller.SelectedRecordCount > 0));
  actVediValore.Enabled := Attivo and Assigned(Campo);

  actImpostaNull.Enabled := Attivo and Assigned(Campo) and GridView.OptionsData.Editing;
  actImpostaVuoto.Enabled := actImpostaNull.Enabled;

  FActionFilterByValue.Enabled := Attivo and FilterableField(Campo) and Assigned(GridView.Controller.FocusedRecord);
  FActionFilterDialog.Enabled := Attivo and (GridView.ColumnCount > 0);
  FActionClearFilter.Enabled := Attivo and (GridView.DataController.Filter.Root.Count > 0);

  actRigaFiltri.Checked := GridView.FilterRow.Visible;
  actRaggruppamento.Checked := GridView.OptionsView.GroupByBox;
  actPiePagina.Checked := GridView.OptionsView.Footer;
  actRicerca.Checked := GridView.Controller.IsFindPanelVisible;
end;

end.
