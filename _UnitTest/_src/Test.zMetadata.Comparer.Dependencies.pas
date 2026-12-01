// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit Test.zMetadata.Comparer.Dependencies;

// Test DUnitX delle dipendenze nel confronto dei metadati (fase 6 del compare
// completo di zFbExpert, lavoro OUT\20261125-archivio-script-dml\
// zFbExpert-compare): oggetti del dettaglio svuotati quando dipendono da uno
// che cambia (interfaccia di procedura, campo eliminato, vista modificata,
// intestazione di package), ripristino dallo stesso elenco dopo i DROP,
// interfacce cambiate scritte con il corpo vuoto prima dei corpi, avviso con
// META vecchio, campi calcolati segnalati e non svuotati.
// Modelli costruiti in memoria, dipendenze scritte a mano come le darebbe
// META.DEPENDENCIES: niente Firebird.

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
  TTestDipendenzeConfronto = class
  private
    FMaster: TzMetadata;
    FDetail: TzMetadata;
    FComparer: TMetadataComparer;
    function AddProcedure(Model: TzMetadata; const Name: string; const Params: array of string; const Body: string): TzmdProcedure;
    function AddTable(Model: TzMetadata; const Name: string; const Fields: array of string): TzmdTable;
    function AddTrigger(Model: TzMetadata; const Name, TableName, Body: string): TzmdTrigger;
    function AddView(Model: TzMetadata; const Name: string; const Fields: array of string; const Body: string): TzmdView;
    procedure AddDependency(const Dependent: string; DependentType: Integer; const DependedOn: string; DependedOnType: Integer; const FieldName: string = '';
      const PackageName: string = ''; const DependentField: string = '');
    function Run(Blocks: TDDLBlocks): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure InterfacciaCambiata_ChiamanteSvuotatoERimesso;
    [Test]
    procedure InterfacciaCambiata_CorpoVuotoPrimaDeiCorpi;
    [Test]
    procedure SoloCorpoCambiato_NienteDisattivazione;
    [Test]
    procedure CampoEliminato_TriggerSvuotato;
    [Test]
    procedure CampoEliminatoMaDropSpento_NienteDisattivazione;
    [Test]
    procedure VistaModificata_VistaCheLaUsaSvuotata;
    [Test]
    procedure IntestazionePackageCambiata_ChiamanteSvuotato;
    [Test]
    procedure PackageSvuotato_CorpoRimessoDopoIDrop;
    [Test]
    procedure ProceduraDelSoloDettaglioEliminata_NonSiRimette;
    [Test]
    procedure BloccoAlterSpento_SiRimetteLaVersioneDelDettaglio;
    [Test]
    procedure CampoCalcolato_SegnalatoENonSvuotato;
    [Test]
    procedure MetaVecchio_SoloAvviso;
    [Test]
    procedure VistaVuota_ColonneEFromRdbDatabase;
    [Test]
    procedure Parametri_SelectAccendeLeDipendenze;
  end;

implementation

procedure TTestDipendenzeConfronto.Setup;
begin
  FMaster := TzMetadata.Create(nil);
  FDetail := TzMetadata.Create(nil);
  FComparer := TMetadataComparer.Create;
  FComparer.DependenciesAvailable := True;
end;

procedure TTestDipendenzeConfronto.TearDown;
begin
  FreeAndNil(FComparer);
  FreeAndNil(FDetail);
  FreeAndNil(FMaster);
end;

// Params: "NOME=TIPO" di ingresso
function TTestDipendenzeConfronto.AddProcedure(Model: TzMetadata; const Name: string; const Params: array of string; const Body: string): TzmdProcedure;
var
  Spec: string;
  Param: TzmdParam;
begin
  Result := Model.Procedures.Add;
  Result.Name := Name;

  for Spec in Params do
  begin
    Param := Result.ParamsInput.Add;
    Param.Name := Copy(Spec, 1, Pos('=', Spec) - 1);
    Param.FbDataType := Copy(Spec, Pos('=', Spec) + 1, MaxInt);
  end;

  Result.Source.Text := 'BEGIN' + sLineBreak + Body + sLineBreak + 'END';
end;

function TTestDipendenzeConfronto.AddTable(Model: TzMetadata; const Name: string; const Fields: array of string): TzmdTable;
var
  FieldName: string;
  Field: TzmdTableField;
begin
  Result := Model.Tables.Add;
  Result.Name := Name;

  for FieldName in Fields do
  begin
    Field := Result.Fields.Add;
    Field.Name := FieldName;
    Field.FbDataType := 'INTEGER';
  end;
end;

function TTestDipendenzeConfronto.AddTrigger(Model: TzMetadata; const Name, TableName, Body: string): TzmdTrigger;
begin
  Result := Model.Triggers.Add;
  Result.Name := Name;
  Result.TableName := TableName;
  // BEFORE INSERT
  Result.TriggerType := 1;
  Result.Source.Text := 'BEGIN' + sLineBreak + Body + sLineBreak + 'END';
end;

function TTestDipendenzeConfronto.AddView(Model: TzMetadata; const Name: string; const Fields: array of string; const Body: string): TzmdView;
var
  FieldName: string;
  Field: TzmdViewField;
begin
  Result := Model.Views.Add;
  Result.Name := Name;

  for FieldName in Fields do
  begin
    Field := Result.Fields.Add;
    Field.Name := FieldName;
    Field.FbDataType := 'INTEGER';
  end;

  Result.Source.Text := Body;
end;

procedure TTestDipendenzeConfronto.AddDependency(const Dependent: string; DependentType: Integer; const DependedOn: string; DependedOnType: Integer;
  const FieldName, PackageName, DependentField: string);
begin
  FDetail.ObjectDependencies.AddDependency(Dependent, DependentType, DependentField, DependedOn, DependedOnType, FieldName, PackageName);
  FDetail.ObjectDependencies.Loaded := True;
end;

function TTestDipendenzeConfronto.Run(Blocks: TDDLBlocks): string;
begin
  FComparer.CompareParams.Select(Blocks);
  FComparer.Compare(FMaster, FDetail, nil);
  Result := FComparer.Script.Text;
end;

procedure TTestDipendenzeConfronto.InterfacciaCambiata_ChiamanteSvuotatoERimesso;
var
  Script: string;
  DeactivationAt, RestoreAt, QueueAt: Integer;
begin
  AddProcedure(FMaster, 'P', ['A=INTEGER', 'B=INTEGER'], '  EXIT;');
  AddProcedure(FMaster, 'Q', [], '  EXECUTE PROCEDURE P(1, 2);');
  AddProcedure(FDetail, 'P', ['A=INTEGER'], '  EXIT;');
  AddProcedure(FDetail, 'Q', [], '  EXECUTE PROCEDURE P(1);');
  AddDependency('Q', TzmdObjectDependency.dtProcedure, 'P', TzmdObjectDependency.dtProcedure, 'A');

  Script := Run([ddlAlter]);

  Assert.AreEqual(1, FComparer.DeactivatedObjects.Count, Script);
  Assert.AreEqual('P:Q', FComparer.DeactivatedObjects[0]);

  DeactivationAt := Pos('DEPENDENCIES - Deactivation', Script);
  RestoreAt := Pos('DEPENDENCIES - Restore', Script);
  Assert.IsTrue(DeactivationAt > 0, Script);
  Assert.IsTrue(RestoreAt > DeactivationAt, Script);

  // Q si svuota con l'interfaccia di oggi e torna con il corpo del master
  // solo nel ripristino, non nel blocco ALTER - Procs
  QueueAt := Pos('EXECUTE PROCEDURE P(1, 2);', Script);
  Assert.IsTrue(QueueAt > RestoreAt, 'Q si rimette nel ripristino');
  Assert.AreEqual(0, Pos('EXECUTE PROCEDURE P(1, 2);', Script, QueueAt + 1), 'Q compare una volta sola');
  Assert.IsTrue(Pos('CREATE OR ALTER PROCEDURE Q', Script) < Pos('ALTER - Procs (interface)', Script), 'Q svuotata prima di cambiare P');
end;

procedure TTestDipendenzeConfronto.InterfacciaCambiata_CorpoVuotoPrimaDeiCorpi;
var
  Script: string;
  InterfaceAt: Integer;
begin
  AddProcedure(FMaster, 'P', ['A=INTEGER', 'B=INTEGER'], '  EXIT; -- corpo vero');
  AddProcedure(FDetail, 'P', ['A=INTEGER'], '  EXIT;');

  Script := Run([ddlAlter]);

  InterfaceAt := Pos('ALTER - Procs (interface)', Script);
  Assert.IsTrue(InterfaceAt > 0, Script);
  // interfaccia nuova con il corpo vuoto, poi il corpo vero nel blocco dei corpi
  Assert.IsTrue(Pos('  EXIT;' + sLineBreak + 'END', Script, InterfaceAt) > InterfaceAt, Script);
  Assert.IsTrue(Pos('EXIT; -- corpo vero', Script) > InterfaceAt, 'i corpi dopo le interfacce');
  Assert.AreEqual(0, FComparer.DeactivatedObjects.Count, 'nessuno usa P');
end;

procedure TTestDipendenzeConfronto.SoloCorpoCambiato_NienteDisattivazione;
var
  Script: string;
begin
  AddProcedure(FMaster, 'P', ['A=INTEGER'], '  EXIT; -- nuovo');
  AddProcedure(FMaster, 'Q', [], '  EXECUTE PROCEDURE P(1);');
  AddProcedure(FDetail, 'P', ['A=INTEGER'], '  EXIT;');
  AddProcedure(FDetail, 'Q', [], '  EXECUTE PROCEDURE P(1);');
  AddDependency('Q', TzmdObjectDependency.dtProcedure, 'P', TzmdObjectDependency.dtProcedure, 'A');

  Script := Run([ddlAlter]);

  Assert.AreEqual(0, FComparer.DeactivatedObjects.Count, Script);
  Assert.AreEqual(0, Pos('ALTER - Procs (interface)', Script), 'interfaccia uguale');
  Assert.AreEqual(0, Pos('DEPENDENCIES - Restore', Script));
end;

procedure TTestDipendenzeConfronto.CampoEliminato_TriggerSvuotato;
var
  Script: string;
  DropFieldAt, RestoreAt: Integer;
begin
  AddTable(FMaster, 'T', ['A']);
  AddTable(FDetail, 'T', ['A', 'B']);
  AddTrigger(FMaster, 'T_BI', 'T', '  NEW.A = 1;');
  AddTrigger(FDetail, 'T_BI', 'T', '  NEW.A = NEW.B;');
  AddDependency('T_BI', TzmdObjectDependency.dtTrigger, 'T', TzmdObjectDependency.dtTable, 'B');
  AddDependency('T_BI', TzmdObjectDependency.dtTrigger, 'T', TzmdObjectDependency.dtTable, 'A');

  Script := Run([ddlAlter, ddlDrop]);

  Assert.AreEqual('T:T_BI', FComparer.DeactivatedObjects.CommaText, Script);
  Assert.IsTrue(Pos('ALTER TRIGGER T_BI' + sLineBreak + 'AS' + sLineBreak + 'BEGIN' + sLineBreak + '  EXIT;', Script) > 0, Script);

  DropFieldAt := Pos('ALTER TABLE T DROP B', Script);
  RestoreAt := Pos('DEPENDENCIES - Restore', Script);
  Assert.IsTrue(DropFieldAt > 0, Script);
  Assert.IsTrue(RestoreAt > DropFieldAt, 'il trigger torna dopo il DROP del campo');
  Assert.IsTrue(Pos('NEW.A = 1;', Script) > RestoreAt, 'torna il corpo del master');
end;

procedure TTestDipendenzeConfronto.CampoEliminatoMaDropSpento_NienteDisattivazione;
var
  Script: string;
begin
  AddTable(FMaster, 'T', ['A']);
  AddTable(FDetail, 'T', ['A', 'B']);
  AddTrigger(FMaster, 'T_BI', 'T', '  NEW.A = NEW.B;');
  AddTrigger(FDetail, 'T_BI', 'T', '  NEW.A = NEW.B;');
  AddDependency('T_BI', TzmdObjectDependency.dtTrigger, 'T', TzmdObjectDependency.dtTable, 'B');

  Script := Run([ddlAlter]);

  Assert.AreEqual(0, FComparer.DeactivatedObjects.Count, 'il campo non si elimina: chi lo usa resta com''e''');
end;

procedure TTestDipendenzeConfronto.VistaModificata_VistaCheLaUsaSvuotata;
var
  Script: string;
  RestoreAt: Integer;
begin
  AddTable(FMaster, 'T', ['A', 'B']);
  AddTable(FDetail, 'T', ['A', 'B']);
  AddView(FMaster, 'V', ['A', 'B'], 'SELECT T.A, T.B FROM T');
  AddView(FDetail, 'V', ['A', 'B'], 'SELECT T.A, T.A FROM T');
  AddView(FMaster, 'W', ['A'], 'SELECT V.A FROM V');
  AddView(FDetail, 'W', ['A'], 'SELECT V.A FROM V');
  AddDependency('W', TzmdObjectDependency.dtView, 'V', TzmdObjectDependency.dtTable, 'A');

  Script := Run([ddlAlter]);

  Assert.AreEqual('V:W', FComparer.DeactivatedObjects.CommaText, Script);
  Assert.IsTrue(Pos('ALTER VIEW W (', Script) > 0, Script);
  Assert.IsTrue(Pos('CAST(NULL AS INTEGER)' + sLineBreak + 'FROM RDB$DATABASE', Script) > 0, Script);

  RestoreAt := Pos('DEPENDENCIES - Restore', Script);
  Assert.IsTrue(Pos('SELECT V.A FROM V', Script) > RestoreAt, 'W torna nel ripristino');
  Assert.IsTrue(Pos('SELECT T.A, T.B FROM T', Script) < RestoreAt, 'V si modifica nel blocco ALTER - Views');
end;

procedure TTestDipendenzeConfronto.IntestazionePackageCambiata_ChiamanteSvuotato;
var
  Script: string;
  MasterPackage, DetailPackage: TzmdPackage;
begin
  MasterPackage := FMaster.Packages.Add;
  MasterPackage.Name := 'PK';
  MasterPackage.Header.Text := 'BEGIN' + sLineBreak + '  FUNCTION F(A INTEGER, B INTEGER) RETURNS INTEGER;' + sLineBreak + 'END';
  MasterPackage.Body.Text := 'BEGIN' + sLineBreak + '  FUNCTION F(A INTEGER, B INTEGER) RETURNS INTEGER AS BEGIN RETURN A; END' + sLineBreak + 'END';
  DetailPackage := FDetail.Packages.Add;
  DetailPackage.Name := 'PK';
  DetailPackage.Header.Text := 'BEGIN' + sLineBreak + '  FUNCTION F(A INTEGER) RETURNS INTEGER;' + sLineBreak + 'END';
  DetailPackage.Body.Text := 'BEGIN' + sLineBreak + '  FUNCTION F(A INTEGER) RETURNS INTEGER AS BEGIN RETURN A; END' + sLineBreak + 'END';

  AddProcedure(FMaster, 'Q', [], '  X = PK.F(1, 2);');
  AddProcedure(FDetail, 'Q', [], '  X = PK.F(1);');
  AddDependency('Q', TzmdObjectDependency.dtProcedure, 'F', TzmdObjectDependency.dtFunction, '', 'PK');

  Script := Run([ddlAlter]);

  Assert.AreEqual('P:Q', FComparer.DeactivatedObjects.CommaText, Script);
  Assert.IsTrue(Pos('X = PK.F(1, 2);', Script) > Pos('DEPENDENCIES - Restore', Script), 'Q torna dopo il package');
end;

procedure TTestDipendenzeConfronto.PackageSvuotato_CorpoRimessoDopoIDrop;
var
  Script: string;
  MasterPackage, DetailPackage: TzmdPackage;
  RestoreAt: Integer;
begin
  AddProcedure(FMaster, 'P', ['A=INTEGER', 'B=INTEGER'], '  EXIT;');
  AddProcedure(FDetail, 'P', ['A=INTEGER'], '  EXIT;');

  MasterPackage := FMaster.Packages.Add;
  MasterPackage.Name := 'PK';
  MasterPackage.Header.Text := 'BEGIN' + sLineBreak + '  PROCEDURE G;' + sLineBreak + 'END';
  MasterPackage.Body.Text := 'BEGIN' + sLineBreak + '  PROCEDURE G AS BEGIN EXECUTE PROCEDURE P(1, 2); END' + sLineBreak + 'END';
  DetailPackage := FDetail.Packages.Add;
  DetailPackage.Name := 'PK';
  DetailPackage.Header.Text := MasterPackage.Header.Text;
  DetailPackage.Body.Text := 'BEGIN' + sLineBreak + '  PROCEDURE G AS BEGIN EXECUTE PROCEDURE P(1); END' + sLineBreak + 'END';
  AddDependency('PK', TzmdObjectDependency.dtPackageBody, 'P', TzmdObjectDependency.dtProcedure, 'A');

  Script := Run([ddlAlter]);

  Assert.AreEqual('K:PK', FComparer.DeactivatedObjects.CommaText, Script);
  Assert.IsTrue(Pos('DROP PACKAGE BODY PK', Script) > 0, Script);

  RestoreAt := Pos('DEPENDENCIES - Restore', Script);
  Assert.IsTrue(Pos('RECREATE PACKAGE BODY PK', Script) > RestoreAt, Script);
  Assert.AreEqual(Pos('RECREATE PACKAGE BODY PK', Script), Pos('RECREATE PACKAGE BODY', Script), 'il corpo si rimette una volta sola');
end;

procedure TTestDipendenzeConfronto.ProceduraDelSoloDettaglioEliminata_NonSiRimette;
var
  Script: string;
begin
  AddProcedure(FDetail, 'VECCHIA', [], '  EXIT;');
  AddProcedure(FDetail, 'Q', [], '  EXECUTE PROCEDURE VECCHIA;');
  AddProcedure(FDetail, 'R', [], '  EXECUTE PROCEDURE Q;');
  AddDependency('Q', TzmdObjectDependency.dtProcedure, 'VECCHIA', TzmdObjectDependency.dtProcedure);

  Script := Run([ddlAlter, ddlDrop]);

  // Q dipende da una procedura eliminata, ed e' anche lei del solo dettaglio:
  // si svuota (cosi' VECCHIA si puo' eliminare) e poi il DROP la toglie
  Assert.AreEqual('P:Q', FComparer.DeactivatedObjects.CommaText, Script);
  Assert.AreEqual(0, Pos('EXECUTE PROCEDURE VECCHIA;', Script, Pos('DEPENDENCIES - Restore', Script) + 1), 'non si rimette');
end;

procedure TTestDipendenzeConfronto.BloccoAlterSpento_SiRimetteLaVersioneDelDettaglio;
var
  Script: string;
begin
  AddTable(FMaster, 'T', ['A']);
  AddTable(FDetail, 'T', ['A', 'B']);
  AddTrigger(FMaster, 'T_BI', 'T', '  NEW.A = 1;');
  AddTrigger(FDetail, 'T_BI', 'T', '  NEW.A = 2;');
  AddDependency('T_BI', TzmdObjectDependency.dtTrigger, 'T', TzmdObjectDependency.dtTable, 'B');

  FComparer.CompareParams.Select([ddlAlter, ddlDrop]);
  FComparer.CompareParams.Alter.Triggers := False;
  FComparer.Compare(FMaster, FDetail, nil);
  Script := FComparer.Script.Text;

  Assert.IsTrue(Pos('NEW.A = 2;', Script) > Pos('DEPENDENCIES - Restore', Script), 'torna com''era');
  Assert.AreEqual(0, Pos('NEW.A = 1;', Script), 'il master non si porta: il blocco e'' spento');
end;

procedure TTestDipendenzeConfronto.CampoCalcolato_SegnalatoENonSvuotato;
var
  Script: string;
begin
  AddTable(FMaster, 'T', ['A']);
  AddTable(FDetail, 'T', ['A', 'B', 'C']);
  AddDependency('T', TzmdObjectDependency.dtComputedField, 'T', TzmdObjectDependency.dtTable, 'B', '', 'C');

  Script := Run([ddlAlter, ddlDrop]);

  Assert.AreEqual(0, FComparer.DeactivatedObjects.Count);
  Assert.AreEqual(1, FComparer.NotDeactivatedObjects.Count);
  Assert.IsTrue(Pos('-- Non disattivato (da controllare): T.C usa T', Script) > 0, Script);
end;

procedure TTestDipendenzeConfronto.MetaVecchio_SoloAvviso;
var
  Script: string;
begin
  AddProcedure(FMaster, 'P', ['A=INTEGER', 'B=INTEGER'], '  EXIT;');
  AddProcedure(FMaster, 'Q', [], '  EXECUTE PROCEDURE P(1, 2);');
  AddProcedure(FDetail, 'P', ['A=INTEGER'], '  EXIT;');
  AddProcedure(FDetail, 'Q', [], '  EXECUTE PROCEDURE P(1);');
  AddDependency('Q', TzmdObjectDependency.dtProcedure, 'P', TzmdObjectDependency.dtProcedure, 'A');
  FComparer.DependenciesAvailable := False;

  Script := Run([ddlAlter]);

  Assert.AreEqual(0, FComparer.DeactivatedObjects.Count);
  Assert.IsTrue(Pos('-- Dipendenze non disattivate', Script) > 0, Script);
  Assert.AreEqual(0, Pos('DEPENDENCIES - Restore', Script));
end;

procedure TTestDipendenzeConfronto.VistaVuota_ColonneEFromRdbDatabase;
var
  View: TzmdView;
  Text: string;
begin
  View := AddView(FDetail, 'V', ['A', 'B'], 'SELECT 1, 2 FROM RDB$DATABASE');
  View.Fields[1].FbDataType := 'VARCHAR(10) CHARACTER SET UTF8';

  Text := TMetadataComparer.EmptyViewText(View);

  Assert.AreEqual('ALTER VIEW V (' + sLineBreak + '    A,' + sLineBreak + '    B)' + sLineBreak + 'AS' + sLineBreak + 'SELECT' + sLineBreak + '    CAST(NULL AS INTEGER),' +
    sLineBreak + '    CAST(NULL AS VARCHAR(10) CHARACTER SET UTF8)' + sLineBreak + 'FROM RDB$DATABASE' + sLineBreak + '^' + sLineBreak, Text);
end;

procedure TTestDipendenzeConfronto.Parametri_SelectAccendeLeDipendenze;
var
  Params: TCompareParams;
begin
  Params := TCompareParams.Create;
  try
    Params.Select([ddlAlter]);
    Assert.IsTrue(Params.Alter.Dependencies);
    Params.Select([ddlCreate]);
    Assert.IsFalse(Params.Alter.Dependencies);
  finally
    FreeAndNil(Params);
  end;
end;

initialization

TDUnitX.RegisterTestFixture(TTestDipendenzeConfronto);

end.
