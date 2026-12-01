// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit zMetadata.Alter;

// Istruzioni minime che portano un oggetto del modello dal suo stato
// originale a quello di una copia modificata: e' l'anteprima DDL degli
// editor di oggetto (zFb.ObjectEditor), che poi la eseguono.
//
// La logica di tabella viene da zMetadata.Comparer, che fa lo stesso lavoro
// fra due database interi: qui il confronto e' fra due copie dello stesso
// oggetto, e si confrontano campi, vincoli e indici per nome.
//
// Ordine delle istruzioni di tabella, scelto perche' ognuna trovi gia' fatto
// quello che le serve:
//   1. eliminazione di chiavi esterne, check, univoci, indici e chiave
//      primaria tolti o cambiati (possono riferirsi ai campi da eliminare);
//   2. eliminazione dei campi tolti;
//   3. modifica dei campi rimasti: tipo, formula, valore predefinito, NOT NULL;
//   4. campi nuovi, ognuno seguito da ALTER ... POSITION;
//   5. posizione dei campi spostati;
//   6. chiave primaria, univoci, check, indici, chiavi esterne nuovi o cambiati;
//   7. commenti.
//
// Procedure, funzioni e viste si riscrivono per intero con CREATE OR ALTER:
// Firebird non ha istruzioni piu' piccole per cambiarne parametri o corpo.
// Per i trigger basta ALTER TRIGGER, che vale per ogni tipo di trigger
// (di tabella, di database, DDL) e cambia solo quello che si scrive.
//
// Domini (fase 5): un ALTER DOMAIN per ogni proprieta' cambiata (tipo,
// valore predefinito, NOT NULL, vincolo, che si toglie e si rimette).
// Generatori: solo l'incremento, perche' da Firebird 4 RESTART WITH non
// cambia piu' il valore iniziale registrato. Package: l'intestazione con
// CREATE OR ALTER PACKAGE, che lascia il corpo da ricompilare, quindi dopo
// un'intestazione cambiata si riscrive sempre anche il corpo.
//
// Eccezioni e ruoli (fase 5, seconda parte): l'eccezione cambia il messaggio
// con ALTER EXCEPTION, che tiene il numero; del ruolo si cambia solo la
// descrizione, perche' Firebird non lo rinomina. Gli indici di tabella hanno
// anche la descrizione (COMMENT ON INDEX), riscritta quando l'indice si
// ricrea, perche' DROP INDEX la perde.
//
// Original a nil vuol dire oggetto nuovo: l'istruzione e' quella di
// creazione. Un risultato vuoto vuol dire nessuna differenza.
//
// Il nome dei campi non si confronta per identita': un campo rinominato
// risulterebbe tolto e aggiunto, con la perdita dei dati. Gli editor non
// permettono di rinominare i campi esistenti.
//
// Modifica (2026-11-16, rilascio 032): ALTER TRIGGER scrive anche momento ed
// eventi (BEFORE/AFTER INSERT OR UPDATE OR DELETE) quando cambia il tipo di un
// trigger di tabella (TriggerType); le funzioni TriggerTypeCode,
// DecodeTriggerType e TriggerTypeText traducono RDB$TRIGGER_TYPE per gli
// editor, anche per gli ordini degli eventi che TzmdTrigger non riconosce.
//
// Modifica (2026-11-16, editor di package): dopo il COMMENT ON PACKAGE il
// package scrive COMMENT ON PROCEDURE/FUNCTION PACKAGE.ROUTINE per le routine
// di Procedures e Functions la cui descrizione e' cambiata rispetto
// all'originale, o che l'originale non ha: l'editor di package mette in queste
// collezioni le descrizioni che l'utente cambia, col nome qualificato.
//
// Modifica (2026-11-17, rilascio 040): ALTER TABLE ... ADD CONSTRAINT ...
// CHECK si scrive con CreateTableCheck di questa unit, senza l'a capo finale
// del testo del vincolo che metteva il ';' su una riga sua.
//
// Non apre finestre e non legge il database.

interface

uses
  System.SysUtils,
  System.Classes,
  zMetadata;

type
  TzmdAlter = class
  public
    class function Table(Original, Modified: TzmdTable): string; static;
    class function View(Original, Modified: TzmdView): string; static;
    class function StoredProcedure(Original, Modified: TzmdProcedure): string; static;
    class function StoredFunction(Original, Modified: TzmdFunction): string; static;
    class function Trigger(Original, Modified: TzmdTrigger): string; static;
    class function Domain(Original, Modified: TzmdDomain): string; static;
    class function Sequence(Original, Modified: TzmdGenerator): string; static;
    class function Package(Original, Modified: TzmdPackage): string; static;
    class function StoredException(Original, Modified: TzmdException): string; static;
    class function Role(Original, Modified: TzmdRole): string; static;

    // Sceglie la funzione giusta dal tipo di Modified.
    class function ForItem(Original, Modified: TzMetadataItem): string; static;

    // Testo SQL fra apici, con gli apici interni raddoppiati.
    class function QuotedText(const Text: string): string; static;

    // Valore di COMMENT ON: NULL se la descrizione e' vuota.
    class function CommentValue(Description: TStrings): string; static;
  end;

// Codice RDB$TRIGGER_TYPE di un trigger di tabella: Before = BEFORE (altrimenti
// AFTER), eventi nell'ordine INSERT, UPDATE, DELETE. 0 se manca ogni evento.
function TriggerTypeCode(Before, OnInsert, OnUpdate, OnDelete: Boolean): Int64;

// Momento ed eventi di un trigger di tabella dal suo codice; False se il
// codice non e' di un trigger di tabella (trigger di database o DDL).
function DecodeTriggerType(TriggerType: Int64; out Before, OnInsert, OnUpdate, OnDelete: Boolean): Boolean;

// Momento ed eventi come si scrivono in CREATE e ALTER TRIGGER
// ('BEFORE INSERT OR UPDATE'); vuoto se il codice non e' di tabella.
function TriggerTypeText(TriggerType: Int64): string;

implementation

uses
  System.StrUtils,
  zCollection,
  zFb.SqlNames,
  zMetadata.ScriptGenerator;

const
  SetTermOpen = 'SET TERM ^ ;';
  SetTermClose = 'SET TERM ; ^';

// Modifica (2026-11-17, rilascio 042): nome di oggetto, campo, vincolo o
// indice nelle istruzioni scritte qui, fra virgolette quando non è un
// identificatore semplice in maiuscolo (TzFbSqlNames.Quote). Provato sul
// banco: togliere dalla scheda Vincoli una chiave esterna "fk_minuscola"
// scriveva DROP CONSTRAINT fk_minuscola, e Firebird rispondeva che
// FK_MINUSCOLA non esiste. Non passa da TScriptGenerator.NomeSql perché
// zBase\zMetadata.ScriptGenerator, che i programmi senza la copia di
// zFbExpert compilano, non lo ha
function SqlName(const Name: string): string;
begin
  Result := TzFbSqlNames.Quote(Name);
end;

// ---------------------------------------------------------------------------
// Utilita'
// ---------------------------------------------------------------------------

class function TzmdAlter.QuotedText(const Text: string): string;
begin
  Result := '''' + StringReplace(Text, '''', '''''', [rfReplaceAll]) + '''';
end;

class function TzmdAlter.CommentValue(Description: TStrings): string;
begin
  if Trim(Description.Text) = '' then
    Result := 'NULL'
  else
    Result := QuotedText(Trim(Description.Text));
end;

function SameDescription(Original, Modified: TzMetadataItem): Boolean;
begin
  Result := Trim(Original.Description.Text) = Trim(Modified.Description.Text);
end;

// nome della routine senza il package davanti (il caricatore li qualifica)
function PackageRoutineName(const PackageName, RoutineName: string): string;
begin
  if StartsText(PackageName + '.', RoutineName) then
    Result := Copy(RoutineName, Length(PackageName) + 2, MaxInt)
  else
    Result := RoutineName;
end;

function SameLines(Original, Modified: TStrings): Boolean;
begin
  Result := Trim(Original.Text) = Trim(Modified.Text);
end;

// Tipo del campo come si scrive in ALTER TABLE: il dominio se c'e',
// altrimenti il tipo nativo.
function FieldType(Field: TzmdField): string;
begin
  if Field.HasDomain then
    Result := SqlName(Field.Domain)
  else
    Result := Field.FbDataType;
end;

// Definizione di un campo nuovo, senza ALTER TABLE ... ADD davanti.
function FieldDefinition(Field: TzmdTableField): string;
begin
  if Field.Calculated then
    Exit(SqlName(Field.Name) + ' COMPUTED BY ' + Field.CalculatedSource);

  Result := SqlName(Field.Name) + ' ' + FieldType(Field);

  if Field.Identity then
    Exit(Result + ' GENERATED BY DEFAULT AS IDENTITY');

  if Field.DefaultFromField <> '' then
    Result := Result + ' ' + Field.DefaultFromField;

  if Field.NotNull then
    Result := Result + ' NOT NULL';
end;

function ForeignKeySignature(Key: TzmdForeignKey): string;
begin
  Result := UpperCase(Key.FkTable + '|' + Key.Fields.ItemNames + '|' + Key.FkFields.ItemNames + '|' + Key.UpdateRule + '|' + Key.DeleteRule);
end;

function UniqueSignature(Unique: TzmdUniqueConstraint): string;
begin
  Result := UpperCase(Unique.IndexName + '|' + Unique.UniqueFieldNames.ItemNames);
end;

function CheckSignature(Check: TzmdCheckConstraint): string;
begin
  Result := UpperCase(Trim(Check.CheckConstraint.Text));
end;

// Modifica (2026-11-17, rilascio 040): ADD CONSTRAINT ... CHECK scritto qui e
// non con TScriptGenerator.CreateTableCheck di zBase, che accoda ';' a
// CheckConstraint.Text: Text di una TStrings finisce sempre con un a capo,
// quindi il ';' finiva da solo sulla riga dopo la condizione. Qui la
// condizione perde gli a capo finali; quelli dentro la condizione restano.
function CreateTableCheck(Check: TzmdCheckConstraint): string;
begin
  Result := 'ALTER TABLE ' + SqlName(Check.Table.Name) + ' ADD CONSTRAINT ' + SqlName(Check.Name) + ' ' + TrimRight(Check.CheckConstraint.Text) + ';';
end;

// Firma dell'indice senza lo stato attivo, che si cambia con ALTER INDEX
// senza ricrearlo.
function IndexSignature(TableIndex: TzmdTableIndex): string;
begin
  Result := UpperCase(BoolToStr(TableIndex.Unique, True) + '|' + BoolToStr(TableIndex.Descending, True) + '|' + TableIndex.IndexExpression + '|' + TableIndex.IndexFieldNames.ItemNames);
end;

function PrimaryKeySignature(Table: TzmdTable): string;
begin
  Result := UpperCase(Table.PrimaryKeyName + '|' + Table.PrimaryKey.ItemNames);
end;

procedure AddSourceStatement(Lines: TStrings; const Statement: string);
begin
  Lines.Add(SetTermOpen);
  Lines.Add('');
  Lines.Add(TrimRight(Statement));
  Lines.Add('');
  Lines.Add(SetTermClose);
end;

procedure AddComment(Lines: TStrings; const Target: string; Description: TStrings);
begin
  Lines.Add('COMMENT ON ' + Target + ' IS ' + TzmdAlter.CommentValue(Description) + ';');
end;

// Commenti dei parametri di una routine: solo quelli cambiati o nuovi con
// una descrizione.
procedure AddParamComments(Lines: TStrings; const Target: string; Original, Modified: TzCollection<TzmdParam>);
var
  Index, OriginalIndex: Integer;
  Param: TzmdParam;
begin
  for Index := 0 to Modified.Count - 1 do
  begin
    Param := Modified[Index];
    OriginalIndex := -1;

    if Assigned(Original) then
      OriginalIndex := Original.IndexOf(Param.Name);

    if OriginalIndex >= 0 then
    begin
      if not SameDescription(Original[OriginalIndex], Param) then
        AddComment(Lines, Target + '.' + SqlName(Param.Name), Param.Description);
    end
    else if Trim(Param.Description.Text) <> '' then
      AddComment(Lines, Target + '.' + SqlName(Param.Name), Param.Description);
  end;
end;

// ---------------------------------------------------------------------------
// Tabella
// ---------------------------------------------------------------------------

class function TzmdAlter.Table(Original, Modified: TzmdTable): string;
var
  Lines: TStringList;
  Index, OriginalIndex, ModifiedIndex, CurrentIndex: Integer;
  OriginalField, ModifiedField: TzmdTableField;
  Current: TStringList;
  Prefix: string;
  PrimaryKeyChanged: Boolean;
begin
  Lines := TStringList.Create;
  Current := TStringList.Create;
  try
    Prefix := 'ALTER TABLE ' + SqlName(Modified.Name);

    if not Assigned(Original) then
    begin
      Lines.Add(TrimRight(TScriptGenerator.CreateTable(Modified)));

      if Modified.PrimaryKeyName <> '' then
        Lines.Add(TScriptGenerator.CreatePrimaryKey(Modified));

      for Index := 0 to Modified.UniqueConstraints.Count - 1 do
        Lines.Add(TScriptGenerator.CreateTableUnique(Modified.UniqueConstraints[Index]));

      for Index := 0 to Modified.CheckConstraints.Count - 1 do
        Lines.Add(CreateTableCheck(Modified.CheckConstraints[Index]));

      for Index := 0 to Modified.Indexes.Count - 1 do
        Lines.Add(TScriptGenerator.CreateTableIndex(Modified.Indexes[Index]));

      for Index := 0 to Modified.ForeignKeys.Count - 1 do
        Lines.Add(TScriptGenerator.CreateForeignKey(Modified.ForeignKeys[Index]));

      if Trim(Modified.Description.Text) <> '' then
        AddComment(Lines, 'TABLE ' + SqlName(Modified.Name), Modified.Description);

      for Index := 0 to Modified.Fields.Count - 1 do
        if Trim(Modified.Fields[Index].Description.Text) <> '' then
          AddComment(Lines, 'COLUMN ' + SqlName(Modified.Name) + '.' + SqlName(Modified.Fields[Index].Name), Modified.Fields[Index].Description);

      for Index := 0 to Modified.Indexes.Count - 1 do
        if Trim(Modified.Indexes[Index].Description.Text) <> '' then
          AddComment(Lines, 'INDEX ' + SqlName(Modified.Indexes[Index].Name), Modified.Indexes[Index].Description);

      Exit(Lines.Text);
    end;

    PrimaryKeyChanged := PrimaryKeySignature(Original) <> PrimaryKeySignature(Modified);

    // 1. vincoli e indici tolti o cambiati
    for Index := 0 to Original.ForeignKeys.Count - 1 do
    begin
      ModifiedIndex := Modified.ForeignKeys.IndexOf(Original.ForeignKeys[Index].Name);

      if (ModifiedIndex < 0) or (ForeignKeySignature(Original.ForeignKeys[Index]) <> ForeignKeySignature(Modified.ForeignKeys[ModifiedIndex])) then
        Lines.Add(Prefix + ' DROP CONSTRAINT ' + SqlName(Original.ForeignKeys[Index].Name) + ';');
    end;

    for Index := 0 to Original.CheckConstraints.Count - 1 do
    begin
      ModifiedIndex := Modified.CheckConstraints.IndexOf(Original.CheckConstraints[Index].Name);

      if (ModifiedIndex < 0) or (CheckSignature(Original.CheckConstraints[Index]) <> CheckSignature(Modified.CheckConstraints[ModifiedIndex])) then
        Lines.Add(Prefix + ' DROP CONSTRAINT ' + SqlName(Original.CheckConstraints[Index].Name) + ';');
    end;

    for Index := 0 to Original.UniqueConstraints.Count - 1 do
    begin
      ModifiedIndex := Modified.UniqueConstraints.IndexOf(Original.UniqueConstraints[Index].Name);

      if (ModifiedIndex < 0) or (UniqueSignature(Original.UniqueConstraints[Index]) <> UniqueSignature(Modified.UniqueConstraints[ModifiedIndex])) then
        Lines.Add(Prefix + ' DROP CONSTRAINT ' + SqlName(Original.UniqueConstraints[Index].Name) + ';');
    end;

    for Index := 0 to Original.Indexes.Count - 1 do
    begin
      ModifiedIndex := Modified.Indexes.IndexOf(Original.Indexes[Index].Name);

      if (ModifiedIndex < 0) or (IndexSignature(Original.Indexes[Index]) <> IndexSignature(Modified.Indexes[ModifiedIndex])) then
        Lines.Add(TScriptGenerator.DropTableIndex(Original.Indexes[Index]));
    end;

    if PrimaryKeyChanged and (Original.PrimaryKeyName <> '') then
      Lines.Add(Prefix + ' DROP CONSTRAINT ' + SqlName(Original.PrimaryKeyName) + ';');

    // 2. campi tolti
    for Index := 0 to Original.Fields.Count - 1 do
      if Modified.Fields.IndexOf(Original.Fields[Index].Name) < 0 then
        Lines.Add(Prefix + ' DROP ' + SqlName(Original.Fields[Index].Name) + ';')
      else
        Current.Add(UpperCase(Original.Fields[Index].Name));

    // 3. campi rimasti e modificati
    for Index := 0 to Modified.Fields.Count - 1 do
    begin
      ModifiedField := Modified.Fields[Index];
      OriginalIndex := Original.Fields.IndexOf(ModifiedField.Name);

      if OriginalIndex < 0 then
        Continue;

      OriginalField := Original.Fields[OriginalIndex];

      if ModifiedField.Calculated or OriginalField.Calculated then
      begin
        if Trim(ModifiedField.CalculatedSource) <> Trim(OriginalField.CalculatedSource) then
          Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(ModifiedField.Name) + ' COMPUTED BY ' + ModifiedField.CalculatedSource + ';');

        Continue;
      end;

      if not SameText(FieldType(ModifiedField), FieldType(OriginalField)) then
        Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(ModifiedField.Name) + ' TYPE ' + FieldType(ModifiedField) + ';');

      if Trim(ModifiedField.DefaultFromField) <> Trim(OriginalField.DefaultFromField) then
      begin
        if ModifiedField.DefaultFromField <> '' then
          Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(ModifiedField.Name) + ' SET ' + Trim(ModifiedField.DefaultFromField) + ';')
        else
          Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(ModifiedField.Name) + ' DROP DEFAULT;');
      end;

      if ModifiedField.NotNull <> OriginalField.NotNull then
      begin
        if ModifiedField.NotNull then
          Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(ModifiedField.Name) + ' SET NOT NULL;')
        else
          Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(ModifiedField.Name) + ' DROP NOT NULL;');
      end;
    end;

    // 4. campi nuovi: Firebird li mette in fondo, la posizione si sistema
    // subito dopo (AGENTS.md, regole SQL: ogni ADD seguito da POSITION)
    for Index := 0 to Modified.Fields.Count - 1 do
    begin
      ModifiedField := Modified.Fields[Index];

      if Original.Fields.IndexOf(ModifiedField.Name) >= 0 then
        Continue;

      Lines.Add(Prefix + ' ADD ' + FieldDefinition(ModifiedField) + ';');
      Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(ModifiedField.Name) + ' POSITION ' + IntToStr(Index + 1) + ';');

      Current.Add(UpperCase(ModifiedField.Name));
      Current.Move(Current.Count - 1, Index);
    end;

    // 5. campi spostati: si simula l'ordine che il database avra' dopo
    // ogni istruzione, cosi' si scrive solo la posizione dei campi che non
    // sono gia' al loro posto
    for Index := 0 to Modified.Fields.Count - 1 do
    begin
      CurrentIndex := Current.IndexOf(UpperCase(Modified.Fields[Index].Name));

      if (CurrentIndex < 0) or (CurrentIndex = Index) then
        Continue;

      Lines.Add(Prefix + ' ALTER COLUMN ' + SqlName(Modified.Fields[Index].Name) + ' POSITION ' + IntToStr(Index + 1) + ';');
      Current.Move(CurrentIndex, Index);
    end;

    // 6. vincoli e indici nuovi o cambiati
    if PrimaryKeyChanged and (Modified.PrimaryKeyName <> '') then
      Lines.Add(TScriptGenerator.CreatePrimaryKey(Modified));

    for Index := 0 to Modified.UniqueConstraints.Count - 1 do
    begin
      OriginalIndex := Original.UniqueConstraints.IndexOf(Modified.UniqueConstraints[Index].Name);

      if (OriginalIndex < 0) or (UniqueSignature(Original.UniqueConstraints[OriginalIndex]) <> UniqueSignature(Modified.UniqueConstraints[Index])) then
        Lines.Add(TScriptGenerator.CreateTableUnique(Modified.UniqueConstraints[Index]));
    end;

    for Index := 0 to Modified.CheckConstraints.Count - 1 do
    begin
      OriginalIndex := Original.CheckConstraints.IndexOf(Modified.CheckConstraints[Index].Name);

      if (OriginalIndex < 0) or (CheckSignature(Original.CheckConstraints[OriginalIndex]) <> CheckSignature(Modified.CheckConstraints[Index])) then
        Lines.Add(CreateTableCheck(Modified.CheckConstraints[Index]));
    end;

    for Index := 0 to Modified.Indexes.Count - 1 do
    begin
      OriginalIndex := Original.Indexes.IndexOf(Modified.Indexes[Index].Name);

      if (OriginalIndex < 0) or (IndexSignature(Original.Indexes[OriginalIndex]) <> IndexSignature(Modified.Indexes[Index])) then
      begin
        Lines.Add(TScriptGenerator.CreateTableIndex(Modified.Indexes[Index]));

        // CREATE INDEX crea l'indice attivo
        if Modified.Indexes[Index].Inactive then
          Lines.Add('ALTER INDEX ' + SqlName(Modified.Indexes[Index].Name) + ' INACTIVE;');
      end
      else if Original.Indexes[OriginalIndex].Inactive <> Modified.Indexes[Index].Inactive then
      begin
        if Modified.Indexes[Index].Inactive then
          Lines.Add('ALTER INDEX ' + SqlName(Modified.Indexes[Index].Name) + ' INACTIVE;')
        else
          Lines.Add('ALTER INDEX ' + SqlName(Modified.Indexes[Index].Name) + ' ACTIVE;');
      end;
    end;

    for Index := 0 to Modified.ForeignKeys.Count - 1 do
    begin
      OriginalIndex := Original.ForeignKeys.IndexOf(Modified.ForeignKeys[Index].Name);

      if (OriginalIndex < 0) or (ForeignKeySignature(Original.ForeignKeys[OriginalIndex]) <> ForeignKeySignature(Modified.ForeignKeys[Index])) then
        Lines.Add(TScriptGenerator.CreateForeignKey(Modified.ForeignKeys[Index]));
    end;

    // 7. commenti
    if not SameDescription(Original, Modified) then
      AddComment(Lines, 'TABLE ' + SqlName(Modified.Name), Modified.Description);

    for Index := 0 to Modified.Fields.Count - 1 do
    begin
      ModifiedField := Modified.Fields[Index];
      OriginalIndex := Original.Fields.IndexOf(ModifiedField.Name);

      if OriginalIndex >= 0 then
      begin
        if not SameDescription(Original.Fields[OriginalIndex], ModifiedField) then
          AddComment(Lines, 'COLUMN ' + SqlName(Modified.Name) + '.' + SqlName(ModifiedField.Name), ModifiedField.Description);
      end
      else if Trim(ModifiedField.Description.Text) <> '' then
        AddComment(Lines, 'COLUMN ' + SqlName(Modified.Name) + '.' + SqlName(ModifiedField.Name), ModifiedField.Description);
    end;

    // descrizione degli indici: anche quando l'indice e' stato ricreato,
    // perche' DROP INDEX la toglie
    for Index := 0 to Modified.Indexes.Count - 1 do
    begin
      OriginalIndex := Original.Indexes.IndexOf(Modified.Indexes[Index].Name);

      if (OriginalIndex >= 0) and (IndexSignature(Original.Indexes[OriginalIndex]) = IndexSignature(Modified.Indexes[Index])) then
      begin
        if not SameDescription(Original.Indexes[OriginalIndex], Modified.Indexes[Index]) then
          AddComment(Lines, 'INDEX ' + SqlName(Modified.Indexes[Index].Name), Modified.Indexes[Index].Description);
      end
      else if Trim(Modified.Indexes[Index].Description.Text) <> '' then
        AddComment(Lines, 'INDEX ' + SqlName(Modified.Indexes[Index].Name), Modified.Indexes[Index].Description);
    end;

    Result := Lines.Text;
  finally
    FreeAndNil(Current);
    FreeAndNil(Lines);
  end;
end;

// ---------------------------------------------------------------------------
// Vista, procedura, funzione: CREATE OR ALTER per intero
// ---------------------------------------------------------------------------

class function TzmdAlter.View(Original, Modified: TzmdView): string;
var
  Lines: TStringList;
  Text: string;
begin
  Lines := TStringList.Create;
  try
    Text := TScriptGenerator.CreateView(Modified);

    if not Assigned(Original) or (TScriptGenerator.CreateView(Original) <> Text) then
      AddSourceStatement(Lines, Text);

    if (not Assigned(Original) and (Trim(Modified.Description.Text) <> '')) or (Assigned(Original) and not SameDescription(Original, Modified)) then
      AddComment(Lines, 'VIEW ' + SqlName(Modified.Name), Modified.Description);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

class function TzmdAlter.StoredProcedure(Original, Modified: TzmdProcedure): string;
var
  Lines: TStringList;
  Text: string;
  OriginalInput, OriginalOutput: TzCollection<TzmdParam>;
begin
  if Modified.Package <> '' then
    raise Exception.Create('La procedura ' + Modified.Name + ' sta nel package ' + Modified.Package + ': si modifica con il package');

  Lines := TStringList.Create;
  try
    Text := TScriptGenerator.CreateProcImpl(Modified);

    if not Assigned(Original) or (TScriptGenerator.CreateProcImpl(Original) <> Text) then
      AddSourceStatement(Lines, Text);

    if (not Assigned(Original) and (Trim(Modified.Description.Text) <> '')) or (Assigned(Original) and not SameDescription(Original, Modified)) then
      AddComment(Lines, 'PROCEDURE ' + SqlName(Modified.Name), Modified.Description);

    OriginalInput := nil;
    OriginalOutput := nil;

    if Assigned(Original) then
    begin
      OriginalInput := Original.ParamsInput;
      OriginalOutput := Original.ParamsOutput;
    end;

    AddParamComments(Lines, 'PROCEDURE PARAMETER ' + SqlName(Modified.Name), OriginalInput, Modified.ParamsInput);
    AddParamComments(Lines, 'PROCEDURE PARAMETER ' + SqlName(Modified.Name), OriginalOutput, Modified.ParamsOutput);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

class function TzmdAlter.StoredFunction(Original, Modified: TzmdFunction): string;
var
  Lines: TStringList;
  Text: string;
  OriginalParams: TzCollection<TzmdParam>;
begin
  if Modified.Package <> '' then
    raise Exception.Create('La funzione ' + Modified.Name + ' sta nel package ' + Modified.Package + ': si modifica con il package');

  Lines := TStringList.Create;
  try
    Text := TScriptGenerator.CreateFunctionImpl(Modified);

    if not Assigned(Original) or (TScriptGenerator.CreateFunctionImpl(Original) <> Text) then
      AddSourceStatement(Lines, Text);

    if (not Assigned(Original) and (Trim(Modified.Description.Text) <> '')) or (Assigned(Original) and not SameDescription(Original, Modified)) then
      AddComment(Lines, 'FUNCTION ' + SqlName(Modified.Name), Modified.Description);

    OriginalParams := nil;

    if Assigned(Original) then
      OriginalParams := Original.Params;

    AddParamComments(Lines, 'FUNCTION PARAMETER ' + SqlName(Modified.Name), OriginalParams, Modified.Params);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

// ---------------------------------------------------------------------------
// Trigger: ALTER TRIGGER con le sole parti cambiate
// ---------------------------------------------------------------------------

// Firebird: codice = suffisso - 1 per BEFORE, suffisso per AFTER, con
// suffisso = (evento1 shl 1) or (evento2 shl 3) or (evento3 shl 5) e
// evento 1 = INSERT, 2 = UPDATE, 3 = DELETE. Il suffisso e' sempre pari.
function TriggerTypeCode(Before, OnInsert, OnUpdate, OnDelete: Boolean): Int64;
var
  Suffix: Int64;
  Shift: Integer;

  procedure AddSlot(Present: Boolean; Slot: Integer);
  begin
    if not Present then
      Exit;

    Suffix := Suffix or (Int64(Slot) shl Shift);
    Inc(Shift, 2);
  end;

begin
  Suffix := 0;
  Shift := 1;

  AddSlot(OnInsert, 1);
  AddSlot(OnUpdate, 2);
  AddSlot(OnDelete, 3);

  if Suffix = 0 then
    Exit(0);

  if Before then
    Result := Suffix - 1
  else
    Result := Suffix;
end;

function DecodeTriggerType(TriggerType: Int64; out Before, OnInsert, OnUpdate, OnDelete: Boolean): Boolean;
var
  Suffix: Int64;
  Index, Slot: Integer;
begin
  Before := False;
  OnInsert := False;
  OnUpdate := False;
  OnDelete := False;

  // i trigger di database partono da 8192, quelli DDL sono negativi o enormi
  if (TriggerType < 1) or (TriggerType > 127) then
    Exit(False);

  Before := Odd(TriggerType);

  if Before then
    Suffix := TriggerType + 1
  else
    Suffix := TriggerType;

  for Index := 0 to 2 do
  begin
    Slot := (Suffix shr (1 + Index * 2)) and 3;

    case Slot of
      1:
        OnInsert := True;
      2:
        OnUpdate := True;
      3:
        OnDelete := True;
    end;
  end;

  Result := OnInsert or OnUpdate or OnDelete;
end;

function TriggerTypeText(TriggerType: Int64): string;
var
  Before, OnInsert, OnUpdate, OnDelete: Boolean;
  Events: string;

  procedure AddEvent(Present: Boolean; const Event: string);
  begin
    if not Present then
      Exit;

    if Events <> '' then
      Events := Events + ' OR ';

    Events := Events + Event;
  end;

begin
  if not DecodeTriggerType(TriggerType, Before, OnInsert, OnUpdate, OnDelete) then
    Exit('');

  Events := '';
  AddEvent(OnInsert, 'INSERT');
  AddEvent(OnUpdate, 'UPDATE');
  AddEvent(OnDelete, 'DELETE');

  if Before then
    Result := 'BEFORE ' + Events
  else
    Result := 'AFTER ' + Events;
end;

class function TzmdAlter.Trigger(Original, Modified: TzmdTrigger): string;
var
  Lines: TStringList;
  Header: string;
  SourceChanged: Boolean;
  TypeChanged: Boolean;
begin
  Lines := TStringList.Create;
  try
    if not Assigned(Original) then
      AddSourceStatement(Lines, TScriptGenerator.CreateTrigger(Modified))
    else
    begin
      SourceChanged := not SameLines(Original.Source, Modified.Source);
      // momento ed eventi si cambiano solo nei trigger di tabella
      TypeChanged := (Original.TriggerType <> Modified.TriggerType) and (TriggerTypeText(Modified.TriggerType) <> '');

      if SourceChanged or TypeChanged or (Original.Active <> Modified.Active) or (Original.Position <> Modified.Position) then
      begin
        Header := 'ALTER TRIGGER ' + SqlName(Modified.Name);

        if Original.Active <> Modified.Active then
        begin
          if Modified.Active then
            Header := Header + ' ACTIVE'
          else
            Header := Header + ' INACTIVE';
        end;

        if TypeChanged then
          Header := Header + ' ' + TriggerTypeText(Modified.TriggerType);

        if Original.Position <> Modified.Position then
          Header := Header + ' POSITION ' + IntToStr(Modified.Position);

        if SourceChanged then
          // il testo del trigger letto dal database comincia gia' con AS
          AddSourceStatement(Lines, Header + sLineBreak + TrimRight(Modified.Source.Text) + sLineBreak + '^')
        else
          Lines.Add(Header + ';');
      end;
    end;

    if (not Assigned(Original) and (Trim(Modified.Description.Text) <> '')) or (Assigned(Original) and not SameDescription(Original, Modified)) then
      AddComment(Lines, 'TRIGGER ' + SqlName(Modified.Name), Modified.Description);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

// ---------------------------------------------------------------------------
// Dominio
// ---------------------------------------------------------------------------

// Tipo del dominio come si scrive in CREATE e ALTER DOMAIN: il testo di
// META.DOMAINS non porta il set di caratteri, che si aggiunge ai tipi
// testuali perche' ALTER DOMAIN ... TYPE non lo cambi.
function DomainType(Domain: TzmdDomain): string;
var
  Text: string;
begin
  Result := Trim(Domain.FbDataType);
  Text := UpperCase(Result);

  if (Domain.CharacterSetName = '') or (Pos('CHARACTER SET', Text) > 0) then
    Exit;

  if Text.StartsWith('VARCHAR') or Text.StartsWith('CHAR') or (Text.StartsWith('BLOB') and (Pos('SUB_TYPE 1', Text) > 0)) then
    Result := Result + ' CHARACTER SET ' + Domain.CharacterSetName;
end;

// Valore predefinito senza la parola DEFAULT, come lo vuole SET DEFAULT.
function DefaultExpression(const Value: string): string;
begin
  Result := Trim(Value);

  if UpperCase(Result).StartsWith('DEFAULT') then
    Result := Trim(Copy(Result, Length('DEFAULT') + 1, MaxInt));
end;

class function TzmdAlter.Domain(Original, Modified: TzmdDomain): string;
var
  Lines: TStringList;
  Prefix: string;
begin
  Lines := TStringList.Create;
  try
    if not Assigned(Original) then
    begin
      Lines.Add(TScriptGenerator.Domain(Modified));

      if Trim(Modified.Description.Text) <> '' then
        AddComment(Lines, 'DOMAIN ' + SqlName(Modified.Name), Modified.Description);

      Exit(Lines.Text);
    end;

    Prefix := 'ALTER DOMAIN ' + SqlName(Modified.Name);

    if not SameText(DomainType(Original), DomainType(Modified)) then
      Lines.Add(Prefix + ' TYPE ' + DomainType(Modified) + ';');

    if DefaultExpression(Original.DefaultValue) <> DefaultExpression(Modified.DefaultValue) then
    begin
      if DefaultExpression(Modified.DefaultValue) <> '' then
        Lines.Add(Prefix + ' SET DEFAULT ' + DefaultExpression(Modified.DefaultValue) + ';')
      else
        Lines.Add(Prefix + ' DROP DEFAULT;');
    end;

    if Original.Required <> Modified.Required then
    begin
      if Modified.Required then
        Lines.Add(Prefix + ' SET NOT NULL;')
      else
        Lines.Add(Prefix + ' DROP NOT NULL;');
    end;

    // un dominio ha un solo vincolo, senza nome: per cambiarlo si toglie e
    // si rimette
    if Trim(Original.CheckConstraint) <> Trim(Modified.CheckConstraint) then
    begin
      if Trim(Original.CheckConstraint) <> '' then
        Lines.Add(TScriptGenerator.AlterDomainDropCheckConstraint(Modified));

      if Trim(Modified.CheckConstraint) <> '' then
        Lines.Add(TScriptGenerator.AlterDomainAddCheckConstraint(Modified));
    end;

    if not SameDescription(Original, Modified) then
      AddComment(Lines, 'DOMAIN ' + SqlName(Modified.Name), Modified.Description);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

// ---------------------------------------------------------------------------
// Generatore
// ---------------------------------------------------------------------------

class function TzmdAlter.Sequence(Original, Modified: TzmdGenerator): string;
var
  Lines: TStringList;
  Text: string;
begin
  if Modified.Increment = 0 then
    raise Exception.Create('L''incremento del generatore ' + Modified.Name + ' non può essere zero');

  Lines := TStringList.Create;
  try
    if not Assigned(Original) then
    begin
      Text := 'CREATE SEQUENCE ' + SqlName(Modified.Name) + ' START WITH ' + IntToStr(Modified.InitialValue);

      if Modified.Increment <> 1 then
        Text := Text + ' INCREMENT BY ' + IntToStr(Modified.Increment);

      Lines.Add(Text + ';');

      if Trim(Modified.Description.Text) <> '' then
        AddComment(Lines, 'SEQUENCE ' + SqlName(Modified.Name), Modified.Description);

      Exit(Lines.Text);
    end;

    // il valore iniziale non si confronta: si cambia solo ricreando il
    // generatore, che perderebbe il valore corrente
    if Original.Increment <> Modified.Increment then
      Lines.Add('ALTER SEQUENCE ' + SqlName(Modified.Name) + ' INCREMENT BY ' + IntToStr(Modified.Increment) + ';');

    if not SameDescription(Original, Modified) then
      AddComment(Lines, 'SEQUENCE ' + SqlName(Modified.Name), Modified.Description);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

// ---------------------------------------------------------------------------
// Package
// ---------------------------------------------------------------------------

class function TzmdAlter.Package(Original, Modified: TzmdPackage): string;
var
  Lines: TStringList;
  HeaderChanged, BodyChanged: Boolean;
  Index, Other: Integer;
  Routine, OriginalRoutine: TzMetadataItem;
begin
  Lines := TStringList.Create;
  try
    HeaderChanged := not Assigned(Original) or not SameLines(Original.Header, Modified.Header);
    BodyChanged := not Assigned(Original) or not SameLines(Original.Body, Modified.Body);

    // il testo letto dal database comincia con BEGIN: AS si scrive qui
    if HeaderChanged then
      AddSourceStatement(Lines, 'CREATE OR ALTER PACKAGE ' + SqlName(Modified.Name) + sLineBreak + 'AS' + sLineBreak + Trim(Modified.Header.Text) + sLineBreak + '^');

    // dopo l'intestazione il corpo va ricompilato anche se non e' cambiato:
    // Firebird lo lascia da validare (RDB$VALID_BODY_FLAG)
    if (HeaderChanged or BodyChanged) and (Trim(Modified.Body.Text) <> '') then
      AddSourceStatement(Lines, 'RECREATE PACKAGE BODY ' + SqlName(Modified.Name) + sLineBreak + 'AS' + sLineBreak + Trim(Modified.Body.Text) + sLineBreak + '^');

    if (not Assigned(Original) and (Trim(Modified.Description.Text) <> '')) or (Assigned(Original) and not SameDescription(Original, Modified)) then
      AddComment(Lines, 'PACKAGE ' + SqlName(Modified.Name), Modified.Description);

    // descrizioni delle routine: quelle cambiate rispetto all'originale con lo
    // stesso nome, e quelle che l'originale non ha (anche vuote: COMMENT ...
    // IS NULL). I nomi possono essere qualificati (PACKAGE.ROUTINE, come li
    // scrive il caricatore) e le procedure copiate con Assign restano senza
    // nome: quelle si saltano
    for Index := 0 to Modified.Procedures.Count - 1 do
    begin
      Routine := Modified.Procedures[Index];
      if Routine.Name = '' then
        Continue;

      OriginalRoutine := nil;
      if Assigned(Original) then
        for Other := 0 to Original.Procedures.Count - 1 do
          if SameText(Original.Procedures[Other].Name, Routine.Name) then
            OriginalRoutine := Original.Procedures[Other];

      if not Assigned(OriginalRoutine) or not SameDescription(OriginalRoutine, Routine) then
        AddComment(Lines, 'PROCEDURE ' + SqlName(Modified.Name) + '.' + SqlName(PackageRoutineName(Modified.Name, Routine.Name)), Routine.Description);
    end;

    for Index := 0 to Modified.Functions.Count - 1 do
    begin
      Routine := Modified.Functions[Index];
      if Routine.Name = '' then
        Continue;

      OriginalRoutine := nil;
      if Assigned(Original) then
        for Other := 0 to Original.Functions.Count - 1 do
          if SameText(Original.Functions[Other].Name, Routine.Name) then
            OriginalRoutine := Original.Functions[Other];

      if (not Assigned(OriginalRoutine) and Assigned(Original)) or (Assigned(OriginalRoutine) and not SameDescription(OriginalRoutine, Routine)) or
        (not Assigned(Original) and (Trim(Routine.Description.Text) <> '')) then
        AddComment(Lines, 'FUNCTION ' + SqlName(Modified.Name) + '.' + SqlName(PackageRoutineName(Modified.Name, Routine.Name)), Routine.Description);
    end;

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

// ---------------------------------------------------------------------------
// Eccezione e ruolo
// ---------------------------------------------------------------------------

class function TzmdAlter.StoredException(Original, Modified: TzmdException): string;
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    if not Assigned(Original) then
      Lines.Add('CREATE EXCEPTION ' + SqlName(Modified.Name) + ' ' + QuotedText(Modified.Message) + ';')
    // ALTER EXCEPTION cambia il solo messaggio e tiene il numero, a cui
    // possono riferirsi i programmi (SQLCODE e GDSCODE restano uguali)
    else if Original.Message <> Modified.Message then
      Lines.Add('ALTER EXCEPTION ' + SqlName(Modified.Name) + ' ' + QuotedText(Modified.Message) + ';');

    if (not Assigned(Original) and (Trim(Modified.Description.Text) <> '')) or (Assigned(Original) and not SameDescription(Original, Modified)) then
      AddComment(Lines, 'EXCEPTION ' + SqlName(Modified.Name), Modified.Description);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

class function TzmdAlter.Role(Original, Modified: TzmdRole): string;
var
  Lines: TStringList;
begin
  if Assigned(Original) and not SameText(Original.Name, Modified.Name) then
    raise Exception.Create('Il ruolo ' + Original.Name + ' non si può rinominare');

  Lines := TStringList.Create;
  try
    if not Assigned(Original) then
      Lines.Add('CREATE ROLE ' + SqlName(Modified.Name) + ';');

    if (not Assigned(Original) and (Trim(Modified.Description.Text) <> '')) or (Assigned(Original) and not SameDescription(Original, Modified)) then
      AddComment(Lines, 'ROLE ' + SqlName(Modified.Name), Modified.Description);

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

// ---------------------------------------------------------------------------
// Scelta per tipo
// ---------------------------------------------------------------------------

class function TzmdAlter.ForItem(Original, Modified: TzMetadataItem): string;
begin
  if Modified is TzmdTable then
    Result := Table(TzmdTable(Original), TzmdTable(Modified))
  else if Modified is TzmdView then
    Result := View(TzmdView(Original), TzmdView(Modified))
  else if Modified is TzmdProcedure then
    Result := StoredProcedure(TzmdProcedure(Original), TzmdProcedure(Modified))
  else if Modified is TzmdFunction then
    Result := StoredFunction(TzmdFunction(Original), TzmdFunction(Modified))
  else if Modified is TzmdTrigger then
    Result := Trigger(TzmdTrigger(Original), TzmdTrigger(Modified))
  else if Modified is TzmdDomain then
    Result := Domain(TzmdDomain(Original), TzmdDomain(Modified))
  else if Modified is TzmdGenerator then
    Result := Sequence(TzmdGenerator(Original), TzmdGenerator(Modified))
  else if Modified is TzmdPackage then
    Result := Package(TzmdPackage(Original), TzmdPackage(Modified))
  else if Modified is TzmdException then
    Result := StoredException(TzmdException(Original), TzmdException(Modified))
  else if Modified is TzmdRole then
    Result := Role(TzmdRole(Original), TzmdRole(Modified))
  else
    raise Exception.Create('Modifica non gestita per ' + Modified.ClassName);
end;

end.
