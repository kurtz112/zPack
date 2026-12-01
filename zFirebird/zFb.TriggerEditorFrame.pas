// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit zFb.TriggerEditorFrame;

// Editor di un trigger della libreria (richiesta dell'utente del 2026-11-16,
// rilascio 032): lo stesso nella finestra del trigger di zFbExpert e come
// dettaglio del trigger scelto nella scheda Trigger dell'editor di tabella,
// e domani in GestyTools.
//
//   +------------------------------+-------------------------------------+
//   | Proprietà (griglia verticale)| Testo completo del trigger          |
//   |  Nome, Tabella, Attivo,       |  CREATE OR ALTER TRIGGER ...        |
//   |  Posizione                    |  ACTIVE BEFORE ... POSITION n       |
//   |  BEFORE: INSERT UPDATE DELETE |  AS ... BEGIN ... END               |
//   |  AFTER:  INSERT UPDATE DELETE |  editor SQL con i collegamenti e    |
//   |  (o eventi di database / DDL) |  Compila / Annulla / Ricarica /     |
//   |  Descrizione                  |  Rigenera intestazione              |
//   +------------------------------+-------------------------------------+
//   | stato della copia (Uguale al database, Modificato, errore...)      |
//   +--------------------------------------------------------------------+
//
// Modifica (2026-11-16, rilascio 034, richieste dell'utente 2 e 7 "vorrei il
// testo completo del trigger, non solo il body", "checkbox raggruppati tra
// before e after", "stai elencando anche i trigger del db?"):
//
// - Il testo mostra il trigger completo: l'intestazione (CREATE OR ALTER
//   TRIGGER, FOR tabella, ACTIVE/INACTIVE, momento ed eventi, POSITION) la
//   scrive il frame dalle proprietà, il resto è RDB$TRIGGER_SOURCE, che
//   comincia con AS. Compila esegue il testo così com'è (CREATE OR ALTER
//   TRIGGER, o CREATE TRIGGER per un trigger nuovo, che con un nome già
//   usato deve dare errore e non sovrascrivere il trigger di un altro), più
//   COMMENT ON TRIGGER se la descrizione è cambiata. Formatta lavora sul
//   testo completo.
//
// - Allineamento come per le routine (rilascio 028): la griglia riscrive nel
//   testo solo l'intestazione (dall'inizio alla parola AS esclusa), con una
//   sostituzione che Ctrl+Z annulla, e il corpo resta intatto. Dopo ogni
//   modifica del testo si confronta la sua intestazione con quella che
//   genererebbe la griglia, senza maiuscole, spazi e commenti: se sono
//   diverse l'intestazione è stata scritta a mano e la griglia si spegne
//   finché Compila non rilegge il trigger o "Rigenera intestazione" non
//   riscrive l'intestazione dalla griglia. Il corpo (da AS in poi) va sempre
//   nella copia dell'editor di oggetto, che così sa se c'è da compilare.
//
// - Momento ed eventi dei trigger di tabella sono caselle in due gruppi,
//   BEFORE e AFTER, ognuno con INSERT, UPDATE e DELETE. Firebird vuole un
//   trigger tutto BEFORE o tutto AFTER: spuntare una casella dell'altro
//   gruppo sposta il trigger in quel gruppo e toglie le spunte del primo.
//   Almeno un evento resta sempre spuntato.
//
// - Il tipo si riconosce da RDB$TRIGGER_TYPE come lo legge META.TRIGGERS
//   (TRIGGER_TYPE): 1-127 tabella; 8192-8196 database (ON CONNECT, ON
//   DISCONNECT, ON TRANSACTION START/COMMIT/ROLLBACK), con le caselle degli
//   eventi di database, una sola spuntata; bit 0x4000 trigger DDL, con il
//   momento, la casella ANY DDL STATEMENT e l'elenco delle istruzioni (bit 0
//   = AFTER, istruzioni nei bit 1-12 e 16-47, verificato su Firebird 5 con un
//   trigger per istruzione). Un trigger non si trasforma da un tipo
//   all'altro, e un trigger di database o DDL esistente non cambia nemmeno
//   evento ("Database trigger type can't be changed", provato su Firebird
//   5): per loro le caselle degli eventi mostrano e non modificano; chi
//   vuole cambiare evento scrive RECREATE TRIGGER nel testo.
//
// Un trigger esistente si modifica sulla copia di un TzFbObjectEditor (tipo
// TRIGGER), che dà stato e Superato come nelle finestre di zFbExpert. Un
// trigger nuovo (NewTrigger) tiene un modello proprio; riuscita la creazione,
// il frame lo rilegge dalla sessione e da lì lavora come su uno esistente.
//
// Il frame non ha scorciatoie da tastiera: chi lo ospita decide se e come
// mandargli Compila (in zFbExpert Ctrl+F9 nella finestra del trigger; nella
// tabella Ctrl+F9 resta la compilazione della tabella).
//
// Modifica (2026-11-16, rilascio 036, richieste dell'utente "il campo
// descrizione non occupa tutto lo spazio verticale", "variando i check o la
// position deve ricalcolare il nome del trigger", "applybestfit anche delle
// vertical grid"):
//
// - La riga Descrizione prende lo spazio verticale che resta sotto le altre
//   righe e la larghezza delle intestazioni segue la didascalia più lunga
//   (TzFbVerticalGridLayout di zFb.VerticalGridFit), sia nella finestra del
//   trigger sia nella scheda Trigger della tabella.
//
// - Il nome proposto per un trigger nuovo di tabella dice momento, eventi e
//   posizione: <TABELLA>_<B|A><I><U><D><posizione> (CLIENTI_BIU0,
//   CLIENTI_AD5), con la tabella accorciata perché il nome stia in 63
//   caratteri e _2, _3... se è già usato nel modello della sessione. Si
//   ricalcola a ogni cambio delle caselle degli eventi o della posizione e
//   passa nell'intestazione del testo come le altre proprietà; si ferma
//   appena l'utente scrive a mano nella riga Nome un nome diverso (e riparte
//   se la svuota). I trigger esistenti non cambiano nome.
//
// I controlli nascono da codice e non da un .dfm, come TzFbCompareFrame.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Actions,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vcl.ActnList,
  cxControls,
  cxContainer,
  cxEdit,
  cxLabel,
  cxInplaceContainer,
  cxVGrid,
  cxSplitter,
  dxPanel,
  Frame_Editor_SQL,
  zMetadata,
  zFb.Session,
  zFb.SqlLinks,
  zFb.ObjectEditor,
  zFb.VerticalGridFit,
  // TzFbTriggerCategory, TriggerCategoryOf, TriggerTypeDatabase e
  // TriggerTypeDdl (spostati lì il 2026-11-16: servono anche all'albero)
  zFb.TriggerTypes,
  zFb.SqlNames;

type
  TzFbTriggerEditorFrame = class(TCustomPanel)
  private
    FSession: TzFbSession;
    FEmptyMetadata: TzMetadata;

    // trigger esistente
    FEditor: TzFbObjectEditor;
    // trigger nuovo: modello proprio con un solo trigger
    FNewModel: TzMetadata;
    FNewTrigger: TzmdTrigger;
    // trigger che non si può modificare: si mostra quello della sessione
    FViewName: string;

    // errore dell'ultima compilazione del testo
    FScriptErrorText: string;
    FScriptErrorLine: Integer;

    // testo all'apertura, per sapere se è cambiato
    FInitialText: string;
    FTextChanged: Boolean;
    FHeaderAligned: Boolean;

    FReadOnlyReason: string;
    // trigger nuovo: l'utente ha scritto lui il nome, che non si ricalcola
    FNameChosen: Boolean;
    FFilling: Integer;
    FWriting: Integer;
    FOwnReload: Integer;
    FEditingRow: TcxEditorRow;
    FEditingValue: Variant;
    // controllo "almeno un evento" dopo il clic sulla casella: la spunta
    // tolta si rimette fuori dall'evento dell'editor
    FEventsTimer: TTimer;
    FCheckingEvents: Boolean;

    FGrid: TcxVerticalGrid;
    // riga Descrizione che riempie lo spazio, intestazioni adattate
    FGridLayout: TzFbVerticalGridLayout;
    FGridSplitter: TcxSplitter;
    FSource: TFrameEditor_Sql;
    FLinks: TzFbSqlLinks;
    FStatusPanel: TdxPanel;
    FStatusLabel: TcxLabel;

    FCategoryBefore: TcxCategoryRow;
    FCategoryAfter: TcxCategoryRow;
    FCategoryDatabase: TcxCategoryRow;
    FCategoryDdl: TcxCategoryRow;

    FRowName: TcxEditorRow;
    FRowTable: TcxEditorRow;
    FRowActive: TcxEditorRow;
    FRowPosition: TcxEditorRow;
    // INSERT, UPDATE, DELETE
    FBeforeRows: array [0 .. 2] of TcxEditorRow;
    FAfterRows: array [0 .. 2] of TcxEditorRow;
    // ON CONNECT ... ON TRANSACTION ROLLBACK (8192 + indice)
    FDatabaseRows: array [0 .. 4] of TcxEditorRow;
    FRowDdlMoment: TcxEditorRow;
    FRowDdlAny: TcxEditorRow;
    FRowDdlStatements: TcxEditorRow;
    FRowDescription: TcxEditorRow;

    FCompileAction: TAction;
    FRevertAction: TAction;
    FReloadAction: TAction;
    FRegenerateAction: TAction;

    FOnChanged: TNotifyEvent;
    FOnCompiled: TNotifyEvent;

    procedure SetSession(const Value: TzFbSession);
    procedure CreateControls;
    procedure CreateRows;
    procedure CreateActions;

    function Trigger: TzmdTrigger;
    function DisplayTrigger: TzmdTrigger;
    procedure FreeNew;
    procedure ResetText;
    procedure FillControls;
    procedure FillGrid;
    procedure FillText;
    procedure UpdateReadOnly;
    procedure UpdateStatus;
    procedure DoChanged;
    procedure ApplyRow(Row: TcxEditorRow);
    procedure ApplyTableEvents(Row: TcxEditorRow);
    procedure ApplyDatabaseEvent(Row: TcxEditorRow);
    procedure ApplyDdlEvents(Row: TcxEditorRow);
    procedure ItemChanged;
    function RowValue(Row: TcxEditorRow): Variant;
    function RowIndex(const Rows: array of TcxEditorRow; Row: TcxEditorRow): Integer;
    function EventsMissing: Boolean;
    procedure QueueEventsCheck;
    procedure EventsTimerFired(Sender: TObject);
    function ProposedName: string;
    procedure ProposeName;

    procedure CheckText;
    procedure SetAligned(Value: Boolean);
    procedure RewriteHeader(Force: Boolean);
    function BuildScript: string;
    function TextScript: string;
    function ScriptTriggerName: string;
    function DescriptionChanged: Boolean;
    function ExecuteScript(const Script: string): Boolean;
    function TextErrorLine(StatementLine: Integer; const ErrorText: string): Integer;

    procedure EditorStateChanged(Sender: TObject);
    procedure EditorReloaded(Sender: TObject);
    procedure SourceChanged(Sender: TObject);
    procedure CellValueChanged(Sender: TObject);
    procedure GridEdited(Sender: TObject; ARowProperties: TcxCustomEditorRowProperties);
    procedure FormatSource(Sender: TObject);

    procedure CompileExecute(Sender: TObject);
    procedure RevertExecute(Sender: TObject);
    procedure ReloadExecute(Sender: TObject);
    procedure RegenerateExecute(Sender: TObject);
    procedure ActionUpdate(Sender: TObject);

    function CompileNew: Boolean;
    function CompileExisting(Force: Boolean; out Superseded: Boolean): Boolean;
    procedure ShowError;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    // Il contenitore si dà subito: alcuni controlli DevExpress (barre
    // dell'editor) vogliono la finestra già mentre si costruiscono, e un
    // pannello senza padre non ce l'ha.
    constructor CreateIn(aOwner: TComponent; aParent: TWinControl);
    destructor Destroy; override;

    // Apre un trigger del modello della sessione. Se non si può modificare
    // (copia non fedele, sessione scollegata, tipo sconosciuto) resta in sola
    // lettura e il motivo compare nella barra di stato.
    procedure OpenTrigger(const TriggerName: string);

    // Trigger nuovo sulla tabella: ACTIVE BEFORE INSERT POSITION 0 con un
    // corpo vuoto. Nome vuoto = proposto (<TABELLA>_BI0, poi _2, _3...) e
    // ricalcolato quando cambiano eventi e posizione, finché l'utente non ne
    // scrive uno suo; un nome dato qui vale come scelto e non si ricalcola.
    procedure NewTrigger(const TableName: string; const TriggerName: string = '');

    // Nessun trigger: griglia e testo vuoti.
    procedure CloseTrigger;

    // Esegue le modifiche sul database. Chiede da sé cosa fare se il
    // trigger è cambiato altrove (Superato) e mostra l'errore con la riga.
    function Compile: Boolean;

    // Torna al trigger com'era all'apertura (il nuovo al corpo vuoto).
    procedure Revert;

    // Rilegge il trigger dal database, scartando le modifiche.
    procedure ReloadFromDatabase;

    // True se c'è un trigger aperto.
    function HasTrigger: Boolean;

    // True se c'è qualcosa da compilare (un trigger nuovo lo è sempre).
    function HasChanges: Boolean;

    // Con modifiche da compilare chiede se perderle: False = l'utente vuole
    // restare. Senza modifiche True senza chiedere.
    function CanLeave(const NextAction: string): Boolean;

    // Con modifiche, le istruzioni che Compila eseguirebbe adesso; senza, il
    // testo del trigger come script (SET TERM ... ^).
    function PendingDdl: string;

    // True se l'intestazione del testo è quella delle proprietà.
    function HeaderAligned: Boolean;

    function TriggerName: string;
    function TableName: string;
    function IsNew: Boolean;
    function ReadOnly: Boolean;

    property Session: TzFbSession read FSession write SetSession;
    property ObjectEditor: TzFbObjectEditor read FEditor;
    property Grid: TcxVerticalGrid read FGrid;
    property Editor: TFrameEditor_Sql read FSource;
    property Links: TzFbSqlLinks read FLinks;

    // azioni del frame, già in testa alla barra del testo: l'ospite le può
    // mettere anche nei suoi menu
    property CompileAction: TAction read FCompileAction;
    property RevertAction: TAction read FRevertAction;
    property ReloadAction: TAction read FReloadAction;
    property RegenerateAction: TAction read FRegenerateAction;

    // stato, copia o testo cambiati: l'ospite aggiorna titolo e DDL
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
    // compilazione riuscita (anche la creazione di un trigger nuovo)
    property OnCompiled: TNotifyEvent read FOnCompiled write FOnCompiled;
  end;

const
  // RDB$TRIGGER_TYPE: tutte le istruzioni DDL (ANY DDL STATEMENT, senza il
  // bit di AFTER); i codici dei tipi stanno in zFb.TriggerTypes
  DdlAnyStatement = Int64($7FFFFFFFFFFF9FFE);
  DdlStatementCount = 44;

// Testo predefinito di un trigger nuovo (da AS in poi).
function DefaultTriggerSource: string;

// Momento ed eventi come si scrivono nel DDL, per ogni tipo di trigger
// ('BEFORE INSERT OR UPDATE', 'ON CONNECT', 'AFTER CREATE TABLE OR DROP
// TABLE', 'BEFORE ANY DDL STATEMENT'); vuoto se il codice non si riconosce.
function TriggerEventText(TriggerType: Int64): string;

// Intestazione del trigger fino alla parola AS esclusa, su due righe:
// CREATE [OR ALTER] TRIGGER nome [FOR tabella] / ACTIVE ... POSITION n.
function TriggerHeaderText(Trigger: TzmdTrigger; CreateOnly: Boolean): string;

// Istruzioni DDL dei trigger DDL, da 0 a DdlStatementCount - 1: testo e bit
// in RDB$TRIGGER_TYPE.
function DdlStatementName(Index: Integer): string;
function DdlStatementBit(Index: Integer): Int64;

implementation

uses
  Winapi.Windows,
  System.UITypes,
  System.Variants,
  System.Math,
  System.StrUtils,
  System.RegularExpressions,
  System.Generics.Collections,
  Vcl.Graphics,
  Vcl.Dialogs,
  Vcl.StdCtrls,
  cxTextEdit,
  cxMemo,
  cxSpinEdit,
  cxDropDownEdit,
  cxCheckBox,
  cxCheckComboBox,
  dxBar,
  SynEdit,
  SynEditTypes,
  zdx,
  zMsg,
  zMetadata.Alter,
  zFb.Script.Executor,
  zFb.SqlFormatter;

type
  // accesso a OnEditValueChanged, protetto in TcxCustomEditProperties: un solo
  // gestore per righe con editor diversi (come l'editor di dominio)
  TzFbEditPropertiesAccess = class(TcxCustomEditProperties);

const
  MomentBefore = 'BEFORE';
  MomentAfter = 'AFTER';

  TableEventNames: array [0 .. 2] of string = ('INSERT', 'UPDATE', 'DELETE');

  DatabaseEventNames: array [0 .. 4] of string = ('ON CONNECT', 'ON DISCONNECT', 'ON TRANSACTION START', 'ON TRANSACTION COMMIT',
    'ON TRANSACTION ROLLBACK');

  DdlStatementNames: array [0 .. DdlStatementCount - 1] of string = ('CREATE TABLE', 'ALTER TABLE', 'DROP TABLE', 'CREATE PROCEDURE',
    'ALTER PROCEDURE', 'DROP PROCEDURE', 'CREATE FUNCTION', 'ALTER FUNCTION', 'DROP FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER',
    'DROP TRIGGER', 'CREATE EXCEPTION', 'ALTER EXCEPTION', 'DROP EXCEPTION', 'CREATE VIEW', 'ALTER VIEW', 'DROP VIEW', 'CREATE DOMAIN',
    'ALTER DOMAIN', 'DROP DOMAIN', 'CREATE ROLE', 'ALTER ROLE', 'DROP ROLE', 'CREATE INDEX', 'ALTER INDEX', 'DROP INDEX',
    'CREATE SEQUENCE', 'ALTER SEQUENCE', 'DROP SEQUENCE', 'CREATE USER', 'ALTER USER', 'DROP USER', 'CREATE COLLATION',
    'DROP COLLATION', 'ALTER CHARACTER SET', 'CREATE PACKAGE', 'ALTER PACKAGE', 'DROP PACKAGE', 'CREATE PACKAGE BODY',
    'DROP PACKAGE BODY', 'CREATE MAPPING', 'ALTER MAPPING', 'DROP MAPPING');

  // bit 0 = AFTER, bit 13 e 14 = tipo del trigger
  DdlFixedBits = Int64($6001);

function DefaultTriggerSource: string;
begin
  Result := 'AS' + sLineBreak + 'BEGIN' + sLineBreak + '  /* corpo del trigger */' + sLineBreak + 'END';
end;

function DdlStatementName(Index: Integer): string;
begin
  Result := DdlStatementNames[Index];
end;

function DdlStatementBit(Index: Integer): Int64;
begin
  // istruzioni 1-12 nei bit 1-12, poi un salto di tre bit (13 e 14 sono il
  // tipo del trigger): la tredicesima, CREATE EXCEPTION, è nel bit 16
  if Index < 12 then
    Result := Int64(1) shl (Index + 1)
  else
    Result := Int64(1) shl (Index + 4);
end;

function DdlEventText(TriggerType: Int64): string;
var
  Events: Int64;
  Index: Integer;
  Statements: string;
begin
  if Odd(TriggerType) then
    Result := MomentAfter
  else
    Result := MomentBefore;

  Events := TriggerType and not DdlFixedBits;

  if Events = DdlAnyStatement then
    Exit(Result + ' ANY DDL STATEMENT');

  Statements := '';

  for Index := 0 to DdlStatementCount - 1 do
    if Events and DdlStatementBit(Index) <> 0 then
    begin
      if Statements <> '' then
        Statements := Statements + ' OR ';

      Statements := Statements + DdlStatementNames[Index];
    end;

  if Statements = '' then
    Exit('');

  Result := Result + ' ' + Statements;
end;

function TriggerEventText(TriggerType: Int64): string;
begin
  case TriggerCategoryOf(TriggerType) of
    trcTable:
      Result := TriggerTypeText(TriggerType);
    trcDatabase:
      Result := DatabaseEventNames[TriggerType - TriggerTypeDatabase];
    trcDdl:
      Result := DdlEventText(TriggerType);
  else
    Result := '';
  end;
end;

function TriggerHeaderText(Trigger: TzmdTrigger; CreateOnly: Boolean): string;
var
  First, Second: string;
begin
  if CreateOnly then
    First := 'CREATE TRIGGER ' + TzFbSqlNames.Quote(Trigger.Name)
  else
    First := 'CREATE OR ALTER TRIGGER ' + TzFbSqlNames.Quote(Trigger.Name);

  // nomi fra virgolette quando servono (rilascio 043): prova_trg FOR "prova
  // tab" senza virgolette non compila
  if TriggerCategoryOf(Trigger.TriggerType) = trcTable then
    First := First + ' FOR ' + TzFbSqlNames.Quote(Trigger.TableName);

  if Trigger.Active then
    Second := 'ACTIVE'
  else
    Second := 'INACTIVE';

  if TriggerEventText(Trigger.TriggerType) <> '' then
    Second := Second + ' ' + TriggerEventText(Trigger.TriggerType);

  Second := Second + ' POSITION ' + IntToStr(Trigger.Position);

  Result := First + sLineBreak + Second;
end;

// ---------------------------------------------------------------------------
// Lettura del testo SQL: quanto basta per trovare la fine dell'intestazione
// e confrontarla con quella delle proprietà (come in zFbExpert per le
// routine, che la libreria non può usare)
// ---------------------------------------------------------------------------

type
  TzFbSqlPartKind = (spkWord, spkString, spkName, spkSign);

  TzFbSqlPart = record
    Kind: TzFbSqlPartKind;
    Text: string;
    Line: Integer;
    Column: Integer;
  end;

function IsWordChar(Character: Char): Boolean;
begin
  Result := CharInSet(Character, ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '_', '$']);
end;

// Divide le righe in parti, saltando spazi e commenti. Stringhe e nomi fra
// virgolette si chiudono sulla stessa riga: per il confronto basta.
function SplitSql(Lines: TStrings): TList<TzFbSqlPart>;
var
  LineNumber, Position, Start, Length: Integer;
  Text: string;
  InComment: Boolean;
  Part: TzFbSqlPart;
  Character, Closing: Char;
begin
  Result := TList<TzFbSqlPart>.Create;
  InComment := False;

  for LineNumber := 0 to Lines.Count - 1 do
  begin
    Text := Lines[LineNumber];
    Length := System.Length(Text);
    Position := 1;

    while Position <= Length do
    begin
      if InComment then
      begin
        if (Text[Position] = '*') and (Position < Length) and (Text[Position + 1] = '/') then
        begin
          InComment := False;
          Inc(Position, 2);
        end
        else
          Inc(Position);

        Continue;
      end;

      Character := Text[Position];

      if CharInSet(Character, [' ', #9, #13, #10]) then
      begin
        Inc(Position);
        Continue;
      end;

      // commento di riga
      if (Character = '-') and (Position < Length) and (Text[Position + 1] = '-') then
        Break;

      // commento di blocco
      if (Character = '/') and (Position < Length) and (Text[Position + 1] = '*') then
      begin
        InComment := True;
        Inc(Position, 2);
        Continue;
      end;

      Part.Line := LineNumber;
      Part.Column := Position;
      Start := Position;

      if CharInSet(Character, ['''', '"']) then
      begin
        Closing := Character;
        Inc(Position);

        while (Position <= Length) and (Text[Position] <> Closing) do
          Inc(Position);

        Inc(Position);

        if Closing = '''' then
          Part.Kind := spkString
        else
          Part.Kind := spkName;

        Part.Text := Copy(Text, Start, Position - Start);
      end
      else if IsWordChar(Character) then
      begin
        while (Position <= Length) and IsWordChar(Text[Position]) do
          Inc(Position);

        Part.Kind := spkWord;
        Part.Text := UpperCase(Copy(Text, Start, Position - Start));
      end
      else
      begin
        Inc(Position);
        Part.Kind := spkSign;
        Part.Text := Character;
      end;

      Result.Add(Part);
    end;
  end;
end;

// Testo ridotto per il confronto: commenti tolti, parole in maiuscolo, un
// solo spazio fra le parti; stringhe e nomi fra virgolette intatti.
function NormalizeSql(const Text: string): string;
var
  Lines: TStringList;
  Parts: TList<TzFbSqlPart>;
  Builder: TStringBuilder;
  Index: Integer;
begin
  Lines := TStringList.Create;
  Builder := TStringBuilder.Create;
  try
    Lines.Text := Text;
    Parts := SplitSql(Lines);
    try
      for Index := 0 to Parts.Count - 1 do
      begin
        if Index > 0 then
          Builder.Append(' ');

        Builder.Append(Parts[Index].Text);
      end;
    finally
      FreeAndNil(Parts);
    end;

    Result := Builder.ToString;
  finally
    FreeAndNil(Builder);
    FreeAndNil(Lines);
  end;
end;

// Posizione della prima parola AS fuori da commenti, stringhe e parentesi:
// Line parte da 0, Column da 1.
function FindHeaderEnd(Lines: TStrings; out Line, Column: Integer): Boolean;
var
  Parts: TList<TzFbSqlPart>;
  Part: TzFbSqlPart;
  Level: Integer;
begin
  Result := False;
  Line := -1;
  Column := 0;
  Level := 0;

  Parts := SplitSql(Lines);
  try
    for Part in Parts do
    begin
      if Part.Kind = spkSign then
      begin
        if Part.Text = '(' then
          Inc(Level)
        else if Part.Text = ')' then
          Dec(Level);

        Continue;
      end;

      if (Part.Kind = spkWord) and (Level <= 0) and (Part.Text = 'AS') then
      begin
        Line := Part.Line;
        Column := Part.Column;
        Exit(True);
      end;
    end;
  finally
    FreeAndNil(Parts);
  end;
end;

// Nome del trigger scritto nell'intestazione (la parola dopo TRIGGER); vuoto
// se il testo non comincia con CREATE, ALTER o RECREATE ... TRIGGER.
function HeaderName(Lines: TStrings): string;
var
  Parts: TList<TzFbSqlPart>;
  Index: Integer;
begin
  Result := '';

  Parts := SplitSql(Lines);
  try
    if (Parts.Count = 0) or not MatchText(Parts[0].Text, ['CREATE', 'ALTER', 'RECREATE']) then
      Exit;

    for Index := 1 to Min(Parts.Count - 2, 4) do
      if (Parts[Index].Kind = spkWord) and (Parts[Index].Text = 'TRIGGER') then
      begin
        if Parts[Index + 1].Kind = spkWord then
          Result := Parts[Index + 1].Text
        else if Parts[Index + 1].Kind = spkName then
          Result := Copy(Parts[Index + 1].Text, 2, Length(Parts[Index + 1].Text) - 2);

        Exit;
      end;
  finally
    FreeAndNil(Parts);
  end;
end;

// Testo delle righe prima della posizione (esclusa) e da lì in poi.
function TextBefore(Lines: TStrings; Line, Column: Integer): string;
var
  Index: Integer;
  Builder: TStringBuilder;
begin
  Builder := TStringBuilder.Create;
  try
    for Index := 0 to Line - 1 do
      Builder.Append(Lines[Index]).Append(sLineBreak);

    if (Line >= 0) and (Line < Lines.Count) then
      Builder.Append(Copy(Lines[Line], 1, Column - 1));

    Result := Builder.ToString;
  finally
    FreeAndNil(Builder);
  end;
end;

function TextFrom(Lines: TStrings; Line, Column: Integer): string;
var
  Index: Integer;
  Builder: TStringBuilder;
begin
  Builder := TStringBuilder.Create;
  try
    if (Line >= 0) and (Line < Lines.Count) then
      Builder.Append(Copy(Lines[Line], Column, MaxInt));

    for Index := Line + 1 to Lines.Count - 1 do
      Builder.Append(sLineBreak).Append(Lines[Index]);

    Result := Builder.ToString;
  finally
    FreeAndNil(Builder);
  end;
end;

function AsBoolean(const Value: Variant): Boolean;
begin
  Result := not VarIsNull(Value) and not VarIsEmpty(Value) and (Value = True);
end;

// Stato delle istruzioni DDL nella tendina (EditValueFormat cvfStatesString:
// un carattere per voce, '1' = spuntata).
function DdlStatesText(Events: Int64): string;
var
  Index: Integer;
begin
  Result := '';

  for Index := 0 to DdlStatementCount - 1 do
    Result := Result + IfThen(Events and DdlStatementBit(Index) <> 0, '1', '0');
end;

function DdlStatesEvents(const Value: Variant): Int64;
var
  Text: string;
  Index: Integer;
begin
  Result := 0;
  Text := VarToStr(Value);

  for Index := 0 to Min(Length(Text), DdlStatementCount) - 1 do
    if Text[Index + 1] = '1' then
      Result := Result or DdlStatementBit(Index);
end;

// ---------------------------------------------------------------------------
// Costruzione
// ---------------------------------------------------------------------------

constructor TzFbTriggerEditorFrame.CreateIn(aOwner: TComponent; aParent: TWinControl);
begin
  inherited Create(aOwner);

  Parent := aParent;
  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 900;
  Height := 500;

  FEditingValue := Null;
  FHeaderAligned := True;

  // creata prima dell'editor, così il pannello la libera dopo di lui
  FEmptyMetadata := TzMetadata.Create(Self);

  FEventsTimer := TTimer.Create(Self);
  FEventsTimer.Enabled := False;
  FEventsTimer.Interval := 1;
  FEventsTimer.OnTimer := EventsTimerFired;

  CreateControls;
  CreateRows;
  CreateActions;

  // la descrizione prende lo spazio libero dopo ogni ricalcolo della griglia
  FGridLayout := TzFbVerticalGridLayout.Create(FGrid);
  FGridLayout.FillRow := FRowDescription;
  FGridLayout.FillMinHeight := 80;

  UpdateReadOnly;
  UpdateStatus;
end;

destructor TzFbTriggerEditorFrame.Destroy;
begin
  // l'editor di oggetto si toglie dagli ascoltatori della sessione prima che
  // i controlli spariscano
  FreeAndNil(FEditor);
  FreeNew;
  Session := nil;

  inherited;
end;

procedure TzFbTriggerEditorFrame.CreateControls;
var
  Button: TdxBarItem;
  Link: TdxBarItemLink;
begin
  // l'ordine di creazione decide l'allineamento: in basso lo stato, a
  // sinistra le proprietà, il testo prende il resto
  FStatusPanel := TdxPanel.Create(Self);
  FStatusPanel.Name := 'Stato';
  FStatusPanel.Parent := Self;
  FStatusPanel.Align := alBottom;
  FStatusPanel.Height := 24;
  FStatusPanel.Frame.Visible := False;

  FStatusLabel := TcxLabel.Create(Self);
  FStatusLabel.Name := 'TestoStato';
  FStatusLabel.Parent := FStatusPanel;
  FStatusLabel.Align := alClient;
  FStatusLabel.Transparent := True;
  FStatusLabel.Properties.Alignment.Vert := taVCenter;
  FStatusLabel.Caption := '';

  FGrid := TcxVerticalGrid.Create(Self);
  FGrid.Name := 'Proprieta';
  FGrid.Parent := Self;
  FGrid.Align := alLeft;
  FGrid.Width := 360;
  FGrid.OptionsView.RowHeaderWidth := 185;
  FGrid.OptionsView.ShowEditButtons := ecsbFocused;
  FGrid.OptionsBehavior.GoToNextCellOnTab := True;
  FGrid.ShowHint := True;
  FGrid.OnEdited := GridEdited;

  FGridSplitter := TcxSplitter.Create(Self);
  FGridSplitter.Name := 'SplitterProprieta';
  FGridSplitter.Parent := Self;
  FGridSplitter.Left := FGrid.Left + FGrid.Width + 1;
  FGridSplitter.Control := FGrid;

  FSource := TFrameEditor_Sql.Create(Self);
  FSource.Name := 'Sorgente';
  FSource.Parent := Self;
  FSource.Align := alClient;
  FSource.Readonly := True;
  FSource.Metadata := FEmptyMetadata;
  FSource.OnChange := SourceChanged;

  // senza gestori Prepara ed Esegui del frame non fanno nulla: con la
  // scorciatoia (Ctrl+F9, F9) toglierebbero il tasto all'ospite
  FSource.Prepara.ShortCut := 0;
  FSource.Esegui.ShortCut := 0;

  // Formatta (Ctrl+D) con il formattatore della libreria, sul testo completo
  FSource.OnFormatSQL := FormatSource;
  FSource.FormatSQL.Caption := 'Formatta';
  FSource.FormatSQL.Hint := 'Formatta il testo selezionato, o tutto il testo se non c''è selezione';
  FSource.FormatSQL.ImageIndex := dx.IndiceIcona('format');

  // collegamenti agli oggetti, con "Apri l'oggetto" in testa al menu
  FLinks := TzFbSqlLinks.Create(Self, FSource.Editor);
  FLinks.OpenAction.ImageIndex := dx.IndiceIcona('link');

  Button := FSource.dxBarManager.AddItem(TdxBarButton);
  Button.Action := FLinks.OpenAction;

  Link := FSource.dxBarPopupMenu.ItemLinks.Insert(0);
  Link.Item := Button;

  if FSource.dxBarPopupMenu.ItemLinks.Count > 1 then
    FSource.dxBarPopupMenu.ItemLinks[1].BeginGroup := True;
end;

procedure TzFbTriggerEditorFrame.CreateRows;

  function Category(const Title: string): TcxCategoryRow;
  begin
    Result := TcxCategoryRow(FGrid.Add(TcxCategoryRow));
    Result.Properties.Caption := Title;
  end;

  function Row(Group: TcxCategoryRow; const Name, Title, Hint: string; PropertiesClass: TcxCustomEditPropertiesClass): TcxEditorRow;
  begin
    Result := TcxEditorRow(FGrid.AddChild(Group, TcxEditorRow));
    Result.Name := Name;
    Result.Properties.Caption := Title;
    Result.Properties.Hint := Hint;
    Result.Properties.EditPropertiesClass := PropertiesClass;
    TzFbEditPropertiesAccess(Result.Properties.EditProperties).OnEditValueChanged := CellValueChanged;
  end;

  function CheckRow(Group: TcxCategoryRow; const Name, Title, Hint: string): TcxEditorRow;
  var
    Properties: TcxCheckBoxProperties;
  begin
    Result := Row(Group, Name, Title, Hint, TcxCheckBoxProperties);
    Properties := TcxCheckBoxProperties(Result.Properties.EditProperties);
    Properties.ValueChecked := True;
    Properties.ValueUnchecked := False;
    Properties.NullStyle := nssUnchecked;
    // la spunta vale subito, senza uscire dalla cella
    Properties.ImmediatePost := True;
    Result.Properties.Value := False;
  end;

var
  General, Comment: TcxCategoryRow;
  Text: TcxTextEditProperties;
  Choice: TcxComboBoxProperties;
  Spin: TcxSpinEditProperties;
  Memo: TcxMemoProperties;
  Statements: TcxCheckComboBoxProperties;
  Index: Integer;
begin
  FGrid.BeginUpdate;
  try
    General := Category('Trigger');
    FRowName := Row(General, 'rigaNome', 'Nome', 'Nome del trigger: si sceglie solo creando un trigger nuovo', TcxTextEditProperties);
    Text := TcxTextEditProperties(FRowName.Properties.EditProperties);
    // niente CharCase (rilascio 043): il nome si vede esatto, e il maiuscolo
    // di un identificatore semplice lo decide TzFbSqlNames.FromText; due
    // caratteri per le virgolette
    Text.MaxLength := 65;
    FRowTable := Row(General, 'rigaTabella', 'Tabella', 'Tabella o vista del trigger: non si cambia', TcxTextEditProperties);
    FRowTable.Properties.Options.Editing := False;
    FRowActive := CheckRow(General, 'rigaAttivo', 'Attivo', 'Un trigger inattivo resta nel database ma non scatta (ACTIVE / INACTIVE)');
    FRowPosition := Row(General, 'rigaPosizione', 'Posizione', 'Ordine fra i trigger dello stesso evento: prima i numeri più bassi',
      TcxSpinEditProperties);
    Spin := TcxSpinEditProperties(FRowPosition.Properties.EditProperties);
    Spin.MinValue := 0;
    Spin.MaxValue := 32767;
    Spin.ValueType := vtInt;

    // trigger di tabella: tutto BEFORE o tutto AFTER
    FCategoryBefore := Category('BEFORE: prima della modifica, può cambiare NEW');
    FCategoryAfter := Category('AFTER: dopo la modifica');

    for Index := 0 to 2 do
    begin
      FBeforeRows[Index] := CheckRow(FCategoryBefore, 'rigaBefore' + TableEventNames[Index], TableEventNames[Index],
        'BEFORE ' + TableEventNames[Index] + ': spuntare una casella di AFTER sposta il trigger in AFTER');
      FAfterRows[Index] := CheckRow(FCategoryAfter, 'rigaAfter' + TableEventNames[Index], TableEventNames[Index],
        'AFTER ' + TableEventNames[Index] + ': spuntare una casella di BEFORE sposta il trigger in BEFORE');
    end;

    // trigger di database: un evento solo, fissato alla creazione
    FCategoryDatabase := Category('Evento di database (fisso dopo la creazione)');

    for Index := 0 to 4 do
      FDatabaseRows[Index] := CheckRow(FCategoryDatabase, 'rigaDatabase' + IntToStr(Index), DatabaseEventNames[Index],
        'Il trigger di database scatta per un solo evento. Firebird non lo cambia su un trigger esistente: serve un trigger nuovo ' +
        '(o RECREATE TRIGGER scritto nel testo)');

    // trigger DDL: momento, tutte le istruzioni o un elenco, fissati alla
    // creazione come per i trigger di database
    FCategoryDdl := Category('Istruzioni DDL (fisse dopo la creazione)');
    FRowDdlMoment := Row(FCategoryDdl, 'rigaMomentoDdl', 'Momento', 'BEFORE: prima dell''istruzione DDL; AFTER: dopo',
      TcxComboBoxProperties);
    Choice := TcxComboBoxProperties(FRowDdlMoment.Properties.EditProperties);
    Choice.DropDownListStyle := lsFixedList;
    Choice.ImmediatePost := True;
    Choice.Items.Add(MomentBefore);
    Choice.Items.Add(MomentAfter);
    FRowDdlAny := CheckRow(FCategoryDdl, 'rigaQualunqueDdl', 'ANY DDL STATEMENT', 'Scatta per qualunque istruzione DDL');
    FRowDdlStatements := Row(FCategoryDdl, 'rigaIstruzioniDdl', 'Istruzioni', 'Istruzioni DDL per cui scatta, al posto di ANY DDL STATEMENT',
      TcxCheckComboBoxProperties);
    Statements := TcxCheckComboBoxProperties(FRowDdlStatements.Properties.EditProperties);
    Statements.EditValueFormat := cvfStatesString;
    Statements.Delimiter := ', ';
    Statements.DropDownRows := 20;
    Statements.ImmediatePost := True;

    for Index := 0 to DdlStatementCount - 1 do
      Statements.Items.AddCheckItem(DdlStatementNames[Index]);

    Comment := Category('Descrizione');
    FRowDescription := Row(Comment, 'rigaDescrizione', 'Descrizione', 'Commento del trigger (COMMENT ON TRIGGER)', TcxMemoProperties);
    FRowDescription.Height := 80;
    Memo := TcxMemoProperties(FRowDescription.Properties.EditProperties);
    Memo.ScrollBars := ssVertical;
    Memo.WantReturns := True;
    Memo.WordWrap := True;
  finally
    FGrid.EndUpdate;
  end;
end;

procedure TzFbTriggerEditorFrame.CreateActions;

  function NewAction(const Title, Hint, Icon: string; Event: TNotifyEvent): TAction;
  begin
    Result := TAction.Create(Self);
    Result.Caption := Title;
    Result.Hint := Hint;
    Result.ImageIndex := dx.IndiceIcona(Icon);
    Result.OnExecute := Event;
    Result.OnUpdate := ActionUpdate;
  end;

  procedure AddButton(Action: TAction; Position: Integer);
  var
    Button: TdxBarButton;
    Link: TdxBarItemLink;
  begin
    Button := TdxBarButton(FSource.dxBarManager.AddItem(TdxBarButton));
    Button.Action := Action;

    Link := FSource.dxBarManagerBar1.ItemLinks.Add;
    Link.Item := Button;
    Link.Index := Position;
    Link.UserDefine := Link.UserDefine + [udPaintStyle];
    Link.UserPaintStyle := psCaptionGlyph;
  end;

begin
  FCompileAction := NewAction('Compila trigger', 'Esegue sul database il testo del trigger', 'actions_database__play', CompileExecute);
  FRevertAction := NewAction('Annulla modifiche', 'Torna al trigger com''era all''apertura', 'undo', RevertExecute);
  FReloadAction := NewAction('Ricarica', 'Rilegge il trigger dal database, scartando le modifiche', 'reset', ReloadExecute);
  FRegenerateAction := NewAction('Rigenera intestazione',
    'Riscrive l''intestazione del testo dalle proprietà, scartando le modifiche fatte a mano all''intestazione; il corpo resta', 'reset',
    RegenerateExecute);

  // davanti ai pulsanti dell'editor, separati da loro
  AddButton(FCompileAction, 0);
  AddButton(FRevertAction, 1);
  AddButton(FReloadAction, 2);
  AddButton(FRegenerateAction, 3);

  if FSource.dxBarManagerBar1.ItemLinks.Count > 4 then
    FSource.dxBarManagerBar1.ItemLinks[4].BeginGroup := True;
end;

// ---------------------------------------------------------------------------
// Sessione
// ---------------------------------------------------------------------------

procedure TzFbTriggerEditorFrame.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  // la copia appartiene alla sessione vecchia
  if not (csDestroying in ComponentState) then
    CloseTrigger;

  if Assigned(FSession) then
    FSession.RemoveFreeNotification(Self);

  FSession := Value;

  if Assigned(FLinks) then
    FLinks.Session := Value;

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);
    FSource.Metadata := FSession.Metadata;
    FSource.BuilMetadata;
  end
  else if Assigned(FSource) then
    FSource.Metadata := FEmptyMetadata;
end;

procedure TzFbTriggerEditorFrame.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and Assigned(FSession) and (AComponent = FSession) then
  begin
    FSession := nil;

    if Assigned(FLinks) then
      FLinks.Session := nil;

    if Assigned(FSource) then
      FSource.Metadata := FEmptyMetadata;
  end;
end;

// ---------------------------------------------------------------------------
// Apertura
// ---------------------------------------------------------------------------

function TzFbTriggerEditorFrame.Trigger: TzmdTrigger;
begin
  if Assigned(FNewTrigger) then
    Result := FNewTrigger
  else if Assigned(FEditor) and Assigned(FEditor.Modified) then
    Result := TzmdTrigger(FEditor.Modified)
  else
    Result := nil;
end;

function TzFbTriggerEditorFrame.DisplayTrigger: TzmdTrigger;
var
  Index: Integer;
begin
  Result := Trigger;

  if Assigned(Result) or (FViewName = '') or not Assigned(FSession) then
    Exit;

  // in sola lettura si mostra il trigger del modello della sessione
  Index := FSession.Metadata.Triggers.IndexOf(FViewName);

  if Index >= 0 then
    Result := FSession.Metadata.Triggers[Index];
end;

procedure TzFbTriggerEditorFrame.FreeNew;
begin
  FNewTrigger := nil;
  FreeAndNil(FNewModel);
end;

procedure TzFbTriggerEditorFrame.ResetText;
begin
  FScriptErrorText := '';
  FScriptErrorLine := 0;
  FTextChanged := False;
  FHeaderAligned := True;
  FInitialText := '';
end;

procedure TzFbTriggerEditorFrame.CloseTrigger;
begin
  FreeAndNil(FEditor);
  FreeNew;
  FViewName := '';
  FReadOnlyReason := '';
  ResetText;

  FillControls;
  UpdateReadOnly;
  UpdateStatus;
  DoChanged;
end;

procedure TzFbTriggerEditorFrame.OpenTrigger(const TriggerName: string);
begin
  FreeAndNil(FEditor);
  FreeNew;
  FViewName := '';
  FReadOnlyReason := '';
  ResetText;

  if not Assigned(FSession) or not FSession.Connected then
    FReadOnlyReason := 'sessione non collegata'
  else
  begin
    FEditor := TzFbObjectEditor.Create(Self);
    FEditor.OnStateChanged := EditorStateChanged;
    FEditor.OnReloaded := EditorReloaded;

    Inc(FOwnReload);
    try
      try
        FEditor.Open(FSession, 'TRIGGER', TriggerName);
      except
        on E: Exception do
        begin
          // il trigger resta da guardare: niente copia, niente modifiche
          FReadOnlyReason := E.Message;
          FreeAndNil(FEditor);
          FViewName := TriggerName;

          try
            FSession.EnsureSource(skTrigger, TriggerName);
          except
            // senza testo si vedono almeno le proprietà
          end;
        end;
      end;
    finally
      Dec(FOwnReload);
    end;

    // un tipo che il frame non sa scrivere non si modifica
    if Assigned(FEditor) and (TriggerCategoryOf(Trigger.TriggerType) = trcUnknown) then
    begin
      FReadOnlyReason := 'tipo di trigger ' + IntToStr(Trigger.TriggerType) + ' non riconosciuto';
      FreeAndNil(FEditor);
      FViewName := TriggerName;
    end;
  end;

  FillControls;
  UpdateReadOnly;
  UpdateStatus;
  DoChanged;
end;

procedure TzFbTriggerEditorFrame.NewTrigger(const TableName: string; const TriggerName: string);
begin
  FreeAndNil(FEditor);
  FreeNew;
  FViewName := '';
  FReadOnlyReason := '';
  ResetText;

  FNewModel := TzMetadata.Create(nil);
  FNewTrigger := FNewModel.Triggers.Add;
  // nome esatto della tabella (rilascio 043: prima in maiuscolo)
  FNewTrigger.TableName := Trim(TableName);
  FNewTrigger.Active := True;
  FNewTrigger.Position := 0;
  FNewTrigger.TriggerType := TriggerTypeCode(True, True, False, False);
  FNewTrigger.Source.Text := DefaultTriggerSource;

  // nome dato da chi chiama: scelto, non si ricalcola; altrimenti proposto
  // da tabella, momento, eventi e posizione
  FNewTrigger.Name := TzFbSqlNames.FromText(TriggerName);
  FNameChosen := FNewTrigger.Name <> '';

  if not FNameChosen then
    FNewTrigger.Name := ProposedName;

  if not Assigned(FSession) or not FSession.Connected then
    FReadOnlyReason := 'sessione non collegata';

  FillControls;
  UpdateReadOnly;
  UpdateStatus;
  DoChanged;
end;

function TzFbTriggerEditorFrame.ProposedName: string;
const
  EventLetters: array [0 .. 2] of string = ('I', 'U', 'D');
var
  Before, OnInsert, OnUpdate, OnDelete: Boolean;
  Events: array [0 .. 2] of Boolean;
  Suffix, Numbering, Table: string;
  Index, Number: Integer;
begin
  Result := '';

  if not Assigned(FNewTrigger) then
    Exit;

  // nome proposto senza bisogno di virgolette anche per una tabella minuscola
  // o con spazi
  Table := TzFbSqlNames.SimplePart(FNewTrigger.TableName);

  // _<B|A><I><U><D><posizione>, come CLIENTI_BIU0 o CLIENTI_AD5
  DecodeTriggerType(FNewTrigger.TriggerType, Before, OnInsert, OnUpdate, OnDelete);
  Events[0] := OnInsert;
  Events[1] := OnUpdate;
  Events[2] := OnDelete;

  if Before then
    Suffix := '_B'
  else
    Suffix := '_A';

  for Index := 0 to 2 do
    if Events[Index] then
      Suffix := Suffix + EventLetters[Index];

  Suffix := Suffix + IntToStr(FNewTrigger.Position);

  // libero nel modello della sessione: altrimenti _2, _3...; la tabella si
  // accorcia perché il nome stia nei 63 caratteri di Firebird
  Number := 1;

  repeat
    if Number = 1 then
      Numbering := ''
    else
      Numbering := '_' + IntToStr(Number);

    Result := Copy(Table, 1, 63 - Length(Suffix) - Length(Numbering)) + Suffix + Numbering;
    Inc(Number);
  until not Assigned(FSession) or (FSession.Metadata.Triggers.IndexOf(Result) < 0);
end;

procedure TzFbTriggerEditorFrame.ProposeName;
begin
  // solo per un trigger nuovo di tabella con il nome mai toccato dall'utente
  if not Assigned(FNewTrigger) or FNameChosen or (TriggerCategoryOf(FNewTrigger.TriggerType) <> trcTable) then
    Exit;

  FNewTrigger.Name := ProposedName;

  // la riga Nome non è quella in modifica (lo sono le caselle o la
  // posizione): il valore si scrive senza passare per CellValueChanged
  Inc(FFilling);
  try
    FRowName.Properties.Value := FNewTrigger.Name;
  finally
    Dec(FFilling);
  end;
end;

// ---------------------------------------------------------------------------
// Controlli
// ---------------------------------------------------------------------------

procedure TzFbTriggerEditorFrame.FillControls;
begin
  FillGrid;
  FillText;
end;

procedure TzFbTriggerEditorFrame.FillGrid;
var
  Item: TzmdTrigger;
  Before, OnInsert, OnUpdate, OnDelete: Boolean;
  Category: TzFbTriggerCategory;
  Events: array [0 .. 2] of Boolean;
  Index: Integer;
begin
  Inc(FFilling);
  FGrid.BeginUpdate;
  try
    FEditingRow := nil;
    FEditingValue := Null;
    FGrid.HideEdit;

    Item := DisplayTrigger;

    for Index := 0 to 2 do
    begin
      FBeforeRows[Index].Properties.Value := False;
      FAfterRows[Index].Properties.Value := False;
    end;

    for Index := 0 to 4 do
      FDatabaseRows[Index].Properties.Value := False;

    FRowDdlMoment.Properties.Value := Null;
    FRowDdlAny.Properties.Value := False;
    FRowDdlStatements.Properties.Value := DdlStatesText(0);

    if not Assigned(Item) then
    begin
      FRowName.Properties.Value := Null;
      FRowTable.Properties.Value := Null;
      FRowActive.Properties.Value := False;
      FRowPosition.Properties.Value := Null;
      FRowDescription.Properties.Value := Null;
      FCategoryBefore.Visible := True;
      FCategoryAfter.Visible := True;
      FCategoryDatabase.Visible := False;
      FCategoryDdl.Visible := False;
      FRowTable.Visible := True;
      Exit;
    end;

    Category := TriggerCategoryOf(Item.TriggerType);

    FRowName.Properties.Value := Item.Name;
    FRowTable.Properties.Value := Item.TableName;
    FRowActive.Properties.Value := Item.Active;
    FRowPosition.Properties.Value := Item.Position;
    FRowDescription.Properties.Value := Trim(Item.Description.Text);

    FRowTable.Visible := Category in [trcTable, trcUnknown];
    FCategoryBefore.Visible := Category = trcTable;
    FCategoryAfter.Visible := Category = trcTable;
    FCategoryDatabase.Visible := Category = trcDatabase;
    FCategoryDdl.Visible := Category = trcDdl;

    case Category of
      trcTable:
        begin
          DecodeTriggerType(Item.TriggerType, Before, OnInsert, OnUpdate, OnDelete);
          Events[0] := OnInsert;
          Events[1] := OnUpdate;
          Events[2] := OnDelete;

          for Index := 0 to 2 do
          begin
            FBeforeRows[Index].Properties.Value := Before and Events[Index];
            FAfterRows[Index].Properties.Value := not Before and Events[Index];
          end;
        end;
      trcDatabase:
        FDatabaseRows[Item.TriggerType - TriggerTypeDatabase].Properties.Value := True;
      trcDdl:
        begin
          FRowDdlMoment.Properties.Value := IfThen(Odd(Item.TriggerType), MomentAfter, MomentBefore);

          if Item.TriggerType and not DdlFixedBits = DdlAnyStatement then
            FRowDdlAny.Properties.Value := True
          else
            FRowDdlStatements.Properties.Value := DdlStatesText(Item.TriggerType);
        end;
    end;
  finally
    FGrid.EndUpdate;
    Dec(FFilling);
  end;

  // le righe visibili cambiano col tipo del trigger: intestazioni sulla
  // didascalia più lunga, appena la griglia è pronta
  if Assigned(FGridLayout) then
    FGridLayout.QueueFitHeaders;
end;

procedure TzFbTriggerEditorFrame.FillText;
var
  Item: TzmdTrigger;
begin
  Inc(FFilling);
  try
    Item := DisplayTrigger;

    if not Assigned(Item) then
      FSource.SQL := ''
    else
      FSource.SQL := TriggerHeaderText(Item, IsNew) + sLineBreak + TrimRight(Item.Source.Text);

    FInitialText := FSource.Editor.Lines.Text;
    FTextChanged := False;
    FHeaderAligned := True;
  finally
    Dec(FFilling);
  end;
end;

function TzFbTriggerEditorFrame.ReadOnly: Boolean;
begin
  Result := not (Trigger <> nil) or (FReadOnlyReason <> '') or not Assigned(FSession) or not FSession.Connected or
    (Assigned(FEditor) and (FEditor.State = oesInCompilazione));
end;

procedure TzFbTriggerEditorFrame.UpdateReadOnly;
var
  Locked: Boolean;
  Index: Integer;
begin
  Locked := ReadOnly;

  // con l'intestazione scritta a mano la griglia si spegne: il testo decide
  FGrid.OptionsData.Editing := not Locked and FHeaderAligned;
  FSource.Readonly := Locked;

  // il nome si sceglie solo per un trigger nuovo
  FRowName.Properties.Options.Editing := IsNew;

  // Firebird non cambia l'evento di un trigger di database o DDL che esiste
  // già ("Database trigger type can't be changed", provato su Firebird 5):
  // le caselle mostrano l'evento e si cambiano solo su un trigger nuovo
  for Index := 0 to 4 do
    FDatabaseRows[Index].Properties.Options.Editing := IsNew;

  FRowDdlMoment.Properties.Options.Editing := IsNew;
  FRowDdlAny.Properties.Options.Editing := IsNew;
  FRowDdlStatements.Properties.Options.Editing := IsNew;
end;

procedure TzFbTriggerEditorFrame.UpdateStatus;
var
  Text: string;
  Red: Boolean;
  Lines: TStringList;
begin
  Red := False;

  if not (Trigger <> nil) then
  begin
    if FReadOnlyReason <> '' then
      Text := 'Sola lettura: ' + FReadOnlyReason
    else
      Text := '';
  end
  else if FReadOnlyReason <> '' then
    Text := 'Sola lettura: ' + FReadOnlyReason
  else if FScriptErrorText <> '' then
  begin
    if IsNew then
      Text := 'Creazione non riuscita'
    else
      Text := 'Compilazione non riuscita';

    if FScriptErrorLine > 0 then
      Text := Text + ', riga ' + IntToStr(FScriptErrorLine);

    Text := Text + ': ' + FScriptErrorText;
    Red := True;
  end
  else if IsNew then
    Text := 'Trigger nuovo, da compilare'
  else
  begin
    if FTextChanged and (FEditor.State = oesPulito) then
      Text := ObjectEditorStateCaption(oesModificato)
    else
      Text := ObjectEditorStateCaption(FEditor.State);

    if (FEditor.State = oesErrore) and (FEditor.ErrorText <> '') then
      Text := Text + ': ' + FEditor.ErrorText;

    Red := FEditor.State in [oesErrore, oesSuperato];
  end;

  // una riga sola: il testo completo dell'errore sta nel messaggio
  Lines := TStringList.Create;
  try
    Lines.Text := Text;

    if Lines.Count > 1 then
      Text := Lines[0] + ' ...';
  finally
    FreeAndNil(Lines);
  end;

  if (Trigger <> nil) and not ReadOnly and not FHeaderAligned then
    Text := 'Intestazione modificata a mano: le proprietà si riallineano dopo Compila o con Rigenera intestazione. ' + Text;

  FStatusLabel.Caption := '  ' + Text;

  if Red then
    FStatusLabel.Style.TextColor := clRed
  else
    FStatusLabel.Style.TextColor := clDefault;
end;

procedure TzFbTriggerEditorFrame.DoChanged;
begin
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

function TzFbTriggerEditorFrame.RowValue(Row: TcxEditorRow): Variant;
begin
  // la riga in modifica ha il valore nell'editor, non ancora nella riga
  if Row = FEditingRow then
    Result := FEditingValue
  else
    Result := Row.Properties.Value;
end;

function TzFbTriggerEditorFrame.RowIndex(const Rows: array of TcxEditorRow; Row: TcxEditorRow): Integer;
var
  Index: Integer;
begin
  for Index := 0 to High(Rows) do
    if Rows[Index] = Row then
      Exit(Index);

  Result := -1;
end;

procedure TzFbTriggerEditorFrame.ApplyTableEvents(Row: TcxEditorRow);
var
  Item: TzmdTrigger;
  Index: Integer;
  Before: Boolean;
  Code: Int64;
  Group: array [0 .. 2] of Boolean;
  Other: array [0 .. 2] of TcxEditorRow;
begin
  Item := Trigger;

  // la casella spuntata decide il gruppo: le spunte dell'altro si tolgono,
  // perché un trigger è tutto BEFORE o tutto AFTER
  Before := RowIndex(FBeforeRows, Row) >= 0;

  if AsBoolean(RowValue(Row)) then
  begin
    for Index := 0 to 2 do
      if Before then
        Other[Index] := FAfterRows[Index]
      else
        Other[Index] := FBeforeRows[Index];

    Inc(FFilling);
    try
      for Index := 0 to 2 do
        Other[Index].Properties.Value := False;
    finally
      Dec(FFilling);
    end;
  end
  else
  begin
    // spunta tolta: il gruppo resta quello che ha ancora spunte
    Before := False;

    for Index := 0 to 2 do
      if AsBoolean(RowValue(FBeforeRows[Index])) then
        Before := True;
  end;

  for Index := 0 to 2 do
    if Before then
      Group[Index] := AsBoolean(RowValue(FBeforeRows[Index]))
    else
      Group[Index] := AsBoolean(RowValue(FAfterRows[Index]));

  Code := TriggerTypeCode(Before, Group[0], Group[1], Group[2]);

  // senza eventi il tipo resta quello di prima e la spunta torna
  if Code <> 0 then
    Item.TriggerType := Code
  else
    QueueEventsCheck;
end;

procedure TzFbTriggerEditorFrame.ApplyDatabaseEvent(Row: TcxEditorRow);
var
  Index, Chosen: Integer;
begin
  Chosen := RowIndex(FDatabaseRows, Row);

  // spunta tolta: un trigger di database ha sempre un evento, la spunta torna
  if (Chosen < 0) or not AsBoolean(RowValue(Row)) then
  begin
    QueueEventsCheck;
    Exit;
  end;

  Inc(FFilling);
  try
    for Index := 0 to 4 do
      if Index <> Chosen then
        FDatabaseRows[Index].Properties.Value := False;
  finally
    Dec(FFilling);
  end;

  Trigger.TriggerType := TriggerTypeDatabase + Chosen;
end;

procedure TzFbTriggerEditorFrame.ApplyDdlEvents(Row: TcxEditorRow);
var
  Code, Events: Int64;
  AnyStatement: Boolean;
begin
  AnyStatement := AsBoolean(RowValue(FRowDdlAny));
  Events := DdlStatesEvents(RowValue(FRowDdlStatements));

  // ANY DDL STATEMENT e l'elenco si escludono: vale l'ultima scelta
  Inc(FFilling);
  try
    if (Row = FRowDdlAny) and AnyStatement then
    begin
      Events := 0;
      FRowDdlStatements.Properties.Value := DdlStatesText(0);
    end
    else if (Row = FRowDdlStatements) and (Events <> 0) then
    begin
      AnyStatement := False;
      FRowDdlAny.Properties.Value := False;
    end;
  finally
    Dec(FFilling);
  end;

  if AnyStatement then
    Events := DdlAnyStatement;

  // senza istruzioni il tipo resta quello di prima e la scelta torna
  if Events = 0 then
  begin
    QueueEventsCheck;
    Exit;
  end;

  Code := TriggerTypeDdl or Events;

  if SameText(VarToStr(RowValue(FRowDdlMoment)), MomentAfter) then
    Code := Code or 1;

  Trigger.TriggerType := Code;
end;

procedure TzFbTriggerEditorFrame.ApplyRow(Row: TcxEditorRow);
var
  Item: TzmdTrigger;
begin
  Item := Trigger;

  if not Assigned(Item) or ReadOnly or not FHeaderAligned then
    Exit;

  if Row = FRowName then
  begin
    if IsNew then
    begin
      Item.Name := TzFbSqlNames.FromText(VarToStr(RowValue(FRowName)));

      // un nome scritto a mano ferma il ricalcolo; la riga svuotata lo fa
      // ripartire, con il nome proposto al prossimo cambio di eventi o
      // posizione
      FNameChosen := (Item.Name <> '') and not SameText(Item.Name, ProposedName);
    end;
  end
  else if Row = FRowActive then
    Item.Active := AsBoolean(RowValue(FRowActive))
  else if (RowIndex(FBeforeRows, Row) >= 0) or (RowIndex(FAfterRows, Row) >= 0) then
  begin
    ApplyTableEvents(Row);
    ProposeName;
  end
  else if RowIndex(FDatabaseRows, Row) >= 0 then
    ApplyDatabaseEvent(Row)
  else if (Row = FRowDdlMoment) or (Row = FRowDdlAny) or (Row = FRowDdlStatements) then
    ApplyDdlEvents(Row)
  else if Row = FRowPosition then
  begin
    Item.Position := StrToIntDef(VarToStr(RowValue(FRowPosition)), 0);
    ProposeName;
  end
  else if Row = FRowDescription then
    Item.Description.Text := Trim(VarToStr(RowValue(FRowDescription)))
  else
    Exit;

  ItemChanged;
end;

procedure TzFbTriggerEditorFrame.ItemChanged;
begin
  FScriptErrorText := '';
  FScriptErrorLine := 0;

  // l'intestazione del testo segue le proprietà
  RewriteHeader(False);

  if Assigned(FEditor) then
    FEditor.Changed;

  UpdateStatus;
  DoChanged;
end;

procedure TzFbTriggerEditorFrame.CellValueChanged(Sender: TObject);
begin
  if (FFilling > 0) or not (Sender is TcxCustomEdit) or not (FGrid.FocusedRow is TcxEditorRow) then
    Exit;

  FEditingRow := TcxEditorRow(FGrid.FocusedRow);
  FEditingValue := TcxCustomEdit(Sender).EditingValue;

  ApplyRow(FEditingRow);
end;

function TzFbTriggerEditorFrame.EventsMissing: Boolean;
var
  Index: Integer;
begin
  Result := True;

  if FCategoryBefore.Visible then
  begin
    for Index := 0 to 2 do
      if AsBoolean(FBeforeRows[Index].Properties.Value) or AsBoolean(FAfterRows[Index].Properties.Value) then
        Exit(False);
  end
  else if FCategoryDatabase.Visible then
  begin
    for Index := 0 to 4 do
      if AsBoolean(FDatabaseRows[Index].Properties.Value) then
        Exit(False);
  end
  else if FCategoryDdl.Visible then
    Result := not AsBoolean(FRowDdlAny.Properties.Value) and (DdlStatesEvents(FRowDdlStatements.Properties.Value) = 0)
  else
    Result := False;
end;

procedure TzFbTriggerEditorFrame.GridEdited(Sender: TObject; ARowProperties: TcxCustomEditorRowProperties);
begin
  // il valore è arrivato alla riga
  FEditingRow := nil;
  FEditingValue := Null;

  if (FFilling > 0) or (Trigger = nil) then
    Exit;

  if EventsMissing then
    QueueEventsCheck;
end;

procedure TzFbTriggerEditorFrame.QueueEventsCheck;
begin
  // durante il controllo (messaggio aperto) la conferma della cella
  // richiamerebbe il controllo: un messaggio solo
  if FCheckingEvents then
    Exit;

  FEventsTimer.Enabled := False;
  FEventsTimer.Enabled := True;
end;

procedure TzFbTriggerEditorFrame.EventsTimerFired(Sender: TObject);
begin
  FEventsTimer.Enabled := False;

  if FCheckingEvents or (csDestroying in ComponentState) or (Trigger = nil) then
    Exit;

  FCheckingEvents := True;
  try
    // la casella in modifica conferma il suo valore prima del controllo
    FGrid.HideEdit;
    FEventsTimer.Enabled := False;

    // un trigger scatta almeno per un evento: la griglia torna al tipo
    // della copia, che non è cambiato
    if EventsMissing then
    begin
      if FCategoryDatabase.Visible then
        ConfirmOk('Il trigger di database scatta per un evento: per cambiarlo spuntare l''altro evento.', mtInformation)
      else if FCategoryDdl.Visible then
        ConfirmOk('Il trigger DDL deve scattare per ANY DDL STATEMENT o per almeno un''istruzione.', mtInformation)
      else
        ConfirmOk('Il trigger deve scattare almeno per un evento fra INSERT, UPDATE e DELETE.', mtInformation);

      FillGrid;
    end;
  finally
    FCheckingEvents := False;
  end;
end;

// ---------------------------------------------------------------------------
// Testo e intestazione
// ---------------------------------------------------------------------------

procedure TzFbTriggerEditorFrame.SourceChanged(Sender: TObject);
begin
  if (FFilling > 0) or (FWriting > 0) or ReadOnly then
    Exit;

  // modifica dell'utente: l'errore di prima non vale più
  FScriptErrorText := '';
  FScriptErrorLine := 0;

  CheckText;
end;

procedure TzFbTriggerEditorFrame.CheckText;
var
  Item: TzmdTrigger;
  Lines: TStrings;
  Line, Column: Integer;
  Found, BodyChanged: Boolean;
  Body: string;
begin
  Item := Trigger;

  if not Assigned(Item) then
    Exit;

  Lines := FSource.Editor.Lines;
  FTextChanged := Lines.Text <> FInitialText;
  BodyChanged := False;

  Found := FindHeaderEnd(Lines, Line, Column);

  // il corpo (da AS in poi) va nella copia: così la copia sa che c'è
  // qualcosa da compilare anche se le proprietà non sono cambiate
  if Found then
  begin
    Body := TextFrom(Lines, Line, Column);

    if TrimRight(Item.Source.Text) <> TrimRight(Body) then
    begin
      Item.Source.Text := Body;
      BodyChanged := True;
    end;
  end;

  SetAligned(Found and (NormalizeSql(TextBefore(Lines, Line, Column)) = NormalizeSql(TriggerHeaderText(Item, IsNew))));

  if BodyChanged and Assigned(FEditor) then
    FEditor.Changed;

  UpdateStatus;
  DoChanged;
end;

procedure TzFbTriggerEditorFrame.SetAligned(Value: Boolean);
begin
  if FHeaderAligned = Value then
    Exit;

  // la cella in modifica si conferma prima che la griglia si spenga
  if not Value then
    FGrid.HideEdit;

  FHeaderAligned := Value;
  UpdateReadOnly;
end;

function TzFbTriggerEditorFrame.HeaderAligned: Boolean;
begin
  Result := FHeaderAligned;
end;

procedure TzFbTriggerEditorFrame.RewriteHeader(Force: Boolean);
var
  SynEditor: TSynEdit;
  Line, Column, NewLines: Integer;
  NewHeader, Current: string;
  Caret: TBufferCoord;
  Lines: TStringList;
  Item: TzmdTrigger;
begin
  Item := Trigger;

  if not Assigned(Item) or ReadOnly then
    Exit;

  if not Force and not FHeaderAligned then
    Exit;

  SynEditor := FSource.Editor;

  if not FindHeaderEnd(SynEditor.Lines, Line, Column) then
  begin
    // senza AS non si sa dove finisca l'intestazione
    if not Force then
    begin
      SetAligned(False);
      Exit;
    end;

    // Rigenera: l'intestazione va in testa, il testo resta sotto
    Line := 0;
    Column := 1;
  end;

  NewHeader := TriggerHeaderText(Item, IsNew);
  Current := TextBefore(SynEditor.Lines, Line, Column);

  // già uguale, anche negli a capo: niente da annullare con Ctrl+Z
  if TrimRight(Current) <> NewHeader then
  begin
    Lines := TStringList.Create;
    try
      Lines.Text := NewHeader;
      NewLines := Lines.Count;
    finally
      FreeAndNil(Lines);
    end;

    Caret := SynEditor.CaretXY;

    Inc(FWriting);
    try
      // sostituzione della selezione: Ctrl+Z la annulla, e il corpo non si
      // tocca
      SynEditor.BlockBegin := BufferCoord(1, 1);
      SynEditor.BlockEnd := BufferCoord(Column, Line + 1);
      SynEditor.SelText := NewHeader + sLineBreak;

      // il cursore resta sulla stessa riga del corpo, se era lì
      if Caret.Line > Line then
        SynEditor.CaretXY := BufferCoord(Caret.Char, Min(Caret.Line - Line + NewLines, SynEditor.Lines.Count));
    finally
      Dec(FWriting);
    end;
  end;

  FHeaderAligned := True;
  CheckText;
  UpdateReadOnly;
end;

procedure TzFbTriggerEditorFrame.FormatSource(Sender: TObject);
begin
  FormatSqlEditor(FSource.Editor);
end;

procedure TzFbTriggerEditorFrame.EditorStateChanged(Sender: TObject);
begin
  UpdateReadOnly;
  UpdateStatus;
  DoChanged;
end;

procedure TzFbTriggerEditorFrame.EditorReloaded(Sender: TObject);
begin
  // la copia riparte dal database (apertura, compilazione, Annulla,
  // Ricarica): testo e griglia si riscrivono. Un avviso della sessione con
  // la copia pulita mentre l'utente ha scritto a mano l'intestazione non
  // cancella il suo testo: si aggiorna la griglia e si riconfronta.
  if (FOwnReload = 0) and FTextChanged then
  begin
    FillGrid;
    CheckText;
  end
  else
    FillControls;

  UpdateReadOnly;
  UpdateStatus;
  DoChanged;
end;

// ---------------------------------------------------------------------------
// Stato
// ---------------------------------------------------------------------------

function TzFbTriggerEditorFrame.HasTrigger: Boolean;
begin
  Result := (Trigger <> nil) or (FReadOnlyReason <> '');
end;

function TzFbTriggerEditorFrame.HasChanges: Boolean;
begin
  if IsNew then
    Result := True
  else
    Result := Assigned(FEditor) and Assigned(FEditor.Modified) and
      ((FEditor.State in [oesModificato, oesErrore, oesSuperato]) or FTextChanged or (FScriptErrorText <> ''));
end;

function TzFbTriggerEditorFrame.IsNew: Boolean;
begin
  Result := Assigned(FNewTrigger);
end;

function TzFbTriggerEditorFrame.TriggerName: string;
begin
  if Assigned(FNewTrigger) then
    Result := FNewTrigger.Name
  else if Assigned(FEditor) then
    Result := FEditor.ObjectName
  else
    Result := FViewName;
end;

function TzFbTriggerEditorFrame.TableName: string;
begin
  if (DisplayTrigger <> nil) then
    Result := DisplayTrigger.TableName
  else
    Result := '';
end;

function TzFbTriggerEditorFrame.CanLeave(const NextAction: string): Boolean;
var
  Name: string;
begin
  FGrid.HideEdit;

  if not HasChanges then
    Exit(True);

  Name := TriggerName;

  if IsNew then
    Result := ConfirmYesNo('Il trigger nuovo ' + Name + ' non è stato compilato.' + sLineBreak + NextAction + ' e perderlo?', mtWarning)
  else
    Result := ConfirmYesNo('Le modifiche al trigger ' + Name + ' non sono state compilate.' + sLineBreak + NextAction + ' e perderle?', mtWarning);
end;

function TzFbTriggerEditorFrame.PendingDdl: string;
begin
  if DisplayTrigger = nil then
    Result := ''
  else if HasChanges then
    Result := BuildScript
  else
    Result := TextScript;
end;

procedure TzFbTriggerEditorFrame.ActionUpdate(Sender: TObject);
var
  Usable: Boolean;
begin
  Usable := (Trigger <> nil) and not ReadOnly;

  if Sender = FCompileAction then
    FCompileAction.Enabled := Usable and HasChanges
  else if Sender = FRevertAction then
    FRevertAction.Enabled := Usable and HasChanges
  else if Sender = FReloadAction then
    FReloadAction.Enabled := Assigned(FSession) and FSession.Connected and not IsNew and (TriggerName <> '')
  else if Sender = FRegenerateAction then
    FRegenerateAction.Enabled := Usable and not FHeaderAligned;
end;

// ---------------------------------------------------------------------------
// Compilazione
// ---------------------------------------------------------------------------

function TzFbTriggerEditorFrame.TextScript: string;
var
  Lines: TStringList;
  Text: string;
begin
  Text := TrimRight(FSource.SQL);

  // il terminatore lo mette lo script
  while (Text <> '') and CharInSet(Text[Length(Text)], [';', '^']) do
    Text := TrimRight(Copy(Text, 1, Length(Text) - 1));

  if Text = '' then
    Exit('');

  // il testo comincia alla seconda riga: TextErrorLine conta da lì
  Lines := TStringList.Create;
  try
    Lines.Add('SET TERM ^ ;');
    Lines.Add(Text);
    Lines.Add('^');
    Lines.Add('SET TERM ; ^');

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

function TzFbTriggerEditorFrame.ScriptTriggerName: string;
begin
  // il nome scritto nel testo, se l'utente l'ha cambiato a mano
  Result := HeaderName(FSource.Editor.Lines);

  if Result = '' then
    Result := TriggerName;
end;

function TzFbTriggerEditorFrame.DescriptionChanged: Boolean;
begin
  if IsNew then
    Result := Trim(FNewTrigger.Description.Text) <> ''
  else
    Result := Assigned(FEditor) and Assigned(FEditor.Original) and Assigned(FEditor.Modified) and
      (TzmdAlter.CommentValue(FEditor.Original.Description) <> TzmdAlter.CommentValue(FEditor.Modified.Description));
end;

function TzFbTriggerEditorFrame.BuildScript: string;
var
  Lines: TStringList;
  Item: TzmdTrigger;
begin
  Result := '';
  Item := Trigger;

  if not Assigned(Item) then
    Exit;

  Lines := TStringList.Create;
  try
    // il testo si esegue solo se è cambiato (proprietà e corpo passano
    // tutti dal testo): una descrizione nuova non ricompila il trigger
    if IsNew or FTextChanged then
      Lines.Text := TextScript;

    if DescriptionChanged then
      Lines.Add('COMMENT ON TRIGGER ' + TzFbSqlNames.Quote(ScriptTriggerName) + ' IS ' + TzmdAlter.CommentValue(Item.Description) + ';');

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

function TzFbTriggerEditorFrame.TextErrorLine(StatementLine: Integer; const ErrorText: string): Integer;
var
  Found: TMatch;
  TextLines: Integer;
begin
  TextLines := FSource.Editor.Lines.Count;

  // lo script ha SET TERM sulla prima riga: il testo comincia dalla seconda
  if StatementLine > 0 then
    Result := StatementLine - 1
  else
    Result := 1;

  // errore in un COMMENT ON dopo il testo: nel testo non c'è
  if (Result < 1) or (Result > TextLines) then
    Exit(0);

  // il server dice la riga dentro l'istruzione ("line 5, column 3")
  Found := TRegEx.Match(ErrorText, 'line\s+(\d+)', [roIgnoreCase]);

  if Found.Success then
    Result := Result + StrToIntDef(Found.Groups[1].Value, 1) - 1;

  Result := EnsureRange(Result, 1, Max(TextLines, 1));
end;

function TzFbTriggerEditorFrame.ExecuteScript(const Script: string): Boolean;
var
  Settings: TzFbImpostazioniEsecuzione;
  Outcome: TzFbEsitoEsecuzione;
begin
  FScriptErrorText := '';
  FScriptErrorLine := 0;

  // una sola transazione: il trigger e il suo commento, o niente
  Settings := TzFbImpostazioniEsecuzione.Predefinite;
  Settings.AutoDdl := False;
  Settings.Continua := False;
  Settings.Prova := False;

  try
    Outcome := FSession.ScriptExecutor.EseguiTesto(Script, '', 1, Settings);
  except
    on E: Exception do
    begin
      Outcome := Default (TzFbEsitoEsecuzione);
      Outcome.Errori := 1;
      Outcome.TestoErrore := E.Message;
    end;
  end;

  Result := Outcome.Riuscita;

  if Result then
    Exit;

  FScriptErrorText := Outcome.TestoErrore;

  if FScriptErrorText = '' then
    FScriptErrorText := 'errore sconosciuto';

  FScriptErrorLine := TextErrorLine(Outcome.RigaErrore, FScriptErrorText);
  UpdateStatus;
  DoChanged;
end;

procedure TzFbTriggerEditorFrame.ShowError;
begin
  if FScriptErrorText = '' then
    Exit;

  if FScriptErrorLine > 0 then
  begin
    FSource.Editor.GotoLineAndCenter(FScriptErrorLine);
    ConfirmOk('Compilazione del trigger ' + TriggerName + ' non riuscita alla riga ' + IntToStr(FScriptErrorLine) + ' del testo:' +
      sLineBreak + FScriptErrorText, mtError);
  end
  else
    ConfirmOk('Compilazione del trigger ' + TriggerName + ' non riuscita:' + sLineBreak + FScriptErrorText, mtError);
end;

function TzFbTriggerEditorFrame.CompileNew: Boolean;
var
  Name: string;
begin
  Result := False;
  Name := ScriptTriggerName;

  // rilascio 043: nomi minuscoli o con spazi accettati, fra virgolette nel
  // testo; restano fuori solo il nome vuoto e quello troppo lungo
  if (Name = '') or (Length(Name) > 63) then
  begin
    FScriptErrorText := 'il nome ' + TzFbSqlNames.Quote(Name) + ' non è valido: da 1 a 63 caratteri';
    FScriptErrorLine := 0;
    UpdateStatus;
    ShowError;
    Exit;
  end;

  if not ExecuteScript(BuildScript) then
  begin
    ShowError;
    Exit;
  end;

  // da qui il trigger esiste: si rilegge (la sessione avvisa le altre
  // finestre) e si apre come gli altri
  FSession.ReloadObject('TRIGGER', Name);
  OpenTrigger(Name);
  Result := True;
end;

function TzFbTriggerEditorFrame.CompileExisting(Force: Boolean; out Superseded: Boolean): Boolean;
var
  Script, Name, OldName: string;
begin
  Result := False;
  Superseded := False;

  // chi ha cambiato il trigger altrove dopo l'apertura va saputo prima di
  // sovrascriverlo, come in TzFbObjectEditor.Compile
  if not Force and FEditor.CheckSuperseded then
  begin
    Superseded := True;
    Exit;
  end;

  Script := BuildScript;

  if Trim(Script) = '' then
    Exit(True);

  Name := ScriptTriggerName;
  OldName := FEditor.ObjectName;

  if not ExecuteScript(Script) then
    Exit;

  // si rilegge il solo trigger (la sessione avvisa le altre finestre) e la
  // copia riparte dal database; con un nome cambiato a mano nel testo il
  // trigger compilato è un altro, e si apre quello
  Inc(FOwnReload);
  try
    FSession.ReloadObject('TRIGGER', Name);

    // nomi esatti (rilascio 043): "trg" e TRG sono due trigger
    if Name <> OldName then
    begin
      FSession.ReloadObject('TRIGGER', OldName);
      OpenTrigger(Name);
    end
    else
    begin
      try
        FEditor.Reload;
      except
        OpenTrigger(Name);
      end;
    end;
  finally
    Dec(FOwnReload);
  end;

  Result := True;
end;

function TzFbTriggerEditorFrame.Compile: Boolean;
var
  Superseded: Boolean;
begin
  Result := False;
  FGrid.HideEdit;

  if not (Trigger <> nil) or ReadOnly or not HasChanges then
    Exit;

  if IsNew then
    Result := CompileNew
  else
  begin
    Result := CompileExisting(False, Superseded);

    if Superseded then
    begin
      case Confirm('Il trigger ' + TriggerName + ' è cambiato nel database dopo l''apertura.' + sLineBreak + sLineBreak +
        'Sì = compila lo stesso, sovrascrivendo le modifiche fatte da altri' + sLineBreak +
        'No = ricarica dal database, perdendo le modifiche fatte qui' + sLineBreak + 'Annulla = non fa niente', [mbYes, mbNo, mbCancel],
        mtWarning) of
        mrYes:
          Result := CompileExisting(True, Superseded);
        mrNo:
          begin
            ReloadFromDatabase;
            Exit;
          end;
      else
        Exit;
      end;
    end;

    if not Result and (FScriptErrorText <> '') then
      ShowError;
  end;

  if Result and Assigned(FOnCompiled) then
    FOnCompiled(Self);
end;

procedure TzFbTriggerEditorFrame.Revert;
begin
  FGrid.HideEdit;

  if IsNew then
  begin
    FNewTrigger.Active := True;
    FNewTrigger.Position := 0;
    FNewTrigger.TriggerType := TriggerTypeCode(True, True, False, False);
    FNewTrigger.Description.Clear;
    FNewTrigger.Source.Text := DefaultTriggerSource;

    // il nome proposto torna a quello di BEFORE INSERT POSITION 0; uno
    // scelto dall'utente resta
    if not FNameChosen then
      FNewTrigger.Name := ProposedName;

    ResetText;

    FillControls;
    UpdateReadOnly;
    UpdateStatus;
    DoChanged;
  end
  else if Assigned(FEditor) then
  begin
    ResetText;

    Inc(FOwnReload);
    try
      FEditor.Revert;
    finally
      Dec(FOwnReload);
    end;
  end;
end;

procedure TzFbTriggerEditorFrame.ReloadFromDatabase;
var
  Name: string;
begin
  if IsNew or not Assigned(FSession) or not FSession.Connected then
    Exit;

  Name := TriggerName;

  if Name = '' then
    Exit;

  // la sessione rilegge il solo trigger e avvisa le altre finestre
  Inc(FOwnReload);
  try
    if not FSession.ReloadObject('TRIGGER', Name) then
    begin
      FreeAndNil(FEditor);
      FViewName := '';
      FReadOnlyReason := Name + ' non esiste più nel database';
      ResetText;
      FillControls;
      UpdateReadOnly;
      UpdateStatus;
      DoChanged;
      Exit;
    end;

    ResetText;

    if Assigned(FEditor) then
      FEditor.Reload
    else
      OpenTrigger(Name);
  finally
    Dec(FOwnReload);
  end;
end;

procedure TzFbTriggerEditorFrame.CompileExecute(Sender: TObject);
begin
  Compile;
end;

procedure TzFbTriggerEditorFrame.RevertExecute(Sender: TObject);
begin
  if not ConfirmYesNo('Annullare le modifiche al trigger ' + TriggerName + ' non ancora compilate?', mtWarning) then
    Exit;

  Revert;
end;

procedure TzFbTriggerEditorFrame.ReloadExecute(Sender: TObject);
begin
  if HasChanges and not ConfirmYesNo('Rileggere il trigger ' + TriggerName + ' dal database, scartando le modifiche non compilate?',
    mtWarning) then
    Exit;

  ReloadFromDatabase;
end;

procedure TzFbTriggerEditorFrame.RegenerateExecute(Sender: TObject);
begin
  RewriteHeader(True);
end;

end.
