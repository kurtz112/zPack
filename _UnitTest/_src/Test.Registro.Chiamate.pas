// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------

unit Test.Registro.Chiamate;

// Test di zLibs\Registro.Chiamate: il registro su disco delle chiamate verso servizi
// esterni (TRegistroChiamateApi), usato da WT e da Gesty. Parametri da RegistroApi.ini,
// livelli, file scritti anche per gli errori, copia dei PDF, mascheramento, tempi nella
// diagnostica, pulizia delle cartelle vecchie. Nessuna rete.
//
// ZC 03.12.2026: estratti senza modifiche da Test.Base_Api di WT (classe
// TTestRegistroChiamateApi), tranne NomeServizio_PredefinitoDallaClasse, che prova
// TBaseApi e resta in WT.

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  System.Net.URLClient,
  DUnitX.TestFramework,
  Registro.Chiamate;

type
  [TestFixture]
  TTestRegistroChiamateApi = class
  private
    FCartella: string;
    FRadice: string;
    procedure ScriviIni(const Testo: string);
    function Chiamata(StatusCode: Integer; const TipoRisposta, CorpoRisposta: string): TChiamataApi;
    function FileDelGiorno: TArray<string>;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Parametri_SenzaIni_Predefiniti;
    [Test]
    procedure Parametri_SezioneServizio_PrevaleSuGenerale;
    [Test]
    procedure Registra_Completo_RichiestaRispostaDiagnostica;
    [Test]
    procedure Registra_SoloErrori_SaltaIRiusciti;
    [Test]
    procedure Registra_Errore_SalvaLaRisposta;
    [Test]
    procedure Registra_ErroreDiRete_SenzaRisposta;
    [Test]
    procedure Registra_Nessuno_NonScrive;
    [Test]
    procedure Registra_RispostaPdf_CopiaIdentica;
    [Test]
    procedure Registra_Diagnostica_TempiEIntestazioniMascherate;
    [Test]
    procedure Registra_CorpoLungo_Troncato;
    [Test]
    procedure Maschera_Json;
    [Test]
    procedure Maschera_ModuloEXml;
    [Test]
    procedure MascheraIntestazione_TieneLoSchema;
    [Test]
    procedure Estensione_DaTipoEDaFirma;
    [Test]
    procedure Pulisci_SoloCartelleVecchie;
    [Test]
    procedure Lettore_ServizioPrevaleSuGenerale;
    [Test]
    procedure Lettore_ValoreAssente_UsaIPredefiniti;
    [Test]
    procedure Lettore_Livello_AccettaINomiDelDatabase;
    [Test]
    procedure Lettore_RegistratoNonLeggeLIni;
    [Test]
    procedure Lettore_Registra_SoloErrori;
  end;

implementation

{ TTestRegistroChiamateApi }

procedure TTestRegistroChiamateApi.Setup;
begin
  FCartella := TPath.Combine(TPath.GetTempPath, 'WTTests_RegistroApi_' + TGUID.NewGuid.ToString);
  FRadice := TPath.Combine(FCartella, 'logs');
  TDirectory.CreateDirectory(FCartella);
  TRegistroChiamateApi.FileConfigurazione := TPath.Combine(FCartella, 'RegistroApi.ini');
end;

procedure TTestRegistroChiamateApi.TearDown;
begin
  TRegistroChiamateApi.FileConfigurazione := '';
  TRegistroChiamateApi.LettoreImpostazioni := nil;

  if TDirectory.Exists(FCartella) then
    TDirectory.Delete(FCartella, True);
end;

procedure TTestRegistroChiamateApi.ScriviIni(const Testo: string);
begin
  TFile.WriteAllText(TRegistroChiamateApi.FileConfigurazione, '[Generale]' + sLineBreak + 'Radice=' + FRadice + sLineBreak + Testo);
end;

function TTestRegistroChiamateApi.Chiamata(StatusCode: Integer; const TipoRisposta, CorpoRisposta: string): TChiamataApi;
begin
  Result := TChiamataApi.Nuova('SEND', 'InviaNotifica', 'POST', 'https://api.ente.it/api/Notifica/v2/InviaNotifica');
  Result.Inizio := EncodeDateTime(2026, 12, 3, 10, 35, 12, 481);
  Result.TipoContenutoRichiesta := 'application/json; charset=utf-8';
  Result.CorpoRichiesta := TEncoding.UTF8.GetBytes('{"username":"mario","password":"segreta","importo":12.5}');
  Result.StatusCode := StatusCode;
  Result.StatusText := 'Esito ' + StatusCode.ToString;
  Result.TipoContenutoRisposta := TipoRisposta;
  Result.CorpoRisposta := TEncoding.UTF8.GetBytes(CorpoRisposta);
  Result.MillisecondiInvio := 35;
  Result.MillisecondiPrimaRisposta := 410;
  Result.MillisecondiTotali := 412;
end;

function TTestRegistroChiamateApi.FileDelGiorno: TArray<string>;
var
  Cartella: string;
begin
  Cartella := TPath.Combine(TPath.Combine(FRadice, 'SEND'), '2026-12-03');

  if TDirectory.Exists(Cartella) then
    Result := TDirectory.GetFiles(Cartella)
  else
    Result := nil;
end;

procedure TTestRegistroChiamateApi.Parametri_SenzaIni_Predefiniti;
var
  Parametri: TParametriRegistroApi;
begin
  Parametri := TRegistroChiamateApi.Parametri('SEND');

  Assert.IsTrue(Parametri.Livello = lraCompleto);
  Assert.AreEqual(30, Parametri.GiorniConservazione);
  Assert.AreEqual(0, Parametri.DimensioneMassimaCorpoKB);
  Assert.IsTrue(Parametri.Radice.EndsWith('logs\api'), Parametri.Radice);
  Assert.IsTrue(Length(Parametri.ChiaviDaMascherare) > 0);
end;

procedure TTestRegistroChiamateApi.Parametri_SezioneServizio_PrevaleSuGenerale;
var
  Parametri: TParametriRegistroApi;
begin
  ScriviIni('Livello=Completo' + sLineBreak + 'GiorniConservazione=10' + sLineBreak + '[Stesei]' + sLineBreak + 'Livello=SoloErrori');

  Parametri := TRegistroChiamateApi.Parametri('Stesei');
  Assert.IsTrue(Parametri.Livello = lraSoloErrori);
  Assert.AreEqual(10, Parametri.GiorniConservazione);
  Assert.AreEqual(FRadice, Parametri.Radice);

  Parametri := TRegistroChiamateApi.Parametri('SEND');
  Assert.IsTrue(Parametri.Livello = lraCompleto);
end;

procedure TTestRegistroChiamateApi.Registra_Completo_RichiestaRispostaDiagnostica;
var
  Base: string;
  Richiesta: string;
begin
  ScriviIni('Livello=Completo');

  Base := TRegistroChiamateApi.Registra(Chiamata(200, 'application/json', '{"idNotifica":"N1"}'));

  Assert.IsTrue(ExtractFileName(Base).StartsWith('103512_481_'), Base);
  Assert.IsTrue(Base.EndsWith('_InviaNotifica_200'), Base);
  Assert.IsTrue(TFile.Exists(Base + '_richiesta.json'));
  Assert.IsTrue(TFile.Exists(Base + '_risposta.json'));
  Assert.IsTrue(TFile.Exists(Base + '_diagnostica.txt'));
  Assert.AreEqual('{"idNotifica":"N1"}', TFile.ReadAllText(Base + '_risposta.json'));

  // La password non arriva su disco, il resto della richiesta si'
  Richiesta := TFile.ReadAllText(Base + '_richiesta.json');
  Assert.IsFalse(Richiesta.Contains('segreta'), Richiesta);
  Assert.Contains(Richiesta, '"password":"***"');
  Assert.Contains(Richiesta, '"username":"mario"');
end;

procedure TTestRegistroChiamateApi.Registra_SoloErrori_SaltaIRiusciti;
begin
  ScriviIni('Livello=SoloErrori');

  Assert.AreEqual('', TRegistroChiamateApi.Registra(Chiamata(200, 'application/json', '{}')));
  Assert.AreEqual(0, Length(FileDelGiorno));
end;

procedure TTestRegistroChiamateApi.Registra_Errore_SalvaLaRisposta;
var
  Base: string;
begin
  ScriviIni('Livello=SoloErrori');

  Base := TRegistroChiamateApi.Registra(Chiamata(500, 'application/json', '{"errore":"servizio non disponibile"}'));

  Assert.IsTrue(Base.EndsWith('_InviaNotifica_500_ERRORE'), Base);
  Assert.AreEqual('{"errore":"servizio non disponibile"}', TFile.ReadAllText(Base + '_risposta.json'));
  Assert.IsTrue(TFile.Exists(Base + '_richiesta.json'));
end;

procedure TTestRegistroChiamateApi.Registra_ErroreDiRete_SenzaRisposta;
var
  Base: string;
  Registrazione: TChiamataApi;
begin
  ScriviIni('Livello=SoloErrori');

  Registrazione := Chiamata(0, '', '');
  Registrazione.Errore := 'Timeout della connessione';
  Base := TRegistroChiamateApi.Registra(Registrazione);

  Assert.IsTrue(Base.EndsWith('_InviaNotifica_RETE_ERRORE'), Base);
  Assert.IsTrue(TFile.Exists(Base + '_richiesta.json'));
  Assert.Contains(TFile.ReadAllText(Base + '_diagnostica.txt'), 'Timeout della connessione');
  Assert.AreEqual(2, Length(FileDelGiorno));
end;

procedure TTestRegistroChiamateApi.Registra_Nessuno_NonScrive;
begin
  ScriviIni('Livello=Nessuno');

  Assert.AreEqual('', TRegistroChiamateApi.Registra(Chiamata(500, 'application/json', '{}')));
  Assert.AreEqual(0, Length(FileDelGiorno));
end;

procedure TTestRegistroChiamateApi.Registra_RispostaPdf_CopiaIdentica;
var
  Base: string;
  Registrazione: TChiamataApi;
  Pdf: TBytes;
  Riletto: TBytes;
  Indice: Integer;
begin
  ScriviIni('Livello=Completo' + sLineBreak + 'DimensioneMassimaCorpoKB=1');

  // Contenuto binario oltre il limite dei corpi testuali: si copia comunque intero
  SetLength(Pdf, 4096);
  for Indice := 0 to High(Pdf) do
    Pdf[Indice] := Byte(Indice mod 256);
  Pdf[0] := Ord('%');
  Pdf[1] := Ord('P');
  Pdf[2] := Ord('D');
  Pdf[3] := Ord('F');

  Registrazione := Chiamata(200, 'application/pdf', '');
  Registrazione.CorpoRisposta := Pdf;
  Base := TRegistroChiamateApi.Registra(Registrazione);

  Assert.IsTrue(TFile.Exists(Base + '_risposta.pdf'));
  Riletto := TFile.ReadAllBytes(Base + '_risposta.pdf');
  Assert.AreEqual(Length(Pdf), Length(Riletto));
  Assert.IsTrue(CompareMem(@Pdf[0], @Riletto[0], Length(Pdf)));
end;

procedure TTestRegistroChiamateApi.Registra_Diagnostica_TempiEIntestazioniMascherate;
var
  Base: string;
  Registrazione: TChiamataApi;
  Diagnostica: string;
begin
  ScriviIni('Livello=Completo');

  Registrazione := Chiamata(200, 'application/json', '{}');
  Registrazione.IntestazioniRichiesta := [TNetHeader.Create('Authorization', 'Bearer abc123'), TNetHeader.Create('Accept', 'application/json')];
  Base := TRegistroChiamateApi.Registra(Registrazione);

  Diagnostica := TFile.ReadAllText(Base + '_diagnostica.txt');
  Assert.Contains(Diagnostica, 'Authorization: Bearer ***');
  Assert.IsFalse(Diagnostica.Contains('abc123'), Diagnostica);
  Assert.Contains(Diagnostica, 'Invio della richiesta completato: 35 ms');
  Assert.Contains(Diagnostica, 'Prima risposta del servizio: 410 ms');
  Assert.Contains(Diagnostica, 'Attesa del servizio (prima risposta - invio): 375 ms');
  Assert.Contains(Diagnostica, 'Totale: 412 ms');
end;

procedure TTestRegistroChiamateApi.Registra_CorpoLungo_Troncato;
var
  Base: string;
begin
  ScriviIni('Livello=Completo' + sLineBreak + 'DimensioneMassimaCorpoKB=1');

  Base := TRegistroChiamateApi.Registra(Chiamata(200, 'text/plain', StringOfChar('x', 5000)));

  Assert.AreEqual(Int64(1024), TFile.GetSize(Base + '_risposta.txt'));
  Assert.Contains(TFile.ReadAllText(Base + '_diagnostica.txt'), 'troncato a 1 KB');
end;

procedure TTestRegistroChiamateApi.Maschera_Json;
var
  Testo: string;
begin
  Testo := TRegistroChiamateApi.MascheraTesto('{"Password" : "a\"b", "bearerToken":"xyz", "nome":"Rossi"}',
    TArray<string>.Create('password', 'bearerToken'));

  Assert.AreEqual('{"Password" : "***", "bearerToken":"***", "nome":"Rossi"}', Testo);
end;

procedure TTestRegistroChiamateApi.Maschera_ModuloEXml;
var
  Chiavi: TArray<string>;
begin
  Chiavi := TArray<string>.Create('password');

  Assert.AreEqual('user=mario&password=***&x=1', TRegistroChiamateApi.MascheraTesto('user=mario&password=segreta&x=1', Chiavi));
  Assert.AreEqual('<a><ns:password>***</ns:password><b>1</b></a>',
    TRegistroChiamateApi.MascheraTesto('<a><ns:password>segreta</ns:password><b>1</b></a>', Chiavi));
end;

procedure TTestRegistroChiamateApi.MascheraIntestazione_TieneLoSchema;
var
  Chiavi: TArray<string>;
begin
  Chiavi := TArray<string>.Create('x-api-key');

  Assert.AreEqual('Basic ***', TRegistroChiamateApi.MascheraIntestazione('Authorization', 'Basic QWxhZGRpbg==', Chiavi));
  Assert.AreEqual('***', TRegistroChiamateApi.MascheraIntestazione('X-Api-Key', 'abc', Chiavi));
  Assert.AreEqual('application/json', TRegistroChiamateApi.MascheraIntestazione('Accept', 'application/json', Chiavi));
end;

procedure TTestRegistroChiamateApi.Estensione_DaTipoEDaFirma;
begin
  Assert.AreEqual('.json', TRegistroChiamateApi.Estensione('application/json; charset=utf-8', nil));
  Assert.AreEqual('.xml', TRegistroChiamateApi.Estensione('text/xml', nil));
  Assert.AreEqual('.pdf', TRegistroChiamateApi.Estensione('application/pdf', nil));
  Assert.AreEqual('.zip', TRegistroChiamateApi.Estensione('application/zip', nil));
  Assert.AreEqual('.pdf', TRegistroChiamateApi.Estensione('application/octet-stream', TBytes.Create(Ord('%'), Ord('P'), Ord('D'), Ord('F'), 1)));
  Assert.AreEqual('.zip', TRegistroChiamateApi.Estensione('', TBytes.Create(Ord('P'), Ord('K'), 3, 4, 0)));
  Assert.AreEqual('.bin', TRegistroChiamateApi.Estensione('application/octet-stream', TBytes.Create(0, 1, 2)));
  Assert.AreEqual('.txt', TRegistroChiamateApi.Estensione('', TEncoding.UTF8.GetBytes('ok')));
end;

procedure TTestRegistroChiamateApi.Pulisci_SoloCartelleVecchie;
var
  Servizio: string;
begin
  Servizio := TPath.Combine(FRadice, 'SEND');
  TDirectory.CreateDirectory(TPath.Combine(Servizio, '2026-10-01'));
  TDirectory.CreateDirectory(TPath.Combine(Servizio, '2026-11-20'));
  TDirectory.CreateDirectory(TPath.Combine(Servizio, 'altro'));

  TRegistroChiamateApi.Pulisci(Servizio, 30, EncodeDate(2026, 12, 3));

  Assert.IsFalse(TDirectory.Exists(TPath.Combine(Servizio, '2026-10-01')));
  Assert.IsTrue(TDirectory.Exists(TPath.Combine(Servizio, '2026-11-20')));
  Assert.IsTrue(TDirectory.Exists(TPath.Combine(Servizio, 'altro')));
end;

// Lettore finto: un dizionario nome -> valore per servizio, come lo riempie il database
procedure TTestRegistroChiamateApi.Lettore_ServizioPrevaleSuGenerale;
var
  Parametri: TParametriRegistroApi;
begin
  TRegistroChiamateApi.LettoreImpostazioni :=
    function(const Servizio, Nome: string; out Valore: string): Boolean
    begin
      Result := True;

      if (Servizio = 'Stesei') and (Nome = 'Livello') then
        Valore := 'SOLO_ERRORI'
      else
        if (Servizio = 'Stesei') and (Nome = 'GiorniConservazione') then
          Valore := '7'
        else
          if (Servizio = '*') and (Nome = 'GiorniConservazione') then
            Valore := '30'
          else
            if (Servizio = '*') and (Nome = 'DimensioneMassimaCorpoKB') then
              Valore := '2048'
            else
              Result := False;
    end;

  Parametri := TRegistroChiamateApi.Parametri('Stesei');

  Assert.IsTrue(Parametri.Livello = lraSoloErrori);
  Assert.AreEqual(7, Parametri.GiorniConservazione, 'prevale la riga del servizio');
  Assert.AreEqual(2048, Parametri.DimensioneMassimaCorpoKB, 'il resto viene dalla riga generale');

  Parametri := TRegistroChiamateApi.Parametri('FPA');

  Assert.IsTrue(Parametri.Livello = lraCompleto, 'nessun valore: predefinito');
  Assert.AreEqual(30, Parametri.GiorniConservazione);
end;

procedure TTestRegistroChiamateApi.Lettore_ValoreAssente_UsaIPredefiniti;
var
  Parametri: TParametriRegistroApi;
begin
  TRegistroChiamateApi.LettoreImpostazioni :=
    function(const Servizio, Nome: string; out Valore: string): Boolean
    begin
      Result := False;
    end;

  Parametri := TRegistroChiamateApi.Parametri('SEND');

  Assert.IsTrue(Parametri.Livello = lraCompleto);
  Assert.AreEqual(30, Parametri.GiorniConservazione);
  Assert.AreEqual(0, Parametri.DimensioneMassimaCorpoKB);
  Assert.IsTrue(Parametri.Radice.EndsWith('logs\api'), Parametri.Radice);
  Assert.AreEqual(Length(TRegistroChiamateApi.CHIAVI_PREDEFINITE.Split([','])), Length(Parametri.ChiaviDaMascherare));
end;

procedure TTestRegistroChiamateApi.Lettore_Livello_AccettaINomiDelDatabase;
var
  Livello: string;
begin
  TRegistroChiamateApi.LettoreImpostazioni :=
    function(const Servizio, Nome: string; out Valore: string): Boolean
    begin
      Valore := Livello;
      Result := Nome = 'Livello';
    end;

  Livello := 'NESSUNO';
  Assert.IsTrue(TRegistroChiamateApi.Parametri('SEND').Livello = lraNessuno);
  Livello := 'SOLO_ERRORI';
  Assert.IsTrue(TRegistroChiamateApi.Parametri('SEND').Livello = lraSoloErrori);
  Livello := 'SoloErrori';
  Assert.IsTrue(TRegistroChiamateApi.Parametri('SEND').Livello = lraSoloErrori);
  Livello := 'COMPLETO';
  Assert.IsTrue(TRegistroChiamateApi.Parametri('SEND').Livello = lraCompleto);
end;

procedure TTestRegistroChiamateApi.Lettore_RegistratoNonLeggeLIni;
var
  Parametri: TParametriRegistroApi;
begin
  // L'ini dice Nessuno, il lettore non ha valori: si applicano i predefiniti, non l'ini
  ScriviIni('Livello=Nessuno');

  TRegistroChiamateApi.LettoreImpostazioni :=
    function(const Servizio, Nome: string; out Valore: string): Boolean
    begin
      Result := False;
    end;

  Parametri := TRegistroChiamateApi.Parametri('SEND');

  Assert.IsTrue(Parametri.Livello = lraCompleto, 'con il lettore registrato l''ini non conta');
  Assert.IsFalse(Parametri.Radice = FRadice, Parametri.Radice);

  TRegistroChiamateApi.LettoreImpostazioni := nil;
  Parametri := TRegistroChiamateApi.Parametri('SEND');

  Assert.IsTrue(Parametri.Livello = lraNessuno, 'tolto il lettore si torna all''ini');
  Assert.AreEqual(FRadice, Parametri.Radice);
end;

procedure TTestRegistroChiamateApi.Lettore_Registra_SoloErrori;
begin
  TRegistroChiamateApi.LettoreImpostazioni :=
    function(const Servizio, Nome: string; out Valore: string): Boolean
    begin
      Result := True;

      if Nome = 'Livello' then
        Valore := 'SOLO_ERRORI'
      else
        if Nome = 'Radice' then
          Valore := FRadice
        else
          Result := False;
    end;

  Assert.AreEqual('', TRegistroChiamateApi.Registra(Chiamata(200, 'application/json', '{"ok":true}')), 'riuscita: niente file');
  Assert.AreEqual(0, Integer(Length(FileDelGiorno)));

  Assert.IsTrue(TRegistroChiamateApi.Registra(Chiamata(500, 'application/json', '{"errore":true}')) <> '', 'fallita: si scrive');
  Assert.AreEqual(3, Integer(Length(FileDelGiorno)));
end;


initialization
  TDUnitX.RegisterTestFixture(TTestRegistroChiamateApi);

end.
