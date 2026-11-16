// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-11
// ---------------------------------------------------------------------------
unit Pdf.Accessibile.RichEdit;

// Ruoli di accessibilita' ricavati dal documento RichEdit DevExpress
// (IdxRichEditDocument), da passare al correttore Pdf.Accessibile come regole
// per testo. Il documento non espone dove finisce ogni paragrafo sulla pagina
// (nessuna API pubblica di impaginazione, VCL 26.1): il correttore allinea in
// sequenza il testo dei paragrafi con quello ricostruito dal PDF, e dove
// coincide il contenuto prende il ruolo del paragrafo.
//
// Ruoli:
//  - OutlineLevel 1..6 del paragrafo (stile compreso) -> titolo H1..H6, come
//    l'esportazione HTML di DevExpress; livelli 7..9 -> H6;
//  - in mancanza, nome dello stile del paragrafo o di uno stile da cui deriva:
//    "heading N" / "Titolo N" -> HN, "Title" / "Titolo" -> H1;
//  - paragrafi di una cella di tabella -> TD, nella riga e colonna della cella;
//    la prima riga di una tabella con almeno due righe -> TH (intestazioni);
//  - ogni altro paragrafo con testo -> P.
// Le intestazioni e i piedi di pagina non stanno nel corpo del documento: si
// leggono dalle sezioni (HasHeader, BeginUpdateHeader) e passano al correttore
// come decorazioni, cosi' il loro testo, ripetuto a ogni pagina, e' marcato
// come decorazione invece che come paragrafo. Le immagini restano decorazione
// con un avviso: l'API non espone una loro descrizione (le forme hanno solo Name).

interface

uses
  System.SysUtils,
  System.Classes,
  dxRichEdit.NativeApi,
  dxPSCore,
  dxPSPDFExport,
  Pdf.Accessibile;

type
  TPdfDocumentoRichEdit = class
  public
    // Regole per testo di tutti i paragrafi del corpo, nell'ordine del documento.
    // PrimaTabella: numero della prima tabella, per non ripetere quelli di altre regole.
    // TitoliDaFormattazione: i paragrafi brevi tutti in grassetto, fuori dalle tabelle, sono
    // titoli anche senza stile Titolo; il livello va per corpo del carattere, sotto i titoli da stile.
    class function Regole(const Documento: IdxRichEditDocument; PrimaTabella: Integer = 1;
      TitoliDaFormattazione: Boolean = True): TArray<TPdfRegolaTesto>; static;
    // Testo dei paragrafi di intestazioni e piedi di pagina di tutte le sezioni.
    class function Decorazioni(const Documento: IdxRichEditDocument): TArray<string>; static;
    // Esporta il collegamento di stampa del documento (gia' configurato) in memoria, con le
    // opzioni PDF indicate, e restituisce il PDF corretto con le regole del documento.
    // UseCIDFonts ed EmbedFonts si forzano: senza la mappa ToUnicode il PDF non puo' essere accessibile.
    class function Esporta(const Documento: IdxRichEditDocument; Collegamento: TBasedxReportLink;
      OpzioniPdf: TdxPSPDFReportExportOptions; Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes; static;
  end;

implementation

uses
  System.Math,
  System.Character,
  System.Generics.Collections,
  System.Generics.Defaults;

const
  // un titolo di sezione e' una riga, al massimo due
  CaratteriMassimiTitoloFormattazione = 150;

function LivelloDaStile(Stile: IdxRichEditParagraphStyle): Integer;
var
  Nome: string;
  Profondita: Integer;
  Numero: Integer;
begin
  result := 0;
  Profondita := 0;
  while (Stile <> nil) and (Profondita < 16) do
  begin
    Nome := LowerCase(Trim(Stile.Name));
    if (Nome = 'title') or (Nome = 'titolo') then
      exit(1);
    for var Prefisso in ['heading ', 'titolo '] do
      if Nome.StartsWith(Prefisso) and TryStrToInt(Trim(Copy(Nome, Length(Prefisso) + 1, MaxInt)), Numero) and (Numero >= 1) then
        exit(Min(Numero, 6));
    Stile := Stile.Parent;
    Inc(Profondita);
  end;
end;

// Testo di un intervallo con la numerazione degli elenchi com'e' nel documento: senza
// PreserveOriginalNumbering GetText copia il paragrafo da solo e la ricalcola da capo
// ("3.1" e "a)" per ogni voce invece di "3.2", "b)")
function TestoIntervallo(const Parte: IdxRichEditSubDocument; const Intervallo: IdxRichEditDocumentRange): string;
var
  OpzioniTesto: TdxRichEditTextFragmentOptions;
begin
  OpzioniTesto := TdxRichEditTextFragmentOptions.Create;
  OpzioniTesto.PreserveOriginalNumbering := True;
  result := Parte.GetText(Intervallo, OpzioniTesto);
  // il segno di fine paragrafo e quello di fine cella non sono testo del PDF
  result := Trim(result.Replace(#13, ' ').Replace(#10, ' ').Replace(#7, ' ').Replace(#9, ' '));
end;

function TestoParagrafo(const Documento: IdxRichEditDocument; const Paragrafo: IdxRichEditParagraph): string;
begin
  result := TestoIntervallo(Documento, Paragrafo.Range);
end;

// Un paragrafo scritto tutto in grassetto, breve, che comincia con una maiuscola o una cifra
// e ha per lo piu' lettere: il titolo di sezione dei documenti che non usano gli stili Titolo.
// Dimensione = corpo del carattere del paragrafo (0 se misto).
function TitoloDaFormattazione(const Documento: IdxRichEditDocument; const Paragrafo: IdxRichEditParagraph;
  const Testo: string; out Dimensione: Single): Boolean;
var
  Intervallo: IdxRichEditDocumentRange;
  Caratteri: IdxRichEditCharacterProperties;
  Lettere, Posizione: Integer;
  Primo: Char;
begin
  result := False;
  Dimensione := 0;
  if (Length(Testo) < 3) or (Length(Testo) > CaratteriMassimiTitoloFormattazione) then
    exit;
  Primo := Testo[1];
  if not (Primo.IsUpper or Primo.IsDigit) or CharInSet(Testo[Length(Testo)], [',', ';', ':']) then
    exit;
  Lettere := 0;
  for Posizione := 1 to Length(Testo) do
    if Testo[Posizione].IsLetter then
      Inc(Lettere);
  if Lettere * 2 < Length(Testo) then
    exit;
  // il segno di fine paragrafo ha una formattazione sua: si guarda solo il testo
  if Paragrafo.Range.Length <= 1 then
    exit;
  Intervallo := Documento.CreateRange(Paragrafo.Range.Start, Paragrafo.Range.Length - 1);
  // si legge soltanto: EndUpdateCharacters senza modifiche non cambia il documento
  Caratteri := Documento.BeginUpdateCharacters(Intervallo);
  try
    result := Caratteri.Bold.HasValue and Caratteri.Bold.Value;
    if Caratteri.FontSize.HasValue then
      Dimensione := Caratteri.FontSize.Value;
  finally
    Documento.EndUpdateCharacters(Caratteri);
  end;
end;

class function TPdfDocumentoRichEdit.Regole(const Documento: IdxRichEditDocument; PrimaTabella: Integer;
  TitoliDaFormattazione: Boolean): TArray<TPdfRegolaTesto>;
var
  Elenco: TList<TPdfRegolaTesto>;
  NumeriTabelle: TDictionary<Integer, Integer>;
  Indice, Livello, NumeroTabella, InizioTabella, Base: Integer;
  Paragrafo: IdxRichEditParagraph;
  Cella: IdxRichEditTableCell;
  Testo: string;
  Intestazione, TitoliDaStile: Boolean;
  Dimensione: Single;
  Candidati: TList<Integer>;
  DimensioniCandidati: TList<Single>;
  Dimensioni, Gradini: TList<Single>;
  Gradino: Integer;
  Regola: TPdfRegolaTesto;
begin
  Elenco := TList<TPdfRegolaTesto>.Create;
  NumeriTabelle := TDictionary<Integer, Integer>.Create;
  Candidati := TList<Integer>.Create;
  DimensioniCandidati := TList<Single>.Create;
  Dimensioni := TList<Single>.Create;
  TitoliDaStile := False;
  try
    for Indice := 0 to Documento.Paragraphs.Count - 1 do
    begin
      Paragrafo := Documento.Paragraphs[Indice];
      Testo := TestoParagrafo(Documento, Paragrafo);
      if Testo = '' then
        Continue;
      Cella := Documento.Tables.GetTableCell(Paragrafo.Range.Start);
      if Cella <> nil then
      begin
        InizioTabella := Cella.Table.Range.Start.ToInt;
        if not NumeriTabelle.TryGetValue(InizioTabella, NumeroTabella) then
        begin
          NumeroTabella := PrimaTabella + NumeriTabelle.Count;
          NumeriTabelle.Add(InizioTabella, NumeroTabella);
        end;
        Intestazione := (Cella.Row.Index = 0) and (Cella.Table.Rows.Count > 1);
        Elenco.Add(TPdfRegolaTesto.Cella(Testo, Intestazione, NumeroTabella, Cella.Row.Index, Cella.Index));
        Continue;
      end;
      Livello := Paragrafo.OutlineLevel;
      if (Livello < 1) or (Livello > 9) then
        Livello := LivelloDaStile(Paragrafo.Style);
      if Livello >= 1 then
      begin
        Elenco.Add(TPdfRegolaTesto.Crea(Testo, TPdfRuolo(Ord(prTitolo1) + Min(Livello, 6) - 1)));
        TitoliDaStile := True;
      end
      else
      begin
        if TitoliDaFormattazione and TitoloDaFormattazione(Documento, Paragrafo, Testo, Dimensione) then
        begin
          Candidati.Add(Elenco.Count);
          DimensioniCandidati.Add(Dimensione);
          if not Dimensioni.Contains(Dimensione) then
            Dimensioni.Add(Dimensione);
        end;
        Elenco.Add(TPdfRegolaTesto.Crea(Testo, prParagrafo));
      end;
    end;

    // titoli da formattazione: il corpo piu' grande e' il livello piu' alto, sotto quelli da stile
    if Candidati.Count > 0 then
    begin
      Dimensioni.Sort(TComparer<Single>.Construct(
        function(const Sinistra, Destra: Single): Integer
        begin
          result := CompareValue(Destra, Sinistra);
        end));
      // corpi che differiscono meno del 15% sono lo stesso livello (10 e 10,5 punti: stesso rango)
      Gradini := TList<Single>.Create;
      try
        for Dimensione in Dimensioni do
          if (Gradini.Count = 0) or (Dimensione < Gradini.Last / 1.15) then
            Gradini.Add(Dimensione);
        Base := IfThen(TitoliDaStile, 2, 1);
        // un corpo appartiene all'ultimo gradino che non supera (i gradini scendono)
        for Indice := 0 to Candidati.Count - 1 do
        begin
          Livello := 0;
          for Gradino := 1 to Gradini.Count - 1 do
            if DimensioniCandidati[Indice] <= Gradini[Gradino] then
              Livello := Gradino;
          Livello := Min(Base + Livello, 6);
          Regola := Elenco[Candidati[Indice]];
          Regola.Ruolo := TPdfRuolo(Ord(prTitolo1) + Livello - 1);
          Elenco[Candidati[Indice]] := Regola;
        end;
      finally
        Gradini.Free;
      end;
    end;
    result := Elenco.ToArray;
  finally
    Dimensioni.Free;
    DimensioniCandidati.Free;
    Candidati.Free;
    NumeriTabelle.Free;
    Elenco.Free;
  end;
end;

class function TPdfDocumentoRichEdit.Decorazioni(const Documento: IdxRichEditDocument): TArray<string>;
var
  Elenco: TList<string>;
  Sezione: IdxRichEditSection;
  Indice: Integer;
  Tipo: TdxRichEditHeaderFooterType;

  procedure Aggiungi(const Parte: IdxRichEditSubDocument);
  var
    Paragrafo: Integer;
    Testo: string;
  begin
    for Paragrafo := 0 to Parte.Paragraphs.Count - 1 do
    begin
      Testo := TestoIntervallo(Parte, Parte.Paragraphs[Paragrafo].Range);
      if (Testo <> '') and not Elenco.Contains(Testo) then
        Elenco.Add(Testo);
    end;
  end;

var
  Parte: IdxRichEditSubDocument;
begin
  Elenco := TList<string>.Create;
  try
    for Indice := 0 to Documento.Sections.Count - 1 do
    begin
      Sezione := Documento.Sections[Indice];
      for Tipo := Low(TdxRichEditHeaderFooterType) to High(TdxRichEditHeaderFooterType) do
      begin
        // BeginUpdate crea l'intestazione se manca: si legge solo quella che c'e'
        if Sezione.HasHeader(Tipo) then
        begin
          Parte := Sezione.BeginUpdateHeader(Tipo);
          try
            Aggiungi(Parte);
          finally
            Sezione.EndUpdateHeader(Parte);
          end;
        end;
        if Sezione.HasFooter(Tipo) then
        begin
          Parte := Sezione.BeginUpdateFooter(Tipo);
          try
            Aggiungi(Parte);
          finally
            Sezione.EndUpdateFooter(Parte);
          end;
        end;
      end;
    end;
    result := Elenco.ToArray;
  finally
    Elenco.Free;
  end;
end;

class function TPdfDocumentoRichEdit.Esporta(const Documento: IdxRichEditDocument; Collegamento: TBasedxReportLink;
  OpzioniPdf: TdxPSPDFReportExportOptions; Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes;
var
  Flusso: TBytesStream;
begin
  OpzioniPdf.EmbedFonts := True;
  OpzioniPdf.UseCIDFonts := True;
  OpzioniPdf.OpenDocumentAfterExport := False;
  Opzioni.Testi := Opzioni.Testi + Regole(Documento);
  Opzioni.Decorazioni := Opzioni.Decorazioni + Decorazioni(Documento);
  Opzioni.TitoliDaEuristica := False;
  if Opzioni.Titolo = '' then
    Opzioni.Titolo := Trim(OpzioniPdf.Title);
  Flusso := TBytesStream.Create;
  try
    if not dxPSExportToPDFStream(Flusso, Collegamento, False, OpzioniPdf) then
      raise Exception.Create('esportazione PDF del documento non riuscita');
    result := TPdfAccessibile.CorreggiOppureOriginale(Copy(Flusso.Bytes, 0, Flusso.Size), Opzioni, Esito);
  finally
    Flusso.Free;
  end;
end;

end.
