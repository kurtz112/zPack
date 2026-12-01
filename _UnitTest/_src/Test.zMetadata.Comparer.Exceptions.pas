// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit Test.zMetadata.Comparer.Exceptions;

// Test DUnitX delle eccezioni nel confronto dei metadati (fase 4 del compare
// completo di zFbExpert, lavoro OUT\20261125-archivio-script-dml\
// zFbExpert-compare): blocchi CREATE, ALTER e DROP - Exceptions, eliminazione
// spenta di predefinito, nomi di sistema esclusi, avviso quando le eccezioni
// non sono state lette (ExceptionsAvailable falso).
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
  TTestEccezioniConfronto = class
  private
    FMaster: TzMetadata;
    FDetail: TzMetadata;
    FComparer: TMetadataComparer;
    procedure AddException(Model: TzMetadata; const Name, Message: string);
    function Run(Blocks: TDDLBlocks): string;
    function Occurrences(const Text, Part: string): Integer;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Creazione_EccezioneDelSoloMaster;
    [Test]
    procedure Creazione_PrimaDelleTabelle;
    [Test]
    procedure Modifica_MessaggioCambiato;
    [Test]
    procedure Modifica_UgualiNessunaIstruzione;
    [Test]
    procedure Eliminazione_SpentaDiPredefinito;
    [Test]
    procedure Eliminazione_AccesaAMano;
    [Test]
    procedure NomiDiSistemaEsclusi;
    [Test]
    procedure MetaVecchio_SoloAvvisoUnaVolta;
    [Test]
    procedure Parametri_SelectAccendeCreaEModifica;
  end;

implementation

procedure TTestEccezioniConfronto.Setup;
begin
  FMaster := TzMetadata.Create(nil);
  FDetail := TzMetadata.Create(nil);
  FComparer := TMetadataComparer.Create;
  FComparer.ExceptionsAvailable := True;
end;

procedure TTestEccezioniConfronto.TearDown;
begin
  FreeAndNil(FComparer);
  FreeAndNil(FDetail);
  FreeAndNil(FMaster);
end;

procedure TTestEccezioniConfronto.AddException(Model: TzMetadata; const Name, Message: string);
var
  Item: TzmdException;
begin
  Item := Model.Exceptions.Add;
  Item.Name := Name;
  Item.Message := Message;
end;

function TTestEccezioniConfronto.Run(Blocks: TDDLBlocks): string;
begin
  FComparer.CompareParams.Select(Blocks);
  FComparer.Compare(FMaster, FDetail, nil);
  Result := FComparer.Script.Text;
end;

function TTestEccezioniConfronto.Occurrences(const Text, Part: string): Integer;
var
  Start: Integer;
begin
  Result := 0;
  Start := Pos(Part, Text);

  while Start > 0 do
  begin
    Inc(Result);
    Start := Pos(Part, Text, Start + Length(Part));
  end;
end;

procedure TTestEccezioniConfronto.Creazione_EccezioneDelSoloMaster;
var
  Script: string;
begin
  AddException(FMaster, 'E', 'Errore');
  AddException(FMaster, 'NUOVA', 'L''importo non torna');
  AddException(FDetail, 'E', 'Errore');

  Script := Run([ddlCreate]);

  Assert.IsTrue(Pos('CREATE EXCEPTION NUOVA ''L''''importo non torna'';', Script) > 0, Script);
  Assert.AreEqual(0, Pos('CREATE EXCEPTION E ', Script), 'E c''e'' gia'' nel dettaglio');
end;

procedure TTestEccezioniConfronto.Creazione_PrimaDelleTabelle;
var
  Master: TzmdTable;
  Script: string;
begin
  AddException(FMaster, 'NUOVA', 'Messaggio');
  Master := FMaster.Tables.Add;
  Master.Name := 'T';
  Master.Fields.Add.Name := 'A';
  Master.Fields[0].FbDataType := 'INTEGER';

  Script := Run([ddlCreate]);

  Assert.IsTrue(Pos('CREATE - Exceptions', Script) > 0);
  Assert.IsTrue(Pos('CREATE - Exceptions', Script) < Pos('CREATE - Tables', Script), 'le eccezioni vanno prima delle tabelle, delle funzioni e delle procedure');
end;

procedure TTestEccezioniConfronto.Modifica_MessaggioCambiato;
var
  Script: string;
begin
  AddException(FMaster, 'E', 'Messaggio nuovo');
  AddException(FDetail, 'E', 'Messaggio vecchio');

  Script := Run([ddlAlter]);

  Assert.IsTrue(Pos('ALTER EXCEPTION E ''Messaggio nuovo'';', Script) > 0, Script);
  Assert.AreEqual(0, Pos('CREATE EXCEPTION', Script));
end;

procedure TTestEccezioniConfronto.Modifica_UgualiNessunaIstruzione;
var
  Script: string;
begin
  AddException(FMaster, 'E', 'Uguale');
  AddException(FDetail, 'E', 'Uguale');

  Script := Run([ddlCreate, ddlAlter, ddlDrop]);

  Assert.AreEqual(0, Pos('EXCEPTION', Script), Script);
end;

procedure TTestEccezioniConfronto.Eliminazione_SpentaDiPredefinito;
var
  Script: string;
begin
  AddException(FDetail, 'VECCHIA', 'Da togliere');

  Script := Run([ddlDrop]);

  Assert.IsFalse(FComparer.CompareParams.Drop.Exceptions, 'Select([ddlDrop]) non deve accendere l''eliminazione delle eccezioni');
  Assert.AreEqual(0, Pos('DROP EXCEPTION', Script));
end;

procedure TTestEccezioniConfronto.Eliminazione_AccesaAMano;
var
  Script: string;
begin
  AddException(FDetail, 'VECCHIA', 'Da togliere');
  AddException(FDetail, 'minuscola', 'Fra virgolette');

  FComparer.CompareParams.Select([ddlDrop]);
  FComparer.CompareParams.Drop.Exceptions := True;
  FComparer.Compare(FMaster, FDetail, nil);
  Script := FComparer.Script.Text;

  Assert.IsTrue(Pos('DROP EXCEPTION VECCHIA;', Script) > 0, Script);
  Assert.IsTrue(Pos('DROP EXCEPTION "minuscola";', Script) > 0, Script);
end;

procedure TTestEccezioniConfronto.NomiDiSistemaEsclusi;
var
  Script: string;
begin
  AddException(FMaster, 'PLG$NUOVA', 'Del plugin');
  AddException(FMaster, 'RDB$X', 'Di sistema');
  AddException(FDetail, 'PLG$VECCHIA', 'Del plugin');

  FComparer.CompareParams.Select([ddlCreate, ddlAlter, ddlDrop]);
  FComparer.CompareParams.Drop.Exceptions := True;
  FComparer.Compare(FMaster, FDetail, nil);
  Script := FComparer.Script.Text;

  Assert.AreEqual(0, Pos('EXCEPTION', Script), Script);
end;

procedure TTestEccezioniConfronto.MetaVecchio_SoloAvvisoUnaVolta;
var
  Script: string;
begin
  AddException(FMaster, 'E', 'Errore');
  AddException(FMaster, 'NUOVA', 'Messaggio');

  FComparer.ExceptionsAvailable := False;
  FComparer.CompareParams.Select([ddlCreate, ddlAlter, ddlDrop]);
  FComparer.CompareParams.Drop.Exceptions := True;
  FComparer.Compare(FMaster, FDetail, nil);
  Script := FComparer.Script.Text;

  Assert.AreEqual(0, Pos('CREATE EXCEPTION', Script), 'con META vecchio le eccezioni non si creano');
  Assert.AreEqual(1, Occurrences(Script, 'Eccezioni non confrontate'), Script);
end;

procedure TTestEccezioniConfronto.Parametri_SelectAccendeCreaEModifica;
begin
  FComparer.CompareParams.Select([ddlCreate, ddlAlter, ddlDrop]);

  Assert.IsTrue(FComparer.CompareParams.Add.Exceptions);
  Assert.IsTrue(FComparer.CompareParams.Alter.Exceptions);
  Assert.IsFalse(FComparer.CompareParams.Drop.Exceptions);

  FComparer.CompareParams.Select([]);
  Assert.IsFalse(FComparer.CompareParams.Add.Exceptions);
  Assert.IsFalse(FComparer.CompareParams.Alter.Exceptions);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestEccezioniConfronto);

end.
