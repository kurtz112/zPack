// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit zFb.GridServerFilter;

// Filtro e ordinamento di una griglia DevExpress applicati sul server.
//
// I filtri dalle intestazioni di colonna, il FilterBox e la finestra del
// filtro personalizzato non filtrano i record in memoria: il testo del filtro
// (FilterText di DevExpress) diventa la WHERE della SQL, e il dataset si
// riapre sul server. Lo stesso per l'ordinamento dalle intestazioni, che
// diventa ORDER BY.
//
// Nasce dal filtro di TzDbView (zBase\zDbView.Filter.pas e zDbView.pas,
// InternalFilterChanged), da cui prende tre cose:
// - l'adattatore degli operatori registrato per TzFbDataSet: IS NULL e
//   IS NOT NULL per i valori nulli, CONTAINING e NOT CONTAINING per "simile a"
//   e "contiene"; è identico a quello di zDbView, quindi se un programma
//   collega tutte e due le unit l'ordine di registrazione non cambia niente;
// - la formattazione dei valori: decimali col punto, date dd.mm.yyyy fra
//   apici;
// - la griglia in GridMode, con il filtro applicato in modo rinviato e mai
//   durante una modifica in corso (Mantis #269 di zDbView): con un record in
//   modifica la riapertura scarterebbe le modifiche, quindi si aspetta che il
//   dataset torni in consultazione.
//
// TzDbView invece non si porta: dipende da TzSystem, TzDataController e
// SmartInspect. Qui la SQL è libera (editor SQL), quindi non si aggiunge la
// condizione alla WHERE principale, che si rompe con alias, GROUP BY e UNION:
// la SQL originale si conserva a parte e si avvolge,
//   SELECT * FROM (<sql originale>) ZFB_FILTRO WHERE <filtro> ORDER BY <...>
// con i nomi di colonna del risultato (IgnoreOrigin vero). Con filtro e
// ordinamento vuoti torna la SQL originale. Per una SELECT * FROM <tabella>
// senza clausole c'è il modo mfsWherePrincipale, che aggiunge WHERE e
// ORDER BY in coda: FireDAC riconosce ancora la tabella da aggiornare e la
// griglia resta modificabile.
//
// Le tendine dei valori dei filtri di colonna: in GridMode DevExpress non ne
// mostra nessuno (solo Tutti, Personalizzato, Vuoti, Non vuoti). Si leggono
// dal server, con un costo limitato: i valori distinti della colonna fra i
// primi LIMITE_RECORD_VALORI record della SQL originale, al massimo
// LIMITE_VALORI. Una SELECT DISTINCT sull'intera tabella costerebbe una
// lettura completa a ogni apertura della tendina; su una tabella piccola i
// valori sono comunque tutti. I totali del piede valgono per i record
// caricati.
//
// Non dipende da zFbExpert, da zDbView né da TzSystem; non mostra messaggi:
// gli errori di riapertura arrivano a OnErrore, dopo che la SQL originale è
// stata rimessa.
//
// Modifica (2026-11-17, rilascio 043): prima di rileggere si chiede a
// OnConsentiRilettura, che l'ospite usa per la domanda Sì/No/Annulla sulle
// modifiche ai dati in sospeso (rilette, la griglia mostrerebbe i valori già
// confermati). Con Consenti falso il dataset non si riapre, e filtro e
// ordinamento della griglia tornano quelli dell'ultima lettura: prima si
// rileggeva senza chiedere.

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Variants,
  Data.DB,
  dxCore,
  cxFilter,
  cxCustomData,
  cxDBData,
  cxGridCustomTableView,
  cxGridDBTableView,
  FireDAC.Comp.Client;

const
  // messaggio con cui il filtro rimanda la riapertura a dopo l'evento della
  // griglia che l'ha chiesta
  WM_ZFB_FILTRO_SERVER = WM_USER + 7302;

  // tendine dei valori: record letti al massimo e valori mostrati al massimo
  LIMITE_RECORD_VALORI = 1000;
  LIMITE_VALORI = 200;

type
  // mfsAvvolgiSql: SQL qualunque, avvolta in una tabella derivata;
  // mfsWherePrincipale: SQL della forma SELECT ... FROM <tabella> senza WHERE,
  // GROUP BY, ORDER BY né UNION, a cui WHERE e ORDER BY si aggiungono in coda
  TzFbModoFiltroServer = (mfsAvvolgiSql, mfsWherePrincipale);

  TzFbErroreFiltroServerEvent = procedure(Sender: TObject; const Messaggio: string) of object;
  // Consenti arriva vero; falso = non rileggere (rilascio 043)
  TzFbConsentiRiletturaEvent = procedure(Sender: TObject; var Consenti: Boolean) of object;

  // ordinamento di una colonna, per rimetterlo com'era (rilascio 043)
  TzFbOrdineColonna = record
    Colonna: Integer;
    Verso: TcxDataSortOrder;
    Posizione: Integer;
  end;

  TzFbGridServerFilter = class(TComponent)
  private
    FView: TcxGridDBTableView;
    FDataSet: TFDQuery;
    FModo: TzFbModoFiltroServer;
    FSqlOriginale: string;
    FSqlApplicata: string;
    // tabella da aggiornare letta dai campi della SQL originale: con la SQL
    // avvolta FireDAC non la riconosce da solo
    FTabellaAggiornamento: string;
    FFinestra: HWND;
    FMessaggioInCoda: Boolean;
    // filtro chiesto durante una modifica: si applica al ritorno in
    // consultazione
    FInSospeso: Boolean;
    FSospensioni: Integer;
    FStatoPrecedente: TNotifyEvent;
    FDataSourceAgganciato: TDataSource;
    FOnErrore: TzFbErroreFiltroServerEvent;
    FOnRiaperto: TNotifyEvent;
    FOnConsentiRilettura: TzFbConsentiRiletturaEvent;
    // filtro e ordinamento dell'ultima lettura (rilascio 043): ci si torna
    // quando l'ospite non consente di rileggere
    FFiltroApplicato: TMemoryStream;
    FOrdineApplicato: TArray<TzFbOrdineColonna>;

    procedure RicordaApplicati;
    procedure RimettiApplicati;
    procedure FiltroCambiato(Sender: TObject);
    procedure OrdinamentoCambiato(Sender: TObject);
    procedure StatoCambiato(Sender: TObject);
    procedure FormattaValore(Sender: TcxDBDataFilterCriteria; AItem: TcxFilterCriteriaItem; const AValue: Variant; var ADisplayValue: string);
    procedure ValoriTendina(Sender: TcxFilterCriteria; AItemIndex: Integer; AValueList: TcxDataFilterValueList);
    procedure GestisciMessaggio(var Message: TMessage);
    procedure Rinvia;
    function TestoFiltro: string;
    function TestoRamo(Ramo: TcxFilterCriteriaItemList): string;
    function TestoCondizione(Condizione: TcxFilterCriteriaItem): string;
    function TestoOrdinamento: string;
    function TabellaDiOrigine: string;
    function GetAttivo: Boolean;
    procedure AgganciaEventi;
    procedure SganciaEventi;
    // rimette la SQL originale; restituisce il testo dell'errore se neanche
    // quella si riapre
    function RimettiOriginale: string;
  protected
    // il dataset può essere distrutto prima del filtro (lo possiede la
    // finestra): da lì in poi non si tocca più
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent; aView: TcxGridDBTableView); reintroduce;
    destructor Destroy; override;

    // Da chiamare con il dataset già aperto sulla SQL originale e agganciato
    // alla vista. Mette la vista in GridMode e svuota filtro e ordinamento.
    procedure Attiva(aDataSet: TFDQuery; const SqlOriginale: string; Modo: TzFbModoFiltroServer);
    // Toglie GridMode e gli eventi; non riapre il dataset.
    procedure Disattiva;

    // Applica subito filtro e ordinamento correnti, senza aspettare il
    // messaggio rinviato. Non fa niente con un record in modifica.
    procedure Applica;

    // Sospende la riscrittura della SQL (esportazione, ricostruzione delle
    // colonne): i cambi di filtro e di ordinamento intanto si ignorano.
    procedure Sospendi;
    procedure Riprendi;

    // SQL risultante, senza toccare il dataset: serve anche alle prove.
    // SQL senza spazi e punti e virgola in coda
    class function PulisciSql(const Sql: string): string; static;
    class function ComponiSql(const SqlOriginale, Filtro, Ordine: string; Modo: TzFbModoFiltroServer): string; static;
    // Modifica (2026-11-17, rilascio 042): NomeSql non c'è più; il nome di
    // colonna per la SQL lo dà TzFbSqlNames.Quote (zFb.SqlNames), unica
    // implementazione della libreria
    // Testo con il nome di colonna Vecchio sostituito da Nuovo, fuori da
    // stringhe e identificatori fra virgolette
    class function SostituisciNome(const Testo, Vecchio, Nuovo: string): string; static;

    property Attivo: Boolean read GetAttivo;
    property View: TcxGridDBTableView read FView;
    property DataSet: TFDQuery read FDataSet;
    property SqlOriginale: string read FSqlOriginale;
    property SqlApplicata: string read FSqlApplicata;
    property OnErrore: TzFbErroreFiltroServerEvent read FOnErrore write FOnErrore;
    // dopo ogni riapertura riuscita o dopo il ritorno alla SQL originale
    property OnRiaperto: TNotifyEvent read FOnRiaperto write FOnRiaperto;
    // prima di ogni rilettura chiesta da filtro o ordinamento (rilascio 043)
    property OnConsentiRilettura: TzFbConsentiRiletturaEvent read FOnConsentiRilettura write FOnConsentiRilettura;
  end;

implementation

uses
  System.StrUtils,
  cxDBFilter,
  zFbDataSet,
  zFb.SqlNames;

// ---------------------------------------------------------------------------
// Operatori per la SQL di Firebird, come in zDbView.Filter
// ---------------------------------------------------------------------------

type
  TzFbFiltroContainingOperator = class(TcxFilterLikeOperator)
  public
    function FilterText: string; override;
  end;

  TzFbFiltroNotContainingOperator = class(TcxFilterNotLikeOperator)
  public
    function FilterText: string; override;
  end;

  TzFbFiltroServerOperatorAdapter = class(TcxDBFilterOperatorAdapter)
  public
    procedure PrepareOperatorClass(ASender: TObject; ADataSet: TDataSet; var AOperatorClass: TcxFilterOperatorClass); override;
  end;

  // accesso ai metodi protetti con cui DevExpress compone il testo di una
  // condizione (TestoCondizione): mai istanziate, solo per il cast
  TzFbFiltroCondizioneAccesso = class(TcxFilterCriteriaItem);
  TzFbFiltroOperatoreAccesso = class(TcxFilterOperator);

function TzFbFiltroContainingOperator.FilterText: string;
begin
  Result := 'CONTAINING';
end;

function TzFbFiltroNotContainingOperator.FilterText: string;
begin
  Result := 'NOT CONTAINING';
end;

procedure TzFbFiltroServerOperatorAdapter.PrepareOperatorClass(ASender: TObject; ADataSet: TDataSet; var AOperatorClass: TcxFilterOperatorClass);
begin
  if AOperatorClass.InheritsFrom(TcxFilterNotNullOperator) then
    AOperatorClass := TcxFilterSQLNotNullOperator
  else if AOperatorClass.InheritsFrom(TcxFilterNullOperator) then
    AOperatorClass := TcxFilterSQLNullOperator
  else if ASender is TcxFilterCriteriaItem then
    // stessa scelta di zDbView (Mantis 752 di Gesty): "simile a" e "contiene"
    // diventano CONTAINING, che in Firebird non distingue le maiuscole
    case TcxFilterCriteriaItem(ASender).OperatorKind of
      foLike, foContains:
        AOperatorClass := TzFbFiltroContainingOperator;
      foNotLike, foNotContains:
        AOperatorClass := TzFbFiltroNotContainingOperator;
    end;
end;

// ---------------------------------------------------------------------------
// TzFbGridServerFilter
// ---------------------------------------------------------------------------

constructor TzFbGridServerFilter.Create(aOwner: TComponent; aView: TcxGridDBTableView);
begin
  inherited Create(aOwner);

  Assert(Assigned(aView));

  FView := aView;
  FFinestra := System.Classes.AllocateHWnd(GestisciMessaggio);
  FFiltroApplicato := TMemoryStream.Create;
end;

destructor TzFbGridServerFilter.Destroy;
begin
  Disattiva;

  if FFinestra <> 0 then
    System.Classes.DeallocateHWnd(FFinestra);

  FreeAndNil(FFiltroApplicato);

  inherited;
end;

procedure TzFbGridServerFilter.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and (AComponent = FDataSet) then
  begin
    FDataSet := nil;

    SganciaEventi;

    FView.DataController.DataModeController.GridMode := False;
  end;
end;

function TzFbGridServerFilter.GetAttivo: Boolean;
begin
  Result := Assigned(FDataSet);
end;

procedure TzFbGridServerFilter.AgganciaEventi;
begin
  FView.DataController.Filter.OnChanged := FiltroCambiato;
  FView.DataController.Filter.OnFormatFilterTextValue := FormattaValore;
  FView.DataController.Filter.OnGetValueList := ValoriTendina;
  FView.DataController.OnSortingChanged := OrdinamentoCambiato;

  // il ritorno in consultazione si sente dal DataSource della vista; il
  // gestore che c'era si richiama
  FDataSourceAgganciato := FView.DataController.DataSource;

  if Assigned(FDataSourceAgganciato) then
  begin
    FStatoPrecedente := FDataSourceAgganciato.OnStateChange;
    FDataSourceAgganciato.OnStateChange := StatoCambiato;
  end;
end;

procedure TzFbGridServerFilter.SganciaEventi;
begin
  FView.DataController.Filter.OnChanged := nil;
  FView.DataController.Filter.OnFormatFilterTextValue := nil;
  FView.DataController.Filter.OnGetValueList := nil;
  FView.DataController.OnSortingChanged := nil;

  if Assigned(FDataSourceAgganciato) then
  begin
    FDataSourceAgganciato.OnStateChange := FStatoPrecedente;
    FDataSourceAgganciato := nil;
  end;

  FStatoPrecedente := nil;
end;

procedure TzFbGridServerFilter.Attiva(aDataSet: TFDQuery; const SqlOriginale: string; Modo: TzFbModoFiltroServer);
begin
  Disattiva;

  if not Assigned(aDataSet) then
    Exit;

  FDataSet := aDataSet;
  FDataSet.FreeNotification(Self);
  FModo := Modo;
  FSqlOriginale := SqlOriginale;
  FSqlApplicata := SqlOriginale;
  FInSospeso := False;
  FTabellaAggiornamento := '';

  if FModo = mfsAvvolgiSql then
    FTabellaAggiornamento := TabellaDiOrigine;

  Inc(FSospensioni);
  try
    // nomi dei campi del risultato, non TABELLA.CAMPO: dopo l'avvolgimento
    // fuori dalla tabella derivata esistono solo quelli
    FView.DataController.Filter.IgnoreOrigin := True;
    FView.DataController.Filter.AutoDataSetFilter := False;
    FView.DataController.Filter.Clear;
    FView.DataController.ClearSorting(False);

    // in GridMode la griglia non filtra e non ordina in memoria: lo fa la SQL
    FView.DataController.DataModeController.GridMode := True;
  finally
    Dec(FSospensioni);
  end;

  RicordaApplicati;

  AgganciaEventi;
end;

procedure TzFbGridServerFilter.Disattiva;
begin
  if not Assigned(FDataSet) then
    Exit;

  SganciaEventi;

  FView.DataController.DataModeController.GridMode := False;

  // la tabella da aggiornare detta per la SQL avvolta non deve restare sul
  // dataset, che il chiamante può riusare con un'altra SQL
  if FModo = mfsAvvolgiSql then
    FDataSet.UpdateOptions.UpdateTableName := '';

  FDataSet.RemoveFreeNotification(Self);
  FDataSet := nil;
  FSqlOriginale := '';
  FSqlApplicata := '';
  FTabellaAggiornamento := '';
  FInSospeso := False;
end;

procedure TzFbGridServerFilter.Sospendi;
begin
  Inc(FSospensioni);
end;

procedure TzFbGridServerFilter.Riprendi;
begin
  if FSospensioni > 0 then
    Dec(FSospensioni);
end;

procedure TzFbGridServerFilter.FiltroCambiato(Sender: TObject);
begin
  if FSospensioni = 0 then
    Rinvia;
end;

procedure TzFbGridServerFilter.OrdinamentoCambiato(Sender: TObject);
begin
  if FSospensioni = 0 then
    Rinvia;
end;

procedure TzFbGridServerFilter.StatoCambiato(Sender: TObject);
begin
  if Assigned(FStatoPrecedente) then
    FStatoPrecedente(Sender);

  // Mantis #269 di zDbView: il filtro chiesto durante la modifica si applica
  // quando il dataset torna in consultazione
  if FInSospeso and Assigned(FDataSet) and (FDataSet.State = dsBrowse) then
  begin
    FInSospeso := False;
    Rinvia;
  end;
end;

procedure TzFbGridServerFilter.Rinvia;
begin
  // l'evento arriva da dentro la griglia (tendina, finestra del filtro):
  // riaprire il dataset lì la lascerebbe a metà
  if FMessaggioInCoda or (FFinestra = 0) then
    Exit;

  FMessaggioInCoda := True;
  PostMessage(FFinestra, WM_ZFB_FILTRO_SERVER, 0, 0);
end;

procedure TzFbGridServerFilter.GestisciMessaggio(var Message: TMessage);
begin
  if Message.Msg = WM_ZFB_FILTRO_SERVER then
  begin
    FMessaggioInCoda := False;
    Applica;
  end
  else
    Message.Result := DefWindowProc(FFinestra, Message.Msg, Message.WParam, Message.LParam);
end;

// Testo di una condizione come lo scrive DevExpress
// (TcxFilterCriteria.GetItemExpression), con il nome della colonna per la
// SQL al posto del suo: DevExpress lascia il nome com'è se è un
// identificatore Delphi (CheckFilterFieldName di cxDB) e lo mette fra
// parentesi quadre se no, quindi "minuscola" arriva a Firebird come
// MINUSCOLA e "con spazio" come [con spazio], che non esistono.
function TzFbGridServerFilter.TestoCondizione(Condizione: TcxFilterCriteriaItem): string;
var
  Accesso: TzFbFiltroCondizioneAccesso;
  Operatore: TzFbFiltroOperatoreAccesso;
  Valore: string;
  NomeDevExpress: string;
  NomeServer: string;
begin
  Accesso := TzFbFiltroCondizioneAccesso(Condizione);
  Operatore := TzFbFiltroOperatoreAccesso(Condizione.Operator);
  NomeDevExpress := Accesso.GetFieldName;

  // operatori che compongono da sé tutta la condizione (tra, nell'elenco,
  // le date relative, LIKE tradotto) o solo nome, operatore e valore
  if Operatore.IsExpression then
    Result := Operatore.GetFilterExpressionText(Condizione.Value)
  else
  begin
    Valore := Accesso.GetFilterExpressionValue(False);
    Result := NomeDevExpress + ' ' + Operatore.FilterText;

    if Valore <> '' then
      Result := Result + ' ' + Valore;
  end;

  NomeServer := '';

  if Assigned(Condizione.ItemLink) and (Condizione.ItemLink is TcxGridDBColumn) and Assigned(TcxGridDBColumn(Condizione.ItemLink).DataBinding.Field) then
    NomeServer := TzFbSqlNames.Quote(TcxGridDBColumn(Condizione.ItemLink).DataBinding.Field.FieldName);

  if (NomeServer <> '') and (NomeDevExpress <> '') and (NomeServer <> NomeDevExpress) then
    Result := SostituisciNome(Result, NomeDevExpress, NomeServer);
end;

function TzFbGridServerFilter.TestoRamo(Ramo: TcxFilterCriteriaItemList): string;
var
  Indice: Integer;
  Congiunzione: string;
begin
  // stessa forma di TcxFilterCriteria.GetFilterExpression: ogni elemento fra
  // parentesi, NOT davanti ai rami negati
  Result := '';

  if Ramo.BoolOperatorKind in [fboOr, fboNotOr] then
    Congiunzione := ' OR '
  else
    Congiunzione := ' AND ';

  for Indice := 0 to Ramo.Count - 1 do
  begin
    if Ramo[Indice].IsItemList then
      Result := Result + '(' + TestoRamo(TcxFilterCriteriaItemList(Ramo[Indice])) + ')'
    else
      Result := Result + '(' + TestoCondizione(TcxFilterCriteriaItem(Ramo[Indice])) + ')';

    if Indice < Ramo.Count - 1 then
      Result := Result + Congiunzione;
  end;

  if Ramo.BoolOperatorKind in [fboNotAnd, fboNotOr] then
    Result := 'NOT (' + Result + ')';
end;

// Sostituisce il nome della colonna dove compare come nome: fuori dalle
// stringhe fra apici e dagli identificatori fra virgolette, e non come pezzo
// di un nome più lungo.
class function TzFbGridServerFilter.SostituisciNome(const Testo, Vecchio, Nuovo: string): string;

  function CarattereNome(Carattere: Char): Boolean;
  begin
    Result := CharInSet(Carattere, ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '_', '$']) or (Carattere > #127);
  end;

var
  Posizione, Lunghezza: Integer;
  Chiusura: Char;
  Costruttore: TStringBuilder;
begin
  Lunghezza := Length(Testo);
  Posizione := 1;

  Costruttore := TStringBuilder.Create;
  try
    while Posizione <= Lunghezza do
    begin
      if CharInSet(Testo[Posizione], ['''', '"']) then
      begin
        // stringa o identificatore fra virgolette, raddoppio compreso
        Chiusura := Testo[Posizione];
        Costruttore.Append(Testo[Posizione]);
        Inc(Posizione);

        while Posizione <= Lunghezza do
        begin
          Costruttore.Append(Testo[Posizione]);

          if Testo[Posizione] = Chiusura then
          begin
            if (Posizione < Lunghezza) and (Testo[Posizione + 1] = Chiusura) then
            begin
              Costruttore.Append(Testo[Posizione + 1]);
              Inc(Posizione, 2);
              Continue;
            end;

            Inc(Posizione);
            Break;
          end;

          Inc(Posizione);
        end;
      end
      else if (Copy(Testo, Posizione, Length(Vecchio)) = Vecchio) and ((Posizione = 1) or not CarattereNome(Testo[Posizione - 1]) or (Vecchio[1] = '[')) and
        ((Posizione + Length(Vecchio) > Lunghezza) or not CarattereNome(Testo[Posizione + Length(Vecchio)]) or (Vecchio[Length(Vecchio)] = ']')) then
      begin
        Costruttore.Append(Nuovo);
        Inc(Posizione, Length(Vecchio));
      end
      else
      begin
        Costruttore.Append(Testo[Posizione]);
        Inc(Posizione);
      end;
    end;

    Result := Costruttore.ToString;
  finally
    FreeAndNil(Costruttore);
  end;
end;

function TzFbGridServerFilter.TestoFiltro: string;
var
  Filtro: TcxDBDataFilterCriteria;
begin
  Result := '';

  Filtro := FView.DataController.Filter;

  // Modifica (2026-11-17, rilascio 040): il testo si compone dall'albero
  // delle condizioni (TestoRamo) e non da Filter.FilterText, che scrive i
  // nomi delle colonne nel modo di DevExpress: con una colonna minuscola o
  // con uno spazio la WHERE sul server falliva e tornava la SQL originale.
  // Le colonne escono con TzFbSqlNames.Quote, come nell'ORDER BY
  if Filtro.Active and (Filtro.Root.Count > 0) then
    Result := Trim(TestoRamo(Filtro.Root));
end;

function TzFbGridServerFilter.TestoOrdinamento: string;
var
  Indice: Integer;
  Elemento: TcxCustomGridTableItem;
  Campo: TField;
  Parti: TStringList;
begin
  Parti := TStringList.Create;
  try
    for Indice := 0 to FView.SortedItemCount - 1 do
    begin
      Elemento := FView.SortedItems[Indice];

      if not(Elemento is TcxGridDBColumn) then
        Continue;

      Campo := TcxGridDBColumn(Elemento).DataBinding.Field;

      // i BLOB in Firebird non si ordinano
      if not Assigned(Campo) or Campo.IsBlob then
        Continue;

      Parti.Add(TzFbSqlNames.Quote(Campo.FieldName) + IfThen(Elemento.SortOrder = soDescending, ' DESC', ''));
    end;

    Result := String.Join(', ', Parti.ToStringArray);
  finally
    FreeAndNil(Parti);
  end;
end;

function TzFbGridServerFilter.TabellaDiOrigine: string;
var
  Indice: Integer;
  Origine: string;
  Punto: Integer;
begin
  // FireDAC aggiorna la tabella del primo campo che ne ha una: la si prende
  // dall'origine dei campi, nella forma TABELLA.CAMPO
  Result := '';

  if not Assigned(FDataSet) or not FDataSet.Active then
    Exit;

  // Modifica (2026-11-17, rilascio 040): la tabella detta dal chiamante sul
  // TzFbDataSet (editor SQL, SELECT su una sola tabella) vale prima delle
  // origini, che il chiamante può aver ridotto al solo nome della colonna
  if (FDataSet is TzFbDataSet) and (TzFbDataSet(FDataSet).TableName <> '') then
    Exit(TzFbDataSet(FDataSet).TableName);

  for Indice := 0 to FDataSet.FieldCount - 1 do
  begin
    Origine := FDataSet.Fields[Indice].Origin;
    Punto := Origine.LastIndexOf('.');

    if Punto > 0 then
      Exit(Origine.Substring(0, Punto));
  end;
end;

class function TzFbGridServerFilter.PulisciSql(const Sql: string): string;
begin
  Result := TrimRight(Sql);

  while Result.EndsWith(';') do
    Result := TrimRight(Result.Substring(0, Result.Length - 1));
end;

class function TzFbGridServerFilter.ComponiSql(const SqlOriginale, Filtro, Ordine: string; Modo: TzFbModoFiltroServer): string;
var
  Base: string;
begin
  if (Filtro = '') and (Ordine = '') then
    Exit(SqlOriginale);

  Base := PulisciSql(SqlOriginale);

  if Modo = mfsAvvolgiSql then
    // la parentesi va a capo: un commento -- in fondo alla SQL originale
    // altrimenti la nasconderebbe
    Result := 'SELECT *' + sLineBreak + 'FROM (' + sLineBreak + Base + sLineBreak + ') ZFB_FILTRO'
  else
    Result := Base;

  if Filtro <> '' then
    Result := Result + sLineBreak + 'WHERE' + sLineBreak + '    ' + Filtro;

  if Ordine <> '' then
    Result := Result + sLineBreak + 'ORDER BY' + sLineBreak + '    ' + Ordine;
end;

procedure TzFbGridServerFilter.RicordaApplicati;
var
  Indice, Numero: Integer;
  Elemento: TcxCustomGridTableItem;
begin
  FFiltroApplicato.Clear;
  FView.DataController.Filter.SaveToStream(FFiltroApplicato);

  SetLength(FOrdineApplicato, FView.ItemCount);
  Numero := 0;

  for Indice := 0 to FView.ItemCount - 1 do
  begin
    Elemento := FView.Items[Indice];

    if Elemento.SortOrder = soNone then
      Continue;

    FOrdineApplicato[Numero].Colonna := Indice;
    FOrdineApplicato[Numero].Verso := Elemento.SortOrder;
    FOrdineApplicato[Numero].Posizione := Elemento.SortIndex;
    Inc(Numero);
  end;

  SetLength(FOrdineApplicato, Numero);
end;

procedure TzFbGridServerFilter.RimettiApplicati;
var
  Posizione, Indice: Integer;
begin
  Inc(FSospensioni);
  try
    FView.DataController.Filter.BeginUpdate;
    try
      FView.DataController.Filter.Clear;

      if FFiltroApplicato.Size > 0 then
      begin
        FFiltroApplicato.Position := 0;
        FView.DataController.Filter.LoadFromStream(FFiltroApplicato);
      end;
    finally
      FView.DataController.Filter.EndUpdate;
    end;

    FView.DataController.ClearSorting(False);

    // nell'ordine delle posizioni: la prima colonna ordinata è la principale
    for Posizione := 0 to FView.ItemCount - 1 do
      for Indice := 0 to Length(FOrdineApplicato) - 1 do
        if (FOrdineApplicato[Indice].Posizione = Posizione) and (FOrdineApplicato[Indice].Colonna < FView.ItemCount) then
          FView.Items[FOrdineApplicato[Indice].Colonna].SortOrder := FOrdineApplicato[Indice].Verso;
  finally
    Dec(FSospensioni);
  end;

  // gli eventi della griglia arrivati durante il ripristino non devono
  // rileggere
  FInSospeso := False;
end;

procedure TzFbGridServerFilter.Applica;
var
  Nuova: string;
  Messaggio: string;
  Consenti: Boolean;
begin
  if not Assigned(FDataSet) or (FSospensioni > 0) then
    Exit;

  // Mantis #269 di zDbView: con un record in modifica la riapertura
  // scarterebbe le modifiche; si riprova al ritorno in consultazione
  if FDataSet.State in dsEditModes then
  begin
    FInSospeso := True;
    Exit;
  end;

  FInSospeso := False;

  Nuova := ComponiSql(FSqlOriginale, TestoFiltro, TestoOrdinamento, FModo);

  if (Nuova = FSqlApplicata) and FDataSet.Active then
    Exit;

  // l'ospite può rifiutare (modifiche in sospeso, Annulla): la griglia torna
  // al filtro e all'ordinamento che la SQL applicata rispecchia
  if FDataSet.Active and Assigned(FOnConsentiRilettura) then
  begin
    Consenti := True;
    FOnConsentiRilettura(Self, Consenti);

    if not Consenti then
    begin
      RimettiApplicati;
      Exit;
    end;
  end;

  Messaggio := '';

  Inc(FSospensioni);
  try
    try
      FDataSet.Close;
      FDataSet.SQL.Text := Nuova;

      // con la SQL avvolta la tabella da aggiornare va detta a FireDAC
      if FModo = mfsAvvolgiSql then
        FDataSet.UpdateOptions.UpdateTableName := IfThen(Nuova = FSqlOriginale, '', FTabellaAggiornamento);

      FDataSet.Open;

      FSqlApplicata := Nuova;
    except
      on E: Exception do
        Messaggio := E.Message + RimettiOriginale;
    end;
  finally
    Dec(FSospensioni);
  end;

  RicordaApplicati;

  if Assigned(FOnRiaperto) then
    FOnRiaperto(Self);

  if (Messaggio <> '') and Assigned(FOnErrore) then
    FOnErrore(Self, Messaggio);
end;

function TzFbGridServerFilter.RimettiOriginale: string;
begin
  Result := '';

  // filtro e ordinamento della griglia non corrispondono più alla SQL:
  // si tolgono, a eventi sospesi (chi chiama ha già sospeso)
  FView.DataController.Filter.Clear;
  FView.DataController.ClearSorting(False);

  try
    FDataSet.Close;
    FDataSet.SQL.Text := FSqlOriginale;
    FDataSet.UpdateOptions.UpdateTableName := '';
    FDataSet.Open;
  except
    // la SQL originale si era già aperta una volta: se adesso non si apre
    // (connessione caduta) il dataset resta chiuso e lo si dice
    on E: Exception do
      Result := sLineBreak + sLineBreak + 'Anche la riapertura della SQL originale non è riuscita:' + sLineBreak + E.Message;
  end;

  FSqlApplicata := FSqlOriginale;
end;

procedure TzFbGridServerFilter.ValoriTendina(Sender: TcxFilterCriteria; AItemIndex: Integer; AValueList: TcxDataFilterValueList);
var
  Elemento: TObject;
  Campo: TField;
  Indice: Integer;
  Query: TFDQuery;
  Valore: Variant;
begin
  if not Assigned(FDataSet) or (AItemIndex < 0) then
    Exit;

  // fuori da GridMode (griglia raggruppata) DevExpress i valori li ha già
  for Indice := 0 to AValueList.Count - 1 do
    if AValueList[Indice].Kind = fviValue then
      Exit;

  Elemento := FView.DataController.GetItem(AItemIndex);

  if not(Elemento is TcxGridDBColumn) then
    Exit;

  Campo := TcxGridDBColumn(Elemento).DataBinding.Field;

  if not Assigned(Campo) or Campo.IsBlob then
    Exit;

  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FDataSet.Connection;
    Query.Transaction := FDataSet.Transaction;
    Query.SQL.Text :=
      'SELECT FIRST ' + IntToStr(LIMITE_VALORI) + ' DISTINCT' + sLineBreak +
      '    ZFB_VALORI.' + TzFbSqlNames.Quote(Campo.FieldName) + sLineBreak +
      'FROM (' + sLineBreak +
      '    SELECT FIRST ' + IntToStr(LIMITE_RECORD_VALORI) + ' *' + sLineBreak +
      '    FROM (' + sLineBreak + PulisciSql(FSqlOriginale) + sLineBreak + '    ) ZFB_ORIGINE' + sLineBreak +
      ') ZFB_VALORI' + sLineBreak +
      'WHERE' + sLineBreak +
      '    ZFB_VALORI.' + TzFbSqlNames.Quote(Campo.FieldName) + ' IS NOT NULL' + sLineBreak +
      'ORDER BY' + sLineBreak +
      '    1';

    try
      Query.Open;

      while not Query.Eof do
      begin
        Valore := Query.Fields[0].Value;

        AValueList.Add(fviValue, Valore, Query.Fields[0].DisplayText, False);

        Query.Next;
      end;
    except
      // la tendina resta senza valori: il filtro si può comunque scrivere
      // con Personalizzato
      on E: Exception do
        AValueList.Add(fviUser, Null, '(valori non disponibili: ' + E.Message.Split([#13, #10])[0] + ')', True);
    end;
  finally
    FreeAndNil(Query);
  end;
end;

procedure TzFbGridServerFilter.FormattaValore(Sender: TcxDBDataFilterCriteria; AItem: TcxFilterCriteriaItem; const AValue: Variant; var ADisplayValue: string);
var
  Formato: TFormatSettings;
  Campo: TField;
begin
  // da zDbView.Filter (FormatFilterTextValue): la FilterText di DevExpress
  // usa le impostazioni locali, Firebird vuole il punto decimale e le date
  // dd.mm.yyyy fra apici
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Exit;

  Formato := TFormatSettings.Create;
  Formato.DecimalSeparator := '.';
  Formato.TimeSeparator := ':';

  Campo := nil;

  if Assigned(AItem.ItemLink) and (AItem.ItemLink is TcxGridDBColumn) then
    Campo := TcxGridDBColumn(AItem.ItemLink).DataBinding.Field;

  if VarIsFloat(AValue) then
  begin
    ADisplayValue := FloatToStr(AValue, Formato);
    Exit;
  end;

  if not Assigned(Campo) then
    Exit;

  case Campo.DataType of
    ftBCD, ftFMTBcd:
      // NUMERIC e DECIMAL arrivano come varianti FMTBcd, scritti con le
      // impostazioni locali
      if not VarIsStr(AValue) then
        ADisplayValue := VarToStr(AValue).Replace(FormatSettings.DecimalSeparator, '.');

    ftDate, ftTime, ftDateTime, ftTimeStamp:
      begin
        case Campo.DataType of
          ftDate:
            ADisplayValue := FormatDateTime('dd"."mm"."yyyy', AValue, Formato);
          ftTime:
            ADisplayValue := FormatDateTime('hh:nn:ss', AValue, Formato);
        else
          ADisplayValue := FormatDateTime('dd"."mm"."yyyy hh:nn:ss.zzz', AValue, Formato);
        end;

        AItem.Criteria.DateTimeFormat := '';
        ADisplayValue := ADisplayValue.QuotedString(#39);
      end;
  end;
end;

initialization

cxFilterOperatorAdapters.RegisterAdapter(TzFbDataSet, TzFbFiltroServerOperatorAdapter);

finalization

cxFilterOperatorAdapters.UnregisterAdapter(TzFbDataSet, TzFbFiltroServerOperatorAdapter);

end.
