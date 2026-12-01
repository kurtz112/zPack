// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-30
// ---------------------------------------------------------------------------
unit zEtichettaConnessione;

// Etichetta della connessione (2026-11-30). La connessione scelta all'accesso
// puo' portare un testo e un colore (TzConnection.Etichetta e
// ColoreEtichetta, salvati nel file .Sec) da mostrare in evidenza nella
// finestra principale, perche' chi lavora capisca a colpo d'occhio se e' sul
// database di produzione o su quello di prova. Il testo compare in tre punti:
//   - una banda colorata a tutta larghezza sotto i menu, sopra l'area delle
//     form figlie, quindi visibile qualunque form sia aperta;
//   - il titolo della finestra, come prefisso fra parentesi quadre: si vede
//     anche sulla barra delle applicazioni e con Alt+Tab;
//   - il pannello della barra di stato che il programma indica, colorato.
// Senza etichetta la finestra resta com'era. Il programma chiama Applica ogni
// volta che aggiorna la barra di stato (avvio, accesso, riconnessione): la
// chiamata e' ripetibile e toglie cio' che aveva messo se l'etichetta sparisce.

interface

uses
  Vcl.Forms,
  dxStatusBar,
  zSystem;

type
  TzEtichettaConnessione = class
  public
    // Mostra, aggiorna o toglie banda, prefisso del titolo e colore del
    // pannello secondo la connessione con cui Sicurezza ha fatto l'accesso.
    // Pannello puo' essere nil: in quel caso la barra di stato non cambia.
    class procedure Applica(Form: TForm; Sicurezza: TzSecurity; Pannello: TdxStatusBarPanel);
    // Testo preceduto dal prefisso dell'etichetta in uso, per chi riassegna il
    // titolo della finestra principale dopo Applica (altrimenti il prefisso si
    // perderebbe fino all'aggiornamento successivo)
    class function Titolo(const Testo: string): string;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  Winapi.Windows,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.ExtCtrls,
  cxGraphics;

type
  // Disegna il pannello a mano: lo skin DevExpress ignora PanelStyle.Color, e
  // cambiare solo il colore del carattere lascerebbe il testo illeggibile.
  // Gestore su un oggetto singolo, mai su una class procedure.
  TDisegnoPannello = class
  public
    Sfondo: TColor;
    PrimoPiano: TColor;
    procedure Disegna(Sender: TdxStatusBarPanel; ACanvas: TcxCanvas; const ARect: TRect; var ADone: Boolean);
  end;

const
  NomeBanda = 'zBandaEtichettaConnessione';
  // Ambra: il colore quando la connessione ha il testo ma non il colore
  ColorePredefinito = TColor($0075C7FA);
  // Altezza della banda in pixel a 96 dpi, scalata sul dpi della finestra
  AltezzaBanda = 30;
  DimensioneCarattere = 12;

var
  // Prefisso messo nel titolo dall'ultima Applica: serve a toglierlo o a
  // sostituirlo senza conoscere il titolo originale
  PrefissoTitolo: string;
  // Pannello della barra di stato disegnato a mano dall'ultima Applica, con il
  // gestore che aveva prima, da rimettere se l'etichetta sparisce
  PannelloColorato: TdxStatusBarPanel;
  PannelloGestoreOriginale: TdxStatusBarDrawPanelEvent;
  DisegnoPannello: TDisegnoPannello;

{ TDisegnoPannello }

procedure TDisegnoPannello.Disegna(Sender: TdxStatusBarPanel; ACanvas: TcxCanvas; const ARect: TRect; var ADone: Boolean);
var
  Area: TRect;
  Formato: TTextFormat;
  Testo: string;
begin
  Area := ARect;
  Testo := Sender.Text;

  ACanvas.Canvas.Brush.Style := bsSolid;
  ACanvas.Canvas.Brush.Color := Sfondo;
  ACanvas.Canvas.FillRect(Area);

  // Il carattere e' quello gia' impostato dalla barra sul disegno: cambia solo il colore
  ACanvas.Canvas.Font.Color := PrimoPiano;
  ACanvas.Canvas.Brush.Style := bsClear;

  Formato := [tfVerticalCenter, tfSingleLine, tfEndEllipsis, tfNoPrefix];
  case Sender.PanelStyle.Alignment of
    taCenter: Include(Formato, tfCenter);
    taRightJustify: Include(Formato, tfRight);
  end;

  InflateRect(Area, -4, 0);
  ACanvas.Canvas.TextRect(Area, Testo, Formato);

  ADone := True;
end;

function ConnessioneCorrente(Sicurezza: TzSecurity): TzConnection;
var
  NomeConnessione: string;
begin
  Result := nil;

  if not Assigned(Sicurezza) or not Sicurezza.LoggedIn then
    Exit;

  NomeConnessione := Sicurezza.LoginParams.ConnectionName;
  if Sicurezza.zConnections.Exists(NomeConnessione) then
    Result := Sicurezza.zConnections.Get(NomeConnessione, False);
end;

// Nero sui colori chiari, bianco sugli scuri (luminosita' percepita)
function ColorePrimoPiano(Sfondo: TColor): TColor;
var
  ValoreRgb: Longint;
  Luminosita: Integer;
begin
  ValoreRgb := ColorToRGB(Sfondo);
  Luminosita := ((ValoreRgb and $FF) * 299 + ((ValoreRgb shr 8) and $FF) * 587 + ((ValoreRgb shr 16) and $FF) * 114) div 1000;

  if Luminosita >= 140 then
    Result := clBlack
  else
    Result := clWhite;
end;

function TrovaBanda(Form: TForm): TPanel;
var
  Indice: Integer;
begin
  Result := nil;

  for Indice := 0 to Form.ControlCount - 1 do
    if (Form.Controls[Indice] is TPanel) and SameText(Form.Controls[Indice].Name, NomeBanda) then
      Exit(TPanel(Form.Controls[Indice]));
end;

procedure AggiornaTitolo(Form: TForm; const Testo: string);
var
  TitoloSenzaPrefisso: string;
begin
  TitoloSenzaPrefisso := Form.Caption;
  if (PrefissoTitolo <> '') and TitoloSenzaPrefisso.StartsWith(PrefissoTitolo) then
    Delete(TitoloSenzaPrefisso, 1, Length(PrefissoTitolo));

  if Testo = '' then
    PrefissoTitolo := ''
  else
    PrefissoTitolo := '[' + Testo + '] ';

  Form.Caption := PrefissoTitolo + TitoloSenzaPrefisso;
end;

procedure AggiornaBanda(Form: TForm; const Testo: string; Sfondo, PrimoPiano: TColor);
var
  Banda: TPanel;
begin
  Banda := TrovaBanda(Form);

  if Testo = '' then
  begin
    if Assigned(Banda) then
      Banda.Visible := False;
    Exit;
  end;

  if not Assigned(Banda) then
  begin
    Banda := TPanel.Create(Form);
    Banda.Name := NomeBanda;
    Banda.Caption := '';
    Banda.BevelOuter := bvNone;
    Banda.ParentBackground := False;
    Banda.ParentColor := False;
    Banda.ParentFont := False;
    Banda.Alignment := taCenter;
    Banda.VerticalAlignment := taVerticalCenter;
    Banda.TabStop := False;
    // Il colore e' il messaggio: nessuno stile deve sostituirlo
    Banda.StyleElements := [];
    Banda.Parent := Form;
    // In fondo ai controlli allineati in alto: sotto ribbon e barre
    // agganciate, subito sopra l'area delle form figlie
    Banda.Top := Form.ClientHeight;
    Banda.Align := alTop;
  end;

  Banda.Height := MulDiv(AltezzaBanda, Form.CurrentPPI, 96);
  Banda.Color := Sfondo;
  Banda.Font.Name := Form.Font.Name;
  Banda.Font.Size := DimensioneCarattere;
  Banda.Font.Style := [fsBold];
  Banda.Font.Color := PrimoPiano;
  Banda.Caption := Testo;
  Banda.Hint := Testo;
  Banda.Visible := True;
end;

procedure RipristinaPannello;
begin
  if not Assigned(PannelloColorato) then
    Exit;

  PannelloColorato.OnDrawPanel := PannelloGestoreOriginale;
  PannelloColorato.StatusBarControl.Invalidate;

  PannelloColorato := nil;
end;

procedure AggiornaPannello(Pannello: TdxStatusBarPanel; const Testo: string; Sfondo, PrimoPiano: TColor);
begin
  if Assigned(PannelloColorato) and ((PannelloColorato <> Pannello) or (Testo = '')) then
    RipristinaPannello;

  if (Testo = '') or not Assigned(Pannello) then
    Exit;

  if not Assigned(PannelloColorato) then
  begin
    PannelloGestoreOriginale := Pannello.OnDrawPanel;
    PannelloColorato := Pannello;
  end;

  // Carattere normale, non grassetto: alcuni programmi calcolano la larghezza
  // del pannello sul carattere normale e il grassetto verrebbe tagliato
  DisegnoPannello.Sfondo := Sfondo;
  DisegnoPannello.PrimoPiano := PrimoPiano;
  Pannello.OnDrawPanel := DisegnoPannello.Disegna;
  Pannello.StatusBarControl.Invalidate;
end;

{ TzEtichettaConnessione }

class procedure TzEtichettaConnessione.Applica(Form: TForm; Sicurezza: TzSecurity; Pannello: TdxStatusBarPanel);
var
  Connessione: TzConnection;
  Testo: string;
  Sfondo: TColor;
begin
  if not Assigned(Form) then
    Exit;

  Connessione := ConnessioneCorrente(Sicurezza);

  Testo := '';
  Sfondo := ColorePredefinito;
  if Assigned(Connessione) then
  begin
    // Una riga sola: la banda e il titolo non vanno a capo
    Testo := Trim(StringReplace(StringReplace(Connessione.Etichetta, #13, ' ', [rfReplaceAll]), #10, ' ', [rfReplaceAll]));
    if (Connessione.ColoreEtichetta <> clNone) and (Connessione.ColoreEtichetta <> clDefault) then
      Sfondo := Connessione.ColoreEtichetta;
  end;

  AggiornaTitolo(Form, Testo);
  AggiornaBanda(Form, Testo, Sfondo, ColorePrimoPiano(Sfondo));
  AggiornaPannello(Pannello, Testo, Sfondo, ColorePrimoPiano(Sfondo));
end;

class function TzEtichettaConnessione.Titolo(const Testo: string): string;
begin
  Result := PrefissoTitolo + Testo;
end;

initialization
  DisegnoPannello := TDisegnoPannello.Create;

finalization
  FreeAndNil(DisegnoPannello);

end.
