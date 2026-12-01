// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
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
// Il pannello si abbona da sé agli avvisi della sessione (Subscribe): il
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
  zFb.GridServerFilter,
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
    FOnExecutionEnd: TNotifyEvent;
    // vero dopo un salvataggio o una cancellazione nella scheda Dati non
    // ancora confermati né annullati da questo pannello (rilascio 041)
    FPendingChanges: Boolean;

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
    // transazione di lettura propria della SELECT singola (rilascio 040):
    // si chiude prima di ogni esecuzione, senza toccare quella della sessione
    FDataTransaction: TFDTransaction;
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
    procedure TreeEnter(Sender: TObject);
    // la struttura rifatta subito se il testo è cambiato dall'ultima volta
    // (rilascio 042)
    procedure EnsureStructure;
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

    // SELECT singola modificabile (rilascio 040): la tabella, se la SELECT ne
    // legge una sola senza join, raggruppamenti né unioni
    procedure DataSetAfterOpen(DataSet: TDataSet);
    procedure DataSetAfterChange(DataSet: TDataSet);
    // filtro e ordinamento della scheda Dati sul server chiedono qui prima di
    // rileggere (rilascio 043): con Annulla non cambiano
    procedure FilterReloadQuery(Sender: TObject; var Allowed: Boolean);
    // oggetti toccati dalle istruzioni DDL dello script, riletti nel modello
    // della sessione perché l'albero degli oggetti li veda (rilascio 040)
    procedure ReloadChangedObjects(const Text: string);
    // Modifica (2026-11-17, rilascio 043): letture aperte. Prima di un DDL le
    // altre finestre della sessione chiudono la lettura dell'oggetto
    // (TzFbSession.ReleaseData); il pannello, iscritto alla sessione, chiude
    // la sua quando il DDL lo chiede un'altra finestra
    function ReleaseDataForDdl(const Text: string): Boolean;
    function ReleaseDataQuery(const ObjectType, ObjectName, Reason: string): Boolean;
    procedure CloseData;

    procedure ReadPlanAndStatistics;
    procedure ShowStatistics(const PageReads, PageWrites, PageFetches, PageMarks, SequentialReads, IndexedReads: Int64; const Available: Boolean);

    function GetResultsHeight: Integer;
    procedure SetResultsHeight(const Value: Integer);
    function GetStructureWidth: Integer;
    procedure SetStructureWidth(const Value: Integer);
    function GetStructureVisible: Boolean;
    procedure SetStructureVisible(const Value: Boolean);
    function GetResultCount: Integer;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // F9 dell'editor: la selezione se c'è, altrimenti tutto il testo
    procedure Execute;

    // Rilegge piano e statistiche dell'ultima istruzione e mostra il piano
    procedure ReadPlan;

    procedure SetSQL(const SQL: string; const ExecuteNow: Boolean = False);
    procedure GoToLine(const Line: Integer);

    // Il testo da eseguire: la selezione se c'è, altrimenti tutto.
    // StartLine è la riga dell'editor da cui comincia.
    function TextToExecute(out StartLine: Integer; out SelectionOnly: Boolean): string;

    // Ricostruisce subito l'albero della struttura
    procedure RefreshStructure;

    // Modifica (2026-11-17, rilascio 041): le modifiche della scheda Dati
    // restano in sospeso nella transazione di scrittura della sessione
    // finché l'ospite non le conferma o le annulla. Confermare e annullare
    // valgono per tutta la transazione della sessione, anche per le modifiche
    // fatte in altre finestre; DiscardChanges rilegge la scheda Dati, che
    // mostrerebbe ancora i valori scritti
    procedure ConfirmChanges;
    procedure DiscardChanges;

    // Modifica (2026-11-17, rilascio 042): con modifiche della scheda Dati in
    // sospeso (o una riga in modifica) chiede se confermarle o annullarle
    // prima di un'esecuzione, che rilegge sulla transazione del pannello e
    // mostrerebbe i valori già confermati. Falso se l'utente sceglie di non
    // eseguire; vero senza domanda se non c'è niente in sospeso
    function ResolvePendingChanges: Boolean;
    function HasPendingChanges: Boolean;

    property Session: TzFbSession read FSession write SetSession;
    property Editor: TFrameEditor_Sql read FEditor;
    property Links: TzFbSqlLinks read FLinks;
    property Tree: TcxTreeList read FTree;
    property Pages: TcxPageControl read FPages;
    // cursore della SELECT singola (scheda Dati)
    property DataSet: TzFbDataSet read FDataSet;
    property Executing: Boolean read FExecuting;
    // salvataggi o cancellazioni della scheda Dati non ancora confermati
    property PendingChanges: Boolean read FPendingChanges;
    property State: TzFbScriptPanelState read FState;
    property ResultCount: Integer read GetResultCount;
    property ResultsHeight: Integer read GetResultsHeight write SetResultsHeight;
    property StructureWidth: Integer read GetStructureWidth write SetStructureWidth;
    // Albero della struttura a lato dell'editor, con il suo divisore:
    // l'ospite lo mostra o lo nasconde (in zFbExpert un pulsante a stato)
    property StructureVisible: Boolean read GetStructureVisible write SetStructureVisible;
    property OnExecuted: TNotifyEvent read FOnExecuted write FOnExecuted;
    // all'avvio di uno script, prima della prima istruzione
    property OnExecutionStart: TNotifyEvent read FOnExecutionStart write FOnExecutionStart;
    // a script finito, riuscito o no, prima dell'esito (rilascio 041): durante
    // lo script gli aggiornamenti delle azioni non girano, e l'ospite spegne
    // qui il comando di interruzione acceso da OnExecutionStart
    property OnExecutionEnd: TNotifyEvent read FOnExecutionEnd write FOnExecutionEnd;
  end;

implementation

uses
  Winapi.Windows,
  System.Diagnostics,
  System.UITypes,
  System.StrUtils,
  System.Variants,
  System.Actions,
  Vcl.ActnList,
  Vcl.Dialogs,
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
  zMsg,
  zFb.SqlNames,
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
  // lettura è l'ultima preparata sulla connessione.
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
// Lettura delle parole di un'istruzione (rilascio 040)
// ---------------------------------------------------------------------------

type
  // una parola dell'istruzione: identificatore, parola chiave o segno; Quoted
  // per un identificatore fra virgolette, Depth le parentesi che la
  // contengono
  TzFbSqlWord = record
    Text: string;
    Quoted: Boolean;
    Depth: Integer;
  end;

  TzFbSqlWords = TArray<TzFbSqlWord>;

function IsWordChar(Character: Char): Boolean;
begin
  Result := CharInSet(Character, ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '_', '$']) or (Character > #127);
end;

// Le prime Maximum parole: commenti e spazi saltati, stringhe ridotte a un
// apice, identificatori fra virgolette senza le virgolette (Quoted vero),
// ogni segno una parola a sé.
function ReadSqlWords(const Sql: string; Maximum: Integer): TzFbSqlWords;
var
  Words: TList<TzFbSqlWord>;
  Position, Size, Start, Depth: Integer;
  Word: TzFbSqlWord;
begin
  Words := TList<TzFbSqlWord>.Create;
  try
    Size := Length(Sql);
    Position := 1;
    Depth := 0;

    while (Position <= Size) and (Words.Count < Maximum) do
    begin
      Word.Text := '';
      Word.Quoted := False;
      Word.Depth := Depth;

      if CharInSet(Sql[Position], [' ', #9, #10, #13, #12]) then
      begin
        Inc(Position);
        Continue;
      end
      else if (Sql[Position] = '-') and (Position < Size) and (Sql[Position + 1] = '-') then
      begin
        while (Position <= Size) and not CharInSet(Sql[Position], [#10, #13]) do
          Inc(Position);

        Continue;
      end
      else if (Sql[Position] = '/') and (Position < Size) and (Sql[Position + 1] = '*') then
      begin
        Inc(Position, 2);

        while (Position < Size) and not((Sql[Position] = '*') and (Sql[Position + 1] = '/')) do
          Inc(Position);

        Inc(Position, 2);
        Continue;
      end
      else if CharInSet(Sql[Position], ['''', '"']) then
      begin
        Word.Quoted := Sql[Position] = '"';
        Start := Position;
        Inc(Position);

        while Position <= Size do
        begin
          if Sql[Position] = Sql[Start] then
          begin
            if (Position < Size) and (Sql[Position + 1] = Sql[Start]) then
            begin
              if Word.Quoted then
                Word.Text := Word.Text + '"';

              Inc(Position, 2);
              Continue;
            end;

            Break;
          end;

          if Word.Quoted then
            Word.Text := Word.Text + Sql[Position];

          Inc(Position);
        end;

        Inc(Position);

        if not Word.Quoted then
          Word.Text := '''';
      end
      else if IsWordChar(Sql[Position]) then
      begin
        Start := Position;

        while (Position <= Size) and IsWordChar(Sql[Position]) do
          Inc(Position);

        Word.Text := Copy(Sql, Start, Position - Start);
      end
      else
      begin
        Word.Text := Sql[Position];
        Inc(Position);

        if Word.Text = '(' then
          Inc(Depth)
        else if Word.Text = ')' then
        begin
          Dec(Depth);
          Word.Depth := Depth;
        end;
      end;

      Words.Add(Word);
    end;

    Result := Words.ToArray;
  finally
    FreeAndNil(Words);
  end;
end;

function WordAt(const Words: TzFbSqlWords; Index: Integer): string;
begin
  if (Index >= 0) and (Index < Length(Words)) and not Words[Index].Quoted then
    Result := UpperCase(Words[Index].Text)
  else
    Result := '';
end;

// Nome dell'oggetto come lo conosce Firebird: fra virgolette com'è scritto,
// senza in maiuscolo.
function ObjectNameAt(const Words: TzFbSqlWords; Index: Integer): string;
begin
  Result := '';

  if (Index < 0) or (Index >= Length(Words)) then
    Exit;

  if Words[Index].Quoted then
    Result := Words[Index].Text
  else if IsWordChar(Words[Index].Text[1]) then
    Result := UpperCase(Words[Index].Text);
end;

function IsOneOf(const Word: string; const Values: array of string): Boolean;
var
  Value: string;
begin
  Result := False;

  for Value in Values do
    if Word = Value then
      Exit(True);
end;

// La tabella di una SELECT che ne legge una sola: niente join, niente
// tabelle separate da virgola, niente DISTINCT, GROUP BY, HAVING, UNION né
// CTE (WITH), e una tabella e non una procedura (nome seguito da
// parentesi). Vuoto negli altri casi, che restano in sola lettura.
// WithoutClauses è vero se dopo la tabella non c'è altro (nessuna WHERE,
// ORDER BY, ROWS, PLAN): allora il filtro sul server può aggiungere WHERE e
// ORDER BY in coda.
function EditableTable(const Sql: string; out WithoutClauses: Boolean): string;
const
  // parole che dopo la tabella chiudono la FROM
  Clauses: array [0 .. 7] of string = ('WHERE', 'ORDER', 'PLAN', 'ROWS', 'FOR', 'OFFSET', 'FETCH', 'WITH');
var
  Words: TzFbSqlWords;
  Index, FromIndex, Next: Integer;
  Word: string;
begin
  Result := '';
  WithoutClauses := False;

  Words := ReadSqlWords(Sql, MaxInt);

  if WordAt(Words, 0) <> 'SELECT' then
    Exit;

  if IsOneOf(WordAt(Words, 1), ['DISTINCT']) then
    Exit;

  FromIndex := -1;

  for Index := 1 to Length(Words) - 1 do
  begin
    if Words[Index].Depth > 0 then
      Continue;

    Word := WordAt(Words, Index);

    if IsOneOf(Word, ['UNION', 'GROUP', 'HAVING', 'JOIN', 'WINDOW', 'INTERSECT', 'EXCEPT']) then
      Exit;

    if (Word = 'FROM') and (FromIndex < 0) then
      FromIndex := Index;
  end;

  if FromIndex < 0 then
    Exit;

  Next := FromIndex + 1;
  Result := ObjectNameAt(Words, Next);

  if Result = '' then
    Exit;

  Inc(Next);

  // procedura selezionabile o tabella derivata
  if (Next < Length(Words)) and (Words[Next].Text = '(') and not Words[Next].Quoted then
    Exit('');

  // alias, con o senza AS
  if WordAt(Words, Next) = 'AS' then
    Inc(Next, 2)
  else if (Next < Length(Words)) and (Words[Next].Quoted or (IsWordChar(Words[Next].Text[1]) and not IsOneOf(WordAt(Words, Next), Clauses))) then
    Inc(Next);

  // fine dell'istruzione, punto e virgola compreso
  if (Next >= Length(Words)) or ((Words[Next].Text = ';') and (Next = Length(Words) - 1)) then
  begin
    WithoutClauses := True;
    Exit;
  end;

  // dopo la tabella solo una clausola: una virgola è un'altra tabella
  if not IsOneOf(WordAt(Words, Next), Clauses) then
    Result := '';
end;

// L'oggetto toccato da un'istruzione DDL: falso se non è DDL. ObjectType è
// quello di TzFbSession.ReloadObject; Recognized falso se l'istruzione è DDL
// ma l'oggetto non si sa (DROP INDEX, COMMENT ON PARAMETER, tipi che il
// modello non ha), e allora va riletto il modello intero.
function DdlObject(const Statement: string; out ObjectType, ObjectName: string; out Recognized: Boolean): Boolean;
var
  Words: TzFbSqlWords;
  Action, Kind: string;
  Index: Integer;
begin
  ObjectType := '';
  ObjectName := '';
  Recognized := False;

  Words := ReadSqlWords(Statement, 40);
  Action := WordAt(Words, 0);
  Index := 1;

  if (Action = 'CREATE') and (WordAt(Words, 1) = 'OR') and IsOneOf(WordAt(Words, 2), ['ALTER', 'REPLACE']) then
    Index := 3
  else if Action = 'DECLARE' then
  begin
    // DECLARE EXTERNAL FUNCTION (UDF) e DECLARE FILTER
    if WordAt(Words, 1) = 'EXTERNAL' then
      Index := 2;
  end
  else if Action = 'COMMENT' then
  begin
    if WordAt(Words, 1) <> 'ON' then
      Exit(False);

    Index := 2;
  end
  else if not IsOneOf(Action, ['CREATE', 'ALTER', 'RECREATE', 'DROP']) then
    Exit(False);

  Result := True;

  // prima del tipo: GLOBAL TEMPORARY TABLE, UNIQUE e il verso dell'indice
  while IsOneOf(WordAt(Words, Index), ['GLOBAL', 'TEMPORARY', 'UNIQUE', 'ASC', 'ASCENDING', 'DESC', 'DESCENDING']) do
    Inc(Index);

  Kind := WordAt(Words, Index);
  Inc(Index);

  if (Kind = 'PACKAGE') and (WordAt(Words, Index) = 'BODY') then
    Inc(Index);

  if IsOneOf(Kind, ['TABLE', 'VIEW', 'PROCEDURE', 'FUNCTION', 'DOMAIN', 'PACKAGE', 'TRIGGER', 'EXCEPTION', 'ROLE']) then
    ObjectType := Kind
  else if IsOneOf(Kind, ['SEQUENCE', 'GENERATOR']) then
    ObjectType := 'SEQUENCE'
  else if (Kind = 'COLUMN') and (Action = 'COMMENT') then
    // COMMENT ON COLUMN TABELLA.CAMPO: si rilegge la tabella
    ObjectType := 'TABLE'
  else if (Kind = 'INDEX') and (Action = 'CREATE') then
  begin
    // CREATE INDEX NOME ON TABELLA (...): si rilegge la tabella
    Inc(Index);

    if WordAt(Words, Index) <> 'ON' then
      Exit;

    Inc(Index);
    ObjectType := 'TABLE';
  end
  else if IsOneOf(Kind, ['USER', 'DATABASE', 'MAPPING', 'SHADOW', 'STATISTICS']) then
  begin
    // non stanno nel modello: niente da rileggere
    Exit(False);
  end
  else
    Exit;

  ObjectName := ObjectNameAt(Words, Index);
  Recognized := ObjectName <> '';
end;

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
  // il colore lo dà lo skin a ogni disegno (TreeContentStyle, rilascio 040)
  FStyleLink := FStyles.CreateItem(TcxStyle) as TcxStyle;

  // creata prima dell'editor, così il pannello la libera dopo di lui: il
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
  // toccherebbe l'albero già liberato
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
  FEditor.FormatSQL.Hint := 'Formatta il testo selezionato, o tutto lo script se non c''è selezione';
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
  FTree.OnEnter := TreeEnter;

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
  // Modifica (2026-11-17, rilascio 042): 300 ms invece di 800, e la struttura
  // si rifà comunque subito quando serve (EnsureStructure: fuoco sull'albero,
  // esecuzione). Con 800 ms l'albero restava indietro rispetto al testo
  // appena scritto o incollato
  FStructureTimer.Interval := 300;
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

  // La fascia d'esito sta sopra le schede e resta visibile anche quando è
  // aperto un risultato: senza, con una SELECT a metà script non si capiva
  // se l'esecuzione era finita o si era fermata lì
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
  // più righe con Maiusc/Ctrl e Ctrl+C: copia quelle scelte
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
  // le colonne si adattano già da sole alla larghezza (ColumnAutoWidth)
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
    FSession.UnregisterDataHolder(ReleaseDataQuery);
    FSession.RemoveFreeNotification(Self);
  end;

  FSession := Value;
  FLinks.Session := Value;

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);
    FSession.Subscribe(SessionMetadataChanged);
    FSession.RegisterDataHolder(ReleaseDataQuery);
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
  FDataSet.AfterOpen := DataSetAfterOpen;
  // Modifica (2026-11-17, rilascio 041): TzFbDataSet nasce con AutoCommit
  // vero e confermava la transazione di scrittura dopo ogni Post e Delete
  // (ConfermaAutoCommit): Conferma dell'ospite restava spento e Annulla non
  // annullava niente. Le modifiche restano in sospeso fino a ConfirmChanges
  // o DiscardChanges
  FDataSet.AutoCommit := False;
  FDataSet.AfterPost := DataSetAfterChange;
  FDataSet.AfterDelete := DataSetAfterChange;
  FPendingChanges := False;

  // Modifica (2026-11-17, rilascio 040): la SELECT legge su una transazione
  // sua, di sola lettura, e non su quella di lettura della sessione, che
  // resta aperta per tutto il collegamento: provato sul banco, dopo una
  // SELECT su una tabella il DROP TABLE della stessa dall'editor falliva con
  // "object TABLE ... is in use" finché la transazione che l'aveva letta
  // restava aperta. Questa si conferma prima di ogni esecuzione
  // (PrepareExecution); le modifiche vanno sempre alla transazione di
  // scrittura della sessione (UpdateTransaction), con Conferma e Annulla
  FDataTransaction := TFDTransaction.Create(Self);
  FDataTransaction.Connection := FSession.Database;
  FDataTransaction.Options.Isolation := xiReadCommitted;
  FDataTransaction.Options.ReadOnly := True;
  FDataTransaction.Options.AutoCommit := False;
  FDataSet.Transaction := FDataTransaction;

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
  FreeAndNil(FDataTransaction);
end;

// ---------------------------------------------------------------------------
// Editor
// ---------------------------------------------------------------------------

procedure TzFbScriptPanel.EditorChange(Sender: TObject);
begin
  // un testo cambiato non è più quello che ha dato l'errore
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
    if Showing and FTree.Visible then
      UpdateStructure;
  end
  else if FTree.Visible then
    FStructureTimer.Enabled := True;
end;

procedure TzFbScriptPanel.StructureTimerTimer(Sender: TObject);
begin
  FStructureTimer.Enabled := False;

  // un pannello (o un albero) nascosto resta "sporco" e si aggiorna quando
  // torna in vista
  if Showing and FTree.Visible then
    UpdateStructure;
end;

procedure TzFbScriptPanel.CMShowingChanged(var Message: TMessage);
begin
  inherited;

  if Showing and FStructureDirty and FTree.Visible and not (csDestroying in ComponentState) then
    UpdateStructure;
end;

procedure TzFbScriptPanel.RefreshStructure;
begin
  UpdateStructure;
end;

procedure TzFbScriptPanel.EnsureStructure;
begin
  if FStructureDirty and Showing and FTree.Visible then
    UpdateStructure;
end;

procedure TzFbScriptPanel.TreeEnter(Sender: TObject);
begin
  // chi passa all'albero vuole la struttura del testo di adesso, non quella
  // di prima della pausa del timer
  EnsureStructure;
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
  FStructureTimer.Enabled := False;

  // Un testo che non si riesce a dividere non deve disturbare chi scrive:
  // l'albero resta com'era.
  // Modifica (2026-11-17, rilascio 042): e resta "da rifare" (prima si
  // segnava rifatto anche quando l'analisi falliva): il prossimo cambio o il
  // prossimo EnsureStructure ci riprovano
  try
    Nodes := AnalizzaStruttura(FEditor.SQL);
  except
    Exit;
  end;

  FStructureDirty := False;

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
    // ancora senza figli resta chiuso. Le categorie nascono aperte (è il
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
  LinkColor: TColor;
begin
  if not Assigned(ANode) then
    Exit;

  // le categorie in grassetto, i nomi che il modello riconosce nel colore
  // dei collegamenti
  if ANode.Level = 0 then
    AStyle := FStyleBold
  else if (AColumn = FColumnElement) and NodeTarget(ANode, Target) then
  begin
    // Modifica (2026-11-17, rilascio 040): il colore dei collegamenti dello
    // skin, letto a ogni disegno perché lo skin si cambia a programma aperto;
    // prima era clHotLight fisso, che sugli skin scuri non si legge. Senza
    // colore dello skin quello dei collegamenti dell'editor
    LinkColor := FTree.LookAndFeel.Painter.DefaultHyperlinkTextColor;

    if (LinkColor = clNone) or (LinkColor = clDefault) then
      LinkColor := FLinks.EffectiveLinkColor;

    if FStyleLink.TextColor <> LinkColor then
      FStyleLink.TextColor := LinkColor;

    AStyle := FStyleLink;
  end;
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
    ShowFailure('la sessione non è collegata');
    Exit;
  end;

  Text := TextToExecute(StartLine, SelectionOnly);

  if Trim(Text) = '' then
    Exit;

  // la SELECT o lo script chiudono il cursore della scheda Dati e lo
  // rileggono sulla transazione del pannello (rilascio 042)
  if not ResolvePendingChanges then
    Exit;

  // Modifica (2026-11-17, rilascio 043): DROP TABLE falliva con "object in
  // use" se un'altra finestra aveva i dati della tabella caricati (la sua
  // transazione di lettura era aperta). Prima del DDL le finestre che ne
  // tengono i dati chiudono la lettura; con modifiche in sospeso chiedono, e
  // Annulla ferma l'esecuzione
  if not ReleaseDataForDdl(Text) then
  begin
    ShowFailure('annullato: una finestra tiene dati con modifiche non confermate');
    Exit;
  end;

  // la struttura descrive il testo che si esegue (rilascio 042)
  EnsureStructure;

  FEditor.ClearLog;
  FPlanMemo.Lines.Clear;
  FStatisticsMemo.Lines.Clear;

  // IsSelect del frame guarda solo la prima parola: uno script che comincia
  // con una SELECT finirebbe intero sul cursore. La SELECT singola è un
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

  // Modifica (2026-11-17, rilascio 040): il cursore della SELECT
  // precedente si chiude e si libera, e la sua transazione di lettura si
  // conferma: aperti, tenevano in uso la tabella, e un DROP TABLE subito
  // dopo dall'editor falliva con "object TABLE ... is in use" (provato sul
  // banco). Una modifica in corso nella griglia si perde, come prima con la
  // riapertura del cursore
  if Assigned(FDataSet) then
  begin
    FDataSet.Close;
    FDataSet.Unprepare;
  end;

  if Assigned(FDataTransaction) and FDataTransaction.Active then
    FDataTransaction.Commit;

  FMessagesView.DataController.RecordCount := 0;

  FDescription := Description;
  Band(Description + '...', ColorBandRunning);
  SetState(spsRunning);
end;

procedure TzFbScriptPanel.ExecuteSelect(const SQL: string);
var
  Stopwatch: TStopwatch;
  Table: string;
  WithoutClauses: Boolean;
  Field: TField;
  TableFields: Integer;
  FilterMode: TzFbModoFiltroServer;
begin
  PrepareExecution('SELECT su ' + FSession.Caption);
  // nella griglia dei messaggi basta la prima riga dell'istruzione
  AddMessage(tmIstruzione, '', 1, Trim(SQL).Split([#13, #10])[0]);

  // Modifica (2026-11-17, rilascio 040): la SELECT su una sola tabella torna
  // modificabile (lo era nel rilascio 012). Senza TableName
  // TzFbDataSet.SetFieldsReadOnly considera ogni campo "di un'altra tabella"
  // (IsJoinedField confronta l'origine della colonna con TableName) e lo
  // mette in sola lettura, come nella scheda Dati della tabella
  // (zFbExpert.Child.Table, CaricaDati). La lettura resta sulla transazione
  // di sola lettura del pannello (FDataTransaction) e le modifiche vanno a
  // quella di scrittura della sessione (UpdateTransaction di
  // NewReadDataSet): provato sul banco, leggere sulla transazione di
  // scrittura la lasciava aperta dopo ogni SELECT, con Conferma acceso e il
  // DROP TABLE della stessa tabella rifiutato finché non lo si premeva
  Table := EditableTable(SQL, WithoutClauses);

  Stopwatch := TStopwatch.StartNew;
  try
    FDataSet.Active := False;
    FDataSet.Fields.Clear;
    FDataSet.UpdateOptions.UpdateTableName := '';
    // Modifica (2026-11-17, rilascio 041): con NomeSql, come l'origine che
    // FireDAC dà alle colonne: con una tabella dal nome minuscolo
    // ("PROVA_041_minuscola") IsJoinedField non la riconosceva e tutti i
    // campi restavano in sola lettura (provato sul banco)
    if Table <> '' then
      FDataSet.TableName := TzFbSqlNames.Quote(Table)
    else
      FDataSet.TableName := '';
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

  // campi che vengono davvero dalla tabella: una SELECT COUNT(*) FROM T
  // passa il riconoscimento ma non ha niente da modificare
  TableFields := 0;

  if Table <> '' then
    for Field in FDataSet.Fields do
      if not Field.ReadOnly and not FDataSet.IsJoinedField(Field) then
        Inc(TableFields);

  FDataGrid.Attach(FDataSet);

  // la modificabilità la dichiara il cursore Firebird, non una
  // configurazione salvata: su una query estemporanea è l'unica fonte. Join,
  // raggruppamenti e unioni restano in sola lettura
  if TableFields > 0 then
    FDataGrid.SetEditing(FDataSet.CanInsert, FDataSet.CanUpdate, FDataSet.CanDelete)
  else
    FDataGrid.SetEditing(False, False, False);

  // filtri e ordinamento della griglia sul server (2026-11-16): una SELECT
  // libera si avvolge in una tabella derivata (zFb.GridServerFilter), con la
  // tabella da aggiornare detta a FireDAC; una SELECT ... FROM <tabella>
  // senza clausole riceve WHERE e ORDER BY in coda, come la scheda Dati
  // della tabella. Le schede "Riga N" restano in memoria
  if (TableFields > 0) and WithoutClauses then
    FilterMode := mfsWherePrincipale
  else
    FilterMode := mfsAvvolgiSql;

  FDataGrid.AttivaFiltroServer(FDataSet, SQL, FilterMode);

  // Modifica (2026-11-17, rilascio 043): prima filtro e ordinamento
  // rileggevano senza chiedere anche con modifiche in sospeso
  if Assigned(FDataGrid.FiltroServer) then
    FDataGrid.FiltroServer.OnConsentiRilettura := FilterReloadQuery;
  FDataSheet.TabVisible := True;
  FPages.ActivePage := FDataSheet;

  AddMessage(tmEsito, '', 1, Format('%d righe - %d ms', [FLastRows, FLastMilliseconds]));
  Band(Format('COMPLETATO: %d righe  -  %s, %d ms', [FLastRows, FDescription, FLastMilliseconds]), ColorBandSucceeded);
  SetState(spsSucceeded);

  ReadPlanAndStatistics;
end;

procedure TzFbScriptPanel.DataSetAfterOpen(DataSet: TDataSet);
var
  Field: TField;
  Dot: Integer;
begin
  // come DatiDopoApertura di zFbExpert.Child.Table: TzFbDataSet scrive in
  // Field.Origin TABELLA.CAMPO, e FireDAC usa Origin come nome di colonna
  // nell'UPDATE che genera. Con una sola tabella basta il nome della
  // colonna; vale a ogni apertura, anche a quelle del filtro sul server.
  // Fra virgolette quando non è un identificatore semplice in maiuscolo
  // (NomeSql): provato sul banco, con "minuscola" FireDAC scriveva
  // UPDATE ... SET minuscola = ... e Firebird rispondeva Column unknown
  // MINUSCOLA
  if FDataSet.TableName = '' then
    Exit;

  for Field in DataSet.Fields do
  begin
    Dot := Field.Origin.LastIndexOf('.');

    if Dot > 0 then
      Field.Origin := TzFbSqlNames.Quote(Field.Origin.Substring(Dot + 1));
  end;
end;

procedure TzFbScriptPanel.DataSetAfterChange(DataSet: TDataSet);
begin
  FPendingChanges := True;
end;

procedure TzFbScriptPanel.FilterReloadQuery(Sender: TObject; var Allowed: Boolean);
begin
  Allowed := True;

  if not HasPendingChanges then
    Exit;

  case ConfirmYesNoCancel('Le modifiche ai dati fatte in questo editor non sono confermate: filtrando o ordinando si rilegge, e si vedrebbero i valori già confermati. Confermarle prima di rileggere?' +
    sLineBreak + sLineBreak + 'Sì conferma e No annulla tutte le modifiche in sospeso della sessione, anche quelle fatte in altre finestre; Annulla lascia filtro e ordinamento come erano.',
    mtConfirmation) of
    mrYes:
      ConfirmChanges;
    mrNo:
      DiscardChanges;
  else
    Allowed := False;
  end;
end;

procedure TzFbScriptPanel.ConfirmChanges;
begin
  if not Assigned(FSession) or not FSession.Connected then
    Exit;

  if Assigned(FDataSet) and (FDataSet.State in [dsEdit, dsInsert]) then
    FDataSet.Post;

  FSession.Commit;
  FPendingChanges := False;
end;

procedure TzFbScriptPanel.DiscardChanges;
begin
  if not Assigned(FSession) or not FSession.Connected then
    Exit;

  if Assigned(FDataSet) and (FDataSet.State in [dsEdit, dsInsert]) then
    FDataSet.Cancel;

  FSession.Rollback;
  FPendingChanges := False;

  // la lettura è sulla transazione propria del pannello, read committed:
  // rilette, le righe tornano quelle del database
  if Assigned(FDataSet) and FDataSet.Active then
    FDataSet.Refresh;
end;

function TzFbScriptPanel.HasPendingChanges: Boolean;
begin
  Result := Assigned(FSession) and FSession.Connected and Assigned(FDataSet) and
    ((FDataSet.State in [dsEdit, dsInsert]) or (FPendingChanges and FSession.WriteTransaction.Active));
end;

function TzFbScriptPanel.ResolvePendingChanges: Boolean;
begin
  Result := True;

  if not HasPendingChanges then
    Exit;

  case ConfirmYesNoCancel('Le modifiche ai dati fatte in questo editor non sono confermate: rileggendo ora si vedrebbero i valori già confermati. Confermarle prima di eseguire?' +
    sLineBreak + sLineBreak + 'Sì conferma e No annulla tutte le modifiche in sospeso della sessione, anche quelle fatte in altre finestre; Annulla non esegue.',
    mtConfirmation) of
    mrYes:
      ConfirmChanges;
    mrNo:
      DiscardChanges;
  else
    Result := False;
  end;
end;

function TzFbScriptPanel.ReleaseDataForDdl(const Text: string): Boolean;
var
  Statements: TzFbIstruzioniScript;
  Index: Integer;
  ObjectType, ObjectName: string;
  Recognized, Everything: Boolean;
  Done: TDictionary<string, Boolean>;
  Key: string;
begin
  Result := True;

  if not Assigned(FSession) or not FSession.Connected then
    Exit;

  Statements := DividiScript(Text);
  Everything := False;

  Done := TDictionary<string, Boolean>.Create;
  try
    for Index := 0 to Length(Statements) - 1 do
    begin
      if not DdlObject(Statements[Index].Testo, ObjectType, ObjectName, Recognized) then
        Continue;

      // DDL su un oggetto che non si riconosce (DROP INDEX, COMMENT ON
      // PARAMETER): si chiudono tutte le letture della sessione, una volta
      if not Recognized then
      begin
        Everything := True;
        Continue;
      end;

      Key := ObjectType + '|' + ObjectName;

      if Done.ContainsKey(Key) then
        Continue;

      Done.Add(Key, True);

      if not FSession.ReleaseData(ObjectType, ObjectName, Format('L''editor SQL sta per eseguire DDL su %s %s.', [ObjectType, TzFbSqlNames.Quote(ObjectName)]),
        Self) then
        Exit(False);
    end;
  finally
    FreeAndNil(Done);
  end;

  if Everything then
    Result := FSession.ReleaseData('', '', 'L''editor SQL sta per eseguire DDL su un oggetto che non sa ricondurre a una tabella.', Self);
end;

function TzFbScriptPanel.ReleaseDataQuery(const ObjectType, ObjectName, Reason: string): Boolean;
begin
  Result := True;

  if not Assigned(FDataSet) or not FDataSet.Active then
    Exit;

  // la SELECT del pannello può leggere qualunque cosa: si chiude quella che
  // nomina l'oggetto (anche una vista o un join che lo legge); con l'oggetto
  // vuoto tutte
  if (ObjectName <> '') and not ContainsText(FDataSet.SQL.Text, ObjectName) then
    Exit;

  if HasPendingChanges then
    case ConfirmYesNoCancel(Reason + sLineBreak + sLineBreak + 'Un editor SQL di ' + FSession.Caption +
      ' ha i dati di una SELECT aperti, con modifiche non confermate: vanno chiusi prima. Confermare le modifiche?' + sLineBreak + sLineBreak +
      'Sì conferma e No annulla tutte le modifiche in sospeso della sessione, anche quelle fatte in altre finestre; Annulla non esegue.', mtConfirmation) of
      mrYes:
        ConfirmChanges;
      mrNo:
        DiscardChanges;
    else
      Exit(False);
    end;

  CloseData;
  Band('Dati della SELECT chiusi: ' + Reason, ColorBandWarning);
end;

procedure TzFbScriptPanel.CloseData;
begin
  if Assigned(FDataGrid) then
    FDataGrid.Detach;

  if Assigned(FDataSheet) then
    FDataSheet.TabVisible := False;

  if Assigned(FDataSet) then
  begin
    FDataSet.Close;
    FDataSet.Unprepare;
  end;

  if Assigned(FDataTransaction) and FDataTransaction.Active then
    FDataTransaction.Commit;

  FPendingChanges := False;
end;

procedure TzFbScriptPanel.ReloadChangedObjects(const Text: string);
var
  Statements: TzFbIstruzioniScript;
  Index: Integer;
  ObjectType, ObjectName: string;
  Recognized: Boolean;
  Done: TDictionary<string, Boolean>;
  Key: string;
  WholeModel: Boolean;
begin
  if not Assigned(FSession) or not FSession.Connected or not Assigned(FSession.Metadata) or not FSession.Metadata.Loaded then
    Exit;

  // Modifica (2026-11-17, rilascio 040): dopo un CREATE o un DROP eseguito
  // qui l'albero degli oggetti restava com'era, perché il pannello non
  // avvisava la sessione. Ogni oggetto toccato da un'istruzione DDL si
  // rilegge (ReloadObject), che avvisa gli ascoltatori: in zFbExpert la
  // finestra principale rifà l'albero quando il numero di oggetti cambia.
  // ReloadObject legge lo stato del database, quindi vale anche dopo un
  // errore: con AUTODDL il DDL riuscito prima è già confermato, e un
  // oggetto mai creato resta fuori dal modello. Se un'istruzione DDL non si
  // riconosce (DROP INDEX, COMMENT ON PARAMETER, tipi che il modello non ha)
  // si rilegge il modello intero, una volta sola
  Statements := DividiScript(Text);
  WholeModel := False;

  Done := TDictionary<string, Boolean>.Create;
  try
    for Index := 0 to Length(Statements) - 1 do
    begin
      if not DdlObject(Statements[Index].Testo, ObjectType, ObjectName, Recognized) then
        Continue;

      if not Recognized then
      begin
        WholeModel := True;
        Continue;
      end;

      Key := ObjectType + '|' + ObjectName;

      if Done.ContainsKey(Key) then
        Continue;

      Done.Add(Key, True);

      if WholeModel then
        Continue;

      try
        FSession.ReloadObject(ObjectType, ObjectName);
      except
        on E: Exception do
          AddMessage(tmAvviso, '', Statements[Index].Riga, Format('rilettura di %s %s non riuscita: %s', [ObjectType, ObjectName, E.Message]));
      end;
    end;
  finally
    FreeAndNil(Done);
  end;

  if WholeModel then
    try
      FSession.RefreshMetadata;
    except
      on E: Exception do
        AddMessage(tmAvviso, '', 0, 'rilettura dei metadati non riuscita: ' + E.Message);
    end;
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

  // l'esecutore è della sessione e lo usano anche le altre finestre: i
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
      // connessione caduta o rifiutata: l'esecuzione non è partita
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

    // Modifica (2026-11-17, rilascio 041): a script finito il comando di
    // interruzione dell'ospite restava acceso fino al primo aggiornamento
    // delle azioni; qui lo spegne subito, anche dopo un errore
    if Assigned(FOnExecutionEnd) then
      FOnExecutionEnd(Self);
  end;

  FLastMilliseconds := Outcome.Millisecondi;
  FLastRows := 0;

  ShowOutcome(Outcome);

  ReloadChangedObjects(Text);

  // l'errore di uno script incluso con INPUT non è una riga di questo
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

  // Un testo per caso, che dice in una riga se è finito e cosa è rimasto
  // nel database: è la domanda che ci si fa guardando i risultati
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
      Text := Format('FINITO CON %s (proseguito dopo gli errori): confermato quello che è riuscito',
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
  // è andato il primo risultato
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

// Fra un'istruzione e l'altra, quando il thread del server è fermo e la
// connessione è libera: la finestra si ridisegna e il clic su Interrompi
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
  // subito dopo, la griglia resta consultabile finché non si riesegue
  Item.Data := TFDMemTable.Create(nil);
  Item.Data.Data := (DataSet as TFDDataSet).Data;
  Item.Data.ResourceOptions.SilentMode := True;

  // la riga in più letta per sapere che ce n'erano altre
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
  // passare a un risultato a metà script faceva pensare che fosse finito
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
      // il piano è un di più: su Firebird 2.5, o senza il permesso di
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

function TzFbScriptPanel.GetStructureVisible: Boolean;
begin
  Result := FTree.Visible;
end;

procedure TzFbScriptPanel.SetStructureVisible(const Value: Boolean);
begin
  if FTree.Visible = Value then
    Exit;

  DisableAlign;
  try
    // allineati a sinistra, conta la posizione: l'albero torna al bordo e il
    // divisore subito alla sua destra, prima dell'editor
    if Value then
    begin
      FTree.Left := 0;
      FTree.Visible := True;
      FTreeSplitter.Left := FTree.Left + FTree.Width;
      FTreeSplitter.Visible := True;
    end
    else
    begin
      FTreeSplitter.Visible := False;
      FTree.Visible := False;
    end;
  finally
    EnableAlign;
  end;

  // l'albero nascosto non si aggiorna: lo si fa quando ricompare
  if Value and FStructureDirty and Showing then
    UpdateStructure;
end;

function TzFbScriptPanel.GetResultCount: Integer;
begin
  Result := FResults.Count;
end;

end.
