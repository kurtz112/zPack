// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-01
// ---------------------------------------------------------------------------
unit Pdf.FontIncorporato;

// Sottoinsieme di un font TrueType da incorporare in un PDF come font semplice.
//
// Serve al timbro di protocollo (Pdf.Timbro): un PDF/A vuole tutti i caratteri incorporati, e l'Helvetica standard
// non lo e'. Del font (Arial, letto da Windows con GetFontData) si tengono solo i glifi dei codici usati dal testo,
// piu' quelli da cui dipendono i glifi composti (lettere accentate). Il risultato e' un font TrueType di pochi
// kilobyte con:
//  - i glifi rinumerati da 0 (il glifo 0 e' .notdef);
//  - una sola tabella cmap (1,0) di formato 0: il codice del carattere e' direttamente il numero del glifo, come
//    vuole un font simbolico senza /Encoding (PDF/A-1, regola 6.3.7);
//  - le sole tabelle necessarie a un lettore PDF: cmap, glyf, head, hhea, hmtx, loca, maxp. Senza istruzioni di
//    hinting (fpgm, prep, cvt): i lettori PDF non le usano.
//
// Il risultato e' deterministico: stessi codici, stessi byte (l'etichetta ABCDEF+ del nome e' un'impronta dei codici).
//
// La parte che legge il font di Windows e' separata dalla costruzione del sottoinsieme, che lavora su tabelle in
// memoria e si prova con qualunque font.

interface

uses
  System.SysUtils;

type
  EPdfFontIncorporato = class(Exception);

  // Le tabelle di un font TrueType, come byte
  TTabelleTrueType = record
    Head: TBytes;
    Hhea: TBytes;
    Maxp: TBytes;
    Loca: TBytes;
    Glyf: TBytes;
    Hmtx: TBytes;
    Cmap: TBytes;
    // facoltativa: da li' si legge l'altezza delle maiuscole
    Os2: TBytes;
  end;

  TPdfSottoinsiemeFont = record
    // Nome base con l'etichetta del sottoinsieme, per esempio ABCDEF+ArialMT
    NomeBase: string;
    // Il font TrueType incorporato (da mettere in /FontFile2)
    Programma: TBytes;
    PrimoCodice: Integer;
    UltimoCodice: Integer;
    // Una larghezza in millesimi di em per ogni codice da PrimoCodice a UltimoCodice (0 = codice non usato)
    Larghezze: TArray<Integer>;
    // Unicode di ogni codice da 0 a 255 (0 = non usato), per la mappa ToUnicode
    Unicode: TArray<Integer>;
    Ascendente: Integer;
    Discendente: Integer;
    AltezzaMaiuscole: Integer;
    // xMin, yMin, xMax, yMax in millesimi di em
    CasellaFont: array[0..3] of Integer;
  end;

// Costruisce il sottoinsieme dai codici WinAnsi (cp1252) indicati. NomePostScript e' il nome senza etichetta.
function CreaSottoinsiemeTrueType(const Tabelle: TTabelleTrueType; const NomePostScript: string; const CodiciWinAnsi: TBytes): TPdfSottoinsiemeFont;

// Legge da Windows le tabelle del font della famiglia indicata (per esempio Arial). EPdfFontIncorporato se manca.
function LeggiTabelleDaWindows(const Famiglia: string): TTabelleTrueType;

// Il sottoinsieme di Arial per i codici indicati; le tabelle di Arial si leggono una volta sola per processo.
function SottoinsiemeArial(const CodiciWinAnsi: TBytes): TPdfSottoinsiemeFont;

// Mappa ToUnicode (CMap in testo) del sottoinsieme
function MappaToUnicode(const Sottoinsieme: TPdfSottoinsiemeFont): string;

implementation

uses
  System.Classes,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.SyncObjs,
  Winapi.Windows;

// ---------------------------------------------------------------------------
// Lettura e scrittura di numeri big endian
// ---------------------------------------------------------------------------

function Leggi16(const Dati: TBytes; Posizione: Integer): Word;
begin
  if (Posizione < 0) or (Posizione + 2 > Length(Dati)) then
    raise EPdfFontIncorporato.Create('Tabella TrueType troncata');
  Result := (Dati[Posizione] shl 8) or Dati[Posizione + 1];
end;

function LeggiConSegno16(const Dati: TBytes; Posizione: Integer): Integer;
begin
  Result := Leggi16(Dati, Posizione);
  if Result > 32767 then
    Result := Result - 65536;
end;

function Leggi32(const Dati: TBytes; Posizione: Integer): Cardinal;
begin
  if (Posizione < 0) or (Posizione + 4 > Length(Dati)) then
    raise EPdfFontIncorporato.Create('Tabella TrueType troncata');
  Result := (Cardinal(Dati[Posizione]) shl 24) or (Cardinal(Dati[Posizione + 1]) shl 16) or (Cardinal(Dati[Posizione + 2]) shl 8) or Dati[Posizione + 3];
end;

procedure Scrivi16(var Dati: TBytes; Posizione: Integer; Valore: Cardinal);
begin
  Dati[Posizione] := (Valore shr 8) and $FF;
  Dati[Posizione + 1] := Valore and $FF;
end;

procedure Scrivi32(var Dati: TBytes; Posizione: Integer; Valore: Cardinal);
begin
  Dati[Posizione] := (Valore shr 24) and $FF;
  Dati[Posizione + 1] := (Valore shr 16) and $FF;
  Dati[Posizione + 2] := (Valore shr 8) and $FF;
  Dati[Posizione + 3] := Valore and $FF;
end;

function SommaDiControllo(const Dati: TBytes): Cardinal;
var
  Indice: Integer;
  Parola: Cardinal;
  Byte0, Byte1, Byte2, Byte3: Cardinal;
begin
  Result := 0;
  Indice := 0;
  while Indice < Length(Dati) do
  begin
    Byte0 := Dati[Indice];
    if Indice + 1 < Length(Dati) then Byte1 := Dati[Indice + 1] else Byte1 := 0;
    if Indice + 2 < Length(Dati) then Byte2 := Dati[Indice + 2] else Byte2 := 0;
    if Indice + 3 < Length(Dati) then Byte3 := Dati[Indice + 3] else Byte3 := 0;
    Parola := (Byte0 shl 24) or (Byte1 shl 16) or (Byte2 shl 8) or Byte3;
    Result := Result + Parola;
    Inc(Indice, 4);
  end;
end;

// ---------------------------------------------------------------------------
// Codici WinAnsi e Unicode
// ---------------------------------------------------------------------------

// Unicode del codice cp1252; 0 se il codice non e' assegnato
function UnicodeDelCodice(Codice: Byte): Integer;
const
  Alti: array[128..159] of Word = (
    $20AC, 0, $201A, $0192, $201E, $2026, $2020, $2021, $02C6, $2030, $0160, $2039, $0152, 0, $017D, 0,
    0, $2018, $2019, $201C, $201D, $2022, $2013, $2014, $02DC, $2122, $0161, $203A, $0153, 0, $017E, $0178);
begin
  if Codice < 128 then
    Result := Codice
  else if Codice <= 159 then
    Result := Alti[Codice]
  else
    Result := Codice;
end;

// ---------------------------------------------------------------------------
// Tabella cmap di formato 4 (Unicode BMP)
// ---------------------------------------------------------------------------

// Numero del glifo per un carattere Unicode, 0 se il font non lo ha
function GlifoPerUnicode(const Cmap: TBytes; Unicode: Word): Word;
var
  Tabelle: Integer;
  Indice: Integer;
  Piattaforma: Word;
  Codifica: Word;
  Inizio: Integer;
  NumeroSegmenti: Integer;
  Segmento: Integer;
  FineCodice: Word;
  InizioCodice: Word;
  Delta: Word;
  ScostamentoIntervallo: Word;
  PosizioneGlifo: Integer;
  Glifo: Word;
begin
  Result := 0;
  Tabelle := Leggi16(Cmap, 2);
  Inizio := -1;
  for Indice := 0 to Tabelle - 1 do
  begin
    Piattaforma := Leggi16(Cmap, 4 + Indice * 8);
    Codifica := Leggi16(Cmap, 6 + Indice * 8);
    if (Piattaforma = 3) and (Codifica = 1) then
    begin
      Inizio := Integer(Leggi32(Cmap, 8 + Indice * 8));
      Break;
    end;
  end;
  if Inizio < 0 then
    raise EPdfFontIncorporato.Create('Il font non ha la tabella cmap Unicode (3,1)');
  if Leggi16(Cmap, Inizio) <> 4 then
    raise EPdfFontIncorporato.Create('La tabella cmap Unicode del font non e'' di formato 4');

  NumeroSegmenti := Leggi16(Cmap, Inizio + 6) div 2;
  for Segmento := 0 to NumeroSegmenti - 1 do
  begin
    FineCodice := Leggi16(Cmap, Inizio + 14 + Segmento * 2);
    if Unicode > FineCodice then
      Continue;
    InizioCodice := Leggi16(Cmap, Inizio + 16 + NumeroSegmenti * 2 + Segmento * 2);
    if Unicode < InizioCodice then
      Exit;
    Delta := Leggi16(Cmap, Inizio + 16 + NumeroSegmenti * 4 + Segmento * 2);
    ScostamentoIntervallo := Leggi16(Cmap, Inizio + 16 + NumeroSegmenti * 6 + Segmento * 2);
    if ScostamentoIntervallo = 0 then
      Result := Word(Unicode + Delta)
    else
    begin
      PosizioneGlifo := Inizio + 16 + NumeroSegmenti * 6 + Segmento * 2 + ScostamentoIntervallo + (Unicode - InizioCodice) * 2;
      Glifo := Leggi16(Cmap, PosizioneGlifo);
      if Glifo = 0 then
        Result := 0
      else
        Result := Word(Glifo + Delta);
    end;
    Exit;
  end;
end;

// ---------------------------------------------------------------------------
// Glifi
// ---------------------------------------------------------------------------

type
  TLettoreGlifi = class
  private
    FLoca: TBytes;
    FGlyf: TBytes;
    FFormatoLungo: Boolean;
    FNumeroGlifi: Integer;
  public
    constructor Create(const Tabelle: TTabelleTrueType);
    // Byte del glifo (vuoto per i glifi senza contorno)
    function Glifo(Numero: Word): TBytes;
    property NumeroGlifi: Integer read FNumeroGlifi;
  end;

constructor TLettoreGlifi.Create(const Tabelle: TTabelleTrueType);
begin
  inherited Create;
  FLoca := Tabelle.Loca;
  FGlyf := Tabelle.Glyf;
  FFormatoLungo := LeggiConSegno16(Tabelle.Head, 50) <> 0;
  FNumeroGlifi := Leggi16(Tabelle.Maxp, 4);
end;

function TLettoreGlifi.Glifo(Numero: Word): TBytes;
var
  Da: Cardinal;
  A: Cardinal;
begin
  if Numero >= FNumeroGlifi then
    raise EPdfFontIncorporato.CreateFmt('Glifo %d fuori dal font', [Numero]);
  if FFormatoLungo then
  begin
    Da := Leggi32(FLoca, Numero * 4);
    A := Leggi32(FLoca, Numero * 4 + 4);
  end
  else
  begin
    Da := Cardinal(Leggi16(FLoca, Numero * 2)) * 2;
    A := Cardinal(Leggi16(FLoca, Numero * 2 + 2)) * 2;
  end;
  if (A < Da) or (A > Cardinal(Length(FGlyf))) then
    raise EPdfFontIncorporato.CreateFmt('Glifo %d con indice non valido', [Numero]);
  SetLength(Result, A - Da);
  if A > Da then
    Move(FGlyf[Da], Result[0], A - Da);
end;

const
  CompostoArgomentiParole = $0001;
  CompostoAltriComponenti = $0020;
  CompostoScala = $0008;
  CompostoScalaXY = $0040;
  CompostoMatrice = $0080;

// Aggiunge a Insieme i glifi da cui dipende un glifo composto (anche a cascata)
procedure AggiungiComponenti(Lettore: TLettoreGlifi; Numero: Word; Insieme: TDictionary<Word, Boolean>; Profondita: Integer);
var
  Dati: TBytes;
  Posizione: Integer;
  Opzioni: Word;
  Componente: Word;
begin
  if Profondita > 16 then
    raise EPdfFontIncorporato.Create('Glifi composti troppo annidati');
  if Insieme.ContainsKey(Numero) then
    Exit;
  Insieme.Add(Numero, True);
  Dati := Lettore.Glifo(Numero);
  if (Length(Dati) < 10) or (LeggiConSegno16(Dati, 0) >= 0) then
    Exit;
  Posizione := 10;
  repeat
    Opzioni := Leggi16(Dati, Posizione);
    Componente := Leggi16(Dati, Posizione + 2);
    AggiungiComponenti(Lettore, Componente, Insieme, Profondita + 1);
    Inc(Posizione, 4);
    if Opzioni and CompostoArgomentiParole <> 0 then
      Inc(Posizione, 4)
    else
      Inc(Posizione, 2);
    if Opzioni and CompostoScala <> 0 then
      Inc(Posizione, 2)
    else if Opzioni and CompostoScalaXY <> 0 then
      Inc(Posizione, 4)
    else if Opzioni and CompostoMatrice <> 0 then
      Inc(Posizione, 8);
  until Opzioni and CompostoAltriComponenti = 0;
end;

// Riscrive i numeri dei componenti di un glifo composto con la nuova numerazione
procedure RinumeraComponenti(var Dati: TBytes; Nuovi: TDictionary<Word, Word>);
var
  Posizione: Integer;
  Opzioni: Word;
  Componente: Word;
begin
  if (Length(Dati) < 10) or (LeggiConSegno16(Dati, 0) >= 0) then
    Exit;
  Posizione := 10;
  repeat
    Opzioni := Leggi16(Dati, Posizione);
    Componente := Leggi16(Dati, Posizione + 2);
    Scrivi16(Dati, Posizione + 2, Nuovi[Componente]);
    Inc(Posizione, 4);
    if Opzioni and CompostoArgomentiParole <> 0 then
      Inc(Posizione, 4)
    else
      Inc(Posizione, 2);
    if Opzioni and CompostoScala <> 0 then
      Inc(Posizione, 2)
    else if Opzioni and CompostoScalaXY <> 0 then
      Inc(Posizione, 4)
    else if Opzioni and CompostoMatrice <> 0 then
      Inc(Posizione, 8);
  until Opzioni and CompostoAltriComponenti = 0;
end;

// ---------------------------------------------------------------------------
// Costruzione del sottoinsieme
// ---------------------------------------------------------------------------

function EtichettaSottoinsieme(const Codici: TBytes): string;
var
  Impronta: Cardinal;
  Codice: Byte;
  Indice: Integer;
begin
  // FNV-1a sui codici, poi sei lettere maiuscole
  Impronta := 2166136261;
  for Codice in Codici do
    Impronta := (Impronta xor Codice) * 16777619;
  Result := '';
  for Indice := 1 to 6 do
  begin
    Result := Result + Char(Ord('A') + Impronta mod 26);
    Impronta := Impronta div 26;
  end;
end;

type
  TTabellaDaScrivere = record
    Tag: AnsiString;
    Dati: TBytes;
  end;

function CostruisciFile(var Tabelle: TArray<TTabellaDaScrivere>): TBytes;
var
  Indice: Integer;
  Numero: Integer;
  Scostamento: Integer;
  Lunghezza: Integer;
  PotenzaDi2: Integer;
  Cicli: Integer;
  Direttorio: Integer;
  PosizioneHead: Integer;
  Somma: Cardinal;
  Riempita: Integer;
begin
  Numero := Length(Tabelle);
  // l'ordine delle tabelle e' quello dei tag, in ordine alfabetico
  TArray.Sort<TTabellaDaScrivere>(Tabelle, TComparer<TTabellaDaScrivere>.Construct(
    function(const A, B: TTabellaDaScrivere): Integer
    begin
      Result := CompareStr(string(A.Tag), string(B.Tag));
    end));

  Scostamento := 12 + 16 * Numero;
  Lunghezza := Scostamento;
  for Indice := 0 to Numero - 1 do
    Inc(Lunghezza, (Length(Tabelle[Indice].Dati) + 3) and not 3);
  SetLength(Result, Lunghezza);
  FillChar(Result[0], Lunghezza, 0);

  PotenzaDi2 := 1;
  Cicli := 0;
  while PotenzaDi2 * 2 <= Numero do
  begin
    PotenzaDi2 := PotenzaDi2 * 2;
    Inc(Cicli);
  end;
  Scrivi32(Result, 0, $00010000);
  Scrivi16(Result, 4, Numero);
  Scrivi16(Result, 6, PotenzaDi2 * 16);
  Scrivi16(Result, 8, Cicli);
  Scrivi16(Result, 10, Numero * 16 - PotenzaDi2 * 16);

  PosizioneHead := -1;
  Direttorio := 12;
  for Indice := 0 to Numero - 1 do
  begin
    Riempita := (Length(Tabelle[Indice].Dati) + 3) and not 3;
    Move(Tabelle[Indice].Tag[1], Result[Direttorio], 4);
    Scrivi32(Result, Direttorio + 4, SommaDiControllo(Tabelle[Indice].Dati));
    Scrivi32(Result, Direttorio + 8, Scostamento);
    Scrivi32(Result, Direttorio + 12, Length(Tabelle[Indice].Dati));
    if Length(Tabelle[Indice].Dati) > 0 then
      Move(Tabelle[Indice].Dati[0], Result[Scostamento], Length(Tabelle[Indice].Dati));
    if Tabelle[Indice].Tag = 'head' then
      PosizioneHead := Scostamento;
    Inc(Scostamento, Riempita);
    Inc(Direttorio, 16);
  end;

  // checkSumAdjustment: la somma di tutto il file deve valere $B1B0AFBA
  if PosizioneHead >= 0 then
  begin
    Somma := SommaDiControllo(Result);
    Scrivi32(Result, PosizioneHead + 8, $B1B0AFBA - Somma);
  end;
end;

function CreaSottoinsiemeTrueType(const Tabelle: TTabelleTrueType; const NomePostScript: string; const CodiciWinAnsi: TBytes): TPdfSottoinsiemeFont;
var
  Lettore: TLettoreGlifi;
  Necessari: TDictionary<Word, Boolean>;
  GlifiPerCodice: array[0..255] of Word;
  Usato: array[0..255] of Boolean;
  Ordinati: TArray<Word>;
  Nuovi: TDictionary<Word, Word>;
  Codice: Byte;
  Indice: Integer;
  UnitaPerEm: Integer;
  NumeroMetriche: Integer;
  NumeroNuovi: Integer;
  Glyf: TBytes;
  Loca: TBytes;
  Hmtx: TBytes;
  Hhea: TBytes;
  Maxp: TBytes;
  Head: TBytes;
  Cmap: TBytes;
  Dati: TBytes;
  Chiave: Word;
  Offset: Integer;
  Avanzamento: Integer;
  Lato: Integer;
  Elenco: TArray<TTabellaDaScrivere>;
  PrimoUsato: Integer;
  UltimoUsato: Integer;

  function Scala(Valore: Integer): Integer;
  begin
    // arrotondamento al piu' vicino, simmetrico per i negativi
    if Valore >= 0 then
      Result := (Valore * 1000 + UnitaPerEm div 2) div UnitaPerEm
    else
      Result := -((-Valore * 1000 + UnitaPerEm div 2) div UnitaPerEm);
  end;

  function AvanzamentoDelGlifo(Numero: Word): Integer;
  begin
    if Numero < NumeroMetriche then
      Result := Leggi16(Tabelle.Hmtx, Numero * 4)
    else
      Result := Leggi16(Tabelle.Hmtx, (NumeroMetriche - 1) * 4);
  end;

  function LatoSinistroDelGlifo(Numero: Word): Integer;
  begin
    if Numero < NumeroMetriche then
      Result := LeggiConSegno16(Tabelle.Hmtx, Numero * 4 + 2)
    else
      Result := LeggiConSegno16(Tabelle.Hmtx, NumeroMetriche * 4 + (Numero - NumeroMetriche) * 2);
  end;

begin
  Result := Default(TPdfSottoinsiemeFont);
  if Length(CodiciWinAnsi) = 0 then
    raise EPdfFontIncorporato.Create('Nessun carattere da incorporare');
  if (Length(Tabelle.Head) < 54) or (Length(Tabelle.Hhea) < 36) or (Length(Tabelle.Maxp) < 6) or
    (Length(Tabelle.Loca) = 0) or (Length(Tabelle.Glyf) = 0) or (Length(Tabelle.Hmtx) = 0) or (Length(Tabelle.Cmap) < 4) then
    raise EPdfFontIncorporato.Create('Tabelle TrueType incomplete');

  UnitaPerEm := Leggi16(Tabelle.Head, 18);
  if UnitaPerEm = 0 then
    raise EPdfFontIncorporato.Create('Il font dichiara 0 unita'' per em');
  NumeroMetriche := Leggi16(Tabelle.Hhea, 34);
  if NumeroMetriche = 0 then
    raise EPdfFontIncorporato.Create('Il font non ha metriche orizzontali');

  FillChar(Usato, SizeOf(Usato), 0);
  FillChar(GlifiPerCodice, SizeOf(GlifiPerCodice), 0);
  for Codice in CodiciWinAnsi do
    Usato[Codice] := True;

  Lettore := TLettoreGlifi.Create(Tabelle);
  Necessari := TDictionary<Word, Boolean>.Create;
  Nuovi := TDictionary<Word, Word>.Create;
  try
    // glifo 0 (.notdef) sempre presente; poi i glifi dei codici usati
    AggiungiComponenti(Lettore, 0, Necessari, 0);
    PrimoUsato := 256;
    UltimoUsato := -1;
    for Indice := 0 to 255 do
      if Usato[Indice] then
      begin
        if UnicodeDelCodice(Byte(Indice)) = 0 then
        begin
          Usato[Indice] := False;
          Continue;
        end;
        GlifiPerCodice[Indice] := GlifoPerUnicode(Tabelle.Cmap, Word(UnicodeDelCodice(Byte(Indice))));
        // un codice che il font non ha resta senza glifo: nel testo si vedrebbe .notdef
        if GlifiPerCodice[Indice] = 0 then
        begin
          Usato[Indice] := False;
          Continue;
        end;
        AggiungiComponenti(Lettore, GlifiPerCodice[Indice], Necessari, 0);
        if Indice < PrimoUsato then
          PrimoUsato := Indice;
        if Indice > UltimoUsato then
          UltimoUsato := Indice;
      end;
    if UltimoUsato < 0 then
      raise EPdfFontIncorporato.Create('Il font non ha nessuno dei caratteri richiesti');

    Ordinati := Necessari.Keys.ToArray;
    TArray.Sort<Word>(Ordinati);
    NumeroNuovi := Length(Ordinati);
    for Indice := 0 to NumeroNuovi - 1 do
      Nuovi.Add(Ordinati[Indice], Indice);

    // glyf e loca (formato lungo)
    SetLength(Loca, (NumeroNuovi + 1) * 4);
    Glyf := nil;
    Offset := 0;
    for Indice := 0 to NumeroNuovi - 1 do
    begin
      Scrivi32(Loca, Indice * 4, Offset);
      Dati := Lettore.Glifo(Ordinati[Indice]);
      if Length(Dati) > 0 then
      begin
        RinumeraComponenti(Dati, Nuovi);
        Lato := (Length(Dati) + 3) and not 3;
        SetLength(Glyf, Offset + Lato);
        FillChar(Glyf[Offset], Lato, 0);
        Move(Dati[0], Glyf[Offset], Length(Dati));
        Inc(Offset, Lato);
      end;
    end;
    Scrivi32(Loca, NumeroNuovi * 4, Offset);
    if Length(Glyf) = 0 then
      SetLength(Glyf, 4);

    // hmtx: una metrica completa per ogni glifo nuovo
    SetLength(Hmtx, NumeroNuovi * 4);
    for Indice := 0 to NumeroNuovi - 1 do
    begin
      Scrivi16(Hmtx, Indice * 4, AvanzamentoDelGlifo(Ordinati[Indice]));
      Scrivi16(Hmtx, Indice * 4 + 2, Word(LatoSinistroDelGlifo(Ordinati[Indice])));
    end;

    Hhea := Copy(Tabelle.Hhea, 0, 36);
    Scrivi16(Hhea, 34, NumeroNuovi);
    Maxp := Copy(Tabelle.Maxp);
    Scrivi16(Maxp, 4, NumeroNuovi);
    Head := Copy(Tabelle.Head, 0, 54);
    Scrivi32(Head, 8, 0);
    Scrivi16(Head, 50, 1);

    // cmap (1,0) di formato 0: codice -> glifo nuovo
    SetLength(Cmap, 12 + 262);
    FillChar(Cmap[0], Length(Cmap), 0);
    Scrivi16(Cmap, 0, 0);
    Scrivi16(Cmap, 2, 1);
    Scrivi16(Cmap, 4, 1);
    Scrivi16(Cmap, 6, 0);
    Scrivi32(Cmap, 8, 12);
    Scrivi16(Cmap, 12, 0);
    Scrivi16(Cmap, 14, 262);
    Scrivi16(Cmap, 16, 0);
    for Indice := 0 to 255 do
      if Usato[Indice] then
        Cmap[18 + Indice] := Byte(Nuovi[GlifiPerCodice[Indice]]);

    // i glifi nuovi sono pochi (un carattere per codice usato, piu' i componenti): stanno in un byte
    if NumeroNuovi > 256 then
      raise EPdfFontIncorporato.Create('Troppi glifi per un sottoinsieme a un byte');

    SetLength(Elenco, 7);
    Elenco[0].Tag := 'cmap'; Elenco[0].Dati := Cmap;
    Elenco[1].Tag := 'glyf'; Elenco[1].Dati := Glyf;
    Elenco[2].Tag := 'head'; Elenco[2].Dati := Head;
    Elenco[3].Tag := 'hhea'; Elenco[3].Dati := Hhea;
    Elenco[4].Tag := 'hmtx'; Elenco[4].Dati := Hmtx;
    Elenco[5].Tag := 'loca'; Elenco[5].Dati := Loca;
    Elenco[6].Tag := 'maxp'; Elenco[6].Dati := Maxp;
    Result.Programma := CostruisciFile(Elenco);

    // dati per il dizionario del font
    Result.NomeBase := EtichettaSottoinsieme(CodiciWinAnsi) + '+' + NomePostScript;
    Result.PrimoCodice := PrimoUsato;
    Result.UltimoCodice := UltimoUsato;
    SetLength(Result.Larghezze, UltimoUsato - PrimoUsato + 1);
    SetLength(Result.Unicode, 256);
    for Indice := 0 to 255 do
    begin
      Result.Unicode[Indice] := 0;
      if Usato[Indice] then
      begin
        Avanzamento := AvanzamentoDelGlifo(GlifiPerCodice[Indice]);
        Result.Larghezze[Indice - PrimoUsato] := Scala(Avanzamento);
        Result.Unicode[Indice] := UnicodeDelCodice(Byte(Indice));
      end;
    end;
    Result.Ascendente := Scala(LeggiConSegno16(Tabelle.Hhea, 4));
    Result.Discendente := Scala(LeggiConSegno16(Tabelle.Hhea, 6));
    if (Length(Tabelle.Os2) >= 90) and (Leggi16(Tabelle.Os2, 0) >= 2) then
      Result.AltezzaMaiuscole := Scala(LeggiConSegno16(Tabelle.Os2, 88))
    else
      Result.AltezzaMaiuscole := Result.Ascendente;
    Result.CasellaFont[0] := Scala(LeggiConSegno16(Tabelle.Head, 36));
    Result.CasellaFont[1] := Scala(LeggiConSegno16(Tabelle.Head, 38));
    Result.CasellaFont[2] := Scala(LeggiConSegno16(Tabelle.Head, 40));
    Result.CasellaFont[3] := Scala(LeggiConSegno16(Tabelle.Head, 42));
  finally
    Nuovi.Free;
    Necessari.Free;
    Lettore.Free;
  end;
end;

// ---------------------------------------------------------------------------
// Mappa ToUnicode
// ---------------------------------------------------------------------------

function MappaToUnicode(const Sottoinsieme: TPdfSottoinsiemeFont): string;
var
  Voci: TArray<Integer>;
  Costruttore: TStringBuilder;
  Indice: Integer;
  Inizio: Integer;
  Quante: Integer;
begin
  Voci := nil;
  for Indice := 0 to 255 do
    if (Indice < Length(Sottoinsieme.Unicode)) and (Sottoinsieme.Unicode[Indice] <> 0) then
      Voci := Voci + [Indice];

  Costruttore := TStringBuilder.Create;
  try
    Costruttore.Append('/CIDInit /ProcSet findresource begin'#10);
    Costruttore.Append('12 dict begin'#10);
    Costruttore.Append('begincmap'#10);
    Costruttore.Append('/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def'#10);
    Costruttore.Append('/CMapName /Adobe-Identity-UCS def'#10);
    Costruttore.Append('/CMapType 2 def'#10);
    Costruttore.Append('1 begincodespacerange'#10'<00> <FF>'#10'endcodespacerange'#10);
    Inizio := 0;
    while Inizio < Length(Voci) do
    begin
      // al massimo 100 voci per blocco
      Quante := Length(Voci) - Inizio;
      if Quante > 100 then
        Quante := 100;
      Costruttore.Append(IntToStr(Quante)).Append(' beginbfchar'#10);
      for Indice := Inizio to Inizio + Quante - 1 do
        Costruttore.Append('<').Append(IntToHex(Voci[Indice], 2)).Append('> <')
          .Append(IntToHex(Sottoinsieme.Unicode[Voci[Indice]], 4)).Append('>'#10);
      Costruttore.Append('endbfchar'#10);
      Inc(Inizio, Quante);
    end;
    Costruttore.Append('endcmap'#10);
    Costruttore.Append('CMapName currentdict /CMap defineresource pop'#10);
    Costruttore.Append('end'#10'end'#10);
    Result := Costruttore.ToString;
  finally
    Costruttore.Free;
  end;
end;

// ---------------------------------------------------------------------------
// Font di Windows
// ---------------------------------------------------------------------------

function LeggiTabella(DC: HDC; const Tag: AnsiString; Obbligatoria: Boolean): TBytes;
var
  Etichetta: DWORD;
  Lunghezza: DWORD;
begin
  Etichetta := Ord(Tag[1]) or (Ord(Tag[2]) shl 8) or (Ord(Tag[3]) shl 16) or (DWORD(Ord(Tag[4])) shl 24);
  Lunghezza := GetFontData(DC, Etichetta, 0, nil, 0);
  if (Lunghezza = GDI_ERROR) or (Lunghezza = 0) then
  begin
    if Obbligatoria then
      raise EPdfFontIncorporato.CreateFmt('Il font non ha la tabella %s', [string(Tag)]);
    Exit(nil);
  end;
  SetLength(Result, Lunghezza);
  if GetFontData(DC, Etichetta, 0, @Result[0], Lunghezza) = GDI_ERROR then
    raise EPdfFontIncorporato.CreateFmt('Lettura della tabella %s del font non riuscita', [string(Tag)]);
end;

function LeggiTabelleDaWindows(const Famiglia: string): TTabelleTrueType;
var
  DC: HDC;
  Font: HFONT;
  Precedente: HGDIOBJ;
  Nome: array[0..LF_FACESIZE] of Char;
begin
  Result := Default(TTabelleTrueType);
  DC := CreateCompatibleDC(0);
  if DC = 0 then
    raise EPdfFontIncorporato.Create('Contesto grafico non disponibile per leggere il font');
  try
    Font := CreateFont(-100, 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, OUT_TT_ONLY_PRECIS, CLIP_DEFAULT_PRECIS,
      DEFAULT_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(Famiglia));
    if Font = 0 then
      raise EPdfFontIncorporato.CreateFmt('Font %s non disponibile', [Famiglia]);
    Precedente := SelectObject(DC, Font);
    try
      FillChar(Nome, SizeOf(Nome), 0);
      GetTextFace(DC, LF_FACESIZE, Nome);
      // Windows sostituisce in silenzio un font mancante: si controlla che sia proprio quello chiesto
      if not SameText(string(Nome), Famiglia) then
        raise EPdfFontIncorporato.CreateFmt('Font %s non installato (Windows ha scelto %s)', [Famiglia, string(Nome)]);
      Result.Head := LeggiTabella(DC, 'head', True);
      Result.Hhea := LeggiTabella(DC, 'hhea', True);
      Result.Maxp := LeggiTabella(DC, 'maxp', True);
      Result.Loca := LeggiTabella(DC, 'loca', True);
      Result.Glyf := LeggiTabella(DC, 'glyf', True);
      Result.Hmtx := LeggiTabella(DC, 'hmtx', True);
      Result.Cmap := LeggiTabella(DC, 'cmap', True);
      Result.Os2 := LeggiTabella(DC, 'OS/2', False);
    finally
      SelectObject(DC, Precedente);
      DeleteObject(Font);
    end;
  finally
    DeleteDC(DC);
  end;
end;

var
  BloccoArial: TCriticalSection;
  TabelleArial: TTabelleTrueType;
  TabelleArialLette: Boolean;

function SottoinsiemeArial(const CodiciWinAnsi: TBytes): TPdfSottoinsiemeFont;
var
  Tabelle: TTabelleTrueType;
begin
  BloccoArial.Enter;
  try
    if not TabelleArialLette then
    begin
      TabelleArial := LeggiTabelleDaWindows('Arial');
      TabelleArialLette := True;
    end;
    Tabelle := TabelleArial;
  finally
    BloccoArial.Leave;
  end;
  Result := CreaSottoinsiemeTrueType(Tabelle, 'ArialMT', CodiciWinAnsi);
end;

initialization
  BloccoArial := TCriticalSection.Create;

finalization
  BloccoArial.Free;

end.
