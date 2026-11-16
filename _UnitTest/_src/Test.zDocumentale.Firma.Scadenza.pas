// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-12
// ---------------------------------------------------------------------------
unit Test.zDocumentale.Firma.Scadenza;

// Test DUnitX del calcolo della scadenza della busta di firma (Mantis #341):
// FirmaCalcolaScadenzaSecondi e FirmaPromemoriaAmmessi di zDocumentale.Firma.Types.
// Nessuna dipendenza da database o interfaccia.

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  zDocumentale.Firma.Types;

type
  [TestFixture]
  TTestFirmaScadenza = class
  public
    [Test]
    procedure SenzaLimite_ValeLaScadenzaConfigurata;
    [Test]
    procedure ConLimiteCheScadePrimaDelTetto_ValeIlLimite;
    [Test]
    procedure ConLimiteOltreIlTetto_ValeIlTetto;
    [Test]
    procedure ConLimiteUgualeAlTetto_ValeIlTetto;
    [Test]
    procedure ConLimiteGiaPassato_ZeroPerchePraticaScaduta;
    [Test]
    procedure ConLimiteEsattamenteScaduto_ZeroPerchePraticaScaduta;
    [Test]
    procedure ConTettoNonConfigurato_VaIlLimite;
    [Test]
    procedure Promemoria_ScadenzaDelFornitore_Ammessi;
    [Test]
    procedure Promemoria_ScadenzaBreve_NonAmmessi;
    [Test]
    procedure Promemoria_ScadenzaGiustoSopraLaSoglia_Ammessi;
    [Test]
    procedure Promemoria_ScadenzaGiustoSottoLaSoglia_NonAmmessi;
  end;

implementation

const
  UnGiorno = 86400;

procedure TTestFirmaScadenza.SenzaLimite_ValeLaScadenzaConfigurata;
begin
  Assert.AreEqual(Int64(1209600), FirmaCalcolaScadenzaSecondi(False, 0, 1209600));
end;

procedure TTestFirmaScadenza.ConLimiteCheScadePrimaDelTetto_ValeIlLimite;
begin
  // incarico che inizia fra 5 ore, tetto 14 giorni
  Assert.AreEqual(Int64(18000), FirmaCalcolaScadenzaSecondi(True, 18000, 1209600));
end;

procedure TTestFirmaScadenza.ConLimiteOltreIlTetto_ValeIlTetto;
begin
  // incarico fra 60 giorni, tetto 14 giorni: la busta non supera la scadenza configurata
  Assert.AreEqual(Int64(1209600), FirmaCalcolaScadenzaSecondi(True, 60 * UnGiorno, 1209600));
end;

procedure TTestFirmaScadenza.ConLimiteUgualeAlTetto_ValeIlTetto;
begin
  Assert.AreEqual(Int64(1209600), FirmaCalcolaScadenzaSecondi(True, 1209600, 1209600));
end;

procedure TTestFirmaScadenza.ConLimiteGiaPassato_ZeroPerchePraticaScaduta;
begin
  Assert.AreEqual(Int64(0), FirmaCalcolaScadenzaSecondi(True, -3600, 1209600));
end;

procedure TTestFirmaScadenza.ConLimiteEsattamenteScaduto_ZeroPerchePraticaScaduta;
begin
  Assert.AreEqual(Int64(0), FirmaCalcolaScadenzaSecondi(True, 0, 1209600));
end;

procedure TTestFirmaScadenza.ConTettoNonConfigurato_VaIlLimite;
begin
  Assert.AreEqual(Int64(7200), FirmaCalcolaScadenzaSecondi(True, 7200, 0));
end;

procedure TTestFirmaScadenza.Promemoria_ScadenzaDelFornitore_Ammessi;
begin
  // 0 = nessuna scadenza breve richiesta dal documento
  Assert.IsTrue(FirmaPromemoriaAmmessi(0, 3));
end;

procedure TTestFirmaScadenza.Promemoria_ScadenzaBreve_NonAmmessi;
begin
  // la prova del 2026-11-11: 7200 secondi con promemoria a 3 giorni -> ERR0176
  Assert.IsFalse(FirmaPromemoriaAmmessi(7200, 3));
end;

procedure TTestFirmaScadenza.Promemoria_ScadenzaGiustoSopraLaSoglia_Ammessi;
begin
  Assert.IsTrue(FirmaPromemoriaAmmessi(4 * UnGiorno, 3));
end;

procedure TTestFirmaScadenza.Promemoria_ScadenzaGiustoSottoLaSoglia_NonAmmessi;
begin
  Assert.IsFalse(FirmaPromemoriaAmmessi(4 * UnGiorno - 1, 3));
end;

initialization

TDUnitX.RegisterTestFixture(TTestFirmaScadenza);

end.
