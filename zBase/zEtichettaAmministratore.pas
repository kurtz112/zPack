// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-02
// ---------------------------------------------------------------------------
unit zEtichettaAmministratore;

// Icona dell'amministratore nella barra di stato (2026-12-02, checklist di
// sicurezza Dompe'). Quando la sessione e' elevata ad amministratore (Ctrl+F12)
// chi lavora deve accorgersene a colpo d'occhio, e chi lo assiste deve vedere
// che l'elevazione e' ancora attiva prima di andarsene. Il segno e' un'icona
// bianca su fondo rosso scuro, in un pannello stretto in coda alla barra:
//   - in coda e non in testa, perche' i programmi scrivono nei pannelli per
//     indice (MainForm.pas di WT usa Panels[0..4]) e un pannello inserito
//     davanti sposterebbe tutti gli altri;
//   - il pannello si crea una volta sola e poi si mostra o si nasconde, cosi'
//     anche gli indici dei pannelli aggiunti dopo restano stabili;
//   - il suggerimento (chi ha elevato, fino a quando) compare solo con il mouse
//     sopra l'icona: il resto della barra tiene il suggerimento che aveva;
//   - il clic sull'icona chiama il metodo indicato dal programma, di norma lo
//     stesso rilascio dell'elevazione di Ctrl+F12.
// L'icona e' il glifo Admin dei caratteri di sistema per le icone (Segoe Fluent
// Icons su Windows 11, Segoe MDL2 Assets su Windows 10 e Server 2016 o
// successivi); dove nessuno dei due e' installato si disegna uno scudo.
// La unit non sa quando la sessione e' elevata: il programma chiama Applica a
// ogni cambio di stato (elevazione, rilascio, scadenza per inattivita').

interface

uses
  System.Classes,
  Vcl.Graphics,
  dxStatusBar;

const
  // Rosso scuro: diverso dall'ambra dell'etichetta del database di prova
  // (zEtichettaConnessione), perche' i due segni possono comparire insieme
  ColoreEtichettaAmministratore = TColor($002B2BB0);
  // Larghezza del pannello in pixel a 96 dpi, scalata sul dpi della barra
  LarghezzaEtichettaAmministratore = 26;

type
  TzEtichettaAmministratore = class
  public
    // Mostra (Attiva vero) o nasconde l'icona nella barra indicata. Descrizione
    // e' il suggerimento con il mouse sopra l'icona; AlClic, se assegnato, si
    // chiama al clic sull'icona con il pannello come Sender. La chiamata e'
    // ripetibile: aggiorna suggerimento e gestore senza aggiungere pannelli.
    // Con una barra diversa dalla precedente il pannello passa alla nuova.
    class procedure Applica(BarraStato: TdxStatusBar; Attiva: Boolean; const Descrizione: string; AlClic: TNotifyEvent);
    // Pannello dell'icona, nil se non e' mai stato creato o se la barra e'
    // stata distrutta
    class function Pannello: TdxStatusBarPanel;
    // Vero se l'icona e' presente e visibile
    class function Visibile: Boolean;
  end;

implementation

uses
  System.SysUtils,
  System.Types,
  System.Math,
  Winapi.Windows,
  Vcl.Controls,
  Vcl.Forms,
  cxGraphics;

const
  // Glifo Admin (persona con scudo) dei caratteri di sistema per le icone
  GlifoAmministratore = #$E7EF;
  CaratteriIcone: array [0 .. 1] of string = ('Segoe Fluent Icons', 'Segoe MDL2 Assets');

type
  // Gestore unico dell'icona. Discende da TComponent per ricevere la notifica
  // di distruzione della barra: senza, resterebbero riferimenti a una barra e a
  // un pannello gia' liberati. Gestori di evento su un oggetto, mai su una class
  // procedure (AGENTS.md 4.7).
  TGestoreEtichetta = class(TComponent)
  private
    FBarra: TdxStatusBar;
    FPannello: TdxStatusBarPanel;
    FAlClic: TNotifyEvent;
    FDescrizione: string;
    // Stato della barra prima dell'aggancio, rimesso allo sgancio
    FAgganciato: Boolean;
    FSuggerimentoOriginale: string;
    FMostraSuggerimentoOriginale: Boolean;
    FMouseMoveOriginale: TMouseMoveEvent;
    // Vero mentre il mouse sta sopra l'icona
    FSulPannello: Boolean;
    procedure Aggancia;
    procedure Sgancia;
    procedure CambiaBarra(BarraStato: TdxStatusBar);
    function PannelloPresente: Boolean;
    procedure Clic(Sender: TObject);
    procedure Disegna(Sender: TdxStatusBarPanel; ACanvas: TcxCanvas; const ARect: TRect; var ADone: Boolean);
    procedure MouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
    procedure Applica(BarraStato: TdxStatusBar; Attiva: Boolean; const Descrizione: string; AlClic: TNotifyEvent);
  end;

var
  Gestore: TGestoreEtichetta;
  // Carattere delle icone trovato sulla macchina: si cerca una volta sola
  CarattereIconeCercato: Boolean;
  CarattereIconeTrovato: string;

function CarattereIcone: string;
var
  Nome: string;
begin
  if not CarattereIconeCercato then
  begin
    CarattereIconeCercato := True;
    CarattereIconeTrovato := '';
    for Nome in CaratteriIcone do
      if Screen.Fonts.IndexOf(Nome) >= 0 then
      begin
        CarattereIconeTrovato := Nome;
        Break;
      end;
  end;

  Result := CarattereIconeTrovato;
end;

// Scudo bianco centrato nell'area: il ripiego senza caratteri per le icone
procedure DisegnaScudo(Canvas: TCanvas; const Area: TRect);
var
  Lato: Integer;
  CentroX: Integer;
  CentroY: Integer;
  Sinistra: Integer;
  Destra: Integer;
  Alto: Integer;
  Basso: Integer;
  Spalla: Integer;
begin
  Lato := MulDiv(Min(Area.Width, Area.Height), 70, 100);
  CentroX := (Area.Left + Area.Right) div 2;
  CentroY := (Area.Top + Area.Bottom) div 2;
  Sinistra := CentroX - MulDiv(Lato, 40, 100);
  Destra := CentroX + MulDiv(Lato, 40, 100);
  Alto := CentroY - Lato div 2;
  Basso := CentroY + Lato div 2;
  Spalla := Alto + MulDiv(Lato, 15, 100);

  Canvas.Pen.Style := psSolid;
  Canvas.Pen.Width := 1;
  Canvas.Pen.Color := clWhite;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := clWhite;
  Canvas.Polygon([Point(CentroX, Alto), Point(Destra, Spalla), Point(Destra, CentroY), Point(CentroX, Basso), Point(Sinistra, CentroY),
    Point(Sinistra, Spalla)]);
end;

{ TGestoreEtichetta }

destructor TGestoreEtichetta.Destroy;
begin
  // Alla chiusura del programma la barra di norma e' gia' distrutta; se c'e'
  // ancora, le si rimette il suo stato e si toglie la notifica
  Sgancia;
  if Assigned(FBarra) then
    FBarra.RemoveFreeNotification(Self);
  FBarra := nil;
  FPannello := nil;

  inherited;
end;

procedure TGestoreEtichetta.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and (AComponent = FBarra) then
  begin
    // La barra porta con se' il pannello: non si sgancia niente, non c'e' piu'
    FBarra := nil;
    FPannello := nil;
    FAgganciato := False;
    FSulPannello := False;
  end;
end;

function TGestoreEtichetta.PannelloPresente: Boolean;
var
  Indice: Integer;
begin
  Result := False;

  if not Assigned(FBarra) or not Assigned(FPannello) then
    Exit;

  // Il programma potrebbe aver svuotato i pannelli della barra: un elemento di
  // collezione liberato non avvisa nessuno
  for Indice := 0 to FBarra.Panels.Count - 1 do
    if FBarra.Panels[Indice] = FPannello then
      Exit(True);
end;

procedure TGestoreEtichetta.CambiaBarra(BarraStato: TdxStatusBar);
begin
  if BarraStato = FBarra then
    Exit;

  if Assigned(FBarra) then
  begin
    Sgancia;
    if PannelloPresente then
      FPannello.Free;
    FBarra.RemoveFreeNotification(Self);
  end;

  FPannello := nil;
  FBarra := BarraStato;

  if Assigned(FBarra) then
    FBarra.FreeNotification(Self);
end;

procedure TGestoreEtichetta.Aggancia;
begin
  if FAgganciato or not Assigned(FBarra) then
    Exit;

  FSuggerimentoOriginale := FBarra.Hint;
  FMostraSuggerimentoOriginale := FBarra.ShowHint;
  FMouseMoveOriginale := FBarra.OnMouseMove;

  FBarra.ShowHint := True;
  FBarra.OnMouseMove := MouseMove;

  FAgganciato := True;
  FSulPannello := False;
end;

procedure TGestoreEtichetta.Sgancia;
var
  GestoreAttuale: TMouseMoveEvent;
  GestoreNostro: TMouseMoveEvent;
begin
  if not FAgganciato then
    Exit;

  FAgganciato := False;
  FSulPannello := False;

  if not Assigned(FBarra) then
    Exit;

  // Il gestore originale si rimette solo se nel frattempo nessuno ne ha messo
  // un altro: sovrascriverlo cancellerebbe il suo
  GestoreAttuale := FBarra.OnMouseMove;
  GestoreNostro := MouseMove;
  if (TMethod(GestoreAttuale).Code = TMethod(GestoreNostro).Code) and (TMethod(GestoreAttuale).Data = TMethod(GestoreNostro).Data) then
    FBarra.OnMouseMove := FMouseMoveOriginale;

  FBarra.Hint := FSuggerimentoOriginale;
  FBarra.ShowHint := FMostraSuggerimentoOriginale;
  FMouseMoveOriginale := nil;
end;

procedure TGestoreEtichetta.Applica(BarraStato: TdxStatusBar; Attiva: Boolean; const Descrizione: string; AlClic: TNotifyEvent);
begin
  CambiaBarra(BarraStato);

  if not Assigned(FBarra) then
    Exit;

  FAlClic := AlClic;
  FDescrizione := Descrizione;

  if not PannelloPresente then
  begin
    // In coda: gli indici dei pannelli gia' presenti non cambiano
    FPannello := FBarra.Panels.Add;
    FPannello.Fixed := True;
    FPannello.Bevel := dxpbNone;
    FPannello.Text := '';
    FPannello.OnDrawPanel := Disegna;
    FPannello.OnClick := Clic;
  end;

  FPannello.Width := MulDiv(LarghezzaEtichettaAmministratore, FBarra.CurrentPPI, 96);
  FPannello.Visible := Attiva;

  if Attiva then
  begin
    Aggancia;
    // Mouse gia' sopra l'icona: il suggerimento nuovo vale subito
    if FSulPannello then
      FBarra.Hint := FDescrizione;
  end
  else
    Sgancia;

  FBarra.Invalidate;
end;

procedure TGestoreEtichetta.Clic(Sender: TObject);
begin
  if Assigned(FAlClic) then
    FAlClic(Sender);
end;

procedure TGestoreEtichetta.MouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  Sopra: Boolean;
begin
  if Assigned(FBarra) and Assigned(FPannello) then
  begin
    Sopra := FPannello.Visible and (FBarra.GetPanelAt(X, Y) = FPannello);
    if Sopra <> FSulPannello then
    begin
      FSulPannello := Sopra;
      if Sopra then
        FBarra.Hint := FDescrizione
      else
        FBarra.Hint := FSuggerimentoOriginale;
      // Il suggerimento gia' mostrato e' quello vecchio: lo si chiude, e il
      // nuovo compare dopo la solita attesa
      Application.CancelHint;
    end;
  end;

  if Assigned(FMouseMoveOriginale) then
    FMouseMoveOriginale(Sender, Shift, X, Y);
end;

procedure TGestoreEtichetta.Disegna(Sender: TdxStatusBarPanel; ACanvas: TcxCanvas; const ARect: TRect; var ADone: Boolean);
var
  Canvas: TCanvas;
  CarattereSalvato: TFont;
  PennaSalvata: TPen;
  NomeCarattere: string;
  Area: TRect;
  Testo: string;
begin
  Canvas := ACanvas.Canvas;

  // La barra disegna i pannelli successivi con lo stesso canvas: carattere e
  // penna tornano com'erano
  CarattereSalvato := TFont.Create;
  PennaSalvata := TPen.Create;
  try
    CarattereSalvato.Assign(Canvas.Font);
    PennaSalvata.Assign(Canvas.Pen);

    // Lo skin DevExpress ignora il colore del pannello: il fondo si dipinge a mano
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := ColoreEtichettaAmministratore;
    Canvas.FillRect(ARect);

    NomeCarattere := CarattereIcone;
    if NomeCarattere <> '' then
    begin
      Canvas.Font.Name := NomeCarattere;
      Canvas.Font.Height := -MulDiv(ARect.Height, 65, 100);
      Canvas.Font.Style := [];
      Canvas.Font.Color := clWhite;
      Canvas.Brush.Style := bsClear;

      Area := ARect;
      Testo := GlifoAmministratore;
      Canvas.TextRect(Area, Testo, [tfCenter, tfVerticalCenter, tfSingleLine, tfNoPrefix, tfNoClip]);
    end
    else
      DisegnaScudo(Canvas, ARect);
  finally
    Canvas.Font.Assign(CarattereSalvato);
    Canvas.Pen.Assign(PennaSalvata);
    Canvas.Brush.Style := bsClear;
    CarattereSalvato.Free;
    PennaSalvata.Free;
  end;

  ADone := True;
end;

{ TzEtichettaAmministratore }

class procedure TzEtichettaAmministratore.Applica(BarraStato: TdxStatusBar; Attiva: Boolean; const Descrizione: string; AlClic: TNotifyEvent);
begin
  Gestore.Applica(BarraStato, Attiva, Descrizione, AlClic);
end;

class function TzEtichettaAmministratore.Pannello: TdxStatusBarPanel;
begin
  if Gestore.PannelloPresente then
    Result := Gestore.FPannello
  else
    Result := nil;
end;

class function TzEtichettaAmministratore.Visibile: Boolean;
var
  PannelloIcona: TdxStatusBarPanel;
begin
  PannelloIcona := Pannello;
  Result := Assigned(PannelloIcona) and PannelloIcona.Visible;
end;

initialization
  Gestore := TGestoreEtichetta.Create(nil);

finalization
  FreeAndNil(Gestore);

end.
