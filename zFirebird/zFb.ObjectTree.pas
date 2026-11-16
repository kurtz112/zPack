// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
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
// OnDatabaseOpen, perche' collegarsi (password, package META) e' compito
// dell'ospite. La ricerca filtra i nomi che contengono il testo scritto,
// dopo una breve pausa di digitazione, e apre le categorie che hanno
// risultati.
//
// Eccezioni e ruoli (dal 2026-11-13) compaiono solo quando la sessione li ha
// nel modello, cioe' con il package META 3.0.0
// (TzFbSession.ExceptionsAndRolesAvailable): con la 2.0 le due categorie non
// ci sono, invece di comparire vuote. Gli indici non hanno una categoria: su
// un database grande sarebbero migliaia di nodi, e si aprono dalla scheda
// Indici della tabella.
//
// Set di caratteri, collazioni e utenti (dal 2026-11-13) compaiono anch'essi
// solo con META 3.0.0: i primi due dagli elenchi della sessione
// (TzFbSession.CharacterSets, Collations), gli utenti da SEC$USERS, letti a
// ogni Refresh con zFb.Security perche' non stanno nel modello. Se il
// collegamento non puo' leggere SEC$USERS la categoria Utenti non compare.
//
// L'albero non si aggiorna da solo: l'ospite chiama Refresh quando collega,
// scollega o ricarica i metadati, perche' e' lui a sapere quando succede.
// Refresh rimette la scelta sul nodo che era scelto prima, se c'e' ancora.
//
// Cartelle del registro (dal 2026-11-14, solo con SessionManager): i database
// stanno sotto le loro cartelle (zFb.Registry), ogni cartella con la sua
// icona e il suo colore, che vale anche per i database e le cartelle che
// contiene se non ne hanno uno proprio. Le cartelle vengono prima dei
// database e sono in ordine di nome; i database restano nell'ordine del
// registro. Lo stato aperto o chiuso di una cartella si scrive nel registro.
//
// Trascinamento:
//  - dentro l'albero, una cartella o un database su una cartella (o su un
//    database, che vale come la sua cartella, o sullo spazio vuoto, che vale
//    come radice) li sposta li'; l'albero cambia il registro e chiama
//    OnRegistryChanged, perche' salvarlo e' compito dell'ospite;
//  - da Esplora risorse, uno o piu' file sull'albero chiamano OnFilesDropped
//    con i nomi e la cartella del punto di rilascio: registrare i database
//    (finestra, controlli, salvataggio) e' compito dell'ospite. I file
//    arrivano con WM_DROPFILES alla finestra interna del TcxTreeView, che li
//    accetta da quando ha la sua maniglia.
//
// Il trascinamento interno parte alla pressione del tasto (CheckDragStart,
// rifatto il 2026-11-14: la versione precedente aspettava i movimenti del
// mouse, che il TreeView nativo consuma nel suo ciclo, e non partiva mai).
//
// Icona delle cartelle (dal 2026-11-14): il percorso di un file (.ico, .png,
// .svg, .bmp, .exe, .dll) o, come prima, il nome di un svg di dx.Immagini.
// L'immagine di un file si aggiunge una volta sola alla lista unica
// dx.Immagini (FolderImageIndex), invece di creare una lista nuova.
//
// Nodo scelto (dal 2026-11-14): testo e sfondo presi dallo skin
// (DrawSkinSelection), perche' i colori che il TreeView nativo usa da solo
// davano, con certi skin scuri, testo nero su blu scuro.

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.ComCtrls,
  Vcl.ExtCtrls,
  Vcl.Menus,
  Vcl.Graphics,
  cxButtonEdit,
  cxTreeView,
  zMetadata,
  zFb.Registry,
  zFb.Session;

type
  // otnFolder in fondo: gli altri valori restano quelli di prima
  TzFbObjectTreeNodeKind = (otnDatabase, otnCategory, otnObject, otnFolder);

  // Cosa rappresenta un nodo. Le informazioni stanno in un elenco
  // dell'albero, non nel nodo: il TTreeNode conserva solo il puntatore.
  TzFbObjectTreeNodeInfo = class
  public
    Kind: TzFbObjectTreeNodeKind;
    Registration: TzFbDatabaseRegistration;
    Session: TzFbSession;
    Element: TMetadataElement;
    ObjectName: string;
    // cartella del nodo di cartella; per gli altri nodi nil
    Folder: TzFbDatabaseFolder;
  end;

  TzFbObjectTreeDatabaseEvent = procedure(Sender: TObject; Registration: TzFbDatabaseRegistration) of object;

  // file lasciati sull'albero da Esplora risorse; Folder = cartella del punto
  // di rilascio (nil = radice)
  TzFbObjectTreeFilesEvent = procedure(Sender: TObject; Files: TStrings; Folder: TzFbDatabaseFolder) of object;

  TzFbObjectTree = class(TCustomPanel)
  private
    FSessionManager: TzFbSessionManager;
    FSession: TzFbSession;
    FSearch: TcxButtonEdit;
    FTree: TcxTreeView;
    FSearchTimer: TTimer;
    FMenu: TPopupMenu;
    FMenuOpen: TMenuItem;
    FMenuRefresh: TMenuItem;
    FNodeInfos: TObjectList<TzFbObjectTreeNodeInfo>;
    FOnDatabaseOpen: TzFbObjectTreeDatabaseEvent;
    FOnChange: TNotifyEvent;
    FOnFilesDropped: TzFbObjectTreeFilesEvent;
    FOnRegistryChanged: TNotifyEvent;
    // finestra interna che accetta i file di Esplora risorse: cambia se la
    // maniglia viene ricreata
    FDropHandle: HWND;
    // durante Refresh l'apertura dei nodi non va scritta nel registro
    FFilling: Boolean;
    // nodo trascinato dentro l'albero: quello premuto, non Selected
    FDragNode: TTreeNode;

    procedure SetSessionManager(const Value: TzFbSessionManager);
    procedure SetSession(const Value: TzFbSession);

    function NodeImage(Kind: TzFbObjectTreeNodeKind; Element: TMetadataElement): Integer;
    function AddNode(Parent: TTreeNode; const Text: string; Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration; Session: TzFbSession;
      Element: TMetadataElement; const ObjectName: string): TTreeNode;
    procedure FillObjectNodes(ParentNode: TTreeNode; Session: TzFbSession);
    procedure FillRegistryNodes(ParentNode: TTreeNode; Folder: TzFbDatabaseFolder);
    procedure AddDatabaseNode(ParentNode: TTreeNode; Registration: TzFbDatabaseRegistration);
    function GetFilter: string;
    function GetMenu: TPopupMenu;

    // cartella del nodo: la cartella stessa, quella del database per un nodo
    // di database o dei suoi oggetti, nil per la radice
    function FolderOfNode(Node: TTreeNode): TzFbDatabaseFolder;
    function NodeAt(X, Y: Integer): TTreeNode;
    function NodeColor(Node: TTreeNode): Integer;
    procedure CheckDragStart(ATreeView: TTreeView; var Message: TMessage; var ADone: Boolean);
    procedure SelectMatching(Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration; Folder: TzFbDatabaseFolder; Element: TMetadataElement;
      const ObjectName: string; const CategoryText: string);

    procedure TreeInnerWndProc(ATreeView: TTreeView; var Message: TMessage; var ADone: Boolean);
    procedure HandleDropFiles(Drop: THandle);
    procedure TreeCustomDrawItem(Sender: TCustomTreeView; Node: TTreeNode; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure TreeExpanded(Sender: TObject; Node: TTreeNode);
    procedure TreeCollapsed(Sender: TObject; Node: TTreeNode);
    procedure TreeDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure TreeDragDrop(Sender, Source: TObject; X, Y: Integer);
    procedure TreeEndDrag(Sender, Target: TObject; X, Y: Integer);
    function CanDropOn(Dragged, Target: TTreeNode): Boolean;

    procedure SearchChange(Sender: TObject);
    procedure SearchButtonClick(Sender: TObject; AButtonIndex: Integer);
    procedure SearchTimerTimer(Sender: TObject);
    procedure TreeDblClick(Sender: TObject);
    procedure TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure TreeChange(Sender: TObject; Node: TTreeNode);
    procedure MenuPopup(Sender: TObject);
    procedure MenuOpenClick(Sender: TObject);
    procedure MenuRefreshClick(Sender: TObject);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Ricostruisce l'albero, mantenendo la ricerca scritta
    procedure Refresh; reintroduce;

    // Apre l'oggetto del nodo scelto tramite l'ospite; False se il nodo non e'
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
    // cartella in cui va cio' che si crea dal nodo scelto: la cartella scelta,
    // o quella del database scelto; nil = radice
    function SelectedTargetFolder: TzFbDatabaseFolder;

    // sceglie il nodo di un database o di una cartella, aprendo le cartelle
    // che lo contengono; False se non c'e'
    function SelectRegistration(Registration: TzFbDatabaseRegistration): Boolean;
    function SelectFolder(Folder: TzFbDatabaseFolder): Boolean;

    // Registra i file come se fossero stati lasciati sull'albero: chiama
    // OnFilesDropped. Serve ai comandi che scelgono i file da una finestra
    // e alle prove, che non possono trascinare da Esplora risorse.
    procedure DropFiles(Files: TStrings; Folder: TzFbDatabaseFolder);

    property SessionManager: TzFbSessionManager read FSessionManager write SetSessionManager;
    property Session: TzFbSession read FSession write SetSession;
    property Tree: TcxTreeView read FTree;
    property Search: TcxButtonEdit read FSearch;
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

// Imposta sul Canvas di OnCustomDrawItem i colori dello skin per il nodo
// scelto: selezione con l'albero attivo, selezione inattiva senza fuoco.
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
  cxLookAndFeelPainters,
  dxGDIPlusClasses,
  zdx,
  zFb.Host,
  zFb.Security;

const
  // pausa di digitazione prima di rifare l'albero con la ricerca
  SearchDelay = 300;

// ---------------------------------------------------------------------------
// Icone delle cartelle prese da un file
// ---------------------------------------------------------------------------

// user32: estrae un'icona della misura chiesta da .ico, .exe e .dll (anche le
// icone grandi in PNG); ExtractIconEx da' solo le due misure di sistema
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

    // un'immagine a punti piu' grande della lista verrebbe tagliata in tante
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

  // un file mancante non si ricorda: puo' comparire dopo (disco di rete)
  if not FileExists(FileName) then
    Exit(-1);

  try
    Result := CaricaImmagineFile(FileName);
  except
    // file che non e' un'immagine: icona predefinita, senza errori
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
  // Style e' protetta in TcxCustomTreeView (pubblicata solo in TcxTreeView)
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

  FSearch := TcxButtonEdit.Create(Self);
  FSearch.Parent := Self;
  FSearch.Align := alTop;
  // il pulsante svuota la ricerca
  FSearch.Properties.Buttons[0].Kind := bkEllipsis;
  FSearch.Properties.Buttons[0].Default := True;
  FSearch.Properties.OnButtonClick := SearchButtonClick;
  FSearch.Properties.OnChange := SearchChange;
  FSearch.Hint := 'Cerca: mostra solo gli oggetti il cui nome contiene il testo';
  FSearch.ShowHint := True;

  FTree := TcxTreeView.Create(Self);
  FTree.Parent := Self;
  FTree.Align := alClient;
  FTree.HideSelection := False;
  FTree.ReadOnly := True;
  FTree.Images := dx.Immagini;
  FTree.OnDblClick := TreeDblClick;
  FTree.OnKeyDown := TreeKeyDown;
  FTree.OnChange := TreeChange;
  FTree.OnCustomDrawItem := TreeCustomDrawItem;
  FTree.OnExpanded := TreeExpanded;
  FTree.OnCollapsed := TreeCollapsed;
  // il tasto destro sceglie il nodo: il menu lavora sul nodo sotto il mouse
  FTree.RightClickSelect := True;

  // trascinamento di cartelle e database dentro l'albero: parte da
  // CheckDragStart, non da DragMode (vedi li')
  FTree.OnDragOver := TreeDragOver;
  FTree.OnDragDrop := TreeDragDrop;
  FTree.OnEndDrag := TreeEndDrag;

  // file da Esplora risorse: WM_DROPFILES arriva alla finestra interna
  FTree.OnInnerTreeViewWndProc := TreeInnerWndProc;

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
  FSearchTimer.Interval := SearchDelay;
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
    FTree.OnInnerTreeViewWndProc := nil;
    FTree.OnCustomDrawItem := nil;
    FTree.OnExpanded := nil;
    FTree.OnCollapsed := nil;
    FTree.Items.Clear;
  end;

  FreeAndNil(FNodeInfos);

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
    Refresh;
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

function TzFbObjectTree.AddNode(Parent: TTreeNode; const Text: string; Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration;
  Session: TzFbSession; Element: TMetadataElement; const ObjectName: string): TTreeNode;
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

  Result := FTree.Items.AddChild(Parent, Text);
  Result.Data := Info;

  Result.ImageIndex := NodeImage(Kind, Element);
  Result.SelectedIndex := Result.ImageIndex;
end;

function TzFbObjectTree.GetFilter: string;
begin
  Result := Trim(FSearch.Text);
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

    // il conteggio fra parentesi cambia con la ricerca: conta solo il nome
    if Kind = otnCategory then
      CategoryText := Trim(Copy(FTree.Selected.Text, 1, Pos(' (', FTree.Selected.Text + ' (') - 1));
  end;

  // i nodi stanno per essere rifatti: nessun riferimento a quelli vecchi
  if Assigned(FDragNode) then
  begin
    FDragNode := nil;
    FTree.EndDrag(False);
  end;

  FFilling := True;
  FTree.Items.BeginUpdate;
  try
    FTree.Items.Clear;
    FNodeInfos.Clear;

    if Assigned(FSessionManager) then
      FillRegistryNodes(nil, nil)
    else if Assigned(FSession) and FSession.Connected and FSession.Metadata.Loaded then
      FillObjectNodes(nil, FSession);
  finally
    FTree.Items.EndUpdate;
    FFilling := False;
  end;

  if HadSelection then
    SelectMatching(Kind, Registration, Folder, Element, ObjectName, CategoryText);
end;

procedure TzFbObjectTree.FillRegistryNodes(ParentNode: TTreeNode; Folder: TzFbDatabaseFolder);
var
  Registry: TzFbDatabaseRegistry;
  Folders: TList<TzFbDatabaseFolder>;
  Child: TzFbDatabaseFolder;
  FolderNode: TTreeNode;
  Index: Integer;
  Info: TzFbObjectTreeNodeInfo;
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
      Info := TzFbObjectTreeNodeInfo(FolderNode.Data);
      Info.Folder := Child;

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

procedure TzFbObjectTree.AddDatabaseNode(ParentNode: TTreeNode; Registration: TzFbDatabaseRegistration);
var
  NodeSession: TzFbSession;
  DatabaseNode: TTreeNode;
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

procedure TzFbObjectTree.SelectMatching(Kind: TzFbObjectTreeNodeKind; Registration: TzFbDatabaseRegistration; Folder: TzFbDatabaseFolder;
  Element: TMetadataElement; const ObjectName: string; const CategoryText: string);
var
  Node: TTreeNode;
  Info: TzFbObjectTreeNodeInfo;
  Found: Boolean;
begin
  Node := FTree.Items.GetFirstNode;

  while Assigned(Node) do
  begin
    Info := TzFbObjectTreeNodeInfo(Node.Data);
    Found := False;

    if Assigned(Info) and (Info.Kind = Kind) then
      case Kind of
        otnFolder:
          Found := Info.Folder = Folder;
        otnDatabase:
          Found := Info.Registration = Registration;
        otnCategory:
          Found := (Info.Registration = Registration) and (Info.Element = Element) and StartsText(CategoryText + ' (', Node.Text);
        otnObject:
          Found := (Info.Registration = Registration) and (Info.Element = Element) and SameText(Info.ObjectName, ObjectName);
      end;

    if Found then
    begin
      FTree.Selected := Node;
      Node.MakeVisible;
      Exit;
    end;

    Node := Node.GetNext;
  end;
end;

procedure TzFbObjectTree.FillObjectNodes(ParentNode: TTreeNode; Session: TzFbSession);
var
  Filter: string;

  function Matches(const Name: string): Boolean;
  begin
    Result := (Filter = '') or ContainsText(Name, Filter);
  end;

  function Category(Element: TMetadataElement; const Caption: string): TTreeNode;
  begin
    Result := AddNode(ParentNode, Caption, otnCategory, Session.Registration, Session, Element, '');
  end;

  procedure Conclude(Node: TTreeNode; const Caption: string);
  begin
    Node.Text := Format('%s (%d)', [Caption, Node.Count]);
    // con la ricerca si aprono le categorie che hanno risultati
    Node.Expanded := (Filter <> '') and (Node.Count > 0);
  end;

var
  DomainsNode, TablesNode, ViewsNode, ProceduresNode: TTreeNode;
  FunctionsNode, PackagesNode, TriggersNode, GeneratorsNode: TTreeNode;
  ExceptionsNode, RolesNode: TTreeNode;
  CharacterSetsNode, CollationsNode, UsersNode: TTreeNode;
  Index: Integer;
  Metadata: TzMetadata;
  Users: TzFbUserList;
  UsersRead: Boolean;
begin
  Filter := GetFilter;
  Metadata := Session.Metadata;

  DomainsNode := Category(meDomain, 'Domini');
  TablesNode := Category(meTable, 'Tabelle');
  ViewsNode := Category(meView, 'Viste');
  ProceduresNode := Category(meStoredProc, 'Procedure');
  FunctionsNode := Category(meFunc, 'Funzioni');
  PackagesNode := Category(mePackage, 'Package');
  TriggersNode := Category(meTrigger, 'Trigger');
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
    CollationsNode := Category(meCollation, 'Collazioni');
  end;

  for Index := 0 to Metadata.Domains.Count - 1 do
    if Matches(Metadata.Domains[Index].Name) then
      AddNode(DomainsNode, Metadata.Domains[Index].Name, otnObject, Session.Registration, Session, meDomain, Metadata.Domains[Index].Name);

  for Index := 0 to Metadata.Tables.Count - 1 do
    if Matches(Metadata.Tables[Index].Name) then
      AddNode(TablesNode, Metadata.Tables[Index].Name, otnObject, Session.Registration, Session, meTable, Metadata.Tables[Index].Name);

  for Index := 0 to Metadata.Views.Count - 1 do
    if Matches(Metadata.Views[Index].Name) then
      AddNode(ViewsNode, Metadata.Views[Index].Name, otnObject, Session.Registration, Session, meView, Metadata.Views[Index].Name);

  for Index := 0 to Metadata.Procedures.Count - 1 do
    if Matches(Metadata.Procedures[Index].Name) then
      AddNode(ProceduresNode, Metadata.Procedures[Index].Name, otnObject, Session.Registration, Session, meStoredProc, Metadata.Procedures[Index].Name);

  for Index := 0 to Metadata.Functions.Count - 1 do
    if Matches(Metadata.Functions[Index].Name) then
      AddNode(FunctionsNode, Metadata.Functions[Index].Name, otnObject, Session.Registration, Session, meFunc, Metadata.Functions[Index].Name);

  for Index := 0 to Metadata.Packages.Count - 1 do
    if Matches(Metadata.Packages[Index].Name) then
      AddNode(PackagesNode, Metadata.Packages[Index].Name, otnObject, Session.Registration, Session, mePackage, Metadata.Packages[Index].Name);

  for Index := 0 to Metadata.Triggers.Count - 1 do
    if Matches(Metadata.Triggers[Index].Name) then
      AddNode(TriggersNode, Metadata.Triggers[Index].Name, otnObject, Session.Registration, Session, meTrigger, Metadata.Triggers[Index].Name);

  for Index := 0 to Metadata.Generators.Count - 1 do
    if Matches(Metadata.Generators[Index].Name) then
      AddNode(GeneratorsNode, Metadata.Generators[Index].Name, otnObject, Session.Registration, Session, meSequence, Metadata.Generators[Index].Name);

  if Assigned(ExceptionsNode) then
    for Index := 0 to Metadata.Exceptions.Count - 1 do
      if Matches(Metadata.Exceptions[Index].Name) then
        AddNode(ExceptionsNode, Metadata.Exceptions[Index].Name, otnObject, Session.Registration, Session, meException, Metadata.Exceptions[Index].Name);

  if Assigned(RolesNode) then
    for Index := 0 to Metadata.Roles.Count - 1 do
      if Matches(Metadata.Roles[Index].Name) then
        AddNode(RolesNode, Metadata.Roles[Index].Name, otnObject, Session.Registration, Session, meRole, Metadata.Roles[Index].Name);

  Conclude(DomainsNode, 'Domini');
  Conclude(TablesNode, 'Tabelle');
  Conclude(ViewsNode, 'Viste');
  Conclude(ProceduresNode, 'Procedure');
  Conclude(FunctionsNode, 'Funzioni');
  Conclude(PackagesNode, 'Package');
  Conclude(TriggersNode, 'Trigger');
  Conclude(GeneratorsNode, 'Generatori');

  if Assigned(ExceptionsNode) then
    Conclude(ExceptionsNode, 'Eccezioni');

  if Assigned(RolesNode) then
    Conclude(RolesNode, 'Ruoli');

  if Assigned(CharacterSetsNode) then
  begin
    for Index := 0 to Session.CharacterSets.Count - 1 do
      if Matches(Session.CharacterSets[Index].Name) then
        AddNode(CharacterSetsNode, Session.CharacterSets[Index].Name, otnObject, Session.Registration, Session, meCharacterSet, Session.CharacterSets[Index].Name);

    Conclude(CharacterSetsNode, 'Set di caratteri');
  end;

  if Assigned(CollationsNode) then
  begin
    for Index := 0 to Session.Collations.Count - 1 do
      if Matches(Session.Collations[Index].Name) then
        AddNode(CollationsNode, Session.Collations[Index].Name, otnObject, Session.Registration, Session, meCollation, Session.Collations[Index].Name);

    Conclude(CollationsNode, 'Collazioni');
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
          if Matches(Users[Index].Name) then
            AddNode(UsersNode, Users[Index].Name, otnObject, Session.Registration, Session, meUser, Users[Index].Name);

        Conclude(UsersNode, 'Utenti');
      end;
    finally
      FreeAndNil(Users);
    end;
  end;
end;

// ---------------------------------------------------------------------------
// Nodo scelto
// ---------------------------------------------------------------------------

function TzFbObjectTree.SelectedInfo: TzFbObjectTreeNodeInfo;
begin
  Result := nil;

  if Assigned(FTree.Selected) and Assigned(FTree.Selected.Data) then
    Result := TzFbObjectTreeNodeInfo(FTree.Selected.Data);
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
  Result := FolderOfNode(FTree.Selected);
end;

function TzFbObjectTree.FolderOfNode(Node: TTreeNode): TzFbDatabaseFolder;
var
  Info: TzFbObjectTreeNodeInfo;
begin
  Result := nil;

  if not Assigned(Node) or not Assigned(Node.Data) then
    Exit;

  Info := TzFbObjectTreeNodeInfo(Node.Data);

  if Info.Kind = otnFolder then
    Result := Info.Folder
  else if Assigned(Info.Registration) then
    Result := Info.Registration.Folder;
end;

function TzFbObjectTree.SelectRegistration(Registration: TzFbDatabaseRegistration): Boolean;
var
  Node: TTreeNode;
  Info: TzFbObjectTreeNodeInfo;
begin
  Node := FTree.Items.GetFirstNode;

  while Assigned(Node) do
  begin
    Info := TzFbObjectTreeNodeInfo(Node.Data);

    if Assigned(Info) and (Info.Kind = otnDatabase) and (Info.Registration = Registration) then
    begin
      FTree.Selected := Node;
      Node.MakeVisible;
      Exit(True);
    end;

    Node := Node.GetNext;
  end;

  Result := False;
end;

function TzFbObjectTree.SelectFolder(Folder: TzFbDatabaseFolder): Boolean;
var
  Node: TTreeNode;
  Info: TzFbObjectTreeNodeInfo;
begin
  Node := FTree.Items.GetFirstNode;

  while Assigned(Node) do
  begin
    Info := TzFbObjectTreeNodeInfo(Node.Data);

    if Assigned(Info) and (Info.Kind = otnFolder) and (Info.Folder = Folder) then
    begin
      FTree.Selected := Node;
      Node.MakeVisible;
      Exit(True);
    end;

    Node := Node.GetNext;
  end;

  Result := False;
end;

function TzFbObjectTree.GetMenu: TPopupMenu;
begin
  Result := FMenu;
end;

// colore di cartella valido per il nodo: della cartella stessa o, per un
// database e i suoi nodi, della sua cartella; -1 = nessuno
function TzFbObjectTree.NodeColor(Node: TTreeNode): Integer;
var
  Info: TzFbObjectTreeNodeInfo;
  Folder: TzFbDatabaseFolder;
begin
  Result := -1;

  if not Assigned(Node) or not Assigned(Node.Data) then
    Exit;

  Info := TzFbObjectTreeNodeInfo(Node.Data);

  // solo cartelle e database: le categorie e gli oggetti restano col colore
  // dello skin, se no un database colorato diventerebbe tutto di quel colore
  if not (Info.Kind in [otnFolder, otnDatabase]) then
    Exit;

  Folder := FolderOfNode(Node);

  if Assigned(Folder) and (Folder.EffectiveColor <> TColors.SysNone) then
    Result := Folder.EffectiveColor;
end;

// ---------------------------------------------------------------------------
// Disegno, apertura delle cartelle
// ---------------------------------------------------------------------------

procedure TzFbObjectTree.TreeCustomDrawItem(Sender: TCustomTreeView; Node: TTreeNode; State: TCustomDrawState; var DefaultDraw: Boolean);
var
  Colore: Integer;
begin
  DefaultDraw := True;

  // nodo scelto: colori dello skin, anche senza fuoco. Prima restavano quelli
  // del TreeView nativo, che con gli skin scuri davano testo nero su blu
  // scuro. Il colore della cartella qui non vale: sulla selezione potrebbe
  // non leggersi.
  if Node.Selected or (cdsSelected in State) then
  begin
    DrawSkinSelection(FTree, Sender.Canvas);
    Exit;
  end;

  Colore := NodeColor(Node);

  if Colore >= 0 then
    Sender.Canvas.Font.Color := TColor(Colore);
end;

procedure TzFbObjectTree.TreeExpanded(Sender: TObject; Node: TTreeNode);
begin
  if not FFilling and Assigned(Node.Data) and (TzFbObjectTreeNodeInfo(Node.Data).Kind = otnFolder) then
    TzFbObjectTreeNodeInfo(Node.Data).Folder.Expanded := True;
end;

procedure TzFbObjectTree.TreeCollapsed(Sender: TObject; Node: TTreeNode);
begin
  if not FFilling and Assigned(Node.Data) and (TzFbObjectTreeNodeInfo(Node.Data).Kind = otnFolder) then
    TzFbObjectTreeNodeInfo(Node.Data).Folder.Expanded := False;
end;

// ---------------------------------------------------------------------------
// Trascinamento dentro l'albero
// ---------------------------------------------------------------------------

function TzFbObjectTree.CanDropOn(Dragged, Target: TTreeNode): Boolean;
var
  Info: TzFbObjectTreeNodeInfo;
  Destination: TzFbDatabaseFolder;
begin
  Result := False;

  if not Assigned(FSessionManager) or not Assigned(Dragged) or not Assigned(Dragged.Data) then
    Exit;

  Info := TzFbObjectTreeNodeInfo(Dragged.Data);
  Destination := FolderOfNode(Target);

  case Info.Kind of
    otnDatabase:
      Result := Destination <> Info.Registration.Folder;
    otnFolder:
      // non dentro se stessa o una sua figlia, e non dove e' gia'
      Result := (Destination <> Info.Folder.Parent) and not (Assigned(Destination) and Destination.IsInside(Info.Folder));
  end;
end;

// Il trascinamento parte da qui, a mano, e non con DragMode = dmAutomatic:
// con dmAutomatic la VCL toglie TVS_DISABLEDRAGDROP, e i clic spediti come
// messaggi (la sonda di collaudo) restano fermi nel ciclo del TreeView nativo.
//
// Perche' non si aspetta piu' il movimento del mouse (com'era fino al
// 2026-11-14): alla pressione del tasto il TreeView nativo cattura il mouse e,
// in un ciclo suo, toglie dalla coda i movimenti finche' il tasto non si
// rilascia o il mouse non esce dalla soglia; poi rilascia la cattura
// (WM_CAPTURECHANGED). I movimenti non arrivavano qui, la fine della cattura
// cancellava il nodo premuto, e il nodo premuto non era ancora quello scelto
// (il nativo sceglie al rilascio): il trascinamento non partiva mai.
//
// Ora, come fa la VCL con dmAutomatic dopo il ciclo nativo: alla pressione
// del tasto sulla voce (testo o icona) di una cartella o di un database il
// nodo si sceglie subito e si chiama BeginDrag(False, soglia). La VCL fa
// partire il trascinamento solo quando il mouse esce dalla soglia; un clic
// senza movimento resta un clic, con il nodo gia' scelto. Il segno + / -, le
// categorie e gli oggetti restano al TreeView nativo come prima; il doppio
// clic arriva come WM_LBUTTONDBLCLK, che qui non si tocca.
procedure TzFbObjectTree.CheckDragStart(ATreeView: TTreeView; var Message: TMessage; var ADone: Boolean);
var
  Punto: TPoint;
  Nodo: TTreeNode;
  Info: TzFbObjectTreeNodeInfo;
begin
  case Message.Msg of
    WM_LBUTTONDOWN:
      begin
        // si trascinano solo cartelle e database, e solo con il registro
        if not Assigned(FSessionManager) or FTree.Dragging then
          Exit;

        Punto := SmallPointToPoint(TWMMouse(Message).Pos);

        if [htOnIcon, htOnLabel] * ATreeView.GetHitTestInfoAt(Punto.X, Punto.Y) = [] then
          Exit;

        Nodo := ATreeView.GetNodeAt(Punto.X, Punto.Y);

        if not Assigned(Nodo) or not Assigned(Nodo.Data) then
          Exit;

        Info := TzFbObjectTreeNodeInfo(Nodo.Data);

        if not (Info.Kind in [otnFolder, otnDatabase]) then
          Exit;

        // quello che il TreeView nativo farebbe al clic: fuoco e scelta
        if ATreeView.CanFocus and not ATreeView.Focused then
          ATreeView.SetFocus;

        Nodo.Selected := True;
        Nodo.Focused := True;

        FDragNode := Nodo;
        FTree.BeginDrag(False, Mouse.DragThreshold);

        // il TreeView nativo non riceve la pressione: non parte il suo ciclo
        Message.Result := 0;
        ADone := True;
      end;
    WM_LBUTTONUP:
      // Con il mouse vero il rilascio va alla finestra di cattura della VCL,
      // che chiude da se' il trascinamento; qui arriva solo un rilascio
      // spedito come messaggio (la sonda), e senza questa riga il
      // trascinamento resterebbe aperto in attesa del mouse.
      if FTree.Dragging then
        FTree.EndDrag(False);
  end;
end;

// punto degli eventi del contenitore (TcxTreeView), riportato alla finestra
// interna, che sta dentro il bordo del contenitore
function TzFbObjectTree.NodeAt(X, Y: Integer): TTreeNode;
begin
  Result := FTree.InnerTreeView.GetNodeAt(X - FTree.InnerTreeView.Left, Y - FTree.InnerTreeView.Top);
end;

procedure TzFbObjectTree.TreeDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
begin
  Accept := (Source = FTree) and CanDropOn(FDragNode, NodeAt(X, Y));
end;

procedure TzFbObjectTree.TreeDragDrop(Sender, Source: TObject; X, Y: Integer);
var
  Info: TzFbObjectTreeNodeInfo;
  Destination: TzFbDatabaseFolder;
  Moved: Boolean;
begin
  if (Source <> FTree) or not CanDropOn(FDragNode, NodeAt(X, Y)) then
    Exit;

  Info := TzFbObjectTreeNodeInfo(FDragNode.Data);
  Destination := FolderOfNode(NodeAt(X, Y));
  Moved := False;

  case Info.Kind of
    otnDatabase:
      begin
        FSessionManager.Registry.MoveRegistration(Info.Registration, Destination);
        Moved := True;
      end;
    otnFolder:
      Moved := FSessionManager.Registry.MoveFolder(Info.Folder, Destination);
  end;

  FDragNode := nil;

  if not Moved then
    Exit;

  // la cartella di arrivo si apre, cosi' si vede dove e' finito
  if Assigned(Destination) then
    Destination.Expanded := True;

  Refresh;

  if Assigned(FOnRegistryChanged) then
    FOnRegistryChanged(Self);
end;

procedure TzFbObjectTree.TreeEndDrag(Sender, Target: TObject; X, Y: Integer);
begin
  FDragNode := nil;
end;

// ---------------------------------------------------------------------------
// File da Esplora risorse
// ---------------------------------------------------------------------------

procedure TzFbObjectTree.TreeInnerWndProc(ATreeView: TTreeView; var Message: TMessage; var ADone: Boolean);
begin
  case Message.Msg of
    WM_NCCREATE, WM_CREATE, WM_NCDESTROY:
      Exit;
    WM_DESTROY:
      begin
        FDropHandle := 0;
        Exit;
      end;
    WM_DROPFILES:
      begin
        HandleDropFiles(THandle(Message.WParam));
        Message.Result := 0;
        ADone := True;
        Exit;
      end;
    WM_LBUTTONDOWN, WM_LBUTTONUP:
      CheckDragStart(ATreeView, Message, ADone);
  end;

  // la finestra accetta i file da quando ha la maniglia: alla prima
  // occasione dopo la creazione, e di nuovo se la maniglia cambia
  if Assigned(FSessionManager) and ATreeView.HandleAllocated and (ATreeView.Handle <> FDropHandle) then
  begin
    FDropHandle := ATreeView.Handle;
    DragAcceptFiles(FDropHandle, True);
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

      // punto di rilascio nella finestra interna: la cartella del nodo li'
      if DragQueryPoint(HDROP(Drop), Punto) then
        Folder := FolderOfNode(FTree.InnerTreeView.GetNodeAt(Punto.X, Punto.Y));
    finally
      // i dati del trascinamento si liberano prima delle finestre della
      // registrazione: WM_DROPFILES e' un messaggio accodato, Esplora risorse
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

procedure TzFbObjectTree.SearchChange(Sender: TObject);
begin
  // il riempimento non parte a ogni tasto: si aspetta la pausa di digitazione
  FSearchTimer.Enabled := False;
  FSearchTimer.Enabled := True;
end;

procedure TzFbObjectTree.SearchButtonClick(Sender: TObject; AButtonIndex: Integer);
begin
  FSearch.Text := '';
end;

procedure TzFbObjectTree.SearchTimerTimer(Sender: TObject);
begin
  FSearchTimer.Enabled := False;

  Refresh;
end;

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

procedure TzFbObjectTree.TreeChange(Sender: TObject; Node: TTreeNode);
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
