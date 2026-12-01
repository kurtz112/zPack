unit zDocumentale.Protocollo.Types;

// Tipi del motore di protocollazione multi-fornitore.
// NESSUNA dipendenza applicativa (no WT.Globals, no ConfigModule, no dmCommon):
// configurazione e persistenza vengono iniettate dal ponte applicativo
// (dmProtocollo), mai lette direttamente dal provider.
// Riferimento: analisi_completa_documentale_wt_gesty.md, PARTE II §5 e PARTE IV §12.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections;

type
  EzProtocolloErrore = class(Exception);
  EzProtocolloNonSupportato = class(EzProtocolloErrore);

  TzProtocolloDirezione = (pdEntrata, pdUscita, pdInterno);

  TzProtocolloFunzionalita = (pfProtocollaUscita, pfImportaEntrata, pfRicerca,
    pfScaricaAllegati, pfAnnulla, pfAggiungiAllegato, pfPrenotaNumero, pfInviaPec,
    // ZC 28.11.2026: il fornitore spedisce anche la mail ordinaria (casella non PEC) di una registrazione
    pfInviaMail);
  TzProtocolloFunzionalitaSet = set of TzProtocolloFunzionalita;

  TzProtocolloSoggetto = record
    // 'M' = mittente, 'D' = destinatario (dominio OBJ_FILES_PROTOCOLLO_TIPO_SOGGETTO)
    Tipo: string;
    Cognome: string;
    Nome: string;
    CodiceFiscale: string;
    PartitaIva: string;
    IdIntestatario: Integer;
    procedure Clear;
  end;

  TzProtocolloAllegato = record
    // la VERSIONE del file (riga di OBJ_FILES), non "il documento"
    IdObjectFile: Int64;
    FullFileName: string;
    NomeOriginale: string;
    Principale: Boolean;
    IdAllegatoEsterno: string;
    procedure Clear;
  end;

  TzProtocolloDocumento = record
    IdTenant: Integer;
    Direzione: TzProtocolloDirezione;
    Oggetto: string;
    DataDocumento: TDate;
    DataRicezione: TDateTime;       // solo entrata
    ProtocolloMittente: string;     // solo entrata
    Riservato: Boolean;
    Soggetti: TArray<TzProtocolloSoggetto>;
    Allegati: TArray<TzProtocolloAllegato>;
    Oid: Int64;
    IdGedoDocUscita: Integer;       // solo WT (0 = non usato)
    // valori logici: il provider li traduce con OBJ_FILES_PROTOCOLLO_CORRISPONDENZE
    TipoDocumento: string;
    Classifica: string;
    Ufficio: string;
    AreaOrganizzativa: string;
    CanaleInvio: string;
    procedure Clear;
  end;

  TzProtocolloEsito = record
    Ok: Boolean;
    Anno: Integer;
    Numero: Int64;
    Data: TDateTime;
    Registro: string;
    IdDocumentoEsterno: string;
    Messaggio: string;
    InAttesaDiNumero: Boolean;      // Faber "Protocolla Dopo"
    procedure Clear;
    function Estremi: string;       // '1234/2026 del 15/07/2026'
  end;

  // Cosa accompagna la PEC spedita dal fornitore di protocollo (InviaPec).
  // psNessuna: principale e, se non si chiede il solo principale, allegati;
  // psCompleta: segnatura di interoperabilita' del protocollo;
  // psConfigurata: i dati di segnatura indicati nella configurazione del protocollo.
  TzProtocolloSegnatura = (psNessuna, psCompleta, psConfigurata);

  // Richiesta di spedizione PEC di una registrazione gia' presente nel protocollo.
  // La PEC spedisce SEMPRE il file principale registrato: non si puo' spedire un
  // allegato da solo (limite del servizio di Maggioli).
  TzProtocolloInvioPec = record
    Mittente: string;
    Destinatari: TArray<string>;
    DestinatariCopia: TArray<string>;
    Oggetto: string;
    Testo: string;
    SoloPrincipale: Boolean;
    Segnatura: TzProtocolloSegnatura;
    procedure Clear;
  end;

  // ZC 28.11.2026: richiesta di spedizione della MAIL ORDINARIA di una registrazione gia' presente nel
  // protocollo (InviaMail). Ha gli stessi dati della PEC (mittente, destinatari, oggetto, testo, solo il
  // principale, segnatura): cambia la casella mittente, che e' una casella ordinaria. Il fornitore la
  // dichiara con pfInviaMail; l'esito e' quello della PEC (TzProtocolloEsitoInvio) e per la mail non
  // esistono ricevute: VerificaInvio vale solo per la PEC.
  TzProtocolloInvioMail = TzProtocolloInvioPec;

  TzProtocolloEsitoInvio = record
    Ok: Boolean;
    // identificativo del messaggio spedito; se non Ok, vuoto
    IdMessaggio: string;
    Messaggio: string;
    procedure Clear;
  end;

  // Una ricevuta PEC vista dal protocollo: solo l'estremo, non il file.
  TzProtocolloRicevutaInvio = record
    IdRicevuta: Int64;
    Data: TDateTime;
    Destinatario: string;
  end;

  // Esito della verifica di invio di una registrazione. Con piu' invii della
  // stessa registrazione le ricevute si mescolano: vanno distinte per data.
  TzProtocolloEsitoVerificaInvio = record
    // casella da cui e' partito l'ultimo invio; vuota = registrazione mai spedita
    Casella: string;
    Accettazioni: TArray<TzProtocolloRicevutaInvio>;
    Consegne: TArray<TzProtocolloRicevutaInvio>;
    MancateConsegne: TArray<TzProtocolloRicevutaInvio>;
    procedure Clear;
    function Inviato: Boolean;
  end;

  // Documento trovato in un archivio di protocollo esterno (IMPORT in entrata).
  // Porta gli estremi gia' assegnati dal protocollo del fornitore piu' il
  // soggetto (mittente). Gli allegati NON sono qui: si scaricano a parte con
  // ScaricaAllegati, perche' e' il ponte a crearli come OBJ_FILES sotto l'OID
  // del documento importato.
  TzProtocolloDocumentoTrovato = record
    IdDocumentoEsterno: string;
    AnnoProtocollo: Integer;
    NumeroProtocollo: Integer;
    DataProtocollo: TDateTime;
    DataInserimento: TDateTime;
    DataAnnullamento: TDateTime;
    TipoDocumento: string;
    Oggetto: string;
    Origine: string;
    AnnoFascicolo: string;
    NumeroFascicolo: string;
    IdSoggetto: Integer;
    Nominativo: string;
    CodiceFiscaleOPartitaIva: string;
    ChiaveAlternativa: string;
    procedure Clear;
  end;

  // Log tecnico: il ponte applicativo aggancia queste callback alle stored
  // procedure OBJ_FILES_PROTOCOLLO_LOG_REQUEST_ADD / _RESPONSE_ADD.
  // Una richiesta senza risposta e' un timeout: dato diagnostico a se' stante.
  TzProtocolloLogRequestFunc = reference to function(const Operazione, Endpoint,
    Richiesta: string): Int64;
  TzProtocolloLogResponseProc = reference to procedure(IdLogRequest: Int64;
    HttpStatus: Integer; const Risposta, Errore: string);

  TzProtocolloConfigurazione = record
    Fornitore: string;
    IdTenant: Integer;              // WT: ID_AZIENDA (AZIENDE) - Gesty: ID_ENTE
    UrlBase: string;
    Utente: string;
    Password: string;
    // CHIAVE -> VALORE (OBJ_FILES_PROTOCOLLO_CONFIG_PARAMETRI)
    Parametri: TDictionary<string, string>;
    // 'TIPO|CODICE_INTERNO' -> CODICE_ESTERNO (OBJ_FILES_PROTOCOLLO_CORRISPONDENZE)
    Corrispondenze: TDictionary<string, string>;
    // i dizionari sono creati e liberati dal ponte applicativo (dmProtocollo)
    procedure Inizializza;
    procedure Finalizza;
    function Parametro(const Chiave: string; const Default: string = ''): string;
    function Corrispondenza(const Tipo, CodiceInterno: string): string;
  end;

implementation

{ TzProtocolloSoggetto }

procedure TzProtocolloSoggetto.Clear;
begin
  Self := Default(TzProtocolloSoggetto);
end;

{ TzProtocolloAllegato }

procedure TzProtocolloAllegato.Clear;
begin
  Self := Default(TzProtocolloAllegato);
end;

{ TzProtocolloDocumento }

procedure TzProtocolloDocumento.Clear;
begin
  Self := Default(TzProtocolloDocumento);
end;

{ TzProtocolloInvioPec }

procedure TzProtocolloInvioPec.Clear;
begin
  Self := Default(TzProtocolloInvioPec);
end;

{ TzProtocolloEsitoInvio }

procedure TzProtocolloEsitoInvio.Clear;
begin
  Self := Default(TzProtocolloEsitoInvio);
end;

{ TzProtocolloEsitoVerificaInvio }

procedure TzProtocolloEsitoVerificaInvio.Clear;
begin
  Self := Default(TzProtocolloEsitoVerificaInvio);
end;

function TzProtocolloEsitoVerificaInvio.Inviato: Boolean;
begin
  result := Casella <> '';
end;

{ TzProtocolloDocumentoTrovato }

procedure TzProtocolloDocumentoTrovato.Clear;
begin
  Self := Default(TzProtocolloDocumentoTrovato);
end;

{ TzProtocolloEsito }

procedure TzProtocolloEsito.Clear;
begin
  Self := Default(TzProtocolloEsito);
end;

function TzProtocolloEsito.Estremi: string;
begin
  result := '';
  if (Numero = 0) and (Anno = 0) then
    exit;
  result := Format('%d/%d', [Numero, Anno]);
  if Data <> 0 then
    result := result + ' del ' + FormatDateTime('dd/mm/yyyy', Data);
end;

{ TzProtocolloConfigurazione }

procedure TzProtocolloConfigurazione.Inizializza;
begin
  Self := Default(TzProtocolloConfigurazione);
  Parametri := TDictionary<string, string>.Create;
  Corrispondenze := TDictionary<string, string>.Create;
end;

procedure TzProtocolloConfigurazione.Finalizza;
begin
  FreeAndNil(Parametri);
  FreeAndNil(Corrispondenze);
end;

function TzProtocolloConfigurazione.Parametro(const Chiave: string;
  const Default: string): string;
begin
  result := Default;
  if assigned(Parametri) then
    if not Parametri.TryGetValue(Chiave.ToUpper, result) then
      result := Default;
end;

function TzProtocolloConfigurazione.Corrispondenza(const Tipo,
  CodiceInterno: string): string;
begin
  result := '';
  if assigned(Corrispondenze) then
    if not Corrispondenze.TryGetValue(Tipo.ToUpper + '|' + CodiceInterno.ToUpper, result) then
      result := '';
end;

end.
