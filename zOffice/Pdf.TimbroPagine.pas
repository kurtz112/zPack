// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-24
// ---------------------------------------------------------------------------
unit Pdf.TimbroPagine;

// Dicitura su TUTTE le pagine di un PDF esistente (per esempio "CAMPIONE - NON DEFINITIVO"), applicata con un
// aggiornamento incrementale come fa Pdf.Timbro per la prima pagina: i byte del file originale restano identici
// e in coda si accodano solo gli oggetti nuovi o cambiati, una nuova sezione della tabella dei riferimenti (xref)
// e un nuovo trailer con /Prev.
//
// Su ogni pagina si aggiungono, racchiusi in /Artifact BMC ... EMC (non entrano nell'ordine di lettura dei PDF
// con struttura):
//  - la dicitura in diagonale, grande, a contorno rosso e senza riempimento: copre solo il tratto delle lettere
//    e lascia leggibile cio' che sta sotto;
//  - una riga rossa piena in basso a sinistra (facoltativa).
// Il font e' l'Helvetica standard con codifica WinAnsiEncoding, non incorporato: un PDF/A timbrato non resta
// conforme a PDF/A. Il file originale non si tocca: si lavora su una copia in memoria.
//
// Unit nuova e separata da Pdf.Timbro (che timbra solo la prima pagina e resta com'e'): ne riusa solo le funzioni
// pubbliche di misura e codifica del testo. Lettura e scrittura passano da Pdf.Oggetti (lettura rigorosa e
// scrittore incrementale). Non gestiti, con EPdfTimbroPagine e nessun byte scritto: PDF cifrati (/Encrypt), xref
// in forma di flusso (/Type /XRef), file ibridi (/XRefStm), file troncati o danneggiati, pagine senza /MediaBox.

interface

uses
  System.SysUtils,
  System.Classes;

type
  EPdfTimbroPagine = class(Exception);

  TPdfTimbroPagineOpzioni = record
    // Dicitura in diagonale al centro di ogni pagina; i caratteri fuori da WinAnsi (cp1252) diventano "?"
    Dicitura: string;
    // Riga rossa in basso a sinistra su ogni pagina; vuota = nessuna riga
    RigaInferiore: string;
    // Corpo della riga inferiore in punti
    DimensioneRiga: Double;
    // Distanza della riga inferiore dai bordi sinistro e basso, in millimetri
    DistanzaMm: Double;
    // Spessore del contorno della dicitura in punti
    SpessoreContorno: Double;
    class function Predefinite: TPdfTimbroPagineOpzioni; static;
  end;

// Dicitura su tutte le pagine; restituisce il PDF nuovo. L'origine non si modifica.
function TimbraTuttePagineInMemoria(const Origine: TBytes; const Opzioni: TPdfTimbroPagineOpzioni): TBytes;

implementation

uses
  System.Math,
  System.Generics.Collections,
  Pdf.Oggetti,
  Pdf.Timbro;

const
  MillimetriInPunti = 72 / 25.4;
  ProfonditaMassimaAlbero = 64;
  PagineMassime = 5000;
  // Quota della diagonale della pagina occupata dalla dicitura, e limite del corpo rispetto al lato corto
  QuotaDiagonale = 0.75;
  QuotaLatoCorto = 0.16;
  AperturaFlusso = 'q'#10;

type
  TRettangolo = record
    Sinistra: Double;
    Basso: Double;
    Destra: Double;
    Alto: Double;
  end;

  // Pagina con gli attributi ereditabili gia' raccolti
  TPagina = record
    Numero: Integer;
    Generazione: Integer;
    Dizionario: TPdfValore;
    Risorse: TPdfValore;
    MediaBox: TPdfValore;
    CropBox: TPdfValore;
    Rotate: TPdfValore;
    RisorseEreditate: Boolean;
  end;

class function TPdfTimbroPagineOpzioni.Predefinite: TPdfTimbroPagineOpzioni;
begin
  Result.Dicitura := 'CAMPIONE - NON DEFINITIVO';
  Result.RigaInferiore := '';
  Result.DimensioneRiga := 9;
  Result.DistanzaMm := 8;
  Result.SpessoreContorno := 1.2;
end;

// ---------------------------------------------------------------------------
// Utilita'
// ---------------------------------------------------------------------------

function TestoInByte(const Testo: string): TBytes;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Testo));
  for Indice := 1 to Length(Testo) do
  begin
    if Ord(Testo[Indice]) > 255 then
      raise EPdfTimbroPagine.Create('Errore interno: carattere non rappresentabile in un byte nel testo da scrivere');
    Result[Indice - 1] := Byte(Ord(Testo[Indice]));
  end;
end;

function FormattaNumero(Valore: Double): string;
var
  Formato: TFormatSettings;
begin
  Formato := TFormatSettings.Invariant;
  Result := FormatFloat('0.####', Valore, Formato);
  if (Result = '-0') or (Result = '') then
    Result := '0';
end;

// Stringa letterale PDF (tra parentesi): protegge parentesi e barra rovesciata, codici fuori dall'ASCII stampabile in ottale
function StringaPdf(const Codici: TBytes): string;
var
  Codice: Byte;
  Costruttore: TStringBuilder;
begin
  Costruttore := TStringBuilder.Create;
  try
    Costruttore.Append('(');
    for Codice in Codici do
      if (Codice = Ord('(')) or (Codice = Ord(')')) or (Codice = Ord('\')) then
        Costruttore.Append('\').Append(Char(Codice))
      else if (Codice < 32) or (Codice > 126) then
        Costruttore.Append('\').Append(IntToStr(Codice shr 6)).Append(IntToStr((Codice shr 3) and 7)).Append(IntToStr(Codice and 7))
      else
        Costruttore.Append(Char(Codice));
    Costruttore.Append(')');
    Result := Costruttore.ToString;
  finally
    Costruttore.Free;
  end;
end;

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
      raise EPdfTimbroPagine.Create('Catena di riferimenti troppo lunga o circolare');
    Result := Documento.Oggetto(Result.Numero);
  end;
end;

// ---------------------------------------------------------------------------
// Pagine del documento
// ---------------------------------------------------------------------------

procedure RaccogliPagine(Documento: TPdfDocumento; Riferimento: TPdfValore; Ereditati: TPagina; Profondita: Integer; Elenco: TList<TPagina>);
var
  Nodo: TPdfValore;
  Tipo: TPdfValore;
  Figli: TPdfValore;
  Indice: Integer;
  EPagina: Boolean;
  Trovata: TPagina;
begin
  if Profondita > ProfonditaMassimaAlbero then
    raise EPdfTimbroPagine.Create('Albero delle pagine troppo profondo o circolare');
  Nodo := Documento.Oggetto(Riferimento.Numero);
  if (Nodo = nil) or (Nodo.Tipo <> ptDizionario) then
    raise EPdfTimbroPagine.CreateFmt('Il nodo %d dell''albero delle pagine manca o non e'' un dizionario', [Riferimento.Numero]);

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
    if Elenco.Count >= PagineMassime then
      raise EPdfTimbroPagine.CreateFmt('Il documento ha piu'' di %d pagine: non si timbra', [PagineMassime]);
    Trovata := Ereditati;
    Trovata.Numero := Riferimento.Numero;
    Trovata.Generazione := Documento.Generazione(Riferimento.Numero);
    Trovata.Dizionario := Nodo;
    Trovata.RisorseEreditate := Nodo.Valore('Resources') = nil;
    Elenco.Add(Trovata);
    Exit;
  end;

  if (Figli = nil) or (Figli.Tipo <> ptArray) then
    Exit;
  for Indice := 0 to Figli.Conteggio - 1 do
  begin
    if Figli.Elemento(Indice).Tipo <> ptRiferimento then
      raise EPdfTimbroPagine.CreateFmt('/Kids del nodo %d contiene un elemento che non e'' un riferimento', [Riferimento.Numero]);
    RaccogliPagine(Documento, Figli.Elemento(Indice), Ereditati, Profondita + 1, Elenco);
  end;
end;

procedure TrovaPagine(Documento: TPdfDocumento; Elenco: TList<TPagina>);
var
  Catalogo: TPdfValore;
  Radice: TPdfValore;
begin
  Catalogo := Risolvi(Documento, Documento.Trailer.Valore('Root'));
  if (Catalogo = nil) or (Catalogo.Tipo <> ptDizionario) then
    raise EPdfTimbroPagine.Create('Il catalogo del documento (/Root) manca o non e'' un dizionario');
  Radice := Catalogo.Valore('Pages');
  if (Radice = nil) or (Radice.Tipo <> ptRiferimento) then
    raise EPdfTimbroPagine.Create('Il catalogo del documento non contiene l''albero delle pagine (/Pages)');
  RaccogliPagine(Documento, Radice, Default(TPagina), 0, Elenco);
  if Elenco.Count = 0 then
    raise EPdfTimbroPagine.Create('Nessuna pagina trovata nel documento');
end;

function LeggiRettangolo(Documento: TPdfDocumento; Valore: TPdfValore; const Nome: string; NumeroPagina: Integer): TRettangolo;
var
  Lista: TPdfValore;
  Numeri: array[0..3] of Double;
  Indice: Integer;
begin
  Lista := Risolvi(Documento, Valore);
  if (Lista = nil) or (Lista.Tipo <> ptArray) or (Lista.Conteggio <> 4) then
    raise EPdfTimbroPagine.CreateFmt('/%s della pagina %d non valido', [Nome, NumeroPagina]);
  for Indice := 0 to 3 do
  begin
    Valore := Risolvi(Documento, Lista.Elemento(Indice));
    if (Valore = nil) or (Valore.Tipo <> ptNumero) then
      raise EPdfTimbroPagine.CreateFmt('/%s della pagina %d non valido', [Nome, NumeroPagina]);
    Numeri[Indice] := Valore.ComeNumero;
  end;
  Result.Sinistra := Min(Numeri[0], Numeri[2]);
  Result.Destra := Max(Numeri[0], Numeri[2]);
  Result.Basso := Min(Numeri[1], Numeri[3]);
  Result.Alto := Max(Numeri[1], Numeri[3]);
  if (Result.Destra - Result.Sinistra <= 0) or (Result.Alto - Result.Basso <= 0) then
    raise EPdfTimbroPagine.CreateFmt('/%s della pagina %d ha area nulla', [Nome, NumeroPagina]);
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

// ---------------------------------------------------------------------------
// Contenuto della dicitura
// ---------------------------------------------------------------------------

procedure ControllaOpzioni(const Opzioni: TPdfTimbroPagineOpzioni);
begin
  if Trim(Opzioni.Dicitura) = '' then
    raise EPdfTimbroPagine.Create('La dicitura da stampare sulle pagine e'' vuota');
  if not (Opzioni.DimensioneRiga > 0) then
    raise EPdfTimbroPagine.Create('Il corpo della riga inferiore deve essere maggiore di zero');
  if not (Opzioni.DistanzaMm >= 0) then
    raise EPdfTimbroPagine.Create('La distanza della riga inferiore dai bordi non puo'' essere negativa');
  if not (Opzioni.SpessoreContorno > 0) then
    raise EPdfTimbroPagine.Create('Lo spessore del contorno deve essere maggiore di zero');
end;

// Testo del flusso della dicitura. Si ragiona nelle coordinate della pagina come la vede l'utente (origine in basso
// a sinistra, dopo /Rotate) e una matrice "cm" le porta nello spazio della pagina.
function ContenutoDicitura(const Opzioni: TPdfTimbroPagineOpzioni; const NomeFont: string; const Riquadro: TRettangolo; Rotazione: Integer): string;
var
  Matrice: array[0..5] of Double;
  LarghezzaVista: Double;
  AltezzaVista: Double;
  Diagonale: Double;
  Angolo: Double;
  Corpo: Double;
  LarghezzaPerPunto: Double;
  LarghezzaTesto: Double;
  Distanza: Double;
  Indice: Integer;
  Costruttore: TStringBuilder;
begin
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

  // Da coordinate della vista (u, v) a coordinate della pagina (x, y): /Rotate ruota la vista in senso orario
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

  // Dicitura lungo la diagonale della pagina, con il corpo che la fa occupare una parte della diagonale
  Diagonale := Sqrt(Sqr(LarghezzaVista) + Sqr(AltezzaVista));
  Angolo := ArcTan2(AltezzaVista, LarghezzaVista);
  LarghezzaPerPunto := LarghezzaTestoHelvetica(Opzioni.Dicitura, 1);
  if LarghezzaPerPunto <= 0 then
    raise EPdfTimbroPagine.Create('La dicitura non ha caratteri misurabili');
  Corpo := Min(QuotaDiagonale * Diagonale / LarghezzaPerPunto, QuotaLatoCorto * Min(LarghezzaVista, AltezzaVista));
  LarghezzaTesto := LarghezzaPerPunto * Corpo;

  Costruttore := TStringBuilder.Create;
  try
    // A capo iniziale: il contenuto originale che precede potrebbe non finire con uno spazio
    Costruttore.Append(#10'Q'#10'q'#10);
    Costruttore.Append('/Artifact BMC'#10);
    for Indice := 0 to 5 do
      Costruttore.Append(FormattaNumero(Matrice[Indice])).Append(' ');
    Costruttore.Append('cm'#10);

    // Dicitura diagonale: solo contorno rosso (modo di resa 1), nessun riempimento
    Costruttore.Append('q'#10);
    Costruttore.Append(FormattaNumero(Cos(Angolo))).Append(' ').Append(FormattaNumero(Sin(Angolo))).Append(' ')
      .Append(FormattaNumero(-Sin(Angolo))).Append(' ').Append(FormattaNumero(Cos(Angolo))).Append(' ')
      .Append(FormattaNumero(LarghezzaVista / 2)).Append(' ').Append(FormattaNumero(AltezzaVista / 2)).Append(' cm'#10);
    Costruttore.Append('1 Tr 1 0 0 RG ').Append(FormattaNumero(Opzioni.SpessoreContorno)).Append(' w'#10);
    Costruttore.Append('BT'#10'/').Append(NomeFont).Append(' ').Append(FormattaNumero(Corpo)).Append(' Tf'#10);
    Costruttore.Append('1 0 0 1 ').Append(FormattaNumero(-LarghezzaTesto / 2)).Append(' ').Append(FormattaNumero(-Corpo * 0.35))
      .Append(' Tm ').Append(StringaPdf(CodificaWinAnsi(Opzioni.Dicitura))).Append(' Tj'#10'ET'#10);
    Costruttore.Append('Q'#10);

    // Riga inferiore piena, in basso a sinistra
    if Trim(Opzioni.RigaInferiore) <> '' then
    begin
      Distanza := Opzioni.DistanzaMm * MillimetriInPunti;
      Costruttore.Append('1 0 0 rg'#10'BT'#10'/').Append(NomeFont).Append(' ').Append(FormattaNumero(Opzioni.DimensioneRiga)).Append(' Tf'#10);
      Costruttore.Append('1 0 0 1 ').Append(FormattaNumero(Distanza)).Append(' ').Append(FormattaNumero(Distanza))
        .Append(' Tm ').Append(StringaPdf(CodificaWinAnsi(Opzioni.RigaInferiore))).Append(' Tj'#10'ET'#10);
    end;

    Costruttore.Append('EMC'#10'Q'#10);
    Result := Costruttore.ToString;
  finally
    Costruttore.Free;
  end;
end;

function NuovoFlusso(const Contenuto: string): TPdfValore;
begin
  Result := TPdfValore.Flusso(TPdfValore.NuovoDizionario, TestoInByte(Contenuto));
end;

// Aggiunge il font al dizionario delle risorse (gia' copiato) e restituisce il nome scelto. Un /Font per
// riferimento diventa una copia diretta: l'oggetto originale, che altre pagine possono condividere, resta com'e'.
function AggiungiFont(Documento: TPdfDocumento; Risorse: TPdfValore; NumeroFont: Integer): string;
var
  Font: TPdfValore;
  FontDiretto: TPdfValore;
  Risolto: TPdfValore;
  Indice: Integer;
begin
  if (Risorse = nil) or (Risorse.Tipo <> ptDizionario) then
    raise EPdfTimbroPagine.Create('/Resources di una pagina non e'' un dizionario');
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
      raise EPdfTimbroPagine.Create('/Font delle risorse di una pagina non e'' un dizionario');
    FontDiretto := Risolto.Clona;
    // Imposta libera il riferimento sostituito
    Risorse.Imposta('Font', FontDiretto);
  end
  else if Font.Tipo = ptDizionario then
    FontDiretto := Font
  else
    raise EPdfTimbroPagine.Create('/Font delle risorse di una pagina non e'' un dizionario');

  Indice := 1;
  while FontDiretto.Valore(RawByteString('ZCampioneF' + IntToStr(Indice))) <> nil do
    Inc(Indice);
  Result := 'ZCampioneF' + IntToStr(Indice);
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
      raise EPdfTimbroPagine.Create('/Contents di una pagina punta a un oggetto assente');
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
    raise EPdfTimbroPagine.Create('/Contents di una pagina non valido');
end;

function EseguiTimbro(const Origine: TBytes; const Opzioni: TPdfTimbroPagineOpzioni): TBytes;
var
  Documento: TPdfDocumento;
  Scrittore: TPdfScrittoreIncrementale;
  Pagine: TList<TPagina>;
  RisorseGiaScritte: TDictionary<Integer, string>;
  Pagina: TPagina;
  Riquadro: TRettangolo;
  Rotazione: Integer;
  NumeroFont: Integer;
  NumeroApertura: Integer;
  NumeroDicitura: Integer;
  NuovaPagina: TPdfValore;
  Risorse: TPdfValore;
  Risolte: TPdfValore;
  Contenuti: TPdfValore;
  Font: TPdfValore;
  Flusso: TPdfValore;
  NomeFont: string;
begin
  Scrittore := nil;
  Pagine := TList<TPagina>.Create;
  RisorseGiaScritte := TDictionary<Integer, string>.Create;
  Documento := TPdfDocumento.Create(Origine, True);
  try
    TrovaPagine(Documento, Pagine);

    Scrittore := TPdfScrittoreIncrementale.Create(Documento);
    // Font e apertura "q" sono comuni a tutte le pagine
    NumeroFont := Scrittore.NuovoNumero;
    NumeroApertura := Scrittore.NuovoNumero;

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

    Flusso := NuovoFlusso(AperturaFlusso);
    try
      Scrittore.ScriviOggetto(NumeroApertura, 0, Flusso);
    finally
      Flusso.Free;
    end;

    for Pagina in Pagine do
    begin
      if Pagina.CropBox <> nil then
        Riquadro := LeggiRettangolo(Documento, Pagina.CropBox, 'CropBox', Pagina.Numero)
      else if Pagina.MediaBox <> nil then
        Riquadro := LeggiRettangolo(Documento, Pagina.MediaBox, 'MediaBox', Pagina.Numero)
      else
        raise EPdfTimbroPagine.CreateFmt('La pagina %d non ha /MediaBox ne'' propria ne'' ereditata', [Pagina.Numero]);
      Rotazione := LeggiRotazione(Documento, Pagina.Rotate);

      NumeroDicitura := Scrittore.NuovoNumero;
      NuovaPagina := Pagina.Dizionario.Clona;
      try
        // Risorse: copia diretta se ereditate o assenti, oggetto riscritto una volta sola se per riferimento
        // (puo' essere condiviso da piu' pagine), modifica sul posto se dirette nella pagina
        if Pagina.RisorseEreditate or (Pagina.Risorse = nil) then
        begin
          Risolte := Risolvi(Documento, Pagina.Risorse);
          if Risolte = nil then
            Risorse := TPdfValore.NuovoDizionario
          else if Risolte.Tipo = ptDizionario then
            Risorse := Risolte.Clona
          else
            raise EPdfTimbroPagine.CreateFmt('/Resources ereditate dalla pagina %d non sono un dizionario', [Pagina.Numero]);
          NuovaPagina.Imposta('Resources', Risorse);
          NomeFont := AggiungiFont(Documento, Risorse, NumeroFont);
        end
        else if Pagina.Risorse.Tipo = ptRiferimento then
        begin
          if not RisorseGiaScritte.TryGetValue(Pagina.Risorse.Numero, NomeFont) then
          begin
            Risolte := Risolvi(Documento, Pagina.Risorse);
            if (Risolte = nil) or (Risolte.Tipo <> ptDizionario) then
              raise EPdfTimbroPagine.CreateFmt('/Resources della pagina %d non e'' un dizionario', [Pagina.Numero]);
            Risorse := Risolte.Clona;
            try
              NomeFont := AggiungiFont(Documento, Risorse, NumeroFont);
              Scrittore.ScriviOggetto(Pagina.Risorse.Numero, Documento.Generazione(Pagina.Risorse.Numero), Risorse);
            finally
              Risorse.Free;
            end;
            RisorseGiaScritte.Add(Pagina.Risorse.Numero, NomeFont);
          end;
        end
        else
          NomeFont := AggiungiFont(Documento, NuovaPagina.Valore('Resources'), NumeroFont);

        // Contenuti: [ apertura "q", contenuti originali..., "Q" + dicitura ]
        Contenuti := TPdfValore.NuovoArray;
        NuovaPagina.Imposta('Contents', Contenuti);
        Contenuti.Aggiungi(TPdfValore.Riferimento(NumeroApertura, 0));
        CopiaContenutiOriginali(Documento, Pagina.Dizionario.Valore('Contents'), Contenuti);
        Contenuti.Aggiungi(TPdfValore.Riferimento(NumeroDicitura, 0));

        Scrittore.ScriviOggetto(Pagina.Numero, Pagina.Generazione, NuovaPagina);
      finally
        NuovaPagina.Free;
      end;

      Flusso := NuovoFlusso(ContenutoDicitura(Opzioni, NomeFont, Riquadro, Rotazione));
      try
        Scrittore.ScriviOggetto(NumeroDicitura, 0, Flusso);
      finally
        Flusso.Free;
      end;
    end;

    Scrittore.Concludi;
    Result := Scrittore.Risultato;
  finally
    Scrittore.Free;
    Documento.Free;
    RisorseGiaScritte.Free;
    Pagine.Free;
  end;
end;

function TimbraTuttePagineInMemoria(const Origine: TBytes; const Opzioni: TPdfTimbroPagineOpzioni): TBytes;
begin
  ControllaOpzioni(Opzioni);
  if Length(Origine) = 0 then
    raise EPdfTimbroPagine.Create('Il file non e'' un PDF: e'' vuoto');
  try
    Result := EseguiTimbro(Origine, Opzioni);
  except
    on EPdfTimbroPagine do
      raise;
    on Errore: EPdfFormato do
      raise EPdfTimbroPagine.CreateFmt('PDF non timbrabile: %s', [Errore.Message]);
    on Errore: Exception do
      raise EPdfTimbroPagine.CreateFmt('PDF non leggibile: %s (%s)', [Errore.Message, Errore.ClassName]);
  end;
end;

end.
