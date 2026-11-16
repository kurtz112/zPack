// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-12
// ---------------------------------------------------------------------------
unit Pdf.Accessibile;

// Correttore di accessibilita' (PDF/UA-1) per i PDF prodotti da FastReport
// e da ExpressPrinting. Riscrive il file:
//  - ogni contenuto visibile racchiuso in BDC/EMC con un MCID, oppure marcato
//    come /Artifact (linee, cornici, sfondi, immagini senza testo alternativo);
//  - albero di struttura Document > H1..H6 / P / Figure, con ParentTree;
//  - /Lang, /MarkInfo, /ViewerPreferences /DisplayDocTitle, titolo nel
//    dizionario Info e nei metadati XMP con pdfuaid:part = 1 (conservando
//    l'eventuale dichiarazione PDF/A).
// I ruoli vengono dalle regole per zona (descrizione del modello), poi dalle
// regole per testo (paragrafi del documento sorgente allineati per testo, senza
// posizioni: RichEdit) e, per il testo che nessuna regola copre, da un'euristica: righe per allineamento,
// paragrafi per vicinanza, titoli per dimensione del carattere.
// Il file viene riscritto per intero (non in aggiornamento incrementale):
// gli oggetti non toccati si copiano byte per byte, quelli rimasti senza
// riferimenti (vecchi flussi di pagina, vecchia struttura) non si scrivono.

interface

uses
  System.SysUtils,
  System.Classes,
  Pdf.Oggetti,
  Pdf.Contenuto;

type
  TPdfRuolo = Pdf.Contenuto.TPdfRuolo;

  TPdfRegolaZona = record
    // 0 = tutte le pagine
    Pagina: Integer;
    // in punti PDF, origine in basso a sinistra
    Sinistra, Basso, Destra, Alto: Double;
    Ruolo: TPdfRuolo;
    TestoAlternativo: string;
    // celle di tabella (Ruolo prIntestazioneCella o prCella): Tabella > 0, unica nel documento;
    // Riga e Colonna da 0. Piu' zone con la stessa cella formano un solo elemento TH o TD
    Tabella: Integer;
    Riga: Integer;
    Colonna: Integer;
    class function Crea(Pagina: Integer; Sinistra, Basso, Destra, Alto: Double; Ruolo: TPdfRuolo; const TestoAlternativo: string = ''): TPdfRegolaZona; static;
    class function Cella(Pagina: Integer; Sinistra, Basso, Destra, Alto: Double; Intestazione: Boolean; Tabella, Riga, Colonna: Integer): TPdfRegolaZona; static;
  end;

  // Ruolo dato per testo, senza posizione: l'elenco ordinato dei paragrafi del documento sorgente
  // (RichEdit, foglio di calcolo) si allinea in sequenza con il testo del PDF; dove il testo coincide,
  // il contenuto prende il ruolo del paragrafo. Le zone hanno la precedenza sulle regole per testo.
  TPdfRegolaTesto = record
    Testo: string;
    Ruolo: TPdfRuolo;
    TestoAlternativo: string;
    // celle di tabella, come in TPdfRegolaZona; i numeri di tabella non devono ripetere quelli delle zone
    Tabella: Integer;
    Riga: Integer;
    Colonna: Integer;
    // riga del foglio di calcolo (1 = prima), per l'allineamento per righe; 0 = nessuna.
    // Le regole fuori tabella con lo stesso gruppo formano un solo paragrafo
    Gruppo: Integer;
    class function Crea(const Testo: string; Ruolo: TPdfRuolo): TPdfRegolaTesto; static;
    class function Cella(const Testo: string; Intestazione: Boolean; Tabella, Riga, Colonna: Integer): TPdfRegolaTesto; static;
  end;

  TPdfOpzioniAccessibilita = record
    Lingua: string;
    Titolo: string;
    Zone: TArray<TPdfRegolaZona>;
    Testi: TArray<TPdfRegolaTesto>;
    // testi ripetuti a ogni pagina (intestazioni e piedi di pagina del documento sorgente): i
    // contenuti non allineati che li compongono diventano decorazione; le cifre valgono come
    // qualunque cifra, cosi' "Pagina 2" coincide con "Pagina 1"
    Decorazioni: TArray<string>;
    // una riga sola in grassetto, alla dimensione del corpo, diventa un titolo
    GrassettoComeTitolo: Boolean;
    // falso quando le zone descrivono gia' tutto il modello (zone dal rapporto FastReport):
    // il testo che nessuna zona copre resta paragrafo, i titoli nascono solo dalle zone
    TitoliDaEuristica: Boolean;
    // fogli di calcolo: ExpressPrinting scrive le celle di una riga da destra a sinistra e le celle
    // unite in fondo alla pagina, quindi le regole non si cercano in sequenza ma per linea: i
    // contenuti sulla stessa linea del PDF vanno nelle celle di una stessa riga (Gruppo)
    AllineamentoPerRighe: Boolean;
    class function Predefinite: TPdfOpzioniAccessibilita; static;
  end;

  TPdfEsitoAccessibilita = record
    Pagine: Integer;
    Titoli: Integer;
    Paragrafi: Integer;
    Figure: Integer;
    Tabelle: Integer;
    Celle: Integer;
    Artefatti: Integer;
    ContenutiMarcati: Integer;
    // regole per testo: contenuti di testo del PDF allineati con un paragrafo e quelli rimasti all'euristica
    TestiAllineati: Integer;
    TestiNonAllineati: Integer;
    // contenuti di testo riconosciuti come intestazione o piede di pagina (opzione Decorazioni)
    TestiDecorazione: Integer;
    Titolo: string;
    Avvisi: TArray<string>;
    Struttura: string;
    // dimensione del carattere del testo normale, base per riconoscere i titoli
    DimensioneCorpo: Double;
    // falso se la correzione non e' riuscita e il PDF restituito e' quello d'origine (CorreggiOppureOriginale)
    Corretto: Boolean;
  end;

  TPdfAccessibile = class
  public
    class function Correggi(const Ingresso: TBytes; const Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes; static;
    // Come Correggi, ma un errore della correzione non ferma chi genera il documento: restituisce
    // il PDF d'origine, con Esito.Corretto falso e il messaggio dell'errore negli avvisi.
    // Un ingresso vuoto (esportazione non riuscita) resta vuoto.
    class function CorreggiOppureOriginale(const Ingresso: TBytes; const Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes; static;
    class procedure CorreggiFile(const FileIngresso, FileUscita: string; const Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita); static;
  end;

const
  prNessuno = Pdf.Contenuto.prNessuno;
  prArtefatto = Pdf.Contenuto.prArtefatto;
  prParagrafo = Pdf.Contenuto.prParagrafo;
  prTitolo1 = Pdf.Contenuto.prTitolo1;
  prTitolo2 = Pdf.Contenuto.prTitolo2;
  prTitolo3 = Pdf.Contenuto.prTitolo3;
  prFigura = Pdf.Contenuto.prFigura;
  prIntestazioneCella = Pdf.Contenuto.prIntestazioneCella;
  prCella = Pdf.Contenuto.prCella;

implementation

uses
  System.Generics.Collections,
  System.Generics.Defaults,
  System.Math,
  System.IOUtils,
  System.Hash,
  System.Character;

type
  TElementoLogico = class
  public
    Ruolo: TPdfRuolo;
    Pagina: Integer;
    Unita: TList<TPdfUnita>;
    Testo: string;
    TestoAlternativo: string;
    Numero: Integer;
    Alto: Double;
    Sinistra: Double;
    Dimensione: Double;
    Grassetto: Boolean;
    Righe: Integer;
    DaRegola: Boolean;
    // il testo viene dalla regola per testo: non si ricompone dai contenuti
    DaTesto: Boolean;
    Tabella: Integer;
    Riga: Integer;
    Colonna: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

  TRiga = class
  public
    Unita: TList<TPdfUnita>;
    Linea: Double;
    Sinistra: Double;
    Destra: Double;
    Dimensione: Double;
    Grassetto: Boolean;
    Testo: string;
    constructor Create;
    destructor Destroy; override;
  end;

  TCorrettore = class
  private
    FDocumento: TPdfDocumento;
    FOpzioni: TPdfOpzioniAccessibilita;
    FNuovi: TObjectDictionary<Integer, TPdfValore>;
    FProssimoNumero: Integer;
    FPagine: TList<Integer>;
    FAnalisi: TObjectList<TPdfPaginaAnalizzata>;
    FCaratteri: TObjectDictionary<Integer, TPdfCarattere>;
    FElementi: TObjectList<TElementoLogico>;
    FAvvisi: TStringList;
    FDimensioneCorpo: Double;
    FCorpoPagina: TArray<Double>;
    FEsito: TPdfEsitoAccessibilita;
    // regola per testo assegnata a ogni contenuto di testo allineato
    FRegoleTesto: TDictionary<TPdfUnita, Integer>;
    function NuovoNumero: Integer;
    function Ottieni(Numero: Integer): TPdfValore;
    procedure ElencaPagine(Nodo: TPdfValore; Profondita: Integer);
    procedure CalcolaDimensioneCorpo;
    procedure AllineaTesti;
    procedure AllineaPerRighe(Contenuti: TList<TPdfUnita>; Pagine: TList<Integer>; Testi: TList<string>);
    procedure AssegnaRuoli(IndicePagina: Integer);
    procedure ClassificaTitoli;
    function ScriviContenuto(IndicePagina: Integer; Genitori: TList<Integer>): TBytes;
    function CreaMetadati(const Titolo: string; Info: TPdfValore; VecchiMetadati: TPdfValore): TBytes;
    procedure CorreggiCaratteri;
  public
    constructor Create(const Ingresso: TBytes; const Opzioni: TPdfOpzioniAccessibilita);
    destructor Destroy; override;
    function Esegui: TBytes;
    property Esito: TPdfEsitoAccessibilita read FEsito;
  end;

function NomeRuolo(Ruolo: TPdfRuolo): RawByteString;
begin
  case Ruolo of
    prParagrafo: result := 'P';
    prTitolo1: result := 'H1';
    prTitolo2: result := 'H2';
    prTitolo3: result := 'H3';
    Pdf.Contenuto.prTitolo4: result := 'H4';
    Pdf.Contenuto.prTitolo5: result := 'H5';
    Pdf.Contenuto.prTitolo6: result := 'H6';
    prFigura: result := 'Figure';
    Pdf.Contenuto.prIntestazioneCella: result := 'TH';
    Pdf.Contenuto.prCella: result := 'TD';
  else
    result := 'Artifact';
  end;
end;

function EUnTitolo(Ruolo: TPdfRuolo): Boolean;
begin
  result := Ruolo in [prTitolo1..Pdf.Contenuto.prTitolo6];
end;

function TitoloDiLivello(Livello: Integer): TPdfRuolo;
begin
  result := TPdfRuolo(Ord(prTitolo1) + EnsureRange(Livello, 1, 6) - 1);
end;

function LivelloDelTitolo(Ruolo: TPdfRuolo): Integer;
begin
  result := Ord(Ruolo) - Ord(prTitolo1) + 1;
end;

function TestoXml(const Testo: string): string;
begin
  result := Testo.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;');
end;

// D:20261111134036+01'00' -> 2026-11-11T13:40:36+01:00
function DataXmp(const DataPdf: string): string;
var
  Testo: string;
  Fuso: string;

  function Parte(Inizio, Lunghezza: Integer; const Predefinito: string): string;
  begin
    if Length(Testo) >= Inizio + Lunghezza - 1 then
      result := Copy(Testo, Inizio, Lunghezza)
    else
      result := Predefinito;
  end;

begin
  Testo := DataPdf;
  if Testo.StartsWith('D:') then
    Delete(Testo, 1, 2);
  if Length(Testo) < 4 then
    exit('');
  result := Parte(1, 4, '0000') + '-' + Parte(5, 2, '01') + '-' + Parte(7, 2, '01') + 'T' +
    Parte(9, 2, '00') + ':' + Parte(11, 2, '00') + ':' + Parte(13, 2, '00');
  if Length(Testo) >= 15 then
  begin
    Fuso := Copy(Testo, 15, MaxInt).Replace('''', '');
    if (Fuso = 'Z') or (Fuso = '') then
      result := result + 'Z'
    else if Length(Fuso) >= 5 then
      result := result + Copy(Fuso, 1, 3) + ':' + Copy(Fuso, 4, 2)
    else if Length(Fuso) = 3 then
      result := result + Fuso + ':00';
  end;
end;

function ValoreXmp(const Xml, Nome: string): string;
var
  Inizio, Fine: Integer;
begin
  result := '';
  // forma a elemento: <pdfaid:part>1</pdfaid:part>
  Inizio := Pos('<' + Nome + '>', Xml);
  if Inizio > 0 then
  begin
    Inizio := Inizio + Length(Nome) + 2;
    Fine := Pos('<', Xml, Inizio);
    if Fine > Inizio then
      exit(Trim(Copy(Xml, Inizio, Fine - Inizio)));
  end;
  // forma ad attributo: pdfaid:part="1"
  Inizio := Pos(Nome + '="', Xml);
  if Inizio > 0 then
  begin
    Inizio := Inizio + Length(Nome) + 2;
    Fine := Pos('"', Xml, Inizio);
    if Fine > Inizio then
      result := Trim(Copy(Xml, Inizio, Fine - Inizio));
  end;
end;

// TPdfRegolaZona

class function TPdfRegolaZona.Crea(Pagina: Integer; Sinistra, Basso, Destra, Alto: Double; Ruolo: TPdfRuolo; const TestoAlternativo: string): TPdfRegolaZona;
begin
  result.Pagina := Pagina;
  result.Sinistra := Sinistra;
  result.Basso := Basso;
  result.Destra := Destra;
  result.Alto := Alto;
  result.Ruolo := Ruolo;
  result.TestoAlternativo := TestoAlternativo;
  result.Tabella := 0;
  result.Riga := 0;
  result.Colonna := 0;
end;

class function TPdfRegolaZona.Cella(Pagina: Integer; Sinistra, Basso, Destra, Alto: Double; Intestazione: Boolean; Tabella, Riga, Colonna: Integer): TPdfRegolaZona;
begin
  if Intestazione then
    result := Crea(Pagina, Sinistra, Basso, Destra, Alto, prIntestazioneCella)
  else
    result := Crea(Pagina, Sinistra, Basso, Destra, Alto, prCella);
  result.Tabella := Tabella;
  result.Riga := Riga;
  result.Colonna := Colonna;
end;

// TPdfRegolaTesto

class function TPdfRegolaTesto.Crea(const Testo: string; Ruolo: TPdfRuolo): TPdfRegolaTesto;
begin
  result.Testo := Testo;
  result.Ruolo := Ruolo;
  result.TestoAlternativo := '';
  result.Tabella := 0;
  result.Riga := 0;
  result.Colonna := 0;
  result.Gruppo := 0;
end;

class function TPdfRegolaTesto.Cella(const Testo: string; Intestazione: Boolean; Tabella, Riga, Colonna: Integer): TPdfRegolaTesto;
begin
  if Intestazione then
    result := Crea(Testo, prIntestazioneCella)
  else
    result := Crea(Testo, prCella);
  result.Tabella := Tabella;
  result.Riga := Riga;
  result.Colonna := Colonna;
end;

// TPdfOpzioniAccessibilita

class function TPdfOpzioniAccessibilita.Predefinite: TPdfOpzioniAccessibilita;
begin
  result.Lingua := 'it-IT';
  result.Titolo := '';
  result.Zone := nil;
  result.Testi := nil;
  result.Decorazioni := nil;
  result.GrassettoComeTitolo := True;
  result.TitoliDaEuristica := True;
  result.AllineamentoPerRighe := False;
end;

// TElementoLogico

constructor TElementoLogico.Create;
begin
  inherited Create;
  Unita := TList<TPdfUnita>.Create;
  Numero := -1;
end;

destructor TElementoLogico.Destroy;
begin
  Unita.Free;
  inherited;
end;

// TRiga

constructor TRiga.Create;
begin
  inherited Create;
  Unita := TList<TPdfUnita>.Create;
end;

destructor TRiga.Destroy;
begin
  Unita.Free;
  inherited;
end;

// TCorrettore

constructor TCorrettore.Create(const Ingresso: TBytes; const Opzioni: TPdfOpzioniAccessibilita);
begin
  inherited Create;
  FOpzioni := Opzioni;
  if FOpzioni.Lingua = '' then
    FOpzioni.Lingua := 'it-IT';
  FDocumento := TPdfDocumento.Create(Ingresso);
  FNuovi := TObjectDictionary<Integer, TPdfValore>.Create([doOwnsValues]);
  FPagine := TList<Integer>.Create;
  FCaratteri := TObjectDictionary<Integer, TPdfCarattere>.Create([doOwnsValues]);
  FAnalisi := TObjectList<TPdfPaginaAnalizzata>.Create(True);
  FElementi := TObjectList<TElementoLogico>.Create(True);
  FAvvisi := TStringList.Create;
  FAvvisi.Duplicates := dupIgnore;
  FAvvisi.Sorted := False;
  FRegoleTesto := TDictionary<TPdfUnita, Integer>.Create;
  FProssimoNumero := FDocumento.MassimoNumero + 1;
end;

destructor TCorrettore.Destroy;
begin
  FRegoleTesto.Free;
  FAvvisi.Free;
  FElementi.Free;
  FAnalisi.Free;
  FCaratteri.Free;
  FPagine.Free;
  FNuovi.Free;
  FDocumento.Free;
  inherited;
end;

function TCorrettore.NuovoNumero: Integer;
begin
  result := FProssimoNumero;
  Inc(FProssimoNumero);
end;

function TCorrettore.Ottieni(Numero: Integer): TPdfValore;
begin
  if not FNuovi.TryGetValue(Numero, result) then
    result := FDocumento.Oggetto(Numero);
end;

procedure TCorrettore.ElencaPagine(Nodo: TPdfValore; Profondita: Integer);
var
  Figli: TPdfValore;
  Indice: Integer;
  Figlio: TPdfValore;
begin
  if Profondita > 64 then
    raise EPdfFormato.Create('albero delle pagine troppo profondo');
  Figli := FDocumento.Risolvi(Nodo.Valore('Kids'));
  if Figli = nil then
    exit;
  for Indice := 0 to Figli.Conteggio - 1 do
  begin
    if Figli.Elemento(Indice).Tipo <> ptRiferimento then
      raise EPdfFormato.Create('pagina non indiretta');
    Figlio := FDocumento.Risolvi(Figli.Elemento(Indice));
    if Figlio = nil then
      Continue;
    if Figlio.Valore('Kids') <> nil then
      ElencaPagine(Figlio, Profondita + 1)
    else
      FPagine.Add(Figli.Elemento(Indice).Numero);
  end;
end;

procedure TCorrettore.CalcolaDimensioneCorpo;
// Corpo del documento e corpo di ogni pagina: la dimensione con piu' caratteri.
// Una pagina con poco testo usa il corpo del documento. Serve il corpo per pagina perche' un documento
// puo' unire parti con corpi diversi (lettera a 11 pt e allegati a 9 pt): con il solo corpo del
// documento tutta la lettera risulterebbe "piu' grande del corpo" e diventerebbe titolo.
const
  CaratteriMinimiPagina = 300;
var
  Conteggi, ConteggiPagina: TDictionary<Integer, Integer>;
  IndicePagina: Integer;
  Unita: TPdfUnita;
  Chiave, Quanti, Totale: Integer;

  function Prevalente(Tabella: TDictionary<Integer, Integer>; Predefinito: Double): Double;
  var
    Voce: Integer;
    Migliore: Integer;
  begin
    result := Predefinito;
    Migliore := -1;
    for Voce in Tabella.Keys do
      if Tabella[Voce] > Migliore then
      begin
        Migliore := Tabella[Voce];
        result := Voce / 2;
      end;
  end;

begin
  Conteggi := TDictionary<Integer, Integer>.Create;
  ConteggiPagina := TDictionary<Integer, Integer>.Create;
  try
    for IndicePagina := 0 to FAnalisi.Count - 1 do
      for Unita in FAnalisi[IndicePagina].Unita do
        if (Unita.Tipo = tuTesto) and (Trim(Unita.Testo) <> '') then
        begin
          Chiave := Round(Unita.Dimensione * 2);
          if not Conteggi.TryGetValue(Chiave, Quanti) then
            Quanti := 0;
          Conteggi.AddOrSetValue(Chiave, Quanti + Length(Trim(Unita.Testo)));
        end;
    FDimensioneCorpo := Prevalente(Conteggi, 10);
    SetLength(FCorpoPagina, FAnalisi.Count);
    for IndicePagina := 0 to FAnalisi.Count - 1 do
    begin
      ConteggiPagina.Clear;
      Totale := 0;
      for Unita in FAnalisi[IndicePagina].Unita do
        if (Unita.Tipo = tuTesto) and (Trim(Unita.Testo) <> '') then
        begin
          Chiave := Round(Unita.Dimensione * 2);
          if not ConteggiPagina.TryGetValue(Chiave, Quanti) then
            Quanti := 0;
          ConteggiPagina.AddOrSetValue(Chiave, Quanti + Length(Trim(Unita.Testo)));
          Inc(Totale, Length(Trim(Unita.Testo)));
        end;
      if Totale >= CaratteriMinimiPagina then
        FCorpoPagina[IndicePagina] := Prevalente(ConteggiPagina, FDimensioneCorpo)
      else
        FCorpoPagina[IndicePagina] := FDimensioneCorpo;
    end;
  finally
    ConteggiPagina.Free;
    Conteggi.Free;
  end;
end;

// Testo confrontabile fra documento sorgente e PDF: senza spazi, tabulazioni, trattini morbidi e
// caratteri invisibili, in maiuscolo (il maiuscoletto e il "tutto maiuscolo" di Word cambiano solo la resa)
function TestoConfrontabile(const Testo: string): string;
var
  Costruttore: TStringBuilder;
  Carattere: Char;
begin
  Costruttore := TStringBuilder.Create(Length(Testo));
  try
    for Carattere in Testo do
      if not Carattere.IsWhiteSpace and not Carattere.IsControl
        and (Carattere <> #$00AD) and (Carattere <> #$200B) and (Carattere <> #$FEFF) then
        Costruttore.Append(Carattere);
    result := Costruttore.ToString.ToUpper;
  finally
    Costruttore.Free;
  end;
end;

procedure TCorrettore.AllineaTesti;
// I contenuti di testo del PDF, nell'ordine del flusso di pagina, si cercano in sequenza nel testo
// dei paragrafi del documento sorgente. Un salto in avanti si accetta solo se confermato dai due
// contenuti successivi, che devono seguire senza interruzioni, cosi' un testo che il documento non ha
// (intestazioni e piedi di pagina, numeri di pagina) non trascina l'allineamento lontano.
// Seconda passata: il motore di stampa non scrive sempre nell'ordine del documento (ExpressPrinting
// scrive la parte di tabella che continua su una pagina dopo il testo che la segue), quindi i
// contenuti rimasti senza regola si cercano di nuovo, dall'inizio, nelle sole parti del documento
// non ancora usate. Elenchi puntati e numerati, che il PDF scrive ma il testo del paragrafo non
// contiene, prendono la regola del contenuto vicino sulla stessa riga.
const
  ContenutiDiConferma = 2;
var
  Flusso: TStringBuilder;
  Sorgente: string;
  Usati: TArray<Boolean>;
  Proprietari: TList<Integer>;
  Contenuti: TList<TPdfUnita>;
  Pagine: TList<Integer>;
  Testi: TList<string>;
  IndiceRegola, IndicePagina, Indice, Vicino, Passo, Regola: Integer;
  Normale: string;
  Unita: TPdfUnita;

  function Libero(Inizio, Lunghezza: Integer): Boolean;
  var
    Carattere: Integer;
  begin
    result := Inizio + Lunghezza - 1 <= Length(Sorgente);
    if result then
      for Carattere := Inizio to Inizio + Lunghezza - 1 do
        if Usati[Carattere - 1] then
          exit(False);
  end;

  // Testo (o Testo senza il trattino di sillabazione finale) in Inizio, in una parte non usata
  function Coincide(const Testo: string; Inizio: Integer; out Lunghezza: Integer): Boolean;
  begin
    Lunghezza := Length(Testo);
    result := (Copy(Sorgente, Inizio, Lunghezza) = Testo) and Libero(Inizio, Lunghezza);
    if not result and (Length(Testo) > 1) and Testo.EndsWith('-') then
    begin
      Lunghezza := Length(Testo) - 1;
      result := (Copy(Sorgente, Inizio, Lunghezza) = Copy(Testo, 1, Lunghezza)) and Libero(Inizio, Lunghezza);
    end;
  end;

  // i contenuti dopo Da, fra quelli ancora senza regola, coincidono uno dopo l'altro da Inizio
  function Confermato(Da, Inizio: Integer): Boolean;
  var
    Successivo, Confermati, Lunghezza: Integer;
  begin
    Confermati := 0;
    Successivo := Da + 1;
    while (Confermati < ContenutiDiConferma) and (Successivo < Contenuti.Count) do
    begin
      if not FRegoleTesto.ContainsKey(Contenuti[Successivo]) then
      begin
        if not Coincide(Testi[Successivo], Inizio, Lunghezza) then
          exit(False);
        Inc(Inizio, Lunghezza);
        Inc(Confermati);
      end;
      Inc(Successivo);
    end;
    // in fondo al documento bastano i contenuti che restano
    result := (Confermati = ContenutiDiConferma) or (Successivo >= Contenuti.Count);
  end;

  // prima occorrenza confermata da Inizio in avanti
  function Cerca(Da: Integer; Inizio: Integer; out Lunghezza: Integer): Integer;
  var
    Testo: string;
  begin
    Testo := Testi[Da];
    result := Inizio;
    while result <= Length(Sorgente) do
    begin
      result := Pos(Testo[1], Sorgente, result);
      if result = 0 then
        exit;
      if Coincide(Testo, result, Lunghezza) and Confermato(Da, result + Lunghezza) then
        exit;
      Inc(result);
    end;
    result := 0;
  end;

  procedure Passata;
  var
    Indice, Posizione, Trovato, Lunghezza, Carattere: Integer;
  begin
    Posizione := 1;
    for Indice := 0 to Contenuti.Count - 1 do
    begin
      if FRegoleTesto.ContainsKey(Contenuti[Indice]) then
        Continue;
      if Coincide(Testi[Indice], Posizione, Lunghezza) then
        Trovato := Posizione
      // un contenuto corto ("a", ",", "1") si trova quasi ovunque: non puo' spostare l'allineamento
      else if Length(Testi[Indice]) >= 3 then
        Trovato := Cerca(Indice, Posizione, Lunghezza)
      else
        Trovato := 0;
      if Trovato > 0 then
      begin
        FRegoleTesto.Add(Contenuti[Indice], Proprietari[Trovato - 1]);
        for Carattere := Trovato to Trovato + Lunghezza - 1 do
          Usati[Carattere - 1] := True;
        Posizione := Trovato + Lunghezza;
      end;
    end;
  end;

  function StessaRiga(Prima, Seconda: TPdfUnita): Boolean;
  begin
    result := Abs(Prima.Linea - Seconda.Linea) <= 0.35 * Max(Prima.Dimensione, Seconda.Dimensione);
  end;

  function SenzaCifre(const Testo: string): string;
  var
    Posizione: Integer;
  begin
    result := Testo;
    for Posizione := 1 to Length(result) do
      if result[Posizione].IsDigit then
        result[Posizione] := '#';
  end;

  function InUnaDecorazione(const Testo: string; const Decorazioni: TArray<string>): Boolean;
  var
    Decorazione: string;
  begin
    result := False;
    for Decorazione in Decorazioni do
      if Pos(Testo, Decorazione) > 0 then
        exit(True);
  end;

  // Sequenze di contenuti consecutivi della stessa pagina, rimasti senza regola, il cui testo unito
  // sta dentro un'intestazione o un piede: la sequenza piu' lunga possibile, di almeno 4 caratteri
  // (un "1" isolato non basta a dire che e' un numero di pagina)
  procedure MarcaDecorazioni;
  var
    Decorazioni: TArray<string>;
    Inizio, Fine, Migliore, Posizione: Integer;
    Unito, MiglioreUnito: string;
  begin
    if Length(FOpzioni.Decorazioni) = 0 then
      exit;
    SetLength(Decorazioni, Length(FOpzioni.Decorazioni));
    for Posizione := 0 to High(Decorazioni) do
      Decorazioni[Posizione] := SenzaCifre(TestoConfrontabile(FOpzioni.Decorazioni[Posizione]));
    Inizio := 0;
    while Inizio < Contenuti.Count do
    begin
      Migliore := -1;
      MiglioreUnito := '';
      if not FRegoleTesto.ContainsKey(Contenuti[Inizio]) then
      begin
        Unito := '';
        Fine := Inizio;
        while (Fine < Contenuti.Count) and (Pagine[Fine] = Pagine[Inizio]) and not FRegoleTesto.ContainsKey(Contenuti[Fine]) do
        begin
          Unito := Unito + SenzaCifre(Testi[Fine]);
          if not InUnaDecorazione(Unito, Decorazioni) then
            Break;
          Migliore := Fine;
          MiglioreUnito := Unito;
          Inc(Fine);
        end;
      end;
      if (Migliore >= 0) and (Length(MiglioreUnito) >= 4) then
      begin
        for Posizione := Inizio to Migliore do
        begin
          Contenuti[Posizione].Ruolo := prArtefatto;
          Inc(FEsito.TestiDecorazione);
        end;
        Inizio := Migliore + 1;
      end
      else
        Inc(Inizio);
    end;
  end;

begin
  if (Length(FOpzioni.Testi) = 0) and (Length(FOpzioni.Decorazioni) = 0) then
    exit;
  Flusso := TStringBuilder.Create;
  Proprietari := TList<Integer>.Create;
  Contenuti := TList<TPdfUnita>.Create;
  Pagine := TList<Integer>.Create;
  Testi := TList<string>.Create;
  try
    for IndiceRegola := 0 to High(FOpzioni.Testi) do
    begin
      Normale := TestoConfrontabile(FOpzioni.Testi[IndiceRegola].Testo);
      Flusso.Append(Normale);
      for Indice := 1 to Length(Normale) do
        Proprietari.Add(IndiceRegola);
    end;
    Sorgente := Flusso.ToString;
    SetLength(Usati, Length(Sorgente));

    for IndicePagina := 0 to FAnalisi.Count - 1 do
      for Unita in FAnalisi[IndicePagina].Unita do
        if Unita.Tipo = tuTesto then
        begin
          Normale := TestoConfrontabile(Unita.Testo);
          if Normale <> '' then
          begin
            Contenuti.Add(Unita);
            Pagine.Add(IndicePagina);
            Testi.Add(Normale);
          end;
        end;

    if FOpzioni.AllineamentoPerRighe then
      AllineaPerRighe(Contenuti, Pagine, Testi)
    else
    begin
      Passata;
      Passata;
    end;

    // segni di elenco e numeri: la regola del contenuto allineato vicino sulla stessa riga
    for Indice := 0 to Contenuti.Count - 1 do
    begin
      if FRegoleTesto.ContainsKey(Contenuti[Indice]) or (Length(Testi[Indice]) > 3) then
        Continue;
      Regola := -1;
      for Passo := 0 to 1 do
      begin
        Vicino := Indice + 1 - 2 * Passo;
        if (Regola < 0) and (Vicino >= 0) and (Vicino < Contenuti.Count) and (Pagine[Vicino] = Pagine[Indice])
          and FRegoleTesto.ContainsKey(Contenuti[Vicino]) and StessaRiga(Contenuti[Vicino], Contenuti[Indice]) then
          Regola := FRegoleTesto[Contenuti[Vicino]];
      end;
      if Regola >= 0 then
        FRegoleTesto.Add(Contenuti[Indice], Regola);
    end;

    MarcaDecorazioni;

    FEsito.TestiAllineati := FRegoleTesto.Count;
    FEsito.TestiNonAllineati := Contenuti.Count - FRegoleTesto.Count - FEsito.TestiDecorazione;
    if FEsito.TestiNonAllineati > 0 then
      FAvvisi.Add(Format('regole per testo: %d contenuti di testo su %d non allineati, lasciati all''euristica',
        [FEsito.TestiNonAllineati, Contenuti.Count]));
  finally
    Testi.Free;
    Pagine.Free;
    Contenuti.Free;
    Proprietari.Free;
    Flusso.Free;
  end;
end;

procedure TCorrettore.AllineaPerRighe(Contenuti: TList<TPdfUnita>; Pagine: TList<Integer>; Testi: TList<string>);
// Fogli di calcolo. I contenuti si raggruppano per linea (stessa pagina, stessa linea di base) in
// ordine di lettura, dall'alto. Per ogni linea si cerca la riga del foglio (Gruppo) in cui tutti i
// suoi contenuti trovano posto in celle non ancora usate: fra le righe possibili vince quella piu'
// vicina alla riga che segue l'ultima abbinata sulla stessa pagina, perche' le linee scendono come
// le righe (anche sulle pagine che portano le colonne che non stavano sulla prima). Un contenuto
// puo' essere solo una parte del testo della cella (testo a capo in una cella alta o unita): si
// cerca dentro il testo della cella, nelle parti non usate. Due celle uguali della stessa riga si
// prendono da sinistra, come i contenuti. Una linea che non sta tutta in una riga si prova
// contenuto per contenuto.
var
  Normali: TArray<string>;
  Usati: TArray<TArray<Boolean>>;
  PerGruppo: TObjectDictionary<Integer, TList<Integer>>;
  Gruppi: TList<Integer>;
  Ordine, Linea, Singolo: TList<Integer>;
  Indice, Posizione, Precedente, PaginaCorrente: Integer;
  Elenco: TList<Integer>;

  // posizione del testo nella regola in una parte libera di Prova, 0 se non c'e'
  function PosizioneLibera(Regola: Integer; const Testo: string; const Prova: TArray<Boolean>): Integer;
  var
    Inizio, Carattere: Integer;
    Libero: Boolean;
  begin
    Inizio := Pos(Testo, Normali[Regola]);
    while Inizio > 0 do
    begin
      Libero := True;
      for Carattere := Inizio to Inizio + Length(Testo) - 1 do
        if Prova[Carattere - 1] then
        begin
          Libero := False;
          Break;
        end;
      if Libero then
        exit(Inizio);
      Inizio := Pos(Testo, Normali[Regola], Inizio + 1);
    end;
    result := 0;
  end;

  // colloca i contenuti (gia' da sinistra a destra) nelle celle della riga; con Applica vero
  // registra le regole e segna le parti usate
  function Colloca(Gruppo: Integer; Membri: TList<Integer>; Applica: Boolean): Boolean;
  var
    Prove: TDictionary<Integer, TArray<Boolean>>;
    Membro, Regola, Inizio, Carattere: Integer;
    Prova: TArray<Boolean>;
    Trovata: Boolean;
  begin
    result := True;
    Prove := TDictionary<Integer, TArray<Boolean>>.Create;
    try
      for Membro in Membri do
      begin
        Trovata := False;
        for Regola in PerGruppo[Gruppo] do
        begin
          if not Prove.TryGetValue(Regola, Prova) then
            Prova := Copy(Usati[Regola]);
          Inizio := PosizioneLibera(Regola, Testi[Membro], Prova);
          if Inizio > 0 then
          begin
            for Carattere := Inizio to Inizio + Length(Testi[Membro]) - 1 do
              Prova[Carattere - 1] := True;
            Prove.AddOrSetValue(Regola, Prova);
            if Applica then
              FRegoleTesto.AddOrSetValue(Contenuti[Membro], Regola);
            Trovata := True;
            Break;
          end;
        end;
        if not Trovata then
          exit(False);
      end;
      if Applica then
        for var Coppia in Prove do
          Usati[Coppia.Key] := Coppia.Value;
    finally
      Prove.Free;
    end;
  end;

  // la riga del foglio per i contenuti, la piu' vicina a quella attesa; 0 se nessuna
  function Abbina(Membri: TList<Integer>): Integer;
  var
    Gruppo, Distanza, Migliore: Integer;
  begin
    result := 0;
    Migliore := MaxInt;
    for Gruppo in Gruppi do
    begin
      Distanza := Abs(Gruppo - (Precedente + 1));
      if (Distanza < Migliore) and Colloca(Gruppo, Membri, False) then
      begin
        result := Gruppo;
        Migliore := Distanza;
      end;
    end;
    if result > 0 then
    begin
      Colloca(result, Membri, True);
      Precedente := result;
    end;
  end;

  procedure ChiudiLinea;
  var
    Membro: Integer;
  begin
    if Linea.Count = 0 then
      exit;
    Linea.Sort(TComparer<Integer>.Construct(
      function(const Sinistra, Destra: Integer): Integer
      begin
        result := CompareValue(Contenuti[Sinistra].InizioX, Contenuti[Destra].InizioX);
      end));
    if Abbina(Linea) = 0 then
      for Membro in Linea do
      begin
        Singolo.Clear;
        Singolo.Add(Membro);
        Abbina(Singolo);
      end;
    Linea.Clear;
  end;

begin
  SetLength(Normali, Length(FOpzioni.Testi));
  SetLength(Usati, Length(FOpzioni.Testi));
  PerGruppo := TObjectDictionary<Integer, TList<Integer>>.Create([doOwnsValues]);
  Gruppi := TList<Integer>.Create;
  Ordine := TList<Integer>.Create;
  Linea := TList<Integer>.Create;
  Singolo := TList<Integer>.Create;
  try
    for Indice := 0 to High(FOpzioni.Testi) do
    begin
      Normali[Indice] := TestoConfrontabile(FOpzioni.Testi[Indice].Testo);
      SetLength(Usati[Indice], Length(Normali[Indice]));
      if (FOpzioni.Testi[Indice].Gruppo <= 0) or (Normali[Indice] = '') then
        Continue;
      if not PerGruppo.TryGetValue(FOpzioni.Testi[Indice].Gruppo, Elenco) then
      begin
        Elenco := TList<Integer>.Create;
        PerGruppo.Add(FOpzioni.Testi[Indice].Gruppo, Elenco);
        Gruppi.Add(FOpzioni.Testi[Indice].Gruppo);
      end;
      Elenco.Add(Indice);
    end;
    Gruppi.Sort;

    // ordine di lettura: pagina, poi dall'alto, poi da sinistra
    for Indice := 0 to Contenuti.Count - 1 do
      Ordine.Add(Indice);
    Ordine.Sort(TComparer<Integer>.Construct(
      function(const Sinistra, Destra: Integer): Integer
      begin
        result := Pagine[Sinistra] - Pagine[Destra];
        if result = 0 then
          result := CompareValue(Contenuti[Destra].Linea, Contenuti[Sinistra].Linea);
        if result = 0 then
          result := CompareValue(Contenuti[Sinistra].InizioX, Contenuti[Destra].InizioX);
      end));

    PaginaCorrente := -1;
    Precedente := 0;
    for Posizione := 0 to Ordine.Count - 1 do
    begin
      Indice := Ordine[Posizione];
      if (Linea.Count > 0) and ((Pagine[Indice] <> Pagine[Linea[0]])
        or (Abs(Contenuti[Indice].Linea - Contenuti[Linea[0]].Linea) > 0.35 * Max(Contenuti[Indice].Dimensione, Contenuti[Linea[0]].Dimensione))) then
        ChiudiLinea;
      if Pagine[Indice] <> PaginaCorrente then
      begin
        PaginaCorrente := Pagine[Indice];
        Precedente := 0;
      end;
      Linea.Add(Indice);
    end;
    ChiudiLinea;
  finally
    Singolo.Free;
    Linea.Free;
    Ordine.Free;
    Gruppi.Free;
    PerGruppo.Free;
  end;
end;

procedure TCorrettore.AssegnaRuoli(IndicePagina: Integer);
var
  Analisi: TPdfPaginaAnalizzata;
  Unita: TPdfUnita;
  Indice, Zona: Integer;
  CentroX, CentroY, AreaMinima: Double;
  ElementiZona: TDictionary<string, TElementoLogico>;
  Chiave: string;
  Elemento: TElementoLogico;
  Liberi: TList<TPdfUnita>;
  Righe: TObjectList<TRiga>;
  Riga, Precedente: TRiga;
  Regola: TPdfRegolaZona;
  ElementiPagina: TList<TElementoLogico>;
  Testo: TStringBuilder;
  IndiceRegola: Integer;
  RegolaTesto: TPdfRegolaTesto;

  procedure AggiungiElemento(Nuovo: TElementoLogico);
  begin
    Nuovo.Pagina := IndicePagina;
    FElementi.Add(Nuovo);
    ElementiPagina.Add(Nuovo);
  end;

begin
  Analisi := FAnalisi[IndicePagina];
  ElementiZona := TDictionary<string, TElementoLogico>.Create;
  Liberi := TList<TPdfUnita>.Create;
  Righe := TObjectList<TRiga>.Create(True);
  ElementiPagina := TList<TElementoLogico>.Create;
  Testo := TStringBuilder.Create;
  try
    // 1. regole per zona (descrizione del modello)
    for Unita in Analisi.Unita do
    begin
      if Unita.Tipo = tuTesto then
      begin
        CentroX := (Unita.InizioX + Unita.FineX) / 2;
        CentroY := Unita.Linea + Unita.Dimensione * 0.3;
      end
      else
      begin
        CentroX := (Unita.Sinistra + Unita.Destra) / 2;
        CentroY := (Unita.Basso + Unita.Alto) / 2;
      end;
      // fra le zone che contengono il centro vince la piu' piccola (un memo dentro una cornice);
      // le zone di testo (paragrafi e titoli) raccolgono solo testo: sfondi e bordi del memo
      // restano decorazione
      Zona := -1;
      AreaMinima := MaxDouble;
      for Indice := 0 to High(FOpzioni.Zone) do
      begin
        Regola := FOpzioni.Zone[Indice];
        if ((Regola.Pagina = 0) or (Regola.Pagina = IndicePagina + 1))
          and (CentroX >= Regola.Sinistra) and (CentroX <= Regola.Destra)
          and (CentroY >= Regola.Basso) and (CentroY <= Regola.Alto)
          and ((Unita.Tipo = tuTesto) or not (Regola.Ruolo in [prParagrafo, prTitolo1..Pdf.Contenuto.prTitolo6, prIntestazioneCella, prCella]))
          and ((Regola.Destra - Regola.Sinistra) * (Regola.Alto - Regola.Basso) < AreaMinima) then
        begin
          Zona := Indice;
          AreaMinima := (Regola.Destra - Regola.Sinistra) * (Regola.Alto - Regola.Basso);
        end;
      end;
      if Zona >= 0 then
      begin
        Regola := FOpzioni.Zone[Zona];
        Unita.Ruolo := Regola.Ruolo;
        if Regola.Ruolo <> prArtefatto then
        begin
          // una cella di tabella raccoglie tutte le zone con la stessa tabella, riga e colonna
          if Regola.Tabella > 0 then
            Chiave := Format('T%d/%d/%d', [Regola.Tabella, Regola.Riga, Regola.Colonna])
          else
            Chiave := IntToStr(Zona);
          if not ElementiZona.TryGetValue(Chiave, Elemento) then
          begin
            Elemento := TElementoLogico.Create;
            Elemento.Ruolo := Regola.Ruolo;
            Elemento.TestoAlternativo := Regola.TestoAlternativo;
            Elemento.DaRegola := True;
            Elemento.Alto := Regola.Alto;
            Elemento.Sinistra := Regola.Sinistra;
            Elemento.Tabella := Regola.Tabella;
            Elemento.Riga := Regola.Riga;
            Elemento.Colonna := Regola.Colonna;
            AggiungiElemento(Elemento);
            ElementiZona.Add(Chiave, Elemento);
          end;
          Elemento.Unita.Add(Unita);
          Elemento.Alto := Max(Elemento.Alto, Regola.Alto);
          Elemento.Sinistra := Min(Elemento.Sinistra, Regola.Sinistra);
          if Trim(Unita.Testo) <> '' then
          begin
            // nelle celle "204" "," "80" si legge "204,80"
            if (Elemento.Tabella > 0) and (CharInSet(Trim(Unita.Testo)[1], [',', '.']) or Elemento.Testo.EndsWith(',') or Elemento.Testo.EndsWith('.')) then
              Elemento.Testo := Elemento.Testo + Trim(Unita.Testo)
            else
              Elemento.Testo := Trim(Elemento.Testo + ' ' + Trim(Unita.Testo));
          end;
        end;
      end
      else if (Unita.Tipo = tuTesto) and FRegoleTesto.TryGetValue(Unita, IndiceRegola) then
      begin
        // regola per testo: un elemento per paragrafo del documento sorgente (o per cella) e per pagina
        RegolaTesto := FOpzioni.Testi[IndiceRegola];
        Unita.Ruolo := RegolaTesto.Ruolo;
        if RegolaTesto.Ruolo <> prArtefatto then
        begin
          if RegolaTesto.Tabella > 0 then
            Chiave := Format('T%d/%d/%d', [RegolaTesto.Tabella, RegolaTesto.Riga, RegolaTesto.Colonna])
          else if RegolaTesto.Gruppo > 0 then
            // le celle di una riga del foglio fuori dalle tabelle: un paragrafo
            Chiave := 'G' + IntToStr(RegolaTesto.Gruppo)
          else
            Chiave := 'R' + IntToStr(IndiceRegola);
          if not ElementiZona.TryGetValue(Chiave, Elemento) then
          begin
            Elemento := TElementoLogico.Create;
            Elemento.Ruolo := RegolaTesto.Ruolo;
            Elemento.TestoAlternativo := RegolaTesto.TestoAlternativo;
            Elemento.DaRegola := True;
            Elemento.DaTesto := True;
            Elemento.Testo := Trim(RegolaTesto.Testo);
            Elemento.Alto := Unita.Linea + Unita.Dimensione;
            Elemento.Sinistra := Unita.Sinistra;
            Elemento.Tabella := RegolaTesto.Tabella;
            Elemento.Riga := RegolaTesto.Riga;
            Elemento.Colonna := RegolaTesto.Colonna;
            AggiungiElemento(Elemento);
            ElementiZona.Add(Chiave, Elemento);
          end
          else if Elemento.DaTesto and ((RegolaTesto.Tabella > 0) or (RegolaTesto.Gruppo > 0))
            and (Pos(Trim(RegolaTesto.Testo), Elemento.Testo) = 0) then
            // cella con piu' paragrafi, o piu' celle di una riga del foglio
            Elemento.Testo := Trim(Elemento.Testo + ' ' + Trim(RegolaTesto.Testo));
          Elemento.Unita.Add(Unita);
          Elemento.Alto := Max(Elemento.Alto, Unita.Linea + Unita.Dimensione);
          Elemento.Sinistra := Min(Elemento.Sinistra, Unita.Sinistra);
        end;
      end;
    end;

    // celle di tabella: contenuti in ordine di lettura (dall'alto, da sinistra), non nell'ordine del
    // flusso, e testo ricomposto: "204" "," "80" scritti in quest'ordine o no si leggono "204,80"
    for Elemento in ElementiPagina do
      if (Elemento.Tabella > 0) and not Elemento.DaTesto then
      begin
        Elemento.Unita.Sort(TComparer<TPdfUnita>.Construct(
          function(const Sinistra, Destra: TPdfUnita): Integer
          begin
            if Abs(Sinistra.Linea - Destra.Linea) > 0.35 * Max(Sinistra.Dimensione, Destra.Dimensione) then
              result := CompareValue(Destra.Linea, Sinistra.Linea)
            else
              result := CompareValue(Sinistra.InizioX, Destra.InizioX);
          end));
        Elemento.Testo := '';
        for Unita in Elemento.Unita do
          if Trim(Unita.Testo) <> '' then
          begin
            if (Elemento.Testo <> '') and (CharInSet(Trim(Unita.Testo)[1], [',', '.']) or Elemento.Testo.EndsWith(',') or Elemento.Testo.EndsWith('.')) then
              Elemento.Testo := Elemento.Testo + Trim(Unita.Testo)
            else
              Elemento.Testo := Trim(Elemento.Testo + ' ' + Trim(Unita.Testo));
          end;
      end;

    // 2. il resto: grafica e immagini decorative, testo da raggruppare
    for Unita in Analisi.Unita do
    begin
      if Unita.Ruolo <> prNessuno then
        Continue;
      if Unita.Tipo <> tuTesto then
      begin
        Unita.Ruolo := prArtefatto;
        if Unita.Tipo in [tuImmagine, tuImmagineInLinea] then
          FAvvisi.Add(Format('pagina %d: immagine %s senza testo alternativo, marcata come decorazione', [IndicePagina + 1, string(Unita.NomeRisorsa)]));
      end
      else if Trim(Unita.Testo) = '' then
      begin
        Unita.Ruolo := prArtefatto;
        if Unita.Testo = '' then
          FAvvisi.Add(Format('pagina %d: testo senza mappa ToUnicode', [IndicePagina + 1]));
      end
      else
        Liberi.Add(Unita);
    end;

    // 3. righe: stessa linea di base
    Liberi.Sort(TComparer<TPdfUnita>.Construct(
      function(const Sinistra, Destra: TPdfUnita): Integer
      begin
        result := CompareValue(Destra.Linea, Sinistra.Linea);
        if result = 0 then
          result := CompareValue(Sinistra.InizioX, Destra.InizioX);
      end));
    Riga := nil;
    for Unita in Liberi do
    begin
      if (Riga = nil) or (Abs(Unita.Linea - Riga.Linea) > 0.35 * Max(Unita.Dimensione, Riga.Dimensione)) then
      begin
        Riga := TRiga.Create;
        Riga.Linea := Unita.Linea;
        Riga.Dimensione := Unita.Dimensione;
        Riga.Grassetto := True;
        Riga.Sinistra := MaxDouble;
        Riga.Destra := -MaxDouble;
        Righe.Add(Riga);
      end;
      Riga.Unita.Add(Unita);
      Riga.Dimensione := Max(Riga.Dimensione, Unita.Dimensione);
      Riga.Grassetto := Riga.Grassetto and Unita.Grassetto;
      Riga.Sinistra := Min(Riga.Sinistra, Unita.Sinistra);
      Riga.Destra := Max(Riga.Destra, Unita.Destra);
    end;
    for Riga in Righe do
    begin
      Riga.Unita.Sort(TComparer<TPdfUnita>.Construct(
        function(const Sinistra, Destra: TPdfUnita): Integer
        begin
          result := CompareValue(Sinistra.InizioX, Destra.InizioX);
        end));
      Testo.Clear;
      for Indice := 0 to Riga.Unita.Count - 1 do
      begin
        if (Indice > 0) and (Riga.Unita[Indice].InizioX - Riga.Unita[Indice - 1].FineX > 0.15 * Riga.Dimensione)
          and not Riga.Unita[Indice - 1].Testo.EndsWith(' ') and not Riga.Unita[Indice].Testo.StartsWith(' ') then
          Testo.Append(' ');
        Testo.Append(Riga.Unita[Indice].Testo);
      end;
      Riga.Testo := Trim(Testo.ToString);
    end;

    // 4. paragrafi: righe vicine con lo stesso carattere
    Elemento := nil;
    Precedente := nil;
    for Riga in Righe do
    begin
      if (Elemento = nil) or (Precedente = nil)
        or (Abs(Riga.Dimensione - Precedente.Dimensione) > 0.6)
        or (Riga.Grassetto <> Precedente.Grassetto)
        or (Precedente.Linea - Riga.Linea > 1.7 * Riga.Dimensione)
        or (Riga.Sinistra > Precedente.Destra) or (Riga.Destra < Precedente.Sinistra) then
      begin
        Elemento := TElementoLogico.Create;
        Elemento.Ruolo := prParagrafo;
        Elemento.Alto := Riga.Linea + Riga.Dimensione;
        Elemento.Sinistra := Riga.Sinistra;
        Elemento.Dimensione := Riga.Dimensione;
        Elemento.Grassetto := Riga.Grassetto;
        AggiungiElemento(Elemento);
      end;
      Elemento.Unita.AddRange(Riga.Unita);
      Elemento.Sinistra := Min(Elemento.Sinistra, Riga.Sinistra);
      Inc(Elemento.Righe);
      if Elemento.Testo = '' then
        Elemento.Testo := Riga.Testo
      else if Elemento.Testo.EndsWith('-') then
        Elemento.Testo := Elemento.Testo + Riga.Testo
      else
        Elemento.Testo := Elemento.Testo + ' ' + Riga.Testo;
      for Unita in Riga.Unita do
        Unita.Ruolo := prParagrafo;
      Precedente := Riga;
    end;

    // 5. ordine di lettura della pagina: dall'alto in basso, da sinistra a destra
    ElementiPagina.Sort(TComparer<TElementoLogico>.Construct(
      function(const Sinistra, Destra: TElementoLogico): Integer
      begin
        if Abs(Sinistra.Alto - Destra.Alto) > 2 then
          result := CompareValue(Destra.Alto, Sinistra.Alto)
        else
          result := CompareValue(Sinistra.Sinistra, Destra.Sinistra);
      end));
    // FElementi deve seguire l'ordine di lettura: si riaccodano quelli della pagina
    for Elemento in ElementiPagina do
      FElementi.Extract(Elemento);
    for Elemento in ElementiPagina do
      FElementi.Add(Elemento);
  finally
    Testo.Free;
    ElementiPagina.Free;
    Righe.Free;
    Liberi.Free;
    ElementiZona.Free;
  end;
end;

procedure TCorrettore.ClassificaTitoli;
// Un titolo e' breve: un paragrafo di piu' righe o caratteri dei limiti resta paragrafo anche se il
// carattere e' grande. Il confronto col corpo usa il corpo della pagina dell'elemento.
const
  RigheMassimeTitolo = 3;
  CaratteriMassimiTitolo = 200;
var
  Dimensioni: TList<Double>;
  Elemento: TElementoLogico;
  Chiave: Double;
  Livello, Precedente: Integer;

  // Testo che puo' essere un titolo: almeno meta' lettere (non importi, codici, date) e non fatto per
  // lo piu' di caratteri isolati (le caselle dei moduli, "C M U S V T 9 2 ...")
  function TestoDaTitolo(const Testo: string): Boolean;
  var
    Parole: TArray<string>;
    Parola: string;
    Carattere: Char;
    Lettere, Visibili, Isolati, Contate: Integer;
  begin
    Lettere := 0;
    Visibili := 0;
    for Carattere in Testo do
      if not Carattere.IsWhiteSpace then
      begin
        Inc(Visibili);
        if Carattere.IsLetter then
          Inc(Lettere);
      end;
    Isolati := 0;
    Contate := 0;
    Parole := Testo.Split([' '], TStringSplitOptions.ExcludeEmpty);
    for Parola in Parole do
    begin
      Inc(Contate);
      if Length(Parola) = 1 then
        Inc(Isolati);
    end;
    result := (Visibili > 0) and (Lettere * 2 >= Visibili) and ((Contate < 4) or (Isolati * 2 < Contate));
  end;

  function Candidato(Elemento: TElementoLogico): Boolean;
  begin
    result := not Elemento.DaRegola and (Elemento.Ruolo = prParagrafo)
      and (Elemento.Righe <= RigheMassimeTitolo) and (Length(Elemento.Testo) <= CaratteriMassimiTitolo)
      and (Elemento.Dimensione >= FCorpoPagina[Elemento.Pagina] * 1.15)
      and TestoDaTitolo(Elemento.Testo);
  end;

begin
  Dimensioni := TList<Double>.Create;
  try
    for Elemento in FElementi do
      if Candidato(Elemento) then
      begin
        Chiave := Round(Elemento.Dimensione * 2) / 2;
        if not Dimensioni.Contains(Chiave) then
          Dimensioni.Add(Chiave);
      end;
    Dimensioni.Sort(TComparer<Double>.Construct(
      function(const Sinistra, Destra: Double): Integer
      begin
        result := CompareValue(Destra, Sinistra);
      end));
    for Elemento in FElementi do
    begin
      if Elemento.DaRegola or (Elemento.Ruolo <> prParagrafo) then
        Continue;
      if not FOpzioni.TitoliDaEuristica then
        Continue;
      Chiave := Round(Elemento.Dimensione * 2) / 2;
      if Candidato(Elemento) then
        Livello := Dimensioni.IndexOf(Chiave) + 1
      else
        Livello := 0;
      if (Livello = 0) and FOpzioni.GrassettoComeTitolo and Elemento.Grassetto and (Elemento.Righe = 1)
        and (Length(Elemento.Testo) <= 80) and (Elemento.Dimensione >= FCorpoPagina[Elemento.Pagina] - 0.6)
        and TestoDaTitolo(Elemento.Testo) then
        Livello := Dimensioni.Count + 1;
      if Livello > 0 then
        Elemento.Ruolo := TitoloDiLivello(Livello);
    end;
    // i livelli non saltano: il primo titolo e' H1, ognuno al massimo uno piu' del precedente
    Precedente := 0;
    for Elemento in FElementi do
      if EUnTitolo(Elemento.Ruolo) then
      begin
        Livello := Min(LivelloDelTitolo(Elemento.Ruolo), Precedente + 1);
        Elemento.Ruolo := TitoloDiLivello(Livello);
        Precedente := Livello;
      end;
  finally
    Dimensioni.Free;
  end;
end;

function TCorrettore.ScriviContenuto(IndicePagina: Integer; Genitori: TList<Integer>): TBytes;
var
  Analisi: TPdfPaginaAnalizzata;
  Inizi, Fini: TDictionary<Integer, TPdfUnita>;
  Unita: TPdfUnita;
  Indice: Integer;
  Istruzione: TPdfIstruzione;
  Uscita: TBytesStream;
  Elemento: TElementoLogico;
  Dati: TBytes;
begin
  Analisi := FAnalisi[IndicePagina];
  Dati := Analisi.Dati;
  Inizi := TDictionary<Integer, TPdfUnita>.Create;
  Fini := TDictionary<Integer, TPdfUnita>.Create;
  Uscita := TBytesStream.Create;
  try
    for Unita in Analisi.Unita do
    begin
      Inizi.AddOrSetValue(Unita.IndiceInizio, Unita);
      Fini.AddOrSetValue(Unita.IndiceFine, Unita);
    end;
    for Indice := 0 to Analisi.Istruzioni.Count - 1 do
    begin
      Istruzione := Analisi.Istruzioni[Indice];
      // le marcature esistenti si tolgono: si riscrivono tutte da capo
      // (la chiusura di un'unita' che finisce su una di esse si scrive comunque)
      if (Istruzione.Operatore = 'BMC') or (Istruzione.Operatore = 'BDC') or (Istruzione.Operatore = 'EMC') then
      begin
        if Fini.TryGetValue(Indice, Unita) and not Inizi.ContainsKey(Indice) then
          ScriviTesto(Uscita, 'EMC'#10);
        Continue;
      end;
      if Inizi.TryGetValue(Indice, Unita) then
      begin
        if (Unita.Elemento < 0) or (Unita.Ruolo = prArtefatto) then
        begin
          ScriviTesto(Uscita, '/Artifact BMC'#10);
          Inc(FEsito.Artefatti);
        end
        else
        begin
          Elemento := FElementi[Unita.Elemento];
          Unita.MCID := Genitori.Count;
          Genitori.Add(Elemento.Numero);
          ScriviTesto(Uscita, '/' + NomeRuolo(Elemento.Ruolo) + RawByteString(Format(' <</MCID %d>> BDC'#10, [Unita.MCID])));
          Inc(FEsito.ContenutiMarcati);
        end;
      end;
      if Istruzione.Fine > Istruzione.Inizio then
        Uscita.WriteBuffer(Dati[Istruzione.Inizio], Istruzione.Fine - Istruzione.Inizio);
      ScriviTesto(Uscita, #10);
      if Fini.TryGetValue(Indice, Unita) then
        ScriviTesto(Uscita, 'EMC'#10);
    end;
    result := Copy(Uscita.Bytes, 0, Uscita.Size);
  finally
    Uscita.Free;
    Fini.Free;
    Inizi.Free;
  end;
end;

function TCorrettore.CreaMetadati(const Titolo: string; Info: TPdfValore; VecchiMetadati: TPdfValore): TBytes;
var
  Xml: TStringBuilder;
  Vecchio: string;
  ParteA, ConformitaA: string;

  function Voce(const Chiave: RawByteString; out Valore: string): Boolean;
  var
    Elemento: TPdfValore;
  begin
    Valore := '';
    result := False;
    if Info = nil then
      exit;
    Elemento := FDocumento.Risolvi(Info.Valore(Chiave));
    if (Elemento <> nil) and (Elemento.Tipo = ptStringa) then
    begin
      Valore := Elemento.ComeTesto;
      result := True;
    end;
  end;

var
  Valore: string;
begin
  ParteA := '';
  ConformitaA := '';
  if (VecchiMetadati <> nil) and (VecchiMetadati.Tipo = ptFlusso) then
  begin
    try
      Vecchio := TEncoding.UTF8.GetString(FDocumento.DatiFlusso(VecchiMetadati));
      ParteA := ValoreXmp(Vecchio, 'pdfaid:part');
      ConformitaA := ValoreXmp(Vecchio, 'pdfaid:conformance');
    except
      on E: Exception do
        FAvvisi.Add('metadati XMP originali illeggibili: ' + E.Message);
    end;
  end;
  Xml := TStringBuilder.Create;
  try
    Xml.Append('<?xpacket begin="'#$FEFF'" id="W5M0MpCehiHzreSzNTczkc9d"?>'#10);
    Xml.Append('<x:xmpmeta xmlns:x="adobe:ns:meta/">'#10);
    Xml.Append('<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'#10);
    Xml.Append('<rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/">'#10);
    Xml.Append('<dc:format>application/pdf</dc:format>'#10);
    Xml.Append('<dc:title><rdf:Alt><rdf:li xml:lang="x-default">' + TestoXml(Titolo) + '</rdf:li></rdf:Alt></dc:title>'#10);
    if Voce('Author', Valore) then
      Xml.Append('<dc:creator><rdf:Seq><rdf:li>' + TestoXml(Valore) + '</rdf:li></rdf:Seq></dc:creator>'#10);
    if Voce('Subject', Valore) then
      Xml.Append('<dc:description><rdf:Alt><rdf:li xml:lang="x-default">' + TestoXml(Valore) + '</rdf:li></rdf:Alt></dc:description>'#10);
    Xml.Append('<dc:language><rdf:Bag><rdf:li>' + TestoXml(FOpzioni.Lingua) + '</rdf:li></rdf:Bag></dc:language>'#10);
    Xml.Append('</rdf:Description>'#10);
    Xml.Append('<rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/">'#10);
    if Voce('Creator', Valore) then
      Xml.Append('<xmp:CreatorTool>' + TestoXml(Valore) + '</xmp:CreatorTool>'#10);
    if Voce('CreationDate', Valore) and (DataXmp(Valore) <> '') then
      Xml.Append('<xmp:CreateDate>' + DataXmp(Valore) + '</xmp:CreateDate>'#10);
    if Voce('ModDate', Valore) and (DataXmp(Valore) <> '') then
      Xml.Append('<xmp:ModifyDate>' + DataXmp(Valore) + '</xmp:ModifyDate>'#10);
    Xml.Append('</rdf:Description>'#10);
    Xml.Append('<rdf:Description rdf:about="" xmlns:pdf="http://ns.adobe.com/pdf/1.3/">'#10);
    if Voce('Producer', Valore) then
      Xml.Append('<pdf:Producer>' + TestoXml(Valore) + '</pdf:Producer>'#10);
    if Voce('Keywords', Valore) then
      Xml.Append('<pdf:Keywords>' + TestoXml(Valore) + '</pdf:Keywords>'#10);
    Xml.Append('</rdf:Description>'#10);
    if ParteA <> '' then
    begin
      Xml.Append('<rdf:Description rdf:about="" xmlns:pdfaid="http://www.aiim.org/pdfa/ns/id/">'#10);
      Xml.Append('<pdfaid:part>' + TestoXml(ParteA) + '</pdfaid:part>'#10);
      if ConformitaA <> '' then
        Xml.Append('<pdfaid:conformance>' + TestoXml(ConformitaA) + '</pdfaid:conformance>'#10);
      Xml.Append('</rdf:Description>'#10);
    end;
    Xml.Append('<rdf:Description rdf:about="" xmlns:pdfuaid="http://www.aiim.org/pdfua/ns/id/">'#10);
    Xml.Append('<pdfuaid:part>1</pdfuaid:part>'#10);
    Xml.Append('</rdf:Description>'#10);
    if ParteA <> '' then
    begin
      // PDF/A: lo schema pdfuaid non e' predefinito e va dichiarato
      Xml.Append('<rdf:Description rdf:about="" xmlns:pdfaExtension="http://www.aiim.org/pdfa/ns/extension/"' +
        ' xmlns:pdfaSchema="http://www.aiim.org/pdfa/ns/schema#" xmlns:pdfaProperty="http://www.aiim.org/pdfa/ns/property#">'#10);
      Xml.Append('<pdfaExtension:schemas><rdf:Bag><rdf:li rdf:parseType="Resource">'#10);
      Xml.Append('<pdfaSchema:schema>PDF/UA Universal Accessibility Schema</pdfaSchema:schema>'#10);
      Xml.Append('<pdfaSchema:namespaceURI>http://www.aiim.org/pdfua/ns/id/</pdfaSchema:namespaceURI>'#10);
      Xml.Append('<pdfaSchema:prefix>pdfuaid</pdfaSchema:prefix>'#10);
      Xml.Append('<pdfaSchema:property><rdf:Seq><rdf:li rdf:parseType="Resource">'#10);
      Xml.Append('<pdfaProperty:name>part</pdfaProperty:name>'#10);
      Xml.Append('<pdfaProperty:valueType>Integer</pdfaProperty:valueType>'#10);
      Xml.Append('<pdfaProperty:category>internal</pdfaProperty:category>'#10);
      Xml.Append('<pdfaProperty:description>Indicates, which part of ISO 14289 standard is followed</pdfaProperty:description>'#10);
      Xml.Append('</rdf:li></rdf:Seq></pdfaSchema:property>'#10);
      Xml.Append('</rdf:li></rdf:Bag></pdfaExtension:schemas>'#10);
      Xml.Append('</rdf:Description>'#10);
    end;
    Xml.Append('</rdf:RDF>'#10);
    Xml.Append('</x:xmpmeta>'#10);
    Xml.Append(StringOfChar(' ', 1024) + #10);
    Xml.Append('<?xpacket end="w"?>');
    result := TEncoding.UTF8.GetBytes(Xml.ToString);
  finally
    Xml.Free;
  end;
end;

// Numero dei glifi di un programma TrueType (campo numGlyphs della tabella
// maxp); -1 se il programma non e' leggibile.
function GlifiDelProgramma(const Programma: TBytes): Integer;
var
  NumeroTabelle, Indice, Voce, Posizione: Integer;

  function Parola(Inizio: Integer): Integer;
  begin
    result := (Programma[Inizio] shl 8) or Programma[Inizio + 1];
  end;

  function Lunga(Inizio: Integer): Int64;
  begin
    result := (Int64(Programma[Inizio]) shl 24) or (Programma[Inizio + 1] shl 16)
      or (Programma[Inizio + 2] shl 8) or Programma[Inizio + 3];
  end;

begin
  result := -1;
  if Length(Programma) < 12 then
    exit;
  NumeroTabelle := Parola(4);
  for Indice := 0 to NumeroTabelle - 1 do
  begin
    Voce := 12 + Indice * 16;
    if Voce + 16 > Length(Programma) then
      exit;
    if (Programma[Voce] = Ord('m')) and (Programma[Voce + 1] = Ord('a'))
      and (Programma[Voce + 2] = Ord('x')) and (Programma[Voce + 3] = Ord('p')) then
    begin
      if Lunga(Voce + 8) + 6 > Length(Programma) then
        exit;
      Posizione := Integer(Lunga(Voce + 8));
      result := Parola(Posizione + 4);
      exit;
    end;
  end;
end;

// Larghezze di avanzamento di ogni glifo di un programma TrueType, in millesimi
// di em (come la voce W di un CIDFont): tabelle head (unitsPerEm), hhea
// (numberOfHMetrics), hmtx e maxp (numGlyphs). I glifi oltre numberOfHMetrics
// hanno l'ultima larghezza. Vettore vuoto se il programma non e' leggibile.
function LarghezzeDelProgramma(const Programma: TBytes): TArray<Integer>;
var
  Testa, Orizzontale, Metriche, Massimi: Integer;
  LunghezzaMetriche: Int64;
  UnitaPerEm, NumeroMetriche, Glifi, Indice, Voce: Integer;

  function Parola(Inizio: Integer): Integer;
  begin
    result := (Programma[Inizio] shl 8) or Programma[Inizio + 1];
  end;

  function Lunga(Inizio: Integer): Int64;
  begin
    result := (Int64(Programma[Inizio]) shl 24) or (Programma[Inizio + 1] shl 16)
      or (Programma[Inizio + 2] shl 8) or Programma[Inizio + 3];
  end;

  // posizione di una tabella, -1 se manca o esce dal file
  function Trova(const Nome: AnsiString; out Lunghezza: Int64): Integer;
  var
    NumeroTabelle, Giro, Elenco: Integer;
  begin
    result := -1;
    Lunghezza := 0;
    NumeroTabelle := Parola(4);
    for Giro := 0 to NumeroTabelle - 1 do
    begin
      Elenco := 12 + Giro * 16;
      if Elenco + 16 > Length(Programma) then
        exit;
      if (Programma[Elenco] = Ord(Nome[1])) and (Programma[Elenco + 1] = Ord(Nome[2]))
        and (Programma[Elenco + 2] = Ord(Nome[3])) and (Programma[Elenco + 3] = Ord(Nome[4])) then
      begin
        Lunghezza := Lunga(Elenco + 12);
        if Lunga(Elenco + 8) + Lunghezza > Length(Programma) then
          exit;
        result := Integer(Lunga(Elenco + 8));
        exit;
      end;
    end;
  end;

var
  Ignorata: Int64;
begin
  SetLength(result, 0);
  if Length(Programma) < 12 then
    exit;
  Testa := Trova('head', Ignorata);
  if (Testa < 0) or (Ignorata < 20) then
    exit;
  Orizzontale := Trova('hhea', Ignorata);
  if (Orizzontale < 0) or (Ignorata < 36) then
    exit;
  Metriche := Trova('hmtx', LunghezzaMetriche);
  if Metriche < 0 then
    exit;
  Massimi := Trova('maxp', Ignorata);
  if (Massimi < 0) or (Ignorata < 6) then
    exit;
  UnitaPerEm := Parola(Testa + 18);
  NumeroMetriche := Parola(Orizzontale + 34);
  Glifi := Parola(Massimi + 4);
  if (UnitaPerEm <= 0) or (NumeroMetriche <= 0) or (Glifi <= 0)
    or (Int64(NumeroMetriche) * 4 > LunghezzaMetriche) then
    exit;
  SetLength(result, Glifi);
  for Indice := 0 to Glifi - 1 do
  begin
    Voce := Indice;
    if Voce >= NumeroMetriche then
      Voce := NumeroMetriche - 1;
    result[Indice] := Round(Parola(Metriche + Voce * 4) * 1000 / UnitaPerEm);
  end;
end;

procedure TCorrettore.CorreggiCaratteri;
var
  Numero: Integer;
  Oggetto: TPdfValore;
  Copia: TPdfValore;

  // Con PartialEmbedding FastReport incorpora un sottoinsieme del carattere
  // che conserva la tabella dei glifi intera (i glifi non usati restano vuoti)
  // e scrive nel CIDSet i soli glifi usati: veraPDF lo rifiuta (PDF/UA-1
  // 7.21.4.2), perche' il CIDSet deve elencare ogni CID presente nel programma
  // del carattere. Con CIDToGIDMap Identity un CID e' un glifo: il CIDSet
  // giusto ha acceso un bit per ognuno dei numGlyphs della tabella maxp. Il
  // CIDSet si tiene (PDF/A-1 lo chiede per i sottoinsiemi) e pesa pochi byte.
  procedure CorreggiCidSet(Carattere: TPdfValore);
  var
    Riferimento, Descrittore, Programma, Mappa: TPdfValore;
    Glifi, Indice, NumeroCidSet: Integer;
    Bit: TBytes;
    Dizionario: TPdfValore;
  begin
    Mappa := FDocumento.Risolvi(Carattere.Valore('CIDToGIDMap'));
    if (Mappa <> nil) and not Mappa.EIlNome('Identity') then
      exit;
    Riferimento := Carattere.Valore('FontDescriptor');
    if (Riferimento = nil) or (Riferimento.Tipo <> ptRiferimento) then
      exit;
    Descrittore := Ottieni(Riferimento.Numero);
    if (Descrittore = nil) or (Descrittore.Tipo <> ptDizionario)
      or (Descrittore.Valore('CIDSet') = nil) then
      exit;
    Programma := FDocumento.Risolvi(Descrittore.Valore('FontFile2'));
    if (Programma = nil) or (Programma.Tipo <> ptFlusso) then
      exit;
    try
      Glifi := GlifiDelProgramma(FDocumento.DatiFlusso(Programma));
    except
      on E: Exception do
      begin
        FAvvisi.Add(Format('carattere %d: programma illeggibile, CIDSet lasciato com''era: %s', [Riferimento.Numero, E.Message]));
        exit;
      end;
    end;
    if Glifi <= 0 then
    begin
      FAvvisi.Add(Format('carattere %d: tabella maxp non trovata, CIDSet lasciato com''era', [Riferimento.Numero]));
      exit;
    end;
    SetLength(Bit, (Glifi + 7) div 8);
    for Indice := 0 to Glifi - 1 do
      Bit[Indice div 8] := Bit[Indice div 8] or ($80 shr (Indice mod 8));
    NumeroCidSet := NuovoNumero;
    Dizionario := TPdfValore.NuovoDizionario;
    Dizionario.Imposta('Filter', TPdfValore.Nome('FlateDecode'));
    FNuovi.Add(NumeroCidSet, TPdfValore.Flusso(Dizionario, Comprimi(Bit)));
    // il vecchio CIDSet resta senza riferimenti e non si riscrive
    Descrittore := Descrittore.Clona;
    Descrittore.Imposta('CIDSet', TPdfValore.Riferimento(NumeroCidSet, 0));
    FNuovi.AddOrSetValue(Riferimento.Numero, Descrittore);
  end;

  // FastReport misura la larghezza dei glifi da se' e la scrive nella voce W
  // del CIDFont: in alcuni documenti lo spazio di Arial esce 223 invece di 278
  // (569/2048 em), e veraPDF boccia il file (PDF/UA-1 7.21.5, PDF/A-1 6.3.6:
  // la larghezza deve coincidere con quella del programma incorporato, con la
  // tolleranza di una unita'). Si riscrive W con le larghezze di hmtx per i
  // soli CID che differiscono di piu' di una unita'; gli altri restano com'erano.
  procedure CorreggiLarghezze(NumeroCarattere: Integer);
  var
    Carattere, Mappa, Riferimento, Descrittore, Programma, Vecchia, Nuova, Valore, Seguente: TPdfValore;
    Larghezze: TArray<Integer>;
    Cid, Posizione, Ultimo, Contatore: Integer;
    Misura: Double;
    Cambiato: Boolean;
    Codici: TList<Integer>;
    Misure: TDictionary<Integer, Double>;

    procedure Registra(CodiceGlifo: Integer; Larghezza: Double);
    begin
      if not Misure.ContainsKey(CodiceGlifo) then
        Codici.Add(CodiceGlifo);
      Misure.AddOrSetValue(CodiceGlifo, Larghezza);
    end;

  begin
    Carattere := Ottieni(NumeroCarattere);
    if (Carattere = nil) or (Carattere.Tipo <> ptDizionario) then
      exit;
    Mappa := FDocumento.Risolvi(Carattere.Valore('CIDToGIDMap'));
    if (Mappa <> nil) and not Mappa.EIlNome('Identity') then
      exit;
    Vecchia := FDocumento.Risolvi(Carattere.Valore('W'));
    if (Vecchia = nil) or (Vecchia.Tipo <> ptArray) then
      exit;
    Riferimento := Carattere.Valore('FontDescriptor');
    if (Riferimento = nil) or (Riferimento.Tipo <> ptRiferimento) then
      exit;
    Descrittore := Ottieni(Riferimento.Numero);
    if (Descrittore = nil) or (Descrittore.Tipo <> ptDizionario) then
      exit;
    Programma := FDocumento.Risolvi(Descrittore.Valore('FontFile2'));
    if (Programma = nil) or (Programma.Tipo <> ptFlusso) then
      exit;
    try
      Larghezze := LarghezzeDelProgramma(FDocumento.DatiFlusso(Programma));
    except
      on E: Exception do
      begin
        FAvvisi.Add(Format('carattere %d: programma illeggibile, larghezze lasciate com''erano: %s', [Riferimento.Numero, E.Message]));
        exit;
      end;
    end;
    if Length(Larghezze) = 0 then
    begin
      FAvvisi.Add(Format('carattere %d: tabelle head/hhea/hmtx non trovate, larghezze lasciate com''erano', [Riferimento.Numero]));
      exit;
    end;
    Codici := TList<Integer>.Create;
    Misure := TDictionary<Integer, Double>.Create;
    try
      // la voce W alterna "cid [w1 w2 ...]" e "cidIniziale cidFinale w"
      Posizione := 0;
      while Posizione < Vecchia.Conteggio do
      begin
        Cid := Vecchia.Elemento(Posizione).ComeIntero;
        if Posizione + 1 >= Vecchia.Conteggio then
          Break;
        Seguente := Vecchia.Elemento(Posizione + 1);
        if Seguente.Tipo = ptArray then
        begin
          for Contatore := 0 to Seguente.Conteggio - 1 do
            Registra(Cid + Contatore, Seguente.Elemento(Contatore).ComeNumero);
          Inc(Posizione, 2);
        end
        else
        begin
          if Posizione + 2 >= Vecchia.Conteggio then
            Break;
          Ultimo := Seguente.ComeIntero;
          Misura := Vecchia.Elemento(Posizione + 2).ComeNumero;
          // intervalli enormi non sono una voce W plausibile: si lasciano
          if (Ultimo < Cid) or (Ultimo - Cid > 70000) then
          begin
            FAvvisi.Add(Format('carattere %d: intervallo W anomalo, larghezze lasciate com''erano', [Riferimento.Numero]));
            exit;
          end;
          for Contatore := Cid to Ultimo do
            Registra(Contatore, Misura);
          Inc(Posizione, 3);
        end;
      end;
      Cambiato := False;
      for Cid in Codici do
        if (Cid >= 0) and (Cid < Length(Larghezze))
          and (Abs(Larghezze[Cid] - Misure[Cid]) > 1) then
        begin
          Misure[Cid] := Larghezze[Cid];
          Cambiato := True;
        end;
      if not Cambiato then
        exit;
      Nuova := TPdfValore.NuovoArray;
      for Cid in Codici do
      begin
        Nuova.Aggiungi(TPdfValore.Intero(Cid));
        Valore := TPdfValore.NuovoArray;
        Misura := Misure[Cid];
        if Frac(Misura) = 0 then
          Valore.Aggiungi(TPdfValore.Intero(Round(Misura)))
        else
          Valore.Aggiungi(TPdfValore.Reale(Misura));
        Nuova.Aggiungi(Valore);
      end;
      Carattere := Carattere.Clona;
      Carattere.Imposta('W', Nuova);
      FNuovi.AddOrSetValue(NumeroCarattere, Carattere);
    finally
      Misure.Free;
      Codici.Free;
    end;
  end;

begin
  // un CIDFontType2 incorporato deve dichiarare CIDToGIDMap (PDF/UA 7.21.3.2);
  // l'assenza vale Identity, quindi dichiararlo non cambia la resa
  for Numero in FDocumento.Numeri do
  begin
    try
      Oggetto := FDocumento.Oggetto(Numero);
    except
      on E: Exception do
      begin
        FAvvisi.Add(Format('oggetto %d illeggibile: %s', [Numero, E.Message]));
        Continue;
      end;
    end;
    if (Oggetto = nil) or (Oggetto.Tipo <> ptDizionario) then
      Continue;
    if (Oggetto.Valore('Type') <> nil) and Oggetto.Valore('Type').EIlNome('Font')
      and (Oggetto.Valore('Subtype') <> nil) and Oggetto.Valore('Subtype').EIlNome('CIDFontType2') then
    begin
      if Oggetto.Valore('CIDToGIDMap') = nil then
      begin
        Copia := Oggetto.Clona;
        Copia.Imposta('CIDToGIDMap', TPdfValore.Nome('Identity'));
        FNuovi.AddOrSetValue(Numero, Copia);
      end;
      CorreggiCidSet(Oggetto);
      CorreggiLarghezze(Numero);
    end;
  end;
end;

function TCorrettore.Esegui: TBytes;
var
  Radice, Catalogo, Info, Pagina, Valore, Dizionario, Figli, Albero, Numeri, Elenco: TPdfValore;
  NumeroRadice, NumeroInfo, NumeroStruttura, NumeroDocumento, NumeroAlbero, NumeroMetadati: Integer;
  IndicePagina, Indice: Integer;
  Elemento: TElementoLogico;
  Unita: TPdfUnita;
  Genitori: TList<Integer>;
  Contenuto: TBytes;
  NumeroContenuto: Integer;
  Titolo: string;
  Preferenze: TPdfValore;
  Visitati: TList<Integer>;
  DaVisitare: TStack<TPdfValore>;
  Scrittore: TPdfScrittore;
  Trailer: TPdfValore;
  Identificativo: TBytes;
  Struttura: TStringBuilder;
  Intestazione: RawByteString;
  TabelleScritte: TList<Integer>;
  NumeriCelle: TDictionary<string, Integer>;
  ChiaveCella: string;

  // Table > TR > TH/TD. Le celle mancanti diventano TD (o TH) vuoti, cosi' ogni riga ha tutte
  // le colonne e il lettore di schermo associa ogni dato all'intestazione giusta.
  function ScriviTabella(Tabella, Genitore: Integer; Testo: TStringBuilder): Integer;
  var
    Celle: TList<TElementoLogico>;
    Cella, Trovata: TElementoLogico;
    Righe, Colonne, Riga, Colonna, NumeroRiga, NumeroCella: Integer;
    Tabellone, ElencoRighe, ElencoCelle, Mcid, Dati, Attributi, Riferimento: TPdfValore;
    Intestazione: Boolean;
    TestoRiga: string;
    UnitaCella: TPdfUnita;
  begin
    Celle := TList<TElementoLogico>.Create;
    try
      Righe := 0;
      Colonne := 0;
      for Cella in FElementi do
        if Cella.Tabella = Tabella then
        begin
          Celle.Add(Cella);
          Righe := Max(Righe, Cella.Riga + 1);
          Colonne := Max(Colonne, Cella.Colonna + 1);
        end;
      result := NuovoNumero;
      Inc(FEsito.Tabelle);
      ElencoRighe := TPdfValore.NuovoArray;
      Testo.AppendFormat('[p%d] Table  %d righe, %d colonne'#13#10, [Celle[0].Pagina + 1, Righe, Colonne]);
      for Riga := 0 to Righe - 1 do
      begin
        Intestazione := False;
        Trovata := nil;
        for Cella in Celle do
          if Cella.Riga = Riga then
          begin
            Trovata := Cella;
            Intestazione := Intestazione or (Cella.Ruolo = prIntestazioneCella);
          end;
        if Trovata = nil then
          Continue;
        NumeroRiga := NuovoNumero;
        ElencoCelle := TPdfValore.NuovoArray;
        TestoRiga := '';
        for Colonna := 0 to Colonne - 1 do
        begin
          Trovata := nil;
          for Cella in Celle do
            if (Trovata = nil) and (Cella.Riga = Riga) and (Cella.Colonna = Colonna) then
              Trovata := Cella;
          Mcid := TPdfValore.NuovoArray;
          if Trovata <> nil then
          begin
            NumeroCella := Trovata.Numero;
            // la cella puo' avere un elemento per pagina: i contenuti delle altre pagine si
            // indicano con un riferimento /MCR che porta la sua pagina
            for Cella in Celle do
              if (Cella.Riga = Riga) and (Cella.Colonna = Colonna) then
                for UnitaCella in Cella.Unita do
                  if UnitaCella.MCID >= 0 then
                  begin
                    if Cella.Pagina = Trovata.Pagina then
                      Mcid.Aggiungi(TPdfValore.Intero(UnitaCella.MCID))
                    else
                    begin
                      Riferimento := TPdfValore.NuovoDizionario;
                      Riferimento.Imposta('Type', TPdfValore.Nome('MCR'));
                      Riferimento.Imposta('Pg', TPdfValore.Riferimento(FPagine[Cella.Pagina], 0));
                      Riferimento.Imposta('MCID', TPdfValore.Intero(UnitaCella.MCID));
                      Mcid.Aggiungi(Riferimento);
                    end;
                  end;
          end
          else
            NumeroCella := NuovoNumero;
          Dati := TPdfValore.NuovoDizionario;
          Dati.Imposta('Type', TPdfValore.Nome('StructElem'));
          if Intestazione then
          begin
            Dati.Imposta('S', TPdfValore.Nome('TH'));
            Attributi := TPdfValore.NuovoDizionario;
            Attributi.Imposta('O', TPdfValore.Nome('Table'));
            Attributi.Imposta('Scope', TPdfValore.Nome('Column'));
            Dati.Imposta('A', Attributi);
          end
          else
            Dati.Imposta('S', TPdfValore.Nome('TD'));
          Dati.Imposta('P', TPdfValore.Riferimento(NumeroRiga, 0));
          if Mcid.Conteggio > 0 then
          begin
            Dati.Imposta('Pg', TPdfValore.Riferimento(FPagine[Trovata.Pagina], 0));
            Dati.Imposta('K', Mcid);
          end
          else
            Mcid.Free;
          FNuovi.Add(NumeroCella, Dati);
          ElencoCelle.Aggiungi(TPdfValore.Riferimento(NumeroCella, 0));
          Inc(FEsito.Celle);
          if Trovata <> nil then
            TestoRiga := TestoRiga + Trovata.Testo;
          if Colonna < Colonne - 1 then
            TestoRiga := TestoRiga + ' | ';
        end;
        Dati := TPdfValore.NuovoDizionario;
        Dati.Imposta('Type', TPdfValore.Nome('StructElem'));
        Dati.Imposta('S', TPdfValore.Nome('TR'));
        Dati.Imposta('P', TPdfValore.Riferimento(result, 0));
        Dati.Imposta('K', ElencoCelle);
        FNuovi.Add(NumeroRiga, Dati);
        ElencoRighe.Aggiungi(TPdfValore.Riferimento(NumeroRiga, 0));
        if Intestazione then
          Testo.AppendFormat('[p%d]   TH   %s'#13#10, [Celle[0].Pagina + 1, TestoRiga])
        else
          Testo.AppendFormat('[p%d]   TD   %s'#13#10, [Celle[0].Pagina + 1, TestoRiga]);
      end;
      Tabellone := TPdfValore.NuovoDizionario;
      Tabellone.Imposta('Type', TPdfValore.Nome('StructElem'));
      Tabellone.Imposta('S', TPdfValore.Nome('Table'));
      Tabellone.Imposta('P', TPdfValore.Riferimento(Genitore, 0));
      Tabellone.Imposta('K', ElencoRighe);
      FNuovi.Add(result, Tabellone);
    finally
      Celle.Free;
    end;
  end;

  procedure Visita(Valore: TPdfValore);
  var
    Posizione: Integer;
    Oggetto: TPdfValore;
  begin
    if Valore = nil then
      exit;
    case Valore.Tipo of
      ptRiferimento:
        if not Visitati.Contains(Valore.Numero) then
        begin
          Oggetto := Ottieni(Valore.Numero);
          if Oggetto <> nil then
          begin
            Visitati.Add(Valore.Numero);
            DaVisitare.Push(Oggetto);
          end;
        end;
      ptArray, ptDizionario:
        for Posizione := 0 to Valore.Conteggio - 1 do
          Visita(Valore.Elemento(Posizione));
      ptFlusso:
        Visita(Valore.Dizionario);
    end;
  end;

begin
  Valore := FDocumento.Trailer.Valore('Root');
  if (Valore = nil) or (Valore.Tipo <> ptRiferimento) then
    raise EPdfFormato.Create('catalogo non indiretto');
  NumeroRadice := Valore.Numero;
  Radice := FDocumento.Oggetto(NumeroRadice);
  ElencaPagine(FDocumento.Risolvi(Radice.Valore('Pages')), 0);
  FEsito.Pagine := FPagine.Count;

  // analisi delle pagine
  for IndicePagina := 0 to FPagine.Count - 1 do
  begin
    FAnalisi.Add(TPdfPaginaAnalizzata.Create(FDocumento, FDocumento.Oggetto(FPagine[IndicePagina]), FCaratteri));
    if FAnalisi.Last.MarcatureEsistenti > 0 then
      FAvvisi.Add(Format('pagina %d: %d marcature esistenti tolte e riscritte', [IndicePagina + 1, FAnalisi.Last.MarcatureEsistenti]));
  end;
  CalcolaDimensioneCorpo;
  FEsito.DimensioneCorpo := FDimensioneCorpo;
  AllineaTesti;
  for IndicePagina := 0 to FPagine.Count - 1 do
    AssegnaRuoli(IndicePagina);
  ClassificaTitoli;

  // numeri degli oggetti nuovi e collegamento unita' -> elemento
  NumeroStruttura := NuovoNumero;
  NumeroDocumento := NuovoNumero;
  NumeroAlbero := NuovoNumero;
  NumeroMetadati := NuovoNumero;
  // una cella divisa fra due pagine ha un elemento per pagina, ma un solo elemento di struttura
  NumeriCelle := TDictionary<string, Integer>.Create;
  try
    for Indice := 0 to FElementi.Count - 1 do
    begin
      Elemento := FElementi[Indice];
      if Elemento.Tabella > 0 then
      begin
        ChiaveCella := Format('%d/%d/%d', [Elemento.Tabella, Elemento.Riga, Elemento.Colonna]);
        if not NumeriCelle.TryGetValue(ChiaveCella, Elemento.Numero) then
        begin
          Elemento.Numero := NuovoNumero;
          NumeriCelle.Add(ChiaveCella, Elemento.Numero);
        end;
      end
      else
        Elemento.Numero := NuovoNumero;
      for Unita in Elemento.Unita do
        Unita.Elemento := Indice;
    end;
  finally
    NumeriCelle.Free;
  end;

  // titolo del documento
  Titolo := Trim(FOpzioni.Titolo);
  Valore := FDocumento.Trailer.Valore('Info');
  Info := FDocumento.Risolvi(Valore);
  if (Titolo = '') and (Info <> nil) and (Info.Valore('Title') <> nil) then
    Titolo := Trim(FDocumento.Risolvi(Info.Valore('Title')).ComeTesto);
  if Titolo = '' then
    for Elemento in FElementi do
      if Elemento.Ruolo = prTitolo1 then
      begin
        Titolo := Elemento.Testo;
        Break;
      end;
  if Titolo = '' then
  begin
    Titolo := 'Documento';
    FAvvisi.Add('titolo non trovato: usato "Documento"');
  end;
  FEsito.Titolo := Titolo;

  // flussi di pagina riscritti, pagine aggiornate, albero dei genitori
  Albero := TPdfValore.NuovoDizionario;
  Numeri := TPdfValore.NuovoArray;
  Albero.Imposta('Nums', Numeri);
  FNuovi.Add(NumeroAlbero, Albero);
  Genitori := TList<Integer>.Create;
  try
    for IndicePagina := 0 to FPagine.Count - 1 do
    begin
      Genitori.Clear;
      Contenuto := ScriviContenuto(IndicePagina, Genitori);
      NumeroContenuto := NuovoNumero;
      Dizionario := TPdfValore.NuovoDizionario;
      Dizionario.Imposta('Filter', TPdfValore.Nome('FlateDecode'));
      FNuovi.Add(NumeroContenuto, TPdfValore.Flusso(Dizionario, Comprimi(Contenuto)));

      Pagina := FDocumento.Oggetto(FPagine[IndicePagina]).Clona;
      Pagina.Imposta('Contents', TPdfValore.Riferimento(NumeroContenuto, 0));
      Pagina.Imposta('StructParents', TPdfValore.Intero(IndicePagina));
      Pagina.Imposta('Tabs', TPdfValore.Nome('S'));
      FNuovi.AddOrSetValue(FPagine[IndicePagina], Pagina);

      Numeri.Aggiungi(TPdfValore.Intero(IndicePagina));
      Elenco := TPdfValore.NuovoArray;
      for Indice := 0 to Genitori.Count - 1 do
        Elenco.Aggiungi(TPdfValore.Riferimento(Genitori[Indice], 0));
      Numeri.Aggiungi(Elenco);
    end;
  finally
    Genitori.Free;
  end;

  // elementi di struttura, nell'ordine di lettura
  Struttura := TStringBuilder.Create;
  try
    Figli := TPdfValore.NuovoArray;
    TabelleScritte := TList<Integer>.Create;
    try
    for Elemento in FElementi do
    begin
      // una tabella si scrive intera nel punto della sua prima cella in ordine di lettura
      if Elemento.Tabella > 0 then
      begin
        if not TabelleScritte.Contains(Elemento.Tabella) then
        begin
          TabelleScritte.Add(Elemento.Tabella);
          Figli.Aggiungi(TPdfValore.Riferimento(ScriviTabella(Elemento.Tabella, NumeroDocumento, Struttura), 0));
        end;
        Continue;
      end;
      Elenco := TPdfValore.NuovoArray;
      for Unita in Elemento.Unita do
        if Unita.MCID >= 0 then
          Elenco.Aggiungi(TPdfValore.Intero(Unita.MCID));
      if Elenco.Conteggio = 0 then
      begin
        Elenco.Free;
        Continue;
      end;
      Dizionario := TPdfValore.NuovoDizionario;
      Dizionario.Imposta('Type', TPdfValore.Nome('StructElem'));
      Dizionario.Imposta('S', TPdfValore.Nome(NomeRuolo(Elemento.Ruolo)));
      Dizionario.Imposta('P', TPdfValore.Riferimento(NumeroDocumento, 0));
      Dizionario.Imposta('Pg', TPdfValore.Riferimento(FPagine[Elemento.Pagina], 0));
      if Elemento.Ruolo = prFigura then
      begin
        if Elemento.TestoAlternativo = '' then
          FAvvisi.Add(Format('pagina %d: figura senza testo alternativo', [Elemento.Pagina + 1]));
        Dizionario.Imposta('Alt', TPdfValore.StringaTesto(Elemento.TestoAlternativo));
        Inc(FEsito.Figure);
      end
      else if EUnTitolo(Elemento.Ruolo) then
        Inc(FEsito.Titoli)
      else
        Inc(FEsito.Paragrafi);
      Dizionario.Imposta('K', Elenco);
      FNuovi.Add(Elemento.Numero, Dizionario);
      Figli.Aggiungi(TPdfValore.Riferimento(Elemento.Numero, 0));
      if Elemento.Ruolo = prFigura then
        Struttura.AppendFormat('[p%d] %-6s %s'#13#10, [Elemento.Pagina + 1, string(NomeRuolo(Elemento.Ruolo)), Elemento.TestoAlternativo])
      else
        Struttura.AppendFormat('[p%d] %-6s %s'#13#10, [Elemento.Pagina + 1, string(NomeRuolo(Elemento.Ruolo)), Elemento.Testo]);
    end;
    finally
      TabelleScritte.Free;
    end;
    FEsito.Struttura := Struttura.ToString;
  finally
    Struttura.Free;
  end;

  Dizionario := TPdfValore.NuovoDizionario;
  Dizionario.Imposta('Type', TPdfValore.Nome('StructElem'));
  Dizionario.Imposta('S', TPdfValore.Nome('Document'));
  Dizionario.Imposta('P', TPdfValore.Riferimento(NumeroStruttura, 0));
  Dizionario.Imposta('K', Figli);
  FNuovi.Add(NumeroDocumento, Dizionario);

  Dizionario := TPdfValore.NuovoDizionario;
  Dizionario.Imposta('Type', TPdfValore.Nome('StructTreeRoot'));
  Dizionario.Imposta('K', TPdfValore.Riferimento(NumeroDocumento, 0));
  Dizionario.Imposta('ParentTree', TPdfValore.Riferimento(NumeroAlbero, 0));
  Dizionario.Imposta('ParentTreeNextKey', TPdfValore.Intero(FPagine.Count));
  FNuovi.Add(NumeroStruttura, Dizionario);

  // Info con il titolo
  if (Valore <> nil) and (Valore.Tipo = ptRiferimento) and (Info <> nil) then
  begin
    NumeroInfo := Valore.Numero;
    Info := Info.Clona;
  end
  else
  begin
    NumeroInfo := NuovoNumero;
    Info := TPdfValore.NuovoDizionario;
  end;
  Info.Imposta('Title', TPdfValore.StringaTesto(Titolo));
  FNuovi.AddOrSetValue(NumeroInfo, Info);

  // metadati XMP (non compressi: PDF/A-1 lo richiede)
  Dizionario := TPdfValore.NuovoDizionario;
  Dizionario.Imposta('Type', TPdfValore.Nome('Metadata'));
  Dizionario.Imposta('Subtype', TPdfValore.Nome('XML'));
  FNuovi.Add(NumeroMetadati, TPdfValore.Flusso(Dizionario, CreaMetadati(Titolo, Info, FDocumento.Risolvi(Radice.Valore('Metadata')))));

  // catalogo
  Catalogo := Radice.Clona;
  Dizionario := TPdfValore.NuovoDizionario;
  Dizionario.Imposta('Marked', TPdfValore.Booleano(True));
  Catalogo.Imposta('MarkInfo', Dizionario);
  Catalogo.Imposta('Lang', TPdfValore.StringaTesto(FOpzioni.Lingua));
  Catalogo.Imposta('StructTreeRoot', TPdfValore.Riferimento(NumeroStruttura, 0));
  Catalogo.Imposta('Metadata', TPdfValore.Riferimento(NumeroMetadati, 0));
  Preferenze := FDocumento.Risolvi(Radice.Valore('ViewerPreferences'));
  if Preferenze <> nil then
    Preferenze := Preferenze.Clona
  else
    Preferenze := TPdfValore.NuovoDizionario;
  Preferenze.Imposta('DisplayDocTitle', TPdfValore.Booleano(True));
  Catalogo.Imposta('ViewerPreferences', Preferenze);
  FNuovi.AddOrSetValue(NumeroRadice, Catalogo);

  CorreggiCaratteri;

  // scrittura: solo gli oggetti raggiungibili dal catalogo e da Info
  Trailer := TPdfValore.NuovoDizionario;
  Visitati := TList<Integer>.Create;
  DaVisitare := TStack<TPdfValore>.Create;
  Intestazione := FDocumento.Intestazione;
  if Intestazione < '%PDF-1.4' then
    Intestazione := '%PDF-1.4';
  Scrittore := TPdfScrittore.Create(Intestazione);
  try
    Trailer.Imposta('Root', TPdfValore.Riferimento(NumeroRadice, 0));
    Trailer.Imposta('Info', TPdfValore.Riferimento(NumeroInfo, 0));
    Valore := FDocumento.Trailer.Valore('ID');
    if (Valore <> nil) and (Valore.Tipo = ptArray) and (Valore.Conteggio = 2) then
    begin
      Elenco := TPdfValore.NuovoArray;
      Elenco.Aggiungi(Valore.Elemento(0).Clona);
      Identificativo := THashMD5.GetHashBytes(TEncoding.ANSI.GetString(Valore.Elemento(0).Dati) + FEsito.Struttura);
      Elenco.Aggiungi(TPdfValore.Stringa(Identificativo, True));
    end
    else
    begin
      Identificativo := THashMD5.GetHashBytes(FEsito.Struttura + Titolo + DateTimeToStr(Now));
      Elenco := TPdfValore.NuovoArray;
      Elenco.Aggiungi(TPdfValore.Stringa(Identificativo, True));
      Elenco.Aggiungi(TPdfValore.Stringa(Identificativo, True));
    end;
    Trailer.Imposta('ID', Elenco);

    Visita(Trailer);
    while DaVisitare.Count > 0 do
      Visita(DaVisitare.Pop);
    Visitati.Sort;
    for Indice in Visitati do
      if FNuovi.TryGetValue(Indice, Valore) then
        Scrittore.ScriviOggetto(Indice, Valore)
      else
        Scrittore.ScriviGrezzo(Indice, FDocumento.Generazione(Indice), FDocumento.Grezzo(Indice));
    Scrittore.Concludi(Trailer);
    result := Scrittore.Risultato;
  finally
    Scrittore.Free;
    DaVisitare.Free;
    Visitati.Free;
    Trailer.Free;
  end;
  FEsito.Avvisi := FAvvisi.ToStringArray;
end;

// TPdfAccessibile

class function TPdfAccessibile.Correggi(const Ingresso: TBytes; const Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes;
var
  Correttore: TCorrettore;
begin
  Correttore := TCorrettore.Create(Ingresso, Opzioni);
  try
    result := Correttore.Esegui;
    Esito := Correttore.Esito;
    Esito.Corretto := True;
  finally
    Correttore.Free;
  end;
end;

class function TPdfAccessibile.CorreggiOppureOriginale(const Ingresso: TBytes; const Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes;
begin
  Esito := Default(TPdfEsitoAccessibilita);
  if Length(Ingresso) = 0 then
  begin
    Esito.Avvisi := ['PDF da correggere vuoto: esportazione non riuscita'];
    exit(nil);
  end;
  try
    result := Correggi(Ingresso, Opzioni, Esito);
  except
    on E: Exception do
    begin
      Esito := Default(TPdfEsitoAccessibilita);
      Esito.Avvisi := ['correzione non riuscita, PDF lasciato com''era: ' + E.ClassName + ': ' + E.Message];
      result := Copy(Ingresso);
    end;
  end;
end;

class procedure TPdfAccessibile.CorreggiFile(const FileIngresso, FileUscita: string; const Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita);
var
  Risultato: TBytes;
  Temporaneo: string;
begin
  Risultato := Correggi(TFile.ReadAllBytes(FileIngresso), Opzioni, Esito);
  // scrittura in un file temporaneo e sostituzione: il file corretto puo' essere lo stesso di ingresso
  Temporaneo := FileUscita + '.tmp';
  TFile.WriteAllBytes(Temporaneo, Risultato);
  if TFile.Exists(FileUscita) then
    TFile.Delete(FileUscita);
  TFile.Move(Temporaneo, FileUscita);
end;

end.
