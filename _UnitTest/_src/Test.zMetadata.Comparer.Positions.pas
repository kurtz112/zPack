// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit Test.zMetadata.Comparer.Positions;

// Test DUnitX delle posizioni delle colonne nel confronto dei metadati
// (fase 3 del compare completo di zFbExpert, lavoro
// OUT\20261125-archivio-script-dml\zFbExpert-compare):
// - TMetadataComparer.SimulatedFieldOrder: ordine del dettaglio dopo i
//   blocchi CREATE (campi aggiunti in fondo, tabelle nuove con i campi
//   calcolati dopo);
// - TMetadataComparer.TablePositionLines: posizioni da 1 a N solo per le
//   tabelle fuori ordine, campi in piu' del dettaglio ignorati, nomi fra
//   virgolette;
// - TMetadataComparer.Compare: blocco "ALTER - Tables.Positions" acceso e
//   spento dal parametro Alter.TablePositions.
// Modelli costruiti in memoria: niente Firebird.

interface

uses
  System.SysUtils,
  System.Classes,
  DUnitX.TestFramework,
  zMetadata,
  zMetadata.Comparer,
  zMetadata.Comparer.Params;

type
  [TestFixture]
  TTestPosizioniColonne = class
  private
    FMaster: TzMetadata;
    FDetail: TzMetadata;
    FLines: TStringList;
    // campi come 'NOME' oppure 'NOME=espressione' per un campo calcolato
    function AddTable(Model: TzMetadata; const TableName: string; const Fields: array of string): TzmdTable;
    function Positions(Master, Detail: TzmdTable; AddFields: Boolean = True): string;
    function Order(Master, Detail: TzmdTable; AddFields: Boolean = True): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Ordine_CampiMancantiInFondo;
    [Test]
    procedure Ordine_SenzaAggiuntaRestaQuelloDelDettaglio;
    [Test]
    procedure Ordine_TabellaNuovaCalcolatiInFondo;

    [Test]
    procedure Posizioni_StessoOrdineNessunaRiga;
    [Test]
    procedure Posizioni_CampoAggiuntoInFondoNessunaRiga;
    [Test]
    procedure Posizioni_CampoAggiuntoInMezzoTuttiDaUnoAN;
    [Test]
    procedure Posizioni_CampoSpostato;
    [Test]
    procedure Posizioni_CampiInPiuDelDettaglioNonContano;
    [Test]
    procedure Posizioni_CampiInPiuESpostamentoSoloCampiDelMaster;
    [Test]
    procedure Posizioni_CampoNonAggiuntoNonSiScrive;
    [Test]
    procedure Posizioni_TabellaNuovaConCalcolatoInMezzo;
    [Test]
    procedure Posizioni_TabellaNuovaConCalcolatoInFondoNessunaRiga;
    [Test]
    procedure Posizioni_NomiFraVirgolette;

    [Test]
    procedure Confronto_BloccoDopoICampi;
    [Test]
    procedure Confronto_ParametroSpento;
  end;

implementation

procedure TTestPosizioniColonne.Setup;
begin
  FMaster := TzMetadata.Create(nil);
  FDetail := TzMetadata.Create(nil);
  FLines := TStringList.Create;
end;

procedure TTestPosizioniColonne.TearDown;
begin
  FreeAndNil(FLines);
  FreeAndNil(FDetail);
  FreeAndNil(FMaster);
end;

function TTestPosizioniColonne.AddTable(Model: TzMetadata; const TableName: string; const Fields: array of string): TzmdTable;
var
  Spec: string;
  Field: TzmdTableField;
  Separator: Integer;
begin
  Result := Model.Tables.Add;
  Result.Name := TableName;

  for Spec in Fields do
  begin
    Field := Result.Fields.Add;
    Separator := Pos('=', Spec);

    if Separator > 0 then
    begin
      Field.Name := Copy(Spec, 1, Separator - 1);
      Field.CalculatedSource := '(' + Copy(Spec, Separator + 1, MaxInt) + ')';
    end
    else
    begin
      Field.Name := Spec;
      Field.FbDataType := 'INTEGER';
    end;
  end;
end;

function TTestPosizioniColonne.Positions(Master, Detail: TzmdTable; AddFields: Boolean): string;
begin
  FLines.Clear;
  TMetadataComparer.TablePositionLines(Master, Detail, AddFields, FLines);
  Result := Trim(FLines.Text);
end;

function TTestPosizioniColonne.Order(Master, Detail: TzmdTable; AddFields: Boolean): string;
var
  Names: TStringList;
begin
  Names := TStringList.Create;
  try
    TMetadataComparer.SimulatedFieldOrder(Master, Detail, AddFields, Names);
    Result := Names.CommaText;
  finally
    FreeAndNil(Names);
  end;
end;

// ---------------------------------------------------------------------------
// ordine simulato
// ---------------------------------------------------------------------------

procedure TTestPosizioniColonne.Ordine_CampiMancantiInFondo;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C', 'D']);
  Detail := AddTable(FDetail, 'T', ['A', 'C', 'X']);

  Assert.AreEqual('A,C,X,B,D', Order(Master, Detail));
end;

procedure TTestPosizioniColonne.Ordine_SenzaAggiuntaRestaQuelloDelDettaglio;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C']);
  Detail := AddTable(FDetail, 'T', ['C', 'A']);

  Assert.AreEqual('C,A', Order(Master, Detail, False));
end;

procedure TTestPosizioniColonne.Ordine_TabellaNuovaCalcolatiInFondo;
var
  Master: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'TOT=A*2', 'B']);

  Assert.AreEqual('A,B,TOT', Order(Master, nil));
end;

// ---------------------------------------------------------------------------
// righe delle posizioni
// ---------------------------------------------------------------------------

procedure TTestPosizioniColonne.Posizioni_StessoOrdineNessunaRiga;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C']);
  Detail := AddTable(FDetail, 'T', ['A', 'B', 'C']);

  Assert.IsFalse(TMetadataComparer.TablePositionLines(Master, Detail, True, FLines));
  Assert.AreEqual(0, FLines.Count);
end;

procedure TTestPosizioniColonne.Posizioni_CampoAggiuntoInFondoNessunaRiga;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C']);
  Detail := AddTable(FDetail, 'T', ['A', 'B']);

  Assert.AreEqual('', Positions(Master, Detail));
end;

procedure TTestPosizioniColonne.Posizioni_CampoAggiuntoInMezzoTuttiDaUnoAN;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C']);
  Detail := AddTable(FDetail, 'T', ['A', 'C']);

  Assert.IsTrue(TMetadataComparer.TablePositionLines(Master, Detail, True, FLines));
  Assert.AreEqual(
    'ALTER TABLE T ALTER COLUMN A POSITION 1;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN B POSITION 2;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN C POSITION 3;', Trim(FLines.Text));
end;

procedure TTestPosizioniColonne.Posizioni_CampoSpostato;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C']);
  Detail := AddTable(FDetail, 'T', ['B', 'A', 'C']);

  Assert.AreEqual(
    'ALTER TABLE T ALTER COLUMN A POSITION 1;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN B POSITION 2;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN C POSITION 3;', Positions(Master, Detail));
end;

procedure TTestPosizioniColonne.Posizioni_CampiInPiuDelDettaglioNonContano;
var
  Master, Detail: TzmdTable;
begin
  // X e Y spariscono con DROP - Tables.Fields, o restano in mezzo se quel
  // blocco e' spento: l'ordine dei campi del master e' comunque giusto
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C']);
  Detail := AddTable(FDetail, 'T', ['X', 'A', 'Y', 'B', 'C']);

  Assert.AreEqual('', Positions(Master, Detail));
end;

procedure TTestPosizioniColonne.Posizioni_CampiInPiuESpostamentoSoloCampiDelMaster;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B']);
  Detail := AddTable(FDetail, 'T', ['X', 'B', 'A']);

  Assert.AreEqual(
    'ALTER TABLE T ALTER COLUMN A POSITION 1;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN B POSITION 2;', Positions(Master, Detail));
end;

procedure TTestPosizioniColonne.Posizioni_CampoNonAggiuntoNonSiScrive;
var
  Master, Detail: TzmdTable;
begin
  // CREATE - Tables.Fields spento: B non ci sara', e una POSITION su B
  // fermerebbe lo script
  Master := AddTable(FMaster, 'T', ['A', 'B', 'C']);
  Detail := AddTable(FDetail, 'T', ['A', 'C']);
  Assert.AreEqual('', Positions(Master, Detail, False));

  Detail.Fields.Clear;
  Detail.Fields.Add.Name := 'C';
  Detail.Fields.Add.Name := 'A';
  Assert.AreEqual(
    'ALTER TABLE T ALTER COLUMN A POSITION 1;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN C POSITION 2;', Positions(Master, Detail, False));
end;

procedure TTestPosizioniColonne.Posizioni_TabellaNuovaConCalcolatoInMezzo;
var
  Master: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'TOT=A*2', 'B']);

  Assert.AreEqual(
    'ALTER TABLE T ALTER COLUMN A POSITION 1;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN TOT POSITION 2;' + sLineBreak +
    'ALTER TABLE T ALTER COLUMN B POSITION 3;', Positions(Master, nil));
end;

procedure TTestPosizioniColonne.Posizioni_TabellaNuovaConCalcolatoInFondoNessunaRiga;
var
  Master: TzmdTable;
begin
  Master := AddTable(FMaster, 'T', ['A', 'B', 'TOT=A+B']);

  Assert.AreEqual('', Positions(Master, nil));
end;

procedure TTestPosizioniColonne.Posizioni_NomiFraVirgolette;
var
  Master, Detail: TzmdTable;
begin
  Master := AddTable(FMaster, 'tab_minuscola', ['A', 'campo b']);
  Detail := AddTable(FDetail, 'tab_minuscola', ['campo b', 'A']);

  Assert.AreEqual(
    'ALTER TABLE "tab_minuscola" ALTER COLUMN A POSITION 1;' + sLineBreak +
    'ALTER TABLE "tab_minuscola" ALTER COLUMN "campo b" POSITION 2;', Positions(Master, Detail));
end;

// ---------------------------------------------------------------------------
// confronto completo
// ---------------------------------------------------------------------------

procedure TTestPosizioniColonne.Confronto_BloccoDopoICampi;
var
  Comparer: TMetadataComparer;
  Script: string;
  FieldsAt, PositionsAt, AddAt: Integer;
begin
  AddTable(FMaster, 'T', ['A', 'B', 'C']);
  AddTable(FDetail, 'T', ['A', 'C']);
  AddTable(FMaster, 'UGUALE', ['A', 'B']);
  AddTable(FDetail, 'UGUALE', ['A', 'B']);

  Comparer := TMetadataComparer.Create;
  try
    Comparer.CompareParams.Select([ddlCreate, ddlAlter]);
    Comparer.Compare(FMaster, FDetail, nil);
    Script := Comparer.Script.Text;
  finally
    FreeAndNil(Comparer);
  end;

  AddAt := Pos('ALTER TABLE T ADD B', Script);
  FieldsAt := Pos('CREATE - Tables.Fields', Script);
  PositionsAt := Pos('ALTER - Tables.Positions', Script);

  Assert.IsTrue(AddAt > 0, 'manca l''aggiunta del campo B');
  Assert.IsTrue(PositionsAt > FieldsAt, 'il blocco delle posizioni deve venire dopo quello dei campi');
  Assert.IsTrue(PositionsAt > AddAt, 'le posizioni devono venire dopo l''ADD');
  Assert.IsTrue(Pos('ALTER TABLE T ALTER COLUMN B POSITION 2;', Script) > PositionsAt);
  Assert.AreEqual(0, Pos('ALTER TABLE UGUALE ALTER COLUMN', Script), 'la tabella gia'' in ordine non si tocca');
end;

procedure TTestPosizioniColonne.Confronto_ParametroSpento;
var
  Comparer: TMetadataComparer;
  Script: string;
begin
  AddTable(FMaster, 'T', ['A', 'B', 'C']);
  AddTable(FDetail, 'T', ['B', 'A', 'C']);

  Comparer := TMetadataComparer.Create;
  try
    Comparer.CompareParams.Select([ddlCreate, ddlAlter]);
    Assert.IsTrue(Comparer.CompareParams.Alter.TablePositions, 'Select([ddlAlter]) deve accendere le posizioni');

    Comparer.CompareParams.Alter.TablePositions := False;
    Comparer.Compare(FMaster, FDetail, nil);
    Script := Comparer.Script.Text;
  finally
    FreeAndNil(Comparer);
  end;

  Assert.AreEqual(0, Pos('POSITION', Script));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPosizioniColonne);

end.
