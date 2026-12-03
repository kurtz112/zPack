// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------

unit Test.Registro.Chiamate.Soap;

// Test di zLibs\Registro.Chiamate.Soap: la traccia delle chiamate SOAP nel registro. Nessuna rete
// esterna: gli eventi di THTTPRIO (OnBeforeExecute, OnAfterExecute) si invocano a mano dentro la
// chiamata, come fa il componente, con flussi di prova; gli ultimi tre test usano invece un server
// HTTP locale finto (127.0.0.1) e una chiamata vera del componente. Si prova che la traccia si metta in catena con i
// gestori del servizio, registri la busta che parte e la risposta grezza, annoti gli errori, li
// rilanci e rimetta al loro posto i gestori del servizio.

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Soap.InvokeRegistry,
  Soap.SOAPHTTPClient,
  IdContext,
  IdCustomHTTPServer,
  IdHTTPServer,
  DUnitX.TestFramework,
  Registro.Chiamate;

type
  // Interfaccia di prova per una chiamata SOAP vera contro il server finto
  IProvaSoap = interface(IInvokable)
    ['{6B1F6C0E-2D0B-4F0B-9B6C-3E8C5A7D1F42}']
    function Saluta(const Nome: string): string; stdcall;
  end;

  // Gestori del servizio: riscrivono la busta di richiesta e convertono la risposta, come fanno
  // PmPay, Postel e ACI
  TServizioSoapDiProva = class
  public
    procedure Prima(const MethodName: string; SOAPRequest: TStream);
    procedure Dopo(const MethodName: string; SOAPResponse: TStream);
  end;

  [TestFixture]
  TTestTracciaChiamateSoap = class
  private
    FCartella: string;
    FRadice: string;
    FServizio: TServizioSoapDiProva;
    FRio: THTTPRIO;
    FServer: TIdHTTPServer;
    FProva: IProvaSoap;
    FStatoRisposta: Integer;
    FCorpoRisposta: string;
    procedure AvviaServerFinto;
    procedure RispostaDelServerFinto(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
    function IndirizzoServerFinto: string;
    procedure ChiamaServerFinto(const Indirizzo: string);
    function ClasseDellEccezione: string;
    procedure ScriviIni(const Testo: string);
    function FileDelRegistro(const Suffisso: string): string;
    function TuttiIFile: TArray<string>;
    procedure Scambio(const MethodName, Richiesta, Risposta: string);
    procedure VerificaGestoriDelServizio;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Registra_LaBustaRiscrittaDalServizio;
    [Test]
    procedure Registra_LaRispostaGrezzaPrimaDellaConversione;
    [Test]
    procedure Registra_NomeDelleOperazioneEsplicito_E_Esito200;
    [Test]
    procedure Registra_OperazioneVuota_UsaIlNomeDelMetodo;
    [Test]
    procedure Fault_RegistraLErroreELaRispostaERilancia;
    [Test]
    procedure ErroreDiRete_RegistraSoloLaDiagnosticaERilancia;
    [Test]
    procedure RipristinaIGestoriDelServizio;
    [Test]
    procedure RipristinaIGestoriAncheSeLaChiamataSolleva;
    [Test]
    procedure SenzaGestoriDelServizio_RestanoNulli;
    [Test]
    procedure Maschera_LaPasswordNellaBusta;
    [Test]
    procedure LivelloNessuno_NienteFile_RisultatoRestituito;
    [Test]
    procedure LivelloSoloErrori_Successo_NienteFile;
    [Test]
    procedure LivelloSoloErrori_Fault_ScriveIFile;
    [Test]
    procedure CreaRio_UseUTF8InHeader;
    [Test]
    procedure ServerFinto_Http500_RegistraStatoERispostaERilancia;
    [Test]
    procedure ServerFinto_Http500ConTestoSemplice_RegistraERilancia;
    [Test]
    procedure ServerFinto_ReteAssente_RegistraSoloLaDiagnosticaERilancia;
  end;

implementation

uses
  System.StrUtils,
  Registro.Chiamate.Soap;

const
  RICHIESTA = '<SOAP-ENV:Envelope><SOAP-ENV:Body><GetTicket><content>abc</content></GetTicket></SOAP-ENV:Body></SOAP-ENV:Envelope>';
  RISPOSTA = '<Envelope><Body><GetTicketResponse>GREZZA</GetTicketResponse></Body></Envelope>';

function FlussoDiTesto(const Testo: string): TStringStream;
begin
  Result := TStringStream.Create(Testo, TEncoding.UTF8);
end;

function Testo(Flusso: TStringStream): string;
begin
  Result := Flusso.DataString;
end;

{ TServizioSoapDiProva }

procedure TServizioSoapDiProva.Prima(const MethodName: string; SOAPRequest: TStream);
var
  Corpo: TStringStream;
  Bytes: TBytes;
begin
  Corpo := TStringStream.Create('', TEncoding.UTF8);
  try
    SOAPRequest.Position := 0;
    Corpo.CopyFrom(SOAPRequest, SOAPRequest.Size);
    Bytes := TEncoding.UTF8.GetBytes(Corpo.DataString.Replace('SOAP-ENV', 'soapenv'));
    SOAPRequest.Position := 0;
    SOAPRequest.Size := 0;
    SOAPRequest.WriteBuffer(Bytes[0], Length(Bytes));
    SOAPRequest.Position := 0;
  finally
    Corpo.Free;
  end;
end;

procedure TServizioSoapDiProva.Dopo(const MethodName: string; SOAPResponse: TStream);
var
  Corpo: TStringStream;
  Bytes: TBytes;
begin
  Corpo := TStringStream.Create('', TEncoding.UTF8);
  try
    SOAPResponse.Position := 0;
    Corpo.CopyFrom(SOAPResponse, SOAPResponse.Size);
    Bytes := TEncoding.UTF8.GetBytes(Corpo.DataString.Replace('GREZZA', 'CONVERTITA'));
    SOAPResponse.Position := 0;
    SOAPResponse.Size := 0;
    SOAPResponse.WriteBuffer(Bytes[0], Length(Bytes));
    SOAPResponse.Position := 0;
  finally
    Corpo.Free;
  end;
end;

{ TTestTracciaChiamateSoap }

procedure TTestTracciaChiamateSoap.Setup;
begin
  FCartella := TPath.Combine(TPath.GetTempPath, 'WTTests_RegistroSoap_' + TGUID.NewGuid.ToString);
  FRadice := TPath.Combine(FCartella, 'logs');
  TDirectory.CreateDirectory(FCartella);
  TRegistroChiamateApi.FileConfigurazione := TPath.Combine(FCartella, 'RegistroApi.ini');
  ScriviIni('Livello=Completo');

  FServizio := TServizioSoapDiProva.Create;
  FRio := TTracciaChiamateSoap.CreaRio;
  FRio.OnBeforeExecute := FServizio.Prima;
  FRio.OnAfterExecute := FServizio.Dopo;
end;

procedure TTestTracciaChiamateSoap.TearDown;
begin
  FServer.Free;

  // Il proxy dell'interfaccia e' contato: rilasciandolo si libera anche il componente
  if Assigned(FProva) then
  begin
    FProva := nil;
    FRio := nil;
  end
  else
    FRio.Free;

  FServizio.Free;
  TRegistroChiamateApi.FileConfigurazione := '';

  if TDirectory.Exists(FCartella) then
    TDirectory.Delete(FCartella, True);
end;

// Server HTTP locale (solo loopback): risponde sempre con lo stato e il corpo impostati
procedure TTestTracciaChiamateSoap.AvviaServerFinto;
var
  Porta: Integer;
begin
  FServer := TIdHTTPServer.Create(nil);
  FServer.OnCommandGet := RispostaDelServerFinto;

  for Porta := 49500 to 49600 do
  begin
    FServer.Bindings.Clear;
    FServer.Bindings.Add.SetBinding('127.0.0.1', Porta);

    try
      FServer.Active := True;
      exit;
    except
      on Exception do
        FServer.Active := False;
    end;
  end;

  raise Exception.Create('Nessuna porta libera per il server finto');
end;

procedure TTestTracciaChiamateSoap.RispostaDelServerFinto(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
begin
  AResponseInfo.ResponseNo := FStatoRisposta;
  AResponseInfo.ContentType := 'text/xml; charset=utf-8';
  AResponseInfo.ContentText := FCorpoRisposta;
end;

function TTestTracciaChiamateSoap.IndirizzoServerFinto: string;
begin
  Result := 'http://127.0.0.1:' + FServer.Bindings[0].Port.ToString + '/ws';
end;

// Chiamata vera del componente: il proxy dell'interfaccia serializza, spedisce e legge la risposta
procedure TTestTracciaChiamateSoap.ChiamaServerFinto(const Indirizzo: string);
begin
  FRio.URL := Indirizzo;
  FProva := FRio as IProvaSoap;

  TTracciaChiamateSoap.Esegui(FRio, 'Prova', Indirizzo, '',
    procedure
    begin
      FProva.Saluta('mondo');
    end);
end;

// Chiama il server finto e restituisce la classe dell'eccezione arrivata al chiamante ('' se nessuna)
function TTestTracciaChiamateSoap.ClasseDellEccezione: string;
begin
  Result := '';

  try
    ChiamaServerFinto(IndirizzoServerFinto);
  except
    on E: Exception do
      Result := E.ClassName;
  end;
end;

// Un SOAP fault viaggia con HTTP 500: THTTPRIO (che usa TNetHTTPClient) non lo trasforma in
// ESOAPHTTPException ma lo legge come risposta e solleva ERemotableException. Il codice 500 non
// arriva al registro (limite documentato in Registro.Chiamate.Soap): resta il corpo, intero
procedure TTestTracciaChiamateSoap.ServerFinto_Http500_RegistraStatoERispostaERilancia;
var
  Diagnostica: string;
begin
  AvviaServerFinto;
  FStatoRisposta := 500;
  FCorpoRisposta := '<SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/"><SOAP-ENV:Body><SOAP-ENV:Fault>' +
    '<faultcode>SOAP-ENV:Server</faultcode><faultstring>ERRORE_DEL_SERVER</faultstring></SOAP-ENV:Fault></SOAP-ENV:Body></SOAP-ENV:Envelope>';

  Assert.AreEqual('ERemotableException', ClasseDellEccezione, 'il fault deve arrivare al chiamante');

  Diagnostica := FileDelRegistro('_diagnostica.txt');
  Assert.IsTrue(ExtractFileName(Diagnostica).Contains('_Saluta_'), Diagnostica);
  Assert.IsTrue(Diagnostica.EndsWith('_ERRORE_diagnostica.txt'), Diagnostica);
  Assert.IsTrue(TFile.ReadAllText(Diagnostica).Contains('ERRORE_DEL_SERVER'));
  Assert.IsTrue(TFile.ReadAllText(Diagnostica).Contains('Prima risposta del servizio:'));
  Assert.IsTrue(TFile.ReadAllText(FileDelRegistro('_richiesta.xml')).Contains('Saluta'), 'busta spedita');
  Assert.IsTrue(TFile.ReadAllText(FileDelRegistro('_risposta.xml')).Contains('ERRORE_DEL_SERVER'), 'risposta intera');
end;

// Un 500 con testo semplice: THTTPRIO prova a leggerlo come XML e solleva EDOMParseError; la risposta
// ricevuta si conserva comunque
procedure TTestTracciaChiamateSoap.ServerFinto_Http500ConTestoSemplice_RegistraERilancia;
begin
  AvviaServerFinto;
  FStatoRisposta := 500;
  FCorpoRisposta := 'Errore interno del server';

  Assert.AreEqual('EDOMParseError', ClasseDellEccezione, 'l''errore deve arrivare al chiamante');

  Assert.IsTrue(FileDelRegistro('_diagnostica.txt').EndsWith('_ERRORE_diagnostica.txt'));
  Assert.IsTrue(TFile.ReadAllText(FileDelRegistro('_risposta.xml')).Contains('Errore interno del server'));
  Assert.IsTrue(FileDelRegistro('_richiesta.xml') <> '');
end;

// Connessione rifiutata: l'eccezione e' ENetHTTPClientException (non ESOAPHTTPException). Si
// registrano busta spedita e diagnostica, nessuna risposta
procedure TTestTracciaChiamateSoap.ServerFinto_ReteAssente_RegistraSoloLaDiagnosticaERilancia;
var
  Indirizzo: string;
  Classe: string;
begin
  // Il server parte per prendere una porta libera, poi si ferma: la connessione viene rifiutata
  AvviaServerFinto;
  Indirizzo := IndirizzoServerFinto;
  FServer.Active := False;
  Classe := '';

  try
    ChiamaServerFinto(Indirizzo);
  except
    on E: Exception do
      Classe := E.ClassName;
  end;

  Assert.AreEqual('ENetHTTPClientException', Classe, 'l''errore di rete deve arrivare al chiamante');

  Assert.IsTrue(FileDelRegistro('_diagnostica.txt').Contains('_RETE_ERRORE'));
  Assert.IsTrue(TFile.ReadAllText(FileDelRegistro('_diagnostica.txt')).Contains('nessuna risposta dal servizio'));
  Assert.IsTrue(FileDelRegistro('_richiesta.xml') <> '', 'la busta spedita si registra');
  Assert.AreEqual('', FileDelRegistro('_risposta.xml'));
end;

procedure TTestTracciaChiamateSoap.ScriviIni(const Testo: string);
begin
  TFile.WriteAllText(TRegistroChiamateApi.FileConfigurazione, '[Generale]' + sLineBreak + 'Radice=' + FRadice + sLineBreak + Testo);
end;

function TTestTracciaChiamateSoap.TuttiIFile: TArray<string>;
begin
  if TDirectory.Exists(FRadice) then
    Result := TDirectory.GetFiles(FRadice, '*', TSearchOption.soAllDirectories)
  else
    Result := nil;
end;

function TTestTracciaChiamateSoap.FileDelRegistro(const Suffisso: string): string;
var
  Nome: string;
begin
  Result := '';

  for Nome in TuttiIFile do
    if Nome.EndsWith(Suffisso) then
      exit(Nome);
end;

// I gestori del servizio sono tornati quelli di prima: stesso oggetto e stesso metodo
procedure TTestTracciaChiamateSoap.VerificaGestoriDelServizio;
begin
  Assert.IsTrue(TMethod(FRio.OnBeforeExecute).Data = Pointer(FServizio), 'OnBeforeExecute non ripristinato');
  Assert.IsTrue(TMethod(FRio.OnBeforeExecute).Code = @TServizioSoapDiProva.Prima, 'OnBeforeExecute non ripristinato');
  Assert.IsTrue(TMethod(FRio.OnAfterExecute).Data = Pointer(FServizio), 'OnAfterExecute non ripristinato');
  Assert.IsTrue(TMethod(FRio.OnAfterExecute).Code = @TServizioSoapDiProva.Dopo, 'OnAfterExecute non ripristinato');
end;

// Lo scambio del componente: richiesta serializzata, poi risposta letta
procedure TTestTracciaChiamateSoap.Scambio(const MethodName, Richiesta, Risposta: string);
var
  Invio: TStringStream;
  Ricevuto: TStringStream;
begin
  Invio := FlussoDiTesto(Richiesta);
  Ricevuto := FlussoDiTesto(Risposta);
  try
    FRio.OnBeforeExecute(MethodName, Invio);
    FRio.OnAfterExecute(MethodName, Ricevuto);
  finally
    Invio.Free;
    Ricevuto.Free;
  end;
end;

procedure TTestTracciaChiamateSoap.Registra_LaBustaRiscrittaDalServizio;
var
  Contenuto: string;
begin
  TTracciaChiamateSoap.Esegui(FRio, 'PmPay', 'https://pay.ente.it/authPA', 'GetTicket',
    procedure
    begin
      Scambio('GetTicket', RICHIESTA, RISPOSTA);
    end);

  Contenuto := TFile.ReadAllText(FileDelRegistro('_richiesta.xml'));

  Assert.IsTrue(Contenuto.Contains('soapenv:Envelope'), Contenuto);
  Assert.IsFalse(Contenuto.Contains('SOAP-ENV'), 'registrata la busta prima della riscrittura: ' + Contenuto);
end;

procedure TTestTracciaChiamateSoap.Registra_LaRispostaGrezzaPrimaDellaConversione;
var
  Contenuto: string;
  Ricevuto: TStringStream;
begin
  Ricevuto := FlussoDiTesto(RISPOSTA);
  try
    TTracciaChiamateSoap.Esegui(FRio, 'PmPay', 'https://pay.ente.it/authPA', 'GetTicket',
      procedure
      begin
        FRio.OnAfterExecute('GetTicket', Ricevuto);
      end);

    // Il servizio ha ancora la sua conversione
    Assert.IsTrue(Testo(Ricevuto).Contains('CONVERTITA'), Testo(Ricevuto));
  finally
    Ricevuto.Free;
  end;

  Contenuto := TFile.ReadAllText(FileDelRegistro('_risposta.xml'));
  Assert.IsTrue(Contenuto.Contains('GREZZA'), Contenuto);
  Assert.IsFalse(Contenuto.Contains('CONVERTITA'), 'registrata la risposta gia'' convertita: ' + Contenuto);
end;

procedure TTestTracciaChiamateSoap.Registra_NomeDelleOperazioneEsplicito_E_Esito200;
var
  Diagnostica: string;
begin
  TTracciaChiamateSoap.Esegui(FRio, 'PmPay', 'https://pay.ente.it/authPA', 'GetTicket',
    procedure
    begin
      Scambio('GetTicket', RICHIESTA, RISPOSTA);
    end);

  Diagnostica := FileDelRegistro('_diagnostica.txt');

  Assert.IsTrue(ExtractFileName(Diagnostica).Contains('_GetTicket_200_'), Diagnostica);
  Assert.IsTrue(Diagnostica.Contains('PmPay'), Diagnostica);
  Diagnostica := TFile.ReadAllText(Diagnostica);
  Assert.IsTrue(Diagnostica.Contains('SOAP https://pay.ente.it/authPA'), Diagnostica);
  Assert.IsTrue(Diagnostica.Contains('Totale:'), Diagnostica);
  Assert.IsTrue(Diagnostica.Contains('Prima risposta del servizio:'), Diagnostica);
end;

procedure TTestTracciaChiamateSoap.Registra_OperazioneVuota_UsaIlNomeDelMetodo;
begin
  TTracciaChiamateSoap.Esegui(FRio, 'Postel', 'https://servizi.ente.it/ricerca', '',
    procedure
    begin
      Scambio('ricercaDocumenti', RICHIESTA, RISPOSTA);
    end);

  Assert.IsTrue(ExtractFileName(FileDelRegistro('_diagnostica.txt')).Contains('_ricercaDocumenti_'));
end;

procedure TTestTracciaChiamateSoap.Fault_RegistraLErroreELaRispostaERilancia;
var
  Rilanciato: Boolean;
  Diagnostica: string;
begin
  Rilanciato := False;

  try
    TTracciaChiamateSoap.Esegui(FRio, 'PmPay', 'https://pay.ente.it/authPA', 'GetTicket',
      procedure
      begin
        Scambio('GetTicket', RICHIESTA, '<Envelope><Body><Fault>Autenticazione fallita</Fault></Body></Envelope>');
        raise Exception.Create('SOAP fault: Autenticazione fallita');
      end);
  except
    on E: Exception do
    begin
      Rilanciato := True;
      Assert.AreEqual('SOAP fault: Autenticazione fallita', E.Message, 'eccezione cambiata');
    end;
  end;

  Assert.IsTrue(Rilanciato, 'l''eccezione deve arrivare al chiamante');

  Diagnostica := FileDelRegistro('_diagnostica.txt');
  Assert.IsTrue(Diagnostica.EndsWith('_GetTicket_200_ERRORE_diagnostica.txt'), Diagnostica);
  Assert.IsTrue(TFile.ReadAllText(Diagnostica).Contains('Autenticazione fallita'));
  Assert.IsTrue(TFile.ReadAllText(FileDelRegistro('_risposta.xml')).Contains('Fault'));
end;

procedure TTestTracciaChiamateSoap.ErroreDiRete_RegistraSoloLaDiagnosticaERilancia;
var
  Rilanciato: Boolean;
  Diagnostica: string;
begin
  Rilanciato := False;

  try
    TTracciaChiamateSoap.Esegui(FRio, 'PmPay', 'https://pay.ente.it/authPA', 'GetTicket',
      procedure
      begin
        raise Exception.Create('Connessione rifiutata');
      end);
  except
    on Exception do
      Rilanciato := True;
  end;

  Assert.IsTrue(Rilanciato);

  Diagnostica := FileDelRegistro('_diagnostica.txt');
  Assert.IsTrue(Diagnostica.Contains('_RETE_ERRORE'), Diagnostica);
  Assert.AreEqual('', FileDelRegistro('_richiesta.xml'));
  Assert.AreEqual('', FileDelRegistro('_risposta.xml'));
  Assert.IsTrue(TFile.ReadAllText(Diagnostica).Contains('Connessione rifiutata'));
end;

procedure TTestTracciaChiamateSoap.RipristinaIGestoriDelServizio;
begin
  TTracciaChiamateSoap.Esegui(FRio, 'PmPay', '', 'GetTicket',
    procedure
    begin
      Scambio('GetTicket', RICHIESTA, RISPOSTA);
    end);

  VerificaGestoriDelServizio;
end;

procedure TTestTracciaChiamateSoap.RipristinaIGestoriAncheSeLaChiamataSolleva;
begin
  try
    TTracciaChiamateSoap.Esegui(FRio, 'PmPay', '', 'GetTicket',
      procedure
      begin
        raise Exception.Create('Errore');
      end);
  except
    on Exception do
      ;
  end;

  VerificaGestoriDelServizio;
end;

procedure TTestTracciaChiamateSoap.SenzaGestoriDelServizio_RestanoNulli;
var
  Rio: THTTPRIO;
begin
  Rio := TTracciaChiamateSoap.CreaRio;
  try
    TTracciaChiamateSoap.Esegui(Rio, 'Postel', '', 'ricercaDocumenti',
      procedure
      begin
        Rio.OnBeforeExecute('ricercaDocumenti', nil);
      end);

    Assert.IsFalse(Assigned(Rio.OnBeforeExecute));
    Assert.IsFalse(Assigned(Rio.OnAfterExecute));
  finally
    Rio.Free;
  end;
end;

procedure TTestTracciaChiamateSoap.Maschera_LaPasswordNellaBusta;
var
  Contenuto: string;
begin
  TTracciaChiamateSoap.Esegui(FRio, 'ACI', 'https://aci.ente.it/ws', 'listaVincoli',
    procedure
    begin
      Scambio('listaVincoli', '<Envelope><Header><wsse:Security><wsse:Username>mario</wsse:Username><wsse:Password>segreto</wsse:Password></wsse:Security></Header></Envelope>',
        RISPOSTA);
    end);

  Contenuto := TFile.ReadAllText(FileDelRegistro('_richiesta.xml'));

  Assert.IsFalse(Contenuto.Contains('segreto'), Contenuto);
  Assert.IsTrue(Contenuto.Contains('***'), Contenuto);
  Assert.IsTrue(Contenuto.Contains('mario'), 'lo username non e'' segreto: ' + Contenuto);
end;

procedure TTestTracciaChiamateSoap.LivelloNessuno_NienteFile_RisultatoRestituito;
var
  Risultato: Integer;
begin
  ScriviIni('Livello=Nessuno');

  Risultato := TTracciaChiamateSoap.EseguiConRisultato<Integer>(FRio, 'PmPay', '', 'GetTicket',
    function: Integer
    begin
      Scambio('GetTicket', RICHIESTA, RISPOSTA);
      Result := 42;
    end);

  Assert.AreEqual(42, Risultato);
  Assert.AreEqual(0, Integer(Length(TuttiIFile)));
end;

procedure TTestTracciaChiamateSoap.LivelloSoloErrori_Successo_NienteFile;
begin
  ScriviIni('Livello=SoloErrori');

  TTracciaChiamateSoap.Esegui(FRio, 'PmPay', '', 'GetTicket',
    procedure
    begin
      Scambio('GetTicket', RICHIESTA, RISPOSTA);
    end);

  Assert.AreEqual(0, Integer(Length(TuttiIFile)));
end;

procedure TTestTracciaChiamateSoap.LivelloSoloErrori_Fault_ScriveIFile;
begin
  ScriviIni('Livello=SoloErrori');

  try
    TTracciaChiamateSoap.Esegui(FRio, 'PmPay', '', 'GetTicket',
      procedure
      begin
        Scambio('GetTicket', RICHIESTA, RISPOSTA);
        raise Exception.Create('SOAP fault');
      end);
  except
    on Exception do
      ;
  end;

  Assert.IsTrue(FileDelRegistro('_diagnostica.txt') <> '');
  Assert.IsTrue(FileDelRegistro('_richiesta.xml') <> '');
  Assert.IsTrue(FileDelRegistro('_risposta.xml') <> '');
end;

procedure TTestTracciaChiamateSoap.CreaRio_UseUTF8InHeader;
var
  Rio: THTTPRIO;
begin
  Rio := TTracciaChiamateSoap.CreaRio(True);
  try
    Assert.IsTrue(Rio.HTTPWebNode.UseUTF8InHeader);
  finally
    Rio.Free;
  end;

  Rio := TTracciaChiamateSoap.CreaRio;
  try
    Assert.IsFalse(Rio.HTTPWebNode.UseUTF8InHeader);
  finally
    Rio.Free;
  end;
end;

initialization
  InvRegistry.RegisterInterface(TypeInfo(IProvaSoap), 'urn:prova', 'utf-8');
  TDUnitX.RegisterTestFixture(TTestTracciaChiamateSoap);

end.
