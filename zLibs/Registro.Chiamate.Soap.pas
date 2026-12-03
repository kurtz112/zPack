// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-12-03
// ---------------------------------------------------------------------------
unit Registro.Chiamate.Soap;

// Traccia nel registro delle chiamate (Registro.Chiamate) le chiamate SOAP fatte con un THTTPRIO.
//
// Uso (il servizio imposta prima i propri gestori OnBeforeExecute e OnAfterExecute):
//
//   TTracciaChiamateSoap.Esegui(Rio, 'PmPay', URL, 'GetTicket',
//     procedure
//     begin
//       Ticket := GetAuthPASoap(False, URL, Rio).GetTicket(Contenuto);
//     end);
//
// Durante la chiamata la traccia si mette in catena con i gestori del servizio, senza sostituirli:
// - richiesta: prima il gestore del servizio (che puo' riscrivere la busta), poi la traccia, che
//   registra la busta che parte davvero;
// - risposta: prima la traccia, che registra la risposta grezza, poi il gestore del servizio (che
//   puo' convertirla);
// alla fine i gestori del servizio tornano al loro posto, anche se la chiamata solleva.
// Un'eccezione (SOAP fault, rete, tempo scaduto) viene annotata nel registro e rilanciata
// invariata: il comportamento verso il chiamante non cambia. Il registro non ferma mai la chiamata.
//
// Limiti di THTTPRIO: non espone il codice di stato ne' le intestazioni HTTP. Una risposta letta
// senza eccezione si registra come 200; il codice vero compare solo se l'eccezione e'
// ESOAPHTTPException. I tempi sono due: la risposta letta per intero (MillisecondiPrimaRisposta)
// e il totale con la deserializzazione; il tempo d'invio non e' rilevabile.

interface

uses
  System.SysUtils,
  System.Classes,
  Soap.SOAPHTTPClient;

type
  TTracciaChiamateSoap = class
  public
    // Unico punto in cui nasce un THTTPRIO: chi lo crea ne e' il proprietario. Il valore
    // predefinito di UseUTF8InHeader e' quello del componente
    class function CreaRio(const UseUTF8InHeader: Boolean = False): THTTPRIO; static;

    // Esegue Chiamata e la registra. Servizio e' la sezione di RegistroApi.ini e la cartella dei
    // file; Indirizzo vuoto = URL del THTTPRIO; Operazione vuota = nome del metodo SOAP
    // (MethodName dell'evento). Il nome dell'operazione finisce nei nomi dei file: mai dati
    // personali
    class procedure Esegui(const Rio: THTTPRIO; const Servizio, Indirizzo, Operazione: string; const Chiamata: TProc); static;

    class function EseguiConRisultato<T>(const Rio: THTTPRIO; const Servizio, Indirizzo, Operazione: string; const Chiamata: TFunc<T>): T; static;
  end;

implementation

uses
  Winapi.Windows,
  System.Diagnostics,
  Soap.SOAPHTTPTrans,
  Registro.Chiamate;

type
  TGestorePrimaDellEsecuzione = procedure(const MethodName: string; SOAPRequest: TStream) of object;
  TGestoreDopoLEsecuzione = procedure(const MethodName: string; SOAPResponse: TStream) of object;

  // Una chiamata in corso: i gestori in catena, i dati raccolti, la registrazione finale
  TEsecuzioneSoap = class
  private
    FRio: THTTPRIO;
    FChiamata: TChiamataApi;
    FOperazioneEsplicita: Boolean;
    FRispostaLetta: Boolean;
    FCronometro: TStopwatch;
    FPrecedentePrima: TGestorePrimaDellEsecuzione;
    FPrecedenteDopo: TGestoreDopoLEsecuzione;
    class function BytesDelFlusso(Flusso: TStream): TBytes; static;
    procedure Prima(const MethodName: string; SOAPRequest: TStream);
    procedure Dopo(const MethodName: string; SOAPResponse: TStream);
  public
    constructor Create(const Rio: THTTPRIO; const Servizio, Indirizzo, Operazione: string);
    procedure Collega;
    procedure Scollega;
    procedure AnnotaErrore(E: Exception);
    procedure Registra;
  end;

{ TEsecuzioneSoap }

constructor TEsecuzioneSoap.Create(const Rio: THTTPRIO; const Servizio, Indirizzo, Operazione: string);
var
  Destinazione: string;
begin
  inherited Create;
  FRio := Rio;
  FOperazioneEsplicita := not Operazione.IsEmpty;

  Destinazione := Indirizzo;

  if Destinazione.IsEmpty then
    Destinazione := Rio.URL;

  if Destinazione.IsEmpty then
    Destinazione := Rio.WSDLLocation;

  FChiamata := TChiamataApi.Nuova(Servizio, Operazione, 'SOAP', Destinazione);
  FCronometro := TStopwatch.StartNew;
end;

class function TEsecuzioneSoap.BytesDelFlusso(Flusso: TStream): TBytes;
var
  Posizione: Int64;
begin
  Result := nil;

  if Flusso = nil then
    exit;

  Posizione := Flusso.Position;
  try
    Flusso.Position := 0;
    SetLength(Result, Flusso.Size);

    if Length(Result) > 0 then
      Flusso.ReadBuffer(Result[0], Length(Result));
  finally
    Flusso.Position := Posizione;
  end;
end;

procedure TEsecuzioneSoap.Collega;
begin
  FPrecedentePrima := FRio.OnBeforeExecute;
  FPrecedenteDopo := FRio.OnAfterExecute;
  FRio.OnBeforeExecute := Prima;
  FRio.OnAfterExecute := Dopo;
end;

procedure TEsecuzioneSoap.Scollega;
begin
  FRio.OnBeforeExecute := FPrecedentePrima;
  FRio.OnAfterExecute := FPrecedenteDopo;
end;

procedure TEsecuzioneSoap.Prima(const MethodName: string; SOAPRequest: TStream);
begin
  // Il gestore del servizio per primo: puo' riscrivere la busta, e il registro vuole quella che parte
  if Assigned(FPrecedentePrima) then
    FPrecedentePrima(MethodName, SOAPRequest);

  try
    if not FOperazioneEsplicita then
      FChiamata.Operazione := MethodName;

    FChiamata.CorpoRichiesta := BytesDelFlusso(SOAPRequest);
    FChiamata.TipoContenutoRichiesta := 'text/xml; charset=utf-8';
  except
    on Exception do
      ; // il registro non deve fermare la chiamata
  end;
end;

procedure TEsecuzioneSoap.Dopo(const MethodName: string; SOAPResponse: TStream);
begin
  // La risposta grezza per prima: il gestore del servizio puo' convertirla (codifica, namespace)
  try
    FChiamata.CorpoRisposta := BytesDelFlusso(SOAPResponse);
    FChiamata.TipoContenutoRisposta := 'text/xml; charset=utf-8';
    FChiamata.MillisecondiPrimaRisposta := FCronometro.ElapsedMilliseconds;
    FRispostaLetta := True;
  except
    on Exception do
      ;
  end;

  if Assigned(FPrecedenteDopo) then
    FPrecedenteDopo(MethodName, SOAPResponse);
end;

procedure TEsecuzioneSoap.AnnotaErrore(E: Exception);
begin
  FChiamata.Errore := E.ClassName + ': ' + E.Message;

  if E is ESOAPHTTPException then
    FChiamata.StatusCode := ESOAPHTTPException(E).StatusCode;
end;

procedure TEsecuzioneSoap.Registra;
begin
  FChiamata.MillisecondiTotali := FCronometro.ElapsedMilliseconds;

  // THTTPRIO non dice il codice di stato: una risposta letta senza errori di trasporto e' un 200
  if (FChiamata.StatusCode = 0) and FRispostaLetta then
    FChiamata.StatusCode := 200;

  try
    TRegistroChiamateApi.Registra(FChiamata);
  except
    on E: Exception do
      OutputDebugString(PChar('Registro.Chiamate.Soap: ' + E.Message));
  end;
end;

{ TTracciaChiamateSoap }

class function TTracciaChiamateSoap.CreaRio(const UseUTF8InHeader: Boolean): THTTPRIO;
begin
  Result := THTTPRIO.Create(nil);
  Result.HTTPWebNode.UseUTF8InHeader := UseUTF8InHeader;
end;

class procedure TTracciaChiamateSoap.Esegui(const Rio: THTTPRIO; const Servizio, Indirizzo, Operazione: string; const Chiamata: TProc);
var
  Esecuzione: TEsecuzioneSoap;
begin
  Esecuzione := TEsecuzioneSoap.Create(Rio, Servizio, Indirizzo, Operazione);
  try
    Esecuzione.Collega;
    try
      try
        Chiamata();
      except
        on E: Exception do
        begin
          Esecuzione.AnnotaErrore(E);
          raise;
        end;
      end;
    finally
      Esecuzione.Scollega;
      Esecuzione.Registra;
    end;
  finally
    Esecuzione.Free;
  end;
end;

class function TTracciaChiamateSoap.EseguiConRisultato<T>(const Rio: THTTPRIO; const Servizio, Indirizzo, Operazione: string; const Chiamata: TFunc<T>): T;
var
  Risultato: T;
begin
  Esegui(Rio, Servizio, Indirizzo, Operazione,
    procedure
    begin
      Risultato := Chiamata();
    end);

  Result := Risultato;
end;

end.
