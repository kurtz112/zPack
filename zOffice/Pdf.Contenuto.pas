// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-11
// ---------------------------------------------------------------------------
unit Pdf.Contenuto;

// Analisi del flusso di contenuto di una pagina: scompone gli operatori,
// segue lo stato grafico (matrici, carattere, dimensione) e raccoglie le
// "unita'" di contenuto visibile, cioe' i punti in cui il correttore deve
// racchiudere gli operatori in BDC/EMC:
//  - ogni operatore che mostra testo (Tj, TJ, ', "), con posizione, dimensione
//    e testo Unicode ricavato dalla mappa ToUnicode;
//  - ogni tracciato (dalla costruzione all'operatore di pittura);
//  - ogni immagine o modulo disegnato con Do, ogni sfumatura, ogni immagine in linea.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Pdf.Oggetti;

type
  TPdfMatrice = record
    A, B, C, D, E, F: Double;
    class function Identita: TPdfMatrice; static;
    class function Crea(A, B, C, D, E, F: Double): TPdfMatrice; static;
    class function Traslazione(X, Y: Double): TPdfMatrice; static;
    // Self seguita da Altra (convenzione PDF: vettore riga per matrice)
    function Per(const Altra: TPdfMatrice): TPdfMatrice;
    procedure Trasforma(X, Y: Double; out RisultatoX, RisultatoY: Double);
    function ScalaVerticale: Double;
  end;

  TPdfIstruzione = class
  public
    Operatore: RawByteString;
    Operandi: TObjectList<TPdfValore>;
    Inizio: Integer;
    Fine: Integer;
    constructor Create;
    destructor Destroy; override;
    function Numero(Indice: Integer): Double;
  end;

  TPdfTipoUnita = (tuTesto, tuTracciato, tuImmagine, tuModulo, tuSfumatura, tuImmagineInLinea);

  TPdfRuolo = (prNessuno, prArtefatto, prParagrafo, prTitolo1, prTitolo2, prTitolo3, prTitolo4, prTitolo5, prTitolo6, prFigura,
    // celle di tabella (intestazione e dato), solo da regole per zona
    prIntestazioneCella, prCella);

  TPdfUnita = class
  public
    Tipo: TPdfTipoUnita;
    IndiceInizio: Integer;
    IndiceFine: Integer;
    Testo: string;
    InizioX: Double;
    FineX: Double;
    Linea: Double;
    Sinistra, Basso, Destra, Alto: Double;
    Dimensione: Double;
    Grassetto: Boolean;
    NomeRisorsa: RawByteString;
    // assegnati dal correttore
    Ruolo: TPdfRuolo;
    Elemento: Integer;
    MCID: Integer;
    constructor Create;
  end;

  TPdfCarattere = class
  private
    FComposito: Boolean;
    FLarghezze: TDictionary<Integer, Double>;
    FLarghezzaPredefinita: Double;
    FUnicode: TDictionary<Integer, string>;
    FGrassetto: Boolean;
    procedure LeggiToUnicode(const Dati: TBytes);
  public
    constructor Create(Documento: TPdfDocumento; Dizionario: TPdfValore);
    destructor Destroy; override;
    function Larghezza(Codice: Integer): Double;
    function Testo(Codice: Integer): string;
    property Composito: Boolean read FComposito;
    property Grassetto: Boolean read FGrassetto;
  end;

  TPdfPaginaAnalizzata = class
  private
    FDocumento: TPdfDocumento;
    FRisorse: TPdfValore;
    FCaratteri: TObjectDictionary<Integer, TPdfCarattere>;
    FCaratteriDiretti: TObjectList<TPdfCarattere>;
    FDati: TBytes;
    FIstruzioni: TObjectList<TPdfIstruzione>;
    FUnita: TObjectList<TPdfUnita>;
    FMarcatureEsistenti: Integer;
    procedure Scomponi;
    procedure Interpreta;
    function Carattere(const Nome: RawByteString): TPdfCarattere;
    function TipoOggettoEsterno(const Nome: RawByteString): RawByteString;
  public
    constructor Create(Documento: TPdfDocumento; Pagina: TPdfValore; Caratteri: TObjectDictionary<Integer, TPdfCarattere>);
    destructor Destroy; override;
    property Dati: TBytes read FDati;
    property Istruzioni: TObjectList<TPdfIstruzione> read FIstruzioni;
    property Unita: TObjectList<TPdfUnita> read FUnita;
    property MarcatureEsistenti: Integer read FMarcatureEsistenti;
  end;

// Valore ereditabile di una pagina (Resources, MediaBox...), risalendo /Parent.
function ValoreEreditato(Documento: TPdfDocumento; Pagina: TPdfValore; const Chiave: RawByteString): TPdfValore;

implementation

uses
  System.Math;

// TPdfMatrice

class function TPdfMatrice.Identita: TPdfMatrice;
begin
  result := Crea(1, 0, 0, 1, 0, 0);
end;

class function TPdfMatrice.Crea(A, B, C, D, E, F: Double): TPdfMatrice;
begin
  result.A := A;
  result.B := B;
  result.C := C;
  result.D := D;
  result.E := E;
  result.F := F;
end;

class function TPdfMatrice.Traslazione(X, Y: Double): TPdfMatrice;
begin
  result := Crea(1, 0, 0, 1, X, Y);
end;

function TPdfMatrice.Per(const Altra: TPdfMatrice): TPdfMatrice;
begin
  result.A := A * Altra.A + B * Altra.C;
  result.B := A * Altra.B + B * Altra.D;
  result.C := C * Altra.A + D * Altra.C;
  result.D := C * Altra.B + D * Altra.D;
  result.E := E * Altra.A + F * Altra.C + Altra.E;
  result.F := E * Altra.B + F * Altra.D + Altra.F;
end;

procedure TPdfMatrice.Trasforma(X, Y: Double; out RisultatoX, RisultatoY: Double);
begin
  RisultatoX := X * A + Y * C + E;
  RisultatoY := X * B + Y * D + F;
end;

function TPdfMatrice.ScalaVerticale: Double;
begin
  result := Sqrt(C * C + D * D);
end;

// TPdfIstruzione

constructor TPdfIstruzione.Create;
begin
  inherited Create;
  Operandi := TObjectList<TPdfValore>.Create(True);
end;

destructor TPdfIstruzione.Destroy;
begin
  Operandi.Free;
  inherited;
end;

function TPdfIstruzione.Numero(Indice: Integer): Double;
begin
  if (Indice >= 0) and (Indice < Operandi.Count) then
    result := Operandi[Indice].ComeNumero
  else
    result := 0;
end;

// TPdfUnita

constructor TPdfUnita.Create;
begin
  inherited Create;
  Elemento := -1;
  MCID := -1;
end;

// TPdfCarattere

constructor TPdfCarattere.Create(Documento: TPdfDocumento; Dizionario: TPdfValore);
var
  Discendente: TPdfValore;
  Larghezze: TPdfValore;
  Indice, Codice, Ultimo, Posizione: Integer;
  Elemento: TPdfValore;
  Primo: Integer;
  NomeBase: string;
  ToUnicode: TPdfValore;
  Descrittore: TPdfValore;
begin
  inherited Create;
  FLarghezze := TDictionary<Integer, Double>.Create;
  FUnicode := TDictionary<Integer, string>.Create;
  FLarghezzaPredefinita := 1000;
  FComposito := Dizionario.Valore('Subtype').EIlNome('Type0');
  if Dizionario.Valore('BaseFont') <> nil then
    NomeBase := string(Dizionario.Valore('BaseFont').Testo);
  FGrassetto := Pos('BOLD', UpperCase(NomeBase)) > 0;
  if FComposito then
  begin
    Discendente := Documento.Risolvi(Dizionario.Valore('DescendantFonts'));
    if (Discendente <> nil) and (Discendente.Conteggio > 0) then
    begin
      Discendente := Documento.Risolvi(Discendente.Elemento(0));
      if Discendente.Valore('DW') <> nil then
        FLarghezzaPredefinita := Documento.Risolvi(Discendente.Valore('DW')).ComeNumero;
      Larghezze := Documento.Risolvi(Discendente.Valore('W'));
      if Larghezze <> nil then
      begin
        Indice := 0;
        while Indice < Larghezze.Conteggio - 1 do
        begin
          Codice := Larghezze.Elemento(Indice).ComeIntero;
          Elemento := Documento.Risolvi(Larghezze.Elemento(Indice + 1));
          if Elemento.Tipo = ptArray then
          begin
            for Posizione := 0 to Elemento.Conteggio - 1 do
              FLarghezze.AddOrSetValue(Codice + Posizione, Elemento.Elemento(Posizione).ComeNumero);
            Inc(Indice, 2);
          end
          else
          begin
            if Indice + 2 >= Larghezze.Conteggio then
              Break;
            Ultimo := Elemento.ComeIntero;
            for Posizione := Codice to Min(Ultimo, Codice + 65535) do
              FLarghezze.AddOrSetValue(Posizione, Larghezze.Elemento(Indice + 2).ComeNumero);
            Inc(Indice, 3);
          end;
        end;
      end;
    end;
  end
  else
  begin
    FLarghezzaPredefinita := 500;
    Descrittore := Documento.Risolvi(Dizionario.Valore('FontDescriptor'));
    if (Descrittore <> nil) and (Descrittore.Valore('MissingWidth') <> nil) then
      FLarghezzaPredefinita := Descrittore.Valore('MissingWidth').ComeNumero;
    Larghezze := Documento.Risolvi(Dizionario.Valore('Widths'));
    if (Larghezze <> nil) and (Dizionario.Valore('FirstChar') <> nil) then
    begin
      Primo := Dizionario.Valore('FirstChar').ComeIntero;
      for Indice := 0 to Larghezze.Conteggio - 1 do
        FLarghezze.AddOrSetValue(Primo + Indice, Documento.Risolvi(Larghezze.Elemento(Indice)).ComeNumero);
    end;
  end;
  ToUnicode := Documento.Risolvi(Dizionario.Valore('ToUnicode'));
  if (ToUnicode <> nil) and (ToUnicode.Tipo = ptFlusso) then
    LeggiToUnicode(Documento.DatiFlusso(ToUnicode));
end;

destructor TPdfCarattere.Destroy;
begin
  FUnicode.Free;
  FLarghezze.Free;
  inherited;
end;

function CodiceDaByte(const Dati: TBytes): Integer;
var
  Indice: Integer;
begin
  result := 0;
  for Indice := 0 to High(Dati) do
    result := result * 256 + Dati[Indice];
end;

function TestoDaUtf16(const Dati: TBytes): string;
begin
  if Length(Dati) >= 2 then
    result := TEncoding.BigEndianUnicode.GetString(Dati)
  else if Length(Dati) = 1 then
    result := Char(Dati[0])
  else
    result := '';
end;

procedure TPdfCarattere.LeggiToUnicode(const Dati: TBytes);
var
  Analizzatore: TPdfAnalizzatore;
  Valore, Origine, Fine, Destinazione: TPdfValore;
  Sezione: RawByteString;
  Codice, Ultimo, Indice: Integer;
  Base: TBytes;
  Unita: Integer;
begin
  Analizzatore := TPdfAnalizzatore.Create(Dati, 0, Length(Dati), False);
  try
    Sezione := '';
    while not Analizzatore.Finito do
    begin
      Valore := Analizzatore.LeggiValore;
      if Valore = nil then
        Break;
      try
        if Valore.Tipo = ptOperatore then
        begin
          if (Valore.Testo = 'beginbfchar') or (Valore.Testo = 'beginbfrange') then
            Sezione := Valore.Testo
          else if (Valore.Testo = 'endbfchar') or (Valore.Testo = 'endbfrange') then
            Sezione := '';
          Continue;
        end;
        if (Sezione = 'beginbfchar') and (Valore.Tipo = ptStringa) then
        begin
          Destinazione := Analizzatore.LeggiValore;
          try
            if (Destinazione <> nil) and (Destinazione.Tipo = ptStringa) then
              FUnicode.AddOrSetValue(CodiceDaByte(Valore.Dati), TestoDaUtf16(Destinazione.Dati));
          finally
            Destinazione.Free;
          end;
        end
        else if (Sezione = 'beginbfrange') and (Valore.Tipo = ptStringa) then
        begin
          Origine := Valore;
          Fine := Analizzatore.LeggiValore;
          Destinazione := Analizzatore.LeggiValore;
          try
            if (Fine = nil) or (Destinazione = nil) then
              Break;
            Codice := CodiceDaByte(Origine.Dati);
            Ultimo := CodiceDaByte(Fine.Dati);
            if Ultimo - Codice > 65535 then
              Ultimo := Codice + 65535;
            if Destinazione.Tipo = ptArray then
            begin
              for Indice := 0 to Min(Destinazione.Conteggio - 1, Ultimo - Codice) do
                FUnicode.AddOrSetValue(Codice + Indice, TestoDaUtf16(Destinazione.Elemento(Indice).Dati));
            end
            else if Destinazione.Tipo = ptStringa then
            begin
              Base := Copy(Destinazione.Dati);
              for Indice := Codice to Ultimo do
              begin
                FUnicode.AddOrSetValue(Indice, TestoDaUtf16(Base));
                // incrementa l'ultima unita' UTF-16
                if Length(Base) >= 2 then
                begin
                  Unita := Base[High(Base) - 1] * 256 + Base[High(Base)] + 1;
                  Base[High(Base) - 1] := (Unita shr 8) and $FF;
                  Base[High(Base)] := Unita and $FF;
                end;
              end;
            end;
          finally
            Fine.Free;
            Destinazione.Free;
          end;
        end;
      finally
        Valore.Free;
      end;
    end;
  finally
    Analizzatore.Free;
  end;
end;

function TPdfCarattere.Larghezza(Codice: Integer): Double;
begin
  if not FLarghezze.TryGetValue(Codice, result) then
    result := FLarghezzaPredefinita;
end;

function TPdfCarattere.Testo(Codice: Integer): string;
var
  Byte: TBytes;
begin
  if FUnicode.TryGetValue(Codice, result) then
    exit;
  if FComposito then
    result := ''
  else
  begin
    SetLength(Byte, 1);
    Byte[0] := Codice and $FF;
    result := TEncoding.ANSI.GetString(Byte);
  end;
end;

// funzioni

function ValoreEreditato(Documento: TPdfDocumento; Pagina: TPdfValore; const Chiave: RawByteString): TPdfValore;
var
  Nodo: TPdfValore;
  Profondita: Integer;
begin
  Nodo := Pagina;
  Profondita := 0;
  while (Nodo <> nil) and (Profondita < 64) do
  begin
    result := Documento.Risolvi(Nodo.Valore(Chiave));
    if result <> nil then
      exit;
    Nodo := Documento.Risolvi(Nodo.Valore('Parent'));
    Inc(Profondita);
  end;
  result := nil;
end;

// TPdfPaginaAnalizzata

constructor TPdfPaginaAnalizzata.Create(Documento: TPdfDocumento; Pagina: TPdfValore; Caratteri: TObjectDictionary<Integer, TPdfCarattere>);
var
  Contenuti: TPdfValore;
  Flusso: TPdfValore;
  Indice: Integer;
  Insieme: TBytesStream;
  Parte: TBytes;
begin
  inherited Create;
  FDocumento := Documento;
  FCaratteri := Caratteri;
  FCaratteriDiretti := TObjectList<TPdfCarattere>.Create(True);
  FIstruzioni := TObjectList<TPdfIstruzione>.Create(True);
  FUnita := TObjectList<TPdfUnita>.Create(True);
  FRisorse := ValoreEreditato(Documento, Pagina, 'Resources');

  Insieme := TBytesStream.Create;
  try
    Contenuti := Documento.Risolvi(Pagina.Valore('Contents'));
    if Contenuti <> nil then
    begin
      if Contenuti.Tipo = ptArray then
      begin
        for Indice := 0 to Contenuti.Conteggio - 1 do
        begin
          Flusso := Documento.Risolvi(Contenuti.Elemento(Indice));
          Parte := Documento.DatiFlusso(Flusso);
          if Length(Parte) > 0 then
            Insieme.WriteBuffer(Parte[0], Length(Parte));
          Insieme.WriteBuffer(RawByteString(#10)[1], 1);
        end;
      end
      else
      begin
        Parte := Documento.DatiFlusso(Contenuti);
        if Length(Parte) > 0 then
          Insieme.WriteBuffer(Parte[0], Length(Parte));
      end;
    end;
    FDati := Copy(Insieme.Bytes, 0, Insieme.Size);
  finally
    Insieme.Free;
  end;
  Scomponi;
  Interpreta;
end;

destructor TPdfPaginaAnalizzata.Destroy;
begin
  FUnita.Free;
  FIstruzioni.Free;
  FCaratteriDiretti.Free;
  inherited;
end;

procedure TPdfPaginaAnalizzata.Scomponi;
var
  Analizzatore: TPdfAnalizzatore;
  Corrente: TPdfIstruzione;
  Valore: TPdfValore;
  InizioOperando: Integer;
  Posizione: Integer;
begin
  Analizzatore := TPdfAnalizzatore.Create(FDati, 0, Length(FDati), False);
  Corrente := nil;
  try
    while True do
    begin
      Analizzatore.SaltaSpazi;
      if Analizzatore.Finito then
        Break;
      InizioOperando := Analizzatore.Posizione;
      Valore := Analizzatore.LeggiValore;
      if Valore = nil then
        Break;
      if Corrente = nil then
      begin
        Corrente := TPdfIstruzione.Create;
        Corrente.Inizio := InizioOperando;
      end;
      if Valore.Tipo = ptOperatore then
      begin
        Corrente.Operatore := Valore.Testo;
        Valore.Free;
        if Corrente.Operatore = 'BI' then
        begin
          // immagine in linea: parametri fino a ID, dati binari fino a EI
          while not Analizzatore.Finito do
          begin
            Valore := Analizzatore.LeggiValore;
            if Valore = nil then
              Break;
            if (Valore.Tipo = ptOperatore) and (Valore.Testo = 'ID') then
            begin
              Valore.Free;
              Break;
            end;
            Valore.Free;
          end;
          Posizione := Analizzatore.Posizione + 1;
          while Posizione < Length(FDati) - 1 do
          begin
            if (FDati[Posizione] = Ord('E')) and (FDati[Posizione + 1] = Ord('I'))
              and (FDati[Posizione - 1] in [0, 9, 10, 12, 13, 32])
              and ((Posizione + 2 >= Length(FDati)) or (FDati[Posizione + 2] in [0, 9, 10, 12, 13, 32])) then
              Break;
            Inc(Posizione);
          end;
          Analizzatore.Posizione := Min(Posizione + 2, Length(FDati));
        end;
        Corrente.Fine := Analizzatore.Posizione;
        FIstruzioni.Add(Corrente);
        Corrente := nil;
      end
      else
        Corrente.Operandi.Add(Valore);
    end;
    // operandi senza operatore in coda: si conservano come istruzione vuota
    if Corrente <> nil then
    begin
      Corrente.Fine := Analizzatore.Posizione;
      FIstruzioni.Add(Corrente);
    end;
  finally
    Analizzatore.Free;
  end;
end;

function TPdfPaginaAnalizzata.Carattere(const Nome: RawByteString): TPdfCarattere;
var
  Caratteri: TPdfValore;
  Valore: TPdfValore;
  Dizionario: TPdfValore;
begin
  result := nil;
  if FRisorse = nil then
    exit;
  Caratteri := FDocumento.Risolvi(FRisorse.Valore('Font'));
  if Caratteri = nil then
    exit;
  Valore := Caratteri.Valore(Nome);
  if Valore = nil then
    exit;
  if Valore.Tipo = ptRiferimento then
  begin
    if not FCaratteri.TryGetValue(Valore.Numero, result) then
    begin
      result := TPdfCarattere.Create(FDocumento, FDocumento.Risolvi(Valore));
      FCaratteri.Add(Valore.Numero, result);
    end;
  end
  else
  begin
    Dizionario := Valore;
    result := TPdfCarattere.Create(FDocumento, Dizionario);
    FCaratteriDiretti.Add(result);
  end;
end;

function TPdfPaginaAnalizzata.TipoOggettoEsterno(const Nome: RawByteString): RawByteString;
var
  Esterni: TPdfValore;
  Oggetto: TPdfValore;
begin
  result := '';
  if FRisorse = nil then
    exit;
  Esterni := FDocumento.Risolvi(FRisorse.Valore('XObject'));
  if Esterni = nil then
    exit;
  Oggetto := FDocumento.Risolvi(Esterni.Valore(Nome));
  if (Oggetto <> nil) and (Oggetto.Valore('Subtype') <> nil) then
    result := Oggetto.Valore('Subtype').Testo;
end;

type
  TStatoGrafico = record
    Ctm: TPdfMatrice;
    Carattere: TPdfCarattere;
    Dimensione: Double;
    SpaziaturaCaratteri: Double;
    SpaziaturaParole: Double;
    ScalaOrizzontale: Double;
    Interlinea: Double;
    Salita: Double;
  end;

procedure TPdfPaginaAnalizzata.Interpreta;
var
  Stato: TStatoGrafico;
  Pila: TList<TStatoGrafico>;
  MatriceTesto, MatriceLinea: TPdfMatrice;
  Indice: Integer;
  Istruzione: TPdfIstruzione;
  Operatore: RawByteString;
  InizioTracciato: Integer;
  Unita: TPdfUnita;

  procedure NuovaLinea(X, Y: Double);
  begin
    MatriceLinea := TPdfMatrice.Traslazione(X, Y).Per(MatriceLinea);
    MatriceTesto := MatriceLinea;
  end;

  function NuovaUnita(Tipo: TPdfTipoUnita; Inizio, Fine: Integer): TPdfUnita;
  begin
    result := TPdfUnita.Create;
    result.Tipo := Tipo;
    result.IndiceInizio := Inizio;
    result.IndiceFine := Fine;
    FUnita.Add(result);
  end;

  procedure RiquadroUnitario(Destinazione: TPdfUnita);
  var
    X, Y: Double;
    Angolo: Integer;
  begin
    Destinazione.Sinistra := MaxDouble;
    Destinazione.Basso := MaxDouble;
    Destinazione.Destra := -MaxDouble;
    Destinazione.Alto := -MaxDouble;
    for Angolo := 0 to 3 do
    begin
      Stato.Ctm.Trasforma(Angolo and 1, Angolo shr 1, X, Y);
      Destinazione.Sinistra := Min(Destinazione.Sinistra, X);
      Destinazione.Destra := Max(Destinazione.Destra, X);
      Destinazione.Basso := Min(Destinazione.Basso, Y);
      Destinazione.Alto := Max(Destinazione.Alto, Y);
    end;
  end;

  procedure MostraTesto(Istruzione: TPdfIstruzione; Unita: TPdfUnita);
  var
    Elementi: TPdfValore;
    Parte: Integer;
    Valore: TPdfValore;
    Avanzamento: Double;
    Posizione: Integer;
    Codice: Integer;
    Larghezza: Double;
    Testo: TStringBuilder;
    Rendering: TPdfMatrice;
    X, Y: Double;
    Scala: Double;

    procedure MostraStringa(const Dati: TBytes);
    begin
      Posizione := 0;
      while Posizione < Length(Dati) do
      begin
        if (Stato.Carattere <> nil) and Stato.Carattere.Composito then
        begin
          if Posizione + 1 < Length(Dati) then
            Codice := Dati[Posizione] * 256 + Dati[Posizione + 1]
          else
            Codice := Dati[Posizione];
          Inc(Posizione, 2);
        end
        else
        begin
          Codice := Dati[Posizione];
          Inc(Posizione);
        end;
        if Stato.Carattere <> nil then
        begin
          Larghezza := Stato.Carattere.Larghezza(Codice) / 1000;
          Testo.Append(Stato.Carattere.Testo(Codice));
        end
        else
          Larghezza := 0.5;
        Avanzamento := Avanzamento + (Larghezza * Stato.Dimensione + Stato.SpaziaturaCaratteri) * Stato.ScalaOrizzontale;
        if ((Stato.Carattere = nil) or not Stato.Carattere.Composito) and (Codice = 32) then
          Avanzamento := Avanzamento + Stato.SpaziaturaParole * Stato.ScalaOrizzontale;
      end;
    end;

  begin
    Testo := TStringBuilder.Create;
    try
      Rendering := MatriceTesto.Per(Stato.Ctm);
      Avanzamento := 0;
      Elementi := nil;
      if Istruzione.Operatore = 'TJ' then
      begin
        if Istruzione.Operandi.Count > 0 then
          Elementi := Istruzione.Operandi[0];
        if (Elementi <> nil) and (Elementi.Tipo = ptArray) then
          for Parte := 0 to Elementi.Conteggio - 1 do
          begin
            Valore := Elementi.Elemento(Parte);
            if Valore.Tipo = ptStringa then
              MostraStringa(Valore.Dati)
            else if Valore.Tipo = ptNumero then
            begin
              Avanzamento := Avanzamento - Valore.ComeNumero / 1000 * Stato.Dimensione * Stato.ScalaOrizzontale;
              // uno spostamento ampio separa due parole
              if -Valore.ComeNumero > 250 then
                Testo.Append(' ');
            end;
          end;
      end
      else if Istruzione.Operandi.Count > 0 then
      begin
        Valore := Istruzione.Operandi[Istruzione.Operandi.Count - 1];
        if Valore.Tipo = ptStringa then
          MostraStringa(Valore.Dati);
      end;
      Unita.Testo := Testo.ToString;
      Rendering.Trasforma(0, Stato.Salita, X, Y);
      Unita.InizioX := X;
      Unita.Linea := Y;
      Rendering.Trasforma(Avanzamento, Stato.Salita, X, Y);
      Unita.FineX := X;
      Scala := Rendering.ScalaVerticale;
      Unita.Dimensione := Stato.Dimensione * Scala;
      Unita.Sinistra := Min(Unita.InizioX, Unita.FineX);
      Unita.Destra := Max(Unita.InizioX, Unita.FineX);
      Unita.Basso := Unita.Linea - Unita.Dimensione * 0.25;
      Unita.Alto := Unita.Linea + Unita.Dimensione * 0.8;
      Unita.Grassetto := (Stato.Carattere <> nil) and Stato.Carattere.Grassetto;
      MatriceTesto := TPdfMatrice.Traslazione(Avanzamento, 0).Per(MatriceTesto);
    finally
      Testo.Free;
    end;
  end;

begin
  Pila := TList<TStatoGrafico>.Create;
  try
    Stato.Ctm := TPdfMatrice.Identita;
    Stato.Carattere := nil;
    Stato.Dimensione := 0;
    Stato.SpaziaturaCaratteri := 0;
    Stato.SpaziaturaParole := 0;
    Stato.ScalaOrizzontale := 1;
    Stato.Interlinea := 0;
    Stato.Salita := 0;
    MatriceTesto := TPdfMatrice.Identita;
    MatriceLinea := TPdfMatrice.Identita;
    InizioTracciato := -1;
    for Indice := 0 to FIstruzioni.Count - 1 do
    begin
      Istruzione := FIstruzioni[Indice];
      Operatore := Istruzione.Operatore;
      // Un tracciato iniziato e mai dipinto (FastReport scrive a volte un "m" seguito da "q" e testo)
      // si chiude qui come unita' a se': altrimenti la sua marcatura racchiuderebbe il testo successivo
      if (InizioTracciato >= 0) and not ((Operatore = 'm') or (Operatore = 'l') or (Operatore = 'c')
        or (Operatore = 'v') or (Operatore = 'y') or (Operatore = 'h') or (Operatore = 're')
        or (Operatore = 'W') or (Operatore = 'W*') or (Operatore = 'S') or (Operatore = 's')
        or (Operatore = 'f') or (Operatore = 'F') or (Operatore = 'f*') or (Operatore = 'B')
        or (Operatore = 'B*') or (Operatore = 'b') or (Operatore = 'b*') or (Operatore = 'n')) then
      begin
        Unita := NuovaUnita(tuTracciato, InizioTracciato, Indice - 1);
        RiquadroUnitario(Unita);
        InizioTracciato := -1;
      end;
      if Operatore = 'q' then
        Pila.Add(Stato)
      else if Operatore = 'Q' then
      begin
        if Pila.Count > 0 then
        begin
          Stato := Pila.Last;
          Pila.Delete(Pila.Count - 1);
        end;
      end
      else if Operatore = 'cm' then
        Stato.Ctm := TPdfMatrice.Crea(Istruzione.Numero(0), Istruzione.Numero(1), Istruzione.Numero(2),
          Istruzione.Numero(3), Istruzione.Numero(4), Istruzione.Numero(5)).Per(Stato.Ctm)
      else if Operatore = 'BT' then
      begin
        MatriceTesto := TPdfMatrice.Identita;
        MatriceLinea := TPdfMatrice.Identita;
      end
      else if Operatore = 'Tf' then
      begin
        if (Istruzione.Operandi.Count >= 2) and (Istruzione.Operandi[0].Tipo = ptNome) then
          Stato.Carattere := Carattere(Istruzione.Operandi[0].Testo);
        Stato.Dimensione := Istruzione.Numero(1);
      end
      else if Operatore = 'Tc' then
        Stato.SpaziaturaCaratteri := Istruzione.Numero(0)
      else if Operatore = 'Tw' then
        Stato.SpaziaturaParole := Istruzione.Numero(0)
      else if Operatore = 'Tz' then
        Stato.ScalaOrizzontale := Istruzione.Numero(0) / 100
      else if Operatore = 'TL' then
        Stato.Interlinea := Istruzione.Numero(0)
      else if Operatore = 'Ts' then
        Stato.Salita := Istruzione.Numero(0)
      else if Operatore = 'Td' then
        NuovaLinea(Istruzione.Numero(0), Istruzione.Numero(1))
      else if Operatore = 'TD' then
      begin
        Stato.Interlinea := -Istruzione.Numero(1);
        NuovaLinea(Istruzione.Numero(0), Istruzione.Numero(1));
      end
      else if Operatore = 'Tm' then
      begin
        MatriceLinea := TPdfMatrice.Crea(Istruzione.Numero(0), Istruzione.Numero(1), Istruzione.Numero(2),
          Istruzione.Numero(3), Istruzione.Numero(4), Istruzione.Numero(5));
        MatriceTesto := MatriceLinea;
      end
      else if Operatore = 'T*' then
        NuovaLinea(0, -Stato.Interlinea)
      else if (Operatore = 'Tj') or (Operatore = 'TJ') or (Operatore = '''') or (Operatore = '"') then
      begin
        if Operatore = '"' then
        begin
          Stato.SpaziaturaParole := Istruzione.Numero(0);
          Stato.SpaziaturaCaratteri := Istruzione.Numero(1);
        end;
        if (Operatore = '''') or (Operatore = '"') then
          NuovaLinea(0, -Stato.Interlinea);
        Unita := NuovaUnita(tuTesto, Indice, Indice);
        MostraTesto(Istruzione, Unita);
      end
      else if (Operatore = 'm') or (Operatore = 'l') or (Operatore = 'c') or (Operatore = 'v')
        or (Operatore = 'y') or (Operatore = 'h') or (Operatore = 're') then
      begin
        if InizioTracciato < 0 then
          InizioTracciato := Indice;
      end
      else if (Operatore = 'S') or (Operatore = 's') or (Operatore = 'f') or (Operatore = 'F')
        or (Operatore = 'f*') or (Operatore = 'B') or (Operatore = 'B*') or (Operatore = 'b')
        or (Operatore = 'b*') or (Operatore = 'n') then
      begin
        if InizioTracciato < 0 then
          InizioTracciato := Indice;
        Unita := NuovaUnita(tuTracciato, InizioTracciato, Indice);
        RiquadroUnitario(Unita);
        InizioTracciato := -1;
      end
      else if Operatore = 'Do' then
      begin
        if (Istruzione.Operandi.Count > 0) and (TipoOggettoEsterno(Istruzione.Operandi[0].Testo) = 'Image') then
          Unita := NuovaUnita(tuImmagine, Indice, Indice)
        else
          Unita := NuovaUnita(tuModulo, Indice, Indice);
        if Istruzione.Operandi.Count > 0 then
          Unita.NomeRisorsa := Istruzione.Operandi[0].Testo;
        RiquadroUnitario(Unita);
      end
      else if Operatore = 'sh' then
      begin
        Unita := NuovaUnita(tuSfumatura, Indice, Indice);
        RiquadroUnitario(Unita);
      end
      else if Operatore = 'BI' then
      begin
        Unita := NuovaUnita(tuImmagineInLinea, Indice, Indice);
        RiquadroUnitario(Unita);
      end
      else if (Operatore = 'BMC') or (Operatore = 'BDC') or (Operatore = 'EMC') then
        Inc(FMarcatureEsistenti);
    end;
  finally
    Pila.Free;
  end;
end;

end.
