// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-02
// ---------------------------------------------------------------------------
unit Test.zDocumentale.Protocollo.Simulato;

// Prove del provider di protocollo SIMULATO, usato solo sul banco di collaudo:
// numeri casuali e crescenti, identificativi unici, allegati accettati solo se
// il file esiste, funzionalita' dichiarate (nessuna posta), registrazione nella
// factory. Nessuna dipendenza da database, rete o interfaccia.

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  DUnitX.TestFramework,
  zDocumentale.Protocollo.Types,
  zDocumentale.Protocollo.Intf,
  zDocumentale.Protocollo.ProviderBase,
  zDocumentale.Protocollo.Factory,
  zDocumentale.Protocollo.Simulato;

type
  [TestFixture]
  TTestProtocolloSimulato = class
  private
    function NuovoProvider: IzProtocolloProvider;
  public
    [Test]
    procedure Funzionalita_ProtocollaEAllegaMaNienteSposta;
    [Test]
    procedure Factory_CreaIlProviderSimulato;
    [Test]
    procedure Protocolla_AssegnaEstremiEdIdentificativo;
    [Test]
    procedure Protocolla_NumeriCrescentiEUnici;
    [Test]
    procedure Protocolla_NumeriSopraIlLimiteDeiNumeriVeri;
    [Test]
    procedure Protocolla_IdentificativiUniciEDaInteri;
    [Test]
    procedure Protocolla_RegistraLaChiamataNelLog;
    [Test]
    procedure AggiungiAllegato_FileEsistente_Ok;
    [Test]
    procedure AggiungiAllegato_FileMancante_Errore;
    [Test]
    procedure AggiungiAllegato_SenzaNomeFile_Errore;
    [Test]
    procedure AggiungiAllegato_IdentificativoNonValido_Errore;
    [Test]
    procedure InviaPec_NonSupportato;
  end;

implementation

{ TTestProtocolloSimulato }

function TTestProtocolloSimulato.NuovoProvider: IzProtocolloProvider;
begin
  result := TzProtocolloFactory.Crea(PROTOCOLLO_FORNITORE_SIMULATO);
end;

procedure TTestProtocolloSimulato.Funzionalita_ProtocollaEAllegaMaNienteSposta;
var
  Provider: IzProtocolloProvider;
begin
  Provider := NuovoProvider;
  Assert.IsTrue(pfProtocollaUscita in Provider.Funzionalita);
  Assert.IsTrue(pfAggiungiAllegato in Provider.Funzionalita);
  Assert.IsFalse(pfInviaPec in Provider.Funzionalita, 'la PEC non deve partire');
  Assert.IsFalse(pfInviaMail in Provider.Funzionalita, 'la mail non deve partire');
  Assert.IsFalse(pfPrenotaNumero in Provider.Funzionalita);
end;

procedure TTestProtocolloSimulato.Factory_CreaIlProviderSimulato;
begin
  Assert.AreEqual(PROTOCOLLO_FORNITORE_SIMULATO, NuovoProvider.Nome);
end;

procedure TTestProtocolloSimulato.Protocolla_AssegnaEstremiEdIdentificativo;
var
  Documento: TzProtocolloDocumento;
  Esito: TzProtocolloEsito;
begin
  Documento.Clear;
  Documento.Oggetto := 'Prova';
  Esito := NuovoProvider.Protocolla(Documento);

  Assert.IsTrue(Esito.Ok);
  Assert.IsTrue(Esito.Numero > 0);
  Assert.AreEqual(Integer(CurrentYear), Esito.Anno);
  Assert.IsTrue(Esito.Data > 0);
  Assert.IsFalse(Esito.InAttesaDiNumero);
  Assert.AreNotEqual('', Esito.IdDocumentoEsterno);
  Assert.AreNotEqual('', Esito.Estremi);
end;

procedure TTestProtocolloSimulato.Protocolla_NumeriCrescentiEUnici;
var
  Documento: TzProtocolloDocumento;
  Precedente, Corrente: Int64;
  Contatore: Integer;
begin
  Documento.Clear;
  // un provider nuovo a ogni chiamata, come fa l'applicazione: il contatore e' della unit
  Precedente := NuovoProvider.Protocolla(Documento).Numero;
  for Contatore := 1 to 50 do
  begin
    Corrente := NuovoProvider.Protocolla(Documento).Numero;
    Assert.IsTrue(Corrente > Precedente, 'il numero deve crescere sempre');
    Assert.IsTrue(Corrente - Precedente <= 3, 'il salto e'' al massimo 3');
    Precedente := Corrente;
  end;
end;

procedure TTestProtocolloSimulato.Protocolla_NumeriSopraIlLimiteDeiNumeriVeri;
var
  Documento: TzProtocolloDocumento;
begin
  Documento.Clear;
  Assert.IsTrue(NuovoProvider.Protocolla(Documento).Numero > 900000);
end;

procedure TTestProtocolloSimulato.Protocolla_IdentificativiUniciEDaInteri;
var
  Documento: TzProtocolloDocumento;
  Visti: TDictionary<string, Boolean>;
  Identificativo: string;
  Contatore: Integer;
begin
  Documento.Clear;
  Visti := TDictionary<string, Boolean>.Create;
  try
    for Contatore := 1 to 50 do
    begin
      Identificativo := NuovoProvider.Protocolla(Documento).IdDocumentoEsterno;
      Assert.IsTrue(StrToInt64Def(Identificativo, 0) > 0, 'deve essere numerico');
      Assert.IsFalse(Visti.ContainsKey(Identificativo), 'identificativo ripetuto');
      Visti.Add(Identificativo, True);
    end;
  finally
    Visti.Free;
  end;
end;

procedure TTestProtocolloSimulato.Protocolla_RegistraLaChiamataNelLog;
var
  Provider: TzProtocolloProviderBase;
  Documento: TzProtocolloDocumento;
  Richieste, Risposte: Integer;
  Stato: Integer;
begin
  Richieste := 0;
  Risposte := 0;
  Stato := 0;
  Provider := NuovoProvider as TzProtocolloProviderBase;
  Provider.OnLogRequest := function(const Operazione, Endpoint, Richiesta: string): Int64
    begin
      Inc(Richieste);
      result := Richieste;
    end;
  Provider.OnLogResponse := procedure(IdLogRequest: Int64; HttpStatus: Integer; const Risposta, Errore: string)
    begin
      Inc(Risposte);
      Stato := HttpStatus;
    end;

  Documento.Clear;
  Provider.Protocolla(Documento);

  Assert.AreEqual(1, Richieste);
  Assert.AreEqual(1, Risposte);
  Assert.AreEqual(200, Stato);
end;

procedure TTestProtocolloSimulato.AggiungiAllegato_FileEsistente_Ok;
var
  Allegato: TzProtocolloAllegato;
  Percorso: string;
begin
  Percorso := TPath.Combine(TPath.GetTempPath, 'prova-simulato-' + TGUID.NewGuid.ToString + '.pdf');
  TFile.WriteAllText(Percorso, 'x');
  try
    Allegato.Clear;
    Allegato.FullFileName := Percorso;
    Allegato.NomeOriginale := 'prova.pdf';
    Allegato.Principale := True;
    Assert.IsTrue(NuovoProvider.AggiungiAllegato('2026000123', Allegato));
  finally
    TFile.Delete(Percorso);
  end;
end;

procedure TTestProtocolloSimulato.AggiungiAllegato_FileMancante_Errore;
var
  Allegato: TzProtocolloAllegato;
  Provider: IzProtocolloProvider;
begin
  Provider := NuovoProvider;
  Allegato.Clear;
  Allegato.FullFileName := TPath.Combine(TPath.GetTempPath, 'non-esiste-' + TGUID.NewGuid.ToString + '.pdf');
  Assert.WillRaise(
    procedure
    begin
      Provider.AggiungiAllegato('2026000123', Allegato);
    end, EzProtocolloErrore);
end;

procedure TTestProtocolloSimulato.AggiungiAllegato_SenzaNomeFile_Errore;
var
  Allegato: TzProtocolloAllegato;
  Provider: IzProtocolloProvider;
begin
  Provider := NuovoProvider;
  Allegato.Clear;
  Assert.WillRaise(
    procedure
    begin
      Provider.AggiungiAllegato('2026000123', Allegato);
    end, EzProtocolloErrore);
end;

procedure TTestProtocolloSimulato.AggiungiAllegato_IdentificativoNonValido_Errore;
var
  Allegato: TzProtocolloAllegato;
  Provider: IzProtocolloProvider;
begin
  Provider := NuovoProvider;
  Allegato.Clear;
  Allegato.FullFileName := ParamStr(0);
  Assert.WillRaise(
    procedure
    begin
      Provider.AggiungiAllegato('abc', Allegato);
    end, EzProtocolloErrore);
end;

procedure TTestProtocolloSimulato.InviaPec_NonSupportato;
var
  Invio: TzProtocolloInvioPec;
  Provider: IzProtocolloProvider;
begin
  Provider := NuovoProvider;
  Invio.Clear;
  Assert.WillRaise(
    procedure
    begin
      Provider.InviaPec('2026000123', Invio);
    end, EzProtocolloNonSupportato);
end;

initialization

TDUnitX.RegisterTestFixture(TTestProtocolloSimulato);

end.
