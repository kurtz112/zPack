// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-02
// ---------------------------------------------------------------------------
unit Test.zEtichettaAmministratore;

// Test DUnitX per zBase\zEtichettaAmministratore.pas: icona dell'amministratore
// nella barra di stato (checklist di sicurezza, 2026-12-02).
//
// Ogni prova crea una finestra mai mostrata con una barra di stato di due
// pannelli, come quella dei programmi, e la libera alla fine: la distruzione
// della barra azzera anche il gestore unico della unit, quindi le prove non si
// influenzano.
//
// Restano senza prova:
// - il suggerimento con il mouse sopra l'icona: GetPanelAt dipende dalle
//   misure calcolate dalla barra visibile;
// - l'aspetto del glifo, che dipende dai caratteri installati sulla macchina
//   (si prova solo il fondo e la chiusura del disegno).

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  Winapi.Windows,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  dxStatusBar,
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestzEtichettaAmministratore = class
  private
    FForm: TForm;
    FBarra: TdxStatusBar;
    FChiamateMouseMove: Integer;
    FMittenteClic: TObject;
    procedure GestoreMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure GestoreClic(Sender: TObject);
    function CreaBarra(Proprietario: TForm): TdxStatusBar;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Applica_Attiva_AggiungeUnPannelloInCodaSenzaSpostareGliAltri;
    [Test]
    procedure Applica_Ripetuta_NonAggiungePannelli;
    [Test]
    procedure Applica_Disattiva_NascondeSenzaTogliereIlPannello;
    [Test]
    procedure Applica_Attiva_LarghezzaScalataSulDpiDellaBarra;
    [Test]
    procedure Applica_Attiva_MostraISuggerimentiDellaBarra;
    [Test]
    procedure Applica_Disattiva_RimetteSuggerimentoEGestoreDelMouse;
    [Test]
    procedure MouseMove_FuoriDallIcona_ChiamaIlGestoreOriginale;
    [Test]
    procedure Clic_ChiamaIlMetodoIndicatoConIlPannello;
    [Test]
    procedure DistruzioneDellaBarra_AzzeraIlPannello;
    [Test]
    procedure CambioDiBarra_SpostaIlPannelloSenzaLasciarloNellaVecchia;
    [Test]
    procedure Disegna_DipingeIlFondoRossoEChiudeIlDisegno;
  end;

implementation

uses
  cxGraphics,
  zEtichettaAmministratore;

{ TTestzEtichettaAmministratore }

function TTestzEtichettaAmministratore.CreaBarra(Proprietario: TForm): TdxStatusBar;
begin
  Result := TdxStatusBar.Create(Proprietario);
  Result.Parent := Proprietario;
  Result.Panels.Add.Text := 'Versione';
  Result.Panels.Add.Text := 'Utente';
end;

procedure TTestzEtichettaAmministratore.Setup;
begin
  FForm := TForm.CreateNew(nil);
  FBarra := CreaBarra(FForm);
  FChiamateMouseMove := 0;
  FMittenteClic := nil;
end;

procedure TTestzEtichettaAmministratore.TearDown;
begin
  FreeAndNil(FForm);
  FBarra := nil;
end;

procedure TTestzEtichettaAmministratore.GestoreMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
begin
  Inc(FChiamateMouseMove);
end;

procedure TTestzEtichettaAmministratore.GestoreClic(Sender: TObject);
begin
  FMittenteClic := Sender;
end;

procedure TTestzEtichettaAmministratore.Applica_Attiva_AggiungeUnPannelloInCodaSenzaSpostareGliAltri;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);

  Assert.AreEqual(3, FBarra.Panels.Count);
  Assert.AreEqual('Versione', FBarra.Panels[0].Text, 'il primo pannello resta al suo indice');
  Assert.AreEqual('Utente', FBarra.Panels[1].Text, 'il secondo pannello resta al suo indice');
  Assert.AreSame(FBarra.Panels[2], TzEtichettaAmministratore.Pannello);
  Assert.IsTrue(TzEtichettaAmministratore.Visibile);
end;

procedure TTestzEtichettaAmministratore.Applica_Ripetuta_NonAggiungePannelli;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Prima', nil);
  TzEtichettaAmministratore.Applica(FBarra, False, '', nil);
  TzEtichettaAmministratore.Applica(FBarra, True, 'Seconda', nil);

  Assert.AreEqual(3, FBarra.Panels.Count);
end;

procedure TTestzEtichettaAmministratore.Applica_Disattiva_NascondeSenzaTogliereIlPannello;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);
  TzEtichettaAmministratore.Applica(FBarra, False, '', nil);

  Assert.AreEqual(3, FBarra.Panels.Count, 'il pannello resta, cosi'' gli indici aggiunti dopo non cambiano');
  Assert.IsNotNull(TzEtichettaAmministratore.Pannello);
  Assert.IsFalse(TzEtichettaAmministratore.Visibile);
end;

procedure TTestzEtichettaAmministratore.Applica_Attiva_LarghezzaScalataSulDpiDellaBarra;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);

  Assert.AreEqual(MulDiv(LarghezzaEtichettaAmministratore, FBarra.CurrentPPI, 96), TzEtichettaAmministratore.Pannello.Width);
end;

procedure TTestzEtichettaAmministratore.Applica_Attiva_MostraISuggerimentiDellaBarra;
begin
  FBarra.ShowHint := False;

  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);

  Assert.IsTrue(FBarra.ShowHint);
end;

procedure TTestzEtichettaAmministratore.Applica_Disattiva_RimetteSuggerimentoEGestoreDelMouse;
var
  GestoreAtteso: TMouseMoveEvent;
  GestoreTrovato: TMouseMoveEvent;
begin
  FBarra.Hint := 'Suggerimento della barra';
  FBarra.ShowHint := False;
  FBarra.OnMouseMove := GestoreMouseMove;

  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);
  TzEtichettaAmministratore.Applica(FBarra, False, '', nil);

  GestoreAtteso := GestoreMouseMove;
  GestoreTrovato := FBarra.OnMouseMove;
  Assert.AreEqual('Suggerimento della barra', FBarra.Hint);
  Assert.IsFalse(FBarra.ShowHint);
  Assert.IsTrue(TMethod(GestoreAtteso).Code = TMethod(GestoreTrovato).Code, 'gestore del mouse rimesso');
  Assert.IsTrue(TMethod(GestoreAtteso).Data = TMethod(GestoreTrovato).Data, 'gestore del mouse rimesso sullo stesso oggetto');
end;

procedure TTestzEtichettaAmministratore.MouseMove_FuoriDallIcona_ChiamaIlGestoreOriginale;
begin
  FBarra.OnMouseMove := GestoreMouseMove;

  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);
  FBarra.OnMouseMove(FBarra, [], -50, -50);

  Assert.AreEqual(1, FChiamateMouseMove);
  Assert.AreEqual('', FBarra.Hint, 'fuori dall''icona la barra tiene il suo suggerimento');
end;

procedure TTestzEtichettaAmministratore.Clic_ChiamaIlMetodoIndicatoConIlPannello;
var
  Pannello: TdxStatusBarPanel;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', GestoreClic);
  Pannello := TzEtichettaAmministratore.Pannello;

  Pannello.OnClick(Pannello);

  Assert.AreSame(Pannello, FMittenteClic);
end;

procedure TTestzEtichettaAmministratore.DistruzioneDellaBarra_AzzeraIlPannello;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);

  FreeAndNil(FBarra);

  Assert.IsNull(TzEtichettaAmministratore.Pannello);
  Assert.IsFalse(TzEtichettaAmministratore.Visibile);
end;

procedure TTestzEtichettaAmministratore.CambioDiBarra_SpostaIlPannelloSenzaLasciarloNellaVecchia;
var
  AltraBarra: TdxStatusBar;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);

  AltraBarra := CreaBarra(FForm);
  TzEtichettaAmministratore.Applica(AltraBarra, True, 'Amministratore', nil);

  Assert.AreEqual(2, FBarra.Panels.Count, 'la vecchia barra torna com''era');
  Assert.AreEqual(3, AltraBarra.Panels.Count);
  Assert.AreSame(AltraBarra.Panels[2], TzEtichettaAmministratore.Pannello);
end;

procedure TTestzEtichettaAmministratore.Disegna_DipingeIlFondoRossoEChiudeIlDisegno;
var
  Immagine: TBitmap;
  Tela: TcxCanvas;
  Pannello: TdxStatusBarPanel;
  Finito: Boolean;
begin
  TzEtichettaAmministratore.Applica(FBarra, True, 'Amministratore', nil);
  Pannello := TzEtichettaAmministratore.Pannello;

  Immagine := TBitmap.Create;
  try
    Immagine.PixelFormat := pf24bit;
    Immagine.SetSize(26, 20);
    Tela := TcxCanvas.Create(Immagine.Canvas);
    try
      Finito := False;
      Pannello.OnDrawPanel(Pannello, Tela, Rect(0, 0, 26, 20), Finito);
    finally
      Tela.Free;
    end;

    Assert.IsTrue(Finito, 'il disegno della barra non deve sovrapporsi');
    Assert.AreEqual(Integer(ColorToRGB(ColoreEtichettaAmministratore)), Integer(Immagine.Canvas.Pixels[0, 0]), 'angolo con il fondo rosso');
  finally
    Immagine.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestzEtichettaAmministratore);

end.
