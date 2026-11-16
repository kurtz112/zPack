// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-13
// ---------------------------------------------------------------------------
unit zFb.SqlLinks;

// Collegamenti dai nomi del testo SQL agli editor degli oggetti.
//
// Si applica a qualunque TSynEdit, compreso quello di Frame_Editor_SQL, senza
// modificarlo: il controllo si aggancia dall'esterno sostituendo la WindowProc
// dell'editor (e rimettendo quella di prima quando si libera) e disegna la
// sottolineatura con un plugin di SynEdit. Gli eventi pubblicati dell'editor
// (OnMouseMove, OnKeyDown...) restano liberi per chi lo ospita.
//
// Come si usa:
//   * con Ctrl premuto il nome sotto il mouse che il modello della sessione
//     riconosce si sottolinea e il puntatore diventa una mano;
//   * Ctrl+clic apre l'editor di quell'oggetto, chiedendolo all'ospite
//     (IzFbHost.OpenObject);
//   * F12 apre l'oggetto sotto il cursore di testo; la stessa cosa fa
//     OpenAction, da mettere nel menu contestuale.
//
// Cosa riconosce (analisi, sezione 2.5): tabelle, viste, procedure,
// funzioni, package, domini, generatori e trigger, anche fra virgolette
// doppie; PACKAGE.ROUTINE apre il package; ALIAS.CAMPO e l'alias stesso
// aprono la tabella o la vista che l'alias indica nella FROM o nella JOIN
// dell'istruzione corrente. Non riconosce i nomi dentro stringhe e commenti.
//
// La ricerca e' un accesso a dizionario: l'indice dei nomi si costruisce una
// volta dal modello e si rifa' quando la sessione avvisa che i metadati sono
// cambiati (TzFbSession.Subscribe). Nessuna query al database.

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Generics.Collections,
  System.RegularExpressions,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ActnList,
  SynFunc,
  SynEdit,
  SynEditTypes,
  SynEditHighlighter,
  zMetadata,
  zFb.Session,
  zFb.Host;

type
  // Oggetto a cui porta un collegamento.
  TzFbSqlLinkTarget = record
    Kind: TMetadataElement;
    Name: string;
  end;

  TzFbSqlLinks = class;

  // Plugin di SynEdit che disegna la sottolineatura dopo il testo.
  TzFbSqlLinkPainter = class(TSynEditPlugin)
  private
    FLinks: TzFbSqlLinks;
  protected
    procedure AfterPaint(ACanvas: TCanvas; const AClip: TRect; FirstLine, LastLine: TSynNativeInt); override;
  public
    constructor Create(aEditor: TCustomSynEdit; aLinks: TzFbSqlLinks);
  end;

  TzFbSqlLinkOpenEvent = procedure(Sender: TzFbSqlLinks; const Target: TzFbSqlLinkTarget; var Handled: Boolean) of object;

  TzFbSqlLinks = class(TComponent)
  private
    FEditor: TCustomSynEdit;
    FPainter: TzFbSqlLinkPainter;
    FPreviousWindowProc: TWndMethod;
    FSession: TzFbSession;
    FHost: IzFbHost;
    FIndex: TDictionary<string, TzFbSqlLinkTarget>;
    FIndexValid: Boolean;
    FOpenAction: TAction;
    FLinkColor: TColor;
    FOnOpen: TzFbSqlLinkOpenEvent;

    // collegamento mostrato: riga del testo (da 1), primo carattere e
    // carattere dopo l'ultimo
    FLinkActive: Boolean;
    FLinkLine: Integer;
    FLinkStart: Integer;
    FLinkStop: Integer;
    FLinkTarget: TzFbSqlLinkTarget;

    procedure SetSession(const Value: TzFbSession);
    procedure SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
    procedure Hook;
    procedure Unhook;
    procedure EditorWindowProc(var Message: TMessage);

    procedure BuildIndex;
    function Lookup(const Name: string; out Target: TzFbSqlLinkTarget): Boolean;
    function ResolveAlias(const Line: Integer; const Alias: string; out Target: TzFbSqlLinkTarget): Boolean;
    function StatementText(const Line: Integer): string;
    function ResolveAt(const Position: TBufferCoord; out Line, Start, Stop: Integer; out Target: TzFbSqlLinkTarget): Boolean;
    function InStringOrComment(const Position: TBufferCoord): Boolean;

    function BufferPosFromPixels(const Point: TPoint; out Position: TBufferCoord): Boolean;
    procedure UpdateFromMouse(const Point: TPoint);
    procedure UpdateFromCursorPos;
    procedure SetLink(const Line, Start, Stop: Integer; const Target: TzFbSqlLinkTarget);
    procedure ClearLink;
    procedure InvalidateLink;
    procedure PaintLink(Canvas: TCanvas);

    procedure OpenActionExecute(Sender: TObject);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent; aEditor: TCustomSynEdit); reintroduce;
    destructor Destroy; override;

    // Oggetto riconosciuto alla posizione indicata del testo.
    function TargetAt(const Position: TBufferCoord; out Target: TzFbSqlLinkTarget): Boolean;

    // Oggetto del modello con il nome indicato, scritto come in un testo SQL:
    // fra virgolette doppie (maiuscole e minuscole contano) o senza
    // (confrontato in maiuscolo); PACKAGE.ROUTINE e TABELLA.CAMPO portano al
    // package o alla tabella. Serve a chi mostra nomi fuori dall'editor, come
    // l'albero della struttura del pannello di script (zFb.ScriptPanel).
    function Find(const Name: string; out Target: TzFbSqlLinkTarget): Boolean;

    // Apre l'oggetto sotto il cursore di testo; False se non ce n'e' uno.
    function OpenAtCaret: Boolean;
    function Open(const Target: TzFbSqlLinkTarget): Boolean;

    property Editor: TCustomSynEdit read FEditor;
    property Session: TzFbSession read FSession write SetSession;
    // Ospite a cui chiedere l'apertura; se non e' assegnato si usa HostOf
    // sul proprietario del componente.
    property Host: IzFbHost read FHost write FHost;
    // "Apri l'oggetto": da mettere nel menu contestuale dell'editor.
    property OpenAction: TAction read FOpenAction;
    property LinkColor: TColor read FLinkColor write FLinkColor;
    // Prima di chiedere all'ospite: un gestore che imposta Handled si occupa
    // da se' dell'apertura.
    property OnOpen: TzFbSqlLinkOpenEvent read FOnOpen write FOnOpen;
  end;

implementation

uses
  System.StrUtils,
  System.Math;

const
  // istruzione corrente: si cerca il punto e virgola al massimo fino a
  // questa distanza in righe, sopra e sotto
  MaxStatementLines = 300;

  // tabella e alias dopo FROM, JOIN, UPDATE, INTO; "AS" facoltativo
  AliasPattern = '(?i)\b(?:FROM|JOIN|UPDATE|INTO)\s+("[^"]+"|[A-Z_][A-Z0-9_$]*)\s+(?:AS\s+)?("[^"]+"|[A-Z_][A-Z0-9_$]*)';

type
  // nome del testo: identificatore semplice o fra virgolette doppie
  TzFbSqlToken = record
    Start: Integer;
    Stop: Integer;
    Name: string;
  end;

function IsIdentChar(const Ch: Char): Boolean;
begin
  Result := CharInSet(Ch, ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '_', '$']);
end;

// Nome normalizzato: un identificatore semplice vale maiuscolo, uno fra
// virgolette vale com'e' scritto (Firebird distingue le maiuscole solo li').
function NormalizeName(const Text: string): string;
begin
  if (Length(Text) >= 2) and (Text[1] = '"') and (Text[Length(Text)] = '"') then
    Result := Copy(Text, 2, Length(Text) - 2)
  else
    Result := UpperCase(Text);
end;

// Nomi di una riga, saltando le stringhe fra apici e il commento "--".
// I commenti /* */ su piu' righe li esclude InStringOrComment.
function TokenizeLine(const S: string): TArray<TzFbSqlToken>;
var
  Tokens: TList<TzFbSqlToken>;
  Token: TzFbSqlToken;
  Index, Len: Integer;
begin
  Tokens := TList<TzFbSqlToken>.Create;
  try
    Len := Length(S);
    Index := 1;

    while Index <= Len do
    begin
      if S[Index] = '''' then
      begin
        Inc(Index);
        while (Index <= Len) and (S[Index] <> '''') do
          Inc(Index);
        Inc(Index);
      end
      else if (S[Index] = '-') and (Index < Len) and (S[Index + 1] = '-') then
        Break
      else if S[Index] = '"' then
      begin
        Token.Start := Index;
        Inc(Index);
        while (Index <= Len) and (S[Index] <> '"') do
          Inc(Index);

        if Index > Len then
          Break;

        Inc(Index);
        Token.Stop := Index;
        Token.Name := Copy(S, Token.Start + 1, Token.Stop - Token.Start - 2);

        if Token.Name <> '' then
          Tokens.Add(Token);
      end
      else if IsIdentChar(S[Index]) then
      begin
        Token.Start := Index;
        while (Index <= Len) and IsIdentChar(S[Index]) do
          Inc(Index);
        Token.Stop := Index;
        Token.Name := UpperCase(Copy(S, Token.Start, Token.Stop - Token.Start));

        // i numeri non sono nomi
        if not CharInSet(Token.Name[1], ['0' .. '9']) then
          Tokens.Add(Token);
      end
      else
        Inc(Index);
    end;

    Result := Tokens.ToArray;
  finally
    Tokens.Free;
  end;
end;

{ TzFbSqlLinkPainter }

constructor TzFbSqlLinkPainter.Create(aEditor: TCustomSynEdit; aLinks: TzFbSqlLinks);
begin
  inherited Create(aEditor, [phAfterPaint]);

  FLinks := aLinks;
end;

procedure TzFbSqlLinkPainter.AfterPaint(ACanvas: TCanvas; const AClip: TRect; FirstLine, LastLine: TSynNativeInt);
begin
  if Assigned(FLinks) then
    FLinks.PaintLink(ACanvas);
end;

{ TzFbSqlLinks }

constructor TzFbSqlLinks.Create(aOwner: TComponent; aEditor: TCustomSynEdit);
begin
  inherited Create(aOwner);

  FIndex := TDictionary<string, TzFbSqlLinkTarget>.Create;
  FLinkColor := clHotLight;

  FOpenAction := TAction.Create(Self);
  FOpenAction.Caption := 'Apri l''oggetto';
  FOpenAction.Hint := 'Apre l''editor dell''oggetto sotto il cursore (F12, oppure Ctrl+clic sul nome)';
  FOpenAction.OnExecute := OpenActionExecute;

  FEditor := aEditor;

  if Assigned(FEditor) then
  begin
    FEditor.FreeNotification(Self);
    FPainter := TzFbSqlLinkPainter.Create(FEditor, Self);
    Hook;
  end;
end;

destructor TzFbSqlLinks.Destroy;
begin
  Session := nil;

  if Assigned(FEditor) then
  begin
    Unhook;
    FEditor.RemoveFreeNotification(Self);

    // il plugin si toglie da solo dall'elenco dell'editor
    FreeAndNil(FPainter);

    if FLinkActive and FEditor.HandleAllocated then
      FEditor.InvalidateLine(FLinkLine);

    FEditor := nil;
  end;

  FIndex.Free;

  inherited;
end;

procedure TzFbSqlLinks.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if Operation <> opRemove then
    Exit;

  if AComponent = FEditor then
  begin
    // l'editor ha gia' liberato il plugin con i suoi e non va piu' toccato
    FPainter := nil;
    FEditor := nil;
    FLinkActive := False;
  end
  else if AComponent = FSession then
  begin
    FSession := nil;
    FIndexValid := False;
    FLinkActive := False;
  end;
end;

procedure TzFbSqlLinks.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  ClearLink;

  if Assigned(FSession) then
  begin
    FSession.Unsubscribe(SessionMetadataChanged);
    FSession.RemoveFreeNotification(Self);
  end;

  FSession := Value;
  FIndexValid := False;

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);
    FSession.Subscribe(SessionMetadataChanged);
  end;
end;

procedure TzFbSqlLinks.SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
begin
  // l'indice si rifa' alla prossima richiesta, non qui: la sessione avvisa
  // anche per ogni singolo oggetto ricaricato
  FIndexValid := False;
  ClearLink;
end;

// ---------------------------------------------------------------------------
// Aggancio all'editor
// ---------------------------------------------------------------------------

procedure TzFbSqlLinks.Hook;
begin
  FPreviousWindowProc := FEditor.WindowProc;
  FEditor.WindowProc := EditorWindowProc;
end;

procedure TzFbSqlLinks.Unhook;
var
  Current, Mine: TWndMethod;
begin
  // si rimette la WindowProc di prima solo se nessun altro si e' agganciato
  // dopo di noi: altrimenti si toglierebbe anche il suo aggancio
  Current := FEditor.WindowProc;
  Mine := EditorWindowProc;

  if (TMethod(Current).Code = TMethod(Mine).Code) and (TMethod(Current).Data = TMethod(Mine).Data) then
    FEditor.WindowProc := FPreviousWindowProc;
end;

procedure TzFbSqlLinks.EditorWindowProc(var Message: TMessage);
begin
  case Message.Msg of
    WM_MOUSEMOVE:
      begin
        FPreviousWindowProc(Message);

        if Assigned(FEditor) then
        begin
          if (Message.WParam and MK_CONTROL) <> 0 then
            UpdateFromMouse(SmallPointToPoint(TWMMouse(Message).Pos))
          else
            ClearLink;
        end;
        Exit;
      end;

    WM_LBUTTONDOWN:
      // Ctrl+clic su un collegamento: si apre l'oggetto e il clic non
      // arriva all'editor, che altrimenti sposterebbe il cursore e
      // comincerebbe una selezione. Il punto si rilegge qui: il clic puo'
      // arrivare senza un movimento del mouse dopo la pressione di Ctrl
      if (Message.WParam and MK_CONTROL) <> 0 then
      begin
        UpdateFromMouse(SmallPointToPoint(TWMMouse(Message).Pos));

        if FLinkActive then
        begin
          Open(FLinkTarget);
          ClearLink;
          Message.Result := 0;
          Exit;
        end;
      end;

    WM_SETCURSOR:
      if FLinkActive and (LOWORD(Message.LParam) = HTCLIENT) then
      begin
        Winapi.Windows.SetCursor(Screen.Cursors[crHandPoint]);
        Message.Result := 1;
        Exit;
      end;

    WM_KEYDOWN:
      case Message.WParam of
        VK_F12:
          if (GetKeyState(VK_CONTROL) >= 0) and (GetKeyState(VK_SHIFT) >= 0) and (GetKeyState(VK_MENU) >= 0) then
            if OpenAtCaret then
            begin
              Message.Result := 0;
              Exit;
            end;
        VK_CONTROL:
          begin
            FPreviousWindowProc(Message);
            // Ctrl premuto con il mouse fermo sopra un nome
            UpdateFromCursorPos;
            Exit;
          end;
      end;

    WM_KEYUP:
      if Message.WParam = VK_CONTROL then
        ClearLink;

    WM_KILLFOCUS, CM_MOUSELEAVE, WM_VSCROLL, WM_HSCROLL, WM_MOUSEWHEEL, WM_CHAR:
      ClearLink;
  end;

  FPreviousWindowProc(Message);
end;

// ---------------------------------------------------------------------------
// Indice dei nomi
// ---------------------------------------------------------------------------

procedure TzFbSqlLinks.BuildIndex;

  procedure Add(Kind: TMetadataElement; const Name: string);
  var
    Target: TzFbSqlLinkTarget;
  begin
    if Name = '' then
      Exit;

    // a parita' di nome vince il primo tipo aggiunto: relazioni e routine
    // prima di domini, generatori e trigger
    if FIndex.ContainsKey(Name) then
      Exit;

    Target.Kind := Kind;
    Target.Name := Name;
    FIndex.Add(Name, Target);
  end;

var
  Metadata: TzMetadata;
  Index, IndexPosition: Integer;
begin
  FIndex.Clear;
  FIndexValid := True;

  if not Assigned(FSession) or not Assigned(FSession.Metadata) or not FSession.Metadata.Loaded then
    Exit;

  Metadata := FSession.Metadata;

  for Index := 0 to Metadata.Tables.Count - 1 do
    Add(meTable, Metadata.Tables[Index].Name);
  for Index := 0 to Metadata.Views.Count - 1 do
    Add(meView, Metadata.Views[Index].Name);
  for Index := 0 to Metadata.Procedures.Count - 1 do
    Add(meStoredProc, Metadata.Procedures[Index].Name);
  for Index := 0 to Metadata.Functions.Count - 1 do
    Add(meFunc, Metadata.Functions[Index].Name);
  for Index := 0 to Metadata.Packages.Count - 1 do
    Add(mePackage, Metadata.Packages[Index].Name);
  for Index := 0 to Metadata.Domains.Count - 1 do
    Add(meDomain, Metadata.Domains[Index].Name);
  for Index := 0 to Metadata.Generators.Count - 1 do
    Add(meSequence, Metadata.Generators[Index].Name);
  for Index := 0 to Metadata.Triggers.Count - 1 do
    Add(meTrigger, Metadata.Triggers[Index].Name);
  // eccezioni e ruoli: vuote con META 2.0; indici dalle loro tabelle
  for Index := 0 to Metadata.Exceptions.Count - 1 do
    Add(meException, Metadata.Exceptions[Index].Name);
  for Index := 0 to Metadata.Roles.Count - 1 do
    Add(meRole, Metadata.Roles[Index].Name);
  for Index := 0 to Metadata.Tables.Count - 1 do
    for IndexPosition := 0 to Metadata.Tables[Index].Indexes.Count - 1 do
      Add(meIndex, Metadata.Tables[Index].Indexes[IndexPosition].Name);
end;

function TzFbSqlLinks.Lookup(const Name: string; out Target: TzFbSqlLinkTarget): Boolean;
begin
  if not FIndexValid then
    BuildIndex;

  Result := FIndex.TryGetValue(Name, Target);
end;

// ---------------------------------------------------------------------------
// Riconoscimento
// ---------------------------------------------------------------------------

// Testo dell'istruzione che contiene la riga: dal punto e virgola che la
// precede a quello che la segue, entro MaxStatementLines righe. Basta per
// trovare gli alias della FROM; non serve un analizzatore completo.
function TzFbSqlLinks.StatementText(const Line: Integer): string;
var
  FirstLine, LastLine, Count, Index: Integer;
  Builder: TStringBuilder;
begin
  Count := FEditor.Lines.Count;

  FirstLine := Line;
  while (FirstLine > 1) and (Line - FirstLine < MaxStatementLines) and (Pos(';', FEditor.Lines[FirstLine - 2]) = 0) do
    Dec(FirstLine);

  LastLine := Line;
  while (LastLine < Count) and (LastLine - Line < MaxStatementLines) and (Pos(';', FEditor.Lines[LastLine - 1]) = 0) do
    Inc(LastLine);

  Builder := TStringBuilder.Create;
  try
    for Index := FirstLine to LastLine do
      Builder.Append(FEditor.Lines[Index - 1]).Append(' ');

    Result := Builder.ToString;
  finally
    Builder.Free;
  end;
end;

function TzFbSqlLinks.ResolveAlias(const Line: Integer; const Alias: string; out Target: TzFbSqlLinkTarget): Boolean;
var
  Match: TMatch;
begin
  Result := False;

  for Match in TRegEx.Matches(StatementText(Line), AliasPattern) do
    if NormalizeName(Match.Groups[2].Value) = Alias then
      if Lookup(NormalizeName(Match.Groups[1].Value), Target) and (Target.Kind in [meTable, meView, meStoredProc]) then
        Exit(True);
end;

function TzFbSqlLinks.InStringOrComment(const Position: TBufferCoord): Boolean;
var
  Token: string;
  Attribute: TSynHighlighterAttributes;
  Highlighter: TSynCustomHighlighter;
begin
  Result := False;

  Highlighter := FEditor.Highlighter;
  if not Assigned(Highlighter) then
    Exit;

  if not FEditor.GetHighlighterAttriAtRowCol(Position, Token, Attribute) then
    Exit;

  Result := Assigned(Attribute) and ((Attribute = Highlighter.CommentAttribute) or (Attribute = Highlighter.StringAttribute));
end;

function TzFbSqlLinks.ResolveAt(const Position: TBufferCoord; out Line, Start, Stop: Integer; out Target: TzFbSqlLinkTarget): Boolean;
var
  Text: string;
  Tokens: TArray<TzFbSqlToken>;
  Index, Found: Integer;
  HasQualifier: Boolean;
  Qualifier, Token: TzFbSqlToken;
begin
  Result := False;

  if not Assigned(FEditor) or not Assigned(FSession) then
    Exit;

  if (Position.Line < 1) or (Position.Line > FEditor.Lines.Count) then
    Exit;

  Line := Position.Line;
  Text := FEditor.Lines[Line - 1];
  Tokens := TokenizeLine(Text);

  Found := -1;
  for Index := 0 to High(Tokens) do
    if (Position.Char >= Tokens[Index].Start) and (Position.Char < Tokens[Index].Stop) then
    begin
      Found := Index;
      Break;
    end;

  if Found < 0 then
    Exit;

  if InStringOrComment(Position) then
    Exit;

  Token := Tokens[Found];
  Start := Token.Start;
  Stop := Token.Stop;

  // QUALIFICATORE.NOME: il nome sotto il mouse e' preceduto da un punto
  HasQualifier := (Found > 0) and (Tokens[Found - 1].Stop = Token.Start - 1) and (Text[Token.Start - 1] = '.');

  if HasQualifier then
  begin
    Qualifier := Tokens[Found - 1];

    // PACKAGE.ROUTINE porta al package; TABELLA.CAMPO alla tabella;
    // ALIAS.CAMPO alla tabella dell'alias
    if Lookup(Qualifier.Name, Target) and (Target.Kind in [mePackage, meTable, meView]) then
      Exit(True);

    Exit(ResolveAlias(Line, Qualifier.Name, Target));
  end;

  if Lookup(Token.Name, Target) then
    Exit(True);

  // l'alias stesso, davanti a un campo (ALIAS.CAMPO) o da solo
  Result := ResolveAlias(Line, Token.Name, Target);
end;

function TzFbSqlLinks.Find(const Name: string; out Target: TzFbSqlLinkTarget): Boolean;

  function Normalizza(const Parte: string): string;
  begin
    Result := Trim(Parte);

    // "Nome" mantiene maiuscole e minuscole; senza virgolette Firebird lo
    // conserva in maiuscolo
    if (Length(Result) >= 2) and (Result[1] = '"') and (Result[Length(Result)] = '"') then
      Result := Copy(Result, 2, Length(Result) - 2).Replace('""', '"')
    else
      Result := UpperCase(Result);
  end;

var
  Punto: Integer;
begin
  Result := False;

  if not Assigned(FSession) or (Trim(Name) = '') then
    Exit;

  if Lookup(Normalizza(Name), Target) then
    Exit(True);

  // il nome fra virgolette puo' contenere un punto: si divide solo fuori
  Punto := Pos('.', Name);
  if (Punto > 1) and (Pos('"', Copy(Name, 1, Punto)) = 0) then
    Result := Lookup(Normalizza(Copy(Name, 1, Punto - 1)), Target) and (Target.Kind in [mePackage, meTable, meView]);
end;

function TzFbSqlLinks.TargetAt(const Position: TBufferCoord; out Target: TzFbSqlLinkTarget): Boolean;
var
  Line, Start, Stop: Integer;
begin
  Result := ResolveAt(Position, Line, Start, Stop, Target);
end;

function TzFbSqlLinks.BufferPosFromPixels(const Point: TPoint; out Position: TBufferCoord): Boolean;
var
  Display: TDisplayCoord;
begin
  Result := False;

  if not Assigned(FEditor) then
    Exit;

  // il margine sinistro (numeri di riga) non ha collegamenti
  if Point.X < FEditor.GutterWidth then
    Exit;

  Display := FEditor.PixelsToRowColumn(Point.X, Point.Y);
  Position := FEditor.DisplayToBufferPos(Display);

  Result := (Position.Line >= 1) and (Position.Line <= FEditor.Lines.Count);
end;

procedure TzFbSqlLinks.UpdateFromMouse(const Point: TPoint);
var
  Position: TBufferCoord;
  Line, Start, Stop: Integer;
  Target: TzFbSqlLinkTarget;
begin
  if BufferPosFromPixels(Point, Position) and ResolveAt(Position, Line, Start, Stop, Target) then
    SetLink(Line, Start, Stop, Target)
  else
    ClearLink;
end;

procedure TzFbSqlLinks.UpdateFromCursorPos;
var
  Point: TPoint;
begin
  if not Assigned(FEditor) or not FEditor.HandleAllocated then
    Exit;

  Point := FEditor.ScreenToClient(Mouse.CursorPos);

  if PtInRect(FEditor.ClientRect, Point) then
    UpdateFromMouse(Point);
end;

// ---------------------------------------------------------------------------
// Sottolineatura
// ---------------------------------------------------------------------------

procedure TzFbSqlLinks.SetLink(const Line, Start, Stop: Integer; const Target: TzFbSqlLinkTarget);
begin
  if FLinkActive and (FLinkLine = Line) and (FLinkStart = Start) and (FLinkStop = Stop) then
    Exit;

  ClearLink;

  FLinkActive := True;
  FLinkLine := Line;
  FLinkStart := Start;
  FLinkStop := Stop;
  FLinkTarget := Target;

  InvalidateLink;

  // il puntatore cambia subito, senza aspettare il prossimo movimento
  Winapi.Windows.SetCursor(Screen.Cursors[crHandPoint]);
end;

procedure TzFbSqlLinks.ClearLink;
begin
  if not FLinkActive then
    Exit;

  InvalidateLink;
  FLinkActive := False;

  if Assigned(FEditor) and FEditor.HandleAllocated then
    Winapi.Windows.SetCursor(Screen.Cursors[FEditor.Cursor]);
end;

procedure TzFbSqlLinks.InvalidateLink;
begin
  if Assigned(FEditor) and FEditor.HandleAllocated and (FLinkLine >= 1) and (FLinkLine <= FEditor.Lines.Count) then
    FEditor.InvalidateLine(FLinkLine);
end;

procedure TzFbSqlLinks.PaintLink(Canvas: TCanvas);
var
  First, Last: TDisplayCoord;
  Left, Right: TPoint;
  Y: Integer;
begin
  if not FLinkActive or not Assigned(FEditor) then
    Exit;

  if (FLinkLine < 1) or (FLinkLine > FEditor.Lines.Count) then
    Exit;

  First := FEditor.BufferToDisplayPos(BufferCoord(FLinkStart, FLinkLine));
  Last := FEditor.BufferToDisplayPos(BufferCoord(FLinkStop, FLinkLine));

  // con l'a capo automatico un nome spezzato su due righe non si sottolinea
  if First.Row <> Last.Row then
    Exit;

  Left := FEditor.RowColumnToPixels(First);
  Right := FEditor.RowColumnToPixels(Last);

  Y := Left.Y + FEditor.LineHeight - 2;

  if (Y < 0) or (Y > FEditor.ClientHeight) then
    Exit;

  Left.X := Max(Left.X, FEditor.GutterWidth);

  if Right.X <= Left.X then
    Exit;

  Canvas.Pen.Color := FLinkColor;
  Canvas.Pen.Width := 1;
  Canvas.Pen.Style := psSolid;
  Canvas.MoveTo(Left.X, Y);
  Canvas.LineTo(Right.X, Y);
end;

// ---------------------------------------------------------------------------
// Apertura
// ---------------------------------------------------------------------------

function TzFbSqlLinks.Open(const Target: TzFbSqlLinkTarget): Boolean;
var
  Handled: Boolean;
  Ospite: IzFbHost;
begin
  Result := False;

  if not Assigned(FSession) then
    Exit;

  Handled := False;
  if Assigned(FOnOpen) then
    FOnOpen(Self, Target, Handled);

  if Handled then
    Exit(True);

  Ospite := FHost;
  if not Assigned(Ospite) then
    Ospite := HostOf(Owner);

  if not Assigned(Ospite) then
    Exit;

  Result := Ospite.OpenObject(FSession, Target.Kind, Target.Name);
end;

function TzFbSqlLinks.OpenAtCaret: Boolean;
var
  Target: TzFbSqlLinkTarget;
  Position: TBufferCoord;
begin
  Result := False;

  if not Assigned(FEditor) then
    Exit;

  Position := FEditor.CaretXY;

  // con il cursore subito dopo il nome (fine parola) vale il nome
  if not TargetAt(Position, Target) then
  begin
    if Position.Char <= 1 then
      Exit;

    Position.Char := Position.Char - 1;
    if not TargetAt(Position, Target) then
      Exit;
  end;

  Result := Open(Target);
end;

procedure TzFbSqlLinks.OpenActionExecute(Sender: TObject);
begin
  OpenAtCaret;
end;

end.
