// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-18
// ---------------------------------------------------------------------------
unit Test.zOffice.Reports.Dataset;

// Test DUnitX per zOffice.Reports.Dataset: la ricerca di un dataset per nome
// non deve mai sostituire in silenzio un nome sconosciuto con un altro dataset
// (Mantis #246), e il messaggio per l'utente deve dire quale dataset manca.

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  zOffice.Reports.Dataset;

type
  [TestFixture]
  TTestRicercaDataSet = class
  private
    function Nomi: TArray<string>;
    function NomiPipe: TArray<string>;
  public
    [Test]
    procedure NomeEsatto_Trovato;
    [Test]
    procedure NomeSenzaDistinzioneMaiuscole_Trovato;
    [Test]
    procedure NomeDellaPipe_Trovato;
    [Test]
    procedure NomeSconosciuto_NonTrovato;
    [Test]
    procedure NomeVuoto_NonTrovato;
    [Test]
    procedure ElencoVuoto_NonTrovato;
    [Test]
    procedure Messaggio_DiceIlDatasetMancanteEQuelliRegistrati;
    [Test]
    procedure Messaggio_SenzaDatasetRegistrati_Lo_Dice;
  end;

implementation

function TTestRicercaDataSet.Nomi: TArray<string>;
begin
  result := ['Pagamenti', 'Studenti_Studenti'];
end;

function TTestRicercaDataSet.NomiPipe: TArray<string>;
begin
  result := ['frxPagamenti', 'frxStudenti'];
end;

procedure TTestRicercaDataSet.NomeEsatto_Trovato;
begin
  Assert.AreEqual(1, TzRicercaDataSet.Trova('Studenti_Studenti', Nomi, NomiPipe));
end;

procedure TTestRicercaDataSet.NomeSenzaDistinzioneMaiuscole_Trovato;
begin
  Assert.AreEqual(0, TzRicercaDataSet.Trova('pagamenti', Nomi, NomiPipe));
end;

procedure TTestRicercaDataSet.NomeDellaPipe_Trovato;
begin
  Assert.AreEqual(1, TzRicercaDataSet.Trova('FRXSTUDENTI', Nomi, NomiPipe));
end;

procedure TTestRicercaDataSet.NomeSconosciuto_NonTrovato;
begin
  // il caso del ticket 246: il nome del modello non esiste, nessuna sostituzione
  Assert.AreEqual(-1, TzRicercaDataSet.Trova('Pagamenti_Righe', Nomi, NomiPipe));
end;

procedure TTestRicercaDataSet.NomeVuoto_NonTrovato;
begin
  Assert.AreEqual(-1, TzRicercaDataSet.Trova('', Nomi, NomiPipe));
end;

procedure TTestRicercaDataSet.ElencoVuoto_NonTrovato;
begin
  Assert.AreEqual(-1, TzRicercaDataSet.Trova('Pagamenti', [], []));
end;

procedure TTestRicercaDataSet.Messaggio_DiceIlDatasetMancanteEQuelliRegistrati;
var
  Messaggio: string;
begin
  Messaggio := TzRicercaDataSet.MessaggioMancante('Pagamenti_Righe', Nomi);

  Assert.IsTrue(Messaggio.Contains('"Pagamenti_Righe"'), 'manca il nome del dataset richiesto');
  Assert.IsTrue(Messaggio.Contains('Pagamenti, Studenti_Studenti'), 'mancano i dataset registrati');
end;

procedure TTestRicercaDataSet.Messaggio_SenzaDatasetRegistrati_Lo_Dice;
begin
  Assert.IsTrue(TzRicercaDataSet.MessaggioMancante('Pagamenti_Righe', []).Contains('nessun dataset'));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestRicercaDataSet);

end.
