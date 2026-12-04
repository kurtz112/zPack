// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------
unit Test.zFocusedAction;

// Test DUnitX di zBase\zFocusedAction (specifica ZBASE-SCO, "Scorciatoie dei
// frame.md").
//
// Si prova la decisione "a quale frame spetta una scorciatoia, dato il
// controllo col fuoco": FrameConsumatore e ScorciatoiaDiUnAltroFrame con il
// controllo passato come parametro, senza finestre a video ne' fuoco reale.
// I frame sono pannelli che dichiarano IzShortCutConsumer: la decisione
// guarda solo l'interfaccia e la catena dei Parent, e un TFrame senza .dfm
// non si puo' creare.
//
// Non provati: l'aggancio di tastiera di DevExpress e il gestore OnHandleKey
// collegato da CollegaBarraAlFuoco (servono un TdxBarManager su una form a
// video e un tasto vero), e la variante di ScorciatoiaDiUnAltroFrame che
// legge Screen.ActiveControl. Si provano a mano con la tastiera vera: la
// sonda di collaudo non passa dall'aggancio di DevExpress (Mantis #381).

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DUnitX.TestFramework,
  zFocusedAction;

type
  // Contenitore che si comporta come un frame IzShortCutConsumer
  TFrameProva = class(TPanel, IzShortCutConsumer)
  end;

  [TestFixture]
  TTestFocusedAction = class
  private
    // Form finta: Radice contiene i frame A e B e il campo Fuori; A contiene
    // il frame annidato C. Ogni frame ha un campo di testo dentro.
    Radice: TPanel;
    FrameA: TFrameProva;
    FrameB: TFrameProva;
    FrameC: TFrameProva;
    CampoA: TEdit;
    CampoB: TEdit;
    CampoC: TEdit;
    Fuori: TEdit;
    function NuovoFrame(Genitore: TWinControl): TFrameProva;
    function NuovoCampo(Genitore: TWinControl): TEdit;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    // ZBASE-SCO-001
    [Test]
    procedure FrameConsumatore_ControlloNil_Nil;
    // ZBASE-SCO-001
    [Test]
    procedure FrameConsumatore_ControlloFuoriDaiFrame_Nil;
    // ZBASE-SCO-001
    [Test]
    procedure FrameConsumatore_ControlloDentroUnFrame_QuelFrame;
    // ZBASE-SCO-001
    [Test]
    procedure FrameConsumatore_IlFrameStesso_SeStesso;
    // ZBASE-SCO-001
    [Test]
    procedure FrameConsumatore_FrameAnnidato_QuelloPiuInterno;

    // Mantis #381 - 2026-12-03: F9 sugli allegati dell'incarico cancellava la risorsa
    // ZBASE-SCO-002
    [Test]
    procedure AltroFrame_FuocoInUnAltroFrame_Vero;
    // ZBASE-SCO-002
    [Test]
    procedure AltroFrame_FuocoNelProprioFrame_Falso;
    // ZBASE-SCO-002
    [Test]
    procedure AltroFrame_FuocoFuoriDaiFrame_Falso;
    // ZBASE-SCO-002
    [Test]
    procedure AltroFrame_FuocoInUnFrameAnnidato_Vero;
    // ZBASE-SCO-002
    [Test]
    procedure AltroFrame_SenzaFuoco_Falso;
    // ZBASE-SCO-002
    [Test]
    procedure AltroFrame_FuocoSulFrameStesso_Falso;
  end;

implementation

{ TTestFocusedAction }

function TTestFocusedAction.NuovoFrame(Genitore: TWinControl): TFrameProva;
begin
  Result := TFrameProva.Create(nil);
  Result.Parent := Genitore;
end;

function TTestFocusedAction.NuovoCampo(Genitore: TWinControl): TEdit;
begin
  Result := TEdit.Create(nil);
  Result.Parent := Genitore;
end;

procedure TTestFocusedAction.Setup;
begin
  Radice := TPanel.Create(nil);
  FrameA := NuovoFrame(Radice);
  FrameB := NuovoFrame(Radice);
  FrameC := NuovoFrame(FrameA);
  CampoA := NuovoCampo(FrameA);
  CampoB := NuovoCampo(FrameB);
  CampoC := NuovoCampo(FrameC);
  Fuori := NuovoCampo(Radice);
end;

procedure TTestFocusedAction.TearDown;
begin
  // TWinControl distrugge i controlli figli: basta la radice
  FreeAndNil(Radice);
end;

procedure TTestFocusedAction.FrameConsumatore_ControlloNil_Nil;
begin
  Assert.IsNull(FrameConsumatore(nil));
end;

procedure TTestFocusedAction.FrameConsumatore_ControlloFuoriDaiFrame_Nil;
begin
  Assert.IsNull(FrameConsumatore(Fuori));
end;

procedure TTestFocusedAction.FrameConsumatore_ControlloDentroUnFrame_QuelFrame;
begin
  Assert.IsTrue(FrameB = FrameConsumatore(CampoB));
end;

procedure TTestFocusedAction.FrameConsumatore_IlFrameStesso_SeStesso;
begin
  Assert.IsTrue(FrameA = FrameConsumatore(FrameA));
end;

procedure TTestFocusedAction.FrameConsumatore_FrameAnnidato_QuelloPiuInterno;
begin
  Assert.IsTrue(FrameC = FrameConsumatore(CampoC));
end;

procedure TTestFocusedAction.AltroFrame_FuocoInUnAltroFrame_Vero;
begin
  // Il caso del #381: fuoco nella griglia degli allegati (B), scorciatoia
  // della barra della vista Risorse (A): la barra di A deve ignorarla
  Assert.IsTrue(ScorciatoiaDiUnAltroFrame(FrameA, CampoB));
end;

procedure TTestFocusedAction.AltroFrame_FuocoNelProprioFrame_Falso;
begin
  Assert.IsFalse(ScorciatoiaDiUnAltroFrame(FrameB, CampoB));
end;

procedure TTestFocusedAction.AltroFrame_FuocoFuoriDaiFrame_Falso;
begin
  // Fuoco in un campo della form fuori da ogni frame: vale lo smistamento
  // normale, la barra di A puo' rispondere
  Assert.IsFalse(ScorciatoiaDiUnAltroFrame(FrameA, Fuori));
end;

procedure TTestFocusedAction.AltroFrame_FuocoInUnFrameAnnidato_Vero;
begin
  // C sta dentro A ma e' un frame a se': la scorciatoia spetta a C
  Assert.IsTrue(ScorciatoiaDiUnAltroFrame(FrameA, CampoC));
end;

procedure TTestFocusedAction.AltroFrame_SenzaFuoco_Falso;
begin
  Assert.IsFalse(ScorciatoiaDiUnAltroFrame(FrameA, nil));
end;

procedure TTestFocusedAction.AltroFrame_FuocoSulFrameStesso_Falso;
begin
  Assert.IsFalse(ScorciatoiaDiUnAltroFrame(FrameA, FrameA));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestFocusedAction);

end.
