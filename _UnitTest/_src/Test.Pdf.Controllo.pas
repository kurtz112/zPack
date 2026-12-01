// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit Test.Pdf.Controllo;

// Prove del controllo di livello 1 dei PDF (Pdf.Controllo, specifica ZOFF-CTL).
// I PDF validi si costruiscono qui in memoria, con una tabella dei riferimenti
// corretta e un testo noto per pagina. Il caso del documento firmato usa un
// PDF firmato vero trovato in D:\AI\SRC (sola lettura): se il file non c'e'
// la prova si dichiara non eseguita con Assert.Pass e un messaggio, non si
// finge superata.

interface

uses
  System.SysUtils,
  System.Classes,
  DUnitX.TestFramework,
  Pdf.Controllo;

type
  [TestFixture]
  TTestPdfControllo = class
  public
    [Test]
    procedure FileValido;
    [Test]
    procedure PagineMultiple;
    [Test]
    procedure PagineAtteseUguali;
    [Test]
    procedure PagineAtteseDiverse;
    [Test]
    procedure ImprontaStabile;
    [Test]
    procedure ImprontaCambiaConIlContenuto;
    [Test]
    procedure ImprontaNota;
    [Test]
    procedure FileVuoto;
    [Test]
    procedure FileTroncato;
    [Test]
    procedure FileNonPdf;
    [Test]
    procedure FileInesistente;
    [Test]
    procedure TestoEstrattoPerPagina;
    [Test]
    procedure TestoNonRichiestoNonSiEstrae;
    [Test]
    procedure TestoContieneIgnoraMaiuscoleESpazi;
    [Test]
    procedure TestoContieneSenzaEstrazione;
    [Test]
    procedure NonFirmatoSenzaFirme;
    [Test]
    procedure FlussoEFileDannoLoStessoEsito;
    [Test]
    procedure FlussoRestituitoAllaPosizioneIniziale;
    [Test]
    procedure PiuControlliDiSeguito;
    [Test]
    procedure PdfRealeNonFirmato;
    [Test]
    procedure PdfRealeFirmato;
  end;

implementation

uses
  System.IOUtils,
  System.Hash,
  System.Generics.Collections;

const
  // PDF reali in sola lettura (D:\AI\SRC)
  PdfRealeNonFirmatoFile = 'D:\AI\SRC\PDF\COM_0003037427.PDF';
  PdfRealeFirmatoFile = 'D:\AI\SRC\PDF\word\16020\0000016020.PDF';

function TestoInByte(const Testo: string): TBytes;
var
  Indice: Integer;
begin
  SetLength(Result, Length(Testo));
  for Indice := 1 to Length(Testo) do
    Result[Indice - 1] := Byte(Ord(Testo[Indice]));
end;

// PDF con una pagina per ogni testo indicato, tabella dei riferimenti classica
function PdfConTesti(const TestiPagine: array of string): TBytes;
var
  Oggetti: TList<string>;
  Pagina: Integer;
  Contenuto: string;
  Testo: string;
  Offset: TArray<Integer>;
  Indice: Integer;
  PosizioneXref: Integer;
  Figli: string;
  NumeroFont: Integer;
begin
  Oggetti := TList<string>.Create;
  try
    // Numerazione: 1 catalogo, 2 pagine, 3 font, poi per ogni pagina oggetto pagina e flusso
    NumeroFont := 3;
    Figli := '';
    for Pagina := 0 to High(TestiPagine) do
      Figli := Figli + IntToStr(4 + Pagina * 2) + ' 0 R ';
    Oggetti.Add('<< /Type /Catalog /Pages 2 0 R >>');
    Oggetti.Add('<< /Type /Pages /Kids [' + Figli + '] /Count ' + IntToStr(Length(TestiPagine)) + ' >>');
    Oggetti.Add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
    for Pagina := 0 to High(TestiPagine) do
    begin
      Oggetti.Add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 ' +
        IntToStr(NumeroFont) + ' 0 R >> >> /Contents ' + IntToStr(5 + Pagina * 2) + ' 0 R >>');
      Contenuto := 'BT /F1 14 Tf 72 720 Td (' + TestiPagine[Pagina] + ') Tj ET';
      Oggetti.Add('<< /Length ' + IntToStr(Length(Contenuto)) + ' >>'#10'stream'#10 + Contenuto + #10'endstream');
    end;

    Testo := '%PDF-1.4'#10;
    SetLength(Offset, Oggetti.Count);
    for Indice := 0 to Oggetti.Count - 1 do
    begin
      Offset[Indice] := Length(Testo);
      Testo := Testo + IntToStr(Indice + 1) + ' 0 obj'#10 + Oggetti[Indice] + #10'endobj'#10;
    end;
    PosizioneXref := Length(Testo);
    Testo := Testo + 'xref'#10'0 ' + IntToStr(Oggetti.Count + 1) + #10'0000000000 65535 f'#13#10;
    for Indice := 0 to Oggetti.Count - 1 do
      Testo := Testo + Format('%.10d 00000 n'#13#10, [Offset[Indice]]);
    Testo := Testo + 'trailer'#10'<< /Size ' + IntToStr(Oggetti.Count + 1) + ' /Root 1 0 R >>'#10 +
      'startxref'#10 + IntToStr(PosizioneXref) + #10'%%EOF'#10;
    Result := TestoInByte(Testo);
  finally
    Oggetti.Free;
  end;
end;

function PdfUnaPagina: TBytes;
begin
  Result := PdfConTesti(['Protocollo 1234/2026 Rossi Mario']);
end;

function FileTemporaneo(const Dati: TBytes): string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'zPackTests-controllo-' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '') + '.pdf');
  TFile.WriteAllBytes(Result, Dati);
end;

procedure TTestPdfControllo.FileValido;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfUnaPagina, TPdfControlloOpzioni.Predefinite);
  Assert.IsTrue(Esito.Apribile, 'Il PDF valido non si apre: ' + Esito.MessaggioErrore);
  Assert.AreEqual('', Esito.MessaggioErrore);
  Assert.AreEqual(1, Esito.NumeroPagine);
  Assert.IsTrue(Esito.Valido);
  Assert.IsTrue(Esito.PagineCorrispondono, 'Senza confronto richiesto le pagine corrispondono sempre');
  Assert.IsFalse(Esito.PagineAttesePresenti);
  Assert.AreEqual(Int64(Length(PdfUnaPagina)), Esito.DimensioneByte);
  Assert.AreEqual(64, Length(Esito.ImprontaSha256));
  Assert.IsFalse(Esito.TestoEstratto, 'Il testo non era stato richiesto');
end;

procedure TTestPdfControllo.PagineMultiple;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfConTesti(['Uno', 'Due', 'Tre']), TPdfControlloOpzioni.Predefinite);
  Assert.IsTrue(Esito.Apribile, Esito.MessaggioErrore);
  Assert.AreEqual(3, Esito.NumeroPagine);
end;

procedure TTestPdfControllo.PagineAtteseUguali;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfConTesti(['Uno', 'Due']), TPdfControlloOpzioni.ConPagineAttese(2));
  Assert.IsTrue(Esito.PagineAttesePresenti);
  Assert.AreEqual(2, Esito.PagineAttese);
  Assert.IsTrue(Esito.PagineCorrispondono);
  Assert.IsTrue(Esito.Valido);
  Assert.AreEqual('', Esito.MessaggioErrore);
end;

procedure TTestPdfControllo.PagineAtteseDiverse;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfConTesti(['Uno', 'Due']), TPdfControlloOpzioni.ConPagineAttese(3));
  Assert.IsTrue(Esito.Apribile, 'Il file e'' apribile anche se le pagine non corrispondono');
  Assert.AreEqual(2, Esito.NumeroPagine);
  Assert.IsFalse(Esito.PagineCorrispondono);
  Assert.IsFalse(Esito.Valido);
  Assert.IsTrue(Esito.MessaggioErrore.Contains('trovate 2'), 'Messaggio: ' + Esito.MessaggioErrore);
  Assert.IsTrue(Esito.MessaggioErrore.Contains('attese 3'), 'Messaggio: ' + Esito.MessaggioErrore);
end;

procedure TTestPdfControllo.ImprontaStabile;
var
  Primo, Secondo: TPdfControlloEsito;
begin
  Primo := ControllaPdfInMemoria(PdfUnaPagina, TPdfControlloOpzioni.Predefinite);
  Secondo := ControllaPdfInMemoria(PdfUnaPagina, TPdfControlloOpzioni.Predefinite);
  Assert.AreEqual(Primo.ImprontaSha256, Secondo.ImprontaSha256, 'Stessi byte, impronta diversa');
  Assert.AreEqual(ImprontaSha256Pdf(PdfUnaPagina), Primo.ImprontaSha256);
end;

procedure TTestPdfControllo.ImprontaCambiaConIlContenuto;
var
  Primo, Secondo: TPdfControlloEsito;
begin
  Primo := ControllaPdfInMemoria(PdfConTesti(['Uno']), TPdfControlloOpzioni.Predefinite);
  Secondo := ControllaPdfInMemoria(PdfConTesti(['Due']), TPdfControlloOpzioni.Predefinite);
  Assert.AreNotEqual(Primo.ImprontaSha256, Secondo.ImprontaSha256);
end;

procedure TTestPdfControllo.ImprontaNota;
begin
  // Vettori ufficiali SHA-256 (FIPS 180-4): "abc" e messaggio vuoto
  Assert.AreEqual('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    ImprontaSha256Pdf(TEncoding.ASCII.GetBytes('abc')));
  Assert.AreEqual('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    ImprontaSha256Pdf(TBytes.Create()));
end;

procedure TTestPdfControllo.FileVuoto;
var
  Esito: TPdfControlloEsito;
  NomeFile: string;
begin
  Esito := ControllaPdfInMemoria(TBytes.Create(), TPdfControlloOpzioni.Predefinite);
  Assert.IsFalse(Esito.Apribile);
  Assert.IsFalse(Esito.Valido);
  Assert.AreEqual('File vuoto', Esito.MessaggioErrore);
  Assert.AreEqual(Int64(0), Esito.DimensioneByte);
  Assert.AreEqual(0, Esito.NumeroPagine);
  // Anche il file su disco
  NomeFile := FileTemporaneo(TBytes.Create());
  try
    Esito := ControllaPdf(NomeFile);
    Assert.IsFalse(Esito.Apribile);
    Assert.AreEqual('File vuoto', Esito.MessaggioErrore);
  finally
    TFile.Delete(NomeFile);
  end;
end;

procedure TTestPdfControllo.FileTroncato;
var
  Completo: TBytes;
  Esito: TPdfControlloEsito;
begin
  // Un PDF tagliato a un terzo: senza trailer ne' startxref
  Completo := PdfConTesti(['Uno', 'Due', 'Tre']);
  Esito := ControllaPdfInMemoria(Copy(Completo, 0, Length(Completo) div 3), TPdfControlloOpzioni.ConPagineAttese(3));
  // Il controllo non deve sollevare eccezioni e deve dare comunque l'impronta.
  // Per DevExpress il file e' apribile solo se riesce a recuperare tutte le pagine attese:
  // in ogni caso un file tagliato non puo' risultare valido per tre pagine.
  Assert.AreEqual(64, Length(Esito.ImprontaSha256));
  Assert.IsFalse(Esito.Valido, 'Un PDF troncato non deve risultare valido: ' + Esito.Descrizione);
end;

procedure TTestPdfControllo.FileNonPdf;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(TEncoding.ASCII.GetBytes('Questo non e'' un PDF, e'' solo testo.'), TPdfControlloOpzioni.Predefinite);
  Assert.IsFalse(Esito.Apribile);
  Assert.IsFalse(Esito.MessaggioErrore.IsEmpty, 'Manca il messaggio d''errore');
  Assert.AreEqual(64, Length(Esito.ImprontaSha256));
end;

procedure TTestPdfControllo.FileInesistente;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdf('D:\AI\SandBox\file-che-non-esiste-' + TGUID.NewGuid.ToString + '.pdf');
  Assert.IsFalse(Esito.Apribile);
  Assert.IsTrue(Esito.MessaggioErrore.StartsWith('File non trovato'), Esito.MessaggioErrore);
  Assert.AreEqual('', Esito.ImprontaSha256);
end;

procedure TTestPdfControllo.TestoEstrattoPerPagina;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfConTesti(['Protocollo 1234/2026 Rossi Mario', 'Seconda pagina Bianchi']),
    TPdfControlloOpzioni.ConPagineAttese(2, True));
  Assert.IsTrue(Esito.Apribile, Esito.MessaggioErrore);
  Assert.IsTrue(Esito.TestoEstratto, 'Testo non estratto: ' + Esito.MessaggioTesto);
  Assert.IsTrue(Esito.Testo.Contains('Protocollo 1234/2026'), 'Testo: ' + Esito.Testo);
  Assert.IsTrue(Esito.Testo.Contains('Bianchi'), 'Testo: ' + Esito.Testo);
  Assert.IsTrue(Esito.TestoContiene('1234/2026 Rossi Mario'));
  Assert.IsFalse(Esito.TestoContiene('Verdi'));
end;

procedure TTestPdfControllo.TestoNonRichiestoNonSiEstrae;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfUnaPagina, TPdfControlloOpzioni.Predefinite);
  Assert.IsFalse(Esito.TestoEstratto);
  Assert.AreEqual('', Esito.Testo);
end;

procedure TTestPdfControllo.TestoContieneIgnoraMaiuscoleESpazi;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfUnaPagina, TPdfControlloOpzioni.ConPagineAttese(1, True));
  Assert.IsTrue(Esito.TestoEstratto, Esito.MessaggioTesto);
  Assert.IsFalse(Esito.TestoContiene('ROSSI MARIO'), 'Con le maiuscole non deve trovare');
  Assert.IsTrue(Esito.TestoContiene('ROSSI MARIO', True), 'Ignorando le maiuscole deve trovare');
  Assert.IsTrue(Esito.TestoContiene('Rossi'#13#10'   Mario'), 'Spazi e a capo valgono uno spazio');
end;

procedure TTestPdfControllo.TestoContieneSenzaEstrazione;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfUnaPagina, TPdfControlloOpzioni.Predefinite);
  Assert.IsFalse(Esito.TestoContiene('Rossi'), 'Senza testo estratto non si puo'' dire che lo contiene');
end;

procedure TTestPdfControllo.NonFirmatoSenzaFirme;
var
  Esito: TPdfControlloEsito;
begin
  Esito := ControllaPdfInMemoria(PdfUnaPagina, TPdfControlloOpzioni.Predefinite);
  Assert.IsFalse(Esito.Firmato);
  Assert.AreEqual(0, Esito.NumeroFirme);
  Assert.AreEqual('', Esito.MessaggioFirma);
end;

procedure TTestPdfControllo.FlussoEFileDannoLoStessoEsito;
var
  Dati: TBytes;
  Flusso: TBytesStream;
  NomeFile: string;
  DaFlusso, DaFile, DaMemoria: TPdfControlloEsito;
  Opzioni: TPdfControlloOpzioni;
begin
  Dati := PdfConTesti(['Uno', 'Due']);
  Opzioni := TPdfControlloOpzioni.ConPagineAttese(2, True);
  NomeFile := FileTemporaneo(Dati);
  Flusso := TBytesStream.Create(Dati);
  try
    DaFile := ControllaPdf(NomeFile, Opzioni);
    DaFlusso := ControllaPdf(Flusso, Opzioni);
    DaMemoria := ControllaPdfInMemoria(Dati, Opzioni);
  finally
    Flusso.Free;
    TFile.Delete(NomeFile);
  end;
  Assert.AreEqual(DaMemoria.ImprontaSha256, DaFile.ImprontaSha256);
  Assert.AreEqual(DaMemoria.ImprontaSha256, DaFlusso.ImprontaSha256);
  Assert.AreEqual(DaMemoria.NumeroPagine, DaFile.NumeroPagine);
  Assert.AreEqual(DaMemoria.NumeroPagine, DaFlusso.NumeroPagine);
  Assert.AreEqual(DaMemoria.Testo, DaFile.Testo);
  Assert.AreEqual(DaMemoria.Testo, DaFlusso.Testo);
end;

procedure TTestPdfControllo.FlussoRestituitoAllaPosizioneIniziale;
var
  Flusso: TBytesStream;
  Esito: TPdfControlloEsito;
begin
  Flusso := TBytesStream.Create(PdfUnaPagina);
  try
    // Il controllo legge sempre dalla posizione 0 e rimette la posizione dov'era
    Flusso.Position := 10;
    Esito := ControllaPdf(Flusso, TPdfControlloOpzioni.Predefinite);
    Assert.IsTrue(Esito.Apribile, Esito.MessaggioErrore);
    Assert.AreEqual(Int64(10), Flusso.Position);
  finally
    Flusso.Free;
  end;
end;

procedure TTestPdfControllo.PiuControlliDiSeguito;
var
  Indice: Integer;
  Esito: TPdfControlloEsito;
begin
  // Un file rotto in mezzo non deve compromettere i controlli successivi
  // (ogni controllo usa un documento DevExpress nuovo)
  for Indice := 1 to 5 do
  begin
    Esito := ControllaPdfInMemoria(PdfConTesti(['Pagina ' + IntToStr(Indice)]), TPdfControlloOpzioni.ConPagineAttese(1, True));
    Assert.IsTrue(Esito.Valido, Esito.Descrizione);
    Assert.IsTrue(Esito.TestoContiene('Pagina ' + IntToStr(Indice)), Esito.Testo);
    Esito := ControllaPdfInMemoria(TEncoding.ASCII.GetBytes('rotto ' + IntToStr(Indice)), TPdfControlloOpzioni.Predefinite);
    Assert.IsFalse(Esito.Apribile);
  end;
end;

procedure TTestPdfControllo.PdfRealeNonFirmato;
var
  Esito: TPdfControlloEsito;
begin
  if not TFile.Exists(PdfRealeNonFirmatoFile) then
  begin
    Assert.Pass('NON ESEGUITA: manca ' + PdfRealeNonFirmatoFile);
    Exit;
  end;
  Esito := ControllaPdf(PdfRealeNonFirmatoFile, TPdfControlloOpzioni.ConPagineAttese(1, True));
  Assert.IsTrue(Esito.Apribile, Esito.MessaggioErrore);
  Assert.IsTrue(Esito.NumeroPagine >= 1);
  Assert.IsFalse(Esito.Firmato, 'Il file reale non firmato risulta firmato');
  Assert.AreEqual(ImprontaSha256Pdf(PdfRealeNonFirmatoFile), Esito.ImprontaSha256);
end;

procedure TTestPdfControllo.PdfRealeFirmato;
var
  Esito: TPdfControlloEsito;
begin
  if not TFile.Exists(PdfRealeFirmatoFile) then
  begin
    Assert.Pass('NON ESEGUITA: manca ' + PdfRealeFirmatoFile);
    Exit;
  end;
  Esito := ControllaPdf(PdfRealeFirmatoFile, TPdfControlloOpzioni.Predefinite);
  Assert.IsTrue(Esito.Apribile, Esito.MessaggioErrore);
  Assert.IsTrue(Esito.Firmato, 'Il file reale firmato (/ByteRange, adbe.pkcs7.detached) non risulta firmato: ' + Esito.MessaggioFirma);
  Assert.IsTrue(Esito.NumeroFirme >= 1);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPdfControllo);

end.
