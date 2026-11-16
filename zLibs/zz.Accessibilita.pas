// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-12
// ---------------------------------------------------------------------------
unit zz.Accessibilita;

// Accessibilita' per le tecnologie di supporto (lettori di schermo come
// Narrator, NVDA, JAWS): accende UI Automation dei controlli DevExpress VCL.
//
// Perche': la legge 4/2004 e le linee guida AgID chiedono che il software
// comprato da una pubblica amministrazione sia usabile con le tecnologie di
// supporto (UNI CEI EN 301549, capitolo 11). I controlli DevExpress espongono
// nome, tipo e valore a UI Automation solo se la variabile globale
// dxUIAutomationEnabled (unit dxUIAClasses) e' vera, e DevExpress la lascia
// spenta di base perche' la funzione e' dichiarata "ancora in sviluppo".
//
// Regola di accensione, decisa all'avvio prima che si crei qualunque finestra:
//   -accessibilita        sulla riga di comando: accesa sempre
//   -accessibilita:si     come sopra
//   -accessibilita:no     spenta sempre, anche con un lettore di schermo e
//                         anche con il flag dell'utente
//   nessuna indicazione   accesa se c'e' un lettore di schermo in funzione:
//                         Windows lo segnala (SystemParametersInfo
//                         SPI_GETSCREENREADER, impostato da NVDA e JAWS) oppure
//                         e' acceso Narrator (processo Narrator.exe), che quel
//                         segnale non lo imposta (provato il 2026-11-11)
//
// Dopo l'accesso il programma puo' accenderla anche per l'utente
// (AccendiAccessibilitaPerUtente, per esempio da un flag nella sua scheda):
// vale per le finestre create da quel momento, non per quella di accesso.
//
// Cosi' chi non usa tecnologie di supporto non cambia niente (UI Automation
// resta spenta come oggi), e chi le usa non deve chiedere niente a nessuno.
// L'interruttore -accessibilita:no e' la via d'uscita se l'accensione
// automatica causasse problemi su una postazione.
//
// Limite: il lettore di schermo avviato DOPO il programma non viene visto; in
// quel caso si riavvia il programma, si usa -accessibilita nel collegamento o
// il flag dell'utente.
//
// Scartato: UiaClientsAreListening (UIAutomationCore) risponde vero anche senza
// lettore di schermo, appena un qualunque programma ascolta UI Automation, e
// accenderebbe la funzione quasi ovunque.
//
// Sta in zLibs perche' dipende solo da RTL, VCL, Windows e DevExpress: la puo'
// usare qualunque programma, non solo WT (Gesty la usa allo stesso modo).

interface

uses
  Vcl.Controls;

type
  TModoAccessibilita = (maAutomatica, maAttiva, maDisattiva);

// Modo chiesto sulla riga di comando (-accessibilita, -accessibilita:si|no).
function ModoAccessibilitaDaRigaDiComando: TModoAccessibilita;

// Vero se Windows segnala un lettore di schermo in funzione o se e' acceso
// Narrator.
function LettoreDiSchermoInFunzione: Boolean;

// Accende o spegne UI Automation di DevExpress secondo il modo indicato.
// Va chiamata prima di creare le finestre (subito prima di
// Application.Initialize). Restituisce lo stato finale.
function ConfiguraAccessibilita(const Modo: TModoAccessibilita): Boolean; overload;

// Come sopra, con il modo letto dalla riga di comando.
function ConfiguraAccessibilita: Boolean; overload;

// Accende UI Automation per l'utente che ne ha bisogno (flag nella sua scheda),
// da chiamare dopo l'accesso e prima di creare la finestra principale. Non fa
// niente se e' stata spenta con -accessibilita:no o se e' gia' accesa.
// Restituisce lo stato finale.
function AccendiAccessibilitaPerUtente(const RichiestaDallUtente: Boolean): Boolean;

// Stato corrente di UI Automation di DevExpress.
function AccessibilitaAttiva: Boolean;

// Nomi accessibili dei controlli che non ne hanno uno proprio.
//
// Perche': un editor di testo non ha didascalia, e un pulsante con la sola
// icona (i "..." e la freccia dei lookup, i pulsanti delle barre senza testo)
// non ha testo: il lettore di schermo direbbe solo "modifica" o "pulsante".
// Le schede LZ danno gia' il nome ai loro editor (TzControl), le form scritte
// a mano no. Invece di toccare i .dfm uno per uno, il nome si ricava da cio'
// che la form mostra gia' a chi vede:
//   editor   1. voce del layout (TdxLayoutItem) che lo contiene
//            2. etichetta collegata (FocusControl)
//            3. etichetta accanto, a sinistra sulla stessa riga o subito sopra
//            4. suggerimento (Hint)
//            5. DisplayLabel del campo del database, se diversa dal suo nome
//   pulsanti suggerimento del pulsante o della sua azione; per i pulsanti
//            degli editor senza suggerimento, il tipo ("Apri elenco",
//            "Scegli") seguito dal nome dell'editor
//   griglie  nome della vista (DevExpress usa solo Level.Caption, vuota nelle
//            griglie a un livello):
//            1. titolo della griglia LZ (etichetta Titolo del frame TzDbView)
//            2. contenitore: voce di layout, gruppo di layout con titolo
//               visibile, scheda, riquadro con titolo
//            3. titolo della form
//            nome della riga, calcolato quando il lettore lo chiede (di base
//            DevExpress lo lascia vuoto e Narrator dice solo "voce di elenco"):
//            "Riga 3 di 120: Cognome: Rossi, Nome: Mario", con le prime due
//            colonne visibili che non siano identificativi numerici (Id...)
//            annuncio del cambio di cella solo dalla vista che l'utente sta
//            usando: le griglie di dettaglio che cambiano riga insieme alla
//            principale non coprono piu' la lettura (TVistaTabellaFiltrata)
// Un nome gia' assegnato (nel .dfm, dal codice, da TzControl) non si tocca, e
// nemmeno un calcolo della riga gia' assegnato dal programma.
//
// Si applica da solo quando UI Automation e' accesa (ConfiguraAccessibilita,
// AccendiAccessibilitaPerUtente): a ogni cambio del controllo attivo, a tutta
// la form che lo contiene quando cambia la form o il numero dei suoi
// componenti, e sempre al controllo che riceve il fuoco.
procedure AttivaNomiAccessibili;

// Applica i nomi a un controllo e a tutto cio' che contiene. Pubblica per i
// contenuti creati dopo la comparsa della form, se servisse chiamarla a mano.
procedure ApplicaNomiAccessibili(const Radice: TControl);

// Numero di nomi assegnati da AttivaNomiAccessibili/ApplicaNomiAccessibili
// dall'avvio, per il registro e per le prove.
function NomiAccessibiliAssegnati: Integer;

// Descrizione in italiano dello stato e del motivo, per il registro.
function DescrizioneAccessibilita: string;

implementation

uses
  Winapi.Windows,
  Winapi.TlHelp32,
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.Menus,
  Vcl.ActnList,
  Vcl.ComCtrls,
  Data.DB,
  dxUIAClasses,
  cxEdit,
  cxDBEdit,
  cxButtons,
  cxLabel,
  cxGroupBox,
  cxPC,
  cxGrid,
  cxGridCustomView,
  cxGridCustomTableView,
  cxGridTableView,
  cxGridDBTableView,
  cxGridLevel,
  cxDBData,
  dxLayoutContainer,
  dxBar;

const
  NomeInterruttore = 'accessibilita';

const
  ProcessoNarrator = 'Narrator.exe';

var
  ModoApplicato: TModoAccessibilita = maAutomatica;
  LettoreRilevato: Boolean = False;
  AccesaPerUtente: Boolean = False;

function ModoAccessibilitaDaRigaDiComando: TModoAccessibilita;
var
  Indice: Integer;
  Parametro: string;
  Valore: string;
begin
  Result := maAutomatica;
  for Indice := 1 to ParamCount do
  begin
    Parametro := ParamStr(Indice);
    if Parametro.IsEmpty or not CharInSet(Parametro[1], ['-', '/']) then
      Continue;
    Parametro := Parametro.Substring(1);

    if SameText(Parametro, NomeInterruttore) then
      Exit(maAttiva);

    if Parametro.StartsWith(NomeInterruttore + ':', True) then
    begin
      Valore := Parametro.Substring(Length(NomeInterruttore) + 1).Trim;
      if SameText(Valore, 'no') or SameText(Valore, '0') or SameText(Valore, 'false') then
        Exit(maDisattiva);
      // qualunque altro valore (si, 1, true) vale come accensione
      Exit(maAttiva);
    end;
  end;

{$IFDEF ACCESSIBILITA_COLLAUDO}
  // Solo nelle compilazioni di collaudo con questa definizione: il banco della
  // sonda avvia il programma con argomenti fissi, e per provare il programma
  // con UI Automation accesa senza un lettore di schermo serve accenderla da
  // qui. Le compilazioni di produzione non la definiscono.
  Result := maAttiva;
{$ENDIF}
end;

function SegnaleLettoreDiSchermo: Boolean;
var
  Attivo: BOOL;
begin
  Attivo := False;
  if SystemParametersInfo(SPI_GETSCREENREADER, 0, @Attivo, 0) then
    Result := Attivo
  else
    Result := False;
end;

// Narrator non imposta SPI_GETSCREENREADER: si cerca il suo processo fra quelli
// in esecuzione. Un errore nell'elenco dei processi vale come "non acceso".
function NarratorInFunzione: Boolean;
var
  Istantanea: THandle;
  Voce: TProcessEntry32;
begin
  Result := False;
  Istantanea := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Istantanea = INVALID_HANDLE_VALUE then
    Exit;
  try
    Voce.dwSize := SizeOf(Voce);
    if Process32First(Istantanea, Voce) then
      repeat
        if SameText(ExtractFileName(Voce.szExeFile), ProcessoNarrator) then
          Exit(True);
      until not Process32Next(Istantanea, Voce);
  finally
    CloseHandle(Istantanea);
  end;
end;

function LettoreDiSchermoInFunzione: Boolean;
begin
  Result := SegnaleLettoreDiSchermo or NarratorInFunzione;
end;

function ConfiguraAccessibilita(const Modo: TModoAccessibilita): Boolean;
begin
  ModoApplicato := Modo;
  LettoreRilevato := LettoreDiSchermoInFunzione;

  case Modo of
    maAttiva:
      dxUIAutomationEnabled := True;
    maDisattiva:
      dxUIAutomationEnabled := False;
  else
    dxUIAutomationEnabled := LettoreRilevato;
  end;

  // Celle delle griglie: di base DevExpress non da' loro un nome, e il lettore
  // di schermo annuncia solo il valore ("Rossi") senza dire di quale colonna.
  // Con il nome della colonna come nome della cella annuncia "Cognome, Rossi".
  // Proprieta' di classe: vale per tutte le griglie del programma.
  TdxUIADefaultSettings.UseColumnNameAsCellName := True;

  Result := dxUIAutomationEnabled;
  if Result then
    AttivaNomiAccessibili;
end;

function ConfiguraAccessibilita: Boolean;
begin
  Result := ConfiguraAccessibilita(ModoAccessibilitaDaRigaDiComando);
end;

function AccendiAccessibilitaPerUtente(const RichiestaDallUtente: Boolean): Boolean;
begin
  if RichiestaDallUtente and (ModoApplicato <> maDisattiva) and not dxUIAutomationEnabled then
  begin
    dxUIAutomationEnabled := True;
    AccesaPerUtente := True;
  end;
  Result := dxUIAutomationEnabled;
  if Result then
    AttivaNomiAccessibili;
end;

// ---------------------------------------------------------------------------
// Nomi accessibili dei controlli senza nome proprio
// ---------------------------------------------------------------------------

type
  // Accesso ai membri protetti di DevExpress: DataBinding dell'editor e
  // Buttons delle Properties sono protetti nelle classi base.
  TcxCustomEditAccesso = class(TcxCustomEdit);
  TcxCustomEditPropertiesAccesso = class(TcxCustomEditProperties);
  TcxCustomButtonAccesso = class(TcxCustomButton);

  // Fonti del nome raccolte una volta per form: voce di layout e etichette
  // collegate, indicizzate per controllo.
  TFontiNome = TDictionary<TControl, string>;

  // Viste che annunciano il cambio di cella solo se l'utente le sta usando.
  //
  // Perche': DevExpress solleva l'evento UI Automation "fuoco cambiato" da
  // ogni vista che cambia riga o colonna (DoFocusedRecordChanged e
  // FocusedItemChanged chiamano UIANotifyFocusedCellChanged), senza guardare
  // se la griglia ha il fuoco di Windows. In una form master-dettaglio, a ogni
  // freccia nella griglia principale le griglie di dettaglio cambiano riga
  // anche loro e Narrator legge per ultima la loro cella ("Utenze elenco, Id
  // Utenza, ..."), coprendo la riga su cui l'utente si trova (provato con
  // Narrator il 2026-11-12 su Intestatari di WT). DevExpress non offre un
  // modo di filtrare l'evento per singola griglia: l'unico interruttore,
  // dxUIAutomationEnabled, spegne tutto.
  //
  // Come: queste sottoclassi ridefiniscono UIANotifyFocusedCellChanged
  // (protected virtual) e lo lasciano passare solo se la vista e' quella col
  // fuoco della griglia e la griglia ha il fuoco di Windows (gli stessi
  // criteri che DevExpress usa per disegnare la riga col fuoco). Le viste
  // nascono nei .dfm (frame TzDbView, form scritte a mano) con la classe
  // DevExpress: invece di toccare i .dfm, AgganciaVista cambia la classe
  // dell'oggetto gia' creato in quella derivata (CambiaClasseVista).
  //
  // Vincolo: le sottoclassi NON devono dichiarare campi, ne' propri ne'
  // ereditati da altre classi intermedie: l'oggetto e' stato allocato con la
  // dimensione della classe DevExpress, e il cambio di classe e' sicuro solo
  // se le due dimensioni sono uguali (CambiaClasseVista lo controlla con
  // InstanceSize). is e as continuano a funzionare perche' la sottoclasse
  // discende dall'originale; le viste di dettaglio clonate da DevExpress
  // nascono con ClassType, quindi gia' filtrate.
  TVistaTabellaFiltrata = class(TcxGridTableView)
  protected
    procedure UIANotifyFocusedCellChanged; override;
  end;

  TVistaTabellaDBFiltrata = class(TcxGridDBTableView)
  protected
    procedure UIANotifyFocusedCellChanged; override;
  end;

  // Unico oggetto che riceve Screen.OnActiveControlChange: i gestori di evento
  // devono essere metodi di istanza (AGENTS.md, sezione 4 punto 7).
  TGestoreNomiAccessibili = class(TComponent)
  private
    FGestorePrecedente: TNotifyEvent;
    FUltimaForm: TCustomForm;
    FUltimoConteggio: Integer;
    // Viste a cui e' stato assegnato CalcolaProprietaRiga: alla distruzione
    // del gestore si sganciano, perche' la sezione finalization di questa
    // unit gira prima di quella di Vcl.Forms, con le form ancora vive.
    FVisteAgganciate: TList<TcxGridTableView>;
    // Viste a cui e' stata cambiata la classe (CambiaClasseVista), con la
    // classe originale: alla distruzione del gestore tornano com'erano.
    FVisteFiltrate: TDictionary<TcxGridTableView, TClass>;
    procedure ControlloAttivoCambiato(Sender: TObject);
    procedure CambiaClasseVista(const Vista: TcxGridTableView);
    procedure ImpostaUltimaForm(const Form: TCustomForm);
  public
    // Assegna CalcolaProprietaRiga alla vista, se non ha gia' un calcolo suo.
    function AgganciaVista(const Vista: TcxGridTableView): Boolean;
    // Gestore di TcxGridTableView.Automation.OnCalculateRowProperty: nome
    // della riga dati quando il lettore di schermo lo chiede.
    procedure CalcolaProprietaRiga(ARow: TcxGridDataRow; AProperty: TdxAutomationProperty;
      AProperties: TdxAutomationProperties);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
    procedure Aggancia;
  end;

var
  Gestore: TGestoreNomiAccessibili = nil;
  ContatoreNomi: Integer = 0;

const
  // Distanze in pixel per riconoscere l'etichetta accanto a un editor.
  DistanzaMassimaSinistra = 220;
  TolleranzaRiga = 4;
  DistanzaMassimaSopra = 24;
  TolleranzaColonna = 16;

function TestoPulito(const Testo: string): string;
begin
  Result := StripHotkey(Testo).Trim;
  while Result.EndsWith(':') or Result.EndsWith('.') do
    Result := Result.Substring(0, Length(Result) - 1).TrimRight;
end;

function TestoDaProprieta(const Oggetto: TObject; const Proprieta: string): string;
begin
  Result := '';
  if Assigned(Oggetto) and IsPublishedProp(Oggetto, Proprieta) and
    (PropType(Oggetto, Proprieta) in [tkString, tkLString, tkWString, tkUString]) then
    Result := GetStrProp(Oggetto, Proprieta);
end;

function OggettoDaProprieta(const Oggetto: TObject; const Proprieta: string): TObject;
begin
  Result := nil;
  if Assigned(Oggetto) and IsPublishedProp(Oggetto, Proprieta) and
    (PropType(Oggetto, Proprieta) = tkClass) then
    Result := GetObjectProp(Oggetto, Proprieta);
end;

function EtichettaVisibile(const Controllo: TControl): Boolean;
begin
  Result := ((Controllo is TCustomLabel) or (Controllo is TcxCustomLabel)) and
    Controllo.Visible and not TestoPulito(TestoDaProprieta(Controllo, 'Caption')).IsEmpty;
end;

// Voci di layout ed etichette con FocusControl dei componenti posseduti da
// Proprietario (form o frame), e dei frame che contiene.
procedure RaccogliFontiNome(const Proprietario: TComponent; const Fonti: TFontiNome);
var
  Indice: Integer;
  Componente: TComponent;
  Collegato: TObject;
  Testo: string;
begin
  for Indice := 0 to Proprietario.ComponentCount - 1 do
  begin
    Componente := Proprietario.Components[Indice];

    if Componente is TdxLayoutItem then
    begin
      if Assigned(TdxLayoutItem(Componente).Control) then
      begin
        Testo := TestoPulito(TdxLayoutItem(Componente).CaptionOptions.Text);
        if not Testo.IsEmpty and not Fonti.ContainsKey(TdxLayoutItem(Componente).Control) then
          Fonti.Add(TdxLayoutItem(Componente).Control, Testo);
      end;
    end
    else
      if (Componente is TCustomLabel) or (Componente is TcxCustomLabel) then
      begin
        Collegato := OggettoDaProprieta(Componente, 'FocusControl');
        if Collegato is TControl then
        begin
          Testo := TestoPulito(TestoDaProprieta(Componente, 'Caption'));
          if not Testo.IsEmpty and not Fonti.ContainsKey(TControl(Collegato)) then
            Fonti.Add(TControl(Collegato), Testo);
        end;
      end
      else
        if Componente is TCustomFrame then
          RaccogliFontiNome(Componente, Fonti);
  end;
end;

// Etichetta a sinistra sulla stessa riga dell'editor, o subito sopra.
function NomeDaEtichettaVicina(const Editor: TControl): string;
var
  Indice: Integer;
  Vicino: TControl;
  Distanza: Integer;
  MigliorDistanza: Integer;
  CentroVicino: Integer;
begin
  Result := '';
  if not Assigned(Editor.Parent) then
    Exit;

  MigliorDistanza := MaxInt;
  for Indice := 0 to Editor.Parent.ControlCount - 1 do
  begin
    Vicino := Editor.Parent.Controls[Indice];
    if (Vicino = Editor) or not EtichettaVisibile(Vicino) then
      Continue;
    CentroVicino := Vicino.Top + Vicino.Height div 2;
    if (Vicino.Left + Vicino.Width <= Editor.Left + TolleranzaRiga) and
      (CentroVicino >= Editor.Top - TolleranzaRiga) and
      (CentroVicino <= Editor.Top + Editor.Height + TolleranzaRiga) then
    begin
      Distanza := Editor.Left - (Vicino.Left + Vicino.Width);
      if (Distanza <= DistanzaMassimaSinistra) and (Distanza < MigliorDistanza) then
      begin
        MigliorDistanza := Distanza;
        Result := TestoPulito(TestoDaProprieta(Vicino, 'Caption'));
      end;
    end;
  end;
  if not Result.IsEmpty then
    Exit;

  for Indice := 0 to Editor.Parent.ControlCount - 1 do
  begin
    Vicino := Editor.Parent.Controls[Indice];
    if (Vicino = Editor) or not EtichettaVisibile(Vicino) then
      Continue;
    Distanza := Editor.Top - (Vicino.Top + Vicino.Height);
    if (Distanza >= -TolleranzaRiga) and (Distanza <= DistanzaMassimaSopra) and
      (Abs(Vicino.Left - Editor.Left) <= TolleranzaColonna) and (Distanza < MigliorDistanza) then
    begin
      MigliorDistanza := Distanza;
      Result := TestoPulito(TestoDaProprieta(Vicino, 'Caption'));
    end;
  end;
end;

function NomeDaCampo(const Editor: TcxCustomEdit): string;
var
  Collegamento: TcxEditDataBinding;
  Campo: TField;
begin
  Result := '';
  Collegamento := TcxCustomEditAccesso(Editor).DataBinding;
  if not (Collegamento is TcxDBEditDataBinding) then
    Exit;
  Campo := TcxDBEditDataBinding(Collegamento).Field;
  if Assigned(Campo) and not SameText(Campo.DisplayLabel, Campo.FieldName) then
    Result := TestoPulito(Campo.DisplayLabel);
end;

function NomeDelControllo(const Controllo: TControl; const Fonti: TFontiNome): string;
begin
  Result := '';
  if Assigned(Fonti) and Fonti.TryGetValue(Controllo, Result) then
    Exit;
  Result := NomeDaEtichettaVicina(Controllo);
  if Result.IsEmpty then
    Result := TestoPulito(GetShortHint(Controllo.Hint));
  if Result.IsEmpty and (Controllo is TcxCustomEdit) then
    Result := NomeDaCampo(TcxCustomEdit(Controllo));
end;

procedure AssegnaNome(const Automazione: TdxAutomationElementSettings; const Nome: string);
begin
  if Assigned(Automazione) and not Nome.IsEmpty and Automazione.Name.IsEmpty and
    not Assigned(Automazione.NamedBy) then
  begin
    Automazione.Name := Nome;
    Inc(ContatoreNomi);
  end;
end;

function NomeDelTipoDiPulsante(const Pulsante: TcxEditButton): string;
begin
  case Pulsante.Kind of
    bkDown:
      Result := 'Apri elenco';
    bkEllipsis:
      Result := 'Scegli';
  else
    Result := 'Pulsante';
  end;
end;

procedure ApplicaNomiPulsantiEditor(const Editor: TcxCustomEdit; const NomeEditor: string);
var
  Pulsanti: TcxEditButtons;
  Pulsante: TcxEditButton;
  Indice: Integer;
  Azione: TObject;
  Nome: string;
begin
  Pulsanti := TcxCustomEditPropertiesAccesso(Editor.ActiveProperties).Buttons;
  if not Assigned(Pulsanti) then
    Exit;

  for Indice := 0 to Pulsanti.Count - 1 do
  begin
    Pulsante := Pulsanti[Indice];
    if not Pulsante.Visible or not TestoPulito(Pulsante.Caption).IsEmpty or
      not Pulsante.Automation.Name.IsEmpty then
      Continue;

    Nome := TestoPulito(GetShortHint(Pulsante.Hint));
    if Nome.IsEmpty then
    begin
      Azione := OggettoDaProprieta(Pulsante, 'Action');
      if Azione is TCustomAction then
      begin
        Nome := TestoPulito(TCustomAction(Azione).Caption);
        if Nome.IsEmpty then
          Nome := TestoPulito(GetShortHint(TCustomAction(Azione).Hint));
      end;
    end;
    if Nome.IsEmpty then
    begin
      Nome := NomeDelTipoDiPulsante(Pulsante);
      if not NomeEditor.IsEmpty then
        Nome := Nome + ' ' + NomeEditor;
    end;
    AssegnaNome(Pulsante.Automation, Nome);
  end;
end;

procedure ApplicaNomeEditor(const Editor: TcxCustomEdit; const Fonti: TFontiNome);
var
  Automazione: TdxAutomationElementSettings;
  NomeEditor: string;
begin
  // Editor dentro una griglia o un albero: la cella prende gia' il nome della
  // colonna (UseColumnNameAsCellName). Editor con RepositoryItem: le Properties
  // sono condivise con altri editor, un nome varrebbe per tutti.
  if Editor.IsInplace or Assigned(TcxCustomEditAccesso(Editor).RepositoryItem) then
    Exit;

  Automazione := Editor.ActiveProperties.Automation;
  if not Assigned(Automazione) then
    Exit;

  // Caselle di spunta e simili leggono gia' la loro didascalia.
  NomeEditor := TestoPulito(TestoDaProprieta(Editor, 'Caption'));
  if NomeEditor.IsEmpty then
  begin
    NomeEditor := TestoPulito(Automazione.Name);
    if NomeEditor.IsEmpty and not Assigned(Automazione.NamedBy) then
    begin
      NomeEditor := NomeDelControllo(Editor, Fonti);
      AssegnaNome(Automazione, NomeEditor);
    end;
  end;

  ApplicaNomiPulsantiEditor(Editor, NomeEditor);
end;

procedure ApplicaNomePulsante(const Pulsante: TcxCustomButton);
var
  Nome: string;
begin
  if not TestoPulito(TestoDaProprieta(Pulsante, 'Caption')).IsEmpty then
    Exit;
  Nome := TestoPulito(GetShortHint(Pulsante.Hint));
  if Nome.IsEmpty and (Pulsante.Action is TCustomAction) then
    Nome := TestoPulito(GetShortHint(TCustomAction(Pulsante.Action).Hint));
  AssegnaNome(TcxCustomButtonAccesso(Pulsante).Automation, Nome);
end;

procedure ApplicaNomiBarre(const Proprietario: TComponent);
var
  Indice: Integer;
  Voce: Integer;
  Componente: TComponent;
  Barre: TdxBarManager;
  Elemento: TdxBarItem;
begin
  for Indice := 0 to Proprietario.ComponentCount - 1 do
  begin
    Componente := Proprietario.Components[Indice];
    if not (Componente is TdxBarManager) then
      Continue;
    Barre := TdxBarManager(Componente);
    for Voce := 0 to Barre.ItemCount - 1 do
    begin
      Elemento := Barre.Items[Voce];
      if TestoPulito(Elemento.Caption).IsEmpty then
        AssegnaNome(Elemento.Automation, TestoPulito(GetShortHint(Elemento.Hint)));
    end;
  end;
end;

// ---------------------------------------------------------------------------
// Griglie: nome della vista e nome della riga
// ---------------------------------------------------------------------------

const
  // Etichetta del titolo nel frame della griglia LZ (TzDbView di zBase): si
  // cerca per nome, cosi' questa unit non dipende da zBase.
  NomeEtichettaTitoloGriglia = 'Titolo';
  // Colonne lette nel nome della riga: poche, perche' Narrator le ripete a ogni
  // freccia; le altre si leggono spostandosi sulle celle.
  ColonneNelNomeRiga = 2;

function GestoreCorrente: TGestoreNomiAccessibili;
begin
  if not Assigned(Gestore) then
    Gestore := TGestoreNomiAccessibili.Create(nil);
  Result := Gestore;
end;

// Titolo della griglia LZ: il primo frame che contiene la griglia e ha
// l'etichetta Titolo. Il frame TzDbView la valorizza col titolo della vista
// nel dizionario anche quando la barra del titolo e' nascosta.
function NomeDaTitoloGriglia(const Griglia: TControl): string;
var
  Corrente: TControl;
  Etichetta: TComponent;
begin
  Result := '';
  Corrente := Griglia.Parent;
  while Assigned(Corrente) and not (Corrente is TCustomForm) do
  begin
    if Corrente is TCustomFrame then
    begin
      Etichetta := Corrente.FindComponent(NomeEtichettaTitoloGriglia);
      if (Etichetta is TcxCustomLabel) or (Etichetta is TCustomLabel) then
        Result := TestoPulito(TestoDaProprieta(Etichetta, 'Caption'));
      Exit;
    end;
    Corrente := Corrente.Parent;
  end;
end;

// Voce di layout che contiene il controllo, se c'e'.
function VoceDiLayout(const Controllo: TControl): TdxLayoutItem;
var
  Proprietario: TComponent;
  Indice: Integer;
begin
  Result := nil;
  Proprietario := Controllo.Owner;
  if not Assigned(Proprietario) then
    Exit;
  for Indice := 0 to Proprietario.ComponentCount - 1 do
    if (Proprietario.Components[Indice] is TdxLayoutItem) and
      (TdxLayoutItem(Proprietario.Components[Indice]).Control = Controllo) then
      Exit(TdxLayoutItem(Proprietario.Components[Indice]));
end;

// Primo gruppo di layout con titolo visibile sopra la voce.
function NomeDaGruppoDiLayout(const Voce: TdxLayoutItem): string;
var
  Gruppo: TdxCustomLayoutGroup;
begin
  Result := '';
  Gruppo := Voce.Parent;
  while Assigned(Gruppo) do
  begin
    if Gruppo.CaptionOptions.Visible then
    begin
      Result := TestoPulito(Gruppo.CaptionOptions.Text);
      if not Result.IsEmpty then
        Exit;
    end;
    Gruppo := Gruppo.Parent;
  end;
end;

// Contenitore della griglia, risalendo fino alla form: voce di layout (anche
// del frame che contiene la griglia), gruppo di layout, scheda, riquadro.
function NomeDalContenitore(const Griglia: TControl; const Fonti: TFontiNome): string;
var
  Corrente: TControl;
  Voce: TdxLayoutItem;
begin
  Result := '';
  Corrente := Griglia;
  while Assigned(Corrente) and not (Corrente is TCustomForm) do
  begin
    if Assigned(Fonti) and Fonti.TryGetValue(Corrente, Result) then
      Exit;

    Voce := VoceDiLayout(Corrente);
    if Assigned(Voce) then
    begin
      Result := NomeDaGruppoDiLayout(Voce);
      if not Result.IsEmpty then
        Exit;
    end;

    if (Corrente is TTabSheet) or (Corrente is TcxTabSheet) or
      (Corrente is TCustomGroupBox) or (Corrente is TcxCustomGroupBox) then
    begin
      Result := TestoPulito(TestoDaProprieta(Corrente, 'Caption'));
      if not Result.IsEmpty then
        Exit;
    end;

    Corrente := Corrente.Parent;
  end;
end;

function NomeDellaVista(const Griglia: TcxCustomGrid; const Fonti: TFontiNome): string;
var
  Form: TCustomForm;
begin
  Result := NomeDaTitoloGriglia(Griglia);
  if Result.IsEmpty then
    Result := NomeDalContenitore(Griglia, Fonti);
  if Result.IsEmpty then
  begin
    Form := GetParentForm(Griglia, False);
    if Assigned(Form) then
      Result := TestoPulito(Form.Caption);
  end;
end;

// Colonna che e' solo un identificativo numerico: titolo "Id", "ID", "Id
// Evento", "Id_Utenza", "IdUtenza" e valore fatto di sole cifre, con i
// separatori delle migliaia ("1.163.180"), o vuoto.
function ColonnaIdentificativo(const Colonna: TcxGridColumn; const Valore: string): Boolean;
var
  Titolo: string;
  Carattere: Char;
begin
  Titolo := TestoPulito(Colonna.Caption);
  Result := (Length(Titolo) >= 2) and SameText(Titolo.Substring(0, 2), 'Id') and
    ((Length(Titolo) = 2) or CharInSet(Titolo[3], [' ', '_', 'A'..'Z']));
  if not Result then
    Exit;
  for Carattere in Valore.Trim do
    if not CharInSet(Carattere, ['0'..'9', '.', ',', ' ']) and
      (Carattere <> FormatSettings.ThousandSeparator) then
      Exit(False);
end;

// Posizione della riga: "Riga x di y" quando la griglia ha tutti i record,
// "Riga x" in modalita' griglia (GridMode, usata dalle griglie LZ), dove la
// griglia tiene solo una parte dei record e il totale non e' noto: li' la
// posizione e' quella del record corrente del dataset, quindi solo per la
// riga col fuoco, che e' quella annunciata. Niente posizione nelle viste
// raggruppate, dove le righe contano anche le intestazioni dei gruppi e
// DevExpress da' gia' la posizione nel gruppo.
function PosizioneDellaRiga(const Vista: TcxGridTableView; const Riga: TcxGridDataRow): string;
var
  Controller: TObject;
  DataSet: TDataSet;
begin
  Result := '';
  if Vista.DataController.Groups.GroupingItemCount > 0 then
    Exit;

  if not Vista.DataController.IsGridMode then
    Exit(Format('Riga %d di %d', [Riga.Index + 1, Vista.ViewData.RowCount]));

  // Il controller delle viste DB (TcxGridDBDataController) discende da
  // TcxDBDataController, non da TcxGridDataController: si passa da TObject.
  Controller := Vista.DataController;
  if not Riga.Focused or not (Controller is TcxDBDataController) then
    Exit;
  DataSet := TcxDBDataController(Controller).DataSet;
  if Assigned(DataSet) and DataSet.Active and (DataSet.RecNo > 0) then
    Result := Format('Riga %d', [DataSet.RecNo]);
end;

function NomeDellaRiga(const Riga: TcxGridDataRow): string;
var
  Vista: TcxGridTableView;
  Indice: Integer;
  Colonna: TcxGridColumn;
  Valore: string;
  Parti: TStringList;
  Posizione: string;
begin
  Result := '';
  if not (Riga.GridView is TcxGridTableView) then
    Exit;
  Vista := TcxGridTableView(Riga.GridView);

  Parti := TStringList.Create;
  try
    for Indice := 0 to Vista.VisibleColumnCount - 1 do
    begin
      Colonna := Vista.VisibleColumns[Indice];
      Valore := Riga.DisplayTexts[Colonna.Index].Trim;
      if ColonnaIdentificativo(Colonna, Valore) then
        Continue;
      if Valore.IsEmpty then
        Valore := 'vuoto';
      Parti.Add(TestoPulito(Colonna.Caption) + ': ' + Valore);
      if Parti.Count >= ColonneNelNomeRiga then
        Break;
    end;
    Result := string.Join(', ', Parti.ToStringArray);
  finally
    Parti.Free;
  end;

  Posizione := PosizioneDellaRiga(Vista, Riga);
  if Posizione.IsEmpty then
    Exit;
  if Result.IsEmpty then
    Result := Posizione
  else
    Result := Posizione + ': ' + Result;
end;

procedure ApplicaNomiGriglia(const Griglia: TcxCustomGrid; const Fonti: TFontiNome);
var
  Indice: Integer;
  Vista: TcxGridTableView;
  NomeVista: string;
begin
  NomeVista := '';
  for Indice := 0 to Griglia.ViewCount - 1 do
  begin
    if not (Griglia.Views[Indice] is TcxGridTableView) then
      Continue;
    Vista := TcxGridTableView(Griglia.Views[Indice]);

    // Le viste di dettaglio hanno gia' il loro nome in Level.Caption.
    if Assigned(Vista.Level) and TestoPulito(TcxGridLevel(Vista.Level).Caption).IsEmpty then
    begin
      if NomeVista.IsEmpty then
        NomeVista := NomeDellaVista(Griglia, Fonti);
      AssegnaNome(Vista.Automation, NomeVista);
    end;

    // Un calcolo gia' assegnato dal programma non si sostituisce. Il nome
    // della riga conta come nome assegnato una volta per vista.
    if GestoreCorrente.AgganciaVista(Vista) then
      Inc(ContatoreNomi);
  end;
end;

procedure ApplicaNomiRicorsivo(const Controllo: TControl; const Fonti: TFontiNome);
var
  Indice: Integer;
begin
  if Controllo is TcxCustomEdit then
  begin
    ApplicaNomeEditor(TcxCustomEdit(Controllo), Fonti);
    // I figli di un editor sono le sue parti interne (campo di testo).
    Exit;
  end;

  if Controllo is TcxCustomGrid then
  begin
    ApplicaNomiGriglia(TcxCustomGrid(Controllo), Fonti);
    // I figli della griglia sono le sue viste e gli editor delle celle, che
    // prendono il nome della colonna.
    Exit;
  end;

  if Controllo is TcxCustomButton then
    ApplicaNomePulsante(TcxCustomButton(Controllo));

  if (Controllo is TCustomForm) or (Controllo is TCustomFrame) then
    ApplicaNomiBarre(Controllo);

  if Controllo is TWinControl then
    for Indice := 0 to TWinControl(Controllo).ControlCount - 1 do
      ApplicaNomiRicorsivo(TWinControl(Controllo).Controls[Indice], Fonti);
end;

function ProprietarioDelleFonti(const Controllo: TControl): TComponent;
begin
  Result := GetParentForm(Controllo, False);
  if not Assigned(Result) then
    Result := Controllo.Owner;
end;

procedure ApplicaNomiAccessibili(const Radice: TControl);
var
  Fonti: TFontiNome;
  Proprietario: TComponent;
begin
  if not Assigned(Radice) then
    Exit;
  Fonti := TFontiNome.Create;
  try
    if Radice is TCustomForm then
      Proprietario := Radice
    else
      Proprietario := ProprietarioDelleFonti(Radice);
    if Assigned(Proprietario) then
      RaccogliFontiNome(Proprietario, Fonti);
    ApplicaNomiRicorsivo(Radice, Fonti);
  finally
    Fonti.Free;
  end;
end;

function NomiAccessibiliAssegnati: Integer;
begin
  Result := ContatoreNomi;
end;

// Il controllo che ha il fuoco puo' essere la parte interna di un editor
// DevExpress (il campo di testo) o di una griglia (la vista, l'editor della
// cella): si risale all'editor o alla griglia.
function EditorDelControllo(const Controllo: TControl): TControl;
var
  Corrente: TControl;
begin
  Result := Controllo;
  Corrente := Controllo;
  while Assigned(Corrente) do
  begin
    if (Corrente is TcxCustomEdit) and not TcxCustomEdit(Corrente).IsInplace then
      Exit(Corrente);
    if Corrente is TcxCustomGrid then
      Exit(Corrente);
    if Corrente is TCustomForm then
      Break;
    Corrente := Corrente.Parent;
  end;
end;

{ TVistaTabellaFiltrata, TVistaTabellaDBFiltrata }

// Vero se l'utente sta usando proprio questa vista: e' la vista col fuoco
// della sua griglia (conta per le viste di dettaglio dentro la stessa
// griglia) e la griglia ha il fuoco di Windows.
function VistaUsataDallUtente(const Vista: TcxCustomGridView): Boolean;
begin
  Result := Vista.Focused and Vista.IsControlFocused;
end;

procedure TVistaTabellaFiltrata.UIANotifyFocusedCellChanged;
begin
  if VistaUsataDallUtente(Self) then
    inherited;
end;

procedure TVistaTabellaDBFiltrata.UIANotifyFocusedCellChanged;
begin
  if VistaUsataDallUtente(Self) then
    inherited;
end;

// Classe filtrata corrispondente a quella DevExpress della vista, nil se la
// vista e' di un'altra classe (a bande, derivata dal programma): quelle non
// si toccano, perche' non sappiamo che cosa ridefiniscono.
function ClasseFiltrata(const Vista: TcxGridTableView): TClass;
begin
  if Vista.ClassType = TcxGridDBTableView then
    Result := TVistaTabellaDBFiltrata
  else if Vista.ClassType = TcxGridTableView then
    Result := TVistaTabellaFiltrata
  else
    Result := nil;
end;

{ TGestoreNomiAccessibili }

procedure TGestoreNomiAccessibili.CambiaClasseVista(const Vista: TcxGridTableView);
var
  Nuova: TClass;
begin
  // ClasseFiltrata e' nil anche per una vista gia' cambiata, perche' la sua
  // classe non e' piu' esattamente quella DevExpress.
  Nuova := ClasseFiltrata(Vista);
  if not Assigned(Nuova) or (Nuova.InstanceSize <> Vista.ClassType.InstanceSize) then
    Exit;
  if not Assigned(FVisteFiltrate) then
    FVisteFiltrate := TDictionary<TcxGridTableView, TClass>.Create;
  FVisteFiltrate.Add(Vista, Vista.ClassType);
  // Il primo puntatore dell'oggetto e' la sua classe (tabella dei metodi
  // virtuali): sostituirlo cambia la classe senza ricreare l'oggetto.
  PPointer(Vista)^ := Pointer(Nuova);
  Vista.FreeNotification(Self);
end;

destructor TGestoreNomiAccessibili.Destroy;
var
  Vista: TcxGridTableView;
  Filtrata: TPair<TcxGridTableView, TClass>;
begin
  if Assigned(FVisteFiltrate) then
  begin
    for Filtrata in FVisteFiltrate do
    begin
      Filtrata.Key.RemoveFreeNotification(Self);
      // Si rimette la classe originale solo se nel frattempo nessuno l'ha
      // cambiata di nuovo.
      if (Filtrata.Key.ClassType = TVistaTabellaFiltrata) or
        (Filtrata.Key.ClassType = TVistaTabellaDBFiltrata) then
        PPointer(Filtrata.Key)^ := Pointer(Filtrata.Value);
    end;
    FreeAndNil(FVisteFiltrate);
  end;
  if Assigned(FVisteAgganciate) then
  begin
    for Vista in FVisteAgganciate do
    begin
      Vista.RemoveFreeNotification(Self);
      if TMethod(Vista.Automation.OnCalculateRowProperty).Data = Pointer(Self) then
        Vista.Automation.OnCalculateRowProperty := nil;
    end;
    FreeAndNil(FVisteAgganciate);
  end;
  ImpostaUltimaForm(nil);
  if Assigned(Screen) and (TMethod(Screen.OnActiveControlChange).Data = Pointer(Self)) then
    Screen.OnActiveControlChange := FGestorePrecedente;
  inherited;
end;

procedure TGestoreNomiAccessibili.Aggancia;
begin
  if TMethod(Screen.OnActiveControlChange).Data = Pointer(Self) then
    Exit;
  FGestorePrecedente := Screen.OnActiveControlChange;
  Screen.OnActiveControlChange := ControlloAttivoCambiato;
end;

procedure TGestoreNomiAccessibili.ImpostaUltimaForm(const Form: TCustomForm);
begin
  if FUltimaForm = Form then
    Exit;
  if Assigned(FUltimaForm) then
    FUltimaForm.RemoveFreeNotification(Self);
  FUltimaForm := Form;
  if Assigned(FUltimaForm) then
    FUltimaForm.FreeNotification(Self);
end;

procedure TGestoreNomiAccessibili.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation = opRemove then
  begin
    if AComponent = FUltimaForm then
      FUltimaForm := nil;
    if Assigned(FVisteAgganciate) and (AComponent is TcxGridTableView) then
      FVisteAgganciate.Remove(TcxGridTableView(AComponent));
    if Assigned(FVisteFiltrate) and (AComponent is TcxGridTableView) then
      FVisteFiltrate.Remove(TcxGridTableView(AComponent));
  end;
end;

function TGestoreNomiAccessibili.AgganciaVista(const Vista: TcxGridTableView): Boolean;
begin
  // L'annuncio del cambio di cella si filtra anche sulle viste che hanno gia'
  // un calcolo del nome della riga del programma.
  CambiaClasseVista(Vista);
  Result := not Assigned(Vista.Automation.OnCalculateRowProperty);
  if not Result then
    Exit;
  if not Assigned(FVisteAgganciate) then
    FVisteAgganciate := TList<TcxGridTableView>.Create;
  Vista.Automation.OnCalculateRowProperty := CalcolaProprietaRiga;
  FVisteAgganciate.Add(Vista);
  Vista.FreeNotification(Self);
end;

procedure TGestoreNomiAccessibili.CalcolaProprietaRiga(ARow: TcxGridDataRow;
  AProperty: TdxAutomationProperty; AProperties: TdxAutomationProperties);
begin
  // Solo il nome, e solo se DevExpress non l'ha gia' composto (celle incluse
  // nel nome della riga accese dal programma).
  if not dxUIAutomationEnabled or (AProperty <> AProperties.Name) or
    not AProperties.Name.Value.IsEmpty then
    Exit;
  try
    AProperties.Name.Value := NomeDellaRiga(ARow);
  except
    // Un errore nel comporre il nome non deve arrivare al lettore di schermo
    // ne' all'utente: la riga resta senza nome, come prima. Non tocca lo
    // stato della griglia, che qui viene solo letta.
    on Exception do
      AProperties.Name.Value := '';
  end;
end;

procedure TGestoreNomiAccessibili.ControlloAttivoCambiato(Sender: TObject);
var
  Controllo: TControl;
  Form: TCustomForm;
begin
  if dxUIAutomationEnabled then
  begin
    Controllo := Screen.ActiveControl;
    if Assigned(Controllo) then
    begin
      Form := GetParentForm(Controllo, False);
      if Assigned(Form) and ((Form <> FUltimaForm) or (Form.ComponentCount <> FUltimoConteggio)) then
      begin
        // Form nuova, o form che ha creato componenti dopo l'ultima volta:
        // tutta la form, una volta.
        ApplicaNomiAccessibili(Form);
        ImpostaUltimaForm(Form);
        FUltimoConteggio := Form.ComponentCount;
      end
      else
        // Stessa form: solo il controllo che riceve il fuoco, che puo' essere
        // nato dopo (contenuti creati in esecuzione).
        ApplicaNomiAccessibili(EditorDelControllo(Controllo));
    end;
  end;

  if Assigned(FGestorePrecedente) then
    FGestorePrecedente(Sender);
end;

procedure AttivaNomiAccessibili;
begin
  if not Assigned(Gestore) then
    Gestore := TGestoreNomiAccessibili.Create(nil);
  Gestore.Aggancia;
end;

function AccessibilitaAttiva: Boolean;
begin
  Result := dxUIAutomationEnabled;
end;

function DescrizioneAccessibilita: string;
var
  Stato: string;
  Motivo: string;
begin
  if dxUIAutomationEnabled then
    Stato := 'UI Automation accesa'
  else
    Stato := 'UI Automation spenta';

  case ModoApplicato of
    maAttiva:
      Motivo := 'forzata da -accessibilita';
    maDisattiva:
      Motivo := 'forzata da -accessibilita:no';
  else
    if LettoreRilevato then
      Motivo := 'lettore di schermo rilevato'
    else
      if AccesaPerUtente then
        Motivo := 'richiesta dall''utente dopo l''accesso'
      else
        Motivo := 'nessun lettore di schermo rilevato';
  end;

  Result := Stato + ' (' + Motivo + ')';
end;

initialization

finalization
  FreeAndNil(Gestore);

end.
