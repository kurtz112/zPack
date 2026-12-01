// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-16
// ---------------------------------------------------------------------------
unit zFb.VerticalGridFit;

// Adattamento delle griglie verticali DevExpress (TcxVerticalGrid,
// TcxRTTIInspector) al loro contenuto (richiesta dell'utente del 2026-11-16,
// rilascio 036: "quando presenti editor vari fai un applybestfit anche delle
// vertical grid").
//
// TcxCustomVerticalGrid non ha un ApplyBestFit (verificato nel sorgente di
// cxVGrid, cxVGridViewInfo e cxOI): qui ci sono le due cose che servono.
//
// - Larghezza delle intestazioni (RowHeaderBestWidth, FitRowHeaderWidth):
//   OptionsView.RowHeaderWidth prende la didascalia più lunga fra le righe
//   visibili nell'albero (Visible e genitori aperti), con il rientro del suo
//   livello, nel font della riga come lo dà lo stile (Styles.GetHeaderParams,
//   lo stesso che usa la griglia per disegnare: con lo skin e con il PPI della
//   finestra). Le categorie non contano: la loro didascalia occupa tutta la
//   riga, non l'intestazione. Il risultato sta fra un minimo e un tetto (di
//   norma metà della larghezza della griglia), perché ai valori resti posto.
//
// - Una riga che riempie lo spazio verticale libero (TzFbVerticalGridLayout,
//   FillRow): di norma la descrizione in fondo alla griglia. Dopo ogni
//   ricalcolo della griglia (OnLayoutChanged: finestra ridimensionata, righe
//   mostrate o nascoste) l'altezza della riga diventa quella che resta fra il
//   suo bordo alto e il fondo della griglia, con un minimo; con la griglia
//   fatta scorrere (TopVisibleRowIndex > 0) le righe sopra non hanno
//   posizione e la riga resta com'è. L'altezza si cambia dopo il ricalcolo,
//   con un avviso alla finestra propria del componente, non durante: cambiarla
//   dentro OnLayoutChanged farebbe ripartire il ricalcolo dall'interno.
//   È il meccanismo scritto il 2026-11-16 nell'editor di dominio di zFbExpert
//   (rilascio 034), spostato qui per usarlo anche altrove.
//
// TzFbVerticalGridLayout si aggancia a OnLayoutChanged della griglia e
// richiama il gestore che c'era prima: chi ne vuole uno suo lo assegna prima
// di creare il componente. Il componente appartiene alla griglia e muore con
// lei. QueueFitHeaders adatta le intestazioni una volta, appena la griglia ha
// la sua finestra e la sua larghezza (anche se in quel momento sta su una
// scheda nascosta): si chiama quando l'editor si presenta, dopo aver
// riempito le righe. Le intestazioni non si riadattano da sole a ogni
// ricalcolo, perché l'utente può spostare a mano la linea divisoria.

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  cxVGrid;

type
  TzFbVerticalGridLayout = class(TComponent)
  private
    FGrid: TcxCustomVerticalGrid;
    FFillRow: TcxEditorRow;
    FFillMinHeight: Integer;
    FMaxHeaderFraction: Double;
    FMinHeaderWidth: Integer;
    FPreviousLayoutChanged: TNotifyEvent;
    FWindow: HWND;
    FFillQueued: Boolean;
    FFitQueued: Boolean;
    FFitPending: Boolean;

    procedure GridLayoutChanged(Sender: TObject);
    procedure WindowProcedure(var Message: TMessage);
    procedure SetFillRow(const Value: TcxEditorRow);
    procedure QueueFill;
    procedure PostFit;
    function GridReady: Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    // Il proprietario è la griglia: il componente si libera con lei.
    constructor Create(aGrid: TcxCustomVerticalGrid); reintroduce;
    destructor Destroy; override;

    // Adatta la larghezza delle intestazioni appena la griglia è pronta
    // (finestra creata e larghezza nota): una volta per chiamata.
    procedure QueueFitHeaders;

    // Adatta subito la larghezza delle intestazioni.
    procedure FitHeaders;

    // Adatta subito l'altezza della riga FillRow.
    procedure FillNow;

    property Grid: TcxCustomVerticalGrid read FGrid;

    // Riga che prende lo spazio verticale libero sotto le altre (nil =
    // nessuna).
    property FillRow: TcxEditorRow read FFillRow write SetFillRow;

    // Altezza minima della riga FillRow a 96 PPI (predefinita 90): sotto, la
    // griglia scorre.
    property FillMinHeight: Integer read FFillMinHeight write FFillMinHeight;

    // Tetto delle intestazioni come frazione della larghezza della griglia
    // (predefinito 0,5) e minimo a 96 PPI (predefinito 60).
    property MaxHeaderFraction: Double read FMaxHeaderFraction write FMaxHeaderFraction;
    property MinHeaderWidth: Integer read FMinHeaderWidth write FMinHeaderWidth;
  end;

// Larghezza delle intestazioni che fa stare per intero la didascalia più
// lunga delle righe visibili, in pixel della griglia (senza tetto).
function RowHeaderBestWidth(Grid: TcxCustomVerticalGrid): Integer;

// Porta OptionsView.RowHeaderWidth a RowHeaderBestWidth, fra MinWidth (a 96
// PPI) e MaxFraction della larghezza della griglia.
procedure FitRowHeaderWidth(Grid: TcxCustomVerticalGrid; MaxFraction: Double = 0.5; MinWidth: Integer = 60);

implementation

uses
  System.Math,
  Vcl.Graphics,
  cxGraphics,
  cxStyles;

const
  // avvisi alla finestra del componente: il lavoro si fa dopo il ricalcolo
  // della griglia, non durante
  WM_ZFB_FILL_ROW = WM_APP + 341;
  WM_ZFB_FIT_HEADERS = WM_APP + 342;

type
  // Styles della riga e font della griglia sono protetti; Properties
  // dell'editor di riga è pubblicato solo nelle classi finali
  TzFbCustomRowAccess = class(TcxCustomRow);
  TzFbCustomEditorRowAccess = class(TcxCustomEditorRow);
  TzFbCustomVerticalGridAccess = class(TcxCustomVerticalGrid);

function Scaled(Grid: TcxCustomVerticalGrid; Value: Integer): Integer;
begin
  Result := MulDiv(Value, Grid.CurrentPPI, 96);
end;

function RowHeaderBestWidth(Grid: TcxCustomVerticalGrid): Integer;
var
  Bitmap: TBitmap;
  Index: Integer;
  Row: TcxCustomRow;
  Caption: string;
  Params: TcxViewParams;
  IndentWidth, LineWidth, Margins, RowWidth: Integer;
begin
  Result := 0;

  if not Assigned(Grid) then
    Exit;

  // rientro di un livello e linea verticale come li calcola il ViewInfo
  // (CalcLayoutGeneral: ScaledExpandButtonAreaSize + 4); prima del primo
  // calcolo valgono 0 e si stimano
  IndentWidth := Grid.ViewInfo.RowIndentWidth;

  if IndentWidth <= 0 then
    IndentWidth := Scaled(Grid, 13) + 4;

  LineWidth := Max(Grid.ViewInfo.VertLineWidth, 1);

  // margini del testo nella cella (TcxRowCaptionInfo.CalculateCaptionTextRect:
  // 2 + 2 px fissi più i margini dell'editor, scalati) e un poco d'aria,
  // perché il testo non finisca con i puntini
  Margins := 4 + Scaled(Grid, 12) + 2 * LineWidth;

  Bitmap := TBitmap.Create;
  try
    for Index := 0 to Grid.Rows.Count - 1 do
    begin
      Row := Grid.Rows[Index];

      // la didascalia della categoria occupa tutta la riga
      if Row is TcxCategoryRow then
        Continue;

      if not Grid.IsRowVisible(Row) then
        Continue;

      if Row is TcxCustomEditorRow then
        Caption := TzFbCustomEditorRowAccess(Row).Properties.Caption
      else
        Continue;

      Params := TzFbCustomRowAccess(Row).Styles.GetHeaderParams(Row);

      if Assigned(Params.Font) then
        Bitmap.Canvas.Font.Assign(Params.Font)
      else
        Bitmap.Canvas.Font.Assign(TzFbCustomVerticalGridAccess(Grid).Font);

      // anche una riga di livello 0 ha un rientro (CalcIndentsInfo)
      RowWidth := (Row.Level + 1) * (IndentWidth + LineWidth) + Margins + Bitmap.Canvas.TextWidth(Caption);
      Result := Max(Result, RowWidth);
    end;
  finally
    FreeAndNil(Bitmap);
  end;
end;

procedure FitRowHeaderWidth(Grid: TcxCustomVerticalGrid; MaxFraction: Double; MinWidth: Integer);
var
  Width, Ceiling: Integer;
begin
  if not Assigned(Grid) then
    Exit;

  Width := RowHeaderBestWidth(Grid);

  // nessuna riga con didascalia: resta com'è
  if Width <= 0 then
    Exit;

  Width := Max(Width, Scaled(Grid, MinWidth));

  if Grid.ClientWidth > 0 then
  begin
    Ceiling := Max(Scaled(Grid, MinWidth), Round(Grid.ClientWidth * MaxFraction));
    Width := Min(Width, Ceiling);
  end;

  // la griglia ricalcola solo se il valore cambia (SetRowHeaderWidth)
  if Grid.OptionsView.RowHeaderWidth <> Width then
    Grid.OptionsView.RowHeaderWidth := Width;
end;

// ---------------------------------------------------------------------------
// TzFbVerticalGridLayout
// ---------------------------------------------------------------------------

constructor TzFbVerticalGridLayout.Create(aGrid: TcxCustomVerticalGrid);
begin
  inherited Create(aGrid);

  FGrid := aGrid;
  FFillMinHeight := 90;
  FMaxHeaderFraction := 0.5;
  FMinHeaderWidth := 60;
  FWindow := AllocateHWnd(WindowProcedure);

  // il gestore che c'era prima continua a ricevere l'evento
  FPreviousLayoutChanged := TzFbCustomVerticalGridAccess(FGrid).OnLayoutChanged;
  TzFbCustomVerticalGridAccess(FGrid).OnLayoutChanged := GridLayoutChanged;
end;

destructor TzFbVerticalGridLayout.Destroy;
var
  Handler: TNotifyEvent;
begin
  // il gestore torna quello di prima, se nel frattempo nessuno l'ha cambiato
  if Assigned(FGrid) and not (csDestroying in FGrid.ComponentState) then
  begin
    Handler := TzFbCustomVerticalGridAccess(FGrid).OnLayoutChanged;

    // un gestore con questo oggetto come Data è il nostro: il componente
    // ne assegna uno solo
    if TMethod(Handler).Data = Pointer(Self) then
      TzFbCustomVerticalGridAccess(FGrid).OnLayoutChanged := FPreviousLayoutChanged;
  end;

  if FWindow <> 0 then
    DeallocateHWnd(FWindow);

  FWindow := 0;

  inherited;
end;

procedure TzFbVerticalGridLayout.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if Operation <> opRemove then
    Exit;

  if AComponent = FFillRow then
    FFillRow := nil;
end;

procedure TzFbVerticalGridLayout.SetFillRow(const Value: TcxEditorRow);
begin
  if FFillRow = Value then
    Exit;

  if Assigned(FFillRow) then
    FFillRow.RemoveFreeNotification(Self);

  FFillRow := Value;

  if Assigned(FFillRow) then
  begin
    FFillRow.FreeNotification(Self);
    QueueFill;
  end;
end;

function TzFbVerticalGridLayout.GridReady: Boolean;
begin
  Result := Assigned(FGrid) and FGrid.HandleAllocated and (FGrid.ClientWidth > 0) and not (csDestroying in FGrid.ComponentState);
end;

procedure TzFbVerticalGridLayout.GridLayoutChanged(Sender: TObject);
begin
  if Assigned(FPreviousLayoutChanged) then
    FPreviousLayoutChanged(Sender);

  // la griglia ha appena ricalcolato le posizioni delle righe: la riga che
  // riempie lo spazio si adatta dopo, fuori dal ricalcolo
  if Assigned(FFillRow) then
    QueueFill;

  // adattamento delle intestazioni chiesto quando la griglia non era pronta
  // (senza finestra, su una scheda nascosta): si ritenta adesso
  if FFitPending then
    PostFit;
end;

procedure TzFbVerticalGridLayout.QueueFill;
begin
  if FFillQueued or (FWindow = 0) then
    Exit;

  FFillQueued := True;
  PostMessage(FWindow, WM_ZFB_FILL_ROW, 0, 0);
end;

procedure TzFbVerticalGridLayout.QueueFitHeaders;
begin
  FFitPending := True;
  PostFit;
end;

procedure TzFbVerticalGridLayout.PostFit;
begin
  if FFitQueued or (FWindow = 0) then
    Exit;

  FFitQueued := True;
  PostMessage(FWindow, WM_ZFB_FIT_HEADERS, 0, 0);
end;

procedure TzFbVerticalGridLayout.WindowProcedure(var Message: TMessage);
begin
  case Message.Msg of
    WM_ZFB_FILL_ROW:
      begin
        FFillQueued := False;
        FillNow;
      end;
    WM_ZFB_FIT_HEADERS:
      begin
        FFitQueued := False;

        // non ancora pronta: si ritenta al prossimo ricalcolo della griglia
        if FFitPending and GridReady then
        begin
          FFitPending := False;
          FitHeaders;
        end;
      end;
  else
    Message.Result := DefWindowProc(FWindow, Message.Msg, Message.WParam, Message.LParam);
  end;
end;

procedure TzFbVerticalGridLayout.FitHeaders;
begin
  if not Assigned(FGrid) then
    Exit;

  FitRowHeaderWidth(FGrid, FMaxHeaderFraction, FMinHeaderWidth);
end;

procedure TzFbVerticalGridLayout.FillNow;
var
  Informations: TcxCustomRowViewInfo;
  Minimum: Integer;
  Height: Integer;
begin
  if not Assigned(FGrid) or not FGrid.HandleAllocated or not Assigned(FFillRow) or (csDestroying in FGrid.ComponentState) then
    Exit;

  if not FGrid.IsRowVisible(FFillRow) then
    Exit;

  // con la griglia fatta scorrere le righe sopra non hanno posizione: la
  // riga resta com'è
  if FGrid.TopVisibleRowIndex > 0 then
    Exit;

  Informations := FFillRow.ViewInfo;

  // riga non ancora calcolata (sotto il fondo della griglia): resta com'è
  if not Assigned(Informations) or IsRectEmpty(Informations.RowRect) then
    Exit;

  // sotto l'altezza minima la griglia scorre, come prima
  Minimum := Scaled(FGrid, FFillMinHeight);
  Height := Max(Minimum, FGrid.ClientBounds.Bottom - Informations.RowRect.Top - 1);

  // il nuovo ricalcolo richiama GridLayoutChanged: con l'altezza già
  // giusta il giro si ferma qui
  if Abs(FFillRow.Height - Height) > 1 then
    FFillRow.Height := Height;
end;

end.
