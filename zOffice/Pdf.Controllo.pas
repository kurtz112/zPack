// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit Pdf.Controllo;

// Controllo di livello 1 di un file PDF gia' prodotto: si apre, quante pagine
// ha, che impronta ha, che testo contiene, se e' firmato digitalmente.
//
// Il file (o il flusso) si legge una sola volta in memoria; da quei byte si
// calcolano l'impronta SHA-256 e, con TdxPDFDocument di DevExpress, il resto.
// Il documento DevExpress si libera sempre, anche dopo un'eccezione: un
// TdxPDFDocument rimasto a meta' non si riusa mai, ogni controllo ne crea uno
// nuovo e lo distrugge.
//
// Un controllo non solleva mai eccezioni per un file difettoso: l'esito dice
// "non apribile" con il messaggio dell'errore, cosi' un ciclo su centinaia di
// documenti non si ferma al primo file rotto. L'impronta si calcola anche per
// un file non apribile (serve a registrare che cosa si e' ricevuto), tranne
// quando il file non si riesce a leggere affatto.
//
// La unit non dipende da WT o da Gesty. Non verifica la validita'
// crittografica delle firme: dice solo se il documento ne contiene.

interface

uses
  System.SysUtils,
  System.Classes;

const
  // Valore di PagineAttese quando non si vuole il confronto
  PagineAttesePdfNonIndicate = -1;

type
  TPdfControlloOpzioni = record
    // Estrae il testo di tutte le pagine (necessario per i controlli a campione)
    EstraiTesto: Boolean;
    // Se vero, NumeroPagine deve essere uguale a PagineAttese
    ConfrontaPagine: Boolean;
    PagineAttese: Integer;
    class function Predefinite: TPdfControlloOpzioni; static;
    // Senza testo e senza confronto delle pagine
    class function ConPagineAttese(PagineAttese: Integer; EstraiTesto: Boolean = False): TPdfControlloOpzioni; static;
  end;

  TPdfControlloEsito = record
    // Il file e' stato letto e DevExpress lo ha aperto con almeno una pagina
    Apribile: Boolean;
    // Causa per cui non e' apribile (vuoto se Apribile)
    MessaggioErrore: string;
    DimensioneByte: Int64;
    // SHA-256 in esadecimale minuscolo, 64 caratteri; vuoto se il file non si legge
    ImprontaSha256: string;
    NumeroPagine: Integer;
    // True se e' stato chiesto il confronto
    PagineAttesePresenti: Boolean;
    PagineAttese: Integer;
    // True se non e' stato chiesto il confronto oppure il numero coincide
    PagineCorrispondono: Boolean;
    // Testo di tutte le pagine, una pagina dopo l'altra separate da una riga vuota
    TestoEstratto: Boolean;
    Testo: string;
    // Causa per cui il testo non e' stato estratto (se richiesto e non riuscito)
    MessaggioTesto: string;
    // Il documento contiene almeno una firma digitale
    Firmato: Boolean;
    NumeroFirme: Integer;
    // Causa per cui non si e' potuto stabilire se e' firmato
    MessaggioFirma: string;
    // Apribile e pagine corrispondenti
    function Valido: Boolean;
    // Cerca il frammento nel testo estratto; spazi e a capo contano come un solo spazio.
    // Falso se il testo non e' stato estratto.
    function TestoContiene(const Frammento: string; IgnoraMaiuscole: Boolean = False): Boolean;
    // Una riga di descrizione per i registri
    function Descrizione: string;
  end;

// Il file si legge per intero
function ControllaPdf(const NomeFile: string; const Opzioni: TPdfControlloOpzioni): TPdfControlloEsito; overload;
function ControllaPdf(const NomeFile: string): TPdfControlloEsito; overload;
// Il flusso si legge per intero dalla posizione 0; la posizione finale e' quella di partenza
function ControllaPdf(Flusso: TStream; const Opzioni: TPdfControlloOpzioni): TPdfControlloEsito; overload;
function ControllaPdfInMemoria(const Dati: TBytes; const Opzioni: TPdfControlloOpzioni): TPdfControlloEsito;

// SHA-256 in esadecimale minuscolo
function ImprontaSha256Pdf(const Dati: TBytes): string; overload;
function ImprontaSha256Pdf(const NomeFile: string): string; overload;

implementation

uses
  System.IOUtils,
  System.Hash,
  dxPDFDocument;

class function TPdfControlloOpzioni.Predefinite: TPdfControlloOpzioni;
begin
  Result.EstraiTesto := False;
  Result.ConfrontaPagine := False;
  Result.PagineAttese := PagineAttesePdfNonIndicate;
end;

class function TPdfControlloOpzioni.ConPagineAttese(PagineAttese: Integer; EstraiTesto: Boolean): TPdfControlloOpzioni;
begin
  Result.EstraiTesto := EstraiTesto;
  Result.ConfrontaPagine := True;
  Result.PagineAttese := PagineAttese;
end;

function NormalizzaSpazi(const Testo: string): string;
var
  Indice: Integer;
  Carattere: Char;
  UltimoSpazio: Boolean;
begin
  Result := '';
  UltimoSpazio := True;
  for Indice := 1 to Length(Testo) do
  begin
    Carattere := Testo[Indice];
    if (Carattere <= ' ') or (Carattere = #$00A0) then
    begin
      if not UltimoSpazio then
        Result := Result + ' ';
      UltimoSpazio := True;
    end
    else
    begin
      Result := Result + Carattere;
      UltimoSpazio := False;
    end;
  end;
  Result := Result.TrimRight;
end;

function TPdfControlloEsito.Valido: Boolean;
begin
  Result := Apribile and PagineCorrispondono;
end;

function TPdfControlloEsito.TestoContiene(const Frammento: string; IgnoraMaiuscole: Boolean): Boolean;
var
  Cercato: string;
  Disponibile: string;
begin
  if not TestoEstratto then
    Exit(False);
  Cercato := NormalizzaSpazi(Frammento);
  Disponibile := NormalizzaSpazi(Testo);
  if IgnoraMaiuscole then
  begin
    Cercato := Cercato.ToLower;
    Disponibile := Disponibile.ToLower;
  end;
  Result := Disponibile.Contains(Cercato);
end;

function TPdfControlloEsito.Descrizione: string;
begin
  if not Apribile then
    Exit('non apribile: ' + MessaggioErrore);
  Result := Format('%d pagine', [NumeroPagine]);
  if PagineAttesePresenti and not PagineCorrispondono then
    Result := Result + Format(' (attese %d)', [PagineAttese]);
  if Firmato then
    Result := Result + Format(', firmato (%d firme)', [NumeroFirme])
  else
    Result := Result + ', non firmato';
  Result := Result + ', SHA-256 ' + ImprontaSha256;
end;

function ImprontaSha256Pdf(const Dati: TBytes): string;
var
  Calcolo: THashSHA2;
begin
  Calcolo := THashSHA2.Create(SHA256);
  if Length(Dati) > 0 then
    Calcolo.Update(Dati);
  Result := Calcolo.HashAsString.ToLower;
end;

function ImprontaSha256Pdf(const NomeFile: string): string;
begin
  Result := ImprontaSha256Pdf(TFile.ReadAllBytes(NomeFile));
end;

// Compila le informazioni che si ricavano da un documento DevExpress gia' caricato.
// Ogni gruppo ha il suo try/except: un errore nel testo non toglie il numero di
// pagine e un errore nelle firme non toglie il testo.
procedure LeggiDocumento(Documento: TdxPDFDocument; const Opzioni: TPdfControlloOpzioni; var Esito: TPdfControlloEsito);
var
  Pagine: TStringList;
  Indice: Integer;
begin
  Esito.NumeroPagine := Documento.PageCount;

  if Opzioni.EstraiTesto then
  begin
    try
      Pagine := TStringList.Create;
      try
        for Indice := 0 to Esito.NumeroPagine - 1 do
        begin
          Pagine.Add(Documento.PageInfo[Indice].Text);
          Pagine.Add('');
          // Libera il contenuto della pagina letta: serve con i documenti lunghi
          Documento.PageInfo[Indice].Pack;
        end;
        Esito.Testo := Pagine.Text.Trim;
        Esito.TestoEstratto := True;
      finally
        Pagine.Free;
      end;
    except
      on Errore: Exception do
      begin
        Esito.Testo := '';
        Esito.TestoEstratto := False;
        Esito.MessaggioTesto := Errore.Message;
      end;
    end;
  end;

  try
    Esito.NumeroFirme := Documento.SignatureOptions.EmbeddedSignatureCount;
    Esito.Firmato := Documento.SignatureOptions.IsDocumentSigned;
  except
    on Errore: Exception do
    begin
      Esito.NumeroFirme := 0;
      Esito.Firmato := False;
      Esito.MessaggioFirma := Errore.Message;
    end;
  end;
end;

function ControllaPdfInMemoria(const Dati: TBytes; const Opzioni: TPdfControlloOpzioni): TPdfControlloEsito;
var
  Flusso: TBytesStream;
  Documento: TdxPDFDocument;
begin
  Result := Default(TPdfControlloEsito);
  Result.DimensioneByte := Length(Dati);
  Result.PagineAttesePresenti := Opzioni.ConfrontaPagine;
  Result.PagineAttese := Opzioni.PagineAttese;
  Result.PagineCorrispondono := not Opzioni.ConfrontaPagine;
  Result.ImprontaSha256 := ImprontaSha256Pdf(Dati);

  if Length(Dati) = 0 then
  begin
    Result.MessaggioErrore := 'File vuoto';
    Exit;
  end;

  Flusso := TBytesStream.Create(Dati);
  try
    Documento := TdxPDFDocument.Create;
    try
      try
        // Un solo tentativo: senza password e senza finestre, un PDF cifrato non si apre
        Documento.PasswordAttemptsLimit := 1;
        Documento.LoadFromStream(Flusso);
        if Documento.PageCount = 0 then
        begin
          Result.MessaggioErrore := 'Il documento non contiene pagine';
          Exit;
        end;
        Result.Apribile := True;
        LeggiDocumento(Documento, Opzioni, Result);
      except
        on Errore: Exception do
        begin
          // Se l'eccezione e' arrivata dopo il caricamento (fuori da LeggiDocumento) il documento non e' affidabile
          Result.Apribile := False;
          Result.MessaggioErrore := Errore.Message;
          if Result.MessaggioErrore = '' then
            Result.MessaggioErrore := Errore.ClassName;
        end;
      end;
    finally
      Documento.Free;
    end;
  finally
    Flusso.Free;
  end;

  if Result.Apribile and Opzioni.ConfrontaPagine then
  begin
    Result.PagineCorrispondono := Result.NumeroPagine = Opzioni.PagineAttese;
    if not Result.PagineCorrispondono then
      Result.MessaggioErrore := Format('Pagine trovate %d, attese %d', [Result.NumeroPagine, Opzioni.PagineAttese]);
  end;
end;

function ControllaPdf(const NomeFile: string; const Opzioni: TPdfControlloOpzioni): TPdfControlloEsito;
var
  Dati: TBytes;
begin
  if not TFile.Exists(NomeFile) then
  begin
    Result := Default(TPdfControlloEsito);
    Result.PagineAttesePresenti := Opzioni.ConfrontaPagine;
    Result.PagineAttese := Opzioni.PagineAttese;
    Result.PagineCorrispondono := not Opzioni.ConfrontaPagine;
    Result.MessaggioErrore := 'File non trovato: ' + NomeFile;
    Exit;
  end;
  try
    Dati := TFile.ReadAllBytes(NomeFile);
  except
    on Errore: Exception do
    begin
      Result := Default(TPdfControlloEsito);
      Result.PagineAttesePresenti := Opzioni.ConfrontaPagine;
      Result.PagineAttese := Opzioni.PagineAttese;
      Result.PagineCorrispondono := not Opzioni.ConfrontaPagine;
      Result.MessaggioErrore := 'File non leggibile: ' + Errore.Message;
      Exit;
    end;
  end;
  Result := ControllaPdfInMemoria(Dati, Opzioni);
end;

function ControllaPdf(const NomeFile: string): TPdfControlloEsito;
begin
  Result := ControllaPdf(NomeFile, TPdfControlloOpzioni.Predefinite);
end;

function ControllaPdf(Flusso: TStream; const Opzioni: TPdfControlloOpzioni): TPdfControlloEsito;
var
  Dati: TBytes;
  PosizioneIniziale: Int64;
begin
  PosizioneIniziale := Flusso.Position;
  try
    Flusso.Position := 0;
    SetLength(Dati, Flusso.Size);
    if Length(Dati) > 0 then
      Flusso.ReadBuffer(Dati[0], Length(Dati));
  finally
    Flusso.Position := PosizioneIniziale;
  end;
  Result := ControllaPdfInMemoria(Dati, Opzioni);
end;

end.
