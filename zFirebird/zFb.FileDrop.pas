// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-16
// ---------------------------------------------------------------------------
unit zFb.FileDrop;

// File trascinati da Esplora risorse sopra gli editor SynEdit di una finestra.
//
// Nasce il 2026-11-16 (rilascio 034 di zFbExpert, richiesta dell'utente: un
// .sql lasciato su un editor SQL deve aprire un editor nuovo, non incollare).
//
// Perché serve: ogni TCustomSynEdit registra nella CreateWnd un proprio
// IDropTarget OLE (SynEditDragDrop.TSynDropTarget), che accetta solo testo
// (OleDragEnter: senza CF_UNICODETEXT l'effetto è DROPEFFECT_NONE). Un
// trascinamento di file da Esplora risorse sopra l'editor si ferma lì: il
// sistema non risale alle finestre madri, quindi il WM_DROPFILES della
// finestra principale non arriva. eoDropFiles non aiuta, perché con un
// IDropTarget registrato vince sempre quello.
//
// Cosa fa: TzFbFileDropHooks, agganciato a una finestra (di solito la
// principale), passa a intervalli brevi le finestre figlie e, per ogni
// TCustomSynEdit non ancora agganciato, sostituisce l'IDropTarget con
// TzFbSynEditDropTarget: i file vanno a OnFilesDropped, il testo trascinato
// continua a passare dai gestori dell'editor (lo stesso TSynDropTarget di
// SynEdit, con OleDragEnter, OleDragOver, OleDragLeave e OleDrop), quindi il
// trascinamento di testo dentro e fra gli editor resta com'era. Il passaggio
// periodico copre gli editor creati dopo (schede, finestre nuove) e quelli
// che rifanno la finestra (RecreateWnd rimette il TSynDropTarget di SynEdit).
//
// I file arrivano a OnFilesDropped dopo, con un messaggio in coda: dentro
// IDropTarget.Drop Esplora risorse resta fermo finché non si torna, e aprire
// finestre o domande lì lo bloccherebbe.
//
// Contiene anche le letture comuni a chi riceve file trascinati:
// ReadDroppedFiles per il WM_DROPFILES classico e LoadTextFile per il
// contenuto (BOM UTF-8 o UTF-16, altrimenti ANSI; a capo conservati).
//
// Non dipende da zFbExpert né da Firebird.

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  Winapi.ShellAPI,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.ExtCtrls,
  SynEdit,
  SynEditDragDrop;

const
  // messaggio con cui i file lasciati su un editor arrivano dopo il Drop
  WM_ZFB_FILE_LASCIATI = WM_USER + 7311;

type
  // Target: il controllo su cui sono stati lasciati i file (nil se non si
  // ritrova più)
  TzFbFilesDroppedEvent = procedure(Sender: TObject; Target: TWinControl; Files: TStrings) of object;

  TzFbFileDropHooks = class;

  // IDropTarget messo al posto di quello di SynEdit: i file a
  // TzFbFileDropHooks, tutto il resto al TSynDropTarget dell'editor
  TzFbSynEditDropTarget = class(TInterfacedObject, IDropTarget)
  private
    FHooks: TzFbFileDropHooks;
    FWindow: HWND;
    FInner: IDropTarget;
    // il trascinamento in corso porta file (CF_HDROP)
    FFiles: Boolean;
  public
    constructor Create(Hooks: TzFbFileDropHooks; Editor: TCustomSynEdit);
    // OLE lo libera quando l'editor revoca la registrazione (WMDestroy di
    // SynEdit): si toglie dall'elenco dei ganci
    destructor Destroy; override;

    function DragEnter(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
    function DragOver(grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
    function DragLeave: HResult; stdcall;
    function Drop(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;

    // il distruttore dei ganci lo stacca: un IDropTarget rimasto registrato
    // su un editor che sopravvive non deve chiamare un oggetto liberato
    procedure Detach;
  end;

  TzFbFileDropHooks = class(TComponent)
  private
    FRoot: TWinControl;
    FTimer: TTimer;
    FWindow: HWND;
    FTargets: TList<TzFbSynEditDropTarget>;
    // file lasciati in attesa del messaggio, con la finestra dell'editor
    FPending: TObjectList<TStringList>;
    FPendingWindows: TList<HWND>;
    FOnFilesDropped: TzFbFilesDroppedEvent;

    procedure TimerTick(Sender: TObject);
    procedure HandleMessage(var Message: TMessage);
    procedure HookEditor(Editor: TCustomSynEdit);
  protected
    // chiamata da TzFbSynEditDropTarget.Drop: accoda e rimanda
    procedure QueueFiles(Window: HWND; Files: TStrings);
    procedure TargetDetached(Target: TzFbSynEditDropTarget);
  public
    // Root: la finestra di cui agganciare gli editor (per una finestra MDI
    // la principale: le figlie stanno dentro la sua area client)
    constructor Create(aOwner: TComponent; aRoot: TWinControl); reintroduce;
    destructor Destroy; override;

    // aggancia subito gli editor presenti, senza aspettare il passaggio
    // periodico
    procedure HookAll;

    property OnFilesDropped: TzFbFilesDroppedEvent read FOnFilesDropped write FOnFilesDropped;
  end;

// Nomi dei file di un WM_DROPFILES; non chiama DragFinish.
procedure ReadDroppedFiles(Drop: HDROP; Files: TStrings);

// Contenuto di un file di testo: con BOM (UTF-8, UTF-16) la codifica del BOM,
// senza BOM ANSI, come zFbScript e gli editor di Windows prima di UTF-8. Gli
// a capo restano quelli del file. False, con il motivo in Error, se il file
// non si legge o sembra binario (un carattere nullo senza BOM UTF-16).
function LoadTextFile(const FileName: string; out Text, Error: string): Boolean;

implementation

uses
  System.IOUtils;

type
  // accesso ai gestori OLE protetti dell'editor
  TSynEditAccess = class(TCustomSynEdit);

var
  // proprieta' di finestra che segna un editor agganciato: una finestra
  // rifatta non l'ha più e si riaggancia
  ProprietaAgganciato: ATOM = 0;

function HasFormat(const DataObject: IDataObject; Format: TClipFormat): Boolean;
var
  Formato: TFormatEtc;
begin
  Formato.cfFormat := Format;
  Formato.ptd := nil;
  Formato.dwAspect := DVASPECT_CONTENT;
  Formato.lindex := -1;
  Formato.tymed := TYMED_HGLOBAL;

  Result := Assigned(DataObject) and (DataObject.QueryGetData(Formato) = S_OK);
end;

procedure ReadDroppedFiles(Drop: HDROP; Files: TStrings);
var
  Quanti: Integer;
  Indice: Integer;
  Lunghezza: Integer;
  NomeFile: string;
begin
  Quanti := DragQueryFile(Drop, $FFFFFFFF, nil, 0);

  for Indice := 0 to Quanti - 1 do
  begin
    Lunghezza := DragQueryFile(Drop, Indice, nil, 0);

    if Lunghezza <= 0 then
      Continue;

    SetLength(NomeFile, Lunghezza);
    DragQueryFile(Drop, Indice, PChar(NomeFile), Lunghezza + 1);

    Files.Add(NomeFile);
  end;
end;

function LoadTextFile(const FileName: string; out Text, Error: string): Boolean;
var
  Byte_: TBytes;
  Codifica: TEncoding;
  Inizio: Integer;
  Indice: Integer;
begin
  Result := False;
  Text := '';
  Error := '';

  try
    Byte_ := TFile.ReadAllBytes(FileName);
  except
    on E: Exception do
    begin
      Error := E.Message;
      Exit;
    end;
  end;

  // GetBufferEncoding riconosce il BOM e restituisce la sua lunghezza; senza
  // BOM tiene la codifica proposta, qui ANSI
  Codifica := nil;
  Inizio := TEncoding.GetBufferEncoding(Byte_, Codifica, TEncoding.ANSI);

  if (Codifica <> TEncoding.Unicode) and (Codifica <> TEncoding.BigEndianUnicode) then
    for Indice := Inizio to High(Byte_) do
      if Byte_[Indice] = 0 then
      begin
        Error := 'non è un file di testo';
        Exit;
      end;

  try
    Text := Codifica.GetString(Byte_, Inizio, Length(Byte_) - Inizio);
  except
    on E: Exception do
    begin
      Error := E.Message;
      Exit;
    end;
  end;

  Result := True;
end;

// ---------------------------------------------------------------------------
// TzFbSynEditDropTarget
// ---------------------------------------------------------------------------

constructor TzFbSynEditDropTarget.Create(Hooks: TzFbFileDropHooks; Editor: TCustomSynEdit);
var
  Interno: TSynDropTarget;
begin
  inherited Create;

  FHooks := Hooks;
  FWindow := Editor.Handle;

  // lo stesso oggetto che SynEdit registra nella CreateWnd, con gli stessi
  // gestori: il testo trascinato si comporta come prima
  Interno := TSynDropTarget.Create;
  Interno.OnDragEnter := TSynEditAccess(Editor).OleDragEnter;
  Interno.OnDragOver := TSynEditAccess(Editor).OleDragOver;
  Interno.OnDragLeave := TSynEditAccess(Editor).OleDragLeave;
  Interno.OnDrop := TSynEditAccess(Editor).OleDrop;
  FInner := Interno;
end;

destructor TzFbSynEditDropTarget.Destroy;
begin
  if Assigned(FHooks) then
    FHooks.TargetDetached(Self);

  inherited;
end;

procedure TzFbSynEditDropTarget.Detach;
begin
  FHooks := nil;
end;

function TzFbSynEditDropTarget.DragEnter(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult;
begin
  FFiles := Assigned(FHooks) and HasFormat(dataObj, CF_HDROP);

  if not FFiles then
    Exit(FInner.DragEnter(dataObj, grfKeyState, pt, dwEffect));

  dwEffect := DROPEFFECT_COPY;
  Result := S_OK;
end;

function TzFbSynEditDropTarget.DragOver(grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult;
begin
  if not FFiles then
    Exit(FInner.DragOver(grfKeyState, pt, dwEffect));

  dwEffect := DROPEFFECT_COPY;
  Result := S_OK;
end;

function TzFbSynEditDropTarget.DragLeave: HResult;
begin
  if FFiles then
  begin
    FFiles := False;
    Exit(S_OK);
  end;

  Result := FInner.DragLeave;
end;

function TzFbSynEditDropTarget.Drop(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult;
var
  Formato: TFormatEtc;
  Supporto: TStgMedium;
  Files: TStringList;
begin
  if not FFiles then
    Exit(FInner.Drop(dataObj, grfKeyState, pt, dwEffect));

  FFiles := False;
  dwEffect := DROPEFFECT_NONE;
  Result := S_OK;

  if not Assigned(FHooks) then
    Exit;

  Formato.cfFormat := CF_HDROP;
  Formato.ptd := nil;
  Formato.dwAspect := DVASPECT_CONTENT;
  Formato.lindex := -1;
  Formato.tymed := TYMED_HGLOBAL;

  if dataObj.GetData(Formato, Supporto) <> S_OK then
    Exit;

  Files := TStringList.Create;
  try
    // i dati restano di chi trascina: si liberano con ReleaseStgMedium, non
    // con DragFinish
    ReadDroppedFiles(HDROP(Supporto.hGlobal), Files);
    ReleaseStgMedium(Supporto);

    if Files.Count > 0 then
    begin
      dwEffect := DROPEFFECT_COPY;
      FHooks.QueueFiles(FWindow, Files);
    end;
  finally
    FreeAndNil(Files);
  end;
end;

// ---------------------------------------------------------------------------
// TzFbFileDropHooks
// ---------------------------------------------------------------------------

constructor TzFbFileDropHooks.Create(aOwner: TComponent; aRoot: TWinControl);
begin
  inherited Create(aOwner);

  Assert(Assigned(aRoot));

  FRoot := aRoot;
  FTargets := TList<TzFbSynEditDropTarget>.Create;
  FPending := TObjectList<TStringList>.Create(True);
  FPendingWindows := TList<HWND>.Create;
  FWindow := System.Classes.AllocateHWnd(HandleMessage);

  if ProprietaAgganciato = 0 then
    ProprietaAgganciato := GlobalAddAtom('zFb.FileDrop.Agganciato');

  // abbastanza spesso da trovare agganciato un editor appena aperto prima
  // che l'utente ci trascini sopra qualcosa
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 500;
  FTimer.OnTimer := TimerTick;
  FTimer.Enabled := True;
end;

destructor TzFbFileDropHooks.Destroy;
var
  Target: TzFbSynEditDropTarget;
begin
  if Assigned(FTimer) then
    FTimer.Enabled := False;

  // gli editor ancora vivi tengono il loro IDropTarget, che da qui in poi
  // passa tutto all'editor
  if Assigned(FTargets) then
    for Target in FTargets do
      Target.Detach;

  FreeAndNil(FTargets);
  FreeAndNil(FPending);
  FreeAndNil(FPendingWindows);

  if FWindow <> 0 then
    System.Classes.DeallocateHWnd(FWindow);

  inherited;
end;

procedure TzFbFileDropHooks.TargetDetached(Target: TzFbSynEditDropTarget);
begin
  if Assigned(FTargets) then
    FTargets.Remove(Target);
end;

function EnumEditors(Window: HWND; Data: LPARAM): BOOL; stdcall;
var
  Controllo: TWinControl;
begin
  Result := True;

  Controllo := FindControl(Window);

  if Controllo is TCustomSynEdit then
    TzFbFileDropHooks(Data).HookEditor(TCustomSynEdit(Controllo));
end;

procedure TzFbFileDropHooks.HookAll;
begin
  if not FRoot.HandleAllocated or (csDestroying in FRoot.ComponentState) then
    Exit;

  EnumChildWindows(FRoot.Handle, @EnumEditors, LPARAM(Self));
end;

procedure TzFbFileDropHooks.TimerTick(Sender: TObject);
begin
  HookAll;
end;

procedure TzFbFileDropHooks.HookEditor(Editor: TCustomSynEdit);
var
  Target: TzFbSynEditDropTarget;
  Interfaccia: IDropTarget;
begin
  if (csDesigning in Editor.ComponentState) or (csDestroying in Editor.ComponentState) or not Editor.HandleAllocated then
    Exit;

  if GetProp(Editor.Handle, MakeIntAtom(ProprietaAgganciato)) <> 0 then
    Exit;

  Target := TzFbSynEditDropTarget.Create(Self, Editor);
  Interfaccia := Target;

  // il TSynDropTarget di SynEdit si libera con la revoca: il nostro ne ha
  // uno uguale dentro
  RevokeDragDrop(Editor.Handle);

  if RegisterDragDrop(Editor.Handle, Interfaccia) = S_OK then
  begin
    FTargets.Add(Target);
    SetProp(Editor.Handle, MakeIntAtom(ProprietaAgganciato), 1);
  end
  else
  begin
    // non riuscito: si rimette quello di SynEdit, che è dentro il nostro;
    // il nostro si libera con Interfaccia e non deve toccare l'elenco
    Target.Detach;
    RegisterDragDrop(Editor.Handle, Target.FInner);
  end;

  // la WMDestroy di SynEdit revoca il nostro come revocava il suo: OLE
  // rilascia l'ultimo riferimento e il distruttore lo toglie dall'elenco,
  // che tiene solo puntatori deboli per staccarli alla distruzione dei ganci
end;

procedure TzFbFileDropHooks.QueueFiles(Window: HWND; Files: TStrings);
var
  Copia: TStringList;
begin
  Copia := TStringList.Create;
  Copia.Assign(Files);

  FPending.Add(Copia);
  FPendingWindows.Add(Window);

  PostMessage(FWindow, WM_ZFB_FILE_LASCIATI, 0, 0);
end;

procedure TzFbFileDropHooks.HandleMessage(var Message: TMessage);
var
  Files: TStringList;
  Finestra: HWND;
  Target: TWinControl;
begin
  if Message.Msg <> WM_ZFB_FILE_LASCIATI then
  begin
    Message.Result := DefWindowProc(FWindow, Message.Msg, Message.WParam, Message.LParam);
    Exit;
  end;

  while FPending.Count > 0 do
  begin
    Files := FPending.Extract(FPending[0]);
    Finestra := FPendingWindows[0];
    FPendingWindows.Delete(0);

    try
      Target := nil;

      if IsWindow(Finestra) then
        Target := FindControl(Finestra);

      if Assigned(FOnFilesDropped) then
        FOnFilesDropped(Self, Target, Files);
    finally
      FreeAndNil(Files);
    end;
  end;
end;

end.
