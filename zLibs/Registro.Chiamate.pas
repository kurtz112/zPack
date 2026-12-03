// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------
unit Registro.Chiamate;

// Registro su disco delle chiamate verso servizi esterni, indipendente dal protocollo e da WT:
// riceve una TChiamataApi (servizio, operazione, richiesta, risposta, esito, tempi) e la scrive
// in <radice>\<servizio>\<aaaa-mm-gg>\. Lo usano i client REST (Base_Api) e, in seguito, quelli
// SOAP, FTP e gli altri.
//
// ZC 03.12.2026: estratto da Base_Api senza cambiare comportamento ne' nomi delle classi, perche'
// il registro non riguarda solo HTTP. Parametri per servizio in RegistroApi.ini accanto
// all'eseguibile; senza il file: tutto registrato in <eseguibile>\logs\api per 30 giorni.
//
// ZC 03.12.2026: spostata da WT (BASE) in zPack\zLibs per usarla da WT e da Gesty; nessuna
// modifica al codice.
//
// ZC 03.12.2026: i parametri possono venire dal database invece che da RegistroApi.ini. Il
// programma registra all'avvio un LettoreImpostazioni (tabella CONFIG_LOGS_API, una riga per
// servizio piu' la riga '*' con i valori generali); finche' e' registrato l'ini non si legge
// piu', e un valore vuoto nel database vuol dire "come la riga generale". Senza lettore
// (test, strumenti) resta tutto come prima: RegistroApi.ini, poi i valori predefiniti. Il
// registro non apre mai il database da solo: la lettura, e la sua memoria per non interrogare
// il database a ogni chiamata, stanno nel lettore.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Net.URLClient;

type
  // Quanto registra il registro delle chiamate di un servizio
  TLivelloRegistroApi = (
    lraNessuno, // niente
    lraSoloErrori, // solo le chiamate con esito fuori da 2xx o fallite per la rete
    lraCompleto // tutte le chiamate
    );

  // Parametri del registro per un servizio: sezione [Generale] di RegistroApi.ini, ridefinibile
  // nella sezione con il nome del servizio
  TParametriRegistroApi = record
    Radice: string;
    Livello: TLivelloRegistroApi;
    GiorniConservazione: Integer;
    // Limite dei corpi testuali scritti (KB); 0 = interi. I corpi binari si scrivono sempre interi
    DimensioneMassimaCorpoKB: Integer;
    // Chiavi i cui valori si sostituiscono con *** nei corpi (JSON, moduli, XML) e nelle intestazioni
    ChiaviDaMascherare: TArray<string>;
  end;

  // Fornisce un'impostazione del registro per un servizio. Servizio e' il nome del servizio oppure
  // '*' per i valori generali; Nome e' una delle voci di RegistroApi.ini (Livello, Radice,
  // GiorniConservazione, DimensioneMassimaCorpoKB, ChiaviDaMascherare). Restituisce false se per
  // quel servizio non c'e' un valore. Livello accetta Nessuno, SoloErrori, Completo, anche
  // scritti NESSUNO, SOLO_ERRORI, COMPLETO. Puo' essere chiamato da qualunque thread
  TLettoreImpostazioniRegistroApi = reference to function(const Servizio, Nome: string; out Valore: string): Boolean;

  // Una chiamata, come la scrive il registro. I tempi sono in millisecondi dall'inizio; -1 se
  // non rilevati
  TChiamataApi = record
    Servizio: string;
    Operazione: string;
    Metodo: string;
    Indirizzo: string;
    Tentativo: Integer;
    IntestazioniRichiesta: TNetHeaders;
    TipoContenutoRichiesta: string;
    CorpoRichiesta: TBytes;
    StatusCode: Integer;
    StatusText: string;
    IntestazioniRisposta: TNetHeaders;
    TipoContenutoRisposta: string;
    CorpoRisposta: TBytes;
    Errore: string;
    Inizio: TDateTime;
    MillisecondiInvio: Int64;
    MillisecondiPrimaRisposta: Int64;
    MillisecondiTotali: Int64;
    class function Nuova(const Servizio, Operazione, Metodo, Indirizzo: string): TChiamataApi; static;
    function InErrore: Boolean;
  end;

  // Registro delle chiamate su disco. Indipendente da HTTP e da WT: riceve una TChiamataApi e la
  // scrive in <radice>\<servizio>\<aaaa-mm-gg>\<hhnnss_zzz>_<progressivo>_<operazione>_<esito>
  // con i suffissi _richiesta.<ext>, _risposta.<ext>, _diagnostica.txt. Sicuro fra thread
  TRegistroChiamateApi = class
  private
    class var FFileConfigurazione: string;
    class var FLettoreImpostazioni: TLettoreImpostazioniRegistroApi;
    class var FProgressivo: Integer;
    class var FBlocco: TObject;
    class var FUltimaPulizia: TDictionary<string, TDate>;
    class constructor Create;
    class destructor Destroy;
    class function NomeFileValido(const Testo: string; LunghezzaMassima: Integer): string; static;
    class function EsitoNelNome(const Chiamata: TChiamataApi): string; static;
    class function EstensioneDaDisposizione(const Intestazioni: TNetHeaders): string; static;
    class function ScriviCorpo(const NomeSenzaEstensione: string; const Corpo: TBytes; const TipoContenuto, EstensioneForzata: string;
      const Parametri: TParametriRegistroApi; out Troncato: Boolean): string; static;
    class function TestoDiagnostica(const Chiamata: TChiamataApi; const Parametri: TParametriRegistroApi;
      const FileRichiesta, FileRisposta: string; RichiestaTroncata, RispostaTroncata: Boolean): string; static;
    class procedure PuliziaDelGiorno(const CartellaServizio: string; GiorniConservazione: Integer; Oggi: TDate); static;
  public
    const
      CHIAVI_PREDEFINITE = 'password,pwd,passwd,pin,token,bearerToken,access_token,refresh_token,id_token,client_secret,apiKey,api_key,secret';
    // RegistroApi.ini accanto all'eseguibile
    class function FileConfigurazionePredefinito: string; static;
    class function Parametri(const Servizio: string): TParametriRegistroApi; static;
    class function DaRegistrare(const Parametri: TParametriRegistroApi; const Chiamata: TChiamataApi): Boolean; static;
    // Scrive la chiamata; restituisce il percorso comune dei file scritti, vuoto se il livello
    // del servizio non la prevede. Gli errori di scrittura arrivano al chiamante
    class function Registra(const Chiamata: TChiamataApi): string; static;
    class function MascheraTesto(const Testo: string; const Chiavi: TArray<string>): string; static;
    class function MascheraIntestazione(const Nome, Valore: string; const Chiavi: TArray<string>): string; static;
    class function ContenutoTestuale(const TipoContenuto: string; const Corpo: TBytes): Boolean; static;
    class function Estensione(const TipoContenuto: string; const Corpo: TBytes): string; static;
    // Cancella le sottocartelle aaaa-mm-gg piu' vecchie di GiorniConservazione rispetto a Oggi
    class procedure Pulisci(const CartellaServizio: string; GiorniConservazione: Integer; Oggi: TDate); static;
    // Vuoto = FileConfigurazionePredefinito (i test lo puntano a un file di prova)
    class property FileConfigurazione: string read FFileConfigurazione write FFileConfigurazione;
    // Registrato dal programma dopo la connessione al database; nil = si legge RegistroApi.ini
    class property LettoreImpostazioni: TLettoreImpostazioniRegistroApi read FLettoreImpostazioni write FLettoreImpostazioni;
  end;

implementation

uses
  System.IOUtils,
  System.IniFiles,
  System.RegularExpressions,
  System.SyncObjs,
  System.DateUtils;

{ TChiamataApi }

class function TChiamataApi.Nuova(const Servizio, Operazione, Metodo, Indirizzo: string): TChiamataApi;
begin
  Result := Default(TChiamataApi);
  Result.Servizio := Servizio;
  Result.Operazione := Operazione;
  Result.Metodo := Metodo;
  Result.Indirizzo := Indirizzo;
  Result.Tentativo := 1;
  Result.Inizio := Now;
  Result.MillisecondiInvio := -1;
  Result.MillisecondiPrimaRisposta := -1;
  Result.MillisecondiTotali := -1;
end;

function TChiamataApi.InErrore: Boolean;
begin
  Result := (not Errore.IsEmpty) or (StatusCode < 200) or (StatusCode >= 300);
end;

{ TRegistroChiamateApi }

class constructor TRegistroChiamateApi.Create;
begin
  FBlocco := TObject.Create;
  FUltimaPulizia := TDictionary<string, TDate>.Create;
  FProgressivo := 0;
  FFileConfigurazione := '';
end;

class destructor TRegistroChiamateApi.Destroy;
begin
  FreeAndNil(FUltimaPulizia);
  FreeAndNil(FBlocco);
end;

class function TRegistroChiamateApi.FileConfigurazionePredefinito: string;
begin
  Result := TPath.Combine(ExtractFilePath(ParamStr(0)), 'RegistroApi.ini');
end;

class function TRegistroChiamateApi.Parametri(const Servizio: string): TParametriRegistroApi;
var
  FileIni: string;
  Ini: TMemIniFile;
  Valore: string;
  Chiavi: string;
  Chiave: string;
  Elenco: TList<string>;

  // Con il lettore registrato i valori vengono da li' (servizio, poi riga generale), senza si
  // leggono dall'ini (sezione del servizio, poi [Generale])
  function Leggi(const Nome, Predefinito: string): string;
  begin
    if Assigned(FLettoreImpostazioni) then
    begin
      if not (FLettoreImpostazioni(Servizio, Nome, Result) or FLettoreImpostazioni('*', Nome, Result)) then
        Result := Predefinito;

      Result := Trim(Result);
    end
    else
      Result := Trim(Ini.ReadString(Servizio, Nome, Ini.ReadString('Generale', Nome, Predefinito)));
  end;

begin
  Result.Radice := TPath.Combine(ExtractFilePath(ParamStr(0)), 'logs\api');
  Result.Livello := lraCompleto;
  Result.GiorniConservazione := 30;
  Result.DimensioneMassimaCorpoKB := 0;
  Chiavi := CHIAVI_PREDEFINITE;

  Ini := nil;

  if not Assigned(FLettoreImpostazioni) then
  begin
    FileIni := FileConfigurazione;

    if FileIni.IsEmpty then
      FileIni := FileConfigurazionePredefinito;

    if TFile.Exists(FileIni) then
      Ini := TMemIniFile.Create(FileIni, TEncoding.UTF8);
  end;

  if Assigned(Ini) or Assigned(FLettoreImpostazioni) then
  begin
    try
      Valore := Leggi('Radice', '');

      if not Valore.IsEmpty then
        if TPath.IsPathRooted(Valore) then
          Result.Radice := Valore
        else
          Result.Radice := TPath.Combine(ExtractFilePath(ParamStr(0)), Valore);

      // Nessuno, SoloErrori, Completo; nel database NESSUNO, SOLO_ERRORI, COMPLETO
      Valore := Leggi('Livello', 'Completo').Replace('_', '');

      if SameText(Valore, 'Nessuno') then
        Result.Livello := lraNessuno
      else
        if SameText(Valore, 'SoloErrori') then
          Result.Livello := lraSoloErrori
        else
          Result.Livello := lraCompleto;

      Result.GiorniConservazione := StrToIntDef(Leggi('GiorniConservazione', '30'), 30);
      Result.DimensioneMassimaCorpoKB := StrToIntDef(Leggi('DimensioneMassimaCorpoKB', '0'), 0);
      Chiavi := Leggi('ChiaviDaMascherare', Chiavi);
    finally
      Ini.Free;
    end;
  end;

  Elenco := TList<string>.Create;
  try
    for Chiave in Chiavi.Split([',', ';']) do
      if not Trim(Chiave).IsEmpty then
        Elenco.Add(Trim(Chiave));

    Result.ChiaviDaMascherare := Elenco.ToArray;
  finally
    Elenco.Free;
  end;
end;

class function TRegistroChiamateApi.DaRegistrare(const Parametri: TParametriRegistroApi; const Chiamata: TChiamataApi): Boolean;
begin
  case Parametri.Livello of
    lraNessuno:
      Result := false;
    lraSoloErrori:
      Result := Chiamata.InErrore;
  else
    Result := true;
  end;
end;

class function TRegistroChiamateApi.MascheraTesto(const Testo: string; const Chiavi: TArray<string>): string;
var
  Alternative: string;
  Chiave: string;
begin
  Result := Testo;

  if Testo.IsEmpty or (Length(Chiavi) = 0) then
    exit;

  Alternative := '';

  for Chiave in Chiavi do
  begin
    if not Alternative.IsEmpty then
      Alternative := Alternative + '|';

    Alternative := Alternative + TRegEx.Escape(Chiave);
  end;

  // JSON: "chiave": "valore"
  Result := TRegEx.Replace(Result, '("(?:' + Alternative + ')"\s*:\s*)"(?:[^"\\]|\\.)*"', '\1"***"', [roIgnoreCase]);
  // Modulo o parametri dell'indirizzo: chiave=valore
  Result := TRegEx.Replace(Result, '(^|[&?])((?:' + Alternative + ')=)[^&\r\n]*', '\1\2***', [roIgnoreCase]);
  // XML: <chiave>valore</chiave>, anche con prefisso di spazio dei nomi o attributi
  Result := TRegEx.Replace(Result, '(<(?:[\w-]+:)?(?:' + Alternative + ')(?:\s[^>]*)?>)[^<]*(</)', '\1***\2', [roIgnoreCase]);
end;

class function TRegistroChiamateApi.MascheraIntestazione(const Nome, Valore: string; const Chiavi: TArray<string>): string;
var
  Chiave: string;
  Spazio: Integer;
begin
  Result := Valore;

  if SameText(Nome, 'Authorization') or SameText(Nome, 'Proxy-Authorization') then
  begin
    // Resta lo schema (Bearer, Basic), che serve a capire come ci si e' presentati
    Spazio := Valore.IndexOf(' ');

    if Spazio > 0 then
      Result := Valore.Substring(0, Spazio) + ' ***'
    else
      Result := '***';
    exit;
  end;

  if SameText(Nome, 'Cookie') or SameText(Nome, 'Set-Cookie') then
    exit('***');

  for Chiave in Chiavi do
    if SameText(Nome, Chiave) then
      exit('***');
end;

class function TRegistroChiamateApi.ContenutoTestuale(const TipoContenuto: string; const Corpo: TBytes): Boolean;
var
  Tipo: string;
  Indice: Integer;
begin
  Tipo := LowerCase(TipoContenuto);

  if Tipo.Contains('multipart') then
    exit(false);

  if Tipo.Contains('json') or Tipo.Contains('xml') or Tipo.Contains('text/') or Tipo.Contains('x-www-form-urlencoded') or
    Tipo.Contains('javascript') or Tipo.Contains('html') then
    exit(true);

  if not Tipo.IsEmpty and not Tipo.Contains('octet-stream') then
    exit(false);

  // Tipo assente o generico: testo se il primo KB non contiene byte nulli
  for Indice := 0 to Length(Corpo) - 1 do
  begin
    if Indice >= 1024 then
      break;

    if Corpo[Indice] = 0 then
      exit(false);
  end;

  Result := (Length(Corpo) > 0) and not Tipo.Contains('octet-stream');
end;

class function TRegistroChiamateApi.Estensione(const TipoContenuto: string; const Corpo: TBytes): string;
var
  Tipo: string;
begin
  Tipo := LowerCase(TipoContenuto);

  if Tipo.Contains('json') then
    exit('.json');
  if Tipo.Contains('xml') then
    exit('.xml');
  if Tipo.Contains('html') then
    exit('.html');
  if Tipo.Contains('pdf') then
    exit('.pdf');
  if Tipo.Contains('zip') then
    exit('.zip');
  if Tipo.Contains('pkcs7') then
    exit('.p7m');
  if Tipo.Contains('png') then
    exit('.png');
  if Tipo.Contains('jpeg') or Tipo.Contains('jpg') then
    exit('.jpg');
  if Tipo.Contains('multipart') then
    exit('.multipart');
  if Tipo.Contains('x-www-form-urlencoded') or Tipo.Contains('text/') then
    exit('.txt');

  // Tipo assente o generico: dalla firma del contenuto
  if (Length(Corpo) >= 4) and (Corpo[0] = Ord('%')) and (Corpo[1] = Ord('P')) and (Corpo[2] = Ord('D')) and (Corpo[3] = Ord('F')) then
    exit('.pdf');
  if (Length(Corpo) >= 4) and (Corpo[0] = Ord('P')) and (Corpo[1] = Ord('K')) and (Corpo[2] = 3) and (Corpo[3] = 4) then
    exit('.zip');

  if ContenutoTestuale(TipoContenuto, Corpo) then
    Result := '.txt'
  else
    Result := '.bin';
end;

class function TRegistroChiamateApi.EstensioneDaDisposizione(const Intestazioni: TNetHeaders): string;
var
  Intestazione: TNetHeader;
  Corrispondenza: TMatch;
begin
  // Content-Disposition: attachment; filename="avviso.pdf"
  Result := '';

  for Intestazione in Intestazioni do
    if SameText(Intestazione.Name, 'Content-Disposition') then
    begin
      Corrispondenza := TRegEx.Match(Intestazione.Value, 'filename\*?=(?:[^'']*'''')?"?([^";]+)"?', [roIgnoreCase]);

      if Corrispondenza.Success then
        Result := LowerCase(ExtractFileExt(Trim(Corrispondenza.Groups[1].Value)));
      exit;
    end;
end;

class function TRegistroChiamateApi.NomeFileValido(const Testo: string; LunghezzaMassima: Integer): string;
var
  Carattere: Char;
begin
  Result := '';

  for Carattere in Testo do
    if CharInSet(Carattere, ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '-', '.']) then
      Result := Result + Carattere
    else
      Result := Result + '_';

  if Result.Length > LunghezzaMassima then
    Result := Result.Substring(0, LunghezzaMassima);

  if Result.IsEmpty then
    Result := 'chiamata';
end;

class function TRegistroChiamateApi.EsitoNelNome(const Chiamata: TChiamataApi): string;
begin
  if Chiamata.StatusCode = 0 then
    Result := 'RETE'
  else
    Result := Chiamata.StatusCode.ToString;

  if Chiamata.InErrore then
    Result := Result + '_ERRORE';
end;

class function TRegistroChiamateApi.ScriviCorpo(const NomeSenzaEstensione: string; const Corpo: TBytes; const TipoContenuto, EstensioneForzata: string;
  const Parametri: TParametriRegistroApi; out Troncato: Boolean): string;
var
  Testo: string;
  Mascherato: string;
  Contenuto: TBytes;
  Limite: Integer;
begin
  Result := '';
  Troncato := false;

  if Length(Corpo) = 0 then
    exit;

  if EstensioneForzata.IsEmpty then
    Result := NomeSenzaEstensione + Estensione(TipoContenuto, Corpo)
  else
    Result := NomeSenzaEstensione + EstensioneForzata;

  Contenuto := Corpo;

  if ContenutoTestuale(TipoContenuto, Corpo) then
  begin
    // Il corpo si riscrive solo se il mascheramento ha cambiato qualcosa: altrimenti resta
    // byte per byte quello inviato o ricevuto, anche se non e' UTF-8
    Testo := TEncoding.UTF8.GetString(Corpo);
    Mascherato := MascheraTesto(Testo, Parametri.ChiaviDaMascherare);

    if Mascherato <> Testo then
      Contenuto := TEncoding.UTF8.GetBytes(Mascherato);

    Limite := Parametri.DimensioneMassimaCorpoKB * 1024;

    if (Limite > 0) and (Length(Contenuto) > Limite) then
    begin
      SetLength(Contenuto, Limite);
      Troncato := true;
    end;
  end;

  TFile.WriteAllBytes(Result, Contenuto);
end;

class function TRegistroChiamateApi.TestoDiagnostica(const Chiamata: TChiamataApi; const Parametri: TParametriRegistroApi;
  const FileRichiesta, FileRisposta: string; RichiestaTroncata, RispostaTroncata: Boolean): string;
var
  Testo: TStringBuilder;
  Intestazione: TNetHeader;

  function Millisecondi(Valore: Int64): string;
  begin
    if Valore < 0 then
      Result := 'non rilevato'
    else
      Result := Valore.ToString + ' ms';
  end;

  procedure ScriviCorpoDescritto(const Corpo: TBytes; const TipoContenuto, NomeFile: string; Troncato: Boolean);
  begin
    if Length(Corpo) = 0 then
      Testo.AppendLine('Corpo: nessuno')
    else
    begin
      Testo.AppendFormat('Corpo: %d byte, %s -> %s', [Length(Corpo), TipoContenuto, ExtractFileName(NomeFile)]);

      if Troncato then
        Testo.AppendFormat(' (troncato a %d KB)', [Parametri.DimensioneMassimaCorpoKB]);
      Testo.AppendLine;
    end;
  end;

begin
  Testo := TStringBuilder.Create;
  try
    Testo.AppendLine('Servizio: ' + Chiamata.Servizio);
    Testo.AppendLine('Operazione: ' + Chiamata.Operazione);
    Testo.AppendLine('Tentativo: ' + Chiamata.Tentativo.ToString);
    Testo.AppendLine('Computer: ' + GetEnvironmentVariable('COMPUTERNAME') + '   Utente: ' + GetEnvironmentVariable('USERNAME'));
    Testo.AppendLine('Programma: ' + ExtractFileName(ParamStr(0)) + '   Thread: ' + TThread.CurrentThread.ThreadID.ToString);
    Testo.AppendLine;

    Testo.AppendLine('=== RICHIESTA ===');
    Testo.AppendLine(Chiamata.Metodo + ' ' + Chiamata.Indirizzo);
    Testo.AppendLine('Inizio: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Chiamata.Inizio));
    Testo.AppendLine('Intestazioni:');
    for Intestazione in Chiamata.IntestazioniRichiesta do
      Testo.AppendLine('  ' + Intestazione.Name + ': ' + MascheraIntestazione(Intestazione.Name, Intestazione.Value, Parametri.ChiaviDaMascherare));
    if not Chiamata.TipoContenutoRichiesta.IsEmpty then
      Testo.AppendLine('Tipo del corpo: ' + Chiamata.TipoContenutoRichiesta);
    ScriviCorpoDescritto(Chiamata.CorpoRichiesta, Chiamata.TipoContenutoRichiesta, FileRichiesta, RichiestaTroncata);
    Testo.AppendLine;

    Testo.AppendLine('=== RISPOSTA ===');
    if Chiamata.StatusCode = 0 then
      Testo.AppendLine('Esito: nessuna risposta dal servizio')
    else
      Testo.AppendLine('Esito: ' + Chiamata.StatusCode.ToString + ' ' + Chiamata.StatusText);
    if not Chiamata.Errore.IsEmpty then
      Testo.AppendLine('Errore: ' + Chiamata.Errore);
    if Length(Chiamata.IntestazioniRisposta) > 0 then
    begin
      Testo.AppendLine('Intestazioni:');
      for Intestazione in Chiamata.IntestazioniRisposta do
        Testo.AppendLine('  ' + Intestazione.Name + ': ' + MascheraIntestazione(Intestazione.Name, Intestazione.Value, Parametri.ChiaviDaMascherare));
    end;
    ScriviCorpoDescritto(Chiamata.CorpoRisposta, Chiamata.TipoContenutoRisposta, FileRisposta, RispostaTroncata);
    Testo.AppendLine;

    Testo.AppendLine('=== TEMPI ===');
    Testo.AppendLine('Invio della richiesta completato: ' + Millisecondi(Chiamata.MillisecondiInvio));
    Testo.AppendLine('Prima risposta del servizio: ' + Millisecondi(Chiamata.MillisecondiPrimaRisposta));
    Testo.AppendLine('Totale: ' + Millisecondi(Chiamata.MillisecondiTotali));

    // Attesa = il servizio sta elaborando (o la rete e' lenta ad arrivare); scaricamento = la
    // risposta viaggia. Distinguerle dice se la lentezza e' del fornitore o della linea
    if (Chiamata.MillisecondiPrimaRisposta >= 0) and (Chiamata.MillisecondiInvio >= 0) then
      Testo.AppendLine('Attesa del servizio (prima risposta - invio): ' + Millisecondi(Chiamata.MillisecondiPrimaRisposta - Chiamata.MillisecondiInvio));
    if (Chiamata.MillisecondiPrimaRisposta >= 0) and (Chiamata.MillisecondiTotali >= 0) then
    begin
      Testo.AppendLine('Scaricamento della risposta (totale - prima risposta): ' +
        Millisecondi(Chiamata.MillisecondiTotali - Chiamata.MillisecondiPrimaRisposta));

      if (Chiamata.MillisecondiTotali - Chiamata.MillisecondiPrimaRisposta > 0) and (Length(Chiamata.CorpoRisposta) > 0) then
        Testo.AppendFormat('Velocita'' di scaricamento: %.1f KB/s',
          [Length(Chiamata.CorpoRisposta) / 1024 / ((Chiamata.MillisecondiTotali - Chiamata.MillisecondiPrimaRisposta) / 1000)]).AppendLine;
    end;

    Result := Testo.ToString;
  finally
    Testo.Free;
  end;
end;

class procedure TRegistroChiamateApi.Pulisci(const CartellaServizio: string; GiorniConservazione: Integer; Oggi: TDate);
var
  Cartella: string;
  Nome: string;
  Anno, Mese, Giorno: Integer;
  DataCartella: TDateTime;
begin
  if (GiorniConservazione <= 0) or not TDirectory.Exists(CartellaServizio) then
    exit;

  for Cartella in TDirectory.GetDirectories(CartellaServizio) do
  begin
    Nome := ExtractFileName(Cartella);

    // Solo le cartelle del registro (aaaa-mm-gg): tutto il resto non si tocca
    if (Nome.Length <> 10) or (Nome.Chars[4] <> '-') or (Nome.Chars[7] <> '-') then
      continue;

    if not TryStrToInt(Nome.Substring(0, 4), Anno) or not TryStrToInt(Nome.Substring(5, 2), Mese) or not TryStrToInt(Nome.Substring(8, 2), Giorno) then
      continue;

    if not TryEncodeDate(Anno, Mese, Giorno, DataCartella) then
      continue;

    if DataCartella < Oggi - GiorniConservazione then
      try
        TDirectory.Delete(Cartella, true);
      except
        // Un file aperto da un altro programma: si riprova alla pulizia di domani
        on Exception do
          ;
      end;
  end;
end;

class procedure TRegistroChiamateApi.PuliziaDelGiorno(const CartellaServizio: string; GiorniConservazione: Integer; Oggi: TDate);
var
  UltimaPulizia: TDate;
  DaPulire: Boolean;
begin
  TMonitor.Enter(FBlocco);
  try
    DaPulire := not FUltimaPulizia.TryGetValue(LowerCase(CartellaServizio), UltimaPulizia) or (UltimaPulizia <> Oggi);

    if DaPulire then
      FUltimaPulizia.AddOrSetValue(LowerCase(CartellaServizio), Oggi);
  finally
    TMonitor.Exit(FBlocco);
  end;

  if DaPulire then
    Pulisci(CartellaServizio, GiorniConservazione, Oggi);
end;

class function TRegistroChiamateApi.Registra(const Chiamata: TChiamataApi): string;
var
  ParametriServizio: TParametriRegistroApi;
  CartellaServizio: string;
  Cartella: string;
  Progressivo: Integer;
  FileRichiesta: string;
  FileRisposta: string;
  RichiestaTroncata: Boolean;
  RispostaTroncata: Boolean;
begin
  Result := '';
  ParametriServizio := Parametri(Chiamata.Servizio);

  if not DaRegistrare(ParametriServizio, Chiamata) then
    exit;

  CartellaServizio := TPath.Combine(ParametriServizio.Radice, NomeFileValido(Chiamata.Servizio, 60));
  Cartella := TPath.Combine(CartellaServizio, FormatDateTime('yyyy-mm-dd', Chiamata.Inizio));
  TDirectory.CreateDirectory(Cartella);

  PuliziaDelGiorno(CartellaServizio, ParametriServizio.GiorniConservazione, DateOf(Chiamata.Inizio));

  // Il progressivo distingue le chiamate nello stesso millesimo (WTServizio lavora in parallelo)
  Progressivo := TInterlocked.Increment(FProgressivo) mod 10000;

  Result := TPath.Combine(Cartella, FormatDateTime('hhnnss_zzz', Chiamata.Inizio) + '_' + Format('%.4d', [Progressivo]) + '_' +
    NomeFileValido(Chiamata.Operazione, 60) + '_' + EsitoNelNome(Chiamata));

  FileRichiesta := ScriviCorpo(Result + '_richiesta', Chiamata.CorpoRichiesta, Chiamata.TipoContenutoRichiesta, '', ParametriServizio, RichiestaTroncata);
  FileRisposta := ScriviCorpo(Result + '_risposta', Chiamata.CorpoRisposta, Chiamata.TipoContenutoRisposta,
    EstensioneDaDisposizione(Chiamata.IntestazioniRisposta), ParametriServizio, RispostaTroncata);

  TFile.WriteAllText(Result + '_diagnostica.txt', TestoDiagnostica(Chiamata, ParametriServizio, FileRichiesta, FileRisposta,
    RichiestaTroncata, RispostaTroncata), TEncoding.UTF8);
end;

end.
