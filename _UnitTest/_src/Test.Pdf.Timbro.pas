// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-01
// ---------------------------------------------------------------------------
unit Test.Pdf.Timbro;

// Prove del timbro sul PDF (Pdf.Timbro, specifica ZOFF-TIM) e delle parti di
// Pdf.Oggetti su cui si appoggia: lettura rigorosa e scrittore incrementale.
// Le prove sono autosufficienti: i PDF si costruiscono qui, in memoria.
//
// Per ogni timbro riuscito si verifica: l'uscita comincia con i byte esatti
// dell'originale; riletta, la prima pagina ha i contenuti [q, originali,
// timbro] e il font Helvetica; la nuova sezione xref ha righe di 20 byte; il
// trailer punta alla sezione precedente con /Prev; due esecuzioni danno gli
// stessi byte. L'uscita si riapre anche con TdxPDFDocument di DevExpress.
//
// Il modo predefinito di TPdfDocumento, quello del correttore PDF/UA, deve
// continuare a ricostruire per scansione un file con la xref rotta.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  DUnitX.TestFramework,
  Pdf.Oggetti,
  Pdf.FontIncorporato,
  Pdf.Timbro;

type
  // Compone un PDF minimo con tabella dei riferimenti classica
  TCostruttorePdf = class
  private
    FOggetti: TList<string>;
  public
    constructor Create;
    destructor Destroy; override;
    // Aggiunge un oggetto (corpo senza "n 0 obj"/"endobj") e ne restituisce il numero
    function Aggiungi(const Corpo: string): Integer;
    function Genera(const TrailerAggiuntivo: string = ''): TBytes;
  end;

  [TestFixture]
  TTestPdfTimbro = class
  private
    function OpzioniProva: TPdfTimbroOpzioni;
    // Verifica completa di un timbro riuscito; restituisce il testo del flusso del timbro
    function VerificaUscita(const Originale, Uscita: TBytes; const Opzioni: TPdfTimbroOpzioni;
      ContenutiOriginali: Integer; const NomeFontAtteso: string): string;
    procedure VerificaErrore(const Origine: TBytes; const Frammento: string);
  public
    [Test]
    procedure PaginaSemplice;
    [Test]
    procedure ContenutiInArray;
    [Test]
    procedure ContenutiArrayPerRiferimento;
    [Test]
    procedure RisorsePerRiferimento;
    [Test]
    procedure FontPerRiferimento;
    [Test]
    procedure RisorseEreditateDalGenitore;
    [Test]
    procedure PaginaSenzaRisorse;
    [Test]
    procedure RotazioneNovanta;
    [Test]
    procedure RotazioneDuecentosettanta;
    [Test]
    procedure CropBoxPrevaleSuMediaBox;
    [Test]
    procedure NomeFontGiaPresente;
    [Test]
    procedure DueTimbriSuccessivi;
    [Test]
    procedure TestoWinAnsiConEscape;
    [Test]
    procedure ErrorePdfCifrato;
    [Test]
    procedure ErroreStreamRiferimenti;
    [Test]
    procedure ErroreFileIbridoXRefStm;
    [Test]
    procedure ErroreFileTroncato;
    [Test]
    procedure ErroreNonPdf;
    [Test]
    procedure ErroreRigheVuote;
    [Test]
    procedure ErrorePaginaNonTrovata;
    [Test]
    procedure ErroreNessunByteScritto;
    [Test]
    procedure LetturaConDevExpress;
  end;

  // Timbro con Arial incorporato in sottoinsieme (Pdf.FontIncorporato)
  [TestFixture]
  TTestPdfFontIncorporato = class
  private
    function CodiciProva: TBytes;
  public
    [Test]
    procedure SottoinsiemeValido;
    [Test]
    procedure LarghezzeComeHelvetica;
    [Test]
    procedure GlifoComposto;
    [Test]
    procedure SottoinsiemeDeterministico;
    [Test]
    procedure TimbroConFontIncorporato;
    [Test]
    procedure LetturaConDevExpressDelTimbroConFontIncorporato;
  end;

  [TestFixture]
  TTestPdfOggettiIncrementale = class
  public
    [Test]
    procedure RigorosoRifiutaStartXrefSbagliato;
    [Test]
    procedure PredefinitoRicostruisceStartXrefSbagliato;
    [Test]
    procedure RigorosoRifiutaVoceXrefSbagliata;
    [Test]
    procedure PredefinitoTolleraVoceXrefSbagliata;
    [Test]
    procedure RigorosoRifiutaFormatiNonGestiti;
    [Test]
    procedure RigorosoSegueCatenaPrev;
    [Test]
    procedure ScrittoreIncrementale;
    [Test]
    procedure ScrittoreFileSenzaACapoFinale;
    [Test]
    procedure ScrittoreRifiutaDocumentoRicostruito;
  end;

implementation

uses
  System.IOUtils,
  System.RegularExpressions,
  dxPDFDocument;

// Testo "a byte" (un carattere = un byte, codici 0-255)
function Byte2Testo(const Dati: TBytes): string;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Dati));
  for Indice := 0 to High(Dati) do
    Result[Indice + 1] := Char(Dati[Indice]);
end;

function Testo2Byte(const Testo: string): TBytes;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Testo));
  for Indice := 1 to Length(Testo) do
    Result[Indice - 1] := Byte(Ord(Testo[Indice]));
end;

function CorpoStream(const Contenuto: string; const DizionarioAggiuntivo: string = ''): string;
begin
  Result := '<< /Length ' + IntToStr(Length(Contenuto)) + DizionarioAggiuntivo + ' >>'#10'stream'#10 + Contenuto + #10'endstream';
end;

function StessiByte(const Primo, Secondo: TBytes): Boolean;
begin
  Result := (Length(Primo) = Length(Secondo)) and ((Length(Primo) = 0) or CompareMem(@Primo[0], @Secondo[0], Length(Primo)));
end;

// L'azione deve sollevare un'eccezione della classe indicata il cui messaggio contiene il frammento
procedure VerificaEccezione(const Azione: TProc; const Frammento: string; Classe: ExceptClass);
begin
  try
    Azione();
  except
    on Errore: Exception do
    begin
      Assert.IsTrue(Errore is Classe, Format('Eccezione %s, attesa %s: %s', [Errore.ClassName, Classe.ClassName, Errore.Message]));
      Assert.IsTrue(Errore.Message.Contains(Frammento),
        Format('Messaggio di errore inatteso: "%s" (atteso che contenga "%s")', [Errore.Message, Frammento]));
      Exit;
    end;
  end;
  Assert.Fail(Format('Nessuna eccezione %s: attesa una che contenga "%s"', [Classe.ClassName, Frammento]));
end;

function IniziaCon(const Dati, Prefisso: TBytes): Boolean;
begin
  Result := (Length(Dati) >= Length(Prefisso)) and ((Length(Prefisso) = 0) or CompareMem(@Dati[0], @Prefisso[0], Length(Prefisso)));
end;

// Byte aggiunti dopo l'originale, preceduti dall'ultimo byte dell'originale
// (cosi' il primo oggetto accodato si trova cercando "#10 n 0 obj")
function Coda(const Originale, Uscita: TBytes): string;
begin
  Result := Byte2Testo(Copy(Uscita, Length(Originale) - 1, MaxInt));
end;

// Primo numero della riga del flusso che finisce con il suffisso indicato
function PrimoNumeroRiga(const Testo, Suffisso: string): Double;
var
  Riga: string;
begin
  for Riga in Testo.Split([#10]) do
    if Riga.EndsWith(Suffisso) then
      Exit(StrToFloat(Riga.Split([' '])[0], TFormatSettings.Invariant));
  raise Exception.CreateFmt('Riga "%s" non trovata nel flusso del timbro', [Suffisso]);
end;

// Dizionario della prima pagina (si scende sempre nel primo figlio)
function DizionarioPrimaPagina(Documento: TPdfDocumento): TPdfValore;
var
  Figli: TPdfValore;
begin
  Result := Documento.Risolvi(Documento.Risolvi(Documento.Trailer.Valore('Root')).Valore('Pages'));
  while True do
  begin
    Figli := Documento.Risolvi(Result.Valore('Kids'));
    if (Figli = nil) or ((Result.Valore('Type') <> nil) and Result.Valore('Type').EIlNome('Page')) then
      Exit;
    Result := Documento.Risolvi(Figli.Elemento(0));
  end;
end;

function TestoFlusso(Documento: TPdfDocumento; Riferimento: TPdfValore): string;
begin
  Result := Byte2Testo(Documento.DatiFlusso(Documento.Risolvi(Riferimento)));
end;

// PDF di una pagina con risorse dirette, contenuto per riferimento, /Info e /ID
function PdfPaginaSemplice(const AttributiPagina: string = ''): TBytes;
var
  Costruttore: TCostruttorePdf;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.5 842.25] ' +
      '/Resources << /Font << /F1 5 0 R >> /ProcSet [/PDF /Text] >> /Contents 4 0 R ' + AttributiPagina + '>>');
    Costruttore.Aggiungi(CorpoStream('BT /F1 12 Tf 72 720 Td (Originale \(1\)) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman /Encoding /WinAnsiEncoding >>');
    Costruttore.Aggiungi('<< /Producer (Prova timbro) /Title (Pagina \(semplice\)) >>');
    Result := Costruttore.Genera('/Info 6 0 R /ID [<0123456789ABCDEF0123456789ABCDEF><0123456789ABCDEF0123456789ABCDEF>]');
  finally
    Costruttore.Free;
  end;
end;

// Sostituisce il valore di startxref
function ConStartXref(const Dati: TBytes; Valore: Integer): TBytes;
var
  Testo: string;
  Posizione: Integer;
begin
  Testo := Byte2Testo(Dati);
  Posizione := Testo.LastIndexOf('startxref'#10);
  Result := Testo2Byte(Testo.Substring(0, Posizione) + 'startxref'#10 + IntToStr(Valore) + #10'%%EOF'#10);
end;

// TCostruttorePdf

constructor TCostruttorePdf.Create;
begin
  inherited Create;
  FOggetti := TList<string>.Create;
end;

destructor TCostruttorePdf.Destroy;
begin
  FOggetti.Free;
  inherited;
end;

function TCostruttorePdf.Aggiungi(const Corpo: string): Integer;
begin
  FOggetti.Add(Corpo);
  Result := FOggetti.Count;
end;

function TCostruttorePdf.Genera(const TrailerAggiuntivo: string): TBytes;
var
  Testo: string;
  Offset: TArray<Integer>;
  Indice: Integer;
  OffsetRiferimenti: Integer;
begin
  Testo := '%PDF-1.4'#10'%'#$E2#$E3#$CF#$D3#10;
  SetLength(Offset, FOggetti.Count);
  for Indice := 0 to FOggetti.Count - 1 do
  begin
    Offset[Indice] := Length(Testo);
    Testo := Testo + IntToStr(Indice + 1) + ' 0 obj'#10 + FOggetti[Indice] + #10'endobj'#10;
  end;
  OffsetRiferimenti := Length(Testo);
  Testo := Testo + 'xref'#10'0 ' + IntToStr(FOggetti.Count + 1) + #10'0000000000 65535 f'#13#10;
  for Indice := 0 to FOggetti.Count - 1 do
    Testo := Testo + Format('%.10d 00000 n'#13#10, [Offset[Indice]]);
  Testo := Testo + 'trailer'#10'<< /Size ' + IntToStr(FOggetti.Count + 1) + ' /Root 1 0 R ' + TrailerAggiuntivo + ' >>'#10 +
    'startxref'#10 + IntToStr(OffsetRiferimenti) + #10'%%EOF'#10;
  Result := Testo2Byte(Testo);
end;

// TTestPdfTimbro

function TTestPdfTimbro.OpzioniProva: TPdfTimbroOpzioni;
begin
  Result := TPdfTimbroOpzioni.Predefinite;
  Result.Righe := ['PROTOCOLLO N. 1234/2026', 'del 13/11/2026 ore 10:15', 'Comune di Prova'];
  // queste prove riguardano il timbro in Helvetica standard; quello con Arial incorporato ha la sua fixture
  Result.FontIncorporato := False;
end;

procedure TTestPdfTimbro.VerificaErrore(const Origine: TBytes; const Frammento: string);
begin
  try
    TimbraPdfInMemoria(Origine, OpzioniProva);
  except
    on Errore: EPdfTimbro do
    begin
      Assert.IsTrue(Errore.Message.Contains(Frammento),
        Format('Messaggio di errore inatteso: "%s" (atteso che contenga "%s")', [Errore.Message, Frammento]));
      Exit;
    end;
  end;
  Assert.Fail('Nessuna eccezione EPdfTimbro: attesa una che contenga "' + Frammento + '"');
end;

function TTestPdfTimbro.VerificaUscita(const Originale, Uscita: TBytes; const Opzioni: TPdfTimbroOpzioni;
  ContenutiOriginali: Integer; const NomeFontAtteso: string): string;
var
  DocumentoOriginale: TPdfDocumento;
  Documento: TPdfDocumento;
  Pagina: TPdfValore;
  Contenuti: TPdfValore;
  Risorse: TPdfValore;
  Font: TPdfValore;
  FontTimbro: TPdfValore;
  Precedente: TPdfValore;
  Aggiunta: string;
  RigheXref: Integer;
  PosizionePrecedente: Integer;
begin
  // 1. Prefisso identico all'originale
  Assert.IsTrue(Length(Uscita) > Length(Originale), 'L''uscita non e'' piu'' lunga dell''originale');
  Assert.IsTrue(IniziaCon(Uscita, Originale), 'L''uscita non comincia con i byte dell''originale');

  DocumentoOriginale := TPdfDocumento.Create(Originale, True);
  try
    PosizionePrecedente := DocumentoOriginale.PosizioneXref;
  finally
    DocumentoOriginale.Free;
  end;

  // 2. Rilettura rigorosa con Pdf.Oggetti
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Precedente := Documento.Trailer.Valore('Prev');
    Assert.IsNotNull(Precedente, 'Il nuovo trailer non ha /Prev');
    Assert.AreEqual(PosizionePrecedente, Precedente.ComeIntero, '/Prev non punta alla sezione xref precedente');
    Assert.IsNotNull(Documento.Trailer.Valore('Root'), 'Il nuovo trailer non ha /Root');

    Pagina := DizionarioPrimaPagina(Documento);
    Contenuti := Documento.Risolvi(Pagina.Valore('Contents'));
    Assert.IsNotNull(Contenuti, 'La pagina timbrata non ha /Contents');
    Assert.IsTrue(Contenuti.Tipo = ptArray, '/Contents della pagina timbrata non e'' un array');
    Assert.AreEqual(ContenutiOriginali + 2, Contenuti.Conteggio, 'Numero di flussi di /Contents inatteso');
    Assert.AreEqual('q'#10, TestoFlusso(Documento, Contenuti.Elemento(0)), 'Il primo flusso non e'' "q"');
    Result := TestoFlusso(Documento, Contenuti.Elemento(Contenuti.Conteggio - 1));
    Assert.IsTrue(Result.StartsWith(#10'Q'#10'q'#10), 'Il flusso del timbro non comincia con Q q');
    Assert.IsTrue(Result.Contains('/' + NomeFontAtteso + ' '), 'Il flusso del timbro non usa il font atteso');
    Assert.IsTrue(Result.Contains(' Tj'), 'Il flusso del timbro non scrive testo');
    // La prima riga si cerca alla lettera solo se e' ASCII senza caratteri da proteggere
    if TRegEx.IsMatch(Opzioni.Righe[0], '^[ -''*-\[\]-~]*$') then
      Assert.IsTrue(Result.Contains('(' + Opzioni.Righe[0] + ') Tj'), 'La prima riga non compare nel flusso del timbro');

    Risorse := Documento.Risolvi(Pagina.Valore('Resources'));
    Assert.IsNotNull(Risorse, 'La pagina timbrata non ha /Resources proprie');
    Font := Documento.Risolvi(Risorse.Valore('Font'));
    Assert.IsNotNull(Font, 'Le risorse della pagina timbrata non hanno /Font');
    FontTimbro := Documento.Risolvi(Font.Valore(RawByteString(NomeFontAtteso)));
    Assert.IsNotNull(FontTimbro, 'Il font del timbro non e'' nelle risorse');
    Assert.IsTrue(FontTimbro.Valore('BaseFont').EIlNome('Helvetica'), 'Il font del timbro non e'' Helvetica');
    Assert.IsTrue(FontTimbro.Valore('Encoding').EIlNome('WinAnsiEncoding'), 'Il font del timbro non e'' WinAnsiEncoding');
  finally
    Documento.Free;
  end;

  // 3. Righe della nuova sezione xref di 20 byte esatti
  Aggiunta := Coda(Originale, Uscita);
  RigheXref := TRegEx.Matches(Aggiunta, '\d{10} \d{5} n\r\n').Count;
  Assert.IsTrue(RigheXref >= 4, Format('Nuova sezione xref con %d voci, attese almeno 4', [RigheXref]));
  Assert.AreEqual(TRegEx.Matches(Aggiunta, '\d{10} \d{5} [nf]').Count, RigheXref, 'Righe xref non di 20 byte');

  // 4. Stesso ingresso, stessi byte
  Assert.IsTrue(StessiByte(Uscita, TimbraPdfInMemoria(Originale, Opzioni)), 'Due esecuzioni danno byte diversi');
end;

procedure TTestPdfTimbro.PaginaSemplice;
var
  Originale: TBytes;
  Uscita: TBytes;
  Timbro: string;
  Aggiunta: string;
begin
  Originale := PdfPaginaSemplice;
  Uscita := TimbraPdfInMemoria(Originale, OpzioniProva);
  Timbro := VerificaUscita(Originale, Uscita, OpzioniProva, 1, 'ZTimbroF1');
  Assert.IsTrue(Timbro.Contains('1 0 0 1 0 0 cm'), 'Matrice attesa per pagina non ruotata');
  Assert.IsTrue(Timbro.Contains(' re f'), 'Manca il fondo bianco');
  Assert.IsTrue(Timbro.Contains(' re S'), 'Manca il bordo');
  Assert.IsTrue(Timbro.Contains('/Artifact BMC'), 'Il timbro non e'' marcato come artefatto');
  // Angolo in alto a destra: il riquadro sta nella meta' destra
  Assert.IsTrue(PrimoNumeroRiga(Timbro, ' re f') > 595.5 / 2, 'Il riquadro non sta a destra');
  Aggiunta := Coda(Originale, Uscita);
  Assert.IsTrue(Aggiunta.Contains('/ID [<0123456789ABCDEF0123456789ABCDEF> <0123456789ABCDEF0123456789ABCDEF>]'),
    '/ID non copiato nel nuovo trailer');
  Assert.IsTrue(Aggiunta.Contains('/Info 6 0 R'), '/Info non copiato nel nuovo trailer');
end;

procedure TTestPdfTimbro.ContenutiInArray;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
  Uscita: TBytes;
  Documento: TPdfDocumento;
  Contenuti: TPdfValore;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 6 0 R >> >> ' +
      '/Contents [4 0 R 5 0 R] >>');
    Costruttore.Aggiungi(CorpoStream('BT /F1 12 Tf 72 720 Td'));
    Costruttore.Aggiungi(CorpoStream('(Seconda parte) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>');
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  Uscita := TimbraPdfInMemoria(Originale, OpzioniProva);
  VerificaUscita(Originale, Uscita, OpzioniProva, 2, 'ZTimbroF1');
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Contenuti := Documento.Risolvi(DizionarioPrimaPagina(Documento).Valore('Contents'));
    Assert.AreEqual(4, Contenuti.Elemento(1).Numero, 'Ordine dei contenuti originali non conservato');
    Assert.AreEqual(5, Contenuti.Elemento(2).Numero, 'Ordine dei contenuti originali non conservato');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfTimbro.ContenutiArrayPerRiferimento;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 6 0 R >>');
    Costruttore.Aggiungi(CorpoStream('0 0 1 rg'));
    Costruttore.Aggiungi(CorpoStream('10 10 100 100 re f'));
    Costruttore.Aggiungi('[4 0 R 5 0 R]');
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  VerificaUscita(Originale, TimbraPdfInMemoria(Originale, OpzioniProva), OpzioniProva, 2, 'ZTimbroF1');
end;

procedure TTestPdfTimbro.RisorsePerRiferimento;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
  Uscita: TBytes;
  Documento: TPdfDocumento;
  Risorse: TPdfValore;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources 6 0 R /Contents 4 0 R >>');
    Costruttore.Aggiungi(CorpoStream('BT /F1 12 Tf 72 720 Td (Risorse per riferimento) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
    Costruttore.Aggiungi('<< /Font << /F1 5 0 R >> /ProcSet [/PDF /Text] >>');
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  Uscita := TimbraPdfInMemoria(Originale, OpzioniProva);
  VerificaUscita(Originale, Uscita, OpzioniProva, 1, 'ZTimbroF1');
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Risorse := DizionarioPrimaPagina(Documento).Valore('Resources');
    Assert.IsTrue(Risorse.Tipo = ptRiferimento, 'Le risorse non sono piu'' per riferimento');
    Assert.AreEqual(6, Risorse.Numero, 'Le risorse non puntano piu'' all''oggetto 6');
    Assert.IsNotNull(Documento.Risolvi(Documento.Risolvi(Risorse).Valore('Font')).Valore('F1'), 'Font originale perso');
  finally
    Documento.Free;
  end;
  Assert.IsTrue(Coda(Originale, Uscita).Contains(#10'6 0 obj'#13#10), 'L''oggetto delle risorse non e'' stato riscritto');
end;

procedure TTestPdfTimbro.FontPerRiferimento;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
  Uscita: TBytes;
  Documento: TPdfDocumento;
  Font: TPdfValore;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font 6 0 R >> /Contents 4 0 R >>');
    Costruttore.Aggiungi(CorpoStream('BT /F1 12 Tf 72 720 Td (Font per riferimento) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
    Costruttore.Aggiungi('<< /F1 5 0 R >>');
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  Uscita := TimbraPdfInMemoria(Originale, OpzioniProva);
  VerificaUscita(Originale, Uscita, OpzioniProva, 1, 'ZTimbroF1');
  // L'oggetto 6 (dizionario dei font, magari condiviso) resta com'era: la pagina ne ha una copia diretta
  Assert.IsFalse(Coda(Originale, Uscita).Contains(#10'6 0 obj'), 'Il dizionario dei font condiviso e'' stato riscritto');
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Font := Documento.Risolvi(DizionarioPrimaPagina(Documento).Valore('Resources')).Valore('Font');
    Assert.IsTrue(Font.Tipo = ptDizionario, 'La pagina timbrata non ha una copia diretta del dizionario dei font');
    Assert.IsNotNull(Font.Valore('F1'), 'La copia diretta dei font ha perso F1');
    Assert.IsNotNull(Font.Valore('ZTimbroF1'), 'La copia diretta dei font non contiene ZTimbroF1');
    Assert.IsNull(Documento.Oggetto(6).Valore('ZTimbroF1'), 'Il dizionario dei font condiviso contiene il font del timbro');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfTimbro.RisorseEreditateDalGenitore;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
  Uscita: TBytes;
  Documento: TPdfDocumento;
  Pagina: TPdfValore;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 612 792] /Rotate 0 ' +
      '/Resources << /Font << /F1 5 0 R >> >> >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>');
    Costruttore.Aggiungi(CorpoStream('BT /F1 12 Tf 72 720 Td (Ereditate) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  Uscita := TimbraPdfInMemoria(Originale, OpzioniProva);
  VerificaUscita(Originale, Uscita, OpzioniProva, 1, 'ZTimbroF1');
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Pagina := DizionarioPrimaPagina(Documento);
    Assert.IsNotNull(Pagina.Valore('Resources'), 'La pagina timbrata dovrebbe avere risorse proprie');
    Assert.IsNotNull(Documento.Risolvi(Pagina.Valore('Resources')).Valore('Font').Valore('F1'), 'La copia delle risorse ha perso F1');
  finally
    Documento.Free;
  end;
  Assert.IsFalse(Coda(Originale, Uscita).Contains(#10'2 0 obj'), 'Il nodo /Pages genitore e'' stato riscritto');
end;

procedure TTestPdfTimbro.PaginaSenzaRisorse;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>');
    Costruttore.Aggiungi(CorpoStream('0 0 1 rg 10 10 100 100 re f'));
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  VerificaUscita(Originale, TimbraPdfInMemoria(Originale, OpzioniProva), OpzioniProva, 1, 'ZTimbroF1');
end;

procedure TTestPdfTimbro.RotazioneNovanta;
var
  Originale: TBytes;
  Timbro: string;
  Opzioni: TPdfTimbroOpzioni;
begin
  Originale := PdfPaginaSemplice('/Rotate 90 ');
  Opzioni := OpzioniProva;
  Opzioni.Angolo := taAltoDestra;
  Timbro := VerificaUscita(Originale, TimbraPdfInMemoria(Originale, Opzioni), Opzioni, 1, 'ZTimbroF1');
  // Vista ruotata di 90 gradi in senso orario: x = urx - v, y = lly + u
  Assert.IsTrue(Timbro.Contains('0 1 -1 0 595.5 0 cm'), 'Matrice di rotazione a 90 gradi inattesa');
  // Nella vista la pagina e' larga 842.25: l'angolo in alto a destra sta oltre la meta'
  Assert.IsTrue(PrimoNumeroRiga(Timbro, ' re f') > 842.25 / 2, 'Il riquadro non sta a destra nella vista ruotata');
end;

procedure TTestPdfTimbro.RotazioneDuecentosettanta;
var
  Originale: TBytes;
  Timbro: string;
  Opzioni: TPdfTimbroOpzioni;
begin
  Originale := PdfPaginaSemplice('/Rotate -90 ');
  Opzioni := OpzioniProva;
  Opzioni.Angolo := taBassoSinistra;
  Timbro := VerificaUscita(Originale, TimbraPdfInMemoria(Originale, Opzioni), Opzioni, 1, 'ZTimbroF1');
  Assert.IsTrue(Timbro.Contains('0 -1 1 0 0 842.25 cm'), 'Matrice di rotazione a 270 gradi inattesa');
  Assert.AreEqual(Double(10 * 72 / 25.4), PrimoNumeroRiga(Timbro, ' re f'), 0.001, 'Distanza dal bordo sinistro inattesa');
end;

procedure TTestPdfTimbro.CropBoxPrevaleSuMediaBox;
var
  Originale: TBytes;
  Timbro: string;
  Opzioni: TPdfTimbroOpzioni;
begin
  Originale := PdfPaginaSemplice('/CropBox [100 120 400 500] ');
  Opzioni := OpzioniProva;
  Opzioni.Angolo := taBassoSinistra;
  Timbro := VerificaUscita(Originale, TimbraPdfInMemoria(Originale, Opzioni), Opzioni, 1, 'ZTimbroF1');
  Assert.IsTrue(Timbro.Contains('1 0 0 1 100 120 cm'), 'Il timbro non parte dall''angolo del CropBox');
end;

procedure TTestPdfTimbro.NomeFontGiaPresente;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
  Timbro: string;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] ' +
      '/Resources << /Font << /ZTimbroF1 5 0 R /ZTimbroF2 5 0 R >> >> /Contents 4 0 R >>');
    Costruttore.Aggiungi(CorpoStream('BT /ZTimbroF1 12 Tf 72 720 Td (Nome occupato) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>');
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  Timbro := VerificaUscita(Originale, TimbraPdfInMemoria(Originale, OpzioniProva), OpzioniProva, 1, 'ZTimbroF3');
  Assert.IsFalse(Timbro.Contains('/ZTimbroF1 '), 'Il timbro usa un nome di font gia'' occupato');
end;

procedure TTestPdfTimbro.DueTimbriSuccessivi;
var
  Originale: TBytes;
  Primo: TBytes;
  Secondo: TBytes;
  Opzioni: TPdfTimbroOpzioni;
  Documento: TPdfDocumento;
  Font: TPdfValore;
begin
  Originale := PdfPaginaSemplice;
  Primo := TimbraPdfInMemoria(Originale, OpzioniProva);
  Opzioni := OpzioniProva;
  Opzioni.Righe := ['ARRIVO 5678/2026'];
  Opzioni.Angolo := taBassoSinistra;
  Secondo := TimbraPdfInMemoria(Primo, Opzioni);
  // Il secondo timbro si appoggia al primo: prefisso identico e /Prev verso la sezione del primo
  VerificaUscita(Primo, Secondo, Opzioni, 3, 'ZTimbroF2');
  Assert.IsTrue(IniziaCon(Secondo, Originale), 'Il secondo timbro ha alterato i byte originali');
  Documento := TPdfDocumento.Create(Secondo, True);
  try
    Font := Documento.Risolvi(Documento.Risolvi(DizionarioPrimaPagina(Documento).Valore('Resources')).Valore('Font'));
    Assert.IsNotNull(Font.Valore('F1'), 'Font originale perso dopo due timbri');
    Assert.IsNotNull(Font.Valore('ZTimbroF1'), 'Font del primo timbro perso');
    Assert.IsNotNull(Font.Valore('ZTimbroF2'), 'Font del secondo timbro mancante');
    // Un oggetto della sezione originale si raggiunge seguendo la catena /Prev
    Assert.AreEqual('BT /F1 12 Tf 72 720 Td (Originale \(1\)) Tj ET', Byte2Testo(Documento.DatiFlusso(Documento.Oggetto(4))),
      'Flusso originale non raggiungibile lungo la catena /Prev');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfTimbro.TestoWinAnsiConEscape;
var
  Originale: TBytes;
  Timbro: string;
  Opzioni: TPdfTimbroOpzioni;
begin
  Originale := PdfPaginaSemplice;
  Opzioni := OpzioniProva;
  // A con accento grave (C0 = \300), euro (80 = \200), parentesi, barra rovesciata, carattere fuori da cp1252
  Opzioni.Righe := ['Prot. (A)\B', #$00C0'ncora '#$20AC' 10', 'Greco '#$03A9];
  Timbro := VerificaUscita(Originale, TimbraPdfInMemoria(Originale, Opzioni), Opzioni, 1, 'ZTimbroF1');
  Assert.IsTrue(Timbro.Contains('(Prot. \(A\)\\B) Tj'), 'Escape di parentesi e barra non corretto');
  Assert.IsTrue(Timbro.Contains('(\300ncora \200 10) Tj'), 'Codifica WinAnsi in ottale non corretta');
  Assert.IsTrue(Timbro.Contains('(Greco ?) Tj'), 'Carattere fuori da WinAnsi non sostituito con ?');
  Assert.AreEqual(4, Length(CodificaWinAnsi('Ai'#$00C0#$00E9)), 'CodificaWinAnsi non da'' un byte per carattere');
  // A = 667, i = 222, A grave = 667, e acuta = 556 millesimi: a corpo 10 la somma vale 21,12 punti
  Assert.AreEqual(Double(21.12), LarghezzaTestoHelvetica('Ai'#$00C0#$00E9, 10), 0.0001,
    'Tabella delle larghezze di Helvetica non coerente');
end;

procedure TTestPdfTimbro.ErrorePdfCifrato;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >>');
    Costruttore.Aggiungi('<< /Filter /Standard /V 2 /R 3 /O (x) /U (y) /P -4 >>');
    Originale := Costruttore.Genera('/Encrypt 4 0 R');
  finally
    Costruttore.Free;
  end;
  VerificaErrore(Originale, 'cifrato (/Encrypt)');
end;

procedure TTestPdfTimbro.ErroreStreamRiferimenti;
var
  Testo: string;
  Offset: Integer;
begin
  Testo := '%PDF-1.5'#10'1 0 obj'#10'<< /Type /Catalog /Pages 2 0 R >>'#10'endobj'#10 +
    '2 0 obj'#10'<< /Type /Pages /Kids [] /Count 0 >>'#10'endobj'#10;
  Offset := Length(Testo);
  Testo := Testo + '3 0 obj'#10'<< /Type /XRef /Size 4 /W [1 2 1] /Root 1 0 R /Length 4 >>'#10'stream'#10'AAAA'#10'endstream'#10 +
    'endobj'#10'startxref'#10 + IntToStr(Offset) + #10'%%EOF'#10;
  VerificaErrore(Testo2Byte(Testo), '/Type /XRef');
end;

procedure TTestPdfTimbro.ErroreFileIbridoXRefStm;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >>');
    Originale := Costruttore.Genera('/XRefStm 12345');
  finally
    Costruttore.Free;
  end;
  VerificaErrore(Originale, '/XRefStm');
end;

procedure TTestPdfTimbro.ErroreFileTroncato;
var
  Completo: TBytes;
begin
  Completo := PdfPaginaSemplice;
  // Troncato a meta': startxref non c'e' piu'
  VerificaErrore(Copy(Completo, 0, Length(Completo) div 2), 'startxref');
  // Troncato in fondo: il numero di startxref perde l'ultima cifra e punta nel posto sbagliato
  VerificaErrore(Copy(Completo, 0, Length(Completo) - 8), 'tabella dei riferimenti');
end;

procedure TTestPdfTimbro.ErroreNonPdf;
begin
  VerificaErrore(TEncoding.ASCII.GetBytes('Questo non e'' un PDF, solo testo qualunque.'#13#10), 'non e'' un PDF');
  VerificaErrore(nil, 'non e'' un PDF');
end;

procedure TTestPdfTimbro.ErroreRigheVuote;
var
  Originale: TBytes;
  Opzioni: TPdfTimbroOpzioni;
begin
  Originale := PdfPaginaSemplice;
  Opzioni := OpzioniProva;
  Opzioni.Righe := nil;
  Assert.WillRaise(
    procedure
    begin
      TimbraPdfInMemoria(Originale, Opzioni);
    end, EPdfTimbro);
  Opzioni.Righe := ['', '   '];
  Assert.WillRaise(
    procedure
    begin
      TimbraPdfInMemoria(Originale, Opzioni);
    end, EPdfTimbro);
  Opzioni.Righe := ['1', '2', '3', '4', '5'];
  Assert.WillRaise(
    procedure
    begin
      TimbraPdfInMemoria(Originale, Opzioni);
    end, EPdfTimbro);
end;

procedure TTestPdfTimbro.ErrorePaginaNonTrovata;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [] /Count 0 >>');
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  VerificaErrore(Originale, 'Nessuna pagina trovata nel documento');
end;

procedure TTestPdfTimbro.ErroreNessunByteScritto;
var
  Origine: TBytesStream;
  Destinazione: TMemoryStream;
  Cartella: string;
  FileOrigine: string;
  FileDestinazione: string;
  Completo: TBytes;
begin
  Completo := PdfPaginaSemplice;
  Origine := TBytesStream.Create(Copy(Completo, 0, Length(Completo) div 2));
  Destinazione := TMemoryStream.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        TimbraPdf(Origine, Destinazione, OpzioniProva);
      end, EPdfTimbro);
    Assert.IsTrue(Destinazione.Size = 0, 'Dopo un errore la destinazione non e'' vuota');
  finally
    Destinazione.Free;
    Origine.Free;
  end;

  Cartella := TPath.Combine(TPath.GetTempPath, 'zPackTests.Pdf.Timbro.' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(Cartella);
  try
    FileOrigine := TPath.Combine(Cartella, 'troncato.pdf');
    FileDestinazione := TPath.Combine(Cartella, 'troncato-timbrato.pdf');
    TFile.WriteAllBytes(FileOrigine, Copy(Completo, 0, Length(Completo) div 2));
    Assert.WillRaise(
      procedure
      begin
        TimbraPdf(FileOrigine, FileDestinazione, OpzioniProva);
      end, EPdfTimbro);
    Assert.IsFalse(TFile.Exists(FileDestinazione), 'Dopo un errore il file di destinazione e'' stato creato');
    // Origine e destinazione coincidenti: dopo un errore il file resta com'era
    Assert.WillRaise(
      procedure
      begin
        TimbraPdf(FileOrigine, FileOrigine, OpzioniProva);
      end, EPdfTimbro);
    Assert.IsTrue(StessiByte(Copy(Completo, 0, Length(Completo) div 2), TFile.ReadAllBytes(FileOrigine)),
      'Dopo un errore il file di origine e'' cambiato');
  finally
    TDirectory.Delete(Cartella, True);
  end;
end;

procedure TTestPdfTimbro.LetturaConDevExpress;
var
  Flusso: TBytesStream;
  Documento: TdxPDFDocument;
  Testo: string;
begin
  Flusso := TBytesStream.Create(TimbraPdfInMemoria(PdfPaginaSemplice, OpzioniProva));
  Documento := TdxPDFDocument.Create;
  try
    Documento.LoadFromStream(Flusso);
    Assert.IsTrue(Documento.PageCount = 1, 'DevExpress non vede la pagina timbrata');
    Testo := Documento.PageInfo[0].Text;
    Assert.IsTrue(Testo.Contains('PROTOCOLLO N. 1234/2026'), 'DevExpress non legge il timbro: ' + Testo);
    Assert.IsTrue(Testo.Contains('Originale (1)'), 'DevExpress non legge piu'' il contenuto originale: ' + Testo);
  finally
    Documento.Free;
    Flusso.Free;
  end;
end;

// TTestPdfFontIncorporato

function TTestPdfFontIncorporato.CodiciProva: TBytes;
begin
  // testo del timbro: lettere, cifre, spazio, barra, punto, due punti, una lettera accentata (glifo composto) e l'euro
  Result := CodificaWinAnsi('Prot. n. 1234/2026 del 01/12/2026 AOO: c_i690 ' + #$00E0#$00E8 + #$20AC);
end;

procedure TTestPdfFontIncorporato.SottoinsiemeValido;
var
  Sottoinsieme: TPdfSottoinsiemeFont;
  Somma: Cardinal;
  Indice: Integer;
begin
  Sottoinsieme := SottoinsiemeArial(CodiciProva);
  Assert.IsTrue(Length(Sottoinsieme.Programma) > 200, 'Il programma del font e'' troppo corto');
  Assert.IsTrue(Length(Sottoinsieme.Programma) < 20000, 'Il sottoinsieme non e'' un sottoinsieme: ' + IntToStr(Length(Sottoinsieme.Programma)) + ' byte');
  Assert.AreEqual(Byte(0), Sottoinsieme.Programma[0]);
  Assert.AreEqual(Byte(1), Sottoinsieme.Programma[1]);
  Assert.AreEqual(Byte(0), Sottoinsieme.Programma[2]);
  Assert.AreEqual(Byte(0), Sottoinsieme.Programma[3]);
  Assert.AreEqual(7, Integer((Sottoinsieme.Programma[4] shl 8) or Sottoinsieme.Programma[5]), 'Numero di tabelle');
  // la somma di tutto il file (a parole di 4 byte) vale B1B0AFBA grazie a checkSumAdjustment
  Somma := 0;
  Indice := 0;
  while Indice + 3 < Length(Sottoinsieme.Programma) do
  begin
    Somma := Somma + (Cardinal(Sottoinsieme.Programma[Indice]) shl 24) + (Cardinal(Sottoinsieme.Programma[Indice + 1]) shl 16) +
      (Cardinal(Sottoinsieme.Programma[Indice + 2]) shl 8) + Sottoinsieme.Programma[Indice + 3];
    Inc(Indice, 4);
  end;
  Assert.AreEqual(Cardinal($B1B0AFBA), Somma, 'Somma di controllo del font');
  Assert.AreEqual(0, Length(Sottoinsieme.Programma) mod 4, 'Il file non e'' allineato a 4 byte');
  Assert.IsTrue(Sottoinsieme.NomeBase.EndsWith('+ArialMT'), 'Nome base: ' + Sottoinsieme.NomeBase);
  Assert.AreEqual(6 + Length('+ArialMT'), Length(Sottoinsieme.NomeBase));
  Assert.AreEqual(32, Sottoinsieme.PrimoCodice);
  Assert.AreEqual(Integer($E8), Sottoinsieme.UltimoCodice);
  Assert.AreEqual(Integer($20AC), Sottoinsieme.Unicode[128], 'ToUnicode dell''euro');
  Assert.AreEqual(Integer($00E0), Sottoinsieme.Unicode[$E0], 'ToUnicode di a accentata');
  Assert.IsTrue(MappaToUnicode(Sottoinsieme).Contains('<80> <20AC>'), 'La mappa ToUnicode non contiene l''euro');
end;

procedure TTestPdfFontIncorporato.LarghezzeComeHelvetica;
var
  Sottoinsieme: TPdfSottoinsiemeFont;
  Codice: Byte;
begin
  // Arial ha le metriche di Helvetica: la larghezza del riquadro calcolata con la tabella di Helvetica resta valida
  Sottoinsieme := SottoinsiemeArial(CodiciProva);
  for Codice in CodiciProva do
    // fuori dai codici 127-159, dove il carattere Char(Codice) non e' quello di WinAnsi
    if (Codice >= 32) and ((Codice < 127) or (Codice > 159)) then
      Assert.AreEqual(Integer(Round(LarghezzaTestoHelvetica(Char(Codice), 1000))), Sottoinsieme.Larghezze[Codice - Sottoinsieme.PrimoCodice],
        'Larghezza del codice ' + IntToStr(Codice));
end;

procedure TTestPdfFontIncorporato.GlifoComposto;
var
  Piccolo: TPdfSottoinsiemeFont;
  Solo: TPdfSottoinsiemeFont;
begin
  // la a accentata e' un glifo composto: il sottoinsieme porta con se' i glifi da cui dipende e resta valido
  Solo := SottoinsiemeArial(CodificaWinAnsi('a'));
  Piccolo := SottoinsiemeArial(CodificaWinAnsi('a' + #$00E0));
  Assert.IsTrue(Length(Piccolo.Programma) > Length(Solo.Programma), 'Il glifo accentato non e'' nel sottoinsieme');
  Assert.AreEqual(Integer($E0), Piccolo.UltimoCodice);
end;

procedure TTestPdfFontIncorporato.SottoinsiemeDeterministico;
begin
  Assert.IsTrue(StessiByte(SottoinsiemeArial(CodiciProva).Programma, SottoinsiemeArial(CodiciProva).Programma), 'Il sottoinsieme non e'' deterministico');
end;

procedure TTestPdfFontIncorporato.TimbroConFontIncorporato;
var
  Originale: TBytes;
  Uscita: TBytes;
  Opzioni: TPdfTimbroOpzioni;
  Documento: TPdfDocumento;
  Risorse: TPdfValore;
  Font: TPdfValore;
  Descrittore: TPdfValore;
begin
  Originale := PdfPaginaSemplice;
  Opzioni := TPdfTimbroOpzioni.Predefinite;
  Opzioni.Righe := ['Prot. n. 1234/2026 del 01/12/2026', 'c_i690_SSG'];
  Assert.IsTrue(Opzioni.FontIncorporato, 'Il font incorporato deve essere il comportamento predefinito');
  Uscita := TimbraPdfInMemoria(Originale, Opzioni);
  Assert.IsTrue(IniziaCon(Uscita, Originale), 'L''uscita non comincia con i byte dell''originale');
  Assert.IsTrue(StessiByte(Uscita, TimbraPdfInMemoria(Originale, Opzioni)), 'Due esecuzioni danno byte diversi');

  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Risorse := Documento.Risolvi(DizionarioPrimaPagina(Documento).Valore('Resources'));
    Font := Documento.Risolvi(Documento.Risolvi(Risorse.Valore('Font')).Valore('ZTimbroF1'));
    Assert.IsNotNull(Font, 'Il font del timbro non e'' nelle risorse');
    Assert.IsTrue(Font.Valore('Subtype').EIlNome('TrueType'), 'Il font del timbro non e'' TrueType');
    Assert.IsNull(Font.Valore('Encoding'), 'Un font simbolico non porta /Encoding');
    Assert.IsNotNull(Font.Valore('ToUnicode'), 'Manca la mappa ToUnicode');
    Assert.IsTrue(TRegEx.IsMatch(string(Font.Valore('BaseFont').Testo), '^[A-Z]{6}\+ArialMT$'), 'Nome del font: ' + string(Font.Valore('BaseFont').Testo));
    Descrittore := Documento.Risolvi(Font.Valore('FontDescriptor'));
    Assert.IsNotNull(Descrittore, 'Manca il descrittore del font');
    Assert.AreEqual(4, Descrittore.Valore('Flags').ComeIntero, 'Il font deve essere simbolico');
    Assert.IsNotNull(Descrittore.Valore('FontFile2'), 'Il font non e'' incorporato (manca /FontFile2)');
    Assert.IsNotNull(Documento.Risolvi(Descrittore.Valore('FontFile2')), 'Il programma del font non si legge');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfFontIncorporato.LetturaConDevExpressDelTimbroConFontIncorporato;
var
  Opzioni: TPdfTimbroOpzioni;
  Flusso: TBytesStream;
  Documento: TdxPDFDocument;
  Testo: string;
begin
  Opzioni := TPdfTimbroOpzioni.Predefinite;
  Opzioni.Righe := ['Prot. n. 1234/2026 del 01/12/2026'];
  Flusso := TBytesStream.Create(TimbraPdfInMemoria(PdfPaginaSemplice, Opzioni));
  Documento := TdxPDFDocument.Create;
  try
    Documento.LoadFromStream(Flusso);
    Assert.IsTrue(Documento.PageCount = 1, 'DevExpress non vede la pagina timbrata');
    Testo := Documento.PageInfo[0].Text;
    Assert.IsTrue(Testo.Contains('Prot. n. 1234/2026 del 01/12/2026'), 'DevExpress non legge il timbro con il font incorporato: ' + Testo);
    Assert.IsTrue(Testo.Contains('Originale (1)'), 'DevExpress non legge piu'' il contenuto originale: ' + Testo);
  finally
    Documento.Free;
    Flusso.Free;
  end;
end;

// TTestPdfOggettiIncrementale

procedure TTestPdfOggettiIncrementale.RigorosoRifiutaStartXrefSbagliato;
var
  Dati: TBytes;
begin
  // startxref punta all'oggetto 1 invece che alla xref
  Dati := ConStartXref(PdfPaginaSemplice, 15);
  VerificaEccezione(
    procedure
    begin
      TPdfDocumento.Create(Dati, True).Free;
    end, 'non c''e'' una tabella dei riferimenti', EPdfFormato);
end;

procedure TTestPdfOggettiIncrementale.PredefinitoRicostruisceStartXrefSbagliato;
var
  Documento: TPdfDocumento;
begin
  // Non regressione per il correttore PDF/UA: il modo predefinito ricostruisce per scansione
  Documento := TPdfDocumento.Create(ConStartXref(PdfPaginaSemplice, 15));
  try
    Assert.IsFalse(Documento.Rigoroso, 'Il costruttore predefinito non deve essere rigoroso');
    Assert.AreEqual(-1, Documento.PosizioneXref, 'Un documento ricostruito non ha una posizione di xref');
    Assert.IsTrue(Documento.Oggetto(1).Valore('Type').EIlNome('Catalog'), 'Catalogo non ritrovato per scansione');
    Assert.AreEqual('BT /F1 12 Tf 72 720 Td (Originale \(1\)) Tj ET', Byte2Testo(Documento.DatiFlusso(Documento.Oggetto(4))),
      'Flusso non ritrovato per scansione');
    Assert.AreEqual(6, Documento.MassimoNumero, 'MassimoNumero cambiato');
  finally
    Documento.Free;
  end;
end;

// PDF con la voce xref dell'oggetto 3 che punta all'oggetto 4
function PdfVoceXrefSbagliata: TBytes;
var
  Testo: string;
  Terzo: Integer;
  Quarto: Integer;
begin
  Testo := Byte2Testo(PdfPaginaSemplice);
  Terzo := Testo.IndexOf(#10'3 0 obj') + 1;
  Quarto := Testo.IndexOf(#10'4 0 obj') + 1;
  Testo := Testo.Replace(Format('%.10d 00000 n', [Terzo]), Format('%.10d 00000 n', [Quarto]));
  Result := Testo2Byte(Testo);
end;

procedure TTestPdfOggettiIncrementale.RigorosoRifiutaVoceXrefSbagliata;
var
  Documento: TPdfDocumento;
begin
  Documento := TPdfDocumento.Create(PdfVoceXrefSbagliata, True);
  try
    VerificaEccezione(
      procedure
      begin
        Documento.Oggetto(3);
      end, 'non inizia l''oggetto 3', EPdfFormato);
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfOggettiIncrementale.PredefinitoTolleraVoceXrefSbagliata;
var
  Documento: TPdfDocumento;
begin
  // Comportamento storico invariato: il modo predefinito non controlla il numero dell'oggetto
  Documento := TPdfDocumento.Create(PdfVoceXrefSbagliata);
  try
    Assert.IsNotNull(Documento.Oggetto(3), 'Il modo predefinito ha smesso di leggere l''oggetto');
    Assert.IsTrue(Documento.PosizioneXref > 0, 'Posizione della xref non registrata nel modo predefinito');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfOggettiIncrementale.RigorosoRifiutaFormatiNonGestiti;
var
  Costruttore: TCostruttorePdf;
  Cifrato: TBytes;
  Ibrido: TBytes;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [] /Count 0 >>');
    Costruttore.Aggiungi('<< /Filter /Standard /V 2 /R 3 /O (x) /U (y) /P -4 >>');
    Cifrato := Costruttore.Genera('/Encrypt 3 0 R');
    Ibrido := Costruttore.Genera('/XRefStm 12345');
  finally
    Costruttore.Free;
  end;
  VerificaEccezione(
    procedure
    begin
      TPdfDocumento.Create(Cifrato, True).Free;
    end, '/Encrypt', EPdfFormato);
  VerificaEccezione(
    procedure
    begin
      TPdfDocumento.Create(Ibrido, True).Free;
    end, '/XRefStm', EPdfFormato);
  VerificaEccezione(
    procedure
    begin
      TPdfDocumento.Create(Copy(Cifrato, 0, 60), True).Free;
    end, 'startxref', EPdfFormato);
end;

procedure TTestPdfOggettiIncrementale.RigorosoSegueCatenaPrev;
var
  Originale: TBytes;
  Testo: string;
  PosizioneXref: Integer;
  Documento: TPdfDocumento;
  PosizioneOriginale: Integer;
begin
  // Aggiornamento scritto a mano: l'oggetto 6 sostituito, l'oggetto 5 cancellato (voce "f")
  Originale := PdfPaginaSemplice;
  Documento := TPdfDocumento.Create(Originale, True);
  try
    PosizioneOriginale := Documento.PosizioneXref;
  finally
    Documento.Free;
  end;
  Testo := Byte2Testo(Originale);
  Testo := Testo + '6 0 obj'#10'<< /Producer (Aggiornato) >>'#10'endobj'#10;
  PosizioneXref := Length(Testo);
  Testo := Testo + 'xref'#10'5 2'#10 + '0000000000 00001 f'#13#10 +
    Format('%.10d 00000 n'#13#10, [Length(Byte2Testo(Originale))]) +
    'trailer'#10'<< /Size 7 /Root 1 0 R /Prev ' + IntToStr(PosizioneOriginale) + ' >>'#10 +
    'startxref'#10 + IntToStr(PosizioneXref) + #10'%%EOF'#10;
  Documento := TPdfDocumento.Create(Testo2Byte(Testo), True);
  try
    Assert.AreEqual(PosizioneXref, Documento.PosizioneXref, 'PosizioneXref non e'' quella dell''ultima sezione');
    Assert.AreEqual('Aggiornato', Documento.Oggetto(6).Valore('Producer').ComeTesto, 'La sezione recente non vince');
    Assert.IsNull(Documento.Oggetto(5), 'Una voce libera recente non nasconde l''oggetto della sezione precedente');
    Assert.IsTrue(Documento.Oggetto(1).Valore('Type').EIlNome('Catalog'), 'Oggetto della prima sezione non raggiunto');
    Assert.AreEqual(PosizioneOriginale, Documento.Trailer.Valore('Prev').ComeIntero, 'Trailer non della sezione recente');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfOggettiIncrementale.ScrittoreIncrementale;
var
  Originale: TBytes;
  Uscita: TBytes;
  Documento: TPdfDocumento;
  Scrittore: TPdfScrittoreIncrementale;
  Valore: TPdfValore;
  PosizioneOriginale: Integer;
  Nuovo: Integer;
  Aggiunta: string;
begin
  Originale := PdfPaginaSemplice;
  Documento := TPdfDocumento.Create(Originale, True);
  try
    PosizioneOriginale := Documento.PosizioneXref;
    Scrittore := TPdfScrittoreIncrementale.Create(Documento);
  finally
    Documento.Free;
  end;
  try
    Nuovo := Scrittore.NuovoNumero;
    Assert.AreEqual(7, Nuovo, 'Il primo numero libero non segue /Size');
    Valore := TPdfValore.Flusso(TPdfValore.NuovoDizionario, TEncoding.ASCII.GetBytes('0 0 1 rg'));
    try
      Scrittore.ScriviOggetto(Nuovo, 0, Valore);
    finally
      Valore.Free;
    end;
    Valore := TPdfValore.NuovoDizionario;
    try
      Valore.Imposta('Producer', TPdfValore.StringaTesto('Aggiornato'));
      Scrittore.ScriviOggetto(6, 0, Valore);
      Assert.WillRaise(
        procedure
        begin
          Scrittore.ScriviOggetto(6, 0, Valore);
        end, EPdfFormato, 'Lo stesso oggetto scritto due volte');
    finally
      Valore.Free;
    end;
    Assert.WillRaise(
      procedure
      begin
        Scrittore.Risultato;
      end, EPdfFormato, 'Risultato prima di Concludi');
    Scrittore.Concludi;
    Uscita := Scrittore.Risultato;
  finally
    Scrittore.Free;
  end;

  Assert.IsTrue(IniziaCon(Uscita, Originale), 'L''aggiornamento ha alterato i byte originali');
  Aggiunta := Coda(Originale, Uscita);
  Assert.IsTrue(Aggiunta.Contains('xref'#13#10'6 2'#13#10), 'Sottosezione xref dei numeri 6-7 attesa');
  Assert.AreEqual(2, TRegEx.Matches(Aggiunta, '\d{10} \d{5} n\r\n').Count, 'Voci xref non di 20 byte o in numero errato');

  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Assert.AreEqual(PosizioneOriginale, Documento.Trailer.Valore('Prev').ComeIntero, '/Prev errato');
    Assert.AreEqual(8, Documento.Trailer.Valore('Size').ComeIntero, '/Size errato');
    Assert.AreEqual(1, Documento.Trailer.Valore('Root').Numero, '/Root non copiato');
    Assert.AreEqual(6, Documento.Trailer.Valore('Info').Numero, '/Info non copiato');
    Assert.AreEqual(2, Documento.Trailer.Valore('ID').Conteggio, '/ID non copiato');
    Assert.AreEqual('Aggiornato', Documento.Oggetto(6).Valore('Producer').ComeTesto, 'Oggetto sostitutivo non letto');
    Assert.AreEqual('0 0 1 rg', Byte2Testo(Documento.DatiFlusso(Documento.Oggetto(7))), 'Oggetto nuovo non letto');
    Assert.AreEqual('BT /F1 12 Tf 72 720 Td (Originale \(1\)) Tj ET', Byte2Testo(Documento.DatiFlusso(Documento.Oggetto(4))),
      'Oggetto originale non piu'' raggiungibile');
  finally
    Documento.Free;
  end;
  // Anche il modo predefinito legge l'aggiornamento seguendo /Prev
  Documento := TPdfDocumento.Create(Uscita);
  try
    Assert.IsTrue(Documento.PosizioneXref > Length(Originale), 'Il modo predefinito non legge l''ultima sezione');
    Assert.AreEqual('Aggiornato', Documento.Oggetto(6).Valore('Producer').ComeTesto, 'Modo predefinito: oggetto sostitutivo');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfOggettiIncrementale.ScrittoreFileSenzaACapoFinale;
var
  Originale: TBytes;
  Uscita: TBytes;
  Documento: TPdfDocumento;
  Scrittore: TPdfScrittoreIncrementale;
  Valore: TPdfValore;
begin
  Originale := PdfPaginaSemplice;
  SetLength(Originale, Length(Originale) - 1);
  Documento := TPdfDocumento.Create(Originale, True);
  try
    Scrittore := TPdfScrittoreIncrementale.Create(Documento);
  finally
    Documento.Free;
  end;
  try
    Valore := TPdfValore.Intero(42);
    try
      Scrittore.ScriviOggetto(Scrittore.NuovoNumero, 0, Valore);
    finally
      Valore.Free;
    end;
    Scrittore.Concludi;
    Uscita := Scrittore.Risultato;
  finally
    Scrittore.Free;
  end;
  Assert.IsTrue(IniziaCon(Uscita, Originale), 'L''aggiornamento ha alterato i byte originali');
  Assert.IsTrue(Byte2Testo(Copy(Uscita, Length(Originale), 9)) = #13#10'7 0 obj', 'Manca l''a capo prima del primo oggetto');
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Assert.AreEqual(42, Documento.Oggetto(7).ComeIntero, 'Oggetto accodato non letto');
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfOggettiIncrementale.ScrittoreRifiutaDocumentoRicostruito;
var
  Documento: TPdfDocumento;
begin
  Documento := TPdfDocumento.Create(ConStartXref(PdfPaginaSemplice, 15));
  try
    Assert.WillRaise(
      procedure
      begin
        TPdfScrittoreIncrementale.Create(Documento).Free;
      end, EPdfFormato, 'Aggiornamento accettato su un documento ricostruito per scansione');
  finally
    Documento.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPdfTimbro);
  TDUnitX.RegisterTestFixture(TTestPdfOggettiIncrementale);

end.
