// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-01
// ---------------------------------------------------------------------------
unit Pdf.Timbro;

// Timbro di protocollo sulla prima pagina di un PDF esistente, applicato con
// un aggiornamento incrementale: i byte del file originale restano identici
// e in coda si aggiungono solo gli oggetti nuovi o cambiati, una nuova
// sezione della tabella dei riferimenti (xref) e un nuovo trailer con /Prev.
//
// Cosa si aggiunge:
//  - il font del timbro. Di norma Arial incorporato in sottoinsieme (unit
//    Pdf.FontIncorporato: solo i glifi del testo, font TrueType simbolico con
//    mappa ToUnicode), cosi' un PDF/A resta conforme dopo il timbro. Se Arial
//    non si legge da Windows, o con FontIncorporato = False, si ripiega
//    sull'Helvetica standard con codifica WinAnsiEncoding, non incorporata
//    (comportamento precedente: un PDF/A non resta conforme);
//  - un flusso con il solo operatore "q" e uno con "Q" seguito dal timbro,
//    messi prima e dopo i contenuti originali della pagina: lo stato grafico
//    lasciato dai contenuti originali non influisce sul timbro;
//  - la pagina riscritta (nuovo /Contents e, se servono, nuove /Resources) e,
//    se le risorse della pagina stanno in un oggetto a parte, quell'oggetto.
//    Un dizionario dei font raggiunto per riferimento (magari condiviso con
//    altre pagine) non si tocca: la pagina timbrata ne riceve una copia.
//
// Il timbro e' racchiuso in /Artifact BMC ... EMC: nei PDF con struttura
// (PDF/UA) non entra nell'ordine di lettura.
//
// Il risultato e' deterministico: stesso ingresso e stesse opzioni danno gli
// stessi byte (nessuna data o identificativo generato).
//
// Lettura e scrittura passano da Pdf.Oggetti: TPdfDocumento nel modo
// rigoroso (nessuna ricostruzione per scansione) e TPdfScrittoreIncrementale.
// Non gestiti, con EPdfTimbro e nessun byte scritto: PDF cifrati (/Encrypt),
// xref in forma di flusso (/Type /XRef), file ibridi (/XRefStm), file
// troncati o danneggiati.

interface

uses
  System.SysUtils,
  System.Classes;

type
  EPdfTimbro = class(Exception);

  TPdfTimbroAngolo = (taAltoSinistra, taAltoDestra, taBassoSinistra, taBassoDestra);

  TPdfTimbroOpzioni = record
    // Da 1 a 4 righe; i caratteri fuori da WinAnsi (cp1252) diventano "?"
    Righe: TArray<string>;
    // Angolo della pagina come la vede l'utente, cioe' dopo /Rotate
    Angolo: TPdfTimbroAngolo;
    // Distanze del riquadro dai due bordi che formano l'angolo, in millimetri
    DistanzaOrizzontaleMm: Double;
    DistanzaVerticaleMm: Double;
    // Corpo del carattere in punti
    DimensioneCarattere: Double;
    // Spazio fra il bordo del riquadro e il testo, in millimetri
    MargineInternoMm: Double;
    // Spessore del bordo in punti; 0 = nessun bordo
    SpessoreBordo: Double;
    // Fondo bianco pieno sotto il testo, per coprire cio' che sta sotto
    FondoBianco: Boolean;
    // Arial incorporato in sottoinsieme invece dell'Helvetica standard (vedi sopra). Il testo e la sua larghezza non
    // cambiano: Arial ha le stesse metriche di Helvetica
    FontIncorporato: Boolean;
    class function Predefinite: TPdfTimbroOpzioni; static;
  end;

// Timbra la prima pagina. Origine si legge tutta dall'inizio (posizione 0);
// in Destinazione si scrive solo a timbro riuscito, dalla posizione corrente.
procedure TimbraPdf(Origine, Destinazione: TStream; const Opzioni: TPdfTimbroOpzioni); overload;
// Origine e destinazione possono coincidere: il file si legge tutto prima di scrivere.
procedure TimbraPdf(const FileOrigine, FileDestinazione: string; const Opzioni: TPdfTimbroOpzioni); overload;
function TimbraPdfInMemoria(const Origine: TBytes; const Opzioni: TPdfTimbroOpzioni): TBytes;

// Codici WinAnsi (cp1252) del testo; i caratteri non rappresentabili diventano "?"
function CodificaWinAnsi(const Testo: string): TBytes;
// Larghezza in punti del testo in Helvetica al corpo indicato
function LarghezzaTestoHelvetica(const Testo: string; DimensioneCarattere: Double): Double;

implementation

uses
  System.Math,
  System.IOUtils,
  System.ZLib,
  Pdf.Oggetti,
  Pdf.FontIncorporato;

const
  MillimetriInPunti = 72 / 25.4;
  // Ascendente e discendente di Helvetica (AFM), in millesimi del corpo
  AscendenteHelvetica = 0.718;
  DiscendenteHelvetica = 0.207;
  FattoreInterlinea = 1.2;
  ProfonditaMassimaAlbero = 64;
  AperturaFlusso = 'q'#10;

  // Larghezze di Helvetica (metriche AFM standard, millesimi di em) per i
  // codici WinAnsi da 32 a 255. I codici non assegnati (127, 129, 141, 143,
  // 144, 157) valgono come il punto elenco, come li mostrano i lettori; il
  // simbolo dell'euro, assente nell'AFM originale, vale come le cifre.
  LarghezzeHelvetica: array[32..255] of Word = (
    // 32-47
    278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278,
    // 48-63
    556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
    // 64-79
    1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
    // 80-95
    667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
    // 96-111
    333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
    // 112-127
    556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584, 350,
    // 128-143
    556, 350, 222, 556, 333, 1000, 556, 556, 333, 1000, 667, 333, 1000, 350, 611, 350,
    // 144-159
    350, 222, 222, 333, 333, 350, 556, 1000, 333, 1000, 500, 333, 944, 350, 500, 667,
    // 160-175
    278, 333, 556, 556, 556, 556, 260, 556, 333, 737, 370, 556, 584, 333, 737, 333,
    // 176-191
    400, 584, 333, 333, 333, 556, 537, 278, 333, 333, 365, 556, 834, 834, 834, 611,
    // 192-207
    667, 667, 667, 667, 667, 667, 1000, 722, 667, 667, 667, 667, 278, 278, 278, 278,
    // 208-223
    722, 722, 778, 778, 778, 778, 778, 584, 778, 722, 722, 722, 722, 667, 667, 611,
    // 224-239
    556, 556, 556, 556, 556, 556, 889, 500, 556, 556, 556, 556, 278, 278, 278, 278,
    // 240-255
    556, 556, 556, 556, 556, 556, 556, 584, 611, 556, 556, 556, 556, 500, 556, 500);

type
  TRettangolo = record
    Sinistra: Double;
    Basso: Double;
    Destra: Double;
    Alto: Double;
  end;

  // Prima pagina del documento con gli attributi ereditabili gia' raccolti
  TPaginaTimbro = record
    Numero: Integer;
    Generazione: Integer;
    // Dizionario della pagina, posseduto dal documento
    Dizionario: TPdfValore;
    // Valori come scritti (diretti o riferimenti), della pagina o del nodo
    // antenato piu' vicino; nil se assenti
    Risorse: TPdfValore;
    MediaBox: TPdfValore;
    CropBox: TPdfValore;
    Rotate: TPdfValore;
    // True se /Resources non sta nella pagina ma in un nodo /Pages antenato
    RisorseEreditate: Boolean;
  end;

// ---------------------------------------------------------------------------
// Utilita'
// ---------------------------------------------------------------------------

// Testo "a byte" (ogni carattere ha un codice da 0 a 255) in byte
function TestoInByte(const Testo: string): TBytes;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Testo));
  for Indice := 1 to Length(Testo) do
  begin
    if Ord(Testo[Indice]) > 255 then
      raise EPdfTimbro.Create('Errore interno: carattere non rappresentabile in un byte nel testo da scrivere');
    Result[Indice - 1] := Byte(Ord(Testo[Indice]));
  end;
end;

function FormattaNumero(Valore: Double): string;
begin
  if Abs(Valore) < 0.0005 then
    Exit('0');
  Result := FormatFloat('0.###', Valore, TFormatSettings.Invariant);
end;

// ---------------------------------------------------------------------------
// Testo del timbro
// ---------------------------------------------------------------------------

function CodiceWinAnsi(Carattere: Char): Byte;
begin
  case Ord(Carattere) of
    32..126, 160..255:
      Result := Ord(Carattere);
    $20AC: Result := $80;
    $201A: Result := $82;
    $0192: Result := $83;
    $201E: Result := $84;
    $2026: Result := $85;
    $2020: Result := $86;
    $2021: Result := $87;
    $02C6: Result := $88;
    $2030: Result := $89;
    $0160: Result := $8A;
    $2039: Result := $8B;
    $0152: Result := $8C;
    $017D: Result := $8E;
    $2018: Result := $91;
    $2019: Result := $92;
    $201C: Result := $93;
    $201D: Result := $94;
    $2022: Result := $95;
    $2013: Result := $96;
    $2014: Result := $97;
    $02DC: Result := $98;
    $2122: Result := $99;
    $0161: Result := $9A;
    $203A: Result := $9B;
    $0153: Result := $9C;
    $017E: Result := $9E;
    $0178: Result := $9F;
  else
    Result := Ord('?');
  end;
end;

function CodificaWinAnsi(const Testo: string): TBytes;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Testo));
  for Indice := 1 to Length(Testo) do
    Result[Indice - 1] := CodiceWinAnsi(Testo[Indice]);
end;

function LarghezzaCodiciHelvetica(const Codici: TBytes; DimensioneCarattere: Double): Double;
var
  Codice: Byte;
  Somma: Integer;
begin
  Somma := 0;
  for Codice in Codici do
    if Codice >= 32 then
      Inc(Somma, LarghezzeHelvetica[Codice]);
  Result := Somma * DimensioneCarattere / 1000;
end;

function LarghezzaTestoHelvetica(const Testo: string; DimensioneCarattere: Double): Double;
begin
  Result := LarghezzaCodiciHelvetica(CodificaWinAnsi(Testo), DimensioneCarattere);
end;

// Stringa letterale PDF: parentesi e barra rovesciata con escape, codici
// fuori dall'ASCII stampabile in ottale, cosi' il flusso resta testo ASCII
function StringaPdf(const Codici: TBytes): string;
var
  Costruttore: TStringBuilder;
  Codice: Byte;
begin
  Costruttore := TStringBuilder.Create;
  try
    Costruttore.Append('(');
    for Codice in Codici do
      if Codice in [Ord('('), Ord(')'), Ord('\')] then
        Costruttore.Append('\').Append(Char(Codice))
      else if (Codice < 32) or (Codice > 126) then
        Costruttore.Append('\').Append(Char(Ord('0') + (Codice shr 6) and 7)).Append(Char(Ord('0') + (Codice shr 3) and 7))
          .Append(Char(Ord('0') + Codice and 7))
      else
        Costruttore.Append(Char(Codice));
    Costruttore.Append(')');
    Result := Costruttore.ToString;
  finally
    Costruttore.Free;
  end;
end;

// ---------------------------------------------------------------------------
// TPdfTimbroOpzioni
// ---------------------------------------------------------------------------

class function TPdfTimbroOpzioni.Predefinite: TPdfTimbroOpzioni;
begin
  Result := Default(TPdfTimbroOpzioni);
  Result.Righe := nil;
  Result.Angolo := taAltoDestra;
  Result.DistanzaOrizzontaleMm := 10;
  Result.DistanzaVerticaleMm := 10;
  Result.DimensioneCarattere := 9;
  Result.MargineInternoMm := 1.5;
  Result.SpessoreBordo := 0.75;
  Result.FondoBianco := True;
  Result.FontIncorporato := True;
end;

// ---------------------------------------------------------------------------
// Prima pagina
// ---------------------------------------------------------------------------

function Risolvi(Documento: TPdfDocumento; Valore: TPdfValore): TPdfValore;
var
  Passi: Integer;
begin
  Result := Valore;
  Passi := 0;
  while (Result <> nil) and (Result.Tipo = ptRiferimento) do
  begin
    Inc(Passi);
    if Passi > 16 then
      raise EPdfTimbro.Create('Catena di riferimenti troppo lunga o circolare');
    Result := Documento.Oggetto(Result.Numero);
  end;
end;

function CercaPagina(Documento: TPdfDocumento; Riferimento: TPdfValore; Ereditati: TPaginaTimbro; Profondita: Integer;
  var Trovata: TPaginaTimbro): Boolean;
var
  Nodo: TPdfValore;
  Tipo: TPdfValore;
  Figli: TPdfValore;
  Indice: Integer;
  EPagina: Boolean;
begin
  if Profondita > ProfonditaMassimaAlbero then
    raise EPdfTimbro.Create('Albero delle pagine troppo profondo o circolare');
  Nodo := Documento.Oggetto(Riferimento.Numero);
  if (Nodo = nil) or (Nodo.Tipo <> ptDizionario) then
    raise EPdfTimbro.CreateFmt('Il nodo %d dell''albero delle pagine manca o non e'' un dizionario', [Riferimento.Numero]);

  // Attributi ereditabili: vince il nodo piu' vicino alla pagina
  if Nodo.Valore('Resources') <> nil then
    Ereditati.Risorse := Nodo.Valore('Resources');
  if Nodo.Valore('MediaBox') <> nil then
    Ereditati.MediaBox := Nodo.Valore('MediaBox');
  if Nodo.Valore('CropBox') <> nil then
    Ereditati.CropBox := Nodo.Valore('CropBox');
  if Nodo.Valore('Rotate') <> nil then
    Ereditati.Rotate := Nodo.Valore('Rotate');

  Tipo := Risolvi(Documento, Nodo.Valore('Type'));
  Figli := Risolvi(Documento, Nodo.Valore('Kids'));
  if (Tipo <> nil) and Tipo.EIlNome('Page') then
    EPagina := True
  else if (Tipo <> nil) and Tipo.EIlNome('Pages') then
    EPagina := False
  else
    EPagina := Figli = nil;

  if EPagina then
  begin
    Trovata := Ereditati;
    Trovata.Numero := Riferimento.Numero;
    Trovata.Generazione := Documento.Generazione(Riferimento.Numero);
    Trovata.Dizionario := Nodo;
    Trovata.RisorseEreditate := Nodo.Valore('Resources') = nil;
    Exit(True);
  end;

  Result := False;
  if (Figli = nil) or (Figli.Tipo <> ptArray) then
    Exit;
  for Indice := 0 to Figli.Conteggio - 1 do
  begin
    if Figli.Elemento(Indice).Tipo <> ptRiferimento then
      raise EPdfTimbro.CreateFmt('/Kids del nodo %d contiene un elemento che non e'' un riferimento', [Riferimento.Numero]);
    if CercaPagina(Documento, Figli.Elemento(Indice), Ereditati, Profondita + 1, Trovata) then
      Exit(True);
  end;
end;

function PrimaPagina(Documento: TPdfDocumento): TPaginaTimbro;
var
  Catalogo: TPdfValore;
  Radice: TPdfValore;
begin
  Catalogo := Risolvi(Documento, Documento.Trailer.Valore('Root'));
  if (Catalogo = nil) or (Catalogo.Tipo <> ptDizionario) then
    raise EPdfTimbro.Create('Il catalogo del documento (/Root) manca o non e'' un dizionario');
  Radice := Catalogo.Valore('Pages');
  if (Radice = nil) or (Radice.Tipo <> ptRiferimento) then
    raise EPdfTimbro.Create('Il catalogo del documento non contiene l''albero delle pagine (/Pages)');
  Result := Default(TPaginaTimbro);
  if not CercaPagina(Documento, Radice, Default(TPaginaTimbro), 0, Result) then
    raise EPdfTimbro.Create('Nessuna pagina trovata nel documento');
end;

// ---------------------------------------------------------------------------
// Composizione del timbro
// ---------------------------------------------------------------------------

procedure ControllaOpzioni(const Opzioni: TPdfTimbroOpzioni);
var
  Riga: string;
  TutteVuote: Boolean;
begin
  if Length(Opzioni.Righe) = 0 then
    raise EPdfTimbro.Create('Nessuna riga di testo per il timbro');
  if Length(Opzioni.Righe) > 4 then
    raise EPdfTimbro.CreateFmt('Il timbro ammette da 1 a 4 righe (ricevute %d)', [Length(Opzioni.Righe)]);
  TutteVuote := True;
  for Riga in Opzioni.Righe do
    if Trim(Riga) <> '' then
      TutteVuote := False;
  if TutteVuote then
    raise EPdfTimbro.Create('Le righe del timbro sono tutte vuote');
  if not (Opzioni.DimensioneCarattere > 0) then
    raise EPdfTimbro.Create('La dimensione del carattere del timbro deve essere maggiore di zero');
  if not (Opzioni.DistanzaOrizzontaleMm >= 0) or not (Opzioni.DistanzaVerticaleMm >= 0) then
    raise EPdfTimbro.Create('Le distanze del timbro dai bordi non possono essere negative');
  if not (Opzioni.MargineInternoMm >= 0) then
    raise EPdfTimbro.Create('Il margine interno del timbro non puo'' essere negativo');
  if not (Opzioni.SpessoreBordo >= 0) then
    raise EPdfTimbro.Create('Lo spessore del bordo del timbro non puo'' essere negativo');
end;

function LeggiRettangolo(Documento: TPdfDocumento; Valore: TPdfValore; const Nome: string): TRettangolo;
var
  Lista: TPdfValore;
  Numeri: array[0..3] of Double;
  Indice: Integer;
begin
  Lista := Risolvi(Documento, Valore);
  if (Lista = nil) or (Lista.Tipo <> ptArray) or (Lista.Conteggio <> 4) then
    raise EPdfTimbro.CreateFmt('/%s della prima pagina non valido', [Nome]);
  for Indice := 0 to 3 do
  begin
    Valore := Risolvi(Documento, Lista.Elemento(Indice));
    if (Valore = nil) or (Valore.Tipo <> ptNumero) then
      raise EPdfTimbro.CreateFmt('/%s della prima pagina non valido', [Nome]);
    Numeri[Indice] := Valore.ComeNumero;
  end;
  Result.Sinistra := Min(Numeri[0], Numeri[2]);
  Result.Destra := Max(Numeri[0], Numeri[2]);
  Result.Basso := Min(Numeri[1], Numeri[3]);
  Result.Alto := Max(Numeri[1], Numeri[3]);
  if (Result.Destra - Result.Sinistra <= 0) or (Result.Alto - Result.Basso <= 0) then
    raise EPdfTimbro.CreateFmt('/%s della prima pagina ha area nulla', [Nome]);
end;

function LeggiRotazione(Documento: TPdfDocumento; Valore: TPdfValore): Integer;
begin
  Valore := Risolvi(Documento, Valore);
  if (Valore = nil) or (Valore.Tipo <> ptNumero) then
    Exit(0);
  Result := Valore.ComeIntero mod 360;
  if Result < 0 then
    Inc(Result, 360);
  // /Rotate deve essere multiplo di 90: un valore diverso si arrotonda per difetto
  Result := (Result div 90) * 90;
end;

// Testo del flusso del timbro. Il riquadro si calcola nelle coordinate
// della pagina come la vede l'utente (origine in basso a sinistra, dopo
// /Rotate) e una matrice "cm" lo porta nello spazio della pagina.
function ContenutoTimbro(const Opzioni: TPdfTimbroOpzioni; const NomeFont: string; const Riquadro: TRettangolo;
  Rotazione: Integer): string;
var
  Codici: TArray<TBytes>;
  Indice: Integer;
  Corpo: Double;
  Margine: Double;
  Interlinea: Double;
  Larghezza: Double;
  Altezza: Double;
  LarghezzaVista: Double;
  AltezzaVista: Double;
  DistanzaOrizzontale: Double;
  DistanzaVerticale: Double;
  PosizioneX: Double;
  PosizioneY: Double;
  Matrice: array[0..5] of Double;
  Spessore: Double;
  Costruttore: TStringBuilder;

  function Rettangolo(X, Y, Base, Lato: Double): string;
  begin
    Result := FormattaNumero(X) + ' ' + FormattaNumero(Y) + ' ' + FormattaNumero(Base) + ' ' + FormattaNumero(Lato) + ' re';
  end;

begin
  Corpo := Opzioni.DimensioneCarattere;
  Margine := Opzioni.MargineInternoMm * MillimetriInPunti;
  Interlinea := Corpo * FattoreInterlinea;
  SetLength(Codici, Length(Opzioni.Righe));
  Larghezza := 0;
  for Indice := 0 to High(Opzioni.Righe) do
  begin
    Codici[Indice] := CodificaWinAnsi(Opzioni.Righe[Indice]);
    Larghezza := Max(Larghezza, LarghezzaCodiciHelvetica(Codici[Indice], Corpo));
  end;
  Larghezza := Larghezza + 2 * Margine;
  Altezza := 2 * Margine + (Length(Codici) - 1) * Interlinea + (AscendenteHelvetica + DiscendenteHelvetica) * Corpo;

  if (Rotazione = 90) or (Rotazione = 270) then
  begin
    LarghezzaVista := Riquadro.Alto - Riquadro.Basso;
    AltezzaVista := Riquadro.Destra - Riquadro.Sinistra;
  end
  else
  begin
    LarghezzaVista := Riquadro.Destra - Riquadro.Sinistra;
    AltezzaVista := Riquadro.Alto - Riquadro.Basso;
  end;

  DistanzaOrizzontale := Opzioni.DistanzaOrizzontaleMm * MillimetriInPunti;
  DistanzaVerticale := Opzioni.DistanzaVerticaleMm * MillimetriInPunti;
  if Opzioni.Angolo in [taAltoSinistra, taBassoSinistra] then
    PosizioneX := DistanzaOrizzontale
  else
    PosizioneX := LarghezzaVista - DistanzaOrizzontale - Larghezza;
  if Opzioni.Angolo in [taBassoSinistra, taBassoDestra] then
    PosizioneY := DistanzaVerticale
  else
    PosizioneY := AltezzaVista - DistanzaVerticale - Altezza;

  // Da coordinate della vista (u, v) a coordinate della pagina (x, y):
  // x = a*u + c*v + e, y = b*u + d*v + f. /Rotate ruota la vista in senso orario.
  case Rotazione of
    90:
      begin
        Matrice[0] := 0; Matrice[1] := 1; Matrice[2] := -1; Matrice[3] := 0;
        Matrice[4] := Riquadro.Destra; Matrice[5] := Riquadro.Basso;
      end;
    180:
      begin
        Matrice[0] := -1; Matrice[1] := 0; Matrice[2] := 0; Matrice[3] := -1;
        Matrice[4] := Riquadro.Destra; Matrice[5] := Riquadro.Alto;
      end;
    270:
      begin
        Matrice[0] := 0; Matrice[1] := -1; Matrice[2] := 1; Matrice[3] := 0;
        Matrice[4] := Riquadro.Sinistra; Matrice[5] := Riquadro.Alto;
      end;
  else
    Matrice[0] := 1; Matrice[1] := 0; Matrice[2] := 0; Matrice[3] := 1;
    Matrice[4] := Riquadro.Sinistra; Matrice[5] := Riquadro.Basso;
  end;

  Costruttore := TStringBuilder.Create;
  try
    // A capo iniziale: il contenuto originale che precede potrebbe non finire con uno spazio
    Costruttore.Append(#10'Q'#10'q'#10);
    // Il timbro e' un artefatto: nei PDF con struttura (PDF/UA) non entra nell'ordine di lettura
    Costruttore.Append('/Artifact BMC'#10);
    for Indice := 0 to 5 do
      Costruttore.Append(FormattaNumero(Matrice[Indice])).Append(' ');
    Costruttore.Append('cm'#10);
    if Opzioni.FondoBianco then
      Costruttore.Append('1 g'#10).Append(Rettangolo(PosizioneX, PosizioneY, Larghezza, Altezza)).Append(' f'#10);
    Spessore := Opzioni.SpessoreBordo;
    if Spessore > 0 then
      // Il tratto sta tutto dentro il riquadro: il rettangolo si stringe di mezzo spessore per lato
      Costruttore.Append(FormattaNumero(Spessore)).Append(' w 0 G'#10)
        .Append(Rettangolo(PosizioneX + Spessore / 2, PosizioneY + Spessore / 2, Larghezza - Spessore, Altezza - Spessore))
        .Append(' S'#10);
    Costruttore.Append('0 g'#10'BT'#10'/').Append(NomeFont).Append(' ').Append(FormattaNumero(Corpo)).Append(' Tf'#10);
    for Indice := 0 to High(Codici) do
      Costruttore.Append('1 0 0 1 ').Append(FormattaNumero(PosizioneX + Margine)).Append(' ')
        .Append(FormattaNumero(PosizioneY + Altezza - Margine - AscendenteHelvetica * Corpo - Indice * Interlinea))
        .Append(' Tm ').Append(StringaPdf(Codici[Indice])).Append(' Tj'#10);
    Costruttore.Append('ET'#10'EMC'#10'Q'#10);
    Result := Costruttore.ToString;
  finally
    Costruttore.Free;
  end;
end;

function NuovoFlusso(const Contenuto: string): TPdfValore;
begin
  Result := TPdfValore.Flusso(TPdfValore.NuovoDizionario, TestoInByte(Contenuto));
end;

// Aggiunge il font del timbro al dizionario delle risorse (gia' copiato) e
// restituisce il nome scelto. Un /Font per riferimento diventa una copia
// diretta: l'oggetto originale, che altre pagine possono condividere, resta com'e'.
function AggiungiFont(Documento: TPdfDocumento; Risorse: TPdfValore; NumeroFont: Integer): string;
var
  Font: TPdfValore;
  FontDiretto: TPdfValore;
  Risolto: TPdfValore;
  Indice: Integer;
begin
  if (Risorse = nil) or (Risorse.Tipo <> ptDizionario) then
    raise EPdfTimbro.Create('/Resources della prima pagina non e'' un dizionario');
  Font := Risorse.Valore('Font');
  if Font = nil then
  begin
    FontDiretto := TPdfValore.NuovoDizionario;
    Risorse.Imposta('Font', FontDiretto);
  end
  else if Font.Tipo = ptRiferimento then
  begin
    Risolto := Risolvi(Documento, Font);
    if (Risolto = nil) or (Risolto.Tipo <> ptDizionario) then
      raise EPdfTimbro.Create('/Font delle risorse della prima pagina non e'' un dizionario');
    FontDiretto := Risolto.Clona;
    // Imposta libera il riferimento sostituito
    Risorse.Imposta('Font', FontDiretto);
  end
  else if Font.Tipo = ptDizionario then
    FontDiretto := Font
  else
    raise EPdfTimbro.Create('/Font delle risorse della prima pagina non e'' un dizionario');

  Indice := 1;
  while FontDiretto.Valore(RawByteString('ZTimbroF' + IntToStr(Indice))) <> nil do
    Inc(Indice);
  Result := 'ZTimbroF' + IntToStr(Indice);
  FontDiretto.Imposta(RawByteString(Result), TPdfValore.Riferimento(NumeroFont, 0));
end;

// Aggiunge a Contenuti i flussi originali della pagina, nell'ordine
procedure CopiaContenutiOriginali(Documento: TPdfDocumento; Originali, Contenuti: TPdfValore);
var
  Risolti: TPdfValore;
  Indice: Integer;
begin
  if Originali = nil then
    Exit;
  if Originali.Tipo = ptRiferimento then
  begin
    Risolti := Risolvi(Documento, Originali);
    if Risolti = nil then
      raise EPdfTimbro.Create('/Contents della prima pagina punta a un oggetto assente');
    if Risolti.Tipo = ptArray then
    begin
      for Indice := 0 to Risolti.Conteggio - 1 do
        Contenuti.Aggiungi(Risolti.Elemento(Indice).Clona);
    end
    else
      Contenuti.Aggiungi(Originali.Clona);
  end
  else if Originali.Tipo = ptArray then
  begin
    for Indice := 0 to Originali.Conteggio - 1 do
      Contenuti.Aggiungi(Originali.Elemento(Indice).Clona);
  end
  else
    raise EPdfTimbro.Create('/Contents della prima pagina non valido');
end;

// Codici WinAnsi usati dal testo del timbro (senza i caratteri di controllo)
function CodiciUsati(const Opzioni: TPdfTimbroOpzioni): TBytes;
var
  Riga: string;
  Codice: Byte;
begin
  Result := nil;
  for Riga in Opzioni.Righe do
    for Codice in CodificaWinAnsi(Riga) do
      if Codice >= 32 then
        Result := Result + [Codice];
end;

function ComprimiFlate(const Dati: TBytes): TBytes;
var
  Uscita: TBytesStream;
  Compressore: TZCompressionStream;
begin
  Uscita := TBytesStream.Create;
  try
    Compressore := TZCompressionStream.Create(Uscita);
    try
      if Length(Dati) > 0 then
        Compressore.WriteBuffer(Dati[0], Length(Dati));
    finally
      // la chiusura scrive la coda del flusso compresso
      Compressore.Free;
    end;
    Result := Copy(Uscita.Bytes, 0, Uscita.Size);
  finally
    Uscita.Free;
  end;
end;

// Scrive il font Arial incorporato: dizionario del font (numero NumeroFont), descrittore, programma TrueType
// compresso e mappa ToUnicode
procedure ScriviFontIncorporato(Scrittore: TPdfScrittoreIncrementale; NumeroFont: Integer; const Sottoinsieme: TPdfSottoinsiemeFont);
var
  NumeroDescrittore: Integer;
  NumeroProgramma: Integer;
  NumeroUnicode: Integer;
  Font: TPdfValore;
  Descrittore: TPdfValore;
  Casella: TPdfValore;
  Larghezze: TPdfValore;
  Flusso: TPdfValore;
  Dizionario: TPdfValore;
  Indice: Integer;
begin
  NumeroDescrittore := Scrittore.NuovoNumero;
  NumeroProgramma := Scrittore.NuovoNumero;
  NumeroUnicode := Scrittore.NuovoNumero;

  Font := TPdfValore.NuovoDizionario;
  try
    Font.Imposta('Type', TPdfValore.Nome('Font'));
    Font.Imposta('Subtype', TPdfValore.Nome('TrueType'));
    Font.Imposta('BaseFont', TPdfValore.Nome(RawByteString(Sottoinsieme.NomeBase)));
    Font.Imposta('FirstChar', TPdfValore.Intero(Sottoinsieme.PrimoCodice));
    Font.Imposta('LastChar', TPdfValore.Intero(Sottoinsieme.UltimoCodice));
    Larghezze := TPdfValore.NuovoArray;
    Font.Imposta('Widths', Larghezze);
    for Indice := 0 to High(Sottoinsieme.Larghezze) do
      Larghezze.Aggiungi(TPdfValore.Intero(Sottoinsieme.Larghezze[Indice]));
    Font.Imposta('FontDescriptor', TPdfValore.Riferimento(NumeroDescrittore, 0));
    Font.Imposta('ToUnicode', TPdfValore.Riferimento(NumeroUnicode, 0));
    Scrittore.ScriviOggetto(NumeroFont, 0, Font);
  finally
    Font.Free;
  end;

  Descrittore := TPdfValore.NuovoDizionario;
  try
    Descrittore.Imposta('Type', TPdfValore.Nome('FontDescriptor'));
    Descrittore.Imposta('FontName', TPdfValore.Nome(RawByteString(Sottoinsieme.NomeBase)));
    // 4 = simbolico: i codici del testo sono quelli della cmap (1,0) del sottoinsieme, senza /Encoding
    Descrittore.Imposta('Flags', TPdfValore.Intero(4));
    Casella := TPdfValore.NuovoArray;
    Descrittore.Imposta('FontBBox', Casella);
    for Indice := 0 to 3 do
      Casella.Aggiungi(TPdfValore.Intero(Sottoinsieme.CasellaFont[Indice]));
    Descrittore.Imposta('ItalicAngle', TPdfValore.Intero(0));
    Descrittore.Imposta('Ascent', TPdfValore.Intero(Sottoinsieme.Ascendente));
    Descrittore.Imposta('Descent', TPdfValore.Intero(Sottoinsieme.Discendente));
    Descrittore.Imposta('CapHeight', TPdfValore.Intero(Sottoinsieme.AltezzaMaiuscole));
    Descrittore.Imposta('StemV', TPdfValore.Intero(80));
    Descrittore.Imposta('FontFile2', TPdfValore.Riferimento(NumeroProgramma, 0));
    Scrittore.ScriviOggetto(NumeroDescrittore, 0, Descrittore);
  finally
    Descrittore.Free;
  end;

  Dizionario := TPdfValore.NuovoDizionario;
  Dizionario.Imposta('Length1', TPdfValore.Intero(Length(Sottoinsieme.Programma)));
  Dizionario.Imposta('Filter', TPdfValore.Nome('FlateDecode'));
  Flusso := TPdfValore.Flusso(Dizionario, ComprimiFlate(Sottoinsieme.Programma));
  try
    Scrittore.ScriviOggetto(NumeroProgramma, 0, Flusso);
  finally
    Flusso.Free;
  end;

  Flusso := NuovoFlusso(MappaToUnicode(Sottoinsieme));
  try
    Scrittore.ScriviOggetto(NumeroUnicode, 0, Flusso);
  finally
    Flusso.Free;
  end;
end;

function EseguiTimbro(const Origine: TBytes; const Opzioni: TPdfTimbroOpzioni): TBytes;
var
  Sottoinsieme: TPdfSottoinsiemeFont;
  Incorporato: Boolean;
  Documento: TPdfDocumento;
  Scrittore: TPdfScrittoreIncrementale;
  Pagina: TPaginaTimbro;
  Riquadro: TRettangolo;
  Rotazione: Integer;
  NumeroFont: Integer;
  NumeroApertura: Integer;
  NumeroTimbro: Integer;
  NuovaPagina: TPdfValore;
  Risorse: TPdfValore;
  Risolte: TPdfValore;
  Contenuti: TPdfValore;
  Font: TPdfValore;
  Flusso: TPdfValore;
  NomeFont: string;
begin
  NuovaPagina := nil;
  Scrittore := nil;

  // Arial incorporato; se Windows non lo da' il timbro si fa lo stesso, con l'Helvetica standard
  Incorporato := False;
  if Opzioni.FontIncorporato then
    try
      Sottoinsieme := SottoinsiemeArial(CodiciUsati(Opzioni));
      Incorporato := True;
    except
      on EPdfFontIncorporato do
        Incorporato := False;
    end;

  Documento := TPdfDocumento.Create(Origine, True);
  try
    Pagina := PrimaPagina(Documento);

    if Pagina.CropBox <> nil then
      Riquadro := LeggiRettangolo(Documento, Pagina.CropBox, 'CropBox')
    else if Pagina.MediaBox <> nil then
      Riquadro := LeggiRettangolo(Documento, Pagina.MediaBox, 'MediaBox')
    else
      raise EPdfTimbro.Create('La prima pagina non ha /MediaBox ne'' propria ne'' ereditata');
    Rotazione := LeggiRotazione(Documento, Pagina.Rotate);

    Scrittore := TPdfScrittoreIncrementale.Create(Documento);
    NumeroFont := Scrittore.NuovoNumero;
    NumeroApertura := Scrittore.NuovoNumero;
    NumeroTimbro := Scrittore.NuovoNumero;

    NuovaPagina := Pagina.Dizionario.Clona;

    // Risorse: copia diretta se ereditate o assenti, oggetto riscritto se per
    // riferimento, modifica sul posto se dirette nella pagina
    if Pagina.RisorseEreditate or (Pagina.Risorse = nil) then
    begin
      Risolte := Risolvi(Documento, Pagina.Risorse);
      if Risolte = nil then
        Risorse := TPdfValore.NuovoDizionario
      else if Risolte.Tipo = ptDizionario then
        Risorse := Risolte.Clona
      else
        raise EPdfTimbro.Create('/Resources ereditate dalla prima pagina non sono un dizionario');
      NuovaPagina.Imposta('Resources', Risorse);
      NomeFont := AggiungiFont(Documento, Risorse, NumeroFont);
    end
    else if Pagina.Risorse.Tipo = ptRiferimento then
    begin
      Risolte := Risolvi(Documento, Pagina.Risorse);
      if (Risolte = nil) or (Risolte.Tipo <> ptDizionario) then
        raise EPdfTimbro.Create('/Resources della prima pagina non e'' un dizionario');
      Risorse := Risolte.Clona;
      try
        NomeFont := AggiungiFont(Documento, Risorse, NumeroFont);
        Scrittore.ScriviOggetto(Pagina.Risorse.Numero, Documento.Generazione(Pagina.Risorse.Numero), Risorse);
      finally
        Risorse.Free;
      end;
    end
    else
      NomeFont := AggiungiFont(Documento, NuovaPagina.Valore('Resources'), NumeroFont);

    // Contenuti: [ apertura "q", contenuti originali..., "Q" + timbro ]
    Contenuti := TPdfValore.NuovoArray;
    NuovaPagina.Imposta('Contents', Contenuti);
    Contenuti.Aggiungi(TPdfValore.Riferimento(NumeroApertura, 0));
    CopiaContenutiOriginali(Documento, Pagina.Dizionario.Valore('Contents'), Contenuti);
    Contenuti.Aggiungi(TPdfValore.Riferimento(NumeroTimbro, 0));

    Scrittore.ScriviOggetto(Pagina.Numero, Pagina.Generazione, NuovaPagina);

    if Incorporato then
      ScriviFontIncorporato(Scrittore, NumeroFont, Sottoinsieme)
    else
    begin
      Font := TPdfValore.NuovoDizionario;
      try
        Font.Imposta('Type', TPdfValore.Nome('Font'));
        Font.Imposta('Subtype', TPdfValore.Nome('Type1'));
        Font.Imposta('BaseFont', TPdfValore.Nome('Helvetica'));
        Font.Imposta('Encoding', TPdfValore.Nome('WinAnsiEncoding'));
        Scrittore.ScriviOggetto(NumeroFont, 0, Font);
      finally
        Font.Free;
      end;
    end;

    Flusso := NuovoFlusso(AperturaFlusso);
    try
      Scrittore.ScriviOggetto(NumeroApertura, 0, Flusso);
    finally
      Flusso.Free;
    end;

    Flusso := NuovoFlusso(ContenutoTimbro(Opzioni, NomeFont, Riquadro, Rotazione));
    try
      Scrittore.ScriviOggetto(NumeroTimbro, 0, Flusso);
    finally
      Flusso.Free;
    end;

    Scrittore.Concludi;
    Result := Scrittore.Risultato;
  finally
    NuovaPagina.Free;
    Scrittore.Free;
    Documento.Free;
  end;
end;

// ---------------------------------------------------------------------------
// Funzioni pubbliche
// ---------------------------------------------------------------------------

function TimbraPdfInMemoria(const Origine: TBytes; const Opzioni: TPdfTimbroOpzioni): TBytes;
begin
  ControllaOpzioni(Opzioni);
  if Length(Origine) = 0 then
    raise EPdfTimbro.Create('Il file non e'' un PDF: e'' vuoto');
  try
    Result := EseguiTimbro(Origine, Opzioni);
  except
    on EPdfTimbro do
      raise;
    on Errore: EPdfFormato do
      raise EPdfTimbro.CreateFmt('PDF non timbrabile: %s', [Errore.Message]);
    on Errore: Exception do
      raise EPdfTimbro.CreateFmt('PDF non leggibile: %s (%s)', [Errore.Message, Errore.ClassName]);
  end;
end;

procedure TimbraPdf(Origine, Destinazione: TStream; const Opzioni: TPdfTimbroOpzioni);
var
  Dati: TBytes;
  Uscita: TBytes;
begin
  if (Origine = nil) or (Destinazione = nil) then
    raise EPdfTimbro.Create('Stream di origine o di destinazione non assegnato');
  SetLength(Dati, Origine.Size);
  Origine.Position := 0;
  if Length(Dati) > 0 then
    Origine.ReadBuffer(Dati[0], Length(Dati));
  Uscita := TimbraPdfInMemoria(Dati, Opzioni);
  Destinazione.WriteBuffer(Uscita[0], Length(Uscita));
end;

procedure TimbraPdf(const FileOrigine, FileDestinazione: string; const Opzioni: TPdfTimbroOpzioni);
var
  Uscita: TBytes;
begin
  if not TFile.Exists(FileOrigine) then
    raise EPdfTimbro.CreateFmt('File da timbrare non trovato: %s', [FileOrigine]);
  Uscita := TimbraPdfInMemoria(TFile.ReadAllBytes(FileOrigine), Opzioni);
  TFile.WriteAllBytes(FileDestinazione, Uscita);
end;

end.
