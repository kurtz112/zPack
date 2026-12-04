// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------
unit zOffice.FastReport.TestoRicco;

// TESTO RICCO DI FASTREPORT SENZA FINESTRA
//
// Perche' esiste
//   L'oggetto rich text di FastReport (frxRich.TfrxRichView) crea, per ogni oggetto e a ogni
//   caricamento del report, una finestra nativa di Windows (classe RichEdit50W di Msftedit.dll)
//   figlia di frxParentForm, e la distrugge alla fine. Con piu' processi che generano PDF insieme
//   (worker paralleli della produzione massiva di WT, programma WTServizio) la creazione e la
//   distruzione di queste finestre si contendono il sottosistema finestre di Windows: misurato un
//   tetto di circa 3,5-5,4 documenti al secondo gia' da 4 processi in su, con la CPU al 25-35%.
//
// Cosa fa
//   Rifa' la stessa classe, con lo STESSO NOME (TfrxRichView), usando lo stesso motore di Windows
//   (Msftedit.dll) SENZA finestra, attraverso l'interfaccia ITextServices: il testo si carica, si
//   misura e si disegna con gli stessi messaggi (EM_STREAMIN, EM_FORMATRANGE...) che FastReport
//   manda alla finestra. Prova del 2026-12-03 su 21 testi reali di SESTO: altezza identica e 0 pixel
//   diversi a 288 dpi; carico: 212 documenti al secondo con 8 processi contro 5,4 con la finestra.
//   Analisi: D:\AI\OUT\20261117-collaudo-protocollo-maggioli-sesto\Paralleli\OpzioneA\ (sezioni 7-9).
//
// Come si aggancia (via "D1-bis")
//   La unit non si attiva da sola. Il programma che la vuole chiama AttivaTestoRiccoSenzaFinestra
//   all'avvio: la registrazione della classe originale (Classes.RegisterClass, elenco frxObjects e
//   modulo RTTI di FastScript frxRichRTTI) viene sostituita da quella di questa unit. Da quel momento
//   un .fr3 che contiene <TfrxRichView ...> crea questa classe (il caricamento usa Classes.FindClass
//   col nome) e gli script che dichiarano parametri "TfrxRichView" la trovano col nome che gia'
//   usano. I modelli .fr3 e i loro script NON si modificano.
//   Oggi la chiama solo WTServizio (worker della produzione massiva). WT, con designer e anteprima,
//   resta col TfrxRichView originale: il designer modifica il testo nella finestra del rich edit
//   (frxRichEditor, frxRichInPlaceEditor), che questa classe non ha.
//
// Cosa NON rifa'
//   - la proprieta' RichEdit (il controllo TrxRichEdit con finestra): uno script che usa
//     "Oggetto.RichEdit" non compila con questa classe. I modelli di WT non la usano (verificato
//     sui 4 modelli con rich text del banco: Doc-Acc_2236, Soll_2018, Soll_2020, Ing_2040);
//   - le espressioni [..] su Windows precedenti a Windows 8: si usa sempre il ramo che FastReport
//     usa da Windows 8 in su (ricerca del testo con EM_FINDTEXTEX);
//   - il riuso degli oggetti fra un caricamento del report e l'altro (opzione E dell'analisi):
//     ogni oggetto ha il suo motore, come oggi ha la sua finestra. Il guadagno misurato (da 8,3 a
//     2,3 ms per documento) e' piccolo rispetto al resto del documento e azzerare lo stato di un
//     motore riusato senza cambiare la resa non e' banale.
//
// Convenzione di chiamata (la parte meno ovvia)
//   Su Win32 i metodi di ITextServices e ITextHost, tranne i tre di IUnknown, sono "thiscall":
//   il puntatore all'oggetto viaggia nel registro ECX, non sulla pila. Delphi non ha thiscall:
//   - per le chiamate che FACCIAMO a ITextServices servono due piccole funzioni assembler
//     (ServiziInvia, ServiziAttiva) che mettono l'oggetto in ECX;
//   - per le chiamate che il motore FA al nostro ospite (ITextHost) la tabella dei metodi punta a
//     adattatori di 8 byte scritti in memoria eseguibile, che spostano ECX sulla pila e saltano
//     alla funzione stdcall corrispondente (pop eax / push ecx / push eax / jmp destinazione).
//   Su Win64 la convenzione e' una sola (oggetto nel primo registro): niente adattatori, le funzioni
//   dell'ospite stanno direttamente nella tabella e i metodi dei servizi si chiamano da puntatore.
//   Senza la chiamata OnTxInPlaceActivate dopo la creazione il motore carica il testo ma rifiuta
//   EM_FORMATRANGE con OLE_E_INVALIDRECT: per questo si attiva subito.
//
// Fedelta' a FastReport
//   Ogni metodo della classe e' la traduzione di quello di frxRich.pas (FastReport VCL 2026.2.1,
//   copia di lettura in D:\AI\__LIB\Fast Reports), con le chiamate a TrxRichEdit sostituite dai
//   messaggi equivalenti. Dove FastReport ha comportamenti curiosi (per esempio la lettura del
//   flusso RTF che scarta un CR finale di ogni blocco) sono rifatti uguali e segnalati: lo scopo e'
//   la stessa resa, non un rich text "migliore".

interface

uses
  Winapi.Windows, Winapi.Messages, Winapi.RichEdit, System.SysUtils, System.Classes, System.SyncObjs,
  System.Variants, Vcl.Graphics, frxClass;

type
  // Il motore senza finestra di un singolo oggetto: un ospite ITextHost nostro e i servizi
  // ITextServices di Msftedit.dll. Tutto passa da Invia, che equivale a SendMessage sulla finestra.
  TMotoreTestoRicco = class
  private
    FOspite: Pointer;
    FServizi: IUnknown;
    FServiziGrezzi: Pointer;
  public
    constructor Create;
    destructor Destroy; override;
    function Invia(Messaggio: UINT; W: WPARAM; L: LPARAM): LRESULT;
    // Equivalenti di TRichEditStrings.LoadFromStream e SaveToStream di FastReport
    procedure CaricaDaFlusso(Flusso: TStream);
    procedure SalvaInFlusso(Flusso: TStream; Formato: Integer; SoloSelezione: Boolean);
    // Equivalenti dei metodi di TRxCustomRichEdit usati da TfrxRichView
    function Selezione: TCharRange;
    procedure ImpostaSelezione(Inizio, Fine: Integer);
    function InizioSelezione: Integer;
    function LunghezzaSelezione: Integer;
    procedure ImpostaInizioSelezione(Valore: Integer);
    procedure ImpostaLunghezzaSelezione(Valore: Integer);
    function TestoSelezionato: string;
    procedure SostituisciSelezione(const Valore: string);
    function Testo: string;
    function LunghezzaTesto: Integer;
    function RigaDelCarattere(Indice: Integer): Integer;
    function InizioRiga(Riga: Integer): Integer;
    function CercaTesto(const Cercato: string; Inizio: Integer): Integer;
    function IntervalloImpaginato(Dc: HDC; const Pagina: TRect; Minimo, Massimo: Integer; out Occupato: TRect): Integer;
    procedure LiberaImpaginazione;
    function Paragrafo: TParaFormat2;
    procedure ImpostaParagrafo(Maschera: DWORD; const Valori: TParaFormat2);
  end;

  // Stessa classe, stesso nome e stesse proprieta' pubblicate di frxRich.TfrxRichView (salvo
  // RichEdit): un .fr3 salvato con l'originale si carica con questa senza differenze.
  TfrxRichView = class(TfrxStretcheable, IfrxDataBindingComponent)
  private
    FAllowExpressions: Boolean;
    FExpressionDelimiters: string;
    FFlowTo: TfrxRichView;
    FGapX: Extended;
    FGapY: Extended;
    FParaBreak: Boolean;
    FMotore: TMotoreTestoRicco;
    FTempStream: TMemoryStream;
    FTempStream1: TMemoryStream;
    FWysiwyg: Boolean;
    FHasNextDataPart: Boolean;
    FStopSplit: Boolean;
    FLastChar: Integer;
    FFileLink: string;
    FIsFirstPart: Boolean;
    FLastShiftAmount: Extended;
    function CreateMetafile: TMetafile;
    function IsExprDelimitersStored: Boolean;
    function UsePrinterCanvas: Boolean;
    procedure ReadData(Stream: TStream);
    procedure WriteData(Stream: TStream);
    function GetLastParagraphCorrection: Extended;
    procedure SostituisciEspressioni;
  protected
    procedure DefineProperties(Filer: TFiler); override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Draw(Canvas: TCanvas; ScaleX, ScaleY, OffsetX, OffsetY: Extended); override;
    procedure AfterPrint; override;
    procedure BeforePrint; override;
    procedure GetData; override;
    function GetLastShiftAmount(aFreeSpace: Extended): Extended; override;
    procedure InitPart; override;
    function CalcHeight: Extended; override;
    function DrawPart: Extended; override;
    class function GetDescription: string; override;
    function GetComponentText: string; override;
    function HasNextDataPart(aFreeSpace: Extended): Boolean; override;
    function IsEMFExportable: Boolean; override;
    // Carica un RTF (o testo semplice) nel motore: usato da FlowTo e dai test
    procedure CaricaTesto(Flusso: TStream);
    // Il motore senza finestra, per i test e per la diagnosi
    property Motore: TMotoreTestoRicco read FMotore;
  published
    property AllowExpressions: Boolean read FAllowExpressions write FAllowExpressions default True;
    property BrushStyle;
    property Color;
    property Cursor;
    property DataField;
    property DataSet;
    property DataSetName;
    property ExpressionDelimiters: string read FExpressionDelimiters write FExpressionDelimiters stored IsExprDelimitersStored;
    property FlowTo: TfrxRichView read FFlowTo write FFlowTo;
    property FillType;
    property Fill;
    property Frame;
    property FileLink: string read FFileLink write FFileLink;
    property GapX: Extended read FGapX write FGapX;
    property GapY: Extended read FGapY write FGapY;
    property Style;
    property TagStr;
    property URL;
    property Wysiwyg: Boolean read FWysiwyg write FWysiwyg default True;
  end;

// Sostituisce, in tutto il processo, il TfrxRichView di FastReport con quello di questa unit.
// Da chiamare una volta all'avvio, prima di caricare report. Se Msftedit.dll o i suoi servizi
// non ci sono solleva un'eccezione e la registrazione originale resta intatta.
procedure AttivaTestoRiccoSenzaFinestra;
// Rimette la registrazione originale (serve ai test, che non devono lasciare il processo cambiato)
procedure DisattivaTestoRiccoSenzaFinestra;
function TestoRiccoSenzaFinestraAttivo: Boolean;

implementation

uses
  System.Types, System.UITypes, System.StrUtils, System.Math, frCore, frTypes, frBaseGraphicsTypes, frGraphicPlatformHelper, frPrinter,
  frxUtils, frxDsgnIntf, frxRes, fs_iinterpreter;

const
  // Costanti di Richedit.h che Winapi.RichEdit non dichiara (o dichiara con un altro nome)
  EM_SETTYPOGRAPHYOPTIONS_ = WM_USER + 202;
  TO_ADVANCEDTYPOGRAPHY_ = 1;
  EM_SETTEXTEX_ = WM_USER + 97;
  ST_SELECTION_ = 2;
  // Ricerca verso il basso (FT_DOWN di Richedit.h, ridichiarata anche da frxRichEdit)
  FT_DOWN_ = 1;

  // Bit di proprieta' dell'ospite (TxGetPropertyBits): testo ricco, multiriga, a capo automatico,
  // selezione nascosta e conservata, come lo stile ES_MULTILINE or ES_SAVESEL della finestra
  TXTBIT_RICHTEXT = $1;
  TXTBIT_MULTILINE = $2;
  TXTBIT_HIDESELECTION = $20;
  TXTBIT_SAVESELECTION = $40;
  TXTBIT_WORDWRAP = $400;

  // Esiti delle funzioni di lettura e scrittura del flusso, come in frxRichEdit
  ErroreLettura = $0001;
  ErroreScrittura = $0002;

  // Metodi di ITextHost dopo i tre di IUnknown, nell'ordine di TextServ.h
  NumeroMetodiOspite = 39;

  // Dimensioni predefinite di TRxCustomRichEdit (Width 185, Height 89): il rettangolo dell'ospite
  // non incide su EM_FORMATRANGE, che usa il suo, ma si tiene uguale alla finestra di FastReport
  LarghezzaOspite = 185;
  AltezzaOspite = 89;

type
  PLRESULT = ^LRESULT;
  TCreaServiziTesto = function(Esterno: Pointer; Ospite: Pointer; out Servizi: IUnknown): HRESULT; stdcall;
{$IFDEF WIN64}
  // Su Win64 i metodi dei servizi si chiamano direttamente dalla tabella: oggetto come primo parametro
  TServiziInvia = function(This: Pointer; Messaggio: UINT; W: WPARAM; L: LPARAM; Esito: PLRESULT): HRESULT; stdcall;
  TServiziAttiva = function(This: Pointer; Rettangolo: PRect): HRESULT; stdcall;
{$ENDIF}

  // L'ospite e' un record con in testa il puntatore alla tabella dei metodi: e' cosi' che un oggetto
  // COM appare al motore. Formato e Paragrafo sono i valori predefiniti che il motore chiede.
  POspite = ^TOspite;
  TOspite = record
    Tabella: Pointer;
    Riferimenti: Integer;
    Formato: TCharFormat2W;
    Paragrafo: TParaFormat2;
    Rettangolo: TRect;
  end;

  // Stato della lettura del flusso RTF (EM_STREAMIN)
  PFlussoTestoRicco = ^TFlussoTestoRicco;
  TFlussoTestoRicco = record
    Flusso: TStream;
  end;

  // Modulo RTTI di FastScript che fa conoscere agli script questa classe col nome TfrxRichView
  TModuloRttiTestoRicco = class(TfsRTTIModule)
  public
    constructor Create(AScript: TfsScript); override;
  end;

var
  // Motore comune, preparato una volta per processo
  Sezione: TCriticalSection;
  Modulo: HMODULE;
  CreaServiziTesto: TCreaServiziTesto;
  IidServiziTesto: TGUID;
  TabellaOspite: array[0..NumeroMetodiOspite + 2] of Pointer;
  FormatoPredefinito: TCharFormat2W;
  MotorePronto: Boolean;
  // Cosa e' stato tolto all'attivazione, per rimetterlo alla disattivazione
  Attivo: Boolean;
  ClasseOriginale: TPersistentClass;
  ModuloRttiOriginale: Pointer;
  VoceScriptOriginale: TObject;

// ---------------------------------------------------------------------------
// ITextHost: le funzioni dell'ospite. Quasi tutte vuote: un testo che non si vede a video non ha
// cursore, barre di scorrimento, timer o fuoco. Contano TxGetDC (riferimento lo schermo, come la
// finestra), TxGetClientRect, i formati predefiniti, lo sfondo trasparente e i bit di proprieta'.
// Tutte stdcall con l'oggetto come primo parametro: su Win32 ci arrivano dagli adattatori.
// ---------------------------------------------------------------------------

function Ospite_QueryInterface(This: POspite; const Iid: TGUID; out Oggetto: Pointer): HRESULT; stdcall;
begin
  Oggetto := nil;
  Result := E_NOINTERFACE;
end;

// L'ospite non si libera da solo: lo libera il distruttore del motore dopo aver rilasciato i servizi
function Ospite_AddRef(This: POspite): Integer; stdcall;
begin
  Inc(This.Riferimenti);
  Result := This.Riferimenti;
end;

function Ospite_Release(This: POspite): Integer; stdcall;
begin
  Dec(This.Riferimenti);
  Result := This.Riferimenti;
end;

function Ospite_TxGetDC(This: POspite): HDC; stdcall;
begin
  Result := GetDC(0);
end;

function Ospite_TxReleaseDC(This: POspite; Dc: HDC): Integer; stdcall;
begin
  Result := ReleaseDC(0, Dc);
end;

function Ospite_TxShowScrollBar(This: POspite; Barra: Integer; Mostra: BOOL): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxEnableScrollBar(This: POspite; Flag, Frecce: Integer): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxSetScrollRange(This: POspite; Barra, Minimo, Massimo: Integer; Ridisegna: BOOL): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxSetScrollPos(This: POspite; Barra, Posizione: Integer; Ridisegna: BOOL): BOOL; stdcall;
begin
  Result := False;
end;

procedure Ospite_TxInvalidateRect(This: POspite; Rettangolo: PRect; Modo: BOOL); stdcall;
begin
end;

procedure Ospite_TxViewChange(This: POspite; Aggiorna: BOOL); stdcall;
begin
end;

function Ospite_TxCreateCaret(This: POspite; Bitmap: HBITMAP; Larghezza, Altezza: Integer): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxShowCaret(This: POspite; Mostra: BOOL): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxSetCaretPos(This: POspite; X, Y: Integer): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxSetTimer(This: POspite; Id, Durata: UINT): BOOL; stdcall;
begin
  Result := False;
end;

procedure Ospite_TxKillTimer(This: POspite; Id: UINT); stdcall;
begin
end;

procedure Ospite_TxScrollWindowEx(This: POspite; Dx, Dy: Integer; Scorri, Taglio: PRect; Regione: HRGN; Aggiornato: PRect; Flag: UINT); stdcall;
begin
end;

procedure Ospite_TxSetCapture(This: POspite; Cattura: BOOL); stdcall;
begin
end;

procedure Ospite_TxSetFocus(This: POspite); stdcall;
begin
end;

procedure Ospite_TxSetCursor(This: POspite; Cursore: HCURSOR; Testo: BOOL); stdcall;
begin
end;

function Ospite_TxScreenToClient(This: POspite; Punto: PPoint): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxClientToScreen(This: POspite; Punto: PPoint): BOOL; stdcall;
begin
  Result := False;
end;

function Ospite_TxActivate(This: POspite; StatoPrecedente: PLongint): HRESULT; stdcall;
begin
  if StatoPrecedente <> nil then
    StatoPrecedente^ := 0;
  Result := S_OK;
end;

function Ospite_TxDeactivate(This: POspite; NuovoStato: Longint): HRESULT; stdcall;
begin
  Result := S_OK;
end;

function Ospite_TxGetClientRect(This: POspite; Rettangolo: PRect): HRESULT; stdcall;
begin
  Rettangolo^ := This.Rettangolo;
  Result := S_OK;
end;

function Ospite_TxGetViewInset(This: POspite; Rettangolo: PRect): HRESULT; stdcall;
begin
  Rettangolo^ := Rect(0, 0, 0, 0);
  Result := S_OK;
end;

function Ospite_TxGetCharFormat(This: POspite; Formato: PPointer): HRESULT; stdcall;
begin
  Formato^ := @This.Formato;
  Result := S_OK;
end;

function Ospite_TxGetParaFormat(This: POspite; Paragrafo: PPointer): HRESULT; stdcall;
begin
  Paragrafo^ := @This.Paragrafo;
  Result := S_OK;
end;

function Ospite_TxGetSysColor(This: POspite; Indice: Integer): COLORREF; stdcall;
begin
  Result := GetSysColor(Indice);
end;

// Sfondo trasparente (TXTBACK_TRANSPARENT = 0), come WS_EX_TRANSPARENT impostato da FastReport
function Ospite_TxGetBackStyle(This: POspite; Stile: PInteger): HRESULT; stdcall;
begin
  Stile^ := 0;
  Result := S_OK;
end;

function Ospite_TxGetMaxLength(This: POspite; Lunghezza: PDWORD): HRESULT; stdcall;
begin
  Lunghezza^ := $7FFFFFFF;
  Result := S_OK;
end;

function Ospite_TxGetScrollBars(This: POspite; Barre: PDWORD): HRESULT; stdcall;
begin
  Barre^ := ES_MULTILINE;
  Result := S_OK;
end;

function Ospite_TxGetPasswordChar(This: POspite; Carattere: PWideChar): HRESULT; stdcall;
begin
  Result := S_FALSE;
end;

function Ospite_TxGetAcceleratorPos(This: POspite; Posizione: PLongint): HRESULT; stdcall;
begin
  Posizione^ := -1;
  Result := S_OK;
end;

function Ospite_TxGetExtent(This: POspite; Estensione: PSize): HRESULT; stdcall;
begin
  Result := E_NOTIMPL;
end;

function Ospite_OnTxCharFormatChange(This: POspite; Formato: Pointer): HRESULT; stdcall;
begin
  Result := S_OK;
end;

function Ospite_OnTxParaFormatChange(This: POspite; Paragrafo: Pointer): HRESULT; stdcall;
begin
  Result := S_OK;
end;

function Ospite_TxGetPropertyBits(This: POspite; Maschera: DWORD; Bit: PDWORD): HRESULT; stdcall;
begin
  Bit^ := (TXTBIT_RICHTEXT or TXTBIT_MULTILINE or TXTBIT_WORDWRAP or TXTBIT_HIDESELECTION or TXTBIT_SAVESELECTION) and Maschera;
  Result := S_OK;
end;

function Ospite_TxNotify(This: POspite; Notifica: DWORD; Dati: Pointer): HRESULT; stdcall;
begin
  Result := S_OK;
end;

function Ospite_TxImmGetContext(This: POspite): THandle; stdcall;
begin
  Result := 0;
end;

procedure Ospite_TxImmReleaseContext(This: POspite; Contesto: THandle); stdcall;
begin
end;

function Ospite_TxGetSelectionBarWidth(This: POspite; Larghezza: PLongint): HRESULT; stdcall;
begin
  Larghezza^ := 0;
  Result := S_OK;
end;

// Prepara la tabella dei metodi dell'ospite, nell'ordine di ITextHost in TextServ.h.
// Su Win32 ogni voce punta a un adattatore thiscall -> stdcall di 8 byte:
//   58          pop eax        indirizzo di ritorno
//   51          push ecx       l'oggetto (this) diventa il primo parametro sulla pila
//   50          push eax       rimette l'indirizzo di ritorno
//   E9 xxxxxxxx jmp funzione   salto relativo alla funzione stdcall
// La funzione stdcall toglie dalla pila anche l'oggetto: il chiamante thiscall non lo aveva messo,
// ma l'adattatore si', quindi la pila torna in pari.
procedure PreparaTabellaOspite;
const
  Metodi: array[0..NumeroMetodiOspite - 1] of Pointer = (
    @Ospite_TxGetDC, @Ospite_TxReleaseDC, @Ospite_TxShowScrollBar, @Ospite_TxEnableScrollBar,
    @Ospite_TxSetScrollRange, @Ospite_TxSetScrollPos, @Ospite_TxInvalidateRect, @Ospite_TxViewChange,
    @Ospite_TxCreateCaret, @Ospite_TxShowCaret, @Ospite_TxSetCaretPos, @Ospite_TxSetTimer,
    @Ospite_TxKillTimer, @Ospite_TxScrollWindowEx, @Ospite_TxSetCapture, @Ospite_TxSetFocus,
    @Ospite_TxSetCursor, @Ospite_TxScreenToClient, @Ospite_TxClientToScreen, @Ospite_TxActivate,
    @Ospite_TxDeactivate, @Ospite_TxGetClientRect, @Ospite_TxGetViewInset, @Ospite_TxGetCharFormat,
    @Ospite_TxGetParaFormat, @Ospite_TxGetSysColor, @Ospite_TxGetBackStyle, @Ospite_TxGetMaxLength,
    @Ospite_TxGetScrollBars, @Ospite_TxGetPasswordChar, @Ospite_TxGetAcceleratorPos, @Ospite_TxGetExtent,
    @Ospite_OnTxCharFormatChange, @Ospite_OnTxParaFormatChange, @Ospite_TxGetPropertyBits, @Ospite_TxNotify,
    @Ospite_TxImmGetContext, @Ospite_TxImmReleaseContext, @Ospite_TxGetSelectionBarWidth);
{$IFDEF WIN32}
  LunghezzaAdattatore = 8;
var
  Codice: PByte;
  Adattatore: PByte;
  Indice: Integer;
  ProtezionePrecedente: DWORD;
begin
  Codice := VirtualAlloc(nil, NumeroMetodiOspite * LunghezzaAdattatore, MEM_COMMIT or MEM_RESERVE, PAGE_READWRITE);
  if Codice = nil then
    RaiseLastOSError;
  for Indice := 0 to NumeroMetodiOspite - 1 do
  begin
    Adattatore := Codice + Indice * LunghezzaAdattatore;
    Adattatore[0] := $58;
    Adattatore[1] := $51;
    Adattatore[2] := $50;
    Adattatore[3] := $E9;
    PInteger(Adattatore + 4)^ := Integer(NativeInt(Metodi[Indice]) - NativeInt(Adattatore + LunghezzaAdattatore));
    TabellaOspite[Indice + 3] := Adattatore;
  end;
  // Scritti gli adattatori, la memoria diventa eseguibile e non piu' scrivibile (compatibile con DEP)
  if not VirtualProtect(Codice, NumeroMetodiOspite * LunghezzaAdattatore, PAGE_EXECUTE_READ, ProtezionePrecedente) then
    RaiseLastOSError;
  FlushInstructionCache(GetCurrentProcess, Codice, NumeroMetodiOspite * LunghezzaAdattatore);
{$ELSE}
var
  Indice: Integer;
begin
  for Indice := 0 to NumeroMetodiOspite - 1 do
    TabellaOspite[Indice + 3] := Metodi[Indice];
{$ENDIF}
  // I tre metodi di IUnknown sono stdcall anche su Win32: nessun adattatore
  TabellaOspite[0] := @Ospite_QueryInterface;
  TabellaOspite[1] := @Ospite_AddRef;
  TabellaOspite[2] := @Ospite_Release;
end;

// ---------------------------------------------------------------------------
// Chiamate a ITextServices. Posti nella tabella (dopo i tre di IUnknown): TxSendMessage e' il
// posto 3 (byte 12 su Win32), OnTxInPlaceActivate il posto 9 (byte 36 su Win32).
// ---------------------------------------------------------------------------

{$IFDEF WIN32}
// ITextServices::TxSendMessage su Win32: parametri sulla pila da destra, oggetto in ECX
function ServiziInvia(Servizi: Pointer; Messaggio: UINT; W: WPARAM; L: LPARAM; Esito: PLRESULT): HRESULT; stdcall;
asm
  push Esito
  push L
  push W
  push Messaggio
  mov ecx, Servizi
  mov eax, [ecx]
  call dword ptr [eax + 12]
end;

// ITextServices::OnTxInPlaceActivate su Win32
function ServiziAttiva(Servizi: Pointer; Rettangolo: PRect): HRESULT; stdcall;
asm
  push Rettangolo
  mov ecx, Servizi
  mov eax, [ecx]
  call dword ptr [eax + 36]
end;
{$ELSE}
function ServiziInvia(Servizi: Pointer; Messaggio: UINT; W: WPARAM; L: LPARAM; Esito: PLRESULT): HRESULT;
begin
  Result := TServiziInvia(PPointerArray(PPointer(Servizi)^)^[3])(Servizi, Messaggio, W, L, Esito);
end;

function ServiziAttiva(Servizi: Pointer; Rettangolo: PRect): HRESULT;
begin
  Result := TServiziAttiva(PPointerArray(PPointer(Servizi)^)^[9])(Servizi, Rettangolo);
end;
{$ENDIF}

// Carica Msftedit.dll (la stessa di FastReport, RichEditVersion = 4), prepara la tabella dell'ospite
// e il carattere predefinito. Una volta per processo, protetta dalla sezione critica.
procedure InizializzaMotore;
var
  Iid: PGUID;
  Carattere: TFont;
  Dc: HDC;
  PuntiPerPollice: Integer;
begin
  Sezione.Enter;
  try
    if MotorePronto then
      Exit;
    if Modulo = 0 then
    begin
      Modulo := LoadLibrary('Msftedit.dll');
      if Modulo = 0 then
        RaiseLastOSError;
    end;
    @CreaServiziTesto := GetProcAddress(Modulo, 'CreateTextServices');
    Iid := GetProcAddress(Modulo, 'IID_ITextServices');
    if (@CreaServiziTesto = nil) or (Iid = nil) then
      raise Exception.Create('Msftedit.dll non espone CreateTextServices o IID_ITextServices: testo ricco senza finestra non disponibile');
    IidServiziTesto := Iid^;
    PreparaTabellaOspite;

    // Carattere predefinito: quello che la finestra di FastReport riceve con WM_SETFONT, cioe' il
    // carattere di frxParentForm (TrxRichEdit ha ParentFont). L'altezza in twip si ricava come fa
    // il rich edit da un LOGFONT: pixel * 1440 / punti per pollice dello schermo. Conta solo per
    // il testo che l'RTF non formatta da se' (quasi mai: ogni RTF dichiara caratteri e dimensioni).
    Carattere := frxParentForm.Font;
    Dc := GetDC(0);
    try
      PuntiPerPollice := GetDeviceCaps(Dc, LOGPIXELSY);
    finally
      ReleaseDC(0, Dc);
    end;
    FillChar(FormatoPredefinito, SizeOf(FormatoPredefinito), 0);
    FormatoPredefinito.cbSize := SizeOf(TCharFormat2W);
    FormatoPredefinito.dwMask := CFM_ALL or CFM_CHARSET or CFM_FACE or CFM_SIZE or CFM_COLOR;
    FormatoPredefinito.dwEffects := CFE_AUTOCOLOR;
    if fsBold in Carattere.Style then
      FormatoPredefinito.dwEffects := FormatoPredefinito.dwEffects or CFE_BOLD;
    if fsItalic in Carattere.Style then
      FormatoPredefinito.dwEffects := FormatoPredefinito.dwEffects or CFE_ITALIC;
    if fsUnderline in Carattere.Style then
      FormatoPredefinito.dwEffects := FormatoPredefinito.dwEffects or CFE_UNDERLINE;
    if fsStrikeOut in Carattere.Style then
      FormatoPredefinito.dwEffects := FormatoPredefinito.dwEffects or CFE_STRIKEOUT;
    if Carattere.Height < 0 then
      FormatoPredefinito.yHeight := MulDiv(-Carattere.Height, 1440, PuntiPerPollice)
    else
      FormatoPredefinito.yHeight := Carattere.Size * 20;
    FormatoPredefinito.bCharSet := Carattere.Charset;
    FormatoPredefinito.bPitchAndFamily := DEFAULT_PITCH or FF_DONTCARE;
    StrPLCopy(FormatoPredefinito.szFaceName, Carattere.Name, LF_FACESIZE - 1);
    MotorePronto := True;
  finally
    Sezione.Leave;
  end;
end;

// ---------------------------------------------------------------------------
// Lettura e scrittura del flusso, come TRichEditStrings di frxRichEdit (ramo DELPHI12)
// ---------------------------------------------------------------------------

// Copia di AdjustLineBreaks di frxRichEdit: tratta i byte a coppie come caratteri UTF-16 e porta
// #10 e #13 isolati a #13#10. Su un RTF ANSI (byte singoli, mai seguiti da zero) non cambia niente:
// si tiene uguale perche' anche il testo semplice passi dalla stessa strada di FastReport.
function AdeguaAcapo(Destinazione: PByte; const Sorgente: TBytes; Lunghezza: Integer): Integer;
var
  Puntatore: PByte;
  Indice: Integer;
begin
  Indice := 0;
  Puntatore := Destinazione;
  while Indice < (Lunghezza - 1) do
  begin
    if (Sorgente[Indice] = 10) and (Sorgente[Indice + 1] = 0) then
    begin
      Puntatore^ := 13;
      Inc(Puntatore);
      Puntatore^ := 0;
      Inc(Puntatore);
      Puntatore^ := 10;
      Inc(Puntatore);
      Puntatore^ := 0;
      Inc(Puntatore);
    end
    else
    begin
      Puntatore^ := Sorgente[Indice];
      Inc(Puntatore);
      Puntatore^ := Sorgente[Indice + 1];
      Inc(Puntatore);
      if (Sorgente[Indice] = 13) and (Sorgente[Indice + 1] = 0) then
      begin
        Puntatore^ := 10;
        Inc(Puntatore);
        Puntatore^ := 0;
        Inc(Puntatore);
        if (Sorgente[Indice + 2] = 10) and (Sorgente[Indice + 3] = 0) then
          Inc(Indice, 2);
      end;
    end;
    Inc(Indice, 2);
  end;
  if Indice = Lunghezza - 1 then
  begin
    Puntatore^ := Sorgente[Indice];
    Inc(Puntatore);
  end;
  Result := Integer(NativeInt(Puntatore) - NativeInt(Destinazione));
end;

// Funzione di lettura per EM_STREAMIN, copia di StreamLoad di frxRichEdit: legge meta' del blocco
// offerto (per lasciare spazio all'eventuale raddoppio degli a capo) e scarta un CR finale del blocco.
// Il CR scartato e' un comportamento di FastReport: in un RTF gli a capo non contano, si rifa' uguale.
function LeggiFlusso(Cookie: DWORD_PTR; Buffer: PByte; Quanti: Longint; var Letti: Longint): Longint; stdcall;
var
  Appoggio: TBytes;
  Stato: PFlussoTestoRicco;
begin
  Result := NOERROR;
  Stato := PFlussoTestoRicco(Cookie);
  // Tre byte in piu': la copia degli a capo puo' guardare fino a due byte oltre la fine dei dati letti
  SetLength(Appoggio, Quanti + 3);
  Quanti := Quanti div 2;
  if (Quanti mod 2) > 0 then
    Quanti := Quanti - 1;
  Letti := 0;
  try
    Letti := Stato.Flusso.Read(Appoggio[0], Quanti);
    if Letti > 0 then
    begin
      Appoggio[Letti] := 0;
      if Appoggio[Letti - 1] = 13 then
      begin
        Appoggio[Letti - 1] := 0;
        Dec(Letti);
      end;
      Letti := AdeguaAcapo(Buffer, Appoggio, Letti);
    end;
  except
    Result := ErroreLettura;
  end;
end;

// Funzione di scrittura per EM_STREAMOUT, come StreamSave di frxRichEdit con TConversion
function ScriviFlusso(Cookie: DWORD_PTR; Buffer: PByte; Quanti: Longint; var Scritti: Longint): Longint; stdcall;
var
  Stato: PFlussoTestoRicco;
begin
  Result := NOERROR;
  Stato := PFlussoTestoRicco(Cookie);
  Scritti := 0;
  try
    Scritti := Stato.Flusso.Write(Buffer^, Quanti);
  except
    Result := ErroreScrittura;
  end;
end;

{ TMotoreTestoRicco }

// Crea il motore come FastReport crea la finestra: stessi messaggi di TRxCustomRichEdit.CreateWnd
// e del costruttore di TfrxRichView, nello stesso ordine
constructor TMotoreTestoRicco.Create;
var
  Ospite: POspite;
  Servizi: IUnknown;
  Esito: HRESULT;
begin
  inherited Create;
  InizializzaMotore;
  New(Ospite);
  FillChar(Ospite^, SizeOf(TOspite), 0);
  Ospite.Tabella := @TabellaOspite;
  Ospite.Riferimenti := 1;
  Ospite.Rettangolo := Rect(0, 0, LarghezzaOspite, AltezzaOspite);
  Ospite.Formato := FormatoPredefinito;
  Ospite.Paragrafo.cbSize := SizeOf(TParaFormat2);
  Ospite.Paragrafo.dwMask := PFM_ALL;
  Ospite.Paragrafo.wAlignment := PFA_LEFT;
  FOspite := Ospite;

  Esito := CreaServiziTesto(nil, Ospite, Servizi);
  if Failed(Esito) then
    raise Exception.CreateFmt('CreateTextServices non riuscita (0x%x)', [Cardinal(Esito)]);
  Esito := Servizi.QueryInterface(IidServiziTesto, FServizi);
  if Failed(Esito) then
    raise Exception.CreateFmt('ITextServices non disponibile (0x%x)', [Cardinal(Esito)]);
  FServiziGrezzi := Pointer(FServizi);

  // Attivazione obbligatoria: senza, EM_FORMATRANGE risponde OLE_E_INVALIDRECT
  Esito := ServiziAttiva(FServiziGrezzi, @Ospite.Rettangolo);
  if Failed(Esito) then
    raise Exception.CreateFmt('OnTxInPlaceActivate non riuscita (0x%x)', [Cardinal(Esito)]);

  // Come TRxCustomRichEdit.CreateWnd
  Invia(EM_SETEVENTMASK, 0, ENM_CHANGE or ENM_SELCHANGE or ENM_REQUESTRESIZE or ENM_PROTECTED or ENM_LINK);
  // Stessa modalita' del testo della finestra (TM_RICHTEXT con annullamento a piu' livelli)
  Invia(EM_SETTEXTMODE, TM_RICHTEXT or TM_MULTILEVELUNDO, 0);
  // Annullamento spento: FastReport tiene 100 livelli, ma qui nessuno annulla e la resa non cambia
  Invia(EM_SETUNDOLIMIT, 0, 0);
  Invia(EM_SETTYPOGRAPHYOPTIONS_, TO_ADVANCEDTYPOGRAPHY_, TO_ADVANCEDTYPOGRAPHY_);
  // FLangOptions = [rlAutoFont] di TRxCustomRichEdit: cambio automatico del carattere per le lingue
  Invia(EM_SETLANGOPTIONS, 0, IMF_AUTOFONT);
  // Costruttore di TfrxRichView: AutoURLDetect := False
  Invia(EM_AUTOURLDETECT, 0, 0);
end;

// Prima si rilasciano i servizi (che possono chiamare Release dell'ospite), poi si libera l'ospite
destructor TMotoreTestoRicco.Destroy;
begin
  FServiziGrezzi := nil;
  FServizi := nil;
  if FOspite <> nil then
    Dispose(POspite(FOspite));
  FOspite := nil;
  inherited;
end;

// L'equivalente di SendMessage sulla finestra del rich edit
function TMotoreTestoRicco.Invia(Messaggio: UINT; W: WPARAM; L: LPARAM): LRESULT;
var
  Esito: LRESULT;
begin
  Esito := 0;
  ServiziInvia(FServiziGrezzi, Messaggio, W, L, @Esito);
  Result := Esito;
end;

// TRichEditStrings.LoadFromStream con Format sfDefault e PlainText falso: RTF, e se il motore lo
// rifiuta si riprova come testo semplice; alla fine selezione all'inizio (SetSelection(0, 0))
procedure TMotoreTestoRicco.CaricaDaFlusso(Flusso: TStream);
var
  Stato: TFlussoTestoRicco;
  Lettura: TEditStream;
  Posizione: Int64;
  Formato: Integer;
begin
  Stato.Flusso := Flusso;
  Lettura.dwCookie := DWORD_PTR(@Stato);
  Lettura.dwError := 0;
  Lettura.pfnCallback := @LeggiFlusso;
  Posizione := Flusso.Position;
  Formato := SF_RTF;
  Invia(EM_STREAMIN, Formato, LPARAM(@Lettura));
  if Lettura.dwError <> 0 then
  begin
    Flusso.Position := Posizione;
    Lettura.dwError := 0;
    Formato := SF_TEXT;
    Invia(EM_STREAMIN, Formato, LPARAM(@Lettura));
    if Lettura.dwError <> 0 then
      raise EOutOfResources.Create('Caricamento del testo ricco non riuscito');
  end;
  ImpostaSelezione(0, 0);
end;

// TRichEditStrings.SaveToStream: SF_RTF (con SFF_SELECTION quando StreamMode = [smSelection]) o
// SF_TEXT per il testo semplice. Come FastReport su Windows 10, durante EM_STREAMOUT si mascherano
// le eccezioni della virgola mobile (il motore puo' sollevarle su divisioni interne).
procedure TMotoreTestoRicco.SalvaInFlusso(Flusso: TStream; Formato: Integer; SoloSelezione: Boolean);
var
  Stato: TFlussoTestoRicco;
  Scrittura: TEditStream;
  MascheraOriginale: TArithmeticExceptionMask;
begin
  Stato.Flusso := Flusso;
  Scrittura.dwCookie := DWORD_PTR(@Stato);
  Scrittura.dwError := 0;
  Scrittura.pfnCallback := @ScriviFlusso;
  if SoloSelezione then
    Formato := Formato or SFF_SELECTION;
  MascheraOriginale := GetExceptionMask;
  SetExceptionMask(MascheraOriginale + [exZeroDivide, exInvalidOp]);
  try
    Invia(EM_STREAMOUT, Formato, LPARAM(@Scrittura));
  finally
    SetExceptionMask(MascheraOriginale);
  end;
  if Scrittura.dwError <> 0 then
    raise EOutOfResources.Create('Salvataggio del testo ricco non riuscito');
end;

function TMotoreTestoRicco.Selezione: TCharRange;
begin
  Invia(EM_EXGETSEL, 0, LPARAM(@Result));
end;

// SetSelection senza scorrimento: senza finestra non c'e' niente da far scorrere
procedure TMotoreTestoRicco.ImpostaSelezione(Inizio, Fine: Integer);
var
  Intervallo: TCharRange;
begin
  Intervallo.cpMin := Inizio;
  Intervallo.cpMax := Fine;
  Invia(EM_EXSETSEL, 0, LPARAM(@Intervallo));
end;

function TMotoreTestoRicco.InizioSelezione: Integer;
begin
  Result := Selezione.cpMin;
end;

function TMotoreTestoRicco.LunghezzaSelezione: Integer;
var
  Intervallo: TCharRange;
begin
  Intervallo := Selezione;
  Result := Intervallo.cpMax - Intervallo.cpMin;
end;

// SelStart := Valore
procedure TMotoreTestoRicco.ImpostaInizioSelezione(Valore: Integer);
begin
  ImpostaSelezione(Valore, Valore);
end;

// SelLength := Valore
procedure TMotoreTestoRicco.ImpostaLunghezzaSelezione(Valore: Integer);
var
  Intervallo: TCharRange;
begin
  Intervallo := Selezione;
  ImpostaSelezione(Intervallo.cpMin, Intervallo.cpMin + Valore);
end;

// SelText (lettura): GetTextRange(cpMin, cpMax) con EM_GETTEXTRANGE
function TMotoreTestoRicco.TestoSelezionato: string;
var
  Intervallo: TTextRangeW;
  Corrente: TCharRange;
begin
  Corrente := Selezione;
  SetLength(Result, Corrente.cpMax - Corrente.cpMin + 1);
  Intervallo.chrg := Corrente;
  Intervallo.lpstrText := PChar(Result);
  SetLength(Result, Invia(EM_GETTEXTRANGE, 0, LPARAM(@Intervallo)));
end;

// SelText (scrittura): EM_REPLACESEL come TRxCustomRichEdit.EMReplaceSel, che dopo la
// sostituzione lascia selezionato il testo inserito
procedure TMotoreTestoRicco.SostituisciSelezione(const Valore: string);
var
  Intervallo: TCharRange;
begin
  Intervallo := Selezione;
  Intervallo.cpMax := Intervallo.cpMin + Length(Valore);
  Invia(EM_REPLACESEL, 0, LPARAM(PChar(Valore)));
  Invia(EM_EXSETSEL, 0, LPARAM(@Intervallo));
end;

// Text del controllo: WM_GETTEXTLENGTH e WM_GETTEXT, come TControl.GetText
function TMotoreTestoRicco.Testo: string;
var
  Lunghezza: Integer;
begin
  Lunghezza := Invia(WM_GETTEXTLENGTH, 0, 0);
  SetLength(Result, Lunghezza);
  if Lunghezza > 0 then
    SetLength(Result, Invia(WM_GETTEXT, Lunghezza + 1, LPARAM(PChar(Result))));
end;

// GetTextLen di TRxCustomRichEdit: EM_GETTEXTLENGTHEX in caratteri, pagina di codice 1200
function TMotoreTestoRicco.LunghezzaTesto: Integer;
var
  Richiesta: TGetTextLengthEx;
begin
  Richiesta.flags := GTL_NUMCHARS;
  Richiesta.codepage := 1200;
  Result := Invia(EM_GETTEXTLENGTHEX, WPARAM(@Richiesta), 0);
end;

function TMotoreTestoRicco.RigaDelCarattere(Indice: Integer): Integer;
begin
  Result := Invia(EM_EXLINEFROMCHAR, 0, Indice);
end;

function TMotoreTestoRicco.InizioRiga(Riga: Integer): Integer;
begin
  Result := Invia(EM_LINEINDEX, Riga, 0);
end;

// FindText con [stSetSelection], verso il basso, senza maiuscole e parole intere: EM_FINDTEXTEX e,
// se trovato, selezione del testo trovato. Restituisce la posizione o -1.
function TMotoreTestoRicco.CercaTesto(const Cercato: string; Inizio: Integer): Integer;
var
  Ricerca: TFindTextExW;
begin
  Ricerca.chrg.cpMin := Inizio;
  Ricerca.chrg.cpMax := -1;
  Ricerca.lpstrText := PChar(Cercato);
  Result := Invia(EM_FINDTEXTEX, FT_DOWN_, LPARAM(@Ricerca));
  if Result >= 0 then
    Invia(EM_EXSETSEL, 0, LPARAM(@Ricerca.chrgText));
end;

// GetFormatRange di TRxCustomRichEdit: misura senza disegnare, restituisce il primo carattere
// che non sta nella pagina e in Occupato il rettangolo usato
function TMotoreTestoRicco.IntervalloImpaginato(Dc: HDC; const Pagina: TRect; Minimo, Massimo: Integer; out Occupato: TRect): Integer;
var
  Intervallo: TFormatRange;
begin
  Intervallo.hdc := Dc;
  Intervallo.hdcTarget := Dc;
  Intervallo.rcPage := Pagina;
  Intervallo.rc := Pagina;
  Intervallo.chrg.cpMin := Minimo;
  Intervallo.chrg.cpMax := Massimo;
  Result := Invia(EM_FORMATRANGE, 0, LPARAM(@Intervallo));
  Occupato := Intervallo.rc;
end;

// ClearFormatRange: libera le informazioni di impaginazione tenute dal motore
procedure TMotoreTestoRicco.LiberaImpaginazione;
begin
  Invia(EM_FORMATRANGE, 0, 0);
end;

// Paragraph di TRxCustomRichEdit (lettura): formato del paragrafo della selezione
function TMotoreTestoRicco.Paragrafo: TParaFormat2;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.cbSize := SizeOf(Result);
  Invia(EM_GETPARAFORMAT, 0, LPARAM(@Result));
end;

// Paragraph di TRxCustomRichEdit (scrittura): un solo attributo per volta, indicato dalla maschera
procedure TMotoreTestoRicco.ImpostaParagrafo(Maschera: DWORD; const Valori: TParaFormat2);
var
  Formato: TParaFormat2;
begin
  Formato := Valori;
  Formato.cbSize := SizeOf(Formato);
  Formato.dwMask := Maschera;
  Invia(EM_SETPARAFORMAT, 0, LPARAM(@Formato));
end;

// ---------------------------------------------------------------------------
// TfrxRichView: traduzione di frxRich.pas. La sezione critica protegge gli stessi punti protetti da
// frxCSRich nell'originale (motore e stampante condivisi se FastReport lavora in piu' thread).
// ---------------------------------------------------------------------------

{ TfrxRichView }

constructor TfrxRichView.Create(AOwner: TComponent);
begin
  inherited;
  // Qui l'originale crea la finestra TrxRichEdit figlia di frxParentForm: e' il punto da evitare
  FMotore := TMotoreTestoRicco.Create;
  FTempStream := TMemoryStream.Create;
  FTempStream1 := TMemoryStream.Create;

  FAllowExpressions := True;
  FExpressionDelimiters := '[,]';
  FGapX := 2;
  FGapY := 1;
  FWysiwyg := True;
  FHasNextDataPart := True;
  FLastChar := 0;
end;

destructor TfrxRichView.Destroy;
begin
  FreeAndNil(FMotore);
  FTempStream.Free;
  FTempStream1.Free;
  inherited;
end;

// Stessa descrizione dell'originale (risorsa obRich di FastReport)
class function TfrxRichView.GetDescription: string;
begin
  Result := frxResources.Get('obRich');
end;

function TfrxRichView.GetLastParagraphCorrection: Extended;
begin
  Result := GapY * 2 + 2;
end;

function TfrxRichView.GetLastShiftAmount(aFreeSpace: Extended): Extended;
begin
  Result := FLastShiftAmount;
end;

function TfrxRichView.IsExprDelimitersStored: Boolean;
begin
  Result := FExpressionDelimiters <> '[,]';
end;

// Il testo fisso dell'oggetto sta nel .fr3 come proprieta' binaria "RichEdit" (attributo PropData):
// stesso nome dell'originale, cosi' i file si leggono e si scrivono uguali
procedure TfrxRichView.DefineProperties(Filer: TFiler);
begin
  inherited;
  Filer.DefineBinaryProperty('RichEdit', ReadData, WriteData, True);
end;

procedure TfrxRichView.ReadData(Stream: TStream);
begin
  FMotore.CaricaDaFlusso(Stream);
end;

procedure TfrxRichView.WriteData(Stream: TStream);
begin
  FMotore.SalvaInFlusso(Stream, SF_RTF, False);
end;

procedure TfrxRichView.CaricaTesto(Flusso: TStream);
begin
  Sezione.Enter;
  try
    FMotore.CaricaDaFlusso(Flusso);
  finally
    Sezione.Leave;
  end;
end;

procedure TfrxRichView.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FFlowTo) then
    FFlowTo := nil;
end;

// Come l'originale: con una stampante fisica installata e Wysiwyg vero (predefinito) il testo si
// impagina sul contesto della stampante, altrimenti sullo schermo
function TfrxRichView.UsePrinterCanvas: Boolean;
begin
  Result := frxPrinters.HasPhysicalPrinters and FWysiwyg;
end;

// Disegno del testo su un metafile: rettangolo in twip con i margini GapX e GapY, riferimento la
// stampante o lo schermo, EM_FORMATRANGE con disegno e poi rilascio dell'impaginazione
function TfrxRichView.CreateMetafile: TMetafile;
var
  Range: TFormatRange;
  EMFCanvas: TMetafileCanvas;
  PrinterHandle: TfrHandle;
  aScaleX, aScaleY: Extended;
begin
  Sezione.Enter;
  try
    if UsePrinterCanvas then
      PrinterHandle := frxPrinters.Printer.Canvas.Handle
    else
      PrinterHandle := GetDC(0);
  finally
    Sezione.Leave;
  end;
  FillChar(Range, SizeOf(TFormatRange), 0);

  Range.rc := Rect(Round(GapX * 1440 / 96), Round(GapY * 1440 / 96), Round((Width - GapX) * 1440 / 96), Round(Height * 1440 / 96));
  Range.rcPage := Range.rc;

  Result := TMetafile.Create;
  Sezione.Enter;
  try
    GetDisplayScale(PrinterHandle, UsePrinterCanvas, aScaleX, aScaleY);
  finally
    Sezione.Leave;
  end;
  Result.Width := Round(Width * aScaleX);
  Result.Height := Round(Height * aScaleY);
  Sezione.Enter;
  EMFCanvas := TMetafileCanvas.Create(Result, PrinterHandle);
  EMFCanvas.Lock;
  try
    Range.hdc := EMFCanvas.Handle;
    Range.hdcTarget := Range.hdc;
    Range.chrg.cpMax := -1;
    Range.chrg.cpMin := 0;
    FMotore.Invia(EM_FORMATRANGE, 1, LPARAM(@Range));

    if not UsePrinterCanvas then
      ReleaseDC(0, PrinterHandle);

    FMotore.LiberaImpaginazione;
  finally
    EMFCanvas.Unlock;
    EMFCanvas.Free;
    Sezione.Leave;
  end;
end;

procedure TfrxRichView.Draw(Canvas: TCanvas; ScaleX, ScaleY, OffsetX, OffsetY: Extended);
var
  EMF: TMetafile;
begin
  if Height < 0 then
    Height := Height * (-1);
  BeginDraw(Canvas, ScaleX, ScaleY, OffsetX, OffsetY);
  DrawBackground;
  EMF := CreateMetafile;
  try
    Canvas.StretchDraw(Rect(FX, FY, FX1, FY1), EMF);
  finally
    EMF.Free;
  end;

  if not FObjAsMetafile then
  begin
    DrawFrameEdges;
    DrawFrame;
  end;
end;

// Prima della stampa di una banda si conserva il testo, dopo la stampa si rimette: la stampa
// (GetData, DrawPart) lo cambia, e l'oggetto si ristampa per la banda successiva
procedure TfrxRichView.BeforePrint;
begin
  inherited;
  FTempStream.Position := 0;
  Sezione.Enter;
  try
    FMotore.SalvaInFlusso(FTempStream, SF_RTF, False);
  finally
    Sezione.Leave;
  end;
end;

procedure TfrxRichView.AfterPrint;
begin
  FTempStream.Position := 0;
  Sezione.Enter;
  try
    FMotore.CaricaDaFlusso(FTempStream);
  finally
    Sezione.Leave;
  end;
  inherited;
end;

// Valore dell'oggetto: dal file collegato (FileLink) o dal campo del dataset (DataField), poi le
// espressioni [..] e il testo che prosegue in un altro oggetto (FlowTo)
procedure TfrxRichView.GetData;
var
  ss: TStringStream;
  NomeFile: string;
  FlussoFile: TFileStream;
begin
  inherited;
  if FFileLink <> '' then
  begin
    NomeFile := FFileLink;
    if Pos('[', NomeFile) <> 0 then
      ExpandVariables(NomeFile);
    // L'originale usa Lines.LoadFromFile: per un .rtf o un .txt equivale a caricare il flusso
    if FileExists(NomeFile) then
    begin
      FlussoFile := TFileStream.Create(NomeFile, fmOpenRead or fmShareDenyWrite);
      try
        CaricaTesto(FlussoFile);
      finally
        FlussoFile.Free;
      end;
    end;
  end
  else if IsDataField then
  begin
    // Come l'originale: un campo blob si copia cosi' com'e', un campo testo passa da VarToStr e da
    // TStringStream con la codifica predefinita (ANSI), che per un RTF e' quella giusta
    if DataSet.IsBlobField(DataField) then
    begin
      ss := TStringStream.Create('');
      DataSet.AssignBlobTo(DataField, ss);
    end
    else
      ss := TStringStream.Create(VarToStr(DataSet.Value[DataField]));
    try
      ss.Position := 0;
      CaricaTesto(ss);
    finally
      ss.Free;
    end;
  end;

  if FAllowExpressions then
    SostituisciEspressioni;

  if FFlowTo <> nil then
  begin
    InitPart;
    DrawPart;
    FTempStream1.Position := 0;
    FFlowTo.CaricaTesto(FTempStream1);
    FFlowTo.AllowExpressions := False;
  end;
end;

// Espressioni [..] nel testo, ramo di FastReport per Windows 8 e successivi (IsWin8 e IsWin10 veri):
// ogni espressione si cerca nel controllo con EM_FINDTEXTEX, si calcola con Report.Calc e si
// sostituisce con EM_SETTEXTEX sulla selezione. Un valore che comincia con {\rtf o {urtf si
// inserisce come RTF. Il ramo "senza ricerca" dei Windows precedenti non si rifa'.
procedure TfrxRichView.SostituisciEspressioni;
const
  RTFHeader = '{\rtf';
  URTFHeader = '{urtf';
type
  TImpostaTesto = record
    flags: DWORD;
    codepage: UINT;
  end;
var
  i, j, sLen: Integer;
  s1, s2, dc1, dc2: string;
  SetText: TImpostaTesto;
  AnsiStr: AnsiString;

  // Numero di CR e LF fra i primi Pos caratteri: WM_GETTEXT da' gli a capo come CR LF, le posizioni
  // del motore li contano come uno
  function GetSpecial(const s: string; Pos: Integer): Integer;
  var
    k: Integer;
  begin
    Result := 0;
    for k := 1 to Min(Pos, Length(s)) do
      if CharInSet(s[k], [#10, #13]) then
        Inc(Result);
  end;

  // Cerca un'espressione anche spezzata su piu' righe (EM_FINDTEXTEX non trova un testo con a capo):
  // pezzo per pezzo, poi seleziona dall'inizio del primo alla fine dell'ultimo
  function SearchForText(const s: string; StartPos: Integer): Boolean;
  var
    k, sPos, Lunghezza, SelStart, SelEnd: Integer;
    sText: string;
    Sel: TCharRange;
  begin
    Lunghezza := Length(s);
    SelStart := -1;
    sPos := 1;
    for k := 1 to Lunghezza do
      if CharInSet(s[k], [#10, #13]) then
      begin
        if (sPos = k) and (k <> 2) then
        begin
          sPos := k + 1;
          Continue;
        end;
        sText := Copy(s, sPos, k - sPos);
        Result := FMotore.CercaTesto(sText, StartPos - 1 - GetSpecial(FMotore.Testo, StartPos) div 2) > 0;
        if not Result then
          Exit;
        Sel := FMotore.Selezione;
        if sPos = 1 then
          SelStart := Sel.cpMin;
        Inc(StartPos, Sel.cpMax - Sel.cpMin);
        sPos := k + 1;
      end;
    if SelStart = -1 then
      Result := FMotore.CercaTesto(s, StartPos - 1 - GetSpecial(FMotore.Testo, StartPos) div 2) >= 0
    else
    begin
      Result := FMotore.CercaTesto(Copy(s, sPos, Length(s) - (sPos - 1)), StartPos - 1 - GetSpecial(FMotore.Testo, StartPos) div 2) > 0;
      Sel := FMotore.Selezione;
      SelEnd := Sel.cpMax;
      FMotore.ImpostaSelezione(SelStart, SelEnd);
    end;
  end;

begin
  dc1 := FExpressionDelimiters;
  dc2 := Copy(dc1, Pos(',', dc1) + 1, 255);
  dc1 := Copy(dc1, 1, Pos(',', dc1) - 1);
  // Caso di gran lunga piu' frequente: nessun delimitatore nel testo, niente da fare
  i := Pos(dc1, FMotore.Testo);
  while i > 0 do
  begin
    s1 := frxGetBrackedVariableW(FMotore.Testo, dc1, dc2, i, j);
    if not SearchForText(dc1 + s1 + dc2, i) then
      raise Exception.Create('Could not search for expression in RichText.');

    s2 := VarToStr(Report.Calc(s1));
    i := i + Length(s2);

    SetText.flags := ST_SELECTION_;
    SetText.codepage := 1200;
    if (Copy(s2, 1, 5) = RTFHeader) or (Copy(s2, 1, 6) = URTFHeader) then
    begin
      // Valore RTF: FastReport lo passa come AnsiString (il motore riconosce l'intestazione RTF)
      AnsiStr := AnsiString(s2);
      sLen := FMotore.Invia(EM_SETTEXTEX_, WPARAM(@SetText), LPARAM(PAnsiChar(AnsiStr)));
      i := i - (Length(s2) - sLen);
      // Rimedio di FastReport alla riga vuota lasciata dall'inserimento di un RTF
      FMotore.ImpostaInizioSelezione(FMotore.InizioSelezione + FMotore.LunghezzaSelezione - 1);
      FMotore.ImpostaLunghezzaSelezione(1);
      if FMotore.TestoSelezionato = #13 then
        FMotore.SostituisciSelezione('');
    end
    else
    begin
      FMotore.Invia(EM_SETTEXTEX_, WPARAM(@SetText), LPARAM(PChar(s2)));
      if FMotore.LunghezzaSelezione > 0 then
      begin
        FMotore.ImpostaInizioSelezione(FMotore.InizioSelezione + FMotore.LunghezzaSelezione - 1);
        FMotore.ImpostaLunghezzaSelezione(1);
        if FMotore.TestoSelezionato = #13 then
          FMotore.SostituisciSelezione('');
      end;
    end;
    i := PosEx(dc1, FMotore.Testo, i);
  end;
end;

// Altezza del testo alla larghezza dell'oggetto: EM_FORMATRANGE senza disegno su una pagina
// altissima, ripetuto finche' tutto il testo e' impaginato (testi con salti pagina \page)
function TfrxRichView.CalcHeight: Extended;
var
  Range: TFormatRange;
  chrgRange: TCharRange;
  rcBottom: Integer;
begin
  FillChar(Range, SizeOf(TFormatRange), 0);
  Result := 0;
  Sezione.Enter;
  try
    Range.rc := Rect(0, 0, Round((Width - GapX * 2) * 1440 / 96), Round(1000000 * 1440.0 / 96));
    Range.rcPage := Range.rc;

    if UsePrinterCanvas then
      Range.hdc := frxPrinters.Printer.Canvas.Handle
    else
      Range.hdc := GetDC(0);
    Range.hdcTarget := Range.hdc;
    chrgRange.cpMax := FMotore.LunghezzaTesto;

    Range.chrg.cpMax := -1;
    Range.chrg.cpMin := 0;
    rcBottom := 0;
    repeat
      Range.rc := Range.rcPage;
      Range.chrg.cpMin := FMotore.Invia(EM_FORMATRANGE, 0, LPARAM(@Range));
      rcBottom := rcBottom + Range.rc.Bottom;
    until Range.chrg.cpMin >= chrgRange.cpMax;

    if chrgRange.cpMax = 0 then
      Result := 0
    else
      Result := Result + Round(rcBottom / (1440.0 / 96)) + GetLastParagraphCorrection;

    if not UsePrinterCanvas then
      ReleaseDC(0, Range.hdc);
    FMotore.LiberaImpaginazione;
  finally
    Sezione.Leave;
  end;
end;

// Divisione del testo fra pagine (AllowSplit della banda): quanto testo sta nell'altezza rimasta,
// il resto si conserva in FTempStream1 per la parte successiva. Traduzione riga per riga
// dell'originale, compresi i suoi rimedi (paragrafo spezzato, ultima riga nascosta).
function TfrxRichView.DrawPart: Extended;

  function GetSelecteableRange(AMin, AMax: Integer): Integer;
  begin
    FMotore.ImpostaSelezione(AMin, AMax);
    Result := FMotore.Selezione.cpMin;
  end;

  function IsSelecteableRange(AMin, AMax: Integer; ARangeDelta: Integer): Boolean;
  begin
    Result := not ((frTwipsToPixel(ARangeDelta) < 0) and (FMotore.RigaDelCarattere(AMin - 1) < 0)) and
      ((AMin = 0) or (GetSelecteableRange(AMin, AMax) > 0));
  end;

  function GetUnbreakablePart(ADC: HDC; ALastChar: Integer; const APageRect: TRect; AMultiplier: Integer): Integer;
  var
    LMin: Integer;
    LLine: Integer;
    LPageRect: TRect;
  begin
    LMin := 0;
    LLine := FMotore.RigaDelCarattere(ALastChar - 1);
    while LMin = 0 do
    begin
      LMin := FMotore.InizioRiga(LLine);
      if LMin >= 0 then
        LMin := GetSelecteableRange(LMin, -1);
      Inc(LLine);
    end;
    LPageRect := APageRect;
    LPageRect.Bottom := LPageRect.Bottom * AMultiplier;
    Result := FMotore.IntervalloImpaginato(ADC, LPageRect, 0, LMin, LPageRect);
  end;

  function GetBreakablePart(ADC: HDC; ALastChar: Integer; const APageRect: TRect; var AFitRect: TRect): Integer;
  var
    LLine: Integer;
    LMin: Integer;
  begin
    LLine := FMotore.RigaDelCarattere(ALastChar - 1) - 1;
    repeat
      AFitRect := APageRect;
      LMin := FMotore.InizioRiga(LLine);
      Result := FMotore.IntervalloImpaginato(ADC, APageRect, 0, LMin, AFitRect);
      Dec(LLine);
    until (APageRect.Bottom - AFitRect.Bottom >= 0) or (LLine < 0);
  end;

var
  LLastChar: Integer;
  LPageRect: TRect;
  LFitRect: TRect;
  LDC: HDC;
  Valori: TParaFormat2;
  Corrente: TParaFormat2;
begin
  // il testo non ci sta
  if Round(Height - GapY * 2) <= 0 then
  begin
    Result := Height;
    FHasNextDataPart := True;
    Exit;
  end;
  Sezione.Enter;
  try
    // parte di testo rimasta dalla volta precedente
    FTempStream1.Position := 0;
    FMotore.CaricaDaFlusso(FTempStream1);
    if FParaBreak then
    begin
      // Paragraph.FirstIndent := FirstIndent + LeftIndent; Paragraph.LeftIndent := 0
      Corrente := FMotore.Paragrafo;
      FillChar(Valori, SizeOf(Valori), 0);
      Valori.dxStartIndent := ((Corrente.dxStartIndent div 20) + (Corrente.dxOffset div 20)) * 20;
      FMotore.ImpostaParagrafo(PFM_STARTINDENT, Valori);
      FillChar(Valori, SizeOf(Valori), 0);
      Valori.dxOffset := 0;
      FMotore.ImpostaParagrafo(PFM_OFFSET, Valori);
    end;

    LPageRect := frPixelRectToTwips(frxRect(0, 0, Width - GapX * 2, Height - GapY * 2));
    LFitRect := LPageRect;
    if UsePrinterCanvas then
      LDC := frxPrinters.Printer.Canvas.Handle
    else
      LDC := GetDC(0);

    // ultimo carattere visibile
    FMotore.Invia(EM_SETSEL, WPARAM(0), LPARAM(-1));

    LLastChar := FMotore.IntervalloImpaginato(LDC, LPageRect, 0, -1, LFitRect);
    if not IsSelecteableRange(LLastChar, -1, LPageRect.Bottom - LFitRect.Bottom) then
    begin
      LLastChar := GetUnbreakablePart(LDC, LLastChar, LPageRect, 10);
      LFitRect := LPageRect;
    end
    else if frTwipsToPixel(LPageRect.Bottom - LFitRect.Bottom) < 0 then
      LLastChar := GetBreakablePart(LDC, LLastChar, LPageRect, LFitRect);

    Result := frTwipsToPixel(LPageRect.Bottom - LFitRect.Bottom);

    if not UsePrinterCanvas then
      ReleaseDC(0, LDC);

    FMotore.LiberaImpaginazione;

    // il testo non ci sta
    try
      if Result < 0 then
      begin
        Result := Height;
        if FLastChar = LLastChar then
        begin
          FHasNextDataPart := False;
          FStopSplit := True;
        end;
        Exit;
      end;
    finally
      FLastChar := LLastChar;
    end;

    // il testo che esce dall'altezza va nel flusso di appoggio, per la parte successiva
    try
      if LLastChar > 1 then
      begin
        FMotore.ImpostaInizioSelezione(LLastChar - 1);
        FMotore.ImpostaLunghezzaSelezione(1);
        FParaBreak := (FMotore.TestoSelezionato <> #13) and (FMotore.Paragrafo.wNumbering = 0);
      end;

      FMotore.ImpostaSelezione(LLastChar, -1);

      if (FMotore.LunghezzaSelezione < 1) and ((FSaveHeight - (Height - Result)) < 1) then
      begin
        // finito: parte vuota e altezza piena raggiunta
        FLastShiftAmount := (Height - Result) - FSaveHeight;
        if Abs(FLastShiftAmount) <= FR_EPSILON then
          FLastShiftAmount := 0;
        Result := 0;
        FHasNextDataPart := False;
        FStopSplit := True;
      end
      else
      begin
        FHasNextDataPart := ((FSaveHeight - (Height - Result) - GetLastParagraphCorrection) > 1) and (FSaveHeight > Height);
        // le parti vuote allungate all'altezza massima non si correggono
        if FMotore.LunghezzaSelezione < 1 then
          Result := 0;
      end;

      FIsFirstPart := False;
      FTempStream1.Clear;
      if FHasNextDataPart then
        FMotore.SalvaInFlusso(FTempStream1, SF_RTF, True);
      FMotore.SostituisciSelezione('');
    finally
      // rimedio di FastReport all'ultima riga che sparisce
      FillChar(Valori, SizeOf(Valori), 0);
      FMotore.ImpostaParagrafo(PFM_SPACEAFTER, Valori);
      FMotore.ImpostaParagrafo(PFM_SPACEBEFORE, Valori);
      FMotore.Invia(EM_SETSEL, WPARAM(-1), LPARAM(-1));
    end;
  finally
    Sezione.Leave;
  end;
end;

procedure TfrxRichView.InitPart;
begin
  FTempStream1.Clear;
  Sezione.Enter;
  try
    FMotore.SalvaInFlusso(FTempStream1, SF_RTF, False);
  finally
    Sezione.Leave;
  end;
  FParaBreak := False;
  FHasNextDataPart := True;
  FStopSplit := False;
  FLastChar := 0;
  FIsFirstPart := True;
  FLastShiftAmount := 0;
end;

// Testo dell'oggetto per gli esportatori: testo semplice (PlainText) o RTF, letto come byte ANSI
function TfrxRichView.GetComponentText: string;
var
  Flusso: TMemoryStream;
  Testo: AnsiString;
begin
  Flusso := TMemoryStream.Create;
  try
    if PlainText then
      FMotore.SalvaInFlusso(Flusso, SF_TEXT, False)
    else
      FMotore.SalvaInFlusso(Flusso, SF_RTF, False);
    SetLength(Testo, Flusso.Size);
    if Flusso.Size > 0 then
    begin
      Flusso.Position := 0;
      Flusso.Read(Testo[1], Flusso.Size);
    end;
    Result := string(Testo);
  finally
    Flusso.Free;
  end;
end;

function TfrxRichView.HasNextDataPart(aFreeSpace: Extended): Boolean;
begin
  Result := FHasNextDataPart and (StretchMode <> smDontStretch) or
    (inherited HasNextDataPart(aFreeSpace) and not FStopSplit);
end;

// Nel PDF il testo passa dal metafile convertito in testo vero quando AllowVectorExport e' acceso
function TfrxRichView.IsEMFExportable: Boolean;
begin
  Result := AllowVectorExport;
end;

{ TModuloRttiTestoRicco }

// Come frxRichRTTI, senza la proprieta' RichEdit e senza la classe TrxRichEdit
constructor TModuloRttiTestoRicco.Create(AScript: TfsScript);
begin
  inherited Create(AScript);
  AScript.AddClass(TfrxRichView, 'TfrxView');
end;

// ---------------------------------------------------------------------------
// Attivazione: sostituzione della registrazione di frxRich.TfrxRichView in tre posti
//   1. Classes.RegisterClass: il caricamento dei .fr3 (frxXMLSerializer) usa Classes.FindClass col
//      nome dell'elemento, quindi trova la classe registrata per ultima con quel nome;
//   2. frxObjects: l'elenco degli oggetti di FastReport (designer, ricerche per classe);
//   3. FastScript: il modulo RTTI di frxRichRTTI (applicato agli script creati dopo) e, se lo script
//      globale esiste gia', la voce "TfrxRichView" gia' scritta dentro di lui.
// La unit non usa frxRich: la classe originale si ritrova per nome, cosi' funziona anche in un
// programma che non la contiene.
// ---------------------------------------------------------------------------

procedure AttivaTestoRiccoSenzaFinestra;
var
  Moduli: TList;
  Indice: Integer;
  Voce: TfsCustomVariable;
  AggiuntoDaPrecedente: TObject;
begin
  Sezione.Enter;
  try
    if Attivo then
      Exit;
    // Prima il motore: se Msftedit.dll non va, l'eccezione esce qui e non si e' toccato niente
    InizializzaMotore;
    TMotoreTestoRicco.Create.Free;

    // 1 e 2: via la classe originale, dentro la nostra con lo stesso nome
    ClasseOriginale := GetClass('TfrxRichView');
    if ClasseOriginale = TfrxRichView then
      ClasseOriginale := nil;
    if ClasseOriginale <> nil then
    begin
      frxObjects.UnRegister(TfrxComponentClass(ClasseOriginale));
      UnRegisterClass(ClasseOriginale);
    end;
    frxObjects.RegisterObject1(TfrxRichView, nil, '', '', 0, 26);

    // 3a: il modulo RTTI di frxRichRTTI (classe dichiarata nella sua implementation: si riconosce
    // dal nome della unit) lascia il posto al nostro
    ModuloRttiOriginale := nil;
    Moduli := fsRTTIModules;
    for Indice := Moduli.Count - 1 downto 0 do
      if SameText(TClass(Moduli[Indice]).UnitName, 'frxRichRTTI') then
      begin
        ModuloRttiOriginale := Moduli[Indice];
        Moduli.Delete(Indice);
      end;
    Moduli.Add(TModuloRttiTestoRicco);

    // 3b: lo script globale applica i moduli una volta sola, alla creazione. Se esiste gia', la
    // voce della classe originale si sostituisce a mano (AddClass non sovrascrive un nome esistente)
    VoceScriptOriginale := nil;
    if fsIsGlobalUnitExist then
    begin
      Voce := fsGlobalUnit.Find('TfrxRichView');
      if Voce <> nil then
      begin
        VoceScriptOriginale := Voce;
        fsGlobalUnit.Remove(Voce);
      end;
      // Voce "da non cancellare", come quelle che lo script globale scrive coi moduli RTTI
      AggiuntoDaPrecedente := fsGlobalUnit.AddedBy;
      fsGlobalUnit.AddedBy := TObject(1);
      try
        fsGlobalUnit.AddClass(TfrxRichView, 'TfrxView');
      finally
        fsGlobalUnit.AddedBy := AggiuntoDaPrecedente;
      end;
    end;

    Attivo := True;
  finally
    Sezione.Leave;
  end;
end;

procedure DisattivaTestoRiccoSenzaFinestra;
var
  Moduli: TList;
  Voce: TfsCustomVariable;
begin
  Sezione.Enter;
  try
    if not Attivo then
      Exit;
    frxObjects.UnRegister(TfrxRichView);
    UnRegisterClass(TfrxRichView);
    if ClasseOriginale <> nil then
      frxObjects.RegisterObject1(TfrxComponentClass(ClasseOriginale), nil, '', '', 0, 26);

    Moduli := fsRTTIModules;
    Moduli.Remove(TModuloRttiTestoRicco);
    if ModuloRttiOriginale <> nil then
      Moduli.Add(ModuloRttiOriginale);

    if fsIsGlobalUnitExist then
    begin
      Voce := fsGlobalUnit.Find('TfrxRichView');
      if (Voce <> nil) and (Voce <> VoceScriptOriginale) then
      begin
        fsGlobalUnit.Remove(Voce);
        Voce.Free;
      end;
      if (VoceScriptOriginale <> nil) and (fsGlobalUnit.Find('TfrxRichView') = nil) then
        fsGlobalUnit.Add('TfrxRichView', VoceScriptOriginale);
    end;

    ClasseOriginale := nil;
    ModuloRttiOriginale := nil;
    VoceScriptOriginale := nil;
    Attivo := False;
  finally
    Sezione.Leave;
  end;
end;

function TestoRiccoSenzaFinestraAttivo: Boolean;
begin
  Result := Attivo;
end;

initialization
  Sezione := TCriticalSection.Create;

finalization
  // Il modulo RTTI si toglie dall'elenco: FastScript lo istanzierebbe dopo la fine della unit
  if (fsRTTIModules <> nil) then
    fsRTTIModules.Remove(TModuloRttiTestoRicco);
  FreeAndNil(Sezione);
  // Msftedit.dll e gli adattatori restano fino alla fine del processo: altri oggetti potrebbero
  // ancora usarli durante le finalization delle unit successive

end.
