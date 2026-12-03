// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-02
// ---------------------------------------------------------------------------
unit zDocumentale.Protocollo.Simulato;

// Provider di protocollo 'SIMULATO', SOLO PER IL BANCO DI COLLAUDO.
//
// Non chiama nessun servizio: assegna numeri di protocollo casuali (crescenti
// durante la vita del processo, partono da un valore casuale sopra 900000 per
// non confondersi con i numeri veri) e accetta gli allegati. Serve a provare
// l'intera catena di protocollazione di un'applicazione (documento singolo e
// produzione di massa, compreso il timbro del numero sul PDF) senza consumare
// numeri veri sul registro di un ente.
//
// Dichiara le funzionalita' del fornitore che si vuole simulare e nient'altro:
// oggi pfProtocollaUscita e pfAggiungiAllegato (quelle che servono al timbro).
// NON dichiara pfInviaPec ne' pfInviaMail: la posta resta a carico
// dell'applicazione, cosi' non parte nulla verso l'esterno. Un fornitore reale
// che dichiari altre funzionalita' (per esempio la prenotazione del numero di
// Faber) si simula aggiungendole qui, quando il suo provider esiste.
//
// Non e' attivo da solo: lo sceglie chi inserisce il fornitore 'SIMULATO' in
// OBJ_FILES_PROTOCOLLO_FORNITORI e lo indica nella configurazione del
// protocollo. Nessuna dipendenza applicativa (regola dei provider di zPack).

interface

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.SyncObjs,
  zDocumentale.Protocollo.Types,
  zDocumentale.Protocollo.Intf,
  zDocumentale.Protocollo.ProviderBase,
  zDocumentale.Protocollo.Factory;

const
  PROTOCOLLO_FORNITORE_SIMULATO = 'SIMULATO';

type
  TzProtocolloSimulatoProvider = class(TzProtocolloProviderBase)
  public
    function Nome: string; override;
    function Funzionalita: TzProtocolloFunzionalitaSet; override;

    procedure TestConnessione; override;

    function Protocolla(const Documento: TzProtocolloDocumento): TzProtocolloEsito; override;
    function AggiungiAllegato(const IdDocumentoEsterno: string;
      const Allegato: TzProtocolloAllegato): Boolean; override;
  end;

implementation

var
  // l'applicazione crea un provider nuovo a ogni operazione: il contatore sta
  // quindi nella unit, e la sezione critica protegge la produzione di massa
  // eseguita da piu' fili
  NumeroCorrente: Int64;
  BloccoNumero: TCriticalSection;

// prossimo numero: sale di 1 a 3 alla volta, cosi' non e' una sequenza liscia
function ProssimoNumero: Int64;
begin
  BloccoNumero.Enter;
  try
    NumeroCorrente := NumeroCorrente + 1 + Random(3);
    result := NumeroCorrente;
  finally
    BloccoNumero.Leave;
  end;
end;

{ TzProtocolloSimulatoProvider }

function TzProtocolloSimulatoProvider.Nome: string;
begin
  result := PROTOCOLLO_FORNITORE_SIMULATO;
end;

function TzProtocolloSimulatoProvider.Funzionalita: TzProtocolloFunzionalitaSet;
begin
  result := [pfProtocollaUscita, pfAggiungiAllegato];
end;

procedure TzProtocolloSimulatoProvider.TestConnessione;
begin
  // nessun servizio da raggiungere
end;

function TzProtocolloSimulatoProvider.Protocolla(
  const Documento: TzProtocolloDocumento): TzProtocolloEsito;
var
  IdRichiesta: Int64;
begin
  result.Clear;

  IdRichiesta := LogRequest('Protocolla', 'simulato://protocolla', Documento.Oggetto);

  result.Data := Now;
  result.Anno := YearOf(result.Data);
  result.Numero := ProssimoNumero;
  result.Registro := PROTOCOLLO_FORNITORE_SIMULATO;
  // identificativo numerico (come quelli di Maggioli) e unico fra gli anni
  result.IdDocumentoEsterno := (Int64(result.Anno) * 1000000 + result.Numero).ToString;
  result.InAttesaDiNumero := False;
  result.Messaggio := 'Protocollo simulato: numero casuale, nessun servizio esterno';
  result.Ok := True;

  LogResponse(IdRichiesta, 200, 'numero ' + result.Estremi + ' id ' + result.IdDocumentoEsterno, '');
end;

function TzProtocolloSimulatoProvider.AggiungiAllegato(const IdDocumentoEsterno: string;
  const Allegato: TzProtocolloAllegato): Boolean;
var
  IdRichiesta: Int64;
begin
  if StrToInt64Def(IdDocumentoEsterno, 0) = 0 then
    raise EzProtocolloErrore.CreateFmt(
      'Identificativo del documento di protocollo non valido: "%s"', [IdDocumentoEsterno]);
  if Allegato.FullFileName = '' then
    raise EzProtocolloErrore.Create('Allegato al protocollo: manca il file');
  // come il servizio vero: un file che non esiste e' un errore, non un allegato vuoto
  if not FileExists(Allegato.FullFileName) then
    raise EzProtocolloErrore.CreateFmt('Allegato al protocollo: il file "%s" non esiste',
      [Allegato.FullFileName]);

  IdRichiesta := LogRequest('AggiungiAllegato', 'simulato://aggiungiAllegato',
    'id ' + IdDocumentoEsterno + ' file ' + Allegato.NomeOriginale);
  result := True;
  LogResponse(IdRichiesta, 200, 'allegato accettato', '');
end;

initialization

BloccoNumero := TCriticalSection.Create;
Randomize;
NumeroCorrente := 900000 + Random(90000);
TzProtocolloFactory.Registra(PROTOCOLLO_FORNITORE_SIMULATO, TzProtocolloSimulatoProvider);

finalization

FreeAndNil(BloccoNumero);

end.
