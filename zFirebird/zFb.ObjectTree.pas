// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit zFb.ObjectTree;

// Albero degli oggetti della libreria, con ricerca: lo stesso in zFbExpert e
// poi in GestyTools (fase 8 dell'architettura riusabile). Viene dall'albero
// della finestra principale di zFbExpert (FillTree, FillObjectNodes, ricerca,
// doppio clic), che fino al 2026-11-13 stava in zFbExpert.Main.
//
// Due modi:
//  - con SessionManager: un nodo per ogni database del registro, e sotto i
//    database collegati le categorie con i loro oggetti (zFbExpert);
//  - con Session soltanto: le categorie della sessione direttamente alla
//    radice (un programma con un solo database, come GestyTools).
//
//   PROVA [collegato]
//     Domini (12)
//     Tabelle (40)
//       PROVA_GUI
//     ...
//
// Doppio clic, Invio o la voce "Apri l'oggetto" del menu su un oggetto
// chiedono all'ospite di aprirne l'editor (IzFbHost.OpenObject, trovato con
// HostOf); su un database non collegato il doppio clic chiama
// OnDatabaseOpen, perché collegarsi (password, package META) è compito
// dell'ospite.
//
// Albero su TcxTreeList con il find panel di DevExpress (dal 2026-11-16,
// rilascio 034, richiesta dell'utente "il tree: attiva la ricerca con il
// findpanel"; prima era un TcxTreeView con una casella di ricerca sopra, che
// rifaceva l'albero a ogni ricerca). Il find panel sta sempre in cima, in
// forma compatta, e filtra: restano i nodi il cui nome contiene il testo,
// con i nodi che li contengono, e il testo trovato è evidenziato. Le
// categorie e le cartelle che contengono risultati si aprono, e si richiudono
// quando la ricerca si svuota; il conteggio fra parentesi delle categorie
// conta i nodi rimasti (ApplySearchResults). L'albero non si rifà più a
// ogni ricerca: il filtro lavora sui nodi già caricati.
//
// Eccezioni e ruoli (dal 2026-11-13) compaiono solo quando la sessione li ha
// nel modello, cioè con il package META 3.0.0
// (TzFbSession.ExceptionsAndRolesAvailable): con la 2.0 le due categorie non
// ci sono, invece di comparire vuote. Gli indici non hanno una categoria: su
// un database grande sarebbero migliaia di nodi, e si aprono dalla scheda
// Indici della tabella.
//
// Set di caratteri, collazioni e utenti (dal 2026-11-13) compaiono anch'essi
// solo con META 3.0.0: i primi due dagli elenchi della sessione
// (TzFbSession.CharacterSets, Collations), gli utenti da SEC$USERS, letti a
// ogni Refresh con zFb.Security perché non stanno nel modello. Se il
// collegamento non può leggere SEC$USERS la categoria Utenti non compare.
//
// Trigger di database (dal 2026-11-16, rilascio 034, richiesta dell'utente
// "stai elencando anche i trigger del db?"): i trigger di database (ON
// CONNECT, ON TRANSACTION ...) e i trigger DDL, che non hanno una tabella,
// stanno nella categoria "Trigger di database" e non fra i trigger di
// tabella. Il tipo si riconosce da RDB$TRIGGER_TYPE con zFb.TriggerTypes, non
// con TzmdTrigger.IsDbTrigger di zBase, che non riconosce i trigger DDL con
// istruzioni specifiche.
//
// L'albero non si aggiorna da solo: l'ospite chiama Refresh quando collega,
// scollega o ricarica i metadati, perché è lui a sapere quando succede.
// Refresh rimette la scelta sul nodo che era scelto prima, se c'è ancora, e
// riapre le categorie che erano aperte.
//
// Cartelle del registro (dal 2026-11-14, solo con SessionManager): i database
// stanno sotto le loro cartelle (zFb.Registry), ogni cartella con la sua
// icona e il suo colore, che vale anche per i database e le cartelle che
// contiene se non ne hanno uno proprio. Le cartelle vengono prima dei
// database e sono in ordine di nome; i database restano nell'ordine del
// registro. Lo stato aperto o chiuso di una cartella si scrive nel registro
// (non quando la apre la ricerca).
//
// Trascinamento:
//  - dentro l'albero, una cartella o un database su una cartella (o su un
//    database, che vale come la sua cartella, o sullo spazio vuoto, che vale
//    come radice) li sposta lì; l'albero cambia il registro e chiama
//    OnRegistryChanged, perché salvarlo è compito dell'ospite. Lo
//    spostamento dei nodi che il TcxTreeList farebbe da sé è spento
//    (TreeMoveTo): l'albero si rifà dal registro alla fine del trascinamento;
//  - da Esplora risorse, uno o più file sull'albero chiamano OnFilesDropped
//    con i nomi e la cartella del punto di rilascio: registrare i database
//    (finestra, controlli, salvataggio) è compito dell'ospite. I file
//    arrivano con WM_DROPFILES alla finestra del TcxTreeList (che non ha una
//    finestra interna come il TcxTreeView), presa da TreeWindowProc; la
//    finestra accetta i file da quando ha la sua maniglia.
//
// Il trascinamento interno parte alla pressione del tasto (TreeMouseDown)
// con BeginDrag(False, soglia), come nella versione su TcxTreeView del
// 2026-11-14, e non con DragMode = dmAutomatic: così parte solo da cartelle
// e database, e un clic senza movimento resta un clic.
//
// Icona delle cartelle (dal 2026-11-14): il percorso di un file (.ico, .png,
// .svg, .bmp, .exe, .dll) o, come prima, il nome di un svg di dx.Immagini.
// L'immagine di un file si aggiunge una volta sola alla lista unica
// dx.Immagini (FolderImageIndex), invece di creare una lista nuova.
//
// Nodo scelto: con il TcxTreeList i colori della selezione sono quelli dello
// skin senza disegno proprio; il colore delle cartelle non si applica al
// nodo scelto, dove potrebbe non leggersi. Con l'albero senza fuoco (un
// editor aperto dall'albero) il colore "inattivo" dello skin, provato sul
// banco, è uguale allo sfondo e il nodo scelto non si vedeva più: anche
// senza fuoco si usano i colori della selezione dello skin
// (UpdateInactiveStyle, rifatto a ogni cambio di fuoco perché lo skin si
// può cambiare mentre il programma è aperto). Righe tutte dello stesso
// colore, come un albero, senza le righe alternate che lo skin darebbe. DrawSkinSelection resta per i
// TcxTreeView (la finestra di scelta della cartella di zFbExpert).

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vcl.Menus,
  Vcl.Graphics,
  cxStyles,
  cxCustomData,
  cxTL,
  cxTreeView,
  zMetadata,
  zFb.Registry,
  zFb.Session;

type
  // otnFolder in fondo: gli altri valori restano quelli di prima
  TzFbObjectTreeNodeKind = (otnDatabase, otnCategory, otnObject, otnFolder);

  // Cosa rappresenta un nodo. Le informazioni stanno in un elenco
  // dell'albero, non nel nodo: il nodo conserva solo il puntatore.
  TzFbObjectTreeNodeInfo = class
  public
    Kind: TzFbObjectTreeNodeKind;
    Registration: TzFbDatabaseRegistration;
    Session: TzFbSession;
    Element: TMetadataElement;
    ObjectName: string;
    // cartella del nodo di cartella; per gli altri nodi nil
    Folder: TzFbDatabaseFolder;
    // nome della categoria senza il conteggio ("Tabelle"); vuoto per gli
    // altri nodi
    Caption: string;
  end;

  TzFbObjectTreeDatabaseEvent = procedure(Sender: TObject; Registration: TzFbDatabaseRegistration) of object;

  // file lasciati sull'albero da Esplora risorse; Folder = cartella del punto
  // di rilascio (nil = radice)
  TzFbObjectTreeFilesEvent = procedure(Sender: TObject; Files: TStrings; Folder: TzFbDatabaseFolder) of object;

  TzFbObjectTree = class(TCustomPanel)
  private
    FSessionManager: TzFbSessionManager;
    FSession: TzFbSession;
    FTree: TcxTreeList;
    FColumn: TcxTreeListColumn;
    // finestra del TcxTreeList prima di TreeWindowProc
    FTreeWindowProc: TWndMethod;
    // risultati della ricerca applicati fuori dall'evento del TcxTreeList,
    // che arriva mentre il controllo sta ancora aggiornando i nodi
    FSearchTimer: TTimer;
    FMenu: TPopupMenu;
    FMenuOpen: TMenuItem;
    FMenuRefresh: TMenuItem;
    FNodeInfos: TObjectList<TzFbObjectTreeNodeInfo>;
    // nodi aperti dalla ricerca, da richiudere quando la ricerca si svuota
    FSearchExpanded: TList<TcxTreeListNode>;
    // stili del colore delle cartelle, uno per colore
    FStyles: TcxStyleRepository;
    FColorStyles: TDictionary<Integer, TcxStyle>;
    // nodo scelto con l'albero senza fuoco (UpdateInactiveStyle)
    FInactiveStyle: TcxStyle;
    FOnDatabaseOpen: TzFbObjectTreeDatabaseEvent;
    FOnChange: TNotifyEvent;
    FOnFilesDropped: TzFbObjectTreeFilesEvent;
    FOnRegistryChanged: TNotifyEvent;
    // finestra che accetta i file di Esplora risorse: cambia se la maniglia
    // viene ricreata
    FDropHandle: HWND;
    // durante Refresh e la ricerca l'apertura dei nodi non va scritta nel
    // registro
    FFilling: Boolean;
    // nodo trascinato dentro l'albero: quello premuto
    FDragNode: TcxTreeListNode;
    // il trascinamento ha cambiato il registro: l'albero si rifà alla fine
    FDragMoved: Boolean;

    procedure SetSessionManager(const Value: TzFbSessionManager);
    procedure SetSession(const Value: TzFbSession);
    function GetSearchText: string;
    procedure SetSearchText(const Value: string);

    function NodeImage(Kind: TzFbObjectTreeNodeKind; Element: TMetadataElement): Integer;
    function NodeInfo(Node: TcxTreeListNode): TzFbObjectTreeNodeInfo;
    function AddNode(Parent: TcxTreeListNode; const Text: string; Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration;
      Session: TzFbSession; Element: TMetadataElement; const ObjectName: string): TcxTreeListNode;
    procedure FillObjectNodes(ParentNode: TcxTreeListNode; Session: TzFbSession);
    procedure FillRegistryNodes(ParentNode: TcxTreeListNode; Folder: TzFbDatabaseFolder);
    procedure AddDatabaseNode(ParentNode: TcxTreeListNode; Registration: TzFbDatabaseRegistration);
    function GetMenu: TPopupMenu;
    procedure ApplySearchResults;
    function CategoryKey(Info: TzFbObjectTreeNodeInfo): string;

    // cartella del nodo: la cartella stessa, quella del database per un nodo
    // di database o dei suoi oggetti, nil per la radice
    function FolderOfNode(Node: TcxTreeListNode): TzFbDatabaseFolder;
    function NodeColor(Node: TcxTreeListNode): Integer;
    function ColorStyle(Color: Integer): TcxStyle;
    procedure UpdateInactiveStyle;
    // larghezza della colonna sul nodo visibile più largo (rilascio 040)
    procedure AdaptColumnWidth;
    procedure SelectNode(Node: TcxTreeListNode);
    procedure SelectMatching(Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration; Folder: TzFbDatabaseFolder; Element: TMetadataElement;
      const ObjectName: string; const CategoryText: string);

    procedure TreeWindowProc(var Message: TMessage);
    procedure CheckDropTarget;
    procedure HandleDropFiles(Drop: THandle);
    procedure TreeGetContentStyle(Sender: TcxCustomTreeList; AColumn: TcxTreeListColumn; ANode: TcxTreeListNode; var AStyle: TcxStyle);
    procedure TreeExpanded(Sender: TcxCustomTreeList; ANode: TcxTreeListNode);
    procedure TreeCollapsed(Sender: TcxCustomTreeList; ANode: TcxTreeListNode);
    procedure TreeMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure TreeMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure TreeDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure TreeDragDrop(Sender, Source: TObject; X, Y: Integer);
    procedure TreeEndDrag(Sender, Target: TObject; X, Y: Integer);
    procedure TreeMoveTo(Sender: TcxCustomTreeList; AttachNode: TcxTreeListNode; AttachMode: TcxTreeListNodeAttachMode; Nodes: TList;
      var IsCopy, Done: Boolean);
    function IsOwnDrag(Source: TObject): Boolean;
    function CanDropOn(Dragged, Target: TcxTreeListNode): Boolean;

    procedure TreeFindCriteriaChanged(Sender: TcxDataFindCriteria; const AChanges: TcxDataFindCriteriaChanges);
    procedure SearchTimerTimer(Sender: TObject);
    procedure TreeDblClick(Sender: TObject);
    procedure TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure TreeFocusedNodeChanged(Sender: TcxCustomTreeList; APrevFocusedNode, AFocusedNode: TcxTreeListNode);
    procedure MenuPopup(Sender: TObject);
    procedure MenuOpenClick(Sender: TObject);
    procedure MenuRefreshClick(Sender: TObject);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Resize; override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Ricostruisce l'albero, mantenendo la ricerca scritta
    procedure Refresh; reintroduce;

    // Apre l'oggetto del nodo scelto tramite l'ospite; False se il nodo non è
    // un oggetto o l'ospite non l'ha aperto
    function OpenSelected: Boolean;

    function SelectedInfo: TzFbObjectTreeNodeInfo;
    // registrazione del nodo scelto, anche di una categoria o di un oggetto
    function SelectedRegistration: TzFbDatabaseRegistration;
    // sessione del nodo scelto; senza nodo, la sessione attiva del gestore o
    // quella indicata in Session
    function SelectedSession: TzFbSession;
    // cartella del nodo di cartella scelto; nil per gli altri nodi
    function SelectedFolder: TzFbDatabaseFolder;
    // cartella in cui va ciò che si crea dal nodo scelto: la cartella scelta,
    // o quella del database scelto; nil = radice
    function SelectedTargetFolder: TzFbDatabaseFolder;

    // sceglie il nodo di un database o di una cartella, aprendo le cartelle
    // che lo contengono; False se non c'è
    function SelectRegistration(Registration: TzFbDatabaseRegistration): Boolean;
    function SelectFolder(Folder: TzFbDatabaseFolder): Boolean;

    // Registra i file come se fossero stati lasciati sull'albero: chiama
    // OnFilesDropped. Serve ai comandi che scelgono i file da una finestra
    // e alle prove, che non possono trascinare da Esplora risorse.
    procedure DropFiles(Files: TStrings; Folder: TzFbDatabaseFolder);

    property SessionManager: TzFbSessionManager read FSessionManager write SetSessionManager;
    property Session: TzFbSession read FSession write SetSession;
    property Tree: TcxTreeList read FTree;
    // testo del find panel: scriverlo filtra come se l'avesse scritto
    // l'utente
    property SearchText: string read GetSearchText write SetSearchText;
    // doppio clic o Invio su un database non collegato
    property OnDatabaseOpen: TzFbObjectTreeDatabaseEvent read FOnDatabaseOpen write FOnDatabaseOpen;
    // cambio del nodo scelto
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
    // file trascinati da Esplora risorse (o passati a DropFiles)
    property OnFilesDropped: TzFbObjectTreeFilesEvent read FOnFilesDropped write FOnFilesDropped;
    // il trascinamento interno ha cambiato il registro: l'ospite lo salva
    property OnRegistryChanged: TNotifyEvent read FOnRegistryChanged write FOnRegistryChanged;
    // menu contestuale dell'albero: l'ospite ci aggiunge i suoi comandi
    property Menu: TPopupMenu read GetMenu;
  end;

// Posizione nella lista unica dx.Immagini dell'icona della cartella: un file
// (aggiunto alla lista la prima volta, poi ricordato per percorso: vettoriale
// per gli svg, ridotto alla misura della lista per gli altri), un nome di
// icona della lista, o l'icona predefinita se il file manca o non si legge.
function FolderImageIndex(Folder: TzFbDatabaseFolder): Integer;

// Imposta sul Canvas di OnCustomDrawItem di un TcxTreeView i colori dello
// skin per il nodo scelto: selezione con l'albero attivo, selezione inattiva
// senza fuoco.
procedure DrawSkinSelection(Tree: TcxCustomTreeView; Canvas: TCanvas);

implementation

uses
  Winapi.ShellAPI,
  System.Types,
  System.StrUtils,
  System.Generics.Defaults,
  System.UITypes,
  Vcl.Forms,
  cxEdit,
  dxCore,
  cxFindPanel,
  cxLookAndFeelPainters,
  dxGDIPlusClasses,
  zdx,
  zCollection,
  zFb.Host,
  zFb.Security,
  zFb.TriggerTypes;

const
  // pausa di digitazione prima di applicare la ricerca
  SearchDelay = 300;

type
  // accesso a HiddenByFilter, protetto nel TcxTreeListNode: i nodi dei
  // database restano visibili durante la ricerca (ApplySearchResults). Mai
  // istanziata, solo per il cast
  TzFbTreeListNodeAccess = class(TcxTreeListNode);

// ---------------------------------------------------------------------------
// Icone delle cartelle prese da un file
// ---------------------------------------------------------------------------

// user32: estrae un'icona della misura chiesta da .ico, .exe e .dll (anche le
// icone grandi in PNG); ExtractIconEx dà solo le due misure di sistema
function PrivateExtractIcons(lpszFile: PWideChar; nIconIndex, cxIcon, cyIcon: Integer; phicon: Pointer; piconid: Pointer; nIcons, flags: UINT): UINT;
  stdcall; external user32 name 'PrivateExtractIconsW';

var
  // percorso in maiuscolo -> posizione in dx.Immagini (-1 = file illeggibile)
  ImmaginiDaFile: TDictionary<string, Integer> = nil;

function CaricaImmagineFile(const FileName: string): Integer;
var
  Estensione: string;
  Larghezza: Integer;
  Altezza: Integer;
  Maniglia: HICON;
  Icona: TIcon;
  Immagine: TdxSmartImage;
begin
  Result := -1;
  Larghezza := dx.Immagini.Width;
  Altezza := dx.Immagini.Height;
  Estensione := LowerCase(ExtractFileExt(FileName));

  if (Estensione = '.ico') or (Estensione = '.exe') or (Estensione = '.dll') then
  begin
    Maniglia := 0;

    if (PrivateExtractIcons(PWideChar(FileName), 0, Larghezza, Altezza, @Maniglia, nil, 1, 0) = 0) or (Maniglia = 0) then
      Exit;

    Icona := TIcon.Create;
    try
      // l'icona libera la maniglia
      Icona.Handle := Maniglia;
      Result := dx.Immagini.AddIcon(Icona);
    finally
      FreeAndNil(Icona);
    end;

    Exit;
  end;

  Immagine := TdxSmartImage.Create;
  try
    Immagine.LoadFromFile(FileName);

    if Immagine.Empty then
      Exit;

    // un'immagine a punti più grande della lista verrebbe tagliata in tante
    // icone: si riduce prima alla misura della lista; lo svg resta vettoriale
    if Estensione <> '.svg' then
      Immagine.Resize(TSize.Create(Larghezza, Altezza));

    // il percorso come nome di origine: non si confonde con i nomi delle
    // icone della lista, che non hanno percorso, cercati da dx.IndiceIcona
    Result := dx.Immagini.Add(Immagine, '', FileName);
  finally
    FreeAndNil(Immagine);
  end;
end;

function FileImageIndex(const FileName: string): Integer;
var
  Chiave: string;
begin
  if not Assigned(ImmaginiDaFile) then
    ImmaginiDaFile := TDictionary<string, Integer>.Create;

  Chiave := AnsiUpperCase(ExpandFileName(FileName));

  if ImmaginiDaFile.TryGetValue(Chiave, Result) then
    Exit;

  // un file mancante non si ricorda: può comparire dopo (disco di rete)
  if not FileExists(FileName) then
    Exit(-1);

  try
    Result := CaricaImmagineFile(FileName);
  except
    // file che non è un'immagine: icona predefinita, senza errori
    Result := -1;
  end;

  ImmaginiDaFile.Add(Chiave, Result);
end;

function FolderImageIndex(Folder: TzFbDatabaseFolder): Integer;
var
  Nome: string;
begin
  Result := -1;

  if Assigned(Folder) then
  begin
    Nome := Trim(Folder.ImageName);

    if TzFbDatabaseFolder.IsImageFile(Nome) then
      Result := FileImageIndex(Nome)
    else if Nome <> '' then
      Result := dx.IndiceIcona(Nome);
  end;

  // file mancante, icona scritta male o tolta dalla lista: la predefinita
  if Result < 0 then
    Result := dx.IndiceIcona(TzFbDatabaseFolder.IconaPredefinita);
end;

type
  // Style è protetta in TcxCustomTreeView (pubblicata solo in TcxTreeView)
  TcxCustomTreeViewAccess = class(TcxCustomTreeView);

procedure DrawSkinSelection(Tree: TcxCustomTreeView; Canvas: TCanvas);
var
  Painter: TcxCustomLookAndFeelPainter;
  Sfondo: TColor;
  Testo: TColor;
begin
  Painter := TcxCustomTreeViewAccess(Tree).Style.LookAndFeel.Painter;

  if Tree.InnerTreeView.Focused then
  begin
    Sfondo := Painter.DefaultSelectionColor;
    Testo := Painter.DefaultSelectionTextColor;
  end
  else
  begin
    Sfondo := Painter.DefaultInactiveColor;
    Testo := Painter.DefaultInactiveTextColor;
  end;

  // painter senza colori propri (stile nativo): quelli di sistema
  if (Sfondo = clNone) or (Sfondo = clDefault) then
    Sfondo := clHighlight;

  if (Testo = clNone) or (Testo = clDefault) then
    Testo := clHighlightText;

  // il TreeView nativo, a differenza della lista, usa i colori indicati qui
  // anche per il nodo scelto (Vcl.ComCtrls, CDDS_ITEMPREPAINT)
  Canvas.Brush.Color := Sfondo;
  Canvas.Font.Color := Testo;
end;

constructor TzFbObjectTree.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 280;
  Height := 400;

  FNodeInfos := TObjectList<TzFbObjectTreeNodeInfo>.Create(True);
  FSearchExpanded := TList<TcxTreeListNode>.Create;
  FColorStyles := TDictionary<Integer, TcxStyle>.Create;
  FStyles := TcxStyleRepository.Create(Self);

  FTree := TcxTreeList.Create(Self);
  FTree.Parent := Self;
  FTree.Align := alClient;
  FTree.Images := dx.Immagini;

  // una sola colonna, senza intestazione: l'albero sembra un TreeView.
  // Modifica (2026-11-17, rilascio 040): la colonna non si adatta più alla
  // larghezza dell'albero, che tagliava i nomi lunghi senza scorrimento: è
  // larga quanto il nodo visibile più largo, e mai meno dell'albero
  // (AdaptColumnWidth); se è più larga compare lo scorrimento orizzontale
  FTree.OptionsView.Headers := False;
  FTree.OptionsView.ColumnAutoWidth := False;
  FTree.OptionsView.ShowRoot := True;
  FTree.OptionsView.FocusRect := False;
  FTree.OptionsData.Editing := False;
  FTree.OptionsData.Deleting := False;
  FTree.OptionsSelection.CellSelect := False;
  FTree.OptionsSelection.HideSelection := False;
  FTree.OptionsSelection.MultiSelect := False;
  FTree.Styles.UseOddEvenStyles := bFalse;

  FInactiveStyle := TcxStyle(FStyles.CreateItem(TcxStyle));
  FTree.Styles.Inactive := FInactiveStyle;

  FColumn := FTree.CreateColumn;
  FColumn.DataBinding.ValueType := 'String';
  FColumn.Options.Editing := False;
  FColumn.Options.Filtering := False;
  FColumn.Options.Sorting := False;

  // find panel sempre visibile, compatto, che filtra ed evidenzia: prende il
  // posto della casella di ricerca di prima
  FTree.FindPanel.DisplayMode := fpdmAlways;
  FTree.FindPanel.Layout := fplCompact;
  FTree.FindPanel.Behavior := fcbFilter;
  FTree.FindPanel.HighlightSearchResults := True;
  FTree.FindPanel.UseDelayedFind := True;
  FTree.FindPanel.ApplyInputDelay := SearchDelay;
  FTree.FindPanel.ShowCloseButton := False;
  FTree.FindPanel.ShowFindButton := False;
  FTree.FindPanel.ShowNextButton := False;
  FTree.FindPanel.ShowPreviousButton := False;
  FTree.FindPanel.InfoText := 'Cerca un oggetto...';
  FTree.OnFindCriteriaChanged := TreeFindCriteriaChanged;

  FTree.OnDblClick := TreeDblClick;
  FTree.OnKeyDown := TreeKeyDown;
  FTree.OnFocusedNodeChanged := TreeFocusedNodeChanged;
  FTree.OnExpanded := TreeExpanded;
  FTree.OnCollapsed := TreeCollapsed;
  FTree.Styles.OnGetContentStyle := TreeGetContentStyle;

  // trascinamento di cartelle e database dentro l'albero: parte da
  // TreeMouseDown, non da DragMode (vedi lì)
  FTree.OnMouseDown := TreeMouseDown;
  FTree.OnMouseUp := TreeMouseUp;
  FTree.OnDragOver := TreeDragOver;
  FTree.OnDragDrop := TreeDragDrop;
  FTree.OnEndDrag := TreeEndDrag;
  FTree.OnMoveTo := TreeMoveTo;

  // file da Esplora risorse: WM_DROPFILES arriva alla finestra dell'albero
  FTreeWindowProc := FTree.WindowProc;
  FTree.WindowProc := TreeWindowProc;

  FMenu := TPopupMenu.Create(Self);
  FMenu.Images := dx.Immagini;
  FMenu.OnPopup := MenuPopup;

  FMenuOpen := TMenuItem.Create(FMenu);
  FMenuOpen.Caption := 'Apri l''oggetto';
  FMenuOpen.ImageIndex := dx.IndiceIcona('link');
  FMenuOpen.Default := True;
  FMenuOpen.OnClick := MenuOpenClick;
  FMenu.Items.Add(FMenuOpen);

  FMenuRefresh := TMenuItem.Create(FMenu);
  FMenuRefresh.Caption := 'Ridisegna l''albero';
  FMenuRefresh.ImageIndex := dx.IndiceIcona('actions_refresh');
  FMenuRefresh.OnClick := MenuRefreshClick;
  FMenu.Items.Add(FMenuRefresh);

  FTree.PopupMenu := FMenu;

  FSearchTimer := TTimer.Create(Self);
  FSearchTimer.Enabled := False;
  FSearchTimer.Interval := 10;
  FSearchTimer.OnTimer := SearchTimerTimer;
end;

destructor TzFbObjectTree.Destroy;
begin
  if Assigned(FSearchTimer) then
    FSearchTimer.Enabled := False;

  SessionManager := nil;
  Session := nil;

  // i nodi guardano le informazioni: prima si staccano i gestori che le
  // leggono, poi si svuota l'albero
  if Assigned(FTree) then
  begin
    FTree.WindowProc := FTreeWindowProc;
    FTree.OnFindCriteriaChanged := nil;
    FTree.OnFocusedNodeChanged := nil;
    FTree.OnExpanded := nil;
    FTree.OnCollapsed := nil;
    FTree.Styles.OnGetContentStyle := nil;
    FTree.Clear;
  end;

  FreeAndNil(FNodeInfos);
  FreeAndNil(FSearchExpanded);
  FreeAndNil(FColorStyles);

  inherited;
end;

procedure TzFbObjectTree.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if Operation <> opRemove then
    Exit;

  if AComponent = FSessionManager then
  begin
    FSessionManager := nil;

    if not (csDestroying in ComponentState) then
      Refresh;
  end
  else if AComponent = FSession then
  begin
    FSession := nil;

    if not (csDestroying in ComponentState) then
      Refresh;
  end;
end;

procedure TzFbObjectTree.SetSessionManager(const Value: TzFbSessionManager);
begin
  if FSessionManager = Value then
    Exit;

  if Assigned(FSessionManager) then
    FSessionManager.RemoveFreeNotification(Self);

  FSessionManager := Value;

  if Assigned(FSessionManager) then
    FSessionManager.FreeNotification(Self);

  if not (csDestroying in ComponentState) then
  begin
    CheckDropTarget;
    Refresh;
  end;
end;

procedure TzFbObjectTree.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  if Assigned(FSession) then
    FSession.RemoveFreeNotification(Self);

  FSession := Value;

  if Assigned(FSession) then
    FSession.FreeNotification(Self);

  if not (csDestroying in ComponentState) then
    Refresh;
end;

function TzFbObjectTree.GetSearchText: string;
begin
  Result := FTree.FindCriteria.Text;
end;

procedure TzFbObjectTree.SetSearchText(const Value: string);
begin
  FTree.FindCriteria.Text := Value;
end;

// ---------------------------------------------------------------------------
// Riempimento
// ---------------------------------------------------------------------------

function TzFbObjectTree.NodeImage(Kind: TzFbObjectTreeNodeKind; Element: TMetadataElement): Integer;
var
  Name: string;
begin
  if Kind = otnDatabase then
    Exit(dx.IndiceIcona('database'));

  // l'icona della cartella sta nella cartella: la mette FillRegistryNodes
  if Kind = otnFolder then
    Exit(dx.IndiceIcona(TzFbDatabaseFolder.IconaPredefinita));

  // nomi dei file svg della lista unica dx.Immagini, senza estensione
  case Element of
    meDomain:
      Name := 'bo_category';
    meTable:
      Name := 'actions_table';
    meView:
      Name := 'simpleview';
    meStoredProc:
      Name := 'actions_database__play';
    meFunc:
      Name := 'morefunctions';
    mePackage:
      Name := 'package-variant-closed';
    meTrigger:
      Name := 'actions_bell';
    meSequence:
      Name := 'format-list-numbered';
    meException:
      Name := 'warning';
    meRole:
      Name := 'security_key';
    meIndex:
      Name := 'sortasc';
    meCharacterSet:
      Name := 'font';
    meCollation:
      Name := 'changetextcase';
    meUser:
      Name := 'bo_user';
  else
    Name := '';
  end;

  Result := dx.IndiceIcona(Name);
end;

function TzFbObjectTree.NodeInfo(Node: TcxTreeListNode): TzFbObjectTreeNodeInfo;
begin
  if Assigned(Node) and Assigned(Node.Data) then
    Result := TzFbObjectTreeNodeInfo(Node.Data)
  else
    Result := nil;
end;

function TzFbObjectTree.AddNode(Parent: TcxTreeListNode; const Text: string; Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration;
  Session: TzFbSession; Element: TMetadataElement; const ObjectName: string): TcxTreeListNode;
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := TzFbObjectTreeNodeInfo.Create;
  Info.Kind := Kind;
  Info.Registration := Registration;
  Info.Session := Session;
  Info.Element := Element;
  Info.ObjectName := ObjectName;

  FNodeInfos.Add(Info);

  if Assigned(Parent) then
    Result := FTree.AddChild(Parent, Info)
  else
    Result := FTree.AddChild(FTree.Root, Info);

  Result.Texts[0] := Text;
  Result.ImageIndex := NodeImage(Kind, Element);
  Result.SelectedIndex := Result.ImageIndex;
end;

// chiave di una categoria per riaprirla dopo Refresh: database e nome
function TzFbObjectTree.CategoryKey(Info: TzFbObjectTreeNodeInfo): string;
begin
  Result := Format('%p|%s', [Pointer(Info.Registration), Info.Caption]);
end;

procedure TzFbObjectTree.Refresh;
var
  Info: TzFbObjectTreeNodeInfo;
  Kind: TzFbObjectTreeNodeKind;
  Registration: TzFbDatabaseRegistration;
  Folder: TzFbDatabaseFolder;
  Element: TMetadataElement;
  ObjectName: string;
  CategoryText: string;
  HadSelection: Boolean;
  OpenCategories: TStringList;
  Index: Integer;
  Node: TcxTreeListNode;
begin
  // scelta di prima, da rimettere dopo: i nodi e le informazioni si rifanno
  Info := SelectedInfo;
  HadSelection := Assigned(Info);
  Kind := otnDatabase;
  Registration := nil;
  Folder := nil;
  Element := meTable;
  ObjectName := '';
  CategoryText := '';

  if HadSelection then
  begin
    Kind := Info.Kind;
    Registration := Info.Registration;
    Folder := Info.Folder;
    Element := Info.Element;
    ObjectName := Info.ObjectName;
    CategoryText := Info.Caption;
  end;

  // i nodi stanno per essere rifatti: nessun riferimento a quelli vecchi
  FDragNode := nil;

  if FTree.Dragging then
    FTree.EndDrag(False);

  FSearchTimer.Enabled := False;

  // anche prima che l'albero abbia mai avuto il fuoco
  UpdateInactiveStyle;

  OpenCategories := TStringList.Create;
  try
    OpenCategories.Sorted := True;
    OpenCategories.Duplicates := dupIgnore;

    // categorie aperte dall'utente (non dalla ricerca), da riaprire
    for Index := 0 to FTree.AbsoluteCount - 1 do
    begin
      Node := FTree.AbsoluteItems[Index];
      Info := NodeInfo(Node);

      if Assigned(Info) and (Info.Kind = otnCategory) and Node.Expanded and (FSearchExpanded.IndexOf(Node) < 0) then
        OpenCategories.Add(CategoryKey(Info));
    end;

    FSearchExpanded.Clear;

    FFilling := True;
    FTree.BeginUpdate;
    try
      FTree.Clear;
      FNodeInfos.Clear;

      if Assigned(FSessionManager) then
        FillRegistryNodes(nil, nil)
      else if Assigned(FSession) and FSession.Connected and FSession.Metadata.Loaded then
        FillObjectNodes(nil, FSession);

      for Index := 0 to FTree.AbsoluteCount - 1 do
      begin
        Node := FTree.AbsoluteItems[Index];
        Info := NodeInfo(Node);

        if Assigned(Info) and (Info.Kind = otnCategory) and (OpenCategories.IndexOf(CategoryKey(Info)) >= 0) then
          Node.Expanded := True;
      end;
    finally
      FTree.EndUpdate;
      FFilling := False;
    end;
  finally
    FreeAndNil(OpenCategories);
  end;

  // la ricerca scritta resta: conteggi e categorie aperte sui nodi nuovi
  ApplySearchResults;

  if HadSelection then
    SelectMatching(Kind, Registration, Folder, Element, ObjectName, CategoryText);
end;

procedure TzFbObjectTree.FillRegistryNodes(ParentNode: TcxTreeListNode; Folder: TzFbDatabaseFolder);
var
  Registry: TzFbDatabaseRegistry;
  Folders: TList<TzFbDatabaseFolder>;
  Child: TzFbDatabaseFolder;
  FolderNode: TcxTreeListNode;
  Index: Integer;
begin
  Registry := FSessionManager.Registry;

  // cartelle in ordine di nome, prima dei database
  Folders := TList<TzFbDatabaseFolder>.Create;
  try
    if Assigned(Folder) then
      Folders.AddRange(Folder.Folders)
    else
      Folders.AddRange(Registry.Folders);

    Folders.Sort(TComparer<TzFbDatabaseFolder>.Construct(
      function(const Left, Right: TzFbDatabaseFolder): Integer
      begin
        Result := CompareText(Left.Name, Right.Name);
      end));

    for Child in Folders do
    begin
      FolderNode := AddNode(ParentNode, Child.Name, otnFolder, nil, nil, meTable, '');
      NodeInfo(FolderNode).Folder := Child;

      FolderNode.ImageIndex := FolderImageIndex(Child);
      FolderNode.SelectedIndex := FolderNode.ImageIndex;

      FillRegistryNodes(FolderNode, Child);

      FolderNode.Expanded := Child.Expanded;
    end;
  finally
    FreeAndNil(Folders);
  end;

  for Index := 0 to Registry.Count - 1 do
    if Registry[Index].Folder = Folder then
      AddDatabaseNode(ParentNode, Registry[Index]);
end;

procedure TzFbObjectTree.AddDatabaseNode(ParentNode: TcxTreeListNode; Registration: TzFbDatabaseRegistration);
var
  NodeSession: TzFbSession;
  DatabaseNode: TcxTreeListNode;
  Caption: string;
begin
  NodeSession := FSessionManager.Find(Registration);

  Caption := Registration.DisplayName;

  if Assigned(NodeSession) and NodeSession.Connected then
    Caption := Caption + ' [collegato]';

  DatabaseNode := AddNode(ParentNode, Caption, otnDatabase, Registration, NodeSession, meTable, '');

  if Assigned(NodeSession) and NodeSession.Connected and NodeSession.Metadata.Loaded then
  begin
    FillObjectNodes(DatabaseNode, NodeSession);
    DatabaseNode.Expanded := True;
  end;
end;

procedure TzFbObjectTree.SelectNode(Node: TcxTreeListNode);
begin
  Node.Focused := True;
  Node.MakeVisible;
end;

procedure TzFbObjectTree.SelectMatching(Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration; Folder: TzFbDatabaseFolder;
  Element: TMetadataElement; const ObjectName: string; const CategoryText: string);
var
  Index: Integer;
  Node: TcxTreeListNode;
  Info: TzFbObjectTreeNodeInfo;
  Found: Boolean;
begin
  for Index := 0 to FTree.AbsoluteCount - 1 do
  begin
    Node := FTree.AbsoluteItems[Index];
    Info := NodeInfo(Node);
    Found := False;

    if Assigned(Info) and (Info.Kind = Kind) then
      case Kind of
        otnFolder:
          Found := Info.Folder = Folder;
        otnDatabase:
          Found := Info.Registration = Registration;
        otnCategory:
          Found := (Info.Registration = Registration) and (Info.Element = Element) and SameText(Info.Caption, CategoryText);
        otnObject:
          Found := (Info.Registration = Registration) and (Info.Element = Element) and SameText(Info.ObjectName, ObjectName);
      end;

    // un nodo nascosto dalla ricerca non si sceglie
    if Found and not Node.IsHidden then
    begin
      SelectNode(Node);
      Exit;
    end;
  end;
end;

procedure TzFbObjectTree.FillObjectNodes(ParentNode: TcxTreeListNode; Session: TzFbSession);

  function Category(Element: TMetadataElement; const Caption: string): TcxTreeListNode;
  begin
    Result := AddNode(ParentNode, Caption, otnCategory, Session.Registration, Session, Element, '');
    NodeInfo(Result).Caption := Caption;
  end;

  procedure Conclude(Node: TcxTreeListNode);
  begin
    Node.Texts[0] := Format('%s (%d)', [NodeInfo(Node).Caption, Node.Count]);
  end;

  // Modifica (2026-11-17, rilascio 042): posizioni degli oggetti della
  // collezione in ordine di nome. Il caricamento li dà già in ordine (ORDER BY
  // delle routine di META), ma un oggetto riletto da solo
  // (TzFbSession.ReloadObject, dopo un CREATE dall'editor SQL) entra in fondo
  // alla collezione, e nell'albero finiva in fondo al suo gruppo fino al
  // ricollegamento. Il confronto è ordinale, come l'ORDER BY sui nomi di
  // Firebird: maiuscole prima delle minuscole, _ fra le due
  function SortedIndexes(Collection: TzCustomCollection): TArray<Integer>;
  var
    Names: TStringList;
    Position: Integer;
  begin
    Names := TStringList.Create;
    try
      Names.UseLocale := False;
      Names.CaseSensitive := True;
      Names.Duplicates := dupAccept;
      Names.Sorted := True;

      for Position := 0 to Collection.Count - 1 do
        Names.AddObject(TzCollectionItem(Collection.Items[Position]).Name, TObject(NativeInt(Position)));

      SetLength(Result, Names.Count);

      for Position := 0 to Names.Count - 1 do
        Result[Position] := Integer(NativeInt(Names.Objects[Position]));
    finally
      FreeAndNil(Names);
    end;
  end;

var
  DomainsNode, TablesNode, ViewsNode, ProceduresNode: TcxTreeListNode;
  FunctionsNode, PackagesNode, TriggersNode, DatabaseTriggersNode, GeneratorsNode: TcxTreeListNode;
  ExceptionsNode, RolesNode: TcxTreeListNode;
  CharacterSetsNode, CollationsNode, UsersNode: TcxTreeListNode;
  TriggerParent: TcxTreeListNode;
  Index: Integer;
  Metadata: TzMetadata;
  Users: TzFbUserList;
  UsersRead: Boolean;
begin
  Metadata := Session.Metadata;

  DomainsNode := Category(meDomain, 'Domini');
  TablesNode := Category(meTable, 'Tabelle');
  ViewsNode := Category(meView, 'Viste');
  ProceduresNode := Category(meStoredProc, 'Procedure');
  FunctionsNode := Category(meFunc, 'Funzioni');
  PackagesNode := Category(mePackage, 'Package');
  TriggersNode := Category(meTrigger, 'Trigger');
  DatabaseTriggersNode := Category(meTrigger, 'Trigger di database');
  GeneratorsNode := Category(meSequence, 'Generatori');

  ExceptionsNode := nil;
  RolesNode := nil;

  if Session.ExceptionsAndRolesAvailable then
  begin
    ExceptionsNode := Category(meException, 'Eccezioni');
    RolesNode := Category(meRole, 'Ruoli');
  end;

  CharacterSetsNode := nil;
  CollationsNode := nil;
  UsersNode := nil;

  if Session.CharacterSetsAvailable then
  begin
    CharacterSetsNode := Category(meCharacterSet, 'Set di caratteri');
    CollationsNode := Category(meCollation, 'Collations');
  end;

  for Index in SortedIndexes(Metadata.Domains) do
    AddNode(DomainsNode, Metadata.Domains[Index].Name, otnObject, Session.Registration, Session, meDomain, Metadata.Domains[Index].Name);

  for Index in SortedIndexes(Metadata.Tables) do
    AddNode(TablesNode, Metadata.Tables[Index].Name, otnObject, Session.Registration, Session, meTable, Metadata.Tables[Index].Name);

  for Index in SortedIndexes(Metadata.Views) do
    AddNode(ViewsNode, Metadata.Views[Index].Name, otnObject, Session.Registration, Session, meView, Metadata.Views[Index].Name);

  for Index in SortedIndexes(Metadata.Procedures) do
    AddNode(ProceduresNode, Metadata.Procedures[Index].Name, otnObject, Session.Registration, Session, meStoredProc, Metadata.Procedures[Index].Name);

  for Index in SortedIndexes(Metadata.Functions) do
    AddNode(FunctionsNode, Metadata.Functions[Index].Name, otnObject, Session.Registration, Session, meFunc, Metadata.Functions[Index].Name);

  for Index in SortedIndexes(Metadata.Packages) do
    AddNode(PackagesNode, Metadata.Packages[Index].Name, otnObject, Session.Registration, Session, mePackage, Metadata.Packages[Index].Name);

  // trigger di database e DDL (senza tabella) nella loro categoria
  for Index in SortedIndexes(Metadata.Triggers) do
  begin
    if IsDatabaseLevelTrigger(Metadata.Triggers[Index].TriggerType) or (Trim(Metadata.Triggers[Index].TableName) = '') then
      TriggerParent := DatabaseTriggersNode
    else
      TriggerParent := TriggersNode;

    AddNode(TriggerParent, Metadata.Triggers[Index].Name, otnObject, Session.Registration, Session, meTrigger, Metadata.Triggers[Index].Name);
  end;

  for Index in SortedIndexes(Metadata.Generators) do
    AddNode(GeneratorsNode, Metadata.Generators[Index].Name, otnObject, Session.Registration, Session, meSequence, Metadata.Generators[Index].Name);

  if Assigned(ExceptionsNode) then
    for Index in SortedIndexes(Metadata.Exceptions) do
      AddNode(ExceptionsNode, Metadata.Exceptions[Index].Name, otnObject, Session.Registration, Session, meException, Metadata.Exceptions[Index].Name);

  if Assigned(RolesNode) then
    for Index in SortedIndexes(Metadata.Roles) do
      AddNode(RolesNode, Metadata.Roles[Index].Name, otnObject, Session.Registration, Session, meRole, Metadata.Roles[Index].Name);

  Conclude(DomainsNode);
  Conclude(TablesNode);
  Conclude(ViewsNode);
  Conclude(ProceduresNode);
  Conclude(FunctionsNode);
  Conclude(PackagesNode);
  Conclude(TriggersNode);
  Conclude(DatabaseTriggersNode);
  Conclude(GeneratorsNode);

  if Assigned(ExceptionsNode) then
    Conclude(ExceptionsNode);

  if Assigned(RolesNode) then
    Conclude(RolesNode);

  if Assigned(CharacterSetsNode) then
  begin
    for Index := 0 to Session.CharacterSets.Count - 1 do
      AddNode(CharacterSetsNode, Session.CharacterSets[Index].Name, otnObject, Session.Registration, Session, meCharacterSet, Session.CharacterSets[Index].Name);

    Conclude(CharacterSetsNode);
  end;

  if Assigned(CollationsNode) then
  begin
    for Index := 0 to Session.Collations.Count - 1 do
      AddNode(CollationsNode, Session.Collations[Index].Name, otnObject, Session.Registration, Session, meCollation, Session.Collations[Index].Name);

    Conclude(CollationsNode);
  end;

  // gli utenti non sono nel modello: si leggono adesso dal server
  if TzFbSecurity.Available(Session) then
  begin
    Users := TzFbUserList.Create(True);
    try
      try
        TzFbSecurity.ReadUsers(Session, Users);
        UsersRead := True;
      except
        // collegamento senza accesso al database di sicurezza: la categoria
        // non compare, l'albero resta utilizzabile
        UsersRead := False;
      end;

      if UsersRead then
      begin
        UsersNode := Category(meUser, 'Utenti');

        for Index := 0 to Users.Count - 1 do
          AddNode(UsersNode, Users[Index].Name, otnObject, Session.Registration, Session, meUser, Users[Index].Name);

        Conclude(UsersNode);
      end;
    finally
      FreeAndNil(Users);
    end;
  end;
end;

// ---------------------------------------------------------------------------
// Ricerca (find panel)
// ---------------------------------------------------------------------------

// Dopo ogni cambio della ricerca: il conteggio delle categorie conta i nodi
// rimasti, le categorie e le cartelle con risultati si aprono, quelle aperte
// dalla ricerca precedente si richiudono.
procedure TzFbObjectTree.ApplySearchResults;
var
  Searching: Boolean;
  Index: Integer;
  Node: TcxTreeListNode;
  Child: TcxTreeListNode;
  Parent: TcxTreeListNode;
  Info: TzFbObjectTreeNodeInfo;
  Visible: Integer;
  ToExpand: TList<TcxTreeListNode>;
begin
  Searching := Trim(SearchText) <> '';

  ToExpand := TList<TcxTreeListNode>.Create;
  FFilling := True;
  FTree.BeginUpdate;
  try
    for Node in FSearchExpanded do
      Node.Expanded := False;

    FSearchExpanded.Clear;

    for Index := 0 to FTree.AbsoluteCount - 1 do
    begin
      Node := FTree.AbsoluteItems[Index];
      Info := NodeInfo(Node);

      if not Assigned(Info) then
        Continue;

      if Info.Kind = otnCategory then
      begin
        Visible := 0;
        Child := Node.getFirstChild;

        while Assigned(Child) do
        begin
          if not Child.IsHidden then
            Inc(Visible);

          Child := Child.getNextSibling;
        end;

        if Node.Texts[0] <> Format('%s (%d)', [Info.Caption, Visible]) then
          Node.Texts[0] := Format('%s (%d)', [Info.Caption, Visible]);
      end
      else if Searching and (Info.Kind = otnObject) and not Node.IsHidden then
      begin
        // oggetto trovato: si aprono i nodi che lo contengono
        Parent := Node.Parent;

        while Assigned(Parent) and (Parent <> FTree.Root) do
        begin
          if not Parent.Expanded and (ToExpand.IndexOf(Parent) < 0) then
            ToExpand.Add(Parent);

          Parent := Parent.Parent;
        end;
      end;
    end;

    for Node in ToExpand do
    begin
      Node.Expanded := True;
      FSearchExpanded.Add(Node);
    end;
  finally
    FTree.EndUpdate;
    FFilling := False;
    FreeAndNil(ToExpand);
  end;

  // Modifica (2026-11-17, rilascio 040): i database restano sempre
  // visibili, anche senza oggetti che corrispondono, e con loro le cartelle
  // che li contengono (SetHiddenByFilter scopre i genitori). Prima un
  // database non collegato, che non ha nodi sotto, spariva alla prima
  // lettera scritta e non si poteva più collegare senza svuotare la ricerca.
  // I loro oggetti restano filtrati. Va fatto dopo l'EndUpdate qui sopra: il
  // cambio dei conteggi è un cambio di dati, e il TcxTreeList all'EndUpdate
  // rifiltra tutti i nodi; scoprire un nodo invece cambia solo la struttura
  // e non fa rifiltrare
  if Searching then
  begin
    FTree.BeginUpdate;
    try
      for Index := 0 to FTree.AbsoluteCount - 1 do
      begin
        Node := FTree.AbsoluteItems[Index];
        Info := NodeInfo(Node);

        if Assigned(Info) and (Info.Kind = otnDatabase) and TzFbTreeListNodeAccess(Node).HiddenByFilter then
          TzFbTreeListNodeAccess(Node).HiddenByFilter := False;
      end;
    finally
      FTree.EndUpdate;
    end;
  end;

  AdaptColumnWidth;
end;

procedure TzFbObjectTree.TreeFindCriteriaChanged(Sender: TcxDataFindCriteria; const AChanges: TcxDataFindCriteriaChanges);
begin
  // l'evento arriva mentre il TcxTreeList sta ancora applicando i suoi
  // cambiamenti: aprire nodi e cambiare testi si fa subito dopo
  FSearchTimer.Enabled := False;
  FSearchTimer.Enabled := True;
end;

procedure TzFbObjectTree.SearchTimerTimer(Sender: TObject);
begin
  FSearchTimer.Enabled := False;

  ApplySearchResults;
end;

// ---------------------------------------------------------------------------
// Nodo scelto
// ---------------------------------------------------------------------------

function TzFbObjectTree.SelectedInfo: TzFbObjectTreeNodeInfo;
begin
  Result := NodeInfo(FTree.FocusedNode);
end;

function TzFbObjectTree.SelectedRegistration: TzFbDatabaseRegistration;
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := SelectedInfo;

  if Assigned(Info) then
    Result := Info.Registration
  else
    Result := nil;
end;

function TzFbObjectTree.SelectedSession: TzFbSession;
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := SelectedInfo;

  if Assigned(Info) and Assigned(Info.Session) then
    Exit(Info.Session);

  if Assigned(FSessionManager) then
    Result := FSessionManager.ActiveSession
  else
    Result := FSession;
end;

function TzFbObjectTree.SelectedFolder: TzFbDatabaseFolder;
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := SelectedInfo;

  if Assigned(Info) and (Info.Kind = otnFolder) then
    Result := Info.Folder
  else
    Result := nil;
end;

function TzFbObjectTree.SelectedTargetFolder: TzFbDatabaseFolder;
begin
  Result := FolderOfNode(FTree.FocusedNode);
end;

function TzFbObjectTree.FolderOfNode(Node: TcxTreeListNode): TzFbDatabaseFolder;
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Result := nil;
  Info := NodeInfo(Node);

  if not Assigned(Info) then
    Exit;

  if Info.Kind = otnFolder then
    Result := Info.Folder
  else if Assigned(Info.Registration) then
    Result := Info.Registration.Folder;
end;

function TzFbObjectTree.SelectRegistration(Registration: TzFbDatabaseRegistration): Boolean;
var
  Index: Integer;
  Info: TzFbObjectTreeNodeInfo;
begin
  for Index := 0 to FTree.AbsoluteCount - 1 do
  begin
    Info := NodeInfo(FTree.AbsoluteItems[Index]);

    if Assigned(Info) and (Info.Kind = otnDatabase) and (Info.Registration = Registration) then
    begin
      SelectNode(FTree.AbsoluteItems[Index]);
      Exit(True);
    end;
  end;

  Result := False;
end;

function TzFbObjectTree.SelectFolder(Folder: TzFbDatabaseFolder): Boolean;
var
  Index: Integer;
  Info: TzFbObjectTreeNodeInfo;
begin
  for Index := 0 to FTree.AbsoluteCount - 1 do
  begin
    Info := NodeInfo(FTree.AbsoluteItems[Index]);

    if Assigned(Info) and (Info.Kind = otnFolder) and (Info.Folder = Folder) then
    begin
      SelectNode(FTree.AbsoluteItems[Index]);
      Exit(True);
    end;
  end;

  Result := False;
end;

function TzFbObjectTree.GetMenu: TPopupMenu;
begin
  Result := FMenu;
end;

// colore di cartella valido per il nodo: della cartella stessa o, per un
// database, della sua cartella; -1 = nessuno
function TzFbObjectTree.NodeColor(Node: TcxTreeListNode): Integer;
var
  Info: TzFbObjectTreeNodeInfo;
  Folder: TzFbDatabaseFolder;
begin
  Result := -1;
  Info := NodeInfo(Node);

  // solo cartelle e database: le categorie e gli oggetti restano col colore
  // dello skin, se no un database colorato diventerebbe tutto di quel colore
  if not Assigned(Info) or not (Info.Kind in [otnFolder, otnDatabase]) then
    Exit;

  Folder := FolderOfNode(Node);

  if Assigned(Folder) and (Folder.EffectiveColor <> System.UITypes.TColors.SysNone) then
    Result := Folder.EffectiveColor;
end;

function TzFbObjectTree.ColorStyle(Color: Integer): TcxStyle;
begin
  if FColorStyles.TryGetValue(Color, Result) then
    Exit;

  Result := TcxStyle(FStyles.CreateItem(TcxStyle));
  Result.TextColor := TColor(Color);
  FColorStyles.Add(Color, Result);
end;

procedure TzFbObjectTree.UpdateInactiveStyle;
var
  Painter: TcxCustomLookAndFeelPainter;
  Sfondo: TColor;
  Testo: TColor;
begin
  Painter := FTree.LookAndFeel.Painter;
  Sfondo := Painter.DefaultSelectionColor;
  Testo := Painter.DefaultSelectionTextColor;

  // painter senza colori propri (stile nativo): quelli di sistema
  if (Sfondo = clNone) or (Sfondo = clDefault) then
    Sfondo := clHighlight;

  if (Testo = clNone) or (Testo = clDefault) then
    Testo := clHighlightText;

  if FInactiveStyle.Color <> Sfondo then
    FInactiveStyle.Color := Sfondo;

  if FInactiveStyle.TextColor <> Testo then
    FInactiveStyle.TextColor := Testo;
end;

// ---------------------------------------------------------------------------
// Colore delle cartelle, apertura delle cartelle
// ---------------------------------------------------------------------------

procedure TzFbObjectTree.TreeGetContentStyle(Sender: TcxCustomTreeList; AColumn: TcxTreeListColumn; ANode: TcxTreeListNode; var AStyle: TcxStyle);
var
  Colore: Integer;
begin
  // nodo scelto: colori dello skin, come gli altri controlli DevExpress; il
  // colore della cartella sulla selezione potrebbe non leggersi
  if not Assigned(ANode) or ANode.Focused or ANode.Selected then
    Exit;

  Colore := NodeColor(ANode);

  if Colore >= 0 then
    AStyle := ColorStyle(Colore);
end;

procedure TzFbObjectTree.TreeExpanded(Sender: TcxCustomTreeList; ANode: TcxTreeListNode);
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := NodeInfo(ANode);

  if not FFilling and Assigned(Info) and (Info.Kind = otnFolder) then
    Info.Folder.Expanded := True;

  // i nodi appena mostrati possono essere più larghi; durante Refresh e la
  // ricerca la larghezza si rifà una volta alla fine
  if not FFilling then
    AdaptColumnWidth;
end;

procedure TzFbObjectTree.TreeCollapsed(Sender: TcxCustomTreeList; ANode: TcxTreeListNode);
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := NodeInfo(ANode);

  if FFilling or not Assigned(Info) then
    Exit;

  if Info.Kind = otnFolder then
    Info.Folder.Expanded := False;

  // chiuso a mano: non è più un nodo da richiudere alla fine della ricerca
  FSearchExpanded.Remove(ANode);

  AdaptColumnWidth;
end;

procedure TzFbObjectTree.AdaptColumnWidth;
var
  Available: Integer;
begin
  if not Assigned(FTree) or not Assigned(FColumn) or (csDestroying in ComponentState) or not FTree.HandleAllocated then
    Exit;

  // ApplyBestFit misura tutti i nodi visibili (BestFitMaxRecordCount -1,
  // il predefinito), rientro compreso. Sotto la larghezza dell'albero la
  // colonna si allarga fino al bordo, perché la selezione prenda la riga
  // intera come prima
  FColumn.ApplyBestFit;

  Available := FTree.ClientBounds.Right - FTree.ClientBounds.Left;

  if FColumn.DisplayWidth < Available then
    FColumn.DisplayWidth := Available;
end;

procedure TzFbObjectTree.Resize;
begin
  inherited;

  AdaptColumnWidth;
end;

// ---------------------------------------------------------------------------
// Trascinamento dentro l'albero
// ---------------------------------------------------------------------------

function TzFbObjectTree.IsOwnDrag(Source: TObject): Boolean;
begin
  Result := (Source = FTree) or ((Source is TBaseDragControlObject) and (TBaseDragControlObject(Source).Control = FTree));
end;

function TzFbObjectTree.CanDropOn(Dragged, Target: TcxTreeListNode): Boolean;
var
  Info: TzFbObjectTreeNodeInfo;
  Destination: TzFbDatabaseFolder;
begin
  Result := False;
  Info := NodeInfo(Dragged);

  if not Assigned(FSessionManager) or not Assigned(Info) then
    Exit;

  Destination := FolderOfNode(Target);

  case Info.Kind of
    otnDatabase:
      Result := Destination <> Info.Registration.Folder;
    otnFolder:
      // non dentro se stessa o una sua figlia, e non dove è già
      Result := (Destination <> Info.Folder.Parent) and not (Assigned(Destination) and Destination.IsInside(Info.Folder));
  end;
end;

// Il trascinamento parte da qui, a mano, e non con DragMode = dmAutomatic:
// alla pressione del tasto sulla voce (testo o icona) di una cartella o di un
// database il nodo si sceglie subito e si chiama BeginDrag(False, soglia). La
// VCL fa partire il trascinamento solo quando il mouse esce dalla soglia; un
// clic senza movimento resta un clic, con il nodo già scelto. Il segno
// + / -, le categorie e gli oggetti restano al TcxTreeList; il doppio clic
// (ssDouble) non avvia nulla. Il tasto destro sceglie il nodo sotto il
// mouse, così il menu lavora su quello.
procedure TzFbObjectTree.TreeMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Node: TcxTreeListNode;
  Info: TzFbObjectTreeNodeInfo;
begin
  if Button = mbRight then
  begin
    Node := FTree.GetNodeAt(X, Y);

    if Assigned(Node) then
      Node.Focused := True;

    Exit;
  end;

  if (Button <> mbLeft) or (ssDouble in Shift) then
    Exit;

  // si trascinano solo cartelle e database, e solo con il registro
  if not Assigned(FSessionManager) or FTree.Dragging then
    Exit;

  FTree.HitTest.ReCalculate(Point(X, Y));

  if not FTree.HitTest.HitAtNode or FTree.HitTest.HitAtButton then
    Exit;

  if FTree.HitTest.HitAtIndent and not FTree.HitTest.HitAtImages then
    Exit;

  Node := FTree.HitTest.HitNode;
  Info := NodeInfo(Node);

  if not Assigned(Info) or not (Info.Kind in [otnFolder, otnDatabase]) then
    Exit;

  if FTree.CanFocus and not FTree.Focused then
    FTree.SetFocus;

  Node.Focused := True;

  FDragNode := Node;
  FDragMoved := False;
  FTree.BeginDrag(False, Mouse.DragThreshold);
end;

procedure TzFbObjectTree.TreeMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  // Con il mouse vero il rilascio va alla finestra di cattura della VCL, che
  // chiude da sé il trascinamento; qui arriva solo un rilascio spedito come
  // messaggio (la sonda), e senza questa riga il trascinamento resterebbe
  // aperto in attesa del mouse.
  if (Button = mbLeft) and FTree.Dragging then
    FTree.EndDrag(False);
end;

procedure TzFbObjectTree.TreeDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
begin
  Accept := IsOwnDrag(Source) and CanDropOn(FDragNode, FTree.GetNodeAt(X, Y));
end;

procedure TzFbObjectTree.TreeDragDrop(Sender, Source: TObject; X, Y: Integer);
var
  Info: TzFbObjectTreeNodeInfo;
  Target: TcxTreeListNode;
  Destination: TzFbDatabaseFolder;
begin
  Target := FTree.GetNodeAt(X, Y);

  if not IsOwnDrag(Source) or not CanDropOn(FDragNode, Target) then
    Exit;

  Info := NodeInfo(FDragNode);
  Destination := FolderOfNode(Target);

  case Info.Kind of
    otnDatabase:
      begin
        FSessionManager.Registry.MoveRegistration(Info.Registration, Destination);
        FDragMoved := True;
      end;
    otnFolder:
      FDragMoved := FSessionManager.Registry.MoveFolder(Info.Folder, Destination);
  end;

  // la cartella di arrivo si apre, così si vede dove è finito
  if FDragMoved and Assigned(Destination) then
    Destination.Expanded := True;

  // l'albero si rifà in TreeEndDrag: qui il TcxTreeList usa ancora i nodi
  // del trascinamento
end;

// Il TcxTreeList sposterebbe da sé i nodi trascinati: il registro è la
// sola fonte, e l'albero si rifà da lì.
procedure TzFbObjectTree.TreeMoveTo(Sender: TcxCustomTreeList; AttachNode: TcxTreeListNode; AttachMode: TcxTreeListNodeAttachMode; Nodes: TList;
  var IsCopy, Done: Boolean);
begin
  Done := True;
end;

procedure TzFbObjectTree.TreeEndDrag(Sender, Target: TObject; X, Y: Integer);
var
  Moved: Boolean;
begin
  Moved := FDragMoved;
  FDragNode := nil;
  FDragMoved := False;

  if not Moved then
    Exit;

  Refresh;

  if Assigned(FOnRegistryChanged) then
    FOnRegistryChanged(Self);
end;

// ---------------------------------------------------------------------------
// File da Esplora risorse
// ---------------------------------------------------------------------------

// la finestra accetta i file da quando ha la maniglia: alla prima occasione
// dopo la creazione, e di nuovo se la maniglia cambia
procedure TzFbObjectTree.CheckDropTarget;
begin
  if Assigned(FSessionManager) and FTree.HandleAllocated and (FTree.Handle <> FDropHandle) and not (csDestroying in FTree.ComponentState) then
  begin
    FDropHandle := FTree.Handle;
    DragAcceptFiles(FDropHandle, True);
  end;
end;

procedure TzFbObjectTree.TreeWindowProc(var Message: TMessage);
begin
  case Message.Msg of
    WM_DROPFILES:
      begin
        HandleDropFiles(THandle(Message.WParam));
        Message.Result := 0;
        Exit;
      end;
    WM_DESTROY:
      FDropHandle := 0;
    WM_SETFOCUS, WM_KILLFOCUS:
      UpdateInactiveStyle;
  end;

  FTreeWindowProc(Message);

  case Message.Msg of
    WM_NCCREATE, WM_CREATE, WM_DESTROY, WM_NCDESTROY:
      ;
  else
    CheckDropTarget;
  end;
end;

procedure TzFbObjectTree.HandleDropFiles(Drop: THandle);
var
  Files: TStringList;
  Quanti: Integer;
  Indice: Integer;
  Lunghezza: Integer;
  NomeFile: string;
  Punto: TPoint;
  Folder: TzFbDatabaseFolder;
begin
  Files := TStringList.Create;
  try
    Folder := nil;

    try
      Quanti := DragQueryFile(HDROP(Drop), $FFFFFFFF, nil, 0);

      for Indice := 0 to Quanti - 1 do
      begin
        Lunghezza := DragQueryFile(HDROP(Drop), Indice, nil, 0);
        SetLength(NomeFile, Lunghezza);

        if Lunghezza > 0 then
          DragQueryFile(HDROP(Drop), Indice, PChar(NomeFile), Lunghezza + 1);

        if NomeFile <> '' then
          Files.Add(NomeFile);
      end;

      // punto di rilascio nella finestra dell'albero: la cartella del nodo lì
      if DragQueryPoint(HDROP(Drop), Punto) then
        Folder := FolderOfNode(FTree.GetNodeAt(Punto.X, Punto.Y));
    finally
      // i dati del trascinamento si liberano prima delle finestre della
      // registrazione: WM_DROPFILES è un messaggio accodato, Esplora risorse
      // non resta in attesa
      DragFinish(HDROP(Drop));
    end;

    if Files.Count > 0 then
      DropFiles(Files, Folder);
  finally
    FreeAndNil(Files);
  end;
end;

procedure TzFbObjectTree.DropFiles(Files: TStrings; Folder: TzFbDatabaseFolder);
begin
  if Assigned(FOnFilesDropped) and Assigned(Files) and (Files.Count > 0) then
    FOnFilesDropped(Self, Files, Folder);
end;

function TzFbObjectTree.OpenSelected: Boolean;
var
  Info: TzFbObjectTreeNodeInfo;
  Host: IzFbHost;
begin
  Result := False;
  Info := SelectedInfo;

  if not Assigned(Info) or (Info.Kind <> otnObject) then
    Exit;

  if not Assigned(Info.Session) or not Info.Session.Connected then
    Exit;

  Host := HostOf(Owner);

  if Assigned(Host) then
    Result := Host.OpenObject(Info.Session, Info.Element, Info.ObjectName);
end;

// ---------------------------------------------------------------------------
// Eventi
// ---------------------------------------------------------------------------

procedure TzFbObjectTree.TreeDblClick(Sender: TObject);
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := SelectedInfo;

  if not Assigned(Info) then
    Exit;

  // sul nodo di un database non ancora collegato il doppio clic vale come
  // comando di collegamento, che fa l'ospite
  if Info.Kind = otnDatabase then
  begin
    if (not Assigned(Info.Session) or not Info.Session.Connected) and Assigned(FOnDatabaseOpen) then
      FOnDatabaseOpen(Self, Info.Registration);

    Exit;
  end;

  OpenSelected;
end;

procedure TzFbObjectTree.TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    TreeDblClick(Sender);
    Key := 0;
  end;
end;

procedure TzFbObjectTree.TreeFocusedNodeChanged(Sender: TcxCustomTreeList; APrevFocusedNode, AFocusedNode: TcxTreeListNode);
begin
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

procedure TzFbObjectTree.MenuPopup(Sender: TObject);
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Info := SelectedInfo;

  FMenuOpen.Enabled := Assigned(Info) and (Info.Kind = otnObject) and Assigned(Info.Session) and Info.Session.Connected;
end;

procedure TzFbObjectTree.MenuOpenClick(Sender: TObject);
begin
  OpenSelected;
end;

procedure TzFbObjectTree.MenuRefreshClick(Sender: TObject);
begin
  Refresh;
end;

initialization

finalization
  FreeAndNil(ImmaginiDaFile);

end.
