// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-28
// ---------------------------------------------------------------------------
unit Test.zDocumentale.Protocollo.Pec;

// Test DUnitX di InviaPec e VerificaInvio del contratto di protocollo (ZDOC-MOT-014) e
// di InviaMail, la mail ordinaria spedita dal fornitore (ZDOC-MOT-015):
// comportamento della classe base e dei record di esito. Nessuna dipendenza da
// database, rete o interfaccia.

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  zDocumentale.Protocollo.Types,
  zDocumentale.Protocollo.Intf,
  zDocumentale.Protocollo.ProviderBase;

type
  // fornitore di prova che non ridefinisce nulla
  TProviderProvaSenzaPec = class(TzProtocolloProviderBase)
  public
    function Nome: string; override;
  end;

  [TestFixture]
  TTestProtocolloPec = class
  public
    [Test]
    procedure InviaPec_ClasseBase_NonSupportato;
    [Test]
    procedure InviaPec_ClasseBase_MessaggioCitaFornitoreEOperazione;
    [Test]
    procedure VerificaInvio_ClasseBase_NonSupportato;
    [Test]
    procedure VerificaInvio_ClasseBase_MessaggioCitaFornitoreEOperazione;
    [Test]
    procedure ClasseBase_NonDichiaraInviaPec;
    [Test]
    procedure NonSupportato_SiIntercettaConErroreGenerale;
    [Test]
    procedure Verifica_SenzaCasella_NonInviato;
    [Test]
    procedure Verifica_ConCasella_Inviato;
    [Test]
    procedure Verifica_Clear_SvuotaTutto;
    [Test]
    procedure Invio_Clear_RiportaAiPredefiniti;
    [Test]
    procedure EsitoInvio_Clear_NonOk;
    // ZC 28.11.2026: InviaMail (ZDOC-MOT-015)
    [Test]
    procedure InviaMail_ClasseBase_NonSupportato;
    [Test]
    procedure InviaMail_ClasseBase_MessaggioCitaFornitoreEOperazione;
    [Test]
    procedure ClasseBase_NonDichiaraInviaMail;
    [Test]
    procedure InviaMail_UsaLaRichiestaDellaPec;
  end;

implementation

{ TProviderProvaSenzaPec }

function TProviderProvaSenzaPec.Nome: string;
begin
  result := 'PROVA';
end;

{ TTestProtocolloPec }

procedure TTestProtocolloPec.InviaPec_ClasseBase_NonSupportato;
var
  Provider: IzProtocolloProvider;
  Invio: TzProtocolloInvioPec;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Invio.Clear;
  Assert.WillRaise(
    procedure
    begin
      Provider.InviaPec('1', Invio);
    end,
    EzProtocolloNonSupportato);
end;

procedure TTestProtocolloPec.InviaPec_ClasseBase_MessaggioCitaFornitoreEOperazione;
var
  Provider: IzProtocolloProvider;
  Invio: TzProtocolloInvioPec;
  Messaggio: string;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Invio.Clear;
  Messaggio := '';
  try
    Provider.InviaPec('1', Invio);
  except
    on E: EzProtocolloNonSupportato do
      Messaggio := E.Message;
  end;
  Assert.AreEqual('Il fornitore di protocollo "PROVA" non supporta l''operazione InviaPec', Messaggio);
end;

procedure TTestProtocolloPec.VerificaInvio_ClasseBase_NonSupportato;
var
  Provider: IzProtocolloProvider;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Assert.WillRaise(
    procedure
    begin
      Provider.VerificaInvio('1');
    end,
    EzProtocolloNonSupportato);
end;

procedure TTestProtocolloPec.VerificaInvio_ClasseBase_MessaggioCitaFornitoreEOperazione;
var
  Provider: IzProtocolloProvider;
  Messaggio: string;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Messaggio := '';
  try
    Provider.VerificaInvio('1');
  except
    on E: EzProtocolloNonSupportato do
      Messaggio := E.Message;
  end;
  Assert.AreEqual('Il fornitore di protocollo "PROVA" non supporta l''operazione VerificaInvio', Messaggio);
end;

procedure TTestProtocolloPec.ClasseBase_NonDichiaraInviaPec;
var
  Provider: IzProtocolloProvider;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Assert.IsFalse(pfInviaPec in Provider.Funzionalita);
end;

procedure TTestProtocolloPec.NonSupportato_SiIntercettaConErroreGenerale;
var
  Provider: IzProtocolloProvider;
  Intercettato: Boolean;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Intercettato := False;
  try
    Provider.VerificaInvio('1');
  except
    on EzProtocolloErrore do
      Intercettato := True;
  end;
  Assert.IsTrue(Intercettato);
end;

procedure TTestProtocolloPec.Verifica_SenzaCasella_NonInviato;
var
  Esito: TzProtocolloEsitoVerificaInvio;
begin
  Esito.Clear;
  Assert.IsFalse(Esito.Inviato);
end;

procedure TTestProtocolloPec.Verifica_ConCasella_Inviato;
var
  Esito: TzProtocolloEsitoVerificaInvio;
begin
  Esito.Clear;
  Esito.Casella := 'ente@pec.example.it';
  Assert.IsTrue(Esito.Inviato);
end;

procedure TTestProtocolloPec.Verifica_Clear_SvuotaTutto;
var
  Esito: TzProtocolloEsitoVerificaInvio;
begin
  Esito.Casella := 'ente@pec.example.it';
  SetLength(Esito.Accettazioni, 2);
  SetLength(Esito.Consegne, 1);
  SetLength(Esito.MancateConsegne, 3);
  Esito.Clear;
  Assert.AreEqual('', Esito.Casella);
  Assert.AreEqual(0, Length(Esito.Accettazioni));
  Assert.AreEqual(0, Length(Esito.Consegne));
  Assert.AreEqual(0, Length(Esito.MancateConsegne));
end;

procedure TTestProtocolloPec.Invio_Clear_RiportaAiPredefiniti;
var
  Invio: TzProtocolloInvioPec;
begin
  Invio.Oggetto := 'Atto';
  Invio.SoloPrincipale := True;
  Invio.Segnatura := psCompleta;
  SetLength(Invio.Destinatari, 1);
  Invio.Clear;
  Assert.AreEqual('', Invio.Oggetto);
  Assert.IsFalse(Invio.SoloPrincipale);
  Assert.IsTrue(Invio.Segnatura = psNessuna);
  Assert.AreEqual(0, Length(Invio.Destinatari));
end;

procedure TTestProtocolloPec.EsitoInvio_Clear_NonOk;
var
  Esito: TzProtocolloEsitoInvio;
begin
  Esito.Ok := True;
  Esito.IdMessaggio := 'ABC';
  Esito.Clear;
  Assert.IsFalse(Esito.Ok);
  Assert.AreEqual('', Esito.IdMessaggio);
end;

procedure TTestProtocolloPec.InviaMail_ClasseBase_NonSupportato;
var
  Provider: IzProtocolloProvider;
  Invio: TzProtocolloInvioMail;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Invio.Clear;
  Assert.WillRaise(
    procedure
    begin
      Provider.InviaMail('1', Invio);
    end,
    EzProtocolloNonSupportato);
end;

procedure TTestProtocolloPec.InviaMail_ClasseBase_MessaggioCitaFornitoreEOperazione;
var
  Provider: IzProtocolloProvider;
  Invio: TzProtocolloInvioMail;
  Messaggio: string;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Invio.Clear;
  Messaggio := '';
  try
    Provider.InviaMail('1', Invio);
  except
    on E: EzProtocolloNonSupportato do
      Messaggio := E.Message;
  end;
  Assert.AreEqual('Il fornitore di protocollo "PROVA" non supporta l''operazione InviaMail', Messaggio);
end;

procedure TTestProtocolloPec.ClasseBase_NonDichiaraInviaMail;
var
  Provider: IzProtocolloProvider;
begin
  Provider := TProviderProvaSenzaPec.Create;
  Assert.IsFalse(pfInviaMail in Provider.Funzionalita);
end;

procedure TTestProtocolloPec.InviaMail_UsaLaRichiestaDellaPec;
var
  Invio: TzProtocolloInvioMail;
  Pec: TzProtocolloInvioPec;
begin
  // la richiesta della mail ordinaria ha gli stessi dati della PEC: un solo record, due nomi
  Invio.Clear;
  Invio.Mittente := 'ente@esempio.invalid';
  Invio.Oggetto := 'Atto';
  Invio.SoloPrincipale := True;
  Pec := Invio;
  Assert.AreEqual('ente@esempio.invalid', Pec.Mittente);
  Assert.AreEqual('Atto', Pec.Oggetto);
  Assert.IsTrue(Pec.SoloPrincipale);
  Assert.IsTrue(Pec.Segnatura = psNessuna);
end;

initialization

TDUnitX.RegisterTestFixture(TTestProtocolloPec);

end.
