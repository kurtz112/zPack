// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------
unit Test.zOffice.FastReport.TestoRicco;

// Prove del testo ricco di FastReport senza finestra (zOffice.FastReport.TestoRicco).
//
// La prova vera e' il confronto con l'originale: per gli stessi RTF, l'oggetto di FastReport con
// finestra (frxRich.TfrxRichView) e quello senza finestra devono dare la stessa altezza, gli stessi
// pixel disegnati e la stessa divisione fra pagine. I testi imitano i costrutti trovati nei testi
// reali dei clienti (titoli centrati in un testo giustificato, dimensioni miste, elenchi puntati con
// rientro sporgente, interlinea, caratteri accentati).
//
// Le prove di attivazione controllano la sostituzione della registrazione: dopo l'attivazione un
// report creato col nome TfrxRichView usa la classe nuova, anche ricaricato da flusso e con uno
// script che dichiara un parametro TfrxRichView; dopo la disattivazione torna l'originale.

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Graphics,
  DUnitX.TestFramework,
  frxClass,
  frxRich,
  zOffice.FastReport.TestoRicco;

type
  // I due oggetti a confronto: stesso nome di classe, unit diverse
  TRichOriginale = frxRich.TfrxRichView;
  TRichNuovo = zOffice.FastReport.TestoRicco.TfrxRichView;

  [TestFixture]
  TTestTestoRiccoSenzaFinestra = class
  private
    function Flusso(const Rtf: string): TStream;
    procedure CaricaEntrambi(const Rtf: string; Larghezza: Extended; Originale: TRichOriginale; Nuovo: TRichNuovo);
    function Disegna(Oggetto: TfrxView; Scala: Integer): TBitmap;
    function PixelDiversi(Primo, Secondo: TBitmap): Integer;
    procedure ConfrontaResa(const Rtf: string; Larghezza: Extended);
  public
    [TearDown]
    procedure Pulisci;
    [Test]
    procedure TestoSempliceUgualeAllOriginale;
    [Test]
    procedure TestoFormattatoUgualeAllOriginale;
    [Test]
    procedure TestoVuotoAltezzaZero;
    [Test]
    procedure DivisioneFraPagineUgualeAllOriginale;
    [Test]
    procedure TestoSalvatoERicaricato;
    [Test]
    procedure AttivazioneSostituisceLaClasse;
    [Test]
    procedure DisattivazioneRimetteLOriginale;
    [Test]
    procedure ReportConScriptUsaLaClasseNuova;
  end;

implementation

uses
  System.Types,
  System.Math,
  fs_iinterpreter;

const
  // Testo semplice in Arial 10
  RtfSemplice = '{\rtf1\ansi\deff0{\fonttbl{\f0\fswiss Arial;}}\f0\fs20 Testo semplice di prova del rich text senza finestra.\par}';

  // Costrutti dei testi veri: titolo centrato in grassetto a 11 punti, corpo giustificato a 9,
  // accentate (\'e8 = è), elenco puntato con rientro sporgente, interlinea e spazio dopo
  RtfFormattato =
    '{\rtf1\ansi\ansicpg1252\deff0{\fonttbl{\f0\fswiss\fcharset0 Tahoma;}{\f1\fnil\fcharset2 Symbol;}}' +
    '\viewkind4\uc1\pard\qc\b\f0\fs22 COMUNICA\b0\par' +
    '\pard\qj\fs18 che a seguito delle verifiche effettuate sulla posizione tributaria risulta un importo ' +
    'non versato. L''importo dovuto \''e8 indicato nel prospetto allegato e va versato entro sessanta giorni ' +
    'dalla notifica del presente avviso, secondo le modalit\''e0 descritte di seguito.\par' +
    '\pard{\pntext\f1\''B7\tab}{\*\pn\pnlvlblt\pnf1\pnindent0{\pntxtb\''B7}}\fi-360\li709 ' +
    'pagamento con modello F24 presso banche, uffici postali o con i servizi telematici;\par' +
    '{\pntext\f1\''B7\tab}pagamento con avviso PagoPA presso gli sportelli abilitati.\par' +
    '\pard\sl276\slmult1\sa160\qc\b\fs20 INVITA\b0\par' +
    '\pard\qj\fs16 a contattare l''ufficio tributi per ogni chiarimento.\par}';

function RtfLungo: string;
var
  Indice: Integer;
begin
  Result := '{\rtf1\ansi\ansicpg1252\deff0{\fonttbl{\f0\fswiss\fcharset0 Arial;}}\f0\fs18\pard\qj ';
  for Indice := 1 to 30 do
    Result := Result + 'Paragrafo numero ' + Indice.ToString + ' di un testo lungo che deve dividersi fra piu'' pagine ' +
      'quando la banda ha la divisione permessa: la parte che non sta si sposta nella pagina successiva.\par ';
  Result := Result + '}';
end;

{ TTestTestoRiccoSenzaFinestra }

procedure TTestTestoRiccoSenzaFinestra.Pulisci;
begin
  // Nessuna prova deve lasciare il processo con la registrazione cambiata
  DisattivaTestoRiccoSenzaFinestra;
end;

// RTF come byte ANSI, come arriva da un campo del database (TStringStream di FastReport)
function TTestTestoRiccoSenzaFinestra.Flusso(const Rtf: string): TStream;
begin
  Result := TStringStream.Create(Rtf, TEncoding.ANSI);
  Result.Position := 0;
end;

procedure TTestTestoRiccoSenzaFinestra.CaricaEntrambi(const Rtf: string; Larghezza: Extended; Originale: TRichOriginale; Nuovo: TRichNuovo);
var
  Dati: TStream;
begin
  Originale.Width := Larghezza;
  Nuovo.Width := Larghezza;
  Dati := Flusso(Rtf);
  try
    Originale.RichEdit.Lines.LoadFromStream(Dati);
    Dati.Position := 0;
    Nuovo.CaricaTesto(Dati);
  finally
    Dati.Free;
  end;
end;

// Disegno dell'oggetto su una bitmap bianca, ingrandito di Scala (come l'esportazione a piu' dpi)
function TTestTestoRiccoSenzaFinestra.Disegna(Oggetto: TfrxView; Scala: Integer): TBitmap;
begin
  Result := TBitmap.Create;
  Result.PixelFormat := pf32bit;
  Result.SetSize(Ceil(Oggetto.Width * Scala) + 2, Ceil(Oggetto.Height * Scala) + 2);
  Result.Canvas.Brush.Color := clWhite;
  Result.Canvas.FillRect(Rect(0, 0, Result.Width, Result.Height));
  Oggetto.Draw(Result.Canvas, Scala, Scala, 0, 0);
end;

function TTestTestoRiccoSenzaFinestra.PixelDiversi(Primo, Secondo: TBitmap): Integer;
var
  Riga, Colonna: Integer;
  RigaPrimo, RigaSecondo: PCardinal;
begin
  Result := 0;
  Assert.AreEqual(Primo.Width, Secondo.Width, 'larghezza delle immagini');
  Assert.AreEqual(Primo.Height, Secondo.Height, 'altezza delle immagini');
  for Riga := 0 to Primo.Height - 1 do
  begin
    RigaPrimo := Primo.ScanLine[Riga];
    RigaSecondo := Secondo.ScanLine[Riga];
    for Colonna := 0 to Primo.Width - 1 do
    begin
      if RigaPrimo^ <> RigaSecondo^ then
        Inc(Result);
      Inc(RigaPrimo);
      Inc(RigaSecondo);
    end;
  end;
end;

// Altezza calcolata uguale e disegno uguale al pixel, a 3 volte la dimensione (288 dpi)
procedure TTestTestoRiccoSenzaFinestra.ConfrontaResa(const Rtf: string; Larghezza: Extended);
var
  Originale: TRichOriginale;
  Nuovo: TRichNuovo;
  ImmagineOriginale, ImmagineNuova: TBitmap;
  AltezzaOriginale, AltezzaNuova: Extended;
begin
  Originale := TRichOriginale.Create(nil);
  Nuovo := TRichNuovo.Create(nil);
  try
    CaricaEntrambi(Rtf, Larghezza, Originale, Nuovo);
    AltezzaOriginale := Originale.CalcHeight;
    AltezzaNuova := Nuovo.CalcHeight;
    Assert.AreEqual(AltezzaOriginale, AltezzaNuova, 0.0001, 'altezza calcolata');
    Assert.IsTrue(AltezzaNuova > 0, 'il testo deve avere un''altezza');

    Originale.Height := AltezzaOriginale;
    Nuovo.Height := AltezzaNuova;
    ImmagineOriginale := Disegna(Originale, 3);
    ImmagineNuova := Disegna(Nuovo, 3);
    try
      Assert.AreEqual(0, PixelDiversi(ImmagineOriginale, ImmagineNuova), 'pixel diversi fra originale e senza finestra');
    finally
      ImmagineOriginale.Free;
      ImmagineNuova.Free;
    end;
  finally
    Originale.Free;
    Nuovo.Free;
  end;
end;

procedure TTestTestoRiccoSenzaFinestra.TestoSempliceUgualeAllOriginale;
begin
  ConfrontaResa(RtfSemplice, 300);
end;

procedure TTestTestoRiccoSenzaFinestra.TestoFormattatoUgualeAllOriginale;
begin
  // larghezza del corpo della lettera nei modelli WT (TestoVariabileRTF_Testo, 718 pixel)
  ConfrontaResa(RtfFormattato, 718.1107);
  // larghezza stretta: molti piu' a capo
  ConfrontaResa(RtfFormattato, 305.108);
end;

procedure TTestTestoRiccoSenzaFinestra.TestoVuotoAltezzaZero;
var
  Nuovo: TRichNuovo;
begin
  Nuovo := TRichNuovo.Create(nil);
  try
    Nuovo.Width := 300;
    Assert.AreEqual(0.0, Nuovo.CalcHeight, 0.0001);
  finally
    Nuovo.Free;
  end;
end;

// Divisione fra pagine (DrawPart): con la stessa altezza disponibile le due classi devono restituire
// gli stessi valori e lasciare lo stesso testo per la parte successiva, fino alla fine del testo
procedure TTestTestoRiccoSenzaFinestra.DivisioneFraPagineUgualeAllOriginale;
var
  Originale: TRichOriginale;
  Nuovo: TRichNuovo;
  Giro: Integer;
  ResiduoOriginale, ResiduoNuovo: Extended;
  AltroOriginale, AltroNuovo: Boolean;
begin
  Originale := TRichOriginale.Create(nil);
  Nuovo := TRichNuovo.Create(nil);
  try
    CaricaEntrambi(RtfLungo, 718.1107, Originale, Nuovo);
    Originale.StretchMode := smActualHeight;
    Nuovo.StretchMode := smActualHeight;
    Originale.FSaveHeight := Originale.CalcHeight;
    Nuovo.FSaveHeight := Nuovo.CalcHeight;
    Assert.AreEqual(Originale.FSaveHeight, Nuovo.FSaveHeight, 0.0001, 'altezza intera');
    // spazio di circa un terzo di pagina per parte: il testo si divide in piu' parti
    Originale.Height := 300;
    Nuovo.Height := 300;
    Originale.InitPart;
    Nuovo.InitPart;
    Giro := 0;
    repeat
      Inc(Giro);
      ResiduoOriginale := Originale.DrawPart;
      ResiduoNuovo := Nuovo.DrawPart;
      Assert.AreEqual(ResiduoOriginale, ResiduoNuovo, 0.0001, 'spazio restante alla parte ' + Giro.ToString);
      Assert.AreEqual(Originale.RichEdit.GetTextLen, Nuovo.Motore.LunghezzaTesto, 'testo della parte ' + Giro.ToString);
      AltroOriginale := Originale.HasNextDataPart(0);
      AltroNuovo := Nuovo.HasNextDataPart(0);
      Assert.AreEqual(AltroOriginale, AltroNuovo, 'altra parte dopo la ' + Giro.ToString);
      // come fa il motore dopo una parte disegnata (frxEngine.pas, "decrease the remained height"):
      // senza questa riduzione HasNextDataPart resta vero e la divisione non finisce mai
      Originale.FSaveHeight := Originale.FSaveHeight - Originale.Height + ResiduoOriginale;
      Nuovo.FSaveHeight := Nuovo.FSaveHeight - Nuovo.Height + ResiduoNuovo;
    until (not AltroNuovo) or (Giro >= 40);
    Assert.IsTrue(Giro > 1, 'il testo lungo deve dividersi in piu'' parti');
    Assert.IsFalse(AltroNuovo, 'la divisione deve finire');
  finally
    Originale.Free;
    Nuovo.Free;
  end;
end;

// BeforePrint e AfterPrint salvano e rimettono il testo: dopo il giro deve essere identico
procedure TTestTestoRiccoSenzaFinestra.TestoSalvatoERicaricato;
var
  Nuovo: TRichNuovo;
  Dati: TStream;
  Prima, Dopo: Extended;
begin
  Nuovo := TRichNuovo.Create(nil);
  try
    Nuovo.Width := 718.1107;
    Dati := Flusso(RtfFormattato);
    try
      Nuovo.CaricaTesto(Dati);
    finally
      Dati.Free;
    end;
    Prima := Nuovo.CalcHeight;
    Nuovo.BeforePrint;
    Nuovo.Motore.ImpostaSelezione(0, -1);
    Nuovo.Motore.SostituisciSelezione('');
    Assert.AreEqual(0, Nuovo.Motore.LunghezzaTesto, 'testo cancellato');
    Nuovo.AfterPrint;
    Dopo := Nuovo.CalcHeight;
    Assert.AreEqual(Prima, Dopo, 0.0001, 'altezza dopo il ripristino');
  finally
    Nuovo.Free;
  end;
end;

procedure TTestTestoRiccoSenzaFinestra.AttivazioneSostituisceLaClasse;
var
  Classe: TPersistentClass;
  Indice: Integer;
  ModuloOriginalePresente: Boolean;
begin
  Assert.AreEqual(TPersistentClass(TRichOriginale), GetClass('TfrxRichView'), 'prima dell''attivazione');
  AttivaTestoRiccoSenzaFinestra;
  Assert.IsTrue(TestoRiccoSenzaFinestraAttivo);
  Classe := GetClass('TfrxRichView');
  Assert.AreEqual(TPersistentClass(TRichNuovo), Classe, 'dopo l''attivazione');
  ModuloOriginalePresente := False;
  for Indice := 0 to fsRTTIModules.Count - 1 do
    if SameText(TClass(fsRTTIModules[Indice]).UnitName, 'frxRichRTTI') then
      ModuloOriginalePresente := True;
  Assert.IsFalse(ModuloOriginalePresente, 'modulo RTTI di frxRichRTTI tolto');
  // Seconda attivazione: nessun effetto, nessun errore
  AttivaTestoRiccoSenzaFinestra;
  Assert.AreEqual(TPersistentClass(TRichNuovo), GetClass('TfrxRichView'));
end;

procedure TTestTestoRiccoSenzaFinestra.DisattivazioneRimetteLOriginale;
begin
  AttivaTestoRiccoSenzaFinestra;
  DisattivaTestoRiccoSenzaFinestra;
  Assert.IsFalse(TestoRiccoSenzaFinestraAttivo);
  Assert.AreEqual(TPersistentClass(TRichOriginale), GetClass('TfrxRichView'));
end;

// Report costruito col nome della classe, salvato e ricaricato, con uno script che dichiara un
// parametro TfrxRichView (come InitLoghi e PosizioniCartaIntestata dei modelli WT): la
// preparazione deve riuscire e l'oggetto ricaricato deve essere della classe nuova
procedure TTestTestoRiccoSenzaFinestra.ReportConScriptUsaLaClasseNuova;
var
  Report: TfrxReport;
  Pagina: TfrxReportPage;
  Banda: TfrxReportTitle;
  Oggetto: TfrxView;
  Dati: TMemoryStream;
  Testo: TStream;
begin
  AttivaTestoRiccoSenzaFinestra;
  Report := TfrxReport.Create(nil);
  Dati := TMemoryStream.Create;
  try
    Report.EngineOptions.SilentMode := True;
    Report.ShowProgress := False;
    Pagina := TfrxReportPage.Create(Report);
    Pagina.CreateUniqueName;
    Pagina.SetDefaults;
    Banda := TfrxReportTitle.Create(Pagina);
    Banda.CreateUniqueName;
    Banda.Height := 200;
    Oggetto := TfrxView(TfrxComponentClass(GetClass('TfrxRichView')).Create(Banda));
    Oggetto.Name := 'TestoProva';
    Oggetto.SetBounds(10, 10, 400, 60);
    Assert.IsTrue(Oggetto is TRichNuovo, 'oggetto creato col nome registrato');
    Testo := Flusso(RtfFormattato);
    try
      TRichNuovo(Oggetto).CaricaTesto(Testo);
    finally
      Testo.Free;
    end;
    Report.ScriptText.Text :=
      'procedure Prepara(T: TfrxRichView);' + sLineBreak +
      'begin' + sLineBreak +
      '  T.GapX := 2;' + sLineBreak +
      'end;' + sLineBreak +
      'begin' + sLineBreak +
      '  Prepara(TestoProva);' + sLineBreak +
      'end.';

    Report.SaveToStream(Dati);
    Report.Clear;
    Dati.Position := 0;
    Report.LoadFromStream(Dati);
    Oggetto := TfrxView(Report.FindObject('TestoProva'));
    Assert.IsNotNull(Oggetto, 'oggetto ricaricato');
    Assert.IsTrue(Oggetto is TRichNuovo, 'oggetto ricaricato della classe nuova: ' + Oggetto.ClassType.UnitName);
    Assert.IsTrue(TRichNuovo(Oggetto).Motore.LunghezzaTesto > 0, 'testo fisso ricaricato dalla proprieta'' RichEdit');

    Assert.IsTrue(Report.PrepareReport(True), 'preparazione del report con lo script');
    Assert.AreEqual(1, Report.PreviewPages.Count, 'pagine preparate');
  finally
    Dati.Free;
    Report.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTestoRiccoSenzaFinestra);

end.
