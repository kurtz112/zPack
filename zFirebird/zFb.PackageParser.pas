// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-16
// ---------------------------------------------------------------------------
unit zFb.PackageParser;

// Lettore dell'intestazione e del corpo di un package di Firebird, per
// l'editor di package di zFbExpert (proposta del 2026-11-16).
//
// I due testi sono quelli che Firebird conserva in RDB$PACKAGES (e che
// TzmdPackage tiene in Header e Body): cominciano con BEGIN e finiscono con
// END, senza CREATE PACKAGE ... AS. Una AS iniziale e un ';' finale sono
// comunque accettati, per i testi incollati.
//
// Il lettore divide i testi in simboli (parole, nomi fra virgolette,
// stringhe, commenti, spazi, segni) e riconosce, al primo livello:
//   - nell'intestazione le dichiarazioni PROCEDURE/FUNCTION ... ;
//   - nel corpo le dichiarazioni anticipate (stessa forma) e le
//     implementazioni, da PROCEDURE/FUNCTION alla END che chiude il blocco
//     principale, sottoroutine DECLARE PROCEDURE/FUNCTION comprese.
// Non analizza il PSQL: dentro un'implementazione conta solo BEGIN, CASE ed
// END. Una routine pubblica e' una routine dichiarata nell'intestazione: e' la
// regola di Firebird (RDB$PRIVATE_FLAG la registra dopo la compilazione).
//
// Ogni elemento tiene la sua posizione nel testo: le operazioni di modifica
// (sostituire il testo di una routine, renderla pubblica o privata,
// riallineare la dichiarazione) restituiscono testi nuovi cambiando solo quei
// tratti, quindi il resto del package esce identico, commenti e spazi
// compresi.
//
// Valori predefiniti dei parametri: Firebird li vuole una volta sola, nella
// prima dichiarazione della routine (intestazione per le pubbliche, prima
// comparsa nel corpo per le private). Rendere pubblica una routine sposta i
// predefiniti dal corpo all'intestazione; renderla privata li riporta nel
// corpo.
//
// Senza dipendenze grafiche: si prova da console (banco
// D:\AI\SandBox\ProvaPackageParser).

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections;

type
  TzFbRoutineKind = (frkProcedure, frkFunction);

  // Tratto di testo: Start e' il primo carattere (base 1), Finish quello dopo
  // l'ultimo. Vuoto se Start = 0.
  TzFbTextRange = record
    Start: Integer;
    Finish: Integer;
    class function Create(aStart, aFinish: Integer): TzFbTextRange; static;
    class function Empty: TzFbTextRange; static;
    function IsEmpty: Boolean;
    function Length: Integer;
    function Contains(Position: Integer): Boolean;
  end;

  TzFbTextEdit = record
    Range: TzFbTextRange;
    NewText: string;
    class function Create(const aRange: TzFbTextRange; const aNewText: string): TzFbTextEdit; static;
  end;

  // Parametro d'ingresso di una firma.
  TzFbRoutineParam = record
    Name: string;
    // il parametro intero, predefinito compreso
    Range: TzFbTextRange;
    // da '=' o DEFAULT alla fine del valore, con gli spazi che lo precedono;
    // vuoto se il parametro non ha predefinito
    DefaultRange: TzFbTextRange;
  end;

  TzFbPackageItemKind = (pikDeclaration, pikForward, pikImplementation);

  // Una comparsa di una routine in uno dei due testi.
  TzFbPackageItem = class
  public
    ItemKind: TzFbPackageItemKind;
    Kind: TzFbRoutineKind;
    Name: string;
    // da PROCEDURE/FUNCTION al ';' o alla END finale
    Range: TzFbTextRange;
    // con i commenti scritti subito sopra (senza riga vuota in mezzo)
    EditRange: TzFbTextRange;
    // EditRange esteso a righe intere: dall'inizio della riga, a capo finale
    // compreso, se la routine non condivide le righe con altro testo
    FullRange: TzFbTextRange;
    // dalla parola chiave a prima di AS, EXTERNAL o ';'
    Signature: TzFbTextRange;
    Params: TArray<TzFbRoutineParam>;
    function ParamByName(const aName: string): Integer;
  end;

  TzFbPackageRoutine = class
  public
    Kind: TzFbRoutineKind;
    Name: string;
    // nell'intestazione: nil se la routine e' privata
    Declaration: TzFbPackageItem;
    // dichiarazione anticipata nel corpo, se c'e'
    ForwardItem: TzFbPackageItem;
    // implementazione nel corpo: nil se la routine e' solo dichiarata
    Implementation_: TzFbPackageItem;
    function IsPublic: Boolean;
    // prima comparsa nel corpo: la dichiarazione anticipata o l'implementazione
    function FirstBodyItem: TzFbPackageItem;
  end;

  TzFbPackageStructure = class
  private
    FHeader: string;
    FBody: string;
    FHeaderOk: Boolean;
    FBodyOk: Boolean;
    FHeaderError: string;
    FBodyError: string;
    FHeaderErrorPosition: Integer;
    FBodyErrorPosition: Integer;
    // posizione della END finale (0 se il testo non e' valido o e' vuoto)
    FHeaderEnd: Integer;
    FBodyEnd: Integer;
    FItems: TObjectList<TzFbPackageItem>;
    FRoutines: TObjectList<TzFbPackageRoutine>;
    FRoutineErrors: TStringList;
    function ParseText(const Text: string; InBody: Boolean; out EndPosition: Integer; out ErrorText: string; out ErrorPosition: Integer): Boolean;
    procedure LinkRoutines;
  public
    constructor Create(const aHeader, aBody: string);
    destructor Destroy; override;

    function Find(const aName: string): TzFbPackageRoutine;
    // routine il cui testo (commenti compresi) contiene la posizione
    function RoutineAt(InBody: Boolean; Position: Integer): TzFbPackageRoutine;

    // testo della routine per l'editor: implementazione con i commenti sopra
    function RoutineText(Routine: TzFbPackageRoutine): string;
    // chiave della firma per i confronti: senza commenti, spazi e predefiniti
    function SignatureKey(Item: TzFbPackageItem; WithDefaults: Boolean = False): string;
    // dichiarazione e implementazione hanno la stessa firma
    function SignaturesMatch(Routine: TzFbPackageRoutine): Boolean;
    // descrizione del problema di una routine, vuota se non ce n'e'
    function RoutineProblem(Routine: TzFbPackageRoutine): string;

    // Operazioni di modifica: restituiscono i testi nuovi e non cambiano
    // questa struttura, che va ricreata sui testi nuovi.
    function ReplaceRoutineText(Routine: TzFbPackageRoutine; const NewText: string): string;
    function MakePublic(Routine: TzFbPackageRoutine; out NewHeader, NewBody: string; out ErrorText: string): Boolean;
    function MakePrivate(Routine: TzFbPackageRoutine; out NewHeader, NewBody: string; out ErrorText: string): Boolean;
    // riscrive la dichiarazione dalla firma del corpo, tenendo i predefiniti
    // dell'intestazione
    function SyncDeclaration(Routine: TzFbPackageRoutine; out NewHeader: string; out ErrorText: string): Boolean;
    function DeleteRoutine(Routine: TzFbPackageRoutine; out NewHeader, NewBody: string): Boolean;
    // aggiunge in coda al corpo una routine vuota, e la dichiara se pubblica
    function AddRoutine(Kind: TzFbRoutineKind; const aName: string; aPublic: Boolean; out NewHeader, NewBody: string; out ErrorText: string): Boolean;

    property Header: string read FHeader;
    property Body: string read FBody;
    property HeaderOk: Boolean read FHeaderOk;
    property BodyOk: Boolean read FBodyOk;
    property HeaderError: string read FHeaderError;
    property BodyError: string read FBodyError;
    property HeaderErrorPosition: Integer read FHeaderErrorPosition;
    property BodyErrorPosition: Integer read FBodyErrorPosition;
    // problemi di collegamento (routine doppie, procedura e funzione con lo
    // stesso nome): la struttura resta leggibile ma non va modificata
    property RoutineErrors: TStringList read FRoutineErrors;
    // routine nell'ordine del corpo, poi quelle solo dichiarate
    property Routines: TObjectList<TzFbPackageRoutine> read FRoutines;
  end;

// applica le modifiche al testo, dall'ultima alla prima
function ApplyTextEdits(const Text: string; const Edits: array of TzFbTextEdit): string;

// riga (base 1) della posizione, e posizione del primo carattere della riga
function PositionToLine(const Text: string; Position: Integer): Integer;
function LineToPosition(const Text: string; Line: Integer): Integer;

// testo di una routine vuota
function RoutineTemplate(Kind: TzFbRoutineKind; const aName, Indent, LineBreak: string): string;

implementation

uses
  System.Character,
  System.Math,
  System.StrUtils,
  System.Generics.Defaults;

// ---------------------------------------------------------------------------
// Simboli
// ---------------------------------------------------------------------------

type
  TTokenKind = (tkSpace, tkComment, tkWord, tkQuoted, tkString, tkSymbol);

  TToken = record
    Kind: TTokenKind;
    Start: Integer;
    Finish: Integer;
    // parola in maiuscolo, segno, o testo del nome fra virgolette
    Value: string;
  end;

  TTokens = TArray<TToken>;

  TSignatureStop = (ssSemicolon, ssAs, ssExternal);

function IsWordChar(C: Char): Boolean;
begin
  Result := C.IsLetterOrDigit or (C = '_') or (C = '$');
end;

function IsSpaceChar(C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9) or (C = #10) or (C = #13) or (C = #$FEFF) or (C = #$A0);
end;

function Tokenize(const Text: string): TTokens;
var
  List: TList<TToken>;
  Index, Count, Start, Found: Integer;
  Current, Opening, Closing: Char;

  procedure Add(Kind: TTokenKind);
  var
    Token: TToken;
  begin
    Token.Kind := Kind;
    Token.Start := Start;
    Token.Finish := Index;

    case Kind of
      tkWord:
        Token.Value := UpperCase(Copy(Text, Start, Index - Start));
      tkQuoted:
        Token.Value := StringReplace(Copy(Text, Start + 1, Index - Start - 2), '""', '"', [rfReplaceAll]);
      tkSymbol:
        Token.Value := Text[Start];
    else
      Token.Value := '';
    end;

    List.Add(Token);
  end;

begin
  List := TList<TToken>.Create;
  try
    Count := Length(Text);
    Index := 1;

    while Index <= Count do
    begin
      Start := Index;
      Current := Text[Index];

      if IsSpaceChar(Current) then
      begin
        while (Index <= Count) and IsSpaceChar(Text[Index]) do
          Inc(Index);
        Add(tkSpace);
      end
      else if (Current = '-') and (Index < Count) and (Text[Index + 1] = '-') then
      begin
        // l'a capo resta fuori dal commento: va negli spazi che seguono
        while (Index <= Count) and (Text[Index] <> #10) and (Text[Index] <> #13) do
          Inc(Index);
        Add(tkComment);
      end
      else if (Current = '/') and (Index < Count) and (Text[Index + 1] = '*') then
      begin
        Found := PosEx('*/', Text, Index + 2);
        if Found = 0 then
          Index := Count + 1
        else
          Index := Found + 2;
        Add(tkComment);
      end
      else if Current = '''' then
      begin
        Inc(Index);
        while Index <= Count do
        begin
          if Text[Index] = '''' then
          begin
            if (Index < Count) and (Text[Index + 1] = '''') then
              Inc(Index, 2)
            else
            begin
              Inc(Index);
              Break;
            end;
          end
          else
            Inc(Index);
        end;
        Add(tkString);
      end
      else if Current = '"' then
      begin
        Inc(Index);
        while Index <= Count do
        begin
          if Text[Index] = '"' then
          begin
            if (Index < Count) and (Text[Index + 1] = '"') then
              Inc(Index, 2)
            else
            begin
              Inc(Index);
              Break;
            end;
          end
          else
            Inc(Index);
        end;
        Add(tkQuoted);
      end
      else if ((Current = 'q') or (Current = 'Q')) and (Index + 2 <= Count) and (Text[Index + 1] = '''') then
      begin
        // stringa con delimitatori alternativi: q'{...}', q'(...)', q'!...!'
        Opening := Text[Index + 2];
        case Opening of
          '(':
            Closing := ')';
          '[':
            Closing := ']';
          '{':
            Closing := '}';
          '<':
            Closing := '>';
        else
          Closing := Opening;
        end;

        Found := PosEx(Closing + '''', Text, Index + 3);
        if Found = 0 then
          Index := Count + 1
        else
          Index := Found + 2;
        Add(tkString);
      end
      else if IsWordChar(Current) then
      begin
        while (Index <= Count) and IsWordChar(Text[Index]) do
          Inc(Index);
        Add(tkWord);
      end
      else
      begin
        Inc(Index);
        Add(tkSymbol);
      end;
    end;

    Result := List.ToArray;
  finally
    FreeAndNil(List);
  end;
end;

function IsSignificant(const Token: TToken): Boolean;
begin
  Result := not (Token.Kind in [tkSpace, tkComment]);
end;

function NextSignificant(const Tokens: TTokens; From: Integer): Integer;
begin
  Result := From;
  while (Result < Length(Tokens)) and not IsSignificant(Tokens[Result]) do
    Inc(Result);
end;

function NextSignificantBackward(const Tokens: TTokens; From: Integer): Integer;
begin
  Result := From;
  while (Result > 0) and not IsSignificant(Tokens[Result]) do
    Dec(Result);
end;

function IsWord(const Token: TToken; const Value: string): Boolean;
begin
  Result := (Token.Kind = tkWord) and (Token.Value = Value);
end;

function IsSymbol(const Token: TToken; const Value: string): Boolean;
begin
  Result := (Token.Kind = tkSymbol) and (Token.Value = Value);
end;

function TokenName(const Token: TToken): string;
begin
  // un nome fra virgolette conta le maiuscole, gli altri no
  if Token.Kind = tkQuoted then
    Result := Token.Value
  else
    Result := UpperCase(Token.Value);
end;

// ---------------------------------------------------------------------------
// Testo
// ---------------------------------------------------------------------------

function LineBreakOf(const Text: string): string;
begin
  if Pos(#13#10, Text) > 0 then
    Result := #13#10
  else if Pos(#10, Text) > 0 then
    Result := #10
  else
    Result := sLineBreak;
end;

// inizio della riga della posizione, se prima ci sono solo spazi; altrimenti 0
function LineStartIfBlankBefore(const Text: string; Position: Integer): Integer;
var
  Index: Integer;
begin
  Index := Position - 1;
  while (Index >= 1) and ((Text[Index] = ' ') or (Text[Index] = #9)) do
    Dec(Index);

  if (Index < 1) or (Text[Index] = #10) or (Text[Index] = #13) then
    Result := Index + 1
  else
    Result := 0;
end;

// posizione dopo l'a capo della riga, se dopo la posizione ci sono solo spazi;
// altrimenti 0
function LineEndIfBlankAfter(const Text: string; Position: Integer): Integer;
var
  Index, Count: Integer;
begin
  Count := Length(Text);
  Index := Position;
  while (Index <= Count) and ((Text[Index] = ' ') or (Text[Index] = #9)) do
    Inc(Index);

  if Index > Count then
    Exit(Index);

  if Text[Index] = #13 then
  begin
    Inc(Index);
    if (Index <= Count) and (Text[Index] = #10) then
      Inc(Index);
    Result := Index;
  end
  else if Text[Index] = #10 then
    Result := Index + 1
  else
    Result := 0;
end;

// rientro della riga della posizione (gli spazi prima), se prima c'e' solo quello
function IndentAt(const Text: string; Position: Integer): string;
var
  LineStart: Integer;
begin
  LineStart := LineStartIfBlankBefore(Text, Position);
  if LineStart > 0 then
    Result := Copy(Text, LineStart, Position - LineStart)
  else
    Result := '';
end;

// sposta il rientro delle righe dopo la prima
function ShiftContinuationLines(const Text: string; Shift: Integer): string;
var
  Lines: TArray<string>;
  Index, Remove: Integer;
begin
  if Shift = 0 then
    Exit(Text);

  Lines := Text.Split([#10]);
  for Index := 1 to High(Lines) do
  begin
    if Shift > 0 then
    begin
      if Trim(Lines[Index]) <> '' then
        Lines[Index] := StringOfChar(' ', Shift) + Lines[Index];
    end
    else
    begin
      Remove := 0;
      while (Remove < -Shift) and (Remove < Length(Lines[Index])) and (Lines[Index][Remove + 1] = ' ') do
        Inc(Remove);
      Lines[Index] := Copy(Lines[Index], Remove + 1, MaxInt);
    end;
  end;

  Result := string.Join(#10, Lines);
end;

// tratto da togliere per eliminare un elemento a righe intere: se resta una
// riga vuota sopra e una sotto, si toglie anche quella sotto
function RemovalRange(const Text: string; const FullRange: TzFbTextRange): TzFbTextRange;
var
  Before, After: Integer;
begin
  Result := FullRange;

  if LineStartIfBlankBefore(Text, FullRange.Start) <> FullRange.Start then
    Exit;

  // riga precedente vuota?
  Before := FullRange.Start - 1;
  if (Before >= 1) and (Text[Before] = #10) then
    Dec(Before);
  if (Before >= 1) and (Text[Before] = #13) then
    Dec(Before);
  while (Before >= 1) and ((Text[Before] = ' ') or (Text[Before] = #9)) do
    Dec(Before);
  // la riga sopra non e' vuota: si toglie la riga vuota sotto solo se sopra
  // c'e' la BEGIN dell'involucro, perche' l'elemento tolto era il primo
  if (Before >= 1) and (Text[Before] <> #10) and (Text[Before] <> #13) and not EndsText('BEGIN', TrimRight(Copy(Text, 1, FullRange.Start - 1))) then
    Exit;

  // riga seguente vuota?
  After := LineEndIfBlankAfter(Text, FullRange.Finish);
  if (After > FullRange.Finish) and (After - 1 <= Length(Text)) and ((Text[After - 1] = #10) or (Text[After - 1] = #13)) then
    Result.Finish := After;
end;

function ApplyTextEdits(const Text: string; const Edits: array of TzFbTextEdit): string;
var
  Sorted: TArray<TzFbTextEdit>;
  Index: Integer;
begin
  SetLength(Sorted, Length(Edits));
  for Index := 0 to High(Edits) do
    Sorted[Index] := Edits[Index];

  TArray.Sort<TzFbTextEdit>(Sorted, TComparer<TzFbTextEdit>.Construct(
    function(const Left, Right: TzFbTextEdit): Integer
    begin
      Result := Right.Range.Start - Left.Range.Start;
    end));

  Result := Text;
  for Index := 0 to High(Sorted) do
    Result := Copy(Result, 1, Sorted[Index].Range.Start - 1) + Sorted[Index].NewText + Copy(Result, Sorted[Index].Range.Finish, MaxInt);
end;

function PositionToLine(const Text: string; Position: Integer): Integer;
var
  Index: Integer;
begin
  Result := 1;
  for Index := 1 to Min(Position - 1, Length(Text)) do
    if Text[Index] = #10 then
      Inc(Result);
end;

function LineToPosition(const Text: string; Line: Integer): Integer;
var
  Current: Integer;
begin
  Result := 1;
  Current := 1;
  while (Current < Line) and (Result <= Length(Text)) do
  begin
    if Text[Result] = #10 then
      Inc(Current);
    Inc(Result);
  end;
end;

function RoutineTemplate(Kind: TzFbRoutineKind; const aName, Indent, LineBreak: string): string;
begin
  if Kind = frkFunction then
    Result := Indent + 'FUNCTION ' + aName + LineBreak + //
      Indent + 'RETURNS INTEGER' + LineBreak + //
      Indent + 'AS' + LineBreak + //
      Indent + 'BEGIN' + LineBreak + //
      Indent + '  RETURN NULL;' + LineBreak + //
      Indent + 'END'
  else
    Result := Indent + 'PROCEDURE ' + aName + LineBreak + //
      Indent + 'AS' + LineBreak + //
      Indent + 'BEGIN' + LineBreak + //
      Indent + 'END';
end;

// ---------------------------------------------------------------------------
// TzFbTextRange, TzFbTextEdit
// ---------------------------------------------------------------------------

class function TzFbTextRange.Create(aStart, aFinish: Integer): TzFbTextRange;
begin
  Result.Start := aStart;
  Result.Finish := aFinish;
end;

class function TzFbTextRange.Empty: TzFbTextRange;
begin
  Result.Start := 0;
  Result.Finish := 0;
end;

function TzFbTextRange.IsEmpty: Boolean;
begin
  Result := Start = 0;
end;

function TzFbTextRange.Length: Integer;
begin
  if Start = 0 then
    Result := 0
  else
    Result := Finish - Start;
end;

function TzFbTextRange.Contains(Position: Integer): Boolean;
begin
  Result := (Start > 0) and (Position >= Start) and (Position < Finish);
end;

class function TzFbTextEdit.Create(const aRange: TzFbTextRange; const aNewText: string): TzFbTextEdit;
begin
  Result.Range := aRange;
  Result.NewText := aNewText;
end;

// ---------------------------------------------------------------------------
// TzFbPackageItem, TzFbPackageRoutine
// ---------------------------------------------------------------------------

function TzFbPackageItem.ParamByName(const aName: string): Integer;
var
  Index: Integer;
begin
  for Index := 0 to High(Params) do
    if Params[Index].Name = aName then
      Exit(Index);
  Result := -1;
end;

function TzFbPackageRoutine.IsPublic: Boolean;
begin
  Result := Assigned(Declaration);
end;

function BodyItems(Routine: TzFbPackageRoutine): TArray<TzFbPackageItem>;
begin
  Result := nil;
  if Assigned(Routine.ForwardItem) then
    Result := Result + [Routine.ForwardItem];
  if Assigned(Routine.Implementation_) then
    Result := Result + [Routine.Implementation_];
end;

function TzFbPackageRoutine.FirstBodyItem: TzFbPackageItem;
begin
  if Assigned(ForwardItem) then
    Result := ForwardItem
  else
    Result := Implementation_;
end;

// ---------------------------------------------------------------------------
// Lettura
// ---------------------------------------------------------------------------

type
  EPackageParse = class(Exception)
  public
    Position: Integer;
    constructor CreatePosition(const aMessage: string; aPosition: Integer);
  end;

constructor EPackageParse.CreatePosition(const aMessage: string; aPosition: Integer);
begin
  inherited Create(aMessage);
  Position := aPosition;
end;

procedure Fail(const Tokens: TTokens; Index: Integer; const Message: string);
var
  Position: Integer;
begin
  if Index < Length(Tokens) then
    Position := Tokens[Index].Start
  else if Length(Tokens) > 0 then
    Position := Tokens[High(Tokens)].Finish
  else
    Position := 1;

  raise EPackageParse.CreatePosition(Message, Position);
end;

// Firma da PROCEDURE/FUNCTION fino al primo ';', AS o EXTERNAL fuori dalle
// parentesi. Raccoglie i parametri d'ingresso, cioe' la prima parentesi
// subito dopo il nome.
procedure ParseSignature(const Tokens: TTokens; Keyword: Integer; Item: TzFbPackageItem; out StopIndex: Integer; out Stop: TSignatureStop);
var
  Index, Depth, LastSignificant, FirstAfterName, ParamStart, ParamLast, DefaultStart: Integer;
  InParams, ParamsDone, IsOpen, IsClose: Boolean;
  Params: TList<TzFbRoutineParam>;
  Token: TToken;

  procedure CloseParam;
  var
    Param: TzFbRoutineParam;
    SpaceBefore: Integer;
  begin
    if ParamStart >= 0 then
    begin
      Param.Name := TokenName(Tokens[ParamStart]);
      Param.Range := TzFbTextRange.Create(Tokens[ParamStart].Start, Tokens[ParamLast].Finish);

      if DefaultStart >= 0 then
      begin
        SpaceBefore := DefaultStart - 1;
        if (SpaceBefore >= 0) and (Tokens[SpaceBefore].Kind = tkSpace) then
          Param.DefaultRange := TzFbTextRange.Create(Tokens[SpaceBefore].Start, Tokens[ParamLast].Finish)
        else
          Param.DefaultRange := TzFbTextRange.Create(Tokens[DefaultStart].Start, Tokens[ParamLast].Finish);
      end
      else
        Param.DefaultRange := TzFbTextRange.Empty;

      Params.Add(Param);
    end;

    ParamStart := -1;
    DefaultStart := -1;
  end;

begin
  if IsWord(Tokens[Keyword], 'FUNCTION') then
    Item.Kind := frkFunction
  else
    Item.Kind := frkProcedure;

  Index := NextSignificant(Tokens, Keyword + 1);
  if (Index >= Length(Tokens)) or not (Tokens[Index].Kind in [tkWord, tkQuoted]) then
    Fail(Tokens, Index, 'Manca il nome della routine.');

  Item.Name := TokenName(Tokens[Index]);
  LastSignificant := Index;

  Index := NextSignificant(Tokens, Index + 1);
  FirstAfterName := Index;

  Depth := 0;
  InParams := False;
  ParamsDone := False;
  ParamStart := -1;
  ParamLast := -1;
  DefaultStart := -1;

  Params := TList<TzFbRoutineParam>.Create;
  try
    while True do
    begin
      if Index >= Length(Tokens) then
        Fail(Tokens, Index, 'La firma di ' + Item.Name + ' non finisce.');

      Token := Tokens[Index];

      if Depth = 0 then
      begin
        if IsSymbol(Token, ';') then
        begin
          Stop := ssSemicolon;
          Break;
        end;

        if IsWord(Token, 'AS') then
        begin
          Stop := ssAs;
          Break;
        end;

        if IsWord(Token, 'EXTERNAL') then
        begin
          Stop := ssExternal;
          Break;
        end;

        if IsWord(Token, 'BEGIN') or IsWord(Token, 'END') or IsWord(Token, 'PROCEDURE') or IsWord(Token, 'FUNCTION') then
          Fail(Tokens, Index, 'La firma di ' + Item.Name + ' non finisce con '';'' o AS.');
      end;

      IsOpen := IsSymbol(Token, '(');
      IsClose := IsSymbol(Token, ')');

      if InParams then
      begin
        if (Depth = 1) and IsClose then
        begin
          CloseParam;
          InParams := False;
          ParamsDone := True;
        end
        else if (Depth = 1) and IsSymbol(Token, ',') then
          CloseParam
        else
        begin
          if ParamStart < 0 then
            ParamStart := Index;

          if (Depth = 1) and (DefaultStart < 0) and (IsSymbol(Token, '=') or IsWord(Token, 'DEFAULT')) then
            DefaultStart := Index;

          ParamLast := Index;
        end;
      end;

      if IsOpen then
      begin
        Inc(Depth);
        if (Depth = 1) and not ParamsDone and (Index = FirstAfterName) then
        begin
          InParams := True;
          ParamStart := -1;
          DefaultStart := -1;
        end;
      end
      else if IsClose then
      begin
        Dec(Depth);
        if Depth < 0 then
          Fail(Tokens, Index, 'Parentesi chiusa in più nella firma di ' + Item.Name + '.');
      end;

      LastSignificant := Index;
      Index := NextSignificant(Tokens, Index + 1);
    end;

    Item.Signature := TzFbTextRange.Create(Tokens[Keyword].Start, Tokens[LastSignificant].Finish);
    Item.Params := Params.ToArray;
    StopIndex := Index;
  finally
    FreeAndNil(Params);
  end;
end;

// Corpo di una routine dopo AS: dichiarazioni, sottoroutine e blocco
// principale. Finisce alla END che chiude un BEGIN di primo livello quando
// dopo non c'e' un'altra DECLARE o un altro BEGIN (dopo una sottoroutine
// viene sempre una delle due).
function ScanModuleBody(const Tokens: TTokens; AsIndex: Integer; const aName: string): Integer;
var
  Index, Following: Integer;
  Stack: TStack<string>;
  Opened: string;
begin
  Stack := TStack<string>.Create;
  try
    Index := NextSignificant(Tokens, AsIndex + 1);

    while Index < Length(Tokens) do
    begin
      if IsWord(Tokens[Index], 'BEGIN') or IsWord(Tokens[Index], 'CASE') then
        Stack.Push(Tokens[Index].Value)
      else if IsWord(Tokens[Index], 'END') then
      begin
        if Stack.Count = 0 then
          Fail(Tokens, Index, 'END senza BEGIN in ' + aName + '.');

        Opened := Stack.Pop;

        if (Opened = 'BEGIN') and (Stack.Count = 0) then
        begin
          Following := NextSignificant(Tokens, Index + 1);
          if (Following < Length(Tokens)) and (IsWord(Tokens[Following], 'DECLARE') or IsWord(Tokens[Following], 'BEGIN')) then
          begin
            Index := Following;
            Continue;
          end;

          Exit(Index);
        end;
      end
      else if (Stack.Count = 0) and (IsWord(Tokens[Index], 'PROCEDURE') or IsWord(Tokens[Index], 'FUNCTION')) then
      begin
        // una routine nuova prima del blocco principale: manca BEGIN ... END,
        // a meno che sia una sottoroutine (DECLARE PROCEDURE)
        if (Index = 0) or not IsWord(Tokens[NextSignificantBackward(Tokens, Index - 1)], 'DECLARE') then
          Fail(Tokens, Index, 'Manca il blocco BEGIN ... END di ' + aName + '.');
      end;

      Index := NextSignificant(Tokens, Index + 1);
    end;

    Fail(Tokens, Index, 'Il corpo di ' + aName + ' non finisce.');
    Result := -1;
  finally
    FreeAndNil(Stack);
  end;
end;

// Tratti dell'elemento con i commenti attaccati sopra: un commento conta se
// comincia la sua riga e fra lui e l'elemento non c'e' una riga vuota.
procedure SetItemRanges(const Text: string; const Tokens: TTokens; Keyword: Integer; Item: TzFbPackageItem);
var
  Index, EditStart, LineStart, LineEnd, Breaks, Position: Integer;
begin
  EditStart := Item.Range.Start;
  Index := Keyword - 1;

  while Index >= 1 do
  begin
    if Tokens[Index].Kind <> tkSpace then
      Break;

    Breaks := 0;
    for Position := Tokens[Index].Start to Tokens[Index].Finish - 1 do
      if Text[Position] = #10 then
        Inc(Breaks);

    if Breaks <> 1 then
      Break;

    if Tokens[Index - 1].Kind <> tkComment then
      Break;

    if LineStartIfBlankBefore(Text, Tokens[Index - 1].Start) = 0 then
      Break;

    EditStart := Tokens[Index - 1].Start;
    Index := Index - 2;
  end;

  Item.EditRange := TzFbTextRange.Create(EditStart, Item.Range.Finish);

  LineStart := LineStartIfBlankBefore(Text, EditStart);
  LineEnd := LineEndIfBlankAfter(Text, Item.Range.Finish);

  if (LineStart > 0) and (LineEnd > 0) then
    Item.FullRange := TzFbTextRange.Create(LineStart, LineEnd)
  else
    Item.FullRange := Item.EditRange;
end;

// ---------------------------------------------------------------------------
// TzFbPackageStructure
// ---------------------------------------------------------------------------

constructor TzFbPackageStructure.Create(const aHeader, aBody: string);
begin
  inherited Create;

  FHeader := aHeader;
  FBody := aBody;
  FItems := TObjectList<TzFbPackageItem>.Create(True);
  FRoutines := TObjectList<TzFbPackageRoutine>.Create(True);
  FRoutineErrors := TStringList.Create;

  FHeaderOk := ParseText(FHeader, False, FHeaderEnd, FHeaderError, FHeaderErrorPosition);
  FBodyOk := ParseText(FBody, True, FBodyEnd, FBodyError, FBodyErrorPosition);

  LinkRoutines;
end;

destructor TzFbPackageStructure.Destroy;
begin
  FreeAndNil(FRoutines);
  FreeAndNil(FItems);
  FreeAndNil(FRoutineErrors);

  inherited;
end;

function TzFbPackageStructure.ParseText(const Text: string; InBody: Boolean; out EndPosition: Integer; out ErrorText: string; out ErrorPosition: Integer): Boolean;
var
  Tokens: TTokens;
  Index, StopIndex, Last, Depth: Integer;
  Stop: TSignatureStop;
  Item: TzFbPackageItem;
  Parsed: TList<TzFbPackageItem>;
begin
  EndPosition := 0;
  ErrorText := '';
  ErrorPosition := 0;

  // un testo vuoto e' un package senza intestazione o senza corpo
  if Trim(Text) = '' then
    Exit(True);

  Tokens := Tokenize(Text);
  Parsed := TList<TzFbPackageItem>.Create;
  try
    try
      Index := NextSignificant(Tokens, 0);
      if (Index < Length(Tokens)) and IsWord(Tokens[Index], 'AS') then
        Index := NextSignificant(Tokens, Index + 1);

      if (Index >= Length(Tokens)) or not IsWord(Tokens[Index], 'BEGIN') then
        Fail(Tokens, Index, 'Il testo deve cominciare con BEGIN.');

      Index := NextSignificant(Tokens, Index + 1);

      while True do
      begin
        if Index >= Length(Tokens) then
          Fail(Tokens, Index, 'Manca la END finale.');

        if IsWord(Tokens[Index], 'END') then
        begin
          EndPosition := Tokens[Index].Start;
          Last := NextSignificant(Tokens, Index + 1);
          if (Last < Length(Tokens)) and IsSymbol(Tokens[Last], ';') then
            Last := NextSignificant(Tokens, Last + 1);
          if Last < Length(Tokens) then
            Fail(Tokens, Last, 'Testo dopo la END finale.');
          Break;
        end;

        if IsSymbol(Tokens[Index], ';') then
        begin
          Index := NextSignificant(Tokens, Index + 1);
          Continue;
        end;

        if not (IsWord(Tokens[Index], 'PROCEDURE') or IsWord(Tokens[Index], 'FUNCTION')) then
          Fail(Tokens, Index, 'Atteso PROCEDURE, FUNCTION o END.');

        Item := TzFbPackageItem.Create;
        Parsed.Add(Item);
        ParseSignature(Tokens, Index, Item, StopIndex, Stop);

        case Stop of
          ssSemicolon:
            begin
              if InBody then
                Item.ItemKind := pikForward
              else
                Item.ItemKind := pikDeclaration;
              Last := StopIndex;
            end;
          ssAs:
            begin
              if not InBody then
                Fail(Tokens, StopIndex, 'Nell''intestazione ' + Item.Name + ' ha AS: l''implementazione va nel corpo.');
              Item.ItemKind := pikImplementation;
              Last := ScanModuleBody(Tokens, StopIndex, Item.Name);
            end;
        else
          begin
            if not InBody then
              Fail(Tokens, StopIndex, 'Nell''intestazione ' + Item.Name + ' ha EXTERNAL: va nel corpo.');
            Item.ItemKind := pikImplementation;
            // routine esterna: fino al ';' fuori dalle parentesi
            Last := StopIndex;
            Depth := 0;
            while (Last < Length(Tokens)) and not ((Depth = 0) and IsSymbol(Tokens[Last], ';')) do
            begin
              if IsSymbol(Tokens[Last], '(') then
                Inc(Depth)
              else if IsSymbol(Tokens[Last], ')') then
                Dec(Depth);
              Last := NextSignificant(Tokens, Last + 1);
            end;
            if Last >= Length(Tokens) then
              Fail(Tokens, Last, 'La routine esterna ' + Item.Name + ' non finisce con '';''.');
          end;
        end;

        Item.Range := TzFbTextRange.Create(Tokens[Index].Start, Tokens[Last].Finish);
        SetItemRanges(Text, Tokens, Index, Item);

        Index := NextSignificant(Tokens, Last + 1);
      end;

      // solo un testo letto per intero entra nella struttura
      for Item in Parsed do
        FItems.Add(Item);
      Parsed.Clear;
      Result := True;
    except
      on Error: EPackageParse do
      begin
        ErrorText := Error.Message;
        ErrorPosition := Error.Position;
        EndPosition := 0;
        Result := False;
      end;
    end;
  finally
    for Item in Parsed do
      Item.Free;
    FreeAndNil(Parsed);
  end;
end;

procedure TzFbPackageStructure.LinkRoutines;
var
  Item: TzFbPackageItem;
  Routine: TzFbPackageRoutine;

  function Obtain(Item: TzFbPackageItem): TzFbPackageRoutine;
  begin
    Result := Find(Item.Name);
    if not Assigned(Result) then
    begin
      Result := TzFbPackageRoutine.Create;
      Result.Kind := Item.Kind;
      Result.Name := Item.Name;
      FRoutines.Add(Result);
    end
    else if Result.Kind <> Item.Kind then
      FRoutineErrors.Add(Item.Name + ': procedura e funzione con lo stesso nome.');
  end;

begin
  // prima il corpo, per avere le routine nell'ordine delle implementazioni
  for Item in FItems do
    if Item.ItemKind <> pikDeclaration then
    begin
      Routine := Obtain(Item);
      if Item.ItemKind = pikForward then
      begin
        if Assigned(Routine.ForwardItem) then
          FRoutineErrors.Add(Item.Name + ': dichiarata due volte nel corpo.')
        else
          Routine.ForwardItem := Item;
      end
      else if Assigned(Routine.Implementation_) then
        FRoutineErrors.Add(Item.Name + ': implementata due volte.')
      else
        Routine.Implementation_ := Item;
    end;

  for Item in FItems do
    if Item.ItemKind = pikDeclaration then
    begin
      Routine := Obtain(Item);
      if Assigned(Routine.Declaration) then
        FRoutineErrors.Add(Item.Name + ': dichiarata due volte nell''intestazione.')
      else
        Routine.Declaration := Item;
    end;
end;

function TzFbPackageStructure.Find(const aName: string): TzFbPackageRoutine;
var
  Routine: TzFbPackageRoutine;
begin
  for Routine in FRoutines do
    if Routine.Name = aName then
      Exit(Routine);
  Result := nil;
end;

function TzFbPackageStructure.RoutineAt(InBody: Boolean; Position: Integer): TzFbPackageRoutine;
var
  Routine: TzFbPackageRoutine;
begin
  for Routine in FRoutines do
    if InBody then
    begin
      if Assigned(Routine.Implementation_) and Routine.Implementation_.EditRange.Contains(Position) then
        Exit(Routine);
      if Assigned(Routine.ForwardItem) and Routine.ForwardItem.EditRange.Contains(Position) then
        Exit(Routine);
    end
    else if Assigned(Routine.Declaration) and Routine.Declaration.EditRange.Contains(Position) then
      Exit(Routine);
  Result := nil;
end;

function TzFbPackageStructure.RoutineText(Routine: TzFbPackageRoutine): string;
begin
  if Assigned(Routine) and Assigned(Routine.Implementation_) then
    Result := Copy(FBody, Routine.Implementation_.EditRange.Start, Routine.Implementation_.EditRange.Length)
  else
    Result := '';
end;

function TzFbPackageStructure.SignatureKey(Item: TzFbPackageItem; WithDefaults: Boolean): string;
var
  Source, Signature: string;
  Edits: TArray<TzFbTextEdit>;
  Index, Count, First, Second: Integer;
  Tokens: TTokens;
  Token: TToken;
  Builder: TStringBuilder;
begin
  if Item.ItemKind = pikDeclaration then
    Source := FHeader
  else
    Source := FBody;

  // i predefiniti si tolgono sul testo intero, dove valgono le posizioni
  Count := 0;
  SetLength(Edits, Length(Item.Params));
  if not WithDefaults then
    for Index := 0 to High(Item.Params) do
      if not Item.Params[Index].DefaultRange.IsEmpty then
      begin
        Edits[Count] := TzFbTextEdit.Create(Item.Params[Index].DefaultRange, '');
        Inc(Count);
      end;
  SetLength(Edits, Count);

  Signature := Copy(Source, Item.Signature.Start, Item.Signature.Length);
  if Count > 0 then
  begin
    for Index := 0 to High(Edits) do
    begin
      Edits[Index].Range.Start := Edits[Index].Range.Start - Item.Signature.Start + 1;
      Edits[Index].Range.Finish := Edits[Index].Range.Finish - Item.Signature.Start + 1;
    end;
    Signature := ApplyTextEdits(Signature, Edits);
  end;

  Tokens := Tokenize(Signature);
  Builder := TStringBuilder.Create;
  try
    // parentesi vuote dopo il nome: FUNCTION F() e FUNCTION F sono la stessa firma
    First := NextSignificant(Tokens, 0);
    First := NextSignificant(Tokens, First + 1);
    First := NextSignificant(Tokens, First + 1);
    Second := NextSignificant(Tokens, First + 1);
    if (Second < Length(Tokens)) and IsSymbol(Tokens[First], '(') and IsSymbol(Tokens[Second], ')') then
    begin
      Tokens[First].Kind := tkSpace;
      Tokens[Second].Kind := tkSpace;
    end;

    for Token in Tokens do
    begin
      if not IsSignificant(Token) then
        Continue;

      if Builder.Length > 0 then
        Builder.Append(' ');

      case Token.Kind of
        tkWord, tkSymbol:
          Builder.Append(Token.Value);
        tkQuoted:
          Builder.Append('"' + Token.Value + '"');
      else
        Builder.Append(Copy(Signature, Token.Start, Token.Finish - Token.Start));
      end;
    end;
    Result := Builder.ToString;
  finally
    FreeAndNil(Builder);
  end;
end;

function TzFbPackageStructure.SignaturesMatch(Routine: TzFbPackageRoutine): Boolean;
var
  Item: TzFbPackageItem;
begin
  Result := True;

  if not Assigned(Routine.Declaration) then
    Exit;

  for Item in BodyItems(Routine) do
    if (SignatureKey(Item) <> SignatureKey(Routine.Declaration)) then
      Exit(False);
end;

function TzFbPackageStructure.RoutineProblem(Routine: TzFbPackageRoutine): string;
begin
  if not Assigned(Routine.Implementation_) then
    Result := 'senza implementazione'
  else if not SignaturesMatch(Routine) then
    Result := 'firma diversa dall''intestazione'
  else
    Result := '';
end;

function TzFbPackageStructure.ReplaceRoutineText(Routine: TzFbPackageRoutine; const NewText: string): string;
begin
  if not Assigned(Routine.Implementation_) then
    Exit(FBody);

  Result := ApplyTextEdits(FBody, [TzFbTextEdit.Create(Routine.Implementation_.EditRange, NewText)]);
end;

function TzFbPackageStructure.MakePublic(Routine: TzFbPackageRoutine; out NewHeader, NewBody: string; out ErrorText: string): Boolean;
var
  Source: TzFbPackageItem;
  Declaration, Indent, LineBreak: string;
  Edits: TList<TzFbTextEdit>;
  Item: TzFbPackageItem;
  Index, Position, RoutineIndex: Integer;
  Before, After: TzFbPackageRoutine;
begin
  NewHeader := FHeader;
  NewBody := FBody;
  ErrorText := '';

  if not (FHeaderOk and FBodyOk) or (FRoutineErrors.Count > 0) then
    Exit(False);

  if Routine.IsPublic then
    Exit(True);

  Source := Routine.FirstBodyItem;
  if not Assigned(Source) then
  begin
    ErrorText := Routine.Name + ' non è nel corpo.';
    Exit(False);
  end;

  LineBreak := LineBreakOf(FBody + FHeader);

  // la routine pubblica che la precede nel corpo, o in mancanza la seguente
  Before := nil;
  After := nil;
  RoutineIndex := FRoutines.IndexOf(Routine);
  for Index := RoutineIndex - 1 downto 0 do
    if FRoutines[Index].IsPublic then
    begin
      Before := FRoutines[Index];
      Break;
    end;
  if not Assigned(Before) then
    for Index := RoutineIndex + 1 to FRoutines.Count - 1 do
      if FRoutines[Index].IsPublic then
      begin
        After := FRoutines[Index];
        Break;
      end;

  if Assigned(Before) then
    Indent := IndentAt(FHeader, Before.Declaration.Range.Start)
  else if Assigned(After) then
    Indent := IndentAt(FHeader, After.Declaration.Range.Start)
  else
    Indent := '  ';

  Declaration := Copy(FBody, Source.Signature.Start, Source.Signature.Length);
  Declaration := ShiftContinuationLines(Declaration, Length(Indent) - Length(IndentAt(FBody, Source.Range.Start)));
  Declaration := Indent + Declaration + ';';

  if Assigned(Before) then
  begin
    Position := Before.Declaration.FullRange.Finish;
    if (Position > 1) and (FHeader[Position - 1] <> #10) then
      NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(TzFbTextRange.Create(Position, Position), LineBreak + LineBreak + Declaration)])
    else
      NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(TzFbTextRange.Create(Position, Position), LineBreak + Declaration + LineBreak)]);
  end
  else if Assigned(After) then
  begin
    Position := After.Declaration.FullRange.Start;
    NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(TzFbTextRange.Create(Position, Position), Declaration + LineBreak + LineBreak)]);
  end
  else if Trim(FHeader) = '' then
    // intestazione vuota (package nuovo): l'involucro con la dichiarazione
    NewHeader := 'BEGIN' + LineBreak + Declaration + LineBreak + 'END'
  else
  begin
    // nessuna dichiarazione: prima della END finale, a inizio riga se si puo'
    Position := LineStartIfBlankBefore(FHeader, FHeaderEnd);
    if Position > 0 then
      NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(TzFbTextRange.Create(Position, Position), Declaration + LineBreak)])
    else
      NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(TzFbTextRange.Create(FHeaderEnd, FHeaderEnd), LineBreak + Declaration + LineBreak)]);
  end;

  // i predefiniti passano all'intestazione: nel corpo si tolgono
  Edits := TList<TzFbTextEdit>.Create;
  try
    for Item in BodyItems(Routine) do
        for Index := 0 to High(Item.Params) do
          if not Item.Params[Index].DefaultRange.IsEmpty then
            Edits.Add(TzFbTextEdit.Create(Item.Params[Index].DefaultRange, ''));

    NewBody := ApplyTextEdits(FBody, Edits.ToArray);
  finally
    FreeAndNil(Edits);
  end;

  Result := True;
end;

function TzFbPackageStructure.MakePrivate(Routine: TzFbPackageRoutine; out NewHeader, NewBody: string; out ErrorText: string): Boolean;
var
  Target: TzFbPackageItem;
  Edits: TList<TzFbTextEdit>;
  Index, BodyParam: Integer;
  Param: TzFbRoutineParam;
begin
  NewHeader := FHeader;
  NewBody := FBody;
  ErrorText := '';

  if not (FHeaderOk and FBodyOk) or (FRoutineErrors.Count > 0) then
    Exit(False);

  if not Routine.IsPublic then
    Exit(True);

  Target := Routine.FirstBodyItem;
  if not Assigned(Target) then
  begin
    ErrorText := Routine.Name + ' è solo dichiarata: togliendo la dichiarazione sparirebbe.';
    Exit(False);
  end;

  NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(RemovalRange(FHeader, Routine.Declaration.FullRange), '')]);

  // i predefiniti dell'intestazione passano alla prima comparsa nel corpo
  Edits := TList<TzFbTextEdit>.Create;
  try
    for Index := 0 to High(Routine.Declaration.Params) do
    begin
      Param := Routine.Declaration.Params[Index];
      if Param.DefaultRange.IsEmpty then
        Continue;

      BodyParam := Target.ParamByName(Param.Name);
      if (BodyParam >= 0) and Target.Params[BodyParam].DefaultRange.IsEmpty then
        Edits.Add(TzFbTextEdit.Create(TzFbTextRange.Create(Target.Params[BodyParam].Range.Finish, Target.Params[BodyParam].Range.Finish),
          Copy(FHeader, Param.DefaultRange.Start, Param.DefaultRange.Length)));
    end;

    NewBody := ApplyTextEdits(FBody, Edits.ToArray);
  finally
    FreeAndNil(Edits);
  end;

  Result := True;
end;

function TzFbPackageStructure.SyncDeclaration(Routine: TzFbPackageRoutine; out NewHeader: string; out ErrorText: string): Boolean;
var
  Source: TzFbPackageItem;
  Signature: string;
  Edits: TList<TzFbTextEdit>;
  Index, BodyParam: Integer;
  Param: TzFbRoutineParam;
  Indent: string;
begin
  NewHeader := FHeader;
  ErrorText := '';

  if not (FHeaderOk and FBodyOk) or (FRoutineErrors.Count > 0) then
    Exit(False);

  if not Routine.IsPublic then
    Exit(True);

  Source := Routine.FirstBodyItem;
  if not Assigned(Source) then
  begin
    ErrorText := Routine.Name + ' non è nel corpo.';
    Exit(False);
  end;

  // firma del corpo, con i predefiniti dell'intestazione sui parametri che
  // nel corpo non li hanno (nel corpo di una pubblica non devono esserci)
  Edits := TList<TzFbTextEdit>.Create;
  try
    for Index := 0 to High(Routine.Declaration.Params) do
    begin
      Param := Routine.Declaration.Params[Index];
      if Param.DefaultRange.IsEmpty then
        Continue;

      BodyParam := Source.ParamByName(Param.Name);
      if (BodyParam >= 0) and Source.Params[BodyParam].DefaultRange.IsEmpty then
        Edits.Add(TzFbTextEdit.Create(TzFbTextRange.Create(Source.Params[BodyParam].Range.Finish, Source.Params[BodyParam].Range.Finish),
          Copy(FHeader, Param.DefaultRange.Start, Param.DefaultRange.Length)));
    end;

    for Index := 0 to Edits.Count - 1 do
      Edits[Index] := TzFbTextEdit.Create(TzFbTextRange.Create(Edits[Index].Range.Start - Source.Signature.Start + 1, Edits[Index].Range.Finish - Source.Signature.Start + 1),
        Edits[Index].NewText);

    Signature := ApplyTextEdits(Copy(FBody, Source.Signature.Start, Source.Signature.Length), Edits.ToArray);
  finally
    FreeAndNil(Edits);
  end;

  Indent := IndentAt(FHeader, Routine.Declaration.Range.Start);
  Signature := ShiftContinuationLines(Signature, Length(Indent) - Length(IndentAt(FBody, Source.Range.Start)));

  NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(Routine.Declaration.Range, Signature + ';')]);
  Result := True;
end;

function TzFbPackageStructure.DeleteRoutine(Routine: TzFbPackageRoutine; out NewHeader, NewBody: string): Boolean;
var
  Edits: TList<TzFbTextEdit>;
  Item: TzFbPackageItem;
begin
  NewHeader := FHeader;
  NewBody := FBody;

  if not (FHeaderOk and FBodyOk) or (FRoutineErrors.Count > 0) then
    Exit(False);

  if Assigned(Routine.Declaration) then
    NewHeader := ApplyTextEdits(FHeader, [TzFbTextEdit.Create(RemovalRange(FHeader, Routine.Declaration.FullRange), '')]);

  Edits := TList<TzFbTextEdit>.Create;
  try
    for Item in BodyItems(Routine) do
        Edits.Add(TzFbTextEdit.Create(RemovalRange(FBody, Item.FullRange), ''));
    NewBody := ApplyTextEdits(FBody, Edits.ToArray);
  finally
    FreeAndNil(Edits);
  end;

  Result := True;
end;

function TzFbPackageStructure.AddRoutine(Kind: TzFbRoutineKind; const aName: string; aPublic: Boolean; out NewHeader, NewBody: string; out ErrorText: string): Boolean;
var
  LineBreak, Indent, Body: string;
  Position: Integer;
  Added: TzFbPackageStructure;
begin
  NewHeader := FHeader;
  NewBody := FBody;
  ErrorText := '';

  if not (FHeaderOk and FBodyOk) or (FRoutineErrors.Count > 0) then
    Exit(False);

  if Assigned(Find(UpperCase(aName))) then
  begin
    ErrorText := 'Nel package c''è già una routine ' + UpperCase(aName) + '.';
    Exit(False);
  end;

  LineBreak := LineBreakOf(FBody + FHeader);

  Body := FBody;
  Position := FBodyEnd;
  if Trim(Body) = '' then
  begin
    Body := 'BEGIN' + LineBreak + 'END';
    Position := Length('BEGIN' + LineBreak) + 1;
  end;

  if FRoutines.Count > 0 then
    Indent := IndentAt(FBody, FRoutines[0].FirstBodyItem.Range.Start)
  else
    Indent := '  ';

  if LineStartIfBlankBefore(Body, Position) > 0 then
    Position := LineStartIfBlankBefore(Body, Position);

  Body := ApplyTextEdits(Body, [TzFbTextEdit.Create(TzFbTextRange.Create(Position, Position),
    LineBreak + RoutineTemplate(Kind, UpperCase(aName), Indent, LineBreak) + LineBreak + LineBreak)]);

  NewBody := Body;
  NewHeader := FHeader;

  if aPublic then
  begin
    Added := TzFbPackageStructure.Create(FHeader, Body);
    try
      Result := Added.MakePublic(Added.Find(UpperCase(aName)), NewHeader, NewBody, ErrorText);
    finally
      FreeAndNil(Added);
    end;
  end
  else
    Result := True;
end;

end.
