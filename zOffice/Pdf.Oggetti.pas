// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-13
// ---------------------------------------------------------------------------
unit Pdf.Oggetti;

// Lettore e scrittore ristretto del formato PDF: oggetti, tabella dei
// riferimenti incrociati (xref) classica, flussi compressi FlateDecode.
// Basta per i PDF di FastReport e di ExpressPrinting; i PDF con xref
// compressa (flussi di oggetti, PDF 1.5+) si leggono solo per scansione
// e i flussi di oggetti non sono gestiti.
//
// Due modi di lettura di TPdfDocumento:
//  - predefinito (Create(Dati)): se la xref non si legge, il documento si
//    ricostruisce cercando gli oggetti nel file (lo usa il correttore PDF/UA,
//    che riscrive comunque un file completo);
//  - rigoroso (Create(Dati, True)): nessuna ricostruzione; xref assente o
//    rotta, documento cifrato, xref in forma di flusso o /XRefStm sollevano
//    EPdfFormato con un messaggio che dice la causa. Serve a chi aggiunge un
//    aggiornamento incrementale (TPdfScrittoreIncrementale): accodare a un
//    file troncato o danneggiato darebbe un PDF che sembra valido ma non lo e'.
//
// TPdfScrittore scrive un file completo; TPdfScrittoreIncrementale lascia
// identici i byte originali e accoda oggetti, xref e trailer con /Prev.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections;

type
  EPdfFormato = class(Exception);

  TPdfTipo = (ptNullo, ptBooleano, ptNumero, ptStringa, ptNome, ptArray, ptDizionario, ptRiferimento, ptFlusso, ptOperatore);

  // Un valore PDF. Una sola classe per tutti i tipi: semplifica la gestione
  // della memoria (i figli sono posseduti dal genitore).
  TPdfValore = class
  private
    FTipo: TPdfTipo;
    FTesto: RawByteString;
    FDati: TBytes;
    FEsadecimale: Boolean;
    FElementi: TObjectList<TPdfValore>;
    FChiavi: TList<RawByteString>;
    FNumero: Integer;
    FGenerazione: Integer;
    FDizionario: TPdfValore;
    function IndiceChiave(const Chiave: RawByteString): Integer;
  public
    constructor Create(Tipo: TPdfTipo);
    destructor Destroy; override;

    class function Nullo: TPdfValore;
    class function Booleano(Valore: Boolean): TPdfValore;
    class function Intero(Valore: Int64): TPdfValore;
    class function Reale(Valore: Double): TPdfValore;
    class function NumeroTesto(const Testo: RawByteString): TPdfValore;
    class function Nome(const Testo: RawByteString): TPdfValore;
    class function Stringa(const Dati: TBytes; Esadecimale: Boolean): TPdfValore;
    class function StringaTesto(const Testo: string): TPdfValore;
    class function Riferimento(Numero, Generazione: Integer): TPdfValore;
    class function NuovoArray: TPdfValore;
    class function NuovoDizionario: TPdfValore;
    class function Flusso(Dizionario: TPdfValore; const Dati: TBytes): TPdfValore;
    class function Operatore(const Testo: RawByteString): TPdfValore;

    function Clona: TPdfValore;
    function ComeNumero: Double;
    function ComeIntero: Integer;
    function ComeTesto: string;
    function EIlNome(const Testo: RawByteString): Boolean;

    procedure Aggiungi(Valore: TPdfValore);
    function Conteggio: Integer;
    function Elemento(Indice: Integer): TPdfValore;

    function Valore(const Chiave: RawByteString): TPdfValore;
    procedure Imposta(const Chiave: RawByteString; Valore: TPdfValore);
    procedure Rimuovi(const Chiave: RawByteString);
    function Chiave(Indice: Integer): RawByteString;

    procedure Scrivi(Uscita: TStream);

    property Tipo: TPdfTipo read FTipo;
    property Testo: RawByteString read FTesto;
    property Dati: TBytes read FDati write FDati;
    property Esadecimale: Boolean read FEsadecimale;
    property Numero: Integer read FNumero;
    property Generazione: Integer read FGenerazione;
    property Dizionario: TPdfValore read FDizionario;
  end;

  // Scompone in valori un intervallo di byte (corpo di un oggetto o flusso di pagina).
  TPdfAnalizzatore = class
  private
    FDati: TBytes;
    FPosizione: Integer;
    FLimite: Integer;
    FRiferimenti: Boolean;
    function LeggiNumeroOParola: TPdfValore;
    function LeggiStringaLetterale: TPdfValore;
    function LeggiStringaEsadecimale: TPdfValore;
    function LeggiNome: TPdfValore;
  public
    constructor Create(const Dati: TBytes; Inizio, Limite: Integer; Riferimenti: Boolean);
    procedure SaltaSpazi;
    function Finito: Boolean;
    function Carattere: Byte;
    function LeggiValore: TPdfValore;
    function LeggiParola: RawByteString;
    property Posizione: Integer read FPosizione write FPosizione;
  end;

  TPdfDocumento = class
  private
    FDati: TBytes;
    FPosizioni: TDictionary<Integer, Integer>;
    FFini: TDictionary<Integer, Integer>;
    FGenerazioni: TDictionary<Integer, Integer>;
    FOggetti: TObjectDictionary<Integer, TPdfValore>;
    FTrailer: TPdfValore;
    FIntestazione: RawByteString;
    FRigoroso: Boolean;
    FPosizioneXref: Integer;
    procedure LeggiTabelle;
    procedure LeggiTabelleRigorose;
    procedure RicostruisciPerScansione;
    function LeggiOggetto(Numero: Integer): TPdfValore;
  public
    // Modo predefinito: una xref illeggibile fa ricostruire il documento per scansione
    constructor Create(const Dati: TBytes); overload;
    // Rigoroso = True: nessuna ricostruzione, EPdfFormato se il file non e'
    // gestito o e' danneggiato (vedi il commento in testa alla unit)
    constructor Create(const Dati: TBytes; Rigoroso: Boolean); overload;
    destructor Destroy; override;
    function Oggetto(Numero: Integer): TPdfValore;
    function Risolvi(Valore: TPdfValore): TPdfValore;
    function DatiFlusso(Flusso: TPdfValore): TBytes;
    function Grezzo(Numero: Integer): TBytes;
    function Generazione(Numero: Integer): Integer;
    function Numeri: TArray<Integer>;
    function MassimoNumero: Integer;
    // Trailer della sezione xref piu' recente
    property Trailer: TPdfValore read FTrailer;
    property Intestazione: RawByteString read FIntestazione;
    // Byte del file letto
    property Dati: TBytes read FDati;
    property Rigoroso: Boolean read FRigoroso;
    // Posizione della sezione xref piu' recente (valore di startxref);
    // -1 se il documento e' stato ricostruito per scansione
    property PosizioneXref: Integer read FPosizioneXref;
  end;

  TPdfScrittore = class
  private
    FUscita: TMemoryStream;
    FPosizioni: TDictionary<Integer, Int64>;
    FGenerazioni: TDictionary<Integer, Integer>;
  public
    constructor Create(const Intestazione: RawByteString);
    destructor Destroy; override;
    procedure ScriviOggetto(Numero: Integer; Valore: TPdfValore);
    procedure ScriviGrezzo(Numero, Generazione: Integer; const Grezzo: TBytes);
    procedure Concludi(Trailer: TPdfValore);
    function Risultato: TBytes;
  end;

  // Aggiornamento incrementale di un documento letto con TPdfDocumento: i
  // byte originali restano identici; in coda si accodano gli oggetti scritti
  // (nuovi o sostitutivi), una sezione xref con le sole loro voci, in
  // sottosezioni di numeri consecutivi, e un trailer con /Size, /Root, /Info
  // e /ID (questi due se presenti) e /Prev verso la sezione precedente.
  // Il risultato e' deterministico: stessi oggetti, stessi byte.
  TPdfScrittoreIncrementale = class
  private
    FUscita: TMemoryStream;
    FPosizioni: TDictionary<Integer, Int64>;
    FGenerazioni: TDictionary<Integer, Integer>;
    FTrailer: TPdfValore;
    FPosizioneXrefPrecedente: Integer;
    FProssimoNumero: Integer;
    FDimensionePrecedente: Integer;
    FConcluso: Boolean;
  public
    // Il documento serve solo qui: se ne copiano i byte e il trailer. Deve
    // avere una xref letta davvero (non ricostruita per scansione) e non
    // essere cifrato, altrimenti EPdfFormato.
    constructor Create(Documento: TPdfDocumento);
    destructor Destroy; override;
    // Primo numero di oggetto non ancora usato ne' dal documento ne' da questo scrittore
    function NuovoNumero: Integer;
    // Scrive un oggetto; con il numero di un oggetto esistente lo sostituisce
    procedure ScriviOggetto(Numero, Generazione: Integer; Valore: TPdfValore);
    // Scrive la sezione xref e il trailer; dopo non si scrivono altri oggetti
    procedure Concludi;
    // Il file intero: byte originali piu' l'aggiornamento (dopo Concludi)
    function Risultato: TBytes;
  end;

function Comprimi(const Dati: TBytes): TBytes;
function Decomprimi(const Dati: TBytes): TBytes;
procedure ScriviTesto(Uscita: TStream; const Testo: RawByteString);
function NumeroPdf(Valore: Double): RawByteString;

implementation

uses
  System.ZLib,
  System.Math;

const
  CifreEsadecimali: array[0..15] of AnsiChar = '0123456789ABCDEF';

function EUnoSpazio(Valore: Byte): Boolean; inline;
begin
  result := Valore in [0, 9, 10, 12, 13, 32];
end;

function EUnDelimitatore(Valore: Byte): Boolean; inline;
begin
  result := Valore in [Ord('('), Ord(')'), Ord('<'), Ord('>'), Ord('['), Ord(']'), Ord('{'), Ord('}'), Ord('/'), Ord('%')];
end;

function ValoreEsadecimale(Valore: Byte): Integer;
begin
  case Valore of
    Ord('0')..Ord('9'): result := Valore - Ord('0');
    Ord('a')..Ord('f'): result := Valore - Ord('a') + 10;
    Ord('A')..Ord('F'): result := Valore - Ord('A') + 10;
  else
    result := -1;
  end;
end;

procedure ScriviTesto(Uscita: TStream; const Testo: RawByteString);
begin
  if Testo <> '' then
    Uscita.WriteBuffer(Testo[1], Length(Testo));
end;

function NumeroPdf(Valore: Double): RawByteString;
begin
  if Abs(Valore - Round(Valore)) < 0.000001 then
    result := RawByteString(IntToStr(Round(Valore)))
  else
    result := RawByteString(FormatFloat('0.######', Valore, TFormatSettings.Invariant));
end;

function Comprimi(const Dati: TBytes): TBytes;
var
  Ingresso: TBytesStream;
  Uscita: TBytesStream;
begin
  Ingresso := TBytesStream.Create(Dati);
  Uscita := TBytesStream.Create;
  try
    ZCompressStream(Ingresso, Uscita, zcDefault);
    result := Copy(Uscita.Bytes, 0, Uscita.Size);
  finally
    Uscita.Free;
    Ingresso.Free;
  end;
end;

function Decomprimi(const Dati: TBytes): TBytes;
var
  Ingresso: TBytesStream;
  Uscita: TBytesStream;
begin
  Ingresso := TBytesStream.Create(Dati);
  Uscita := TBytesStream.Create;
  try
    ZDecompressStream(Ingresso, Uscita);
    result := Copy(Uscita.Bytes, 0, Uscita.Size);
  finally
    Uscita.Free;
    Ingresso.Free;
  end;
end;

// TPdfValore

constructor TPdfValore.Create(Tipo: TPdfTipo);
begin
  inherited Create;
  FTipo := Tipo;
  if Tipo in [ptArray, ptDizionario] then
    FElementi := TObjectList<TPdfValore>.Create(True);
  if Tipo = ptDizionario then
    FChiavi := TList<RawByteString>.Create;
end;

destructor TPdfValore.Destroy;
begin
  FElementi.Free;
  FChiavi.Free;
  FDizionario.Free;
  inherited;
end;

class function TPdfValore.Nullo: TPdfValore;
begin
  result := TPdfValore.Create(ptNullo);
end;

class function TPdfValore.Booleano(Valore: Boolean): TPdfValore;
begin
  result := TPdfValore.Create(ptBooleano);
  if Valore then
    result.FTesto := 'true'
  else
    result.FTesto := 'false';
end;

class function TPdfValore.Intero(Valore: Int64): TPdfValore;
begin
  result := TPdfValore.Create(ptNumero);
  result.FTesto := RawByteString(IntToStr(Valore));
end;

class function TPdfValore.Reale(Valore: Double): TPdfValore;
begin
  result := TPdfValore.Create(ptNumero);
  result.FTesto := NumeroPdf(Valore);
end;

class function TPdfValore.NumeroTesto(const Testo: RawByteString): TPdfValore;
begin
  result := TPdfValore.Create(ptNumero);
  result.FTesto := Testo;
end;

class function TPdfValore.Nome(const Testo: RawByteString): TPdfValore;
begin
  result := TPdfValore.Create(ptNome);
  result.FTesto := Testo;
end;

class function TPdfValore.Stringa(const Dati: TBytes; Esadecimale: Boolean): TPdfValore;
begin
  result := TPdfValore.Create(ptStringa);
  result.FDati := Dati;
  result.FEsadecimale := Esadecimale;
end;

class function TPdfValore.StringaTesto(const Testo: string): TPdfValore;
var
  Ascii: Boolean;
  Indice: Integer;
  Dati: TBytes;
begin
  Ascii := True;
  for Indice := 1 to Length(Testo) do
    if (Ord(Testo[Indice]) > 126) or (Ord(Testo[Indice]) < 32) then
    begin
      Ascii := False;
      Break;
    end;
  if Ascii then
    Dati := TEncoding.ASCII.GetBytes(Testo)
  else
    Dati := [$FE, $FF] + TEncoding.BigEndianUnicode.GetBytes(Testo);
  result := Stringa(Dati, True);
end;

class function TPdfValore.Riferimento(Numero, Generazione: Integer): TPdfValore;
begin
  result := TPdfValore.Create(ptRiferimento);
  result.FNumero := Numero;
  result.FGenerazione := Generazione;
end;

class function TPdfValore.NuovoArray: TPdfValore;
begin
  result := TPdfValore.Create(ptArray);
end;

class function TPdfValore.NuovoDizionario: TPdfValore;
begin
  result := TPdfValore.Create(ptDizionario);
end;

class function TPdfValore.Flusso(Dizionario: TPdfValore; const Dati: TBytes): TPdfValore;
begin
  result := TPdfValore.Create(ptFlusso);
  result.FDizionario := Dizionario;
  result.FDati := Dati;
end;

class function TPdfValore.Operatore(const Testo: RawByteString): TPdfValore;
begin
  result := TPdfValore.Create(ptOperatore);
  result.FTesto := Testo;
end;

function TPdfValore.Clona: TPdfValore;
var
  Indice: Integer;
begin
  result := TPdfValore.Create(FTipo);
  result.FTesto := FTesto;
  result.FDati := Copy(FDati);
  result.FEsadecimale := FEsadecimale;
  result.FNumero := FNumero;
  result.FGenerazione := FGenerazione;
  if Assigned(FElementi) then
    for Indice := 0 to FElementi.Count - 1 do
      result.FElementi.Add(FElementi[Indice].Clona);
  if Assigned(FChiavi) then
    result.FChiavi.AddRange(FChiavi);
  if Assigned(FDizionario) then
    result.FDizionario := FDizionario.Clona;
end;

function TPdfValore.ComeNumero: Double;
begin
  if (FTipo <> ptNumero) or not TryStrToFloat(string(FTesto), result, TFormatSettings.Invariant) then
    result := 0;
end;

function TPdfValore.ComeIntero: Integer;
begin
  result := Round(ComeNumero);
end;

function TPdfValore.ComeTesto: string;
var
  Indice: Integer;
begin
  result := '';
  if FTipo = ptNome then
    exit(string(FTesto));
  if FTipo <> ptStringa then
    exit;
  if (Length(FDati) >= 2) and (FDati[0] = $FE) and (FDati[1] = $FF) then
    result := TEncoding.BigEndianUnicode.GetString(FDati, 2, Length(FDati) - 2)
  else
  begin
    SetLength(result, Length(FDati));
    for Indice := 0 to High(FDati) do
      result[Indice + 1] := Char(FDati[Indice]);
  end;
end;

function TPdfValore.EIlNome(const Testo: RawByteString): Boolean;
begin
  result := (FTipo = ptNome) and (FTesto = Testo);
end;

procedure TPdfValore.Aggiungi(Valore: TPdfValore);
begin
  FElementi.Add(Valore);
end;

function TPdfValore.Conteggio: Integer;
begin
  if Assigned(FElementi) then
    result := FElementi.Count
  else
    result := 0;
end;

function TPdfValore.Elemento(Indice: Integer): TPdfValore;
begin
  result := FElementi[Indice];
end;

function TPdfValore.IndiceChiave(const Chiave: RawByteString): Integer;
var
  Indice: Integer;
begin
  result := -1;
  if not Assigned(FChiavi) then
    exit;
  for Indice := 0 to FChiavi.Count - 1 do
    if FChiavi[Indice] = Chiave then
      exit(Indice);
end;

function TPdfValore.Valore(const Chiave: RawByteString): TPdfValore;
var
  Indice: Integer;
begin
  if FTipo = ptFlusso then
    exit(FDizionario.Valore(Chiave));
  Indice := IndiceChiave(Chiave);
  if Indice < 0 then
    result := nil
  else
    result := FElementi[Indice];
end;

procedure TPdfValore.Imposta(const Chiave: RawByteString; Valore: TPdfValore);
var
  Indice: Integer;
begin
  if FTipo = ptFlusso then
  begin
    FDizionario.Imposta(Chiave, Valore);
    exit;
  end;
  Indice := IndiceChiave(Chiave);
  if Indice < 0 then
  begin
    FChiavi.Add(Chiave);
    FElementi.Add(Valore);
  end
  else
    FElementi[Indice] := Valore;
end;

procedure TPdfValore.Rimuovi(const Chiave: RawByteString);
var
  Indice: Integer;
begin
  if FTipo = ptFlusso then
  begin
    FDizionario.Rimuovi(Chiave);
    exit;
  end;
  Indice := IndiceChiave(Chiave);
  if Indice >= 0 then
  begin
    FChiavi.Delete(Indice);
    FElementi.Delete(Indice);
  end;
end;

function TPdfValore.Chiave(Indice: Integer): RawByteString;
begin
  result := FChiavi[Indice];
end;

procedure TPdfValore.Scrivi(Uscita: TStream);
var
  Indice: Integer;
  Esadecimale: RawByteString;
begin
  case FTipo of
    ptNullo:
      ScriviTesto(Uscita, 'null');
    ptBooleano, ptNumero, ptOperatore:
      ScriviTesto(Uscita, FTesto);
    ptNome:
      ScriviTesto(Uscita, '/' + FTesto);
    ptStringa:
      begin
        SetLength(Esadecimale, Length(FDati) * 2);
        for Indice := 0 to High(FDati) do
        begin
          Esadecimale[Indice * 2 + 1] := CifreEsadecimali[FDati[Indice] shr 4];
          Esadecimale[Indice * 2 + 2] := CifreEsadecimali[FDati[Indice] and 15];
        end;
        ScriviTesto(Uscita, '<' + Esadecimale + '>');
      end;
    ptRiferimento:
      ScriviTesto(Uscita, RawByteString(Format('%d %d R', [FNumero, FGenerazione])));
    ptArray:
      begin
        ScriviTesto(Uscita, '[');
        for Indice := 0 to FElementi.Count - 1 do
        begin
          if Indice > 0 then
            ScriviTesto(Uscita, ' ');
          FElementi[Indice].Scrivi(Uscita);
        end;
        ScriviTesto(Uscita, ']');
      end;
    ptDizionario:
      begin
        ScriviTesto(Uscita, '<<');
        for Indice := 0 to FChiavi.Count - 1 do
        begin
          ScriviTesto(Uscita, '/' + FChiavi[Indice] + ' ');
          FElementi[Indice].Scrivi(Uscita);
          ScriviTesto(Uscita, #10);
        end;
        ScriviTesto(Uscita, '>>');
      end;
    ptFlusso:
      begin
        ScriviTesto(Uscita, '<<');
        for Indice := 0 to FDizionario.FChiavi.Count - 1 do
          if FDizionario.FChiavi[Indice] <> 'Length' then
          begin
            ScriviTesto(Uscita, '/' + FDizionario.FChiavi[Indice] + ' ');
            FDizionario.FElementi[Indice].Scrivi(Uscita);
            ScriviTesto(Uscita, #10);
          end;
        ScriviTesto(Uscita, RawByteString(Format('/Length %d>>'#10'stream'#13#10, [Length(FDati)])));
        if Length(FDati) > 0 then
          Uscita.WriteBuffer(FDati[0], Length(FDati));
        ScriviTesto(Uscita, #13#10'endstream');
      end;
  end;
end;

// TPdfAnalizzatore

constructor TPdfAnalizzatore.Create(const Dati: TBytes; Inizio, Limite: Integer; Riferimenti: Boolean);
begin
  inherited Create;
  FDati := Dati;
  FPosizione := Inizio;
  FLimite := Min(Limite, Length(Dati));
  FRiferimenti := Riferimenti;
end;

function TPdfAnalizzatore.Finito: Boolean;
begin
  result := FPosizione >= FLimite;
end;

function TPdfAnalizzatore.Carattere: Byte;
begin
  if FPosizione < FLimite then
    result := FDati[FPosizione]
  else
    result := 0;
end;

procedure TPdfAnalizzatore.SaltaSpazi;
begin
  while FPosizione < FLimite do
  begin
    if EUnoSpazio(FDati[FPosizione]) then
      Inc(FPosizione)
    else if FDati[FPosizione] = Ord('%') then
    begin
      while (FPosizione < FLimite) and not (FDati[FPosizione] in [10, 13]) do
        Inc(FPosizione);
    end
    else
      Break;
  end;
end;

function TPdfAnalizzatore.LeggiParola: RawByteString;
var
  Inizio: Integer;
begin
  SaltaSpazi;
  Inizio := FPosizione;
  while (FPosizione < FLimite) and not EUnoSpazio(FDati[FPosizione]) and not EUnDelimitatore(FDati[FPosizione]) do
    Inc(FPosizione);
  // A fine dati la parola e' vuota: senza il controllo, con il controllo
  // degli intervalli attivo ($R+), @FDati[Inizio] fuori dall'array solleverebbe
  // ERangeError (succedeva nella ricostruzione per scansione, sulla riga di startxref)
  if FPosizione > Inizio then
    SetString(result, PAnsiChar(@FDati[Inizio]), FPosizione - Inizio)
  else
    result := '';
end;

function TPdfAnalizzatore.LeggiNome: TPdfValore;
var
  Inizio: Integer;
  Testo: RawByteString;
begin
  Inc(FPosizione);
  Inizio := FPosizione;
  while (FPosizione < FLimite) and not EUnoSpazio(FDati[FPosizione]) and not EUnDelimitatore(FDati[FPosizione]) do
    Inc(FPosizione);
  if FPosizione > Inizio then
    SetString(Testo, PAnsiChar(@FDati[Inizio]), FPosizione - Inizio)
  else
    Testo := '';
  result := TPdfValore.Nome(Testo);
end;

function TPdfAnalizzatore.LeggiStringaLetterale: TPdfValore;
var
  Livello: Integer;
  Uscita: TBytes;
  Lunghezza: Integer;
  Valore: Byte;
  Ottale: Integer;
  Cifre: Integer;

  procedure Accoda(Byte: Byte);
  begin
    if Lunghezza >= Length(Uscita) then
      SetLength(Uscita, Length(Uscita) * 2 + 16);
    Uscita[Lunghezza] := Byte;
    Inc(Lunghezza);
  end;

begin
  Inc(FPosizione);
  Livello := 1;
  Lunghezza := 0;
  SetLength(Uscita, 64);
  while FPosizione < FLimite do
  begin
    Valore := FDati[FPosizione];
    Inc(FPosizione);
    if Valore = Ord('\') then
    begin
      if FPosizione >= FLimite then
        Break;
      Valore := FDati[FPosizione];
      Inc(FPosizione);
      case Valore of
        Ord('n'): Accoda(10);
        Ord('r'): Accoda(13);
        Ord('t'): Accoda(9);
        Ord('b'): Accoda(8);
        Ord('f'): Accoda(12);
        Ord('0')..Ord('7'):
          begin
            Ottale := Valore - Ord('0');
            Cifre := 1;
            while (Cifre < 3) and (FPosizione < FLimite) and (FDati[FPosizione] in [Ord('0')..Ord('7')]) do
            begin
              Ottale := Ottale * 8 + FDati[FPosizione] - Ord('0');
              Inc(FPosizione);
              Inc(Cifre);
            end;
            Accoda(Ottale and $FF);
          end;
        13:
          if (FPosizione < FLimite) and (FDati[FPosizione] = 10) then
            Inc(FPosizione);
        10:
          ;
      else
        Accoda(Valore);
      end;
    end
    else if Valore = Ord('(') then
    begin
      Inc(Livello);
      Accoda(Valore);
    end
    else if Valore = Ord(')') then
    begin
      Dec(Livello);
      if Livello = 0 then
        Break;
      Accoda(Valore);
    end
    else
      Accoda(Valore);
  end;
  SetLength(Uscita, Lunghezza);
  result := TPdfValore.Stringa(Uscita, False);
end;

function TPdfAnalizzatore.LeggiStringaEsadecimale: TPdfValore;
var
  Uscita: TBytes;
  Lunghezza: Integer;
  Cifra: Integer;
  Prima: Integer;
begin
  Inc(FPosizione);
  SetLength(Uscita, 64);
  Lunghezza := 0;
  Prima := -1;
  while FPosizione < FLimite do
  begin
    if FDati[FPosizione] = Ord('>') then
    begin
      Inc(FPosizione);
      Break;
    end;
    Cifra := ValoreEsadecimale(FDati[FPosizione]);
    Inc(FPosizione);
    if Cifra < 0 then
      Continue;
    if Prima < 0 then
      Prima := Cifra
    else
    begin
      if Lunghezza >= Length(Uscita) then
        SetLength(Uscita, Length(Uscita) * 2);
      Uscita[Lunghezza] := Prima * 16 + Cifra;
      Inc(Lunghezza);
      Prima := -1;
    end;
  end;
  if Prima >= 0 then
  begin
    if Lunghezza >= Length(Uscita) then
      SetLength(Uscita, Length(Uscita) + 1);
    Uscita[Lunghezza] := Prima * 16;
    Inc(Lunghezza);
  end;
  SetLength(Uscita, Lunghezza);
  result := TPdfValore.Stringa(Uscita, True);
end;

function TPdfAnalizzatore.LeggiNumeroOParola: TPdfValore;
var
  Parola: RawByteString;
  Salvata: Integer;
  Seconda: RawByteString;
  Numero: Integer;
  Generazione: Integer;
begin
  Parola := LeggiParola;
  if Parola = '' then
  begin
    // carattere non riconosciuto: lo si salta per non entrare in un ciclo infinito
    Inc(FPosizione);
    exit(TPdfValore.Operatore(''));
  end;
  if Parola[1] in ['0'..'9', '+', '-', '.'] then
  begin
    result := TPdfValore.NumeroTesto(Parola);
    if FRiferimenti and TryStrToInt(string(Parola), Numero) then
    begin
      Salvata := FPosizione;
      SaltaSpazi;
      if (FPosizione < FLimite) and (FDati[FPosizione] in [Ord('0')..Ord('9')]) then
      begin
        Seconda := LeggiParola;
        SaltaSpazi;
        if TryStrToInt(string(Seconda), Generazione) and (FPosizione < FLimite) and (FDati[FPosizione] = Ord('R'))
          and ((FPosizione + 1 >= FLimite) or EUnoSpazio(FDati[FPosizione + 1]) or EUnDelimitatore(FDati[FPosizione + 1])) then
        begin
          Inc(FPosizione);
          result.Free;
          exit(TPdfValore.Riferimento(Numero, Generazione));
        end;
      end;
      FPosizione := Salvata;
    end;
  end
  else if Parola = 'true' then
    result := TPdfValore.Booleano(True)
  else if Parola = 'false' then
    result := TPdfValore.Booleano(False)
  else if Parola = 'null' then
    result := TPdfValore.Nullo
  else
    result := TPdfValore.Operatore(Parola);
end;

function TPdfAnalizzatore.LeggiValore: TPdfValore;
var
  Chiave: TPdfValore;
begin
  SaltaSpazi;
  if FPosizione >= FLimite then
    exit(nil);
  case FDati[FPosizione] of
    Ord('/'):
      result := LeggiNome;
    Ord('('):
      result := LeggiStringaLetterale;
    Ord('<'):
      if (FPosizione + 1 < FLimite) and (FDati[FPosizione + 1] = Ord('<')) then
      begin
        Inc(FPosizione, 2);
        result := TPdfValore.NuovoDizionario;
        try
          while True do
          begin
            SaltaSpazi;
            if FPosizione >= FLimite then
              raise EPdfFormato.Create('dizionario non chiuso');
            if (FDati[FPosizione] = Ord('>')) and (FPosizione + 1 < FLimite) and (FDati[FPosizione + 1] = Ord('>')) then
            begin
              Inc(FPosizione, 2);
              Break;
            end;
            Chiave := LeggiValore;
            try
              if (Chiave = nil) or (Chiave.Tipo <> ptNome) then
                raise EPdfFormato.Create('chiave di dizionario non valida');
              result.Imposta(Chiave.Testo, LeggiValore);
            finally
              Chiave.Free;
            end;
          end;
        except
          result.Free;
          raise;
        end;
      end
      else
        result := LeggiStringaEsadecimale;
    Ord('['):
      begin
        Inc(FPosizione);
        result := TPdfValore.NuovoArray;
        try
          while True do
          begin
            SaltaSpazi;
            if FPosizione >= FLimite then
              raise EPdfFormato.Create('array non chiuso');
            if FDati[FPosizione] = Ord(']') then
            begin
              Inc(FPosizione);
              Break;
            end;
            result.Aggiungi(LeggiValore);
          end;
        except
          result.Free;
          raise;
        end;
      end;
    Ord(']'), Ord('>'), Ord(')'), Ord('{'), Ord('}'):
      begin
        Inc(FPosizione);
        result := TPdfValore.Operatore('');
      end;
  else
    result := LeggiNumeroOParola;
  end;
end;

// TPdfDocumento

constructor TPdfDocumento.Create(const Dati: TBytes);
begin
  Create(Dati, False);
end;

constructor TPdfDocumento.Create(const Dati: TBytes; Rigoroso: Boolean);
var
  Fine: Integer;
begin
  inherited Create;
  FDati := Dati;
  FRigoroso := Rigoroso;
  FPosizioneXref := -1;
  FPosizioni := TDictionary<Integer, Integer>.Create;
  FFini := TDictionary<Integer, Integer>.Create;
  FGenerazioni := TDictionary<Integer, Integer>.Create;
  FOggetti := TObjectDictionary<Integer, TPdfValore>.Create([doOwnsValues]);
  if (Length(Dati) < 8) or (Dati[0] <> Ord('%')) or (Dati[1] <> Ord('P')) then
    raise EPdfFormato.Create('il file non e'' un PDF');
  Fine := 0;
  while (Fine < Length(Dati)) and not (Dati[Fine] in [10, 13]) do
    Inc(Fine);
  SetString(FIntestazione, PAnsiChar(@Dati[0]), Fine);
  if Rigoroso then
    LeggiTabelleRigorose
  else
    try
      LeggiTabelle;
    except
      on EPdfFormato do
        RicostruisciPerScansione;
    end;
  if not Assigned(FTrailer) or (FTrailer.Valore('Root') = nil) then
    raise EPdfFormato.Create('trailer senza /Root');
end;

destructor TPdfDocumento.Destroy;
begin
  FOggetti.Free;
  FGenerazioni.Free;
  FFini.Free;
  FPosizioni.Free;
  FTrailer.Free;
  inherited;
end;

function CercaIndietro(const Dati: TBytes; const Testo: RawByteString): Integer;
var
  Indice: Integer;
  Confronto: Integer;
  Uguale: Boolean;
begin
  for Indice := Length(Dati) - Length(Testo) downto 0 do
  begin
    Uguale := True;
    for Confronto := 1 to Length(Testo) do
      if Dati[Indice + Confronto - 1] <> Ord(Testo[Confronto]) then
      begin
        Uguale := False;
        Break;
      end;
    if Uguale then
      exit(Indice);
  end;
  result := -1;
end;

function CercaAvanti(const Dati: TBytes; const Testo: RawByteString; Da: Integer): Integer;
var
  Indice: Integer;
  Confronto: Integer;
  Uguale: Boolean;
begin
  for Indice := Da to Length(Dati) - Length(Testo) do
  begin
    Uguale := True;
    for Confronto := 1 to Length(Testo) do
      if Dati[Indice + Confronto - 1] <> Ord(Testo[Confronto]) then
      begin
        Uguale := False;
        Break;
      end;
    if Uguale then
      exit(Indice);
  end;
  result := -1;
end;

procedure TPdfDocumento.LeggiTabelle;
var
  Analizzatore: TPdfAnalizzatore;
  Posizione: Integer;
  Parola: RawByteString;
  Primo, Quanti, Indice: Integer;
  Scostamento, Generazione: Integer;
  Tipo: RawByteString;
  TrailerSezione: TPdfValore;
  Visitate: TList<Integer>;
  Valore: TPdfValore;
begin
  Posizione := CercaIndietro(FDati, 'startxref');
  if Posizione < 0 then
    raise EPdfFormato.Create('startxref assente');
  Analizzatore := TPdfAnalizzatore.Create(FDati, Posizione + 9, Length(FDati), False);
  Visitate := TList<Integer>.Create;
  try
    if not TryStrToInt(string(Analizzatore.LeggiParola), Posizione) then
      raise EPdfFormato.Create('startxref non valido');
    // Se la lettura fallisce, RicostruisciPerScansione la riporta a -1
    FPosizioneXref := Posizione;
    while (Posizione > 0) and not Visitate.Contains(Posizione) do
    begin
      Visitate.Add(Posizione);
      Analizzatore.Posizione := Posizione;
      if Analizzatore.LeggiParola <> 'xref' then
        raise EPdfFormato.Create('xref compressa non gestita');
      while True do
      begin
        Parola := Analizzatore.LeggiParola;
        if Parola = 'trailer' then
          Break;
        Primo := StrToInt(string(Parola));
        Quanti := StrToInt(string(Analizzatore.LeggiParola));
        for Indice := 0 to Quanti - 1 do
        begin
          Scostamento := StrToInt(string(Analizzatore.LeggiParola));
          Generazione := StrToInt(string(Analizzatore.LeggiParola));
          Tipo := Analizzatore.LeggiParola;
          if (Tipo = 'n') and not FPosizioni.ContainsKey(Primo + Indice) and (Scostamento > 0) then
          begin
            FPosizioni.Add(Primo + Indice, Scostamento);
            FGenerazioni.AddOrSetValue(Primo + Indice, Generazione);
          end;
        end;
      end;
      Analizzatore.FRiferimenti := True;
      TrailerSezione := Analizzatore.LeggiValore;
      Analizzatore.FRiferimenti := False;
      if (TrailerSezione = nil) or (TrailerSezione.Tipo <> ptDizionario) then
        raise EPdfFormato.Create('trailer non valido');
      if TrailerSezione.Valore('XRefStm') <> nil then
      begin
        TrailerSezione.Free;
        raise EPdfFormato.Create('xref ibrida non gestita');
      end;
      Valore := TrailerSezione.Valore('Prev');
      if Valore <> nil then
        Posizione := Valore.ComeIntero
      else
        Posizione := 0;
      if FTrailer = nil then
        FTrailer := TrailerSezione
      else
        TrailerSezione.Free;
    end;
  finally
    Visitate.Free;
    Analizzatore.Free;
  end;
end;

// Lettura delle sezioni xref nel modo rigoroso: stessa catena /Prev di
// LeggiTabelle, ma ogni anomalia e' un errore con la sua causa e non si
// ricostruisce nulla. Una voce libera ("f") di una sezione recente nasconde
// la voce dello stesso numero delle sezioni precedenti (oggetto cancellato).
procedure TPdfDocumento.LeggiTabelleRigorose;
const
  // startxref deve stare in fondo al file: uno piu' indietro e' di una
  // versione precedente e vuol dire che il file e' troncato
  CodaControllata = 4096;
var
  Analizzatore: TPdfAnalizzatore;
  Posizione: Integer;
  Inizio: Integer;
  Parola: RawByteString;
  Primo, Quanti, Indice: Integer;
  Scostamento, Generazione: Integer;
  Numero: Integer;
  Tipo: RawByteString;
  TrailerSezione: TPdfValore;
  Valore: TPdfValore;
  Visitate: TList<Integer>;
  Lette: TDictionary<Integer, Boolean>;
  EFlusso: Boolean;
begin
  Posizione := CercaIndietro(FDati, 'startxref');
  if (Posizione < 0) or (Posizione < Length(FDati) - CodaControllata) then
    raise EPdfFormato.Create('startxref non trovato in fondo al file: PDF troncato o danneggiato');
  Analizzatore := TPdfAnalizzatore.Create(FDati, Posizione + 9, Length(FDati), False);
  Visitate := TList<Integer>.Create;
  Lette := TDictionary<Integer, Boolean>.Create;
  try
    try
      if not TryStrToInt(string(Analizzatore.LeggiParola), Posizione) then
        raise EPdfFormato.Create('valore di startxref mancante o non numerico: PDF troncato o danneggiato');
      if (Posizione <= 0) or (Posizione >= Length(FDati)) then
        raise EPdfFormato.CreateFmt('startxref punta fuori dal file (%d, file di %d byte): PDF troncato o danneggiato',
          [Posizione, Length(FDati)]);
      FPosizioneXref := Posizione;
      while Posizione >= 0 do
      begin
        if (Posizione = 0) or (Posizione >= Length(FDati)) then
          raise EPdfFormato.CreateFmt('/Prev punta fuori dal file (%d): PDF danneggiato', [Posizione]);
        if Visitate.Contains(Posizione) then
          raise EPdfFormato.Create('catena /Prev circolare fra le sezioni xref: PDF danneggiato');
        Visitate.Add(Posizione);
        Analizzatore.FRiferimenti := False;
        Analizzatore.Posizione := Posizione;
        Parola := Analizzatore.LeggiParola;
        if Parola <> 'xref' then
        begin
          // Si distingue la xref in forma di flusso (PDF 1.5+) da un offset sbagliato
          EFlusso := False;
          if TryStrToInt(string(Parola), Numero) then
            try
              Analizzatore.LeggiParola;
              if Analizzatore.LeggiParola = 'obj' then
              begin
                Analizzatore.FRiferimenti := True;
                Valore := Analizzatore.LeggiValore;
                try
                  EFlusso := (Valore <> nil) and (Valore.Tipo = ptDizionario) and (Valore.Valore('Type') <> nil)
                    and Valore.Valore('Type').EIlNome('XRef');
                finally
                  Valore.Free;
                end;
              end;
            except
              on Exception do
                EFlusso := False;
            end;
          if EFlusso then
            raise EPdfFormato.Create('tabella dei riferimenti in forma di flusso (/Type /XRef, PDF 1.5+): formato non gestito');
          raise EPdfFormato.CreateFmt('all''offset %d non c''e'' una tabella dei riferimenti: startxref o /Prev non valido, ' +
            'PDF troncato o danneggiato', [Posizione]);
        end;

        while True do
        begin
          Inizio := Analizzatore.Posizione;
          Parola := Analizzatore.LeggiParola;
          if Parola = 'trailer' then
            Break;
          if not TryStrToInt(string(Parola), Primo) or not TryStrToInt(string(Analizzatore.LeggiParola), Quanti)
            or (Primo < 0) or (Quanti < 0) or (Quanti > Length(FDati) div 18) then
            raise EPdfFormato.CreateFmt('sottosezione xref non valida all''offset %d: PDF troncato o danneggiato', [Inizio]);
          for Indice := 0 to Quanti - 1 do
          begin
            Inizio := Analizzatore.Posizione;
            if not TryStrToInt(string(Analizzatore.LeggiParola), Scostamento)
              or not TryStrToInt(string(Analizzatore.LeggiParola), Generazione) then
              raise EPdfFormato.CreateFmt('voce xref non valida all''offset %d: PDF troncato o danneggiato', [Inizio]);
            Tipo := Analizzatore.LeggiParola;
            if (Tipo <> 'n') and (Tipo <> 'f') then
              raise EPdfFormato.CreateFmt('voce xref non valida all''offset %d: PDF troncato o danneggiato', [Inizio]);
            Numero := Primo + Indice;
            // La sezione piu' recente si legge per prima e vince sulle precedenti
            if Lette.ContainsKey(Numero) then
              Continue;
            Lette.Add(Numero, True);
            if Tipo = 'n' then
            begin
              if (Scostamento <= 0) or (Scostamento >= Length(FDati)) then
                raise EPdfFormato.CreateFmt('posizione dell''oggetto %d fuori dal file (%d): PDF troncato o danneggiato',
                  [Numero, Scostamento]);
              FPosizioni.AddOrSetValue(Numero, Scostamento);
              FGenerazioni.AddOrSetValue(Numero, Generazione);
            end;
          end;
        end;

        Analizzatore.FRiferimenti := True;
        TrailerSezione := Analizzatore.LeggiValore;
        try
          if (TrailerSezione = nil) or (TrailerSezione.Tipo <> ptDizionario) then
            raise EPdfFormato.CreateFmt('trailer non valido dopo la xref all''offset %d', [Posizione]);
          if TrailerSezione.Valore('Encrypt') <> nil then
            raise EPdfFormato.Create('documento cifrato (/Encrypt): formato non gestito');
          if TrailerSezione.Valore('XRefStm') <> nil then
            raise EPdfFormato.Create('file ibrido con /XRefStm (flussi di oggetti, PDF 1.5+): formato non gestito');
          Valore := TrailerSezione.Valore('Prev');
          if Valore = nil then
            Posizione := -1
          else if Valore.Tipo <> ptNumero then
            raise EPdfFormato.Create('/Prev del trailer non valido: PDF danneggiato')
          else
            Posizione := Valore.ComeIntero;
          if FTrailer = nil then
          begin
            FTrailer := TrailerSezione;
            TrailerSezione := nil;
          end;
        finally
          TrailerSezione.Free;
        end;
      end;
    except
      on EPdfFormato do
        raise;
      on Errore: Exception do
        raise EPdfFormato.CreateFmt('tabella dei riferimenti illeggibile: %s', [Errore.Message]);
    end;
  finally
    Lette.Free;
    Visitate.Free;
    Analizzatore.Free;
  end;
  Valore := FTrailer.Valore('Root');
  if (Valore = nil) or (Valore.Tipo <> ptRiferimento) then
    raise EPdfFormato.Create('trailer senza /Root');
  Valore := FTrailer.Valore('Size');
  if (Valore = nil) or (Valore.Tipo <> ptNumero) then
    raise EPdfFormato.Create('trailer senza /Size');
end;

procedure TPdfDocumento.RicostruisciPerScansione;
var
  Indice: Integer;
  Inizio: Integer;
  Numero, Generazione: Integer;
  Analizzatore: TPdfAnalizzatore;
  PosizioneTrailer: Integer;
begin
  FPosizioni.Clear;
  FGenerazioni.Clear;
  FreeAndNil(FTrailer);
  FPosizioneXref := -1;
  Analizzatore := TPdfAnalizzatore.Create(FDati, 0, Length(FDati), True);
  try
    Indice := 0;
    while Indice < Length(FDati) do
    begin
      if ((Indice = 0) or (FDati[Indice - 1] in [10, 13])) and (FDati[Indice] in [Ord('0')..Ord('9')]) then
      begin
        Inizio := Indice;
        Analizzatore.Posizione := Indice;
        if TryStrToInt(string(Analizzatore.LeggiParola), Numero)
          and TryStrToInt(string(Analizzatore.LeggiParola), Generazione)
          and (Analizzatore.LeggiParola = 'obj') then
        begin
          FPosizioni.AddOrSetValue(Numero, Inizio);
          FGenerazioni.AddOrSetValue(Numero, Generazione);
          Indice := Analizzatore.Posizione;
          Continue;
        end;
      end;
      Inc(Indice);
    end;
    PosizioneTrailer := CercaIndietro(FDati, 'trailer');
    if PosizioneTrailer < 0 then
      raise EPdfFormato.Create('trailer assente (xref compressa non gestita)');
    Analizzatore.Posizione := PosizioneTrailer + 7;
    FTrailer := Analizzatore.LeggiValore;
  finally
    Analizzatore.Free;
  end;
end;

function TPdfDocumento.LeggiOggetto(Numero: Integer): TPdfValore;
var
  Analizzatore: TPdfAnalizzatore;
  Posizione: Integer;
  Valore: TPdfValore;
  Lunghezza: Integer;
  ValoreLunghezza: TPdfValore;
  Inizio, FineDati: Integer;
  Dati: TBytes;
  NumeroLetto: RawByteString;
begin
  result := nil;
  if not FPosizioni.TryGetValue(Numero, Posizione) then
    exit;
  Analizzatore := TPdfAnalizzatore.Create(FDati, Posizione, Length(FDati), True);
  try
    NumeroLetto := Analizzatore.LeggiParola;
    Analizzatore.LeggiParola;
    if Analizzatore.LeggiParola <> 'obj' then
      raise EPdfFormato.CreateFmt('oggetto %d non trovato alla posizione %d', [Numero, Posizione]);
    if FRigoroso and (NumeroLetto <> RawByteString(IntToStr(Numero))) then
      raise EPdfFormato.CreateFmt('alla posizione %d non inizia l''oggetto %d: tabella dei riferimenti non valida',
        [Posizione, Numero]);
    Valore := Analizzatore.LeggiValore;
    Analizzatore.SaltaSpazi;
    Posizione := Analizzatore.Posizione;
    if (Valore <> nil) and (Valore.Tipo = ptDizionario) and (Analizzatore.LeggiParola = 'stream') then
    begin
      Inizio := Analizzatore.Posizione;
      if (Inizio < Length(FDati)) and (FDati[Inizio] = 13) then
        Inc(Inizio);
      if (Inizio < Length(FDati)) and (FDati[Inizio] = 10) then
        Inc(Inizio);
      Lunghezza := -1;
      ValoreLunghezza := Valore.Valore('Length');
      if ValoreLunghezza <> nil then
      begin
        if ValoreLunghezza.Tipo = ptRiferimento then
        begin
          ValoreLunghezza := Oggetto(ValoreLunghezza.Numero);
          if ValoreLunghezza <> nil then
            Lunghezza := ValoreLunghezza.ComeIntero;
        end
        else
          Lunghezza := ValoreLunghezza.ComeIntero;
      end;
      FineDati := -1;
      if (Lunghezza >= 0) and (Inizio + Lunghezza <= Length(FDati)) then
      begin
        Analizzatore.Posizione := Inizio + Lunghezza;
        if Analizzatore.LeggiParola = 'endstream' then
          FineDati := Inizio + Lunghezza;
      end;
      if FineDati < 0 then
      begin
        // lunghezza dichiarata errata: si cerca la parola endstream
        FineDati := CercaAvanti(FDati, 'endstream', Inizio);
        if FineDati < 0 then
          raise EPdfFormato.CreateFmt('flusso %d senza endstream', [Numero]);
        Analizzatore.Posizione := FineDati + 9;
        if (FineDati > Inizio) and (FDati[FineDati - 1] = 10) then
          Dec(FineDati);
        if (FineDati > Inizio) and (FDati[FineDati - 1] = 13) then
          Dec(FineDati);
      end;
      Dati := Copy(FDati, Inizio, FineDati - Inizio);
      Valore := TPdfValore.Flusso(Valore, Dati);
    end
    else
      Analizzatore.Posizione := Posizione;
    if Analizzatore.LeggiParola = 'endobj' then
      FFini.AddOrSetValue(Numero, Analizzatore.Posizione)
    else if FRigoroso then
    begin
      // Nel modo rigoroso un oggetto non chiuso e' un file danneggiato
      Valore.Free;
      raise EPdfFormato.CreateFmt('oggetto %d senza endobj: PDF troncato o danneggiato', [Numero]);
    end
    else
      FFini.AddOrSetValue(Numero, -1);
    result := Valore;
  finally
    Analizzatore.Free;
  end;
end;

function TPdfDocumento.Oggetto(Numero: Integer): TPdfValore;
begin
  if not FOggetti.TryGetValue(Numero, result) then
  begin
    result := LeggiOggetto(Numero);
    if result <> nil then
      FOggetti.Add(Numero, result);
  end;
end;

function TPdfDocumento.Risolvi(Valore: TPdfValore): TPdfValore;
begin
  result := Valore;
  if (Valore <> nil) and (Valore.Tipo = ptRiferimento) then
    result := Oggetto(Valore.Numero);
end;

function TPdfDocumento.DatiFlusso(Flusso: TPdfValore): TBytes;
var
  Filtro: TPdfValore;
  Nome: RawByteString;
begin
  result := Flusso.Dati;
  Filtro := Risolvi(Flusso.Valore('Filter'));
  if Filtro = nil then
    exit;
  if Filtro.Tipo = ptArray then
  begin
    if Filtro.Conteggio = 0 then
      exit;
    if Filtro.Conteggio > 1 then
      raise EPdfFormato.Create('filtri multipli non gestiti');
    Filtro := Filtro.Elemento(0);
  end;
  Nome := Filtro.Testo;
  if Nome = 'FlateDecode' then
  begin
    if Flusso.Valore('DecodeParms') <> nil then
      raise EPdfFormato.Create('FlateDecode con predittore non gestito');
    result := Decomprimi(Flusso.Dati);
  end
  else
    raise EPdfFormato.CreateFmt('filtro %s non gestito', [string(Nome)]);
end;

function TPdfDocumento.Grezzo(Numero: Integer): TBytes;
var
  Inizio, Fine: Integer;
begin
  Oggetto(Numero);
  if not FPosizioni.TryGetValue(Numero, Inizio) or not FFini.TryGetValue(Numero, Fine) or (Fine < 0) then
    raise EPdfFormato.CreateFmt('oggetto %d non copiabile', [Numero]);
  result := Copy(FDati, Inizio, Fine - Inizio);
end;

function TPdfDocumento.Generazione(Numero: Integer): Integer;
begin
  if not FGenerazioni.TryGetValue(Numero, result) then
    result := 0;
end;

function TPdfDocumento.Numeri: TArray<Integer>;
begin
  result := FPosizioni.Keys.ToArray;
  TArray.Sort<Integer>(result);
end;

function TPdfDocumento.MassimoNumero: Integer;
var
  Numero: Integer;
begin
  result := 0;
  for Numero in FPosizioni.Keys do
    if Numero > result then
      result := Numero;
  if (FTrailer <> nil) and (FTrailer.Valore('Size') <> nil) then
    result := Max(result, FTrailer.Valore('Size').ComeIntero - 1);
end;

// TPdfScrittore

constructor TPdfScrittore.Create(const Intestazione: RawByteString);
begin
  inherited Create;
  FUscita := TMemoryStream.Create;
  FPosizioni := TDictionary<Integer, Int64>.Create;
  FGenerazioni := TDictionary<Integer, Integer>.Create;
  ScriviTesto(FUscita, Intestazione + #13#10'%'#$E2#$E3#$CF#$D3#13#10);
end;

destructor TPdfScrittore.Destroy;
begin
  FGenerazioni.Free;
  FPosizioni.Free;
  FUscita.Free;
  inherited;
end;

procedure TPdfScrittore.ScriviOggetto(Numero: Integer; Valore: TPdfValore);
begin
  FPosizioni.AddOrSetValue(Numero, FUscita.Position);
  FGenerazioni.AddOrSetValue(Numero, 0);
  ScriviTesto(FUscita, RawByteString(Format('%d 0 obj'#10, [Numero])));
  Valore.Scrivi(FUscita);
  ScriviTesto(FUscita, #10'endobj'#10);
end;

procedure TPdfScrittore.ScriviGrezzo(Numero, Generazione: Integer; const Grezzo: TBytes);
begin
  FPosizioni.AddOrSetValue(Numero, FUscita.Position);
  FGenerazioni.AddOrSetValue(Numero, Generazione);
  if Length(Grezzo) > 0 then
    FUscita.WriteBuffer(Grezzo[0], Length(Grezzo));
  ScriviTesto(FUscita, #10);
end;

procedure TPdfScrittore.Concludi(Trailer: TPdfValore);
var
  PosizioneXref: Int64;
  Massimo: Integer;
  Numero: Integer;
  Posizione: Int64;
  Generazione: Integer;
begin
  PosizioneXref := FUscita.Position;
  Massimo := 0;
  for Numero in FPosizioni.Keys do
    if Numero > Massimo then
      Massimo := Numero;
  ScriviTesto(FUscita, RawByteString(Format('xref'#10'0 %d'#10, [Massimo + 1])));
  ScriviTesto(FUscita, '0000000000 65535 f'#13#10);
  for Numero := 1 to Massimo do
    if FPosizioni.TryGetValue(Numero, Posizione) then
    begin
      Generazione := FGenerazioni[Numero];
      ScriviTesto(FUscita, RawByteString(Format('%.10d %.5d n'#13#10, [Posizione, Generazione])));
    end
    else
      ScriviTesto(FUscita, '0000000000 65535 f'#13#10);
  Trailer.Imposta('Size', TPdfValore.Intero(Massimo + 1));
  ScriviTesto(FUscita, 'trailer'#10);
  Trailer.Scrivi(FUscita);
  ScriviTesto(FUscita, RawByteString(Format(#10'startxref'#10'%d'#10'%%%%EOF'#10, [PosizioneXref])));
end;

function TPdfScrittore.Risultato: TBytes;
begin
  SetLength(result, FUscita.Size);
  if FUscita.Size > 0 then
    Move(FUscita.Memory^, result[0], FUscita.Size);
end;

// TPdfScrittoreIncrementale

constructor TPdfScrittoreIncrementale.Create(Documento: TPdfDocumento);
var
  Chiave: RawByteString;
  Valore: TPdfValore;
begin
  inherited Create;
  FUscita := TMemoryStream.Create;
  FPosizioni := TDictionary<Integer, Int64>.Create;
  FGenerazioni := TDictionary<Integer, Integer>.Create;
  FTrailer := TPdfValore.NuovoDizionario;
  if Documento = nil then
    raise EPdfFormato.Create('aggiornamento incrementale senza documento');
  // /Prev deve puntare a una xref vera: su un documento ricostruito per
  // scansione l'aggiornamento rimanderebbe a una tabella illeggibile
  if Documento.PosizioneXref <= 0 then
    raise EPdfFormato.Create('aggiornamento incrementale impossibile: la tabella dei riferimenti del documento non e'' leggibile');
  if Documento.Trailer.Valore('Encrypt') <> nil then
    raise EPdfFormato.Create('aggiornamento incrementale impossibile: documento cifrato (/Encrypt)');
  FPosizioneXrefPrecedente := Documento.PosizioneXref;
  FProssimoNumero := Documento.MassimoNumero + 1;
  FDimensionePrecedente := 0;
  if Documento.Trailer.Valore('Size') <> nil then
    FDimensionePrecedente := Documento.Trailer.Valore('Size').ComeIntero;
  // /Size si scrive per primo e si aggiorna in Concludi; del trailer
  // precedente restano /Root, /Info e /ID; /Prev si aggiunge in coda
  FTrailer.Imposta('Size', TPdfValore.Intero(0));
  for Chiave in TArray<RawByteString>.Create('Root', 'Info', 'ID') do
  begin
    Valore := Documento.Trailer.Valore(Chiave);
    if Valore <> nil then
      FTrailer.Imposta(Chiave, Valore.Clona);
  end;
  if Length(Documento.Dati) > 0 then
  begin
    FUscita.WriteBuffer(Documento.Dati[0], Length(Documento.Dati));
    // Il primo oggetto accodato deve cominciare su una riga nuova
    if not (Documento.Dati[High(Documento.Dati)] in [10, 13]) then
      ScriviTesto(FUscita, #13#10);
  end;
end;

destructor TPdfScrittoreIncrementale.Destroy;
begin
  FTrailer.Free;
  FGenerazioni.Free;
  FPosizioni.Free;
  FUscita.Free;
  inherited;
end;

function TPdfScrittoreIncrementale.NuovoNumero: Integer;
begin
  while FPosizioni.ContainsKey(FProssimoNumero) do
    Inc(FProssimoNumero);
  result := FProssimoNumero;
  Inc(FProssimoNumero);
end;

procedure TPdfScrittoreIncrementale.ScriviOggetto(Numero, Generazione: Integer; Valore: TPdfValore);
begin
  if FConcluso then
    raise EPdfFormato.Create('aggiornamento incrementale gia'' concluso');
  if (Numero <= 0) or (Generazione < 0) or (Generazione > 65535) then
    raise EPdfFormato.CreateFmt('numero di oggetto non valido: %d %d', [Numero, Generazione]);
  if FPosizioni.ContainsKey(Numero) then
    raise EPdfFormato.CreateFmt('oggetto %d gia'' scritto in questo aggiornamento', [Numero]);
  FPosizioni.Add(Numero, FUscita.Position);
  FGenerazioni.Add(Numero, Generazione);
  ScriviTesto(FUscita, RawByteString(Format('%d %d obj'#13#10, [Numero, Generazione])));
  Valore.Scrivi(FUscita);
  ScriviTesto(FUscita, #13#10'endobj'#13#10);
end;

procedure TPdfScrittoreIncrementale.Concludi;
var
  Numeri: TArray<Integer>;
  Indice: Integer;
  Fine: Integer;
  Posizione: Integer;
  PosizioneXref: Int64;
  Dimensione: Integer;
begin
  if FConcluso then
    raise EPdfFormato.Create('aggiornamento incrementale gia'' concluso');
  if FPosizioni.Count = 0 then
    raise EPdfFormato.Create('aggiornamento incrementale senza oggetti');
  FConcluso := True;
  Numeri := FPosizioni.Keys.ToArray;
  TArray.Sort<Integer>(Numeri);

  // Solo le voci nuove o sostituite, in sottosezioni di numeri consecutivi.
  // Ogni voce e' di 20 byte: 10 cifre, spazio, 5 cifre, spazio, "n", CR LF.
  PosizioneXref := FUscita.Position;
  ScriviTesto(FUscita, 'xref'#13#10);
  Indice := 0;
  while Indice <= High(Numeri) do
  begin
    Fine := Indice;
    while (Fine < High(Numeri)) and (Numeri[Fine + 1] = Numeri[Fine] + 1) do
      Inc(Fine);
    ScriviTesto(FUscita, RawByteString(Format('%d %d'#13#10, [Numeri[Indice], Fine - Indice + 1])));
    for Posizione := Indice to Fine do
      ScriviTesto(FUscita, RawByteString(Format('%.10d %.5d n'#13#10,
        [FPosizioni[Numeri[Posizione]], FGenerazioni[Numeri[Posizione]]])));
    Indice := Fine + 1;
  end;

  Dimensione := Max(FDimensionePrecedente, Max(FProssimoNumero, Numeri[High(Numeri)] + 1));
  FTrailer.Imposta('Size', TPdfValore.Intero(Dimensione));
  FTrailer.Imposta('Prev', TPdfValore.Intero(FPosizioneXrefPrecedente));
  ScriviTesto(FUscita, 'trailer'#13#10);
  FTrailer.Scrivi(FUscita);
  ScriviTesto(FUscita, RawByteString(Format(#13#10'startxref'#13#10'%d'#13#10'%%%%EOF'#13#10, [PosizioneXref])));
end;

function TPdfScrittoreIncrementale.Risultato: TBytes;
begin
  if not FConcluso then
    raise EPdfFormato.Create('aggiornamento incrementale non concluso: manca Concludi');
  SetLength(result, FUscita.Size);
  if FUscita.Size > 0 then
    Move(FUscita.Memory^, result[0], FUscita.Size);
end;

end.
