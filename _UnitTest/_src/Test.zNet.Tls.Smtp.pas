// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit Test.zNet.Tls.Smtp;

// Prove della scelta della modalita' TLS dell'invio SMTP (ModalitaTlsSmtp in
// zNet.Tls, specifica ZDOC-PEC-002): STARTTLS sulla porta 587, TLS implicito
// sulle altre porte, scelta a mano con I/E/R, nessuna cifratura per il resto.
// Nessuna connessione di rete: si prova solo la traduzione da parametri a codice.

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  IdExplicitTLSClientServerBase,
  zNet.Tls;

type
  [TestFixture]
  TTestModalitaTlsSmtp = class
  public
    [Test]
    procedure PortaSottomissioneUsaStartTls;
    [Test]
    procedure PorteCifrateImplicitamenteRestanoImplicite;
    [Test]
    procedure ScelteManualiValgonoSuQualunquePorta;
    [Test]
    procedure ValoriDiversiNonCifrano;
    [Test]
    procedure MaiuscoleESpaziNonContano;
    [Test]
    procedure CodiciTraduconoLeModalitaIndy;
  end;

implementation

procedure TTestModalitaTlsSmtp.PortaSottomissioneUsaStartTls;
begin
  Assert.AreEqual('E', ModalitaTlsSmtp('S', 587));
end;

procedure TTestModalitaTlsSmtp.PorteCifrateImplicitamenteRestanoImplicite;
begin
  // comportamento di prima: ogni porta diversa dalla 587 resta in TLS implicito
  Assert.AreEqual('I', ModalitaTlsSmtp('S', 465));
  Assert.AreEqual('I', ModalitaTlsSmtp('S', 25));
  Assert.AreEqual('I', ModalitaTlsSmtp('S', 2465));
end;

procedure TTestModalitaTlsSmtp.ScelteManualiValgonoSuQualunquePorta;
begin
  Assert.AreEqual('E', ModalitaTlsSmtp('E', 25));
  Assert.AreEqual('R', ModalitaTlsSmtp('R', 587));
  Assert.AreEqual('I', ModalitaTlsSmtp('I', 587));
  Assert.AreEqual('R', ModalitaTlsSmtp('r', 2525));
end;

procedure TTestModalitaTlsSmtp.ValoriDiversiNonCifrano;
begin
  Assert.AreEqual('N', ModalitaTlsSmtp('N', 587));
  Assert.AreEqual('N', ModalitaTlsSmtp('N', 465));
  Assert.AreEqual('N', ModalitaTlsSmtp('', 587));
  Assert.AreEqual('N', ModalitaTlsSmtp('SI', 465));
  Assert.AreEqual('N', ModalitaTlsSmtp('1', 465));
end;

procedure TTestModalitaTlsSmtp.MaiuscoleESpaziNonContano;
begin
  Assert.AreEqual('E', ModalitaTlsSmtp(' s ', 587));
  Assert.AreEqual('I', ModalitaTlsSmtp('s', 465));
  Assert.AreEqual('E', ModalitaTlsSmtp(' e', 25));
end;

procedure TTestModalitaTlsSmtp.CodiciTraduconoLeModalitaIndy;
var
  Modalita: TIdUseTLS;
begin
  // il codice scelto dalla porta deve arrivare a Indy come la modalita' attesa
  Assert.IsTrue(Modalita.FromString(ModalitaTlsSmtp('S', 587)) = utUseExplicitTLS);
  Assert.IsTrue(Modalita.FromString(ModalitaTlsSmtp('S', 465)) = utUseImplicitTLS);
  Assert.IsTrue(Modalita.FromString(ModalitaTlsSmtp('R', 25)) = utUseRequireTLS);
  Assert.IsTrue(Modalita.FromString(ModalitaTlsSmtp('N', 587)) = utNoTLSSupport);
end;

initialization

TDUnitX.RegisterTestFixture(TTestModalitaTlsSmtp);

end.
