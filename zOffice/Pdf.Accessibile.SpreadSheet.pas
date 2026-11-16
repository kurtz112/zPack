// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-11
// ---------------------------------------------------------------------------
unit Pdf.Accessibile.SpreadSheet;

// Ruoli di accessibilita' ricavati da un foglio DevExpress Spreadsheet
// (TdxSpreadSheetTableView), da passare al correttore Pdf.Accessibile come regole
// per testo, come per i documenti RichEdit: il foglio non dice dove finisce ogni
// cella sulla pagina, quindi il correttore allinea il testo delle celle con
// quello ricostruito dal PDF di ExpressPrinting.
//
// Ruoli:
//  - tabelle: almeno RigheMinimeTabella righe consecutive con almeno
//    CelleMinimeRiga celle piene (le righe di dettaglio di un report). La loro
//    intestazione e' la riga piena piu' vicina sopra (entro due righe vuote) se
//    contiene solo testo; altrimenti la prima riga della serie, se e' solo testo
//    e la seconda contiene numeri. Le colonne della tabella sono le colonne del
//    foglio usate dall'intestazione o dalle righe;
//  - titoli: una riga con una sola cella, in grassetto e con il carattere
//    almeno il 15% piu' grande del corpo del foglio (il corpo piu' frequente);
//    il livello va per corpo, il piu' grande e' H1;
//  - ogni altra riga con testo: un paragrafo con le celle nell'ordine delle
//    colonne ("Nome" "Mario" -> "Nome Mario").
// Ogni regola porta la sua riga del foglio (Gruppo) e il correttore allinea per
// righe (AllineamentoPerRighe): ExpressPrinting non scrive le celle nell'ordine
// del foglio (in una riga da destra a sinistra, le celle unite in fondo alla
// pagina, le colonne che non stanno nella pagina su una pagina a parte).
// Righe e colonne nascoste non si leggono: ExpressPrinting non le stampa.

interface

uses
  System.SysUtils,
  System.Classes,
  dxSpreadSheetCore,
  dxPSCore,
  dxPSPDFExport,
  Pdf.Accessibile;

type
  TPdfFoglioDiCalcolo = class
  public
    // Regole per testo del foglio, nell'ordine delle righe.
    // PrimaTabella: numero della prima tabella, per non ripetere quelli di altre regole.
    class function Regole(Foglio: TdxSpreadSheetTableView; PrimaTabella: Integer = 1): TArray<TPdfRegolaTesto>; static;
    // Esporta il collegamento di stampa del foglio (gia' configurato) in memoria, con le
    // opzioni PDF indicate, e restituisce il PDF corretto con le regole del foglio.
    // UseCIDFonts ed EmbedFonts si forzano: senza la mappa ToUnicode il PDF non puo' essere accessibile.
    class function Esporta(Foglio: TdxSpreadSheetTableView; Collegamento: TBasedxReportLink;
      OpzioniPdf: TdxPSPDFReportExportOptions; Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes; static;
  end;

implementation

uses
  System.Math,
  System.Character,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.Types,
  Vcl.Graphics;

const
  RigheMinimeTabella = 3;
  CelleMinimeRiga = 3;
  RigheVuoteSopraIntestazione = 2;
  CaratteriMassimiTitolo = 150;

type
  TCellaLetta = record
    Colonna: Integer;
    Testo: string;
    Grassetto: Boolean;
    Dimensione: Integer;
    Numero: Boolean;
  end;

  TRigaLetta = record
    Riga: Integer;
    Celle: TArray<TCellaLetta>;
    function SoloTesto: Boolean;
    function ConNumeri: Boolean;
    function Unita: string;
  end;

function TRigaLetta.SoloTesto: Boolean;
var
  Cella: TCellaLetta;
begin
  result := Length(Celle) > 0;
  for Cella in Celle do
    if Cella.Numero then
      exit(False);
end;

function TRigaLetta.ConNumeri: Boolean;
var
  Cella: TCellaLetta;
begin
  result := False;
  for Cella in Celle do
    if Cella.Numero then
      exit(True);
end;

function TRigaLetta.Unita: string;
var
  Cella: TCellaLetta;
begin
  result := '';
  for Cella in Celle do
    result := Trim(result + ' ' + Cella.Testo);
end;

// numero, data, ora o importo come li mostra il foglio: niente lettere
function SembraNumero(const Testo: string): Boolean;
var
  Carattere: Char;
  Cifre: Integer;
begin
  Cifre := 0;
  for Carattere in Testo do
    if Carattere.IsDigit then
      Inc(Cifre)
    else if Carattere.IsLetter then
      exit(False);
  result := Cifre > 0;
end;

function LeggiRighe(Foglio: TdxSpreadSheetTableView): TList<TRigaLetta>;
var
  Area: TRect;
  Riga, Colonna: Integer;
  Cella: TdxSpreadSheetCell;
  Letta: TCellaLetta;
  Celle: TList<TCellaLetta>;
  RigaLetta: TRigaLetta;
  Elemento: TdxSpreadSheetTableItem;
begin
  result := TList<TRigaLetta>.Create;
  Celle := TList<TCellaLetta>.Create;
  try
    Area := Foglio.Dimensions;
    for Riga := Area.Top to Area.Bottom do
    begin
      Elemento := Foglio.Rows[Riga];
      if (Elemento <> nil) and not Elemento.Visible then
        Continue;
      Celle.Clear;
      for Colonna := Area.Left to Area.Right do
      begin
        Elemento := Foglio.Columns[Colonna];
        if (Elemento <> nil) and not Elemento.Visible then
          Continue;
        Cella := Foglio.Cells[Riga, Colonna];
        if Cella = nil then
          Continue;
        Letta.Testo := Trim(Cella.DisplayText.Replace(#13, ' ').Replace(#10, ' '));
        if Letta.Testo = '' then
          Continue;
        Letta.Colonna := Colonna;
        Letta.Grassetto := fsBold in Cella.Style.Font.Style;
        Letta.Dimensione := Cella.Style.Font.Size;
        Letta.Numero := SembraNumero(Letta.Testo);
        Celle.Add(Letta);
      end;
      if Celle.Count > 0 then
      begin
        RigaLetta.Riga := Riga;
        RigaLetta.Celle := Celle.ToArray;
        result.Add(RigaLetta);
      end;
    end;
  finally
    Celle.Free;
  end;
end;

class function TPdfFoglioDiCalcolo.Regole(Foglio: TdxSpreadSheetTableView; PrimaTabella: Integer): TArray<TPdfRegolaTesto>;
var
  Righe: TList<TRigaLetta>;
  Elenco: TList<TPdfRegolaTesto>;
  // per ogni riga letta: tabella (0 = nessuna), riga nella tabella, intestazione
  Tabella, RigaTabella: TArray<Integer>;
  Intestazione: TArray<Boolean>;
  Colonne: TDictionary<Integer, TList<Integer>>;
  Frequenze: TDictionary<Integer, Integer>;
  Indice, Inizio, Fine, Sopra, NumeroTabella, Corpo, Conteggio, Livello, Posizione: Integer;
  Dimensioni: TList<Integer>;
  Cella: TCellaLetta;
  ColonneTabella: TList<Integer>;
  Riga: TRigaLetta;
  Regola: TPdfRegolaTesto;

  function Contigua(A, B: Integer): Boolean;
  begin
    result := Righe[B].Riga = Righe[A].Riga + 1;
  end;

  function Piena(I: Integer): Boolean;
  begin
    result := Length(Righe[I].Celle) >= CelleMinimeRiga;
  end;

begin
  Righe := LeggiRighe(Foglio);
  Elenco := TList<TPdfRegolaTesto>.Create;
  Colonne := TObjectDictionary<Integer, TList<Integer>>.Create([doOwnsValues]);
  Frequenze := TDictionary<Integer, Integer>.Create;
  Dimensioni := TList<Integer>.Create;
  try
    SetLength(Tabella, Righe.Count);
    SetLength(RigaTabella, Righe.Count);
    SetLength(Intestazione, Righe.Count);
    NumeroTabella := PrimaTabella - 1;

    // 1. tabelle: serie di righe piene e contigue
    Indice := 0;
    while Indice < Righe.Count do
    begin
      if not Piena(Indice) then
      begin
        Inc(Indice);
        Continue;
      end;
      Inizio := Indice;
      Fine := Indice;
      while (Fine + 1 < Righe.Count) and Piena(Fine + 1) and Contigua(Fine, Fine + 1) do
        Inc(Fine);
      if Fine - Inizio + 1 >= RigheMinimeTabella then
      begin
        Inc(NumeroTabella);
        // intestazione sopra la serie, o prima riga della serie
        Sopra := Inizio - 1;
        if (Sopra >= 0) and (Tabella[Sopra] = 0) and (Length(Righe[Sopra].Celle) >= 2) and Righe[Sopra].SoloTesto
          and (Righe[Inizio].Riga - Righe[Sopra].Riga <= RigheVuoteSopraIntestazione + 1) then
          Inizio := Sopra
        else if not (Righe[Inizio].SoloTesto and Righe[Inizio + 1].ConNumeri) then
          Sopra := -1
        else
          Sopra := Inizio;
        ColonneTabella := TList<Integer>.Create;
        for Posizione := Inizio to Fine do
          for Cella in Righe[Posizione].Celle do
            if not ColonneTabella.Contains(Cella.Colonna) then
              ColonneTabella.Add(Cella.Colonna);
        ColonneTabella.Sort;
        Colonne.Add(NumeroTabella, ColonneTabella);
        for Posizione := Inizio to Fine do
        begin
          Tabella[Posizione] := NumeroTabella;
          RigaTabella[Posizione] := Posizione - Inizio;
          Intestazione[Posizione] := Posizione = Sopra;
        end;
      end;
      Indice := Fine + 1;
    end;

    // 2. corpo del foglio: la dimensione piu' frequente fra le celle
    for Riga in Righe do
      for Cella in Riga.Celle do
      begin
        Frequenze.TryGetValue(Cella.Dimensione, Conteggio);
        Frequenze.AddOrSetValue(Cella.Dimensione, Conteggio + 1);
      end;
    Corpo := 0;
    Conteggio := -1;
    for var Coppia in Frequenze do
      if Coppia.Value > Conteggio then
      begin
        Corpo := Coppia.Key;
        Conteggio := Coppia.Value;
      end;
    for Indice := 0 to Righe.Count - 1 do
      if (Tabella[Indice] = 0) and (Length(Righe[Indice].Celle) = 1) then
      begin
        Cella := Righe[Indice].Celle[0];
        if Cella.Grassetto and (Cella.Dimensione >= Corpo * 1.15) and (Length(Cella.Testo) <= CaratteriMassimiTitolo)
          and not Dimensioni.Contains(Cella.Dimensione) then
          Dimensioni.Add(Cella.Dimensione);
      end;
    Dimensioni.Sort(TComparer<Integer>.Construct(
      function(const Sinistra, Destra: Integer): Integer
      begin
        result := Destra - Sinistra;
      end));

    // 3. regole nell'ordine delle righe
    for Indice := 0 to Righe.Count - 1 do
    begin
      Riga := Righe[Indice];
      if Tabella[Indice] > 0 then
      begin
        ColonneTabella := Colonne[Tabella[Indice]];
        for Cella in Riga.Celle do
        begin
          Regola := TPdfRegolaTesto.Cella(Cella.Testo, Intestazione[Indice], Tabella[Indice],
            RigaTabella[Indice], ColonneTabella.IndexOf(Cella.Colonna));
          Regola.Gruppo := Riga.Riga + 1;
          Elenco.Add(Regola);
        end;
        Continue;
      end;
      Livello := 0;
      if Length(Riga.Celle) = 1 then
      begin
        Cella := Riga.Celle[0];
        if Cella.Grassetto and (Length(Cella.Testo) <= CaratteriMassimiTitolo) then
          Livello := Dimensioni.IndexOf(Cella.Dimensione) + 1;
      end;
      // una regola per cella, tutte nello stesso gruppo: la riga resta un solo paragrafo
      for Cella in Riga.Celle do
      begin
        if Livello > 0 then
          Regola := TPdfRegolaTesto.Crea(Cella.Testo, TPdfRuolo(Ord(prTitolo1) + Min(Livello, 6) - 1))
        else
          Regola := TPdfRegolaTesto.Crea(Cella.Testo, prParagrafo);
        Regola.Gruppo := Riga.Riga + 1;
        Elenco.Add(Regola);
      end;
    end;
    result := Elenco.ToArray;
  finally
    Dimensioni.Free;
    Frequenze.Free;
    Colonne.Free;
    Elenco.Free;
    Righe.Free;
  end;
end;

class function TPdfFoglioDiCalcolo.Esporta(Foglio: TdxSpreadSheetTableView; Collegamento: TBasedxReportLink;
  OpzioniPdf: TdxPSPDFReportExportOptions; Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes;
var
  Flusso: TBytesStream;
begin
  OpzioniPdf.EmbedFonts := True;
  OpzioniPdf.UseCIDFonts := True;
  OpzioniPdf.OpenDocumentAfterExport := False;
  // senza un foglio a celle (foglio attivo non tabellare) restano le regole dell'euristica
  if Foglio <> nil then
    Opzioni.Testi := Opzioni.Testi + Regole(Foglio);
  Opzioni.TitoliDaEuristica := False;
  Opzioni.AllineamentoPerRighe := True;
  if Opzioni.Titolo = '' then
    Opzioni.Titolo := Trim(OpzioniPdf.Title);
  Flusso := TBytesStream.Create;
  try
    if not dxPSExportToPDFStream(Flusso, Collegamento, False, OpzioniPdf) then
      raise Exception.Create('esportazione PDF del foglio non riuscita');
    result := TPdfAccessibile.CorreggiOppureOriginale(Copy(Flusso.Bytes, 0, Flusso.Size), Opzioni, Esito);
  finally
    Flusso.Free;
  end;
end;

end.
