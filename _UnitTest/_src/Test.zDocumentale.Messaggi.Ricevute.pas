// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-19
// ---------------------------------------------------------------------------
unit Test.zDocumentale.Messaggi.Ricevute;

// Test DUnitX del riconoscimento delle ricevute PEC (accettazione, consegna,
// non accettazione, mancata consegna) di TzMessaggioSmtpProvider.EstraiRicevuta:
// la logica di analisi e' alimentata con il contenuto di file .eml, senza
// casella IMAP, senza rete e senza database.
// Le prove sulle ricevute vere (Aruba, ReeVo, Legalmail, Telecompost) leggono
// la cartella D:\AI\SRC\__tmp\test\073 e passano senza provare nulla se non esiste.

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  DUnitX.TestFramework,
  IdMessage,
  IdGlobal,
  IdAttachmentMemory,
  IdMessageCoderMIME,
  zDocumentale.Messaggi.Types,
  zDocumentale.Messaggi.Smtp;

type
  [TestFixture]
  TTestMessaggiRicevute = class
  private
    FProvider: TzMessaggioSmtpProvider;

    function CaricaTesto(const Testo: string): TIdMessage;
    function Estrai(const Testo: string; out Ricevuta: TzMessaggioRicevuta): Boolean;
    function RicevutaConHeader(const TipoRicevuta: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Accettazione_DaHeader;
    [Test]
    procedure Consegna_DaHeader;
    [Test]
    procedure NonAccettazione_DaHeader;
    [Test]
    procedure ErroreConsegna_DaHeader_MancataConsegna;
    [Test]
    procedure RilevazioneVirus_DaHeader_MancataConsegna;
    [Test]
    procedure PreavvisoErroreConsegna_Ignorato;
    [Test]
    procedure MailNormale_NonEUnaRicevuta;
    [Test]
    procedure SenzaHeader_LeggeDaDaticert;
    [Test]
    procedure SenzaHeader_MessageIdDaDaticertSenzaEscapeXml;
    [Test]
    procedure EmlVere_TutteRiconosciute;
    [Test]
    procedure EmlVere_ConsegnaHaIndirizzoDelDestinatario;
  end;

implementation

const
  CARTELLA_EML_VERE = 'D:\AI\SRC\__tmp\test\073';
  MESSAGE_ID_ORIGINALE = '<ABC123@pec.esempio.it>';

{ TTestMessaggiRicevute }

procedure TTestMessaggiRicevute.Setup;
begin
  FProvider := TzMessaggioSmtpProvider.Create;
end;

procedure TTestMessaggiRicevute.TearDown;
begin
  // il provider e' un oggetto con conteggio dei riferimenti solo via interfaccia:
  // qui e' usato come oggetto, quindi si libera a mano
  FreeAndNil(FProvider);
end;

function TTestMessaggiRicevute.CaricaTesto(const Testo: string): TIdMessage;
var
  flusso: TStringStream;
begin
  result := TIdMessage.Create(nil);
  flusso := TStringStream.Create(Testo, TEncoding.UTF8);
  try
    result.LoadFromStream(flusso);
  finally
    FreeAndNil(flusso);
  end;
end;

function TTestMessaggiRicevute.Estrai(const Testo: string; out Ricevuta: TzMessaggioRicevuta): Boolean;
var
  messaggio: TIdMessage;
begin
  messaggio := CaricaTesto(Testo);
  try
    result := FProvider.EstraiRicevuta(messaggio, Ricevuta);
  finally
    FreeAndNil(messaggio);
  end;
end;

function TTestMessaggiRicevute.RicevutaConHeader(const TipoRicevuta: string): string;
begin
  result :=
    'From: posta-certificata@pec.esempio.it'#13#10 +
    'To: mittente@pec.esempio.it'#13#10 +
    'Subject: PROVA: ricevuta'#13#10 +
    'Date: Wed, 18 Nov 2026 11:30:22 +0100'#13#10 +
    'X-Ricevuta: ' + TipoRicevuta + #13#10 +
    'X-Riferimento-Message-ID: ' + MESSAGE_ID_ORIGINALE + #13#10 +
    'Content-Type: text/plain; charset="UTF-8"'#13#10 +
    #13#10 +
    'Corpo della ricevuta'#13#10;
end;

procedure TTestMessaggiRicevute.Accettazione_DaHeader;
var
  ricevuta: TzMessaggioRicevuta;
begin
  Assert.IsTrue(Estrai(RicevutaConHeader('accettazione'), ricevuta));
  Assert.AreEqual(Ord(prAccettazione), Ord(ricevuta.Tipo));
  Assert.AreEqual(MESSAGE_ID_ORIGINALE, ricevuta.MessageId);
end;

procedure TTestMessaggiRicevute.Consegna_DaHeader;
var
  ricevuta: TzMessaggioRicevuta;
begin
  Assert.IsTrue(Estrai(RicevutaConHeader('avvenuta-consegna'), ricevuta));
  Assert.AreEqual(Ord(prConsegna), Ord(ricevuta.Tipo));
  Assert.AreEqual(MESSAGE_ID_ORIGINALE, ricevuta.MessageId);
end;

procedure TTestMessaggiRicevute.NonAccettazione_DaHeader;
var
  ricevuta: TzMessaggioRicevuta;
begin
  Assert.IsTrue(Estrai(RicevutaConHeader('non-accettazione'), ricevuta));
  Assert.AreEqual(Ord(prNonAccettazione), Ord(ricevuta.Tipo));
end;

procedure TTestMessaggiRicevute.ErroreConsegna_DaHeader_MancataConsegna;
var
  ricevuta: TzMessaggioRicevuta;
begin
  Assert.IsTrue(Estrai(RicevutaConHeader('errore-consegna'), ricevuta));
  Assert.AreEqual(Ord(prMancataConsegna), Ord(ricevuta.Tipo));
  Assert.AreEqual(MESSAGE_ID_ORIGINALE, ricevuta.MessageId);
end;

procedure TTestMessaggiRicevute.RilevazioneVirus_DaHeader_MancataConsegna;
var
  ricevuta: TzMessaggioRicevuta;
begin
  Assert.IsTrue(Estrai(RicevutaConHeader('rilevazione-virus'), ricevuta));
  Assert.AreEqual(Ord(prMancataConsegna), Ord(ricevuta.Tipo));
end;

procedure TTestMessaggiRicevute.PreavvisoErroreConsegna_Ignorato;
var
  ricevuta: TzMessaggioRicevuta;
begin
  // il preavviso non e' definitivo: non deve cambiare lo stato della spedizione
  Assert.IsFalse(Estrai(RicevutaConHeader('preavviso-errore-consegna'), ricevuta));
end;

procedure TTestMessaggiRicevute.MailNormale_NonEUnaRicevuta;
var
  ricevuta: TzMessaggioRicevuta;
begin
  Assert.IsFalse(Estrai(
    'From: qualcuno@esempio.it'#13#10 +
    'To: mittente@pec.esempio.it'#13#10 +
    'Subject: Una mail qualsiasi'#13#10 +
    'Content-Type: text/plain'#13#10 +
    #13#10 +
    'Ciao'#13#10, ricevuta));
end;

const
  // ricevuta senza gli header X-: il tipo e il riferimento stanno solo in daticert.xml,
  // dove (come nelle ricevute vere) il Message-ID ha le parentesi angolari scritte
  // come entita' XML
  RICEVUTA_SOLO_DATICERT =
    'From: posta-certificata@pec.esempio.it'#13#10 +
    'To: mittente@pec.esempio.it'#13#10 +
    'Subject: AVVISO: ricevuta'#13#10 +
    'Date: Wed, 18 Nov 2026 11:30:22 +0100'#13#10 +
    'MIME-Version: 1.0'#13#10 +
    'Content-Type: multipart/mixed; boundary="conf"'#13#10 +
    #13#10 +
    '--conf'#13#10 +
    'Content-Type: text/plain; charset="UTF-8"'#13#10 +
    #13#10 +
    'Corpo'#13#10 +
    '--conf'#13#10 +
    'Content-Type: application/xml; name="daticert.xml"'#13#10 +
    'Content-Transfer-Encoding: 7bit'#13#10 +
    'Content-Disposition: inline; filename="daticert.xml"'#13#10 +
    #13#10 +
    '<?xml version="1.0" encoding="UTF-8"?>'#13#10 +
    '<postacert tipo="errore-consegna" errore="no-dest">'#13#10 +
    '<intestazione><mittente>mittente@pec.esempio.it</mittente>'#13#10 +
    '<destinatari tipo="certificato">destinatario@pec.altro.it</destinatari></intestazione>'#13#10 +
    '<dati><consegna>destinatario@pec.altro.it</consegna>'#13#10 +
    '<msgid>&lt;ABC123@pec.esempio.it&gt;</msgid></dati>'#13#10 +
    '</postacert>'#13#10 +
    '--conf--'#13#10;

procedure TTestMessaggiRicevute.SenzaHeader_LeggeDaDaticert;
var
  ricevuta: TzMessaggioRicevuta;
begin
  Assert.IsTrue(Estrai(RICEVUTA_SOLO_DATICERT, ricevuta));
  Assert.AreEqual(Ord(prMancataConsegna), Ord(ricevuta.Tipo));
  Assert.AreEqual('destinatario@pec.altro.it', ricevuta.IndirizzoDestinatario);
end;

procedure TTestMessaggiRicevute.SenzaHeader_MessageIdDaDaticertSenzaEscapeXml;
var
  ricevuta: TzMessaggioRicevuta;
begin
  // il Message-ID deve poter essere confrontato con quello registrato all'invio
  Assert.IsTrue(Estrai(RICEVUTA_SOLO_DATICERT, ricevuta));
  Assert.AreEqual(MESSAGE_ID_ORIGINALE, ricevuta.MessageId);
end;

procedure TTestMessaggiRicevute.EmlVere_TutteRiconosciute;
var
  file_: string;
  messaggio: TIdMessage;
  ricevuta: TzMessaggioRicevuta;
  totale: Integer;
  accettazioni: Integer;
  consegne: Integer;
begin
  if not TDirectory.Exists(CARTELLA_EML_VERE) then
  begin
    Assert.Pass('Cartella delle .eml vere assente: prova non eseguita');
    exit;
  end;

  totale := 0;
  accettazioni := 0;
  consegne := 0;
  for file_ in TDirectory.GetFiles(CARTELLA_EML_VERE, '*.eml') do
  begin
    messaggio := TIdMessage.Create(nil);
    try
      messaggio.LoadFromFile(file_);
      Assert.IsTrue(FProvider.EstraiRicevuta(messaggio, ricevuta), 'Non riconosciuta: ' + file_);
      Assert.AreEqual(messaggio.Headers.Values['X-Riferimento-Message-ID'].Trim, ricevuta.MessageId, file_);
      if messaggio.Subject.StartsWith('ACCETTAZIONE', True) then
      begin
        Assert.AreEqual(Ord(prAccettazione), Ord(ricevuta.Tipo), file_);
        Inc(accettazioni);
      end
      else
        if messaggio.Subject.StartsWith('CONSEGNA', True) then
        begin
          Assert.AreEqual(Ord(prConsegna), Ord(ricevuta.Tipo), file_);
          Inc(consegne);
        end
        else
          Assert.Fail('Oggetto non previsto: ' + messaggio.Subject);
      Inc(totale);
    finally
      FreeAndNil(messaggio);
    end;
  end;

  Assert.IsTrue(accettazioni > 0, 'Nessuna accettazione fra le .eml');
  Assert.IsTrue(consegne > 0, 'Nessuna consegna fra le .eml');
  Assert.AreEqual(16, totale);
end;

procedure TTestMessaggiRicevute.EmlVere_ConsegnaHaIndirizzoDelDestinatario;
var
  file_: string;
  messaggio: TIdMessage;
  ricevuta: TzMessaggioRicevuta;
begin
  if not TDirectory.Exists(CARTELLA_EML_VERE) then
  begin
    Assert.Pass('Cartella delle .eml vere assente: prova non eseguita');
    exit;
  end;

  // la ricevuta di consegna e' scritta al mittente: l'indirizzo da registrare e'
  // quello del destinatario che ha ricevuto, non quello del mittente (campo To della ricevuta)
  for file_ in TDirectory.GetFiles(CARTELLA_EML_VERE, '*.eml') do
  begin
    messaggio := TIdMessage.Create(nil);
    try
      messaggio.LoadFromFile(file_);
      if not messaggio.Subject.StartsWith('CONSEGNA', True) then
        continue;
      Assert.IsTrue(FProvider.EstraiRicevuta(messaggio, ricevuta), file_);
      Assert.IsFalse(ricevuta.IndirizzoDestinatario.IsEmpty, 'Destinatario vuoto: ' + file_);
      Assert.AreNotEqual(messaggio.Recipients[0].Address, ricevuta.IndirizzoDestinatario,
        'Destinatario uguale al mittente originale: ' + file_);
    finally
      FreeAndNil(messaggio);
    end;
  end;
end;

initialization

TDUnitX.RegisterTestFixture(TTestMessaggiRicevute);

end.
