// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------
unit Pdf.Accessibile.FastReport;

// Ruoli di accessibilita' ricavati dal rapporto FastReport gia' preparato, da
// passare al correttore Pdf.Accessibile come regole per zona. L'esportatore PDF
// di FastReport non si modifica: gli oggetti delle pagine preparate
// (TfrxReport.PreviewPages) danno tipo, posizione e dimensione, e la
// conversione nelle coordinate del PDF e' la stessa di TfrxPDFExport
// (frxExportPDF: pdfX, pdfY, StartPage).
//
// Ruoli predefiniti, senza toccare i rapporti:
//  - ogni memo con testo -> un paragrafo (una zona sul suo rettangolo);
//  - linee, forme, immagini e codici a barre -> decorazione (nessuna zona: il
//    correttore marca gia' come decorazione la grafica non coperta).
// Ruolo esplicito nel modello .fr3, proprieta' TagStr dell'oggetto (puo'
// contenere espressioni fra parentesi quadre, calcolate alla preparazione):
//   pdf:H1 ... pdf:H6        titolo del livello indicato
//   pdf:P                    paragrafo (e' gia' il predefinito dei memo)
//   pdf:Artifact             decorazione (numeri di pagina, intestazioni ripetute)
//   pdf:Figure <testo>       figura con testo alternativo; senza testo vale Hint
//   pdf:Table                su una forma o un memo: i memo il cui centro cade
//                            nel suo rettangolo formano una tabella
//   pdf:TH                   intestazione di colonna di una tabella; se nessun
//                            memo della tabella e' marcato, vale la prima riga
// Tabelle: le colonne nascono dalle intestazioni (intestazioni sovrapposte in
// orizzontale sono una colonna sola), le righe dai memo allineati in verticale;
// i memo della stessa riga sotto la stessa intestazione formano una cella
// ("204" "," "80" -> "204,80"); una riga senza lettere ne' cifre (le righe
// vuote dei moduli, solo virgole) e' decorazione. I memo con un ruolo esplicito
// diverso da TH (un titolo dentro la cornice) restano fuori dalla tabella.
// Il testo che nessuna zona copre resta paragrafo: i titoli nascono solo
// dalla marcatura esplicita (TitoliDaEuristica = falso).

interface

uses
  System.SysUtils,
  System.Classes,
  frxClass,
  frxExportPDF,
  Pdf.Accessibile;

type
  TPdfRapportoFastReport = class
  public
    // Zone di tutte le pagine preparate, nell'ordine delle pagine (Pagina = indice + 1).
    // Da chiamare dopo PrepareReport.
    class function Zone(Report: TfrxReport; out Avvisi: TArray<string>): TArray<TPdfRegolaZona>; static;
    // Esporta il rapporto preparato in memoria con l'esportatore indicato (gia' configurato,
    // senza finestre) e restituisce il PDF corretto. Le zone del rapporto si aggiungono a
    // quelle eventualmente presenti nelle opzioni.
    class function Esporta(Report: TfrxReport; Esportatore: TfrxPDFExport; Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes; static;
  end;

var
  // Registro dei tempi, facoltativo: vero solo se la configurazione del database lo chiede (GEDO_CONFIG.LOG_TEMPI_STAMPA,
  // lo imposta chi genera i PDF in serie). Spento (predefinito) non si legge l'orologio e le misure restano a zero.
  RegistroTempiAttivo: Boolean;
  // millisecondi delle tre fasi dell'ultima Esporta (a zero a registro spento)
  ProfiloZoneMs: Double;
  ProfiloEsportaMs: Double;
  ProfiloCorreggiMs: Double;

// orologio ad alta risoluzione in millisecondi; 0 se il registro dei tempi e' spento
function ProfiloOraMs: Double;

implementation

uses
  System.Diagnostics,
  System.Math,
  System.Character,
  System.Generics.Collections,
  System.Generics.Defaults,
  frxPreviewPages;

function ProfiloOraMs: Double;
begin
  if RegistroTempiAttivo then
    Result := TStopwatch.GetTimeStamp * 1000.0 / TStopwatch.Frequency
  else
    Result := 0;
end;

const
  // frxExportPDFHelpers.PDF_DIVIDER: da pixel FastReport (96 dpi) a punti PDF
  DivisoreDimensioni = 0.75;
  // frxExportPDF.PDF_MARG_DIVIDER: lo spostamento che l'esportatore aggiunge ai margini in mm
  DivisoreMargini = 0.05;
  // tolleranza in punti sul rettangolo di un memo (testo che sfiora il bordo)
  Tolleranza = 0.5;
  Prefisso = 'pdf:';

type
  TTipoMarcatura = (tmNessuna, tmRuolo, tmTabella, tmIntestazione, tmNonValida);

  TMarcatura = record
    Tipo: TTipoMarcatura;
    Ruolo: TPdfRuolo;
    Testo: string;
  end;

  TOggetto = class
  public
    Nome: string;
    Memo: Boolean;
    Grafico: Boolean;
    Testo: string;
    Hint: string;
    Marcatura: TMarcatura;
    // in punti PDF
    Sinistra, Basso, Destra, Alto: Double;
    InTabella: Boolean;
    function CentroX: Double;
    function CentroY: Double;
  end;

  TColonna = record
    Sinistra, Destra: Double;
  end;

function TOggetto.CentroX: Double;
begin
  result := (Sinistra + Destra) / 2;
end;

function TOggetto.CentroY: Double;
begin
  result := (Basso + Alto) / 2;
end;

function LeggiMarcatura(Vista: TfrxView): TMarcatura;
var
  Valore, Nome: string;
  Spazio: Integer;
begin
  result.Tipo := tmNessuna;
  result.Ruolo := prNessuno;
  result.Testo := '';
  Valore := Trim(Vista.TagStr);
  if not Valore.StartsWith(Prefisso, True) then
    Exit;
  Valore := Trim(Copy(Valore, Length(Prefisso) + 1, MaxInt));
  Spazio := Pos(' ', Valore);
  if Spazio > 0 then
  begin
    Nome := Copy(Valore, 1, Spazio - 1);
    result.Testo := Trim(Copy(Valore, Spazio + 1, MaxInt));
  end
  else
    Nome := Valore;
  result.Tipo := tmRuolo;
  if SameText(Nome, 'P') then
    result.Ruolo := prParagrafo
  else if SameText(Nome, 'Artifact') then
    result.Ruolo := prArtefatto
  else if SameText(Nome, 'Figure') then
    result.Ruolo := prFigura
  else if (Length(Nome) = 2) and CharInSet(UpCase(Nome[1]), ['H']) and CharInSet(Nome[2], ['1'..'6']) then
    result.Ruolo := TPdfRuolo(Ord(prTitolo1) + Ord(Nome[2]) - Ord('1'))
  else if SameText(Nome, 'Table') then
    result.Tipo := tmTabella
  else if SameText(Nome, 'TH') then
    result.Tipo := tmIntestazione
  else
    result.Tipo := tmNonValida;
end;

// almeno una lettera o una cifra: le righe di sole virgole dei moduli sono decorazione
function HaContenuto(const Testo: string): Boolean;
var
  Carattere: Char;
begin
  result := False;
  for Carattere in Testo do
    if Carattere.IsLetterOrDigit then
      Exit(True);
end;

class function TPdfRapportoFastReport.Zone(Report: TfrxReport; out Avvisi: TArray<string>): TArray<TPdfRegolaZona>;
var
  Risultato: TList<TPdfRegolaZona>;
  ElencoAvvisi: TStringList;
  Oggetti: TObjectList<TOggetto>;
  Pagine: TfrxCustomPreviewPages;
  Pagina: TfrxReportPage;
  IndicePagina, ProssimaTabella: Integer;
  Altezza, MargineSinistro, MargineAlto: Double;

  function X(Valore: Extended): Double;
  begin
    result := MargineSinistro + Valore * DivisoreDimensioni;
  end;

  function Y(Valore: Extended): Double;
  begin
    result := Altezza - MargineAlto - Valore * DivisoreDimensioni;
  end;

  procedure AggiungiZona(Oggetto: TOggetto; Ruolo: TPdfRuolo; const TestoAlternativo: string);
  begin
    Risultato.Add(TPdfRegolaZona.Crea(IndicePagina + 1, Oggetto.Sinistra - Tolleranza, Oggetto.Basso - Tolleranza,
      Oggetto.Destra + Tolleranza, Oggetto.Alto + Tolleranza, Ruolo, TestoAlternativo));
  end;

  procedure Raccogli(Componente: TfrxComponent);
  var
    Vista: TfrxView;
    Oggetto: TOggetto;
    Indice: Integer;
  begin
    if (Componente is TfrxView) and (vsExport in TfrxView(Componente).Visibility) then
    begin
      Vista := TfrxView(Componente);
      Oggetto := TOggetto.Create;
      Oggetti.Add(Oggetto);
      Oggetto.Nome := Vista.Name;
      Oggetto.Memo := Vista is TfrxCustomMemoView;
      Oggetto.Grafico := not Oggetto.Memo and not ((Vista is TfrxCustomLineView) or (Vista is TfrxShapeView));
      if Oggetto.Memo then
        Oggetto.Testo := Trim(TfrxCustomMemoView(Vista).Text);
      Oggetto.Hint := Trim(Vista.Hint);
      Oggetto.Marcatura := LeggiMarcatura(Vista);
      if Oggetto.Marcatura.Tipo = tmNonValida then
        ElencoAvvisi.Add(Format('pagina %d, %s: marcatura "%s" non riconosciuta, vale il ruolo predefinito',
          [IndicePagina + 1, Vista.Name, Vista.TagStr]));
      Oggetto.Sinistra := X(Min(Vista.AbsLeft, Vista.AbsLeft + Vista.Width));
      Oggetto.Destra := X(Max(Vista.AbsLeft, Vista.AbsLeft + Vista.Width));
      Oggetto.Alto := Y(Min(Vista.AbsTop, Vista.AbsTop + Vista.Height));
      Oggetto.Basso := Y(Max(Vista.AbsTop, Vista.AbsTop + Vista.Height));
    end;
    for Indice := 0 to Componente.Objects.Count - 1 do
      Raccogli(TfrxComponent(Componente.Objects[Indice]));
  end;

  procedure CreaTabella(Cornice: TOggetto);
  var
    Membri, Intestazioni, Dati: TList<TOggetto>;
    Righe: TObjectList<TList<TOggetto>>;
    Riga: TList<TOggetto>;
    Colonne: TList<TColonna>;
    Colonna: TColonna;
    Oggetto: TOggetto;
    Tabella, IndiceColonna, Migliore, IndiceRiga: Integer;
    Distanza, MiglioreDistanza, CentroRiga, AltezzaRiga: Double;
    Marcate, CellaPiena: Boolean;
    Altro: TOggetto;

    function ColonnaDi(Oggetto: TOggetto): Integer;
    var
      Indice: Integer;
    begin
      result := 0;
      MiglioreDistanza := MaxDouble;
      for Indice := 0 to Colonne.Count - 1 do
      begin
        if Oggetto.CentroX < Colonne[Indice].Sinistra then
          Distanza := Colonne[Indice].Sinistra - Oggetto.CentroX
        else if Oggetto.CentroX > Colonne[Indice].Destra then
          Distanza := Oggetto.CentroX - Colonne[Indice].Destra
        else
          Distanza := 0;
        if Distanza < MiglioreDistanza then
        begin
          MiglioreDistanza := Distanza;
          result := Indice;
        end;
      end;
    end;

  begin
    Membri := TList<TOggetto>.Create;
    Intestazioni := TList<TOggetto>.Create;
    Dati := TList<TOggetto>.Create;
    Righe := TObjectList<TList<TOggetto>>.Create(True);
    Colonne := TList<TColonna>.Create;
    try
      // membri: memo con testo, senza un ruolo esplicito diverso da TH, col centro nella cornice
      Marcate := False;
      for Oggetto in Oggetti do
        if Oggetto.Memo and (Oggetto <> Cornice) and not Oggetto.InTabella and (Oggetto.Testo <> '')
          and (Oggetto.Marcatura.Tipo in [tmNessuna, tmIntestazione, tmNonValida])
          and (Oggetto.CentroX >= Cornice.Sinistra) and (Oggetto.CentroX <= Cornice.Destra)
          and (Oggetto.CentroY >= Cornice.Basso) and (Oggetto.CentroY <= Cornice.Alto) then
        begin
          Membri.Add(Oggetto);
          Marcate := Marcate or (Oggetto.Marcatura.Tipo = tmIntestazione);
        end;
      if Membri.Count = 0 then
      begin
        ElencoAvvisi.Add(Format('pagina %d, %s: tabella senza memo, ignorata', [IndicePagina + 1, Cornice.Nome]));
        Exit;
      end;

      // righe: dall'alto in basso, un memo sta nella riga se il suo centro e' vicino al centro della riga
      Membri.Sort(TComparer<TOggetto>.Construct(
        function(const Sinistra, Destra: TOggetto): Integer
        begin
          result := CompareValue(Destra.CentroY, Sinistra.CentroY);
        end));
      Riga := nil;
      CentroRiga := 0;
      AltezzaRiga := 0;
      for Oggetto in Membri do
      begin
        if Marcate and (Oggetto.Marcatura.Tipo = tmIntestazione) then
          Continue;
        if (Riga = nil) or (Abs(Oggetto.CentroY - CentroRiga) > 0.5 * Min(AltezzaRiga, Oggetto.Alto - Oggetto.Basso)) then
        begin
          Riga := TList<TOggetto>.Create;
          Righe.Add(Riga);
          CentroRiga := Oggetto.CentroY;
          AltezzaRiga := Oggetto.Alto - Oggetto.Basso;
        end;
        Riga.Add(Oggetto);
      end;

      // intestazioni: i memo marcati TH, altrimenti la prima riga
      if Marcate then
      begin
        for Oggetto in Membri do
          if Oggetto.Marcatura.Tipo = tmIntestazione then
            Intestazioni.Add(Oggetto);
      end
      else
      begin
        Intestazioni.AddRange(Righe[0]);
        Righe.Delete(0);
      end;

      // colonne: intestazioni sovrapposte in orizzontale formano una colonna sola
      Intestazioni.Sort(TComparer<TOggetto>.Construct(
        function(const Sinistra, Destra: TOggetto): Integer
        begin
          result := CompareValue(Sinistra.Sinistra, Destra.Sinistra);
        end));
      for Oggetto in Intestazioni do
        if (Colonne.Count > 0) and (Oggetto.Sinistra < Colonne.Last.Destra) then
        begin
          Colonna := Colonne.Last;
          Colonna.Destra := Max(Colonna.Destra, Oggetto.Destra);
          Colonne[Colonne.Count - 1] := Colonna;
        end
        else
        begin
          Colonna.Sinistra := Oggetto.Sinistra;
          Colonna.Destra := Oggetto.Destra;
          Colonne.Add(Colonna);
        end;

      Inc(ProssimaTabella);
      Tabella := ProssimaTabella;
      for Oggetto in Intestazioni do
      begin
        Oggetto.InTabella := True;
        Risultato.Add(TPdfRegolaZona.Cella(IndicePagina + 1, Oggetto.Sinistra - Tolleranza, Oggetto.Basso - Tolleranza,
          Oggetto.Destra + Tolleranza, Oggetto.Alto + Tolleranza, True, Tabella, 0, ColonnaDi(Oggetto)));
      end;
      IndiceRiga := 0;
      for Riga in Righe do
      begin
        Migliore := 0;
        for Oggetto in Riga do
          if HaContenuto(Oggetto.Testo) then
            Inc(Migliore);
        if Migliore > 0 then
          Inc(IndiceRiga);
        for Oggetto in Riga do
        begin
          Oggetto.InTabella := True;
          IndiceColonna := ColonnaDi(Oggetto);
          // anche una cella fatta solo di segni (la virgola stampata di un importo vuoto) e' decorazione
          CellaPiena := False;
          for Altro in Riga do
            if (ColonnaDi(Altro) = IndiceColonna) and HaContenuto(Altro.Testo) then
              CellaPiena := True;
          if (Migliore = 0) or not CellaPiena then
            AggiungiZona(Oggetto, prArtefatto, '')
          else
          begin
            Risultato.Add(TPdfRegolaZona.Cella(IndicePagina + 1, Oggetto.Sinistra - Tolleranza, Oggetto.Basso - Tolleranza,
              Oggetto.Destra + Tolleranza, Oggetto.Alto + Tolleranza, False, Tabella, IndiceRiga, IndiceColonna));
          end;
        end;
      end;
    finally
      Colonne.Free;
      Righe.Free;
      Dati.Free;
      Intestazioni.Free;
      Membri.Free;
    end;
  end;

  procedure CreaZone;
  var
    Oggetto: TOggetto;
    TestoAlternativo: string;
  begin
    for Oggetto in Oggetti do
      if Oggetto.Marcatura.Tipo = tmTabella then
        CreaTabella(Oggetto);
    for Oggetto in Oggetti do
    begin
      if Oggetto.InTabella then
        Continue;
      if Oggetto.Memo then
      begin
        if Oggetto.Testo = '' then
          Continue;
        if (Oggetto.Marcatura.Tipo = tmRuolo) and (Oggetto.Marcatura.Ruolo <> prFigura) then
          AggiungiZona(Oggetto, Oggetto.Marcatura.Ruolo, '')
        else
          AggiungiZona(Oggetto, prParagrafo, '');
      end
      else if Oggetto.Grafico and (Oggetto.Marcatura.Tipo = tmRuolo) then
      begin
        // immagini, codici a barre e altri oggetti grafici: decorazione salvo figura con testo
        if Oggetto.Marcatura.Ruolo = prFigura then
        begin
          TestoAlternativo := Oggetto.Marcatura.Testo;
          if TestoAlternativo = '' then
            TestoAlternativo := Oggetto.Hint;
          if TestoAlternativo <> '' then
            AggiungiZona(Oggetto, prFigura, TestoAlternativo)
          else
            ElencoAvvisi.Add(Format('pagina %d, %s: figura senza testo alternativo, resta decorazione',
              [IndicePagina + 1, Oggetto.Nome]));
        end
        else if Oggetto.Marcatura.Ruolo <> prArtefatto then
          // un oggetto grafico con testo proprio (per esempio un RichText) marcato come titolo o paragrafo
          AggiungiZona(Oggetto, Oggetto.Marcatura.Ruolo, '');
      end;
    end;
  end;

var
  Indice: Integer;
begin
  Risultato := TList<TPdfRegolaZona>.Create;
  ElencoAvvisi := TStringList.Create;
  Oggetti := TObjectList<TOggetto>.Create(True);
  ProssimaTabella := 0;
  try
    Pagine := Report.PreviewPages;
    for IndicePagina := 0 to Pagine.Count - 1 do
    begin
      Pagina := Pagine.Page[IndicePagina];
      if Pagina = nil then
        Continue;
      Oggetti.Clear;
      if Pagine is TfrxPreviewPages then
        TfrxPreviewPages(Pagine).LockPage;
      try
        // stessa conversione di TfrxPDFExport.StartPage, pdfX, pdfY
        Altezza := Pagina.Height * DivisoreDimensioni;
        MargineSinistro := Pagina.LeftMargin * DivisoreMargini;
        MargineAlto := Pagina.TopMargin * DivisoreMargini;
        // come TfrxPreviewPages.Export: gli oggetti si spostano dei margini della pagina
        Pagina.SetMarginOffset(IndicePagina);
        try
          for Indice := 0 to Pagina.Objects.Count - 1 do
            Raccogli(TfrxComponent(Pagina.Objects[Indice]));
        finally
          Pagina.ClearMarginOffset;
        end;
      finally
        if Pagine is TfrxPreviewPages then
          TfrxPreviewPages(Pagine).UnlockPage;
      end;
      CreaZone;
    end;
    result := Risultato.ToArray;
    Avvisi := ElencoAvvisi.ToStringArray;
  finally
    Oggetti.Free;
    ElencoAvvisi.Free;
    Risultato.Free;
  end;
end;

class function TPdfRapportoFastReport.Esporta(Report: TfrxReport; Esportatore: TfrxPDFExport; Opzioni: TPdfOpzioniAccessibilita; out Esito: TPdfEsitoAccessibilita): TBytes;
var
  ZoneRapporto: TArray<TPdfRegolaZona>;
  AvvisiRapporto: TArray<string>;
  Flusso: TBytesStream;
  OraInizio, OraZone, OraEsporta: Double;
begin
  OraInizio := ProfiloOraMs;
  if Trim(Esportatore.PageNumbers) <> '' then
  begin
    // le zone seguono la numerazione delle pagine preparate: con una selezione di pagine non coincide
    ZoneRapporto := nil;
    AvvisiRapporto := ['esportazione di una selezione di pagine: zone dal rapporto non usate, ruoli dall''euristica'];
  end
  else
  begin
    ZoneRapporto := Zone(Report, AvvisiRapporto);
    Opzioni.Zone := Opzioni.Zone + ZoneRapporto;
    Opzioni.TitoliDaEuristica := False;
  end;
  if Opzioni.Titolo = '' then
    Opzioni.Titolo := Trim(Report.ReportOptions.Name);
  OraZone := ProfiloOraMs;
  Flusso := TBytesStream.Create;
  try
    Esportatore.Stream := Flusso;
    try
      Report.Export(Esportatore);
    finally
      Esportatore.Stream := nil;
    end;
    OraEsporta := ProfiloOraMs;
    result := TPdfAccessibile.CorreggiOppureOriginale(Copy(Flusso.Bytes, 0, Flusso.Size), Opzioni, Esito);
    ProfiloZoneMs := OraZone - OraInizio;
    ProfiloEsportaMs := OraEsporta - OraZone;
    ProfiloCorreggiMs := ProfiloOraMs - OraEsporta;
  finally
    Flusso.Free;
  end;
  Esito.Avvisi := AvvisiRapporto + Esito.Avvisi;
end;

end.
