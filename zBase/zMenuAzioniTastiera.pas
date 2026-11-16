// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-11
// ---------------------------------------------------------------------------
unit zMenuAzioniTastiera;

// Menu delle azioni delle barre DevExpress, da aprire con la tastiera.
//
// Perche' serve: le barre dxBar che non sono "menu principale" (IsMainMenu)
// non prendono mai il fuoco. Alt e F10 portano solo al menu principale, e
// nelle form di WT e Gesty nessuna barra lo e': i pulsanti della barra della
// form (Nuova Posizione, Cessazione, Subentro, Sistema, Chiudi...), quelli
// delle schede (Applica, Annulla, Copia Dati Intestatario...) e quelli delle
// viste si raggiungono solo con il mouse, salvo le poche voci con una
// scorciatoia. La legge 4/2004 e la norma UNI CEI EN 301549 (capitolo 11,
// requisito "Tastiera") chiedono che ogni funzione sia usabile senza mouse.
//
// Come funziona: al tasto il menu raccoglie i pulsanti visibili delle barre
// del contenitore che ha il fuoco (la vista o la scheda), poi risale verso la
// form, un gruppo per ogni gestore di barre, separati da una linea. Il menu e'
// un TPopupMenu della VCL e non un TdxBarPopupMenu: un menu DevExpress accetta
// solo voci del proprio gestore, mentre qui le voci vengono da gestori diversi
// (vista, scheda, form). Un menu nativo di Windows, inoltre, si naviga con le
// frecce, Invio ed Esc e viene letto dagli screen reader senza altro lavoro;
// AutoHotkeys assegna a ogni voce una lettera sottolineata.
//
// Scegliere una voce chiama TdxBarItem.Click, come il clic sul pulsante: le
// azioni collegate, i controlli di abilitazione e i permessi restano quelli
// del pulsante.

interface

uses
  System.Classes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Menus,
  dxBar;

type
  TMenuAzioniTastiera = class(TComponent)
  private
    FMenu: TPopupMenu;
    // pulsanti gia' messi nel menu: lo stesso pulsante puo' stare su due barre
    FPulsanti: TList<TdxBarItem>;
    procedure Svuota;
    procedure VoceClick(Sender: TObject);
    function AggiungiCollegamenti(Destinazione: TMenuItem; Collegamenti: TdxBarItemLinks): Integer;
    function AggiungiGestore(Gestore: TdxBarManager): Integer;
    procedure RaccogliGestori(Form: TCustomForm; Gestori: TList<TdxBarManager>);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    // Apre il menu accanto al controllo con il fuoco. False se non c'e'
    // nessuna voce da mostrare (il tasto resta allora a chi lo gestisce).
    function Mostra(Form: TCustomForm): Boolean;
  end;

// Il menu della form, creato alla prima chiamata e posseduto dalla form.
function MostraMenuAzioniTastiera(Form: TCustomForm): Boolean;

implementation

uses
  System.Types,
  System.SysUtils;

const
  NomeComponente = 'zMenuAzioniTastiera';

type
  // Click e' dynamic in TdxBarItem: la classe di accesso lo rende chiamabile
  // qualunque sia la sua visibilita' nella versione di DevExpress in uso.
  TdxBarItemAccess = class(TdxBarItem);

function MostraMenuAzioniTastiera(Form: TCustomForm): Boolean;
var
  Componente: TComponent;
begin
  Result := False;
  if Form = nil then
    Exit;

  Componente := Form.FindComponent(NomeComponente);
  if not (Componente is TMenuAzioniTastiera) then
  begin
    Componente := TMenuAzioniTastiera.Create(Form);
    Componente.Name := NomeComponente;
  end;

  Result := TMenuAzioniTastiera(Componente).Mostra(Form);
end;

{ TMenuAzioniTastiera }

constructor TMenuAzioniTastiera.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPulsanti := TList<TdxBarItem>.Create;
  FMenu := TPopupMenu.Create(Self);
  FMenu.AutoHotkeys := maAutomatic;
end;

destructor TMenuAzioniTastiera.Destroy;
begin
  Svuota;
  FreeAndNil(FPulsanti);
  inherited Destroy;
end;

procedure TMenuAzioniTastiera.Notification(AComponent: TComponent; Operation: TOperation);
var
  Indice: Integer;
begin
  inherited Notification(AComponent, Operation);

  // un pulsante distrutto (form o frame chiusi) non deve restare nel menu
  if (Operation = opRemove) and Assigned(FPulsanti) and (AComponent is TdxBarItem) then
    FPulsanti.Remove(TdxBarItem(AComponent));

  if (Operation = opRemove) and Assigned(FMenu) and (AComponent <> FMenu) then
    for Indice := 0 to FMenu.ComponentCount - 1 do
      if (FMenu.Components[Indice] is TMenuItem) and (TMenuItem(FMenu.Components[Indice]).Tag = NativeInt(AComponent)) then
        TMenuItem(FMenu.Components[Indice]).Tag := 0;
end;

procedure TMenuAzioniTastiera.Svuota;
var
  Pulsante: TdxBarItem;
begin
  if Assigned(FPulsanti) then
  begin
    for Pulsante in FPulsanti do
      Pulsante.RemoveFreeNotification(Self);
    FPulsanti.Clear;
  end;

  if Assigned(FMenu) then
    FMenu.Items.Clear;
end;

procedure TMenuAzioniTastiera.RaccogliGestori(Form: TCustomForm; Gestori: TList<TdxBarManager>);

  procedure AggiungiDa(Contenitore: TComponent);
  var
    Indice: Integer;
  begin
    for Indice := 0 to Contenitore.ComponentCount - 1 do
      if (Contenitore.Components[Indice] is TdxBarManager) and
        not Gestori.Contains(TdxBarManager(Contenitore.Components[Indice])) then
        Gestori.Add(TdxBarManager(Contenitore.Components[Indice]));
  end;

var
  Controllo: TWinControl;
begin
  // dal controllo con il fuoco verso l'esterno: prima la vista o la scheda in
  // cui si sta lavorando, poi i frame che le contengono, per ultima la form
  Controllo := Form.ActiveControl;
  while Assigned(Controllo) and (Controllo <> Form) do
  begin
    if Controllo is TCustomFrame then
      AggiungiDa(Controllo);
    Controllo := Controllo.Parent;
  end;

  AggiungiDa(Form);
end;

function TMenuAzioniTastiera.AggiungiCollegamenti(Destinazione: TMenuItem; Collegamenti: TdxBarItemLinks): Integer;
var
  Indice: Integer;
  Collegamento: TdxBarItemLink;
  Pulsante: TdxBarItem;
  Voce: TMenuItem;
begin
  Result := 0;

  for Indice := 0 to Collegamenti.Count - 1 do
  begin
    Collegamento := Collegamenti[Indice];
    if not Collegamento.Visible then
      Continue;

    Pulsante := Collegamento.Item;
    if not Assigned(Pulsante) then
      Continue;
    if Pulsante.Visible <> ivAlways then
      Continue;
    if Trim(StripHotkey(Pulsante.Caption)) = '' then
      Continue;
    if FPulsanti.Contains(Pulsante) then
      Continue;

    // l'abilitazione di un pulsante legato a un'azione si aggiorna quando il
    // programma e' inattivo: va ricalcolata ora, come la vedrebbe l'utente
    if Assigned(Pulsante.Action) then
      Pulsante.Action.Update;

    if Pulsante is TdxBarSubItem then
    begin
      Voce := TMenuItem.Create(FMenu);
      Voce.Caption := Pulsante.Caption;
      Voce.Hint := Pulsante.Hint;
      FPulsanti.Add(Pulsante);
      Pulsante.FreeNotification(Self);
      if AggiungiCollegamenti(Voce, TdxBarSubItem(Pulsante).ItemLinks) > 0 then
      begin
        Voce.Enabled := Pulsante.Enabled;
        Destinazione.Add(Voce);
        Inc(Result);
      end
      else
        Voce.Free;
    end
    else
      if Pulsante is TdxBarButton then
      begin
        Voce := TMenuItem.Create(FMenu);
        Voce.Caption := Pulsante.Caption;
        Voce.Hint := Pulsante.Hint;
        Voce.Enabled := Pulsante.Enabled;
        Voce.Checked := (TdxBarButton(Pulsante).ButtonStyle = bsChecked) and TdxBarButton(Pulsante).Down;
        Voce.Tag := NativeInt(Pulsante);
        Voce.OnClick := VoceClick;
        FPulsanti.Add(Pulsante);
        Pulsante.FreeNotification(Self);
        Destinazione.Add(Voce);
        Inc(Result);
      end;
    // caselle di testo, tendine e contenitori di controlli restano fuori: non
    // si "premono", e hanno gia' un loro modo di prendere il fuoco
  end;
end;

function TMenuAzioniTastiera.AggiungiGestore(Gestore: TdxBarManager): Integer;
var
  Indice: Integer;
  Barra: TdxBar;
  Separatore: TMenuItem;
  VociPrima: Integer;
begin
  Result := 0;
  VociPrima := FMenu.Items.Count;

  if VociPrima > 0 then
  begin
    Separatore := TMenuItem.Create(FMenu);
    Separatore.Caption := cLineCaption;
    FMenu.Items.Add(Separatore);
  end;

  for Indice := 0 to Gestore.Bars.Count - 1 do
  begin
    Barra := Gestore.Bars[Indice];
    if Barra.Visible then
      Inc(Result, AggiungiCollegamenti(FMenu.Items, Barra.ItemLinks));
  end;

  // gestore senza voci: il separatore appena messo non serve
  if (Result = 0) and (FMenu.Items.Count > VociPrima) then
    FMenu.Items[FMenu.Items.Count - 1].Free;
end;

function TMenuAzioniTastiera.Mostra(Form: TCustomForm): Boolean;
var
  Gestori: TList<TdxBarManager>;
  Gestore: TdxBarManager;
  Totale: Integer;
  Punto: TPoint;
begin
  Svuota;
  Totale := 0;

  Gestori := TList<TdxBarManager>.Create;
  try
    RaccogliGestori(Form, Gestori);
    for Gestore in Gestori do
      Inc(Totale, AggiungiGestore(Gestore));
  finally
    Gestori.Free;
  end;

  Result := Totale > 0;
  if not Result then
    Exit;

  // in alto a sinistra del controllo con il fuoco: e' dove l'utente sta
  // guardando, e lo screen reader annuncia il menu senza spostare il fuoco
  if Assigned(Form.ActiveControl) then
    Punto := Form.ActiveControl.ClientToScreen(Point(0, 0))
  else
    Punto := Form.ClientToScreen(Point(0, 0));

  FMenu.Popup(Punto.X, Punto.Y);
end;

procedure TMenuAzioniTastiera.VoceClick(Sender: TObject);
var
  Pulsante: TdxBarItem;
begin
  if not (Sender is TMenuItem) then
    Exit;
  if TMenuItem(Sender).Tag = 0 then
    Exit;

  Pulsante := TdxBarItem(TMenuItem(Sender).Tag);
  if not FPulsanti.Contains(Pulsante) then
    Exit;
  if not Pulsante.Enabled then
    Exit;

  TdxBarItemAccess(Pulsante).Click;
end;

end.
