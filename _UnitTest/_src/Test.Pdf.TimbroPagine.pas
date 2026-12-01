// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-24
// ---------------------------------------------------------------------------
unit Test.Pdf.TimbroPagine;

// Prove della dicitura su tutte le pagine (Pdf.TimbroPagine), usata per le copie di campione
// dell'autorizzazione dei lotti. Le prove sono autosufficienti: i PDF si costruiscono qui, in memoria,
// con il costruttore di Test.Pdf.Timbro.
//
// Per ogni timbro riuscito si verifica: l'uscita comincia con i byte esatti dell'originale; riletta con
// la lettura rigorosa di Pdf.Oggetti, ogni pagina ha i contenuti [q, originali, dicitura] e il font
// Helvetica nelle risorse; il trailer punta alla sezione precedente con /Prev; due esecuzioni danno gli
// stessi byte. L'uscita si riapre anche con TdxPDFDocument di DevExpress.

interface

uses
  System.SysUtils,
  System.Classes,
  DUnitX.TestFramework,
  Pdf.Oggetti,
  Pdf.TimbroPagine,
  Test.Pdf.Timbro;

type
  [TestFixture]
  TTestPdfTimbroPagine = class
  private
    function PdfDuePagine(const AttributiSecondaPagina: string = ''): TBytes;
    // Verifica completa di una dicitura riuscita su un PDF a due pagine; restituisce il testo dei due flussi della dicitura
    function VerificaDuePagine(const Originale, Uscita: TBytes; const Opzioni: TPdfTimbroPagineOpzioni): TArray<string>;
    procedure VerificaErrore(const Origine: TBytes; const Opzioni: TPdfTimbroPagineOpzioni; const Frammento: string);
  public
    [Test]
    procedure DiciturasuTutteLePagine;
    [Test]
    procedure RigaInferioreFacoltativa;
    [Test]
    procedure RotazioneNovanta;
    [Test]
    procedure DueEsecuzioniStessiByte;
    [Test]
    procedure DiciturConCaratteriSpeciali;
    [Test]
    procedure ErroreDiciturVuota;
    [Test]
    procedure ErroreOrigineVuota;
    [Test]
    procedure ErroreNonPdf;
    [Test]
    procedure ErrorePaginaSenzaMediaBox;
    [Test]
    procedure LetturaConDevExpress;
  end;

implementation

uses
  System.IOUtils,
  dxPDFDocument;

function TestoDaByte(const Dati: TBytes): string;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Dati));
  for Indice := 0 to High(Dati) do
    Result[Indice + 1] := Char(Dati[Indice]);
end;

function ByteDaTesto(const Testo: string): TBytes;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Testo));
  for Indice := 1 to Length(Testo) do
    Result[Indice - 1] := Byte(Ord(Testo[Indice]));
end;

function CorpoFlusso(const Contenuto: string): string;
begin
  Result := '<< /Length ' + IntToStr(Length(Contenuto)) + ' >>'#10'stream'#10 + Contenuto + #10'endstream';
end;

function IniziaConByte(const Dati, Prefisso: TBytes): Boolean;
begin
  Result := (Length(Dati) >= Length(Prefisso)) and ((Length(Prefisso) = 0) or CompareMem(@Dati[0], @Prefisso[0], Length(Prefisso)));
end;

function StessiByteDi(const Primo, Secondo: TBytes): Boolean;
begin
  Result := (Length(Primo) = Length(Secondo)) and ((Length(Primo) = 0) or CompareMem(@Primo[0], @Secondo[0], Length(Primo)));
end;

// TTestPdfTimbroPagine

function TTestPdfTimbroPagine.PdfDuePagine(const AttributiSecondaPagina: string): TBytes;
var
  Costruttore: TCostruttorePdf;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 7 0 R >> >> /Contents 4 0 R >>');
    Costruttore.Aggiungi(CorpoFlusso('BT /F1 12 Tf 72 720 Td (Prima pagina) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 7 0 R >> >> /Contents 6 0 R ' +
      AttributiSecondaPagina + '>>');
    Costruttore.Aggiungi(CorpoFlusso('BT /F1 12 Tf 72 720 Td (Seconda pagina) Tj ET'));
    Costruttore.Aggiungi('<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman /Encoding /WinAnsiEncoding >>');
    Result := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
end;

function TTestPdfTimbroPagine.VerificaDuePagine(const Originale, Uscita: TBytes; const Opzioni: TPdfTimbroPagineOpzioni): TArray<string>;
var
  DocumentoOriginale: TPdfDocumento;
  Documento: TPdfDocumento;
  Radice: TPdfValore;
  Figli: TPdfValore;
  Pagina: TPdfValore;
  Contenuti: TPdfValore;
  Risorse: TPdfValore;
  Font: TPdfValore;
  FontTimbro: TPdfValore;
  Precedente: TPdfValore;
  PosizionePrecedente: Integer;
  Indice: Integer;
begin
  Assert.IsTrue(Length(Uscita) > Length(Originale), 'L''uscita non e'' piu'' lunga dell''originale');
  Assert.IsTrue(IniziaConByte(Uscita, Originale), 'L''uscita non comincia con i byte dell''originale');

  DocumentoOriginale := TPdfDocumento.Create(Originale, True);
  try
    PosizionePrecedente := DocumentoOriginale.PosizioneXref;
  finally
    DocumentoOriginale.Free;
  end;

  SetLength(Result, 2);
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Precedente := Documento.Trailer.Valore('Prev');
    Assert.IsNotNull(Precedente, 'Il nuovo trailer non ha /Prev');
    Assert.AreEqual(PosizionePrecedente, Precedente.ComeIntero, '/Prev non punta alla sezione xref precedente');

    Radice := Documento.Risolvi(Documento.Risolvi(Documento.Trailer.Valore('Root')).Valore('Pages'));
    Figli := Documento.Risolvi(Radice.Valore('Kids'));
    Assert.AreEqual(2, Figli.Conteggio, 'Le pagine non sono due');
    for Indice := 0 to 1 do
    begin
      Pagina := Documento.Risolvi(Figli.Elemento(Indice));
      Contenuti := Documento.Risolvi(Pagina.Valore('Contents'));
      Assert.IsTrue(Contenuti.Tipo = ptArray, '/Contents della pagina ' + IntToStr(Indice + 1) + ' non e'' un array');
      Assert.AreEqual(3, Contenuti.Conteggio, 'Flussi di /Contents inattesi nella pagina ' + IntToStr(Indice + 1));
      Assert.AreEqual('q'#10, TestoDaByte(Documento.DatiFlusso(Documento.Risolvi(Contenuti.Elemento(0)))), 'Il primo flusso non e'' "q"');
      Result[Indice] := TestoDaByte(Documento.DatiFlusso(Documento.Risolvi(Contenuti.Elemento(2))));
      Assert.IsTrue(Result[Indice].StartsWith(#10'Q'#10'q'#10), 'La dicitura non comincia con Q q');
      Assert.IsTrue(Result[Indice].Contains('/Artifact BMC'), 'La dicitura non e'' marcata come artefatto');
      Assert.IsTrue(Result[Indice].Contains('1 Tr'), 'La dicitura non e'' a solo contorno');
      Assert.IsTrue(Result[Indice].Contains('(' + Opzioni.Dicitura + ') Tj'), 'La dicitura non compare nel flusso della pagina ' + IntToStr(Indice + 1));

      Risorse := Documento.Risolvi(Pagina.Valore('Resources'));
      Font := Documento.Risolvi(Risorse.Valore('Font'));
      FontTimbro := Documento.Risolvi(Font.Valore('ZCampioneF1'));
      Assert.IsNotNull(FontTimbro, 'Il font della dicitura non e'' nelle risorse della pagina ' + IntToStr(Indice + 1));
      Assert.IsTrue(FontTimbro.Valore('BaseFont').EIlNome('Helvetica'), 'Il font della dicitura non e'' Helvetica');
      Assert.IsNotNull(Font.Valore('F1'), 'Il font originale della pagina e'' sparito');
    end;
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfTimbroPagine.VerificaErrore(const Origine: TBytes; const Opzioni: TPdfTimbroPagineOpzioni; const Frammento: string);
begin
  try
    TimbraTuttePagineInMemoria(Origine, Opzioni);
  except
    on Errore: EPdfTimbroPagine do
    begin
      Assert.IsTrue(Errore.Message.Contains(Frammento),
        Format('Messaggio di errore inatteso: "%s" (atteso che contenga "%s")', [Errore.Message, Frammento]));
      Exit;
    end;
  end;
  Assert.Fail('Nessuna eccezione EPdfTimbroPagine: attesa una che contenga "' + Frammento + '"');
end;

procedure TTestPdfTimbroPagine.DiciturasuTutteLePagine;
var
  Originale: TBytes;
  Uscita: TBytes;
  Opzioni: TPdfTimbroPagineOpzioni;
begin
  Originale := PdfDuePagine;
  Opzioni := TPdfTimbroPagineOpzioni.Predefinite;
  Uscita := TimbraTuttePagineInMemoria(Originale, Opzioni);
  VerificaDuePagine(Originale, Uscita, Opzioni);
end;

procedure TTestPdfTimbroPagine.RigaInferioreFacoltativa;
var
  Originale: TBytes;
  Uscita: TBytes;
  Opzioni: TPdfTimbroPagineOpzioni;
  Flussi: TArray<string>;
begin
  Originale := PdfDuePagine;
  Opzioni := TPdfTimbroPagineOpzioni.Predefinite;
  // Senza riga inferiore nel flusso non compare nessun riempimento rosso
  Flussi := VerificaDuePagine(Originale, TimbraTuttePagineInMemoria(Originale, Opzioni), Opzioni);
  Assert.IsFalse(Flussi[0].Contains('1 0 0 rg'), 'Senza riga inferiore compare un riempimento rosso');

  Opzioni.RigaInferiore := 'Riga di prova';
  Uscita := TimbraTuttePagineInMemoria(Originale, Opzioni);
  Flussi := VerificaDuePagine(Originale, Uscita, Opzioni);
  Assert.IsTrue(Flussi[0].Contains('(Riga di prova) Tj'), 'La riga inferiore non compare nella prima pagina');
  Assert.IsTrue(Flussi[1].Contains('(Riga di prova) Tj'), 'La riga inferiore non compare nella seconda pagina');
end;

procedure TTestPdfTimbroPagine.RotazioneNovanta;
var
  Originale: TBytes;
  Opzioni: TPdfTimbroPagineOpzioni;
  Flussi: TArray<string>;
begin
  // La seconda pagina ruotata di 90 gradi: la matrice porta la vista ruotata nello spazio della pagina
  Originale := PdfDuePagine('/Rotate 90 ');
  Opzioni := TPdfTimbroPagineOpzioni.Predefinite;
  Flussi := VerificaDuePagine(Originale, TimbraTuttePagineInMemoria(Originale, Opzioni), Opzioni);
  Assert.IsTrue(Flussi[0].Contains('1 0 0 1 0 0 cm'), 'Matrice attesa per la pagina non ruotata');
  Assert.IsTrue(Flussi[1].Contains('0 1 -1 0 595 0 cm'), 'Matrice attesa per la pagina ruotata di 90 gradi');
end;

procedure TTestPdfTimbroPagine.DueEsecuzioniStessiByte;
var
  Originale: TBytes;
  Opzioni: TPdfTimbroPagineOpzioni;
begin
  Originale := PdfDuePagine;
  Opzioni := TPdfTimbroPagineOpzioni.Predefinite;
  Assert.IsTrue(StessiByteDi(TimbraTuttePagineInMemoria(Originale, Opzioni), TimbraTuttePagineInMemoria(Originale, Opzioni)),
    'Due esecuzioni danno byte diversi');
end;

procedure TTestPdfTimbroPagine.DiciturConCaratteriSpeciali;
var
  Originale: TBytes;
  Opzioni: TPdfTimbroPagineOpzioni;
  Uscita: TBytes;
  Documento: TPdfDocumento;
  Radice: TPdfValore;
  Figli: TPdfValore;
  Pagina: TPdfValore;
  Contenuti: TPdfValore;
  Flusso: string;
begin
  // Parentesi e barra rovesciata si proteggono, la lettera accentata diventa il codice ottale WinAnsi
  Originale := PdfDuePagine;
  Opzioni := TPdfTimbroPagineOpzioni.Predefinite;
  Opzioni.Dicitura := 'PROVA (n. 1\2) perch' + #$E9;
  Uscita := TimbraTuttePagineInMemoria(Originale, Opzioni);
  Documento := TPdfDocumento.Create(Uscita, True);
  try
    Radice := Documento.Risolvi(Documento.Risolvi(Documento.Trailer.Valore('Root')).Valore('Pages'));
    Figli := Documento.Risolvi(Radice.Valore('Kids'));
    Pagina := Documento.Risolvi(Figli.Elemento(0));
    Contenuti := Documento.Risolvi(Pagina.Valore('Contents'));
    Flusso := TestoDaByte(Documento.DatiFlusso(Documento.Risolvi(Contenuti.Elemento(2))));
    Assert.IsTrue(Flusso.Contains('(PROVA \(n. 1\\2\) perch\351) Tj'), 'Dicitura non protetta come stringa PDF: ' + Flusso);
  finally
    Documento.Free;
  end;
end;

procedure TTestPdfTimbroPagine.ErroreDiciturVuota;
var
  Opzioni: TPdfTimbroPagineOpzioni;
begin
  Opzioni := TPdfTimbroPagineOpzioni.Predefinite;
  Opzioni.Dicitura := '   ';
  VerificaErrore(PdfDuePagine, Opzioni, 'dicitura');
end;

procedure TTestPdfTimbroPagine.ErroreOrigineVuota;
begin
  VerificaErrore(nil, TPdfTimbroPagineOpzioni.Predefinite, 'vuoto');
end;

procedure TTestPdfTimbroPagine.ErroreNonPdf;
begin
  VerificaErrore(ByteDaTesto('Questo non e'' un PDF, e'' solo testo di prova.'), TPdfTimbroPagineOpzioni.Predefinite, 'PDF non');
end;

procedure TTestPdfTimbroPagine.ErrorePaginaSenzaMediaBox;
var
  Costruttore: TCostruttorePdf;
  Originale: TBytes;
begin
  Costruttore := TCostruttorePdf.Create;
  try
    Costruttore.Aggiungi('<< /Type /Catalog /Pages 2 0 R >>');
    Costruttore.Aggiungi('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    Costruttore.Aggiungi('<< /Type /Page /Parent 2 0 R /Resources << >> /Contents 4 0 R >>');
    Costruttore.Aggiungi(CorpoFlusso('BT ET'));
    Originale := Costruttore.Genera;
  finally
    Costruttore.Free;
  end;
  VerificaErrore(Originale, TPdfTimbroPagineOpzioni.Predefinite, 'MediaBox');
end;

procedure TTestPdfTimbroPagine.LetturaConDevExpress;
var
  Flusso: TBytesStream;
  Documento: TdxPDFDocument;
  Testo: string;
begin
  Flusso := TBytesStream.Create(TimbraTuttePagineInMemoria(PdfDuePagine, TPdfTimbroPagineOpzioni.Predefinite));
  Documento := TdxPDFDocument.Create;
  try
    Documento.LoadFromStream(Flusso);
    Assert.AreEqual(2, Integer(Documento.PageCount), 'DevExpress non vede le due pagine timbrate');
    Testo := Documento.PageInfo[1].Text;
    Assert.IsTrue(Testo.Contains('Seconda pagina'), 'DevExpress non legge piu'' il contenuto originale: ' + Testo);
  finally
    Documento.Free;
    Flusso.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPdfTimbroPagine);

end.
