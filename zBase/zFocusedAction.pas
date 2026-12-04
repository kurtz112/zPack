// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------
unit zFocusedAction;

// Scorciatoie legate al fuoco per i frame con una propria ActionList
// (zDbView, zDbPivot).
//
// La form smista una scorciatoia fra le ActionList di tutti i suoi frame,
// nell'ordine dei componenti e prima del controllo con il fuoco
// (TCustomForm.IsShortCut -> DispatchShortCut); un'azione disabilitata
// risponde False (TCustomAction.Execute restituisce Enabled) e il tasto passa
// all'azione con la stessa scorciatoia del frame successivo. Cosi' Canc su una
// vista in sola lettura cancellava il record della prima vista modificabile
// della form.
//
// L'unico punto in cui la VCL lascia intervenire e' l'azione
// (TContainedAction.HandleShortCut, virtuale): TCustomActionList.IsShortCut non
// lo e'. Per questo il comportamento sta in una classe di azione,
// TzFocusedAction, che il frame dichiara per nome nel .pas e nel .dfm. Nessuna
// ridefinizione di TAction: TzFocusedAction discende da Vcl.ActnList.TAction,
// quindi resta assegnabile a qualunque TAction delle unit che usano il frame.
//
// Mantis #381 - 2026-12-03: la stessa scorciatoia arriva anche per un'altra
// strada, prima della form. Un TdxBarButton collegato a un'azione ne prende la
// ShortCut, e l'aggancio di tastiera di DevExpress
// (TdxBarKeyboardHookController.HandleShortCut) la cerca nei pulsanti di tutti
// i TdxBarManager attivi, non solo in quello del frame col fuoco: il primo
// pulsante abilitato viene premuto (TdxBarItem.IsShortCut -> Click), e
// HandleShortCut dell'azione non viene mai chiamato. Con il fuoco negli
// allegati di un incarico (vista senza Elimina) F9 ha cancellato la risorsa
// della vista principale. CollegaBarraAlFuoco chiude questa strada: il
// TdxBarManager di un frame ignora i tasti quando il fuoco sta in un altro
// frame, e la scorciatoia arriva alla form, dove decide TzFocusedAction.

interface

uses
  System.Classes,
  System.SysUtils,
  System.Actions,
  Vcl.Controls,
  Vcl.ActnList,
  dxBar;

type
  // Segna un frame che tiene per se' le scorciatoie delle proprie azioni
  // TzFocusedAction: con il fuoco dentro il frame le consuma tutte, anche
  // quelle che in quel momento non puo' eseguire; senza il fuoco le lascia
  // agli altri. Non ha metodi: si controlla con Supports.
  IzShortCutConsumer = interface
    ['{98CB0E9B-D8E5-4C16-9070-1F6554C3BF82}']
  end;

  // Azione di un frame IzShortCutConsumer, che deve esserne l'Owner (le azioni
  // del .dfm del frame lo sono). Con la scorciatoia:
  // - fuoco in un frame IzShortCutConsumer diverso dal proprio: False, il tasto
  // resta a quel frame;
  // - fuoco nel proprio frame: l'azione si esegue se puo', e il tasto e'
  // comunque consumato (True): non arriva ad altre ActionList ne' al
  // controllo con il fuoco;
  // - fuoco fuori da ogni frame IzShortCutConsumer, oppure Owner che non lo
  // e': come una TAction della VCL.
  // Fuori dalle scorciatoie (clic su un pulsante, Execute da codice) e' una
  // TAction qualunque.
  TzFocusedAction = class(TAction)
  protected
    function HandleShortCut: Boolean; override;
  end;

// Il frame IzShortCutConsumer piu' interno che contiene Controllo (Controllo
// compreso), nil se Controllo e' nil o non sta dentro nessuno di loro.
function FrameConsumatore(Controllo: TWinControl): TWinControl;

// Vero se, con il fuoco su Controllo, le scorciatoie di Frame spettano a un
// altro frame: Controllo sta dentro un frame IzShortCutConsumer diverso da
// Frame. Falso con il fuoco dentro Frame o fuori da ogni frame
// IzShortCutConsumer (li' vale lo smistamento normale della VCL).
function ScorciatoiaDiUnAltroFrame(Frame: TComponent; Controllo: TWinControl): Boolean; overload;

// Come sopra, con il controllo che ha il fuoco (Screen.ActiveControl).
function ScorciatoiaDiUnAltroFrame(Frame: TComponent): Boolean; overload;

// Collega l'evento OnHandleKey di BarManager, il TdxBarManager del frame
// Frame: quando il fuoco sta in un altro frame IzShortCutConsumer, il
// gestore chiama IgnoreKeyStroke e i pulsanti di BarManager non rispondono
// alle scorciatoie. Un OnHandleKey gia' assegnato resta e viene chiamato per
// primo. Da chiamare nel costruttore del frame, dopo il caricamento del .dfm.
procedure CollegaBarraAlFuoco(BarManager: TdxBarManager; Frame: TComponent);

implementation

uses
  Vcl.Forms;

type
  // Tiene il gestore di OnHandleKey del TdxBarManager di un frame. Ha per
  // Owner il TdxBarManager, quindi vive e muore con lui.
  TzBarraAlFuoco = class(TComponent)
  private
    FFrame: TComponent;
    FPrecedente: TdxBarHandleKeyEvent;
    procedure GestisciTasto(Sender: TObject; AKey: Word; AShift: TShiftState; var AHandled: Boolean);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  end;

function FrameConsumatore(Controllo: TWinControl): TWinControl;
begin
  Result := nil;
  while Controllo <> nil do
  begin
    if Supports(Controllo, IzShortCutConsumer) then
      Exit(Controllo);
    Controllo := Controllo.Parent;
  end;
end;

// Il frame IzShortCutConsumer piu' interno che contiene il controllo con il
// fuoco, nil se il fuoco non e' dentro nessuno di loro.
function FrameDelFuoco: TWinControl;
begin
  Result := nil;
  if Screen = nil then
    Exit;
  Result := FrameConsumatore(Screen.ActiveControl);
end;

function ScorciatoiaDiUnAltroFrame(Frame: TComponent; Controllo: TWinControl): Boolean;
var
  Consumatore: TWinControl;
begin
  Consumatore := FrameConsumatore(Controllo);
  Result := (Consumatore <> nil) and (Consumatore <> Frame);
end;

function ScorciatoiaDiUnAltroFrame(Frame: TComponent): Boolean;
begin
  Result := (Screen <> nil) and ScorciatoiaDiUnAltroFrame(Frame, Screen.ActiveControl);
end;

// Vero se Scorciatoia e' la ShortCut o una SecondaryShortCuts di Azione.
function HaScorciatoia(Azione: TCustomAction; Scorciatoia: TShortCut): Boolean;
begin
  Result := (Scorciatoia <> 0) and ((Azione.ShortCut = Scorciatoia) or (Assigned(Azione.SecondaryShortCuts) and (Azione.SecondaryShortCuts.IndexOfShortCut(Scorciatoia) <> -1)));
end;

// Vero se nella stessa ActionList, dopo Azione, c'e' un'altra azione con una
// delle sue scorciatoie: TCustomActionList.IsShortCut le prova in ordine e si
// ferma alla prima che risponde True, quindi chi non ha eseguito deve lasciare
// il turno (in zDbView EditSelectAll e actSelezionaTutto hanno entrambe Ctrl+A).
function AltraAzioneDopo(Azione: TCustomAction): Boolean;
var
  Indice, Secondaria: Integer;
  Altra: TContainedAction;
begin
  Result := False;
  if Azione.ActionList = nil then
    Exit;
  for Indice := Azione.Index + 1 to Azione.ActionList.ActionCount - 1 do
  begin
    Altra := Azione.ActionList.Actions[Indice];
    if not(Altra is TCustomAction) then
      Continue;
    if HaScorciatoia(TCustomAction(Altra), Azione.ShortCut) then
      Exit(True);
    if Assigned(Azione.SecondaryShortCuts) then
      for Secondaria := 0 to Azione.SecondaryShortCuts.Count - 1 do
        if HaScorciatoia(TCustomAction(Altra), Azione.SecondaryShortCuts.ShortCuts[Secondaria]) then
          Exit(True);
  end;
end;

procedure CollegaBarraAlFuoco(BarManager: TdxBarManager; Frame: TComponent);
var
  Gestore: TzBarraAlFuoco;
begin
  if (BarManager = nil) or (Frame = nil) then
    Exit;
  Gestore := TzBarraAlFuoco.Create(BarManager);
  Gestore.FFrame := Frame;
  Frame.FreeNotification(Gestore);
  Gestore.FPrecedente := BarManager.OnHandleKey;
  BarManager.OnHandleKey := Gestore.GestisciTasto;
end;

{ TzBarraAlFuoco }

procedure TzBarraAlFuoco.GestisciTasto(Sender: TObject; AKey: Word; AShift: TShiftState; var AHandled: Boolean);
begin
  if Assigned(FPrecedente) then
    FPrecedente(Sender, AKey, AShift, AHandled);
  if AHandled then
    Exit;

  // Mantis #381 - 2026-12-03: con il fuoco in un altro frame i pulsanti di
  // questa barra non devono rispondere alle scorciatoie: il tasto prosegue
  // verso la form, dove TzFocusedAction lo da' al frame col fuoco.
  // DoHandleKey azzera FIgnoreKeyStroke prima di chiamare l'evento, a ogni
  // tasto e per ogni TdxBarManager visitato.
  if (FFrame <> nil) and ScorciatoiaDiUnAltroFrame(FFrame) then
    (Sender as TdxBarManager).IgnoreKeyStroke;
end;

procedure TzBarraAlFuoco.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = FFrame) then
    FFrame := nil;
end;

{ TzFocusedAction }

function TzFocusedAction.HandleShortCut: Boolean;
var
  Focused: TWinControl;
begin

  if not Supports(Owner, IzShortCutConsumer) then
    Exit(inherited HandleShortCut);

  Focused := FrameDelFuoco;

  if Focused = nil then
    Exit(inherited HandleShortCut);

  if Focused <> Owner then
    Exit(False);

  if inherited HandleShortCut then
    Exit(True);

  // Non eseguita (disabilitata o senza gestore): il tasto si consuma lo
  // stesso, salvo lasciare il turno a un'azione successiva della stessa lista
  // con la stessa scorciatoia.
  Result := not AltraAzioneDopo(Self);
end;

initialization

  // Il .dfm dei frame nomina la classe: registrata, la si ritrova anche da un
  // .dfm senza il campo pubblicato corrispondente (copia e incolla
  // nell'IDE, azioni aggiunte in una form che incorpora il frame).
  RegisterClass(TzFocusedAction);

end.
