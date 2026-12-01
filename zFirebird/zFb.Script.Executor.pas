// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-19
// ---------------------------------------------------------------------------
unit zFb.Script.Executor;

// Esecutore unico degli script SQL della libreria.
//
// Viene da zFbScript.Esecutore (2026-10-27), scelto come base perché è il
// più affidabile delle quattro copie (zFbScript, GestyTools, zFbScriptRunner
// di zFIB, TFDScript diretto in WT). Rispetto all'originale non dipende da
// zFbScript: la connessione arriva in uno di due modi.
//  - Prestata (Create): una TFDConnection già aperta da chi ospita
//    l'esecutore, come la sessione di zFbExpert o la connessione di
//    GestyTools. L'esecutore non la apre e non la chiude, e non ne cambia la
//    transazione predefinita: usa una transazione sua sulla stessa
//    connessione. SET NAMES, SET SQL DIALECT e SET CLIENTLIB si ignorano con
//    un avviso, perché la connessione è già aperta.
//  - Propria (CreaConFabbrica): l'esecutore apre la connessione alla prima
//    esecuzione chiamando la fabbrica con i parametri, che SET NAMES,
//    SET SQL DIALECT e SET CLIENTLIB possono cambiare prima dell'apertura; la
//    chiude Disconnetti. È il modo di zFbScript.
//
// Non mostra niente da sé: messaggi, errori e risultati delle SELECT
// escono come eventi, e chi lo ospita decide dove metterli. Fra
// un'istruzione e l'altra chiama OnAvanzamento, dove l'interfaccia si
// ridisegna e può chiedere l'interruzione (Interrompi).
//
// A capo: le istruzioni DDL (CREATE, ALTER, RECREATE...) vanno al server
// con isc_dsql_execute_immediate, senza passare dal preprocessore di
// FireDAC, che riscrive sempre gli a capo in LF (TFDPhysPreprocessor,
// piTransformEOLs, nessuna opzione lo spegne). Il sorgente di procedure,
// trigger, viste e package resta nel database con gli a capo dello script:
// CRLF se lo script è CRLF, come con IBExpert.
//
// Lavoro sul server in un thread: ogni chiamata che può durare
// (l'istruzione, le conferme) gira in un thread secondario, e il thread
// principale aspetta. Se OnAttesa è assegnato lo chiama ogni quarto di
// secondo, e lì la finestra si ridisegna e mostra da quanto è in corso
// l'istruzione; senza OnAttesa aspetta e basta. La connessione la usa un
// solo thread per volta: il principale non la tocca mentre aspetta, e chi
// ospita l'esecutore con una connessione prestata non deve usarla da
// OnAttesa. Interrompi, durante un'istruzione, la annulla sul server
// (fb_cancel_operation, TIBDatabase.Cancel): l'istruzione finisce con un
// errore di annullamento e la transazione si annulla come per un errore.
// Il thread secondario è uno solo per esecutore, creato alla prima chiamata
// e riusato fino a Disconnetti: fino al 2026-11-19 ne nasceva uno per ogni
// istruzione, e in un programma a finestre la sola chiusura di un thread
// costa molto più dell'istruzione (misurato in zFbScript: 155 ms di chiusura
// e 10 di avvio contro 4 ms sul server, cioè 5.000 INSERT in 500 secondi).
// Chi assegna OnAttesa deve smaltire lì i messaggi di Windows
// (Application.ProcessMessages): finché restano in coda l'attesa riparte
// subito, e il thread principale gira a vuoto fino alla fine
// dell'istruzione.
//
// Istruzioni senza righe: dal 2026-11-19 non passano più da
// TFDQuery.OpenOrExecute. Quel metodo prova ad aprire un cursore e, se
// l'istruzione non restituisce righe (INSERT, UPDATE, DELETE...), la esegue
// e poi solleva e inghiotte un'eccezione. In un programma che registra la
// pila di ogni eccezione (zPack lo fa) un'eccezione costa millisecondi:
// misurati 3,5 ms a istruzione contro 0,2 del lavoro sul server. Ora
// l'istruzione si prepara, si guarda se ha colonne di uscita
// (RestituisceRighe) e si chiama Open oppure ExecSQL. Con le due correzioni
// 5.000 INSERT in zFbScript passano da 500 a meno di 5 secondi.
//
// Transazioni:
//  - ogni esecuzione (EseguiTesto) è un'unità di lavoro: le istruzioni
//    girano in una transazione READ COMMITTED aperta alla prima istruzione e
//    confermata alla fine, come uno script in IBEScript;
//  - AUTODDL (Impostazioni.AutoDdl, di norma attivo come in isql e
//    IBExpert): dopo ogni istruzione DDL riuscita la transazione si
//    conferma, così le istruzioni successive vedono gli oggetti appena
//    creati. Conferma anche le DML eseguite prima, come fa isql. Spento,
//    tutto lo script resta in una transazione, e un errore non lascia niente
//    a metà (installazione del package META);
//  - COMMIT, ROLLBACK (anche WORK e RETAIN) dello script agiscono sulla
//    transazione; ROLLBACK TO SAVEPOINT e SAVEPOINT vanno al server;
//  - al primo errore si annulla la transazione e ci si ferma, a meno di
//    Continua (o SET BAIL OFF nello script): allora si prosegue e alla
//    fine si conferma quello che è riuscito. L'interruzione chiesta
//    dall'utente annulla come un errore;
//  - con Prova tutto resta in una transazione, AUTODDL spento e COMMIT
//    ignorati, e alla fine si annulla. Uno script che usa un oggetto creato
//    da sé stesso fallisce in prova anche se nella realta' funzionerebbe:
//    senza conferma Firebird non rende disponibile l'oggetto ("Table
//    unknown", verificato su Firebird 5.0.3). Per quegli script il collaudo
//    si fa su una copia del database.
//
// Comandi gestiti qui e non dal server: SET TERM (nel divisore), SET
// AUTODDL, SET NAMES, SET SQL DIALECT, SET CLIENTLIB, SET BAIL, COMMIT,
// ROLLBACK, INPUT, EXIT, QUIT; i comandi di sola visualizzazione di isql
// (SET ECHO, SET LIST, SET STATS...) si ignorano con un avviso. CONNECT e
// CREATE DATABASE si rifiutano: il database lo sceglie chi ospita
// l'esecutore, e uno script non deve poter andare altrove.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Diagnostics,
  Data.DB,
  FireDAC.Comp.Client,
  zFb.Script.Splitter;

type
  // Connessione al database fallita o non aperta: non è un errore dello
  // script.
  EzFbErroreConnessione = class(Exception);

  TzFbTipoMessaggioScript = (tmIstruzione, tmEsito, tmAvviso, tmErrore, tmRiepilogo);

  TzFbImpostazioniEsecuzione = record
    Continua: Boolean;
    Prova: Boolean;
    AutoDdl: Boolean;
    // righe lette per ogni SELECT; 0 = tutte
    RigheMassime: Integer;
    // AutoDdl attivo, ci si ferma al primo errore, niente prova, tutte le
    // righe
    class function Predefinite: TzFbImpostazioniEsecuzione; static;
  end;

  TzFbEsitoEsecuzione = record
    Eseguite: Integer;
    Errori: Integer;
    // fermata da un errore, da EXIT/QUIT o dall'utente
    Fermata: Boolean;
    Interrotta: Boolean;
    // la transazione è stata annullata (errore, QUIT, interruzione, prova):
    // quello che non era già confermato non è nel database
    Annullata: Boolean;
    // risultati mostrati (SELECT, EXECUTE BLOCK con SUSPEND, procedure con
    // valori di uscita)
    Risultati: Integer;
    // primo errore: file (vuoto = il testo eseguito), riga e testo
    FileErrore: string;
    RigaErrore: Integer;
    TestoErrore: string;
    Millisecondi: Int64;
    function Riuscita: Boolean;
  end;

  // Parametri della connessione propria (CreaConFabbrica): SET NAMES,
  // SET SQL DIALECT e SET CLIENTLIB li cambiano prima dell'apertura.
  TzFbParametriConnessioneScript = record
    // nome del database nei messaggi
    Descrizione: string;
    Charset: string;
    SqlDialect: Integer;
    // percorso della fbclient.dll; vuoto = quella predefinita della fabbrica
    FbClient: string;
  end;

  // Apre e restituisce una connessione nuova, di proprieta' dell'esecutore.
  // Solleva un'eccezione se non riesce.
  TzFbFabbricaConnessione = reference to function(const Parametri: TzFbParametriConnessioneScript): TFDConnection;

  // NomeFile vuoto = il testo passato a EseguiTesto; Riga = 0 per i
  // messaggi che non riguardano un'istruzione.
  TzFbEventoMessaggioScript = procedure(Sender: TObject; Tipo: TzFbTipoMessaggioScript; const NomeFile: string; Riga: Integer; const Testo: string)
    of object;

  // DataSet è aperto e contiene le righe lette (al massimo RigheMassime);
  // va copiato durante l'evento, subito dopo si chiude.
  TzFbEventoRisultatoScript = procedure(Sender: TObject; const NomeFile: string; Riga: Integer; const TestoIstruzione: string; DataSet: TDataSet;
    Tagliato: Boolean; Millisecondi: Int64) of object;

  TzFbEsecutoreScript = class
  private
    FParametri: TzFbParametriConnessioneScript;
    FFabbrica: TzFbFabbricaConnessione;
    // vero con la connessione prestata: non si apre, non si chiude, non si
    // libera
    FPrestata: Boolean;
    FImpostazioni: TzFbImpostazioniEsecuzione;
    FDatabase: TFDConnection;
    FTransazione: TFDTransaction;
    FQuery: TFDQuery;
    FAutoDdl: Boolean;
    FContinua: Boolean;
    FProfondita: Integer;
    FEsito: TzFbEsitoEsecuzione;
    // file dell'istruzione corrente: vuoto per il testo di EseguiTesto
    FScriptCorrente: string;
    // cartella da cui si risolvono gli INPUT del testo principale
    FCartellaBase: string;
    FFermato: Boolean;
    FInterrompi: Boolean;
    FInEsecuzione: Boolean;
    // vero dopo il primo DDL eseguito in prova: spiega gli errori "Table
    // unknown" che ne seguono
    FDdlInProva: Boolean;
    // vero mentre il thread secondario lavora sul server: Interrompi allora
    // annulla l'istruzione in corso
    FSulServer: Boolean;
    // avanzamento per chi mostra l'attesa: istruzione n di m dello script
    // corrente, la sua riga, da quando è partita
    FNumeroIstruzione: Integer;
    FTotaleIstruzioni: Integer;
    FRigaCorrente: Integer;
    FCronometroIstruzione: TStopwatch;
    FCronometroTotale: TStopwatch;
    // il thread che lavora sul server (TzFbLavoroSulServer), creato da
    // SulServer alla prima chiamata e liberato da FermaLavoratore
    FLavoratore: TThread;

    FOnMessaggio: TzFbEventoMessaggioScript;
    FOnRisultato: TzFbEventoRisultatoScript;
    FOnAvanzamento: TNotifyEvent;
    FOnAttesa: TNotifyEvent;

    procedure PreparaComandi;
    procedure LiberaComandi;
    function ConnessioneAperta: Boolean;

    procedure SulServer(const Lavoro: TProc);
    procedure FermaLavoratore;
    procedure ConfermaTransazione;

    procedure IniziaTransazione;
    procedure Conferma(const Motivo: string);
    procedure Annulla(const Motivo: string);

    procedure EseguiIstruzioni(const Testo: string; RigaIniziale: Integer);
    procedure EseguiIstruzione(const Istruzione: TzFbIstruzioneScript);
    procedure EseguiSulServer(const Istruzione: TzFbIstruzioneScript; const Parole: TArray<string>);
    procedure EseguiConservandoACapo(const Testo: string);
    function RestituisceRighe(out Certo: Boolean): Boolean;
    function GestisciSet(const Istruzione: TzFbIstruzioneScript; const Parole: TArray<string>): Boolean;
    procedure GestisciFineTransazione(const Istruzione: TzFbIstruzioneScript; const Parole: TArray<string>);
    procedure GestisciInput(const Istruzione: TzFbIstruzioneScript);
    procedure FermaSeNonContinua(const Motivo: string);

    procedure Messaggio(Tipo: TzFbTipoMessaggioScript; Riga: Integer; const Testo: string);
    procedure Esito(const Istruzione: TzFbIstruzioneScript; const Testo: string);
    procedure Avviso(const Istruzione: TzFbIstruzioneScript; const Testo: string);
    procedure Errore(const Istruzione: TzFbIstruzioneScript; const Testo: string);
    function GetConnesso: Boolean;
  public
    // Connessione prestata: resta di chi la passa, che la apre prima di
    // EseguiTesto e la libera solo dopo l'esecutore.
    constructor Create(Database: TFDConnection);
    // Connessione propria, aperta dalla fabbrica alla prima esecuzione.
    constructor CreaConFabbrica(const Parametri: TzFbParametriConnessioneScript; const Fabbrica: TzFbFabbricaConnessione);
    destructor Destroy; override;

    // SET NAMES, SET SQL DIALECT e SET CLIENTLIB in testa allo script
    // passano ai parametri della connessione propria (dal 2026-11-15). Serve
    // solo prima dell'apertura: chi apre la connessione prima di EseguiTesto
    // (zFbScript, per mostrare l'attesa) la chiama prima di Connetti;
    // EseguiTesto la chiama da sé se la connessione non è ancora aperta.
    // Con la connessione prestata o già aperta non fa niente.
    procedure ApplicaImpostazioniIniziali(const Testo: string);

    // Con la connessione propria la apre se non lo è già; con quella
    // prestata controlla che sia aperta. Solleva EzFbErroreConnessione.
    procedure Connetti;
    // Annulla la transazione dell'esecutore se è rimasta aperta; con la
    // connessione propria la chiude.
    procedure Disconnetti;

    // Esegue un testo come unità di lavoro. NomeFile serve agli INPUT
    // relativi e ai messaggi (vuoto per un testo mai salvato);
    // RigaIniziale è la riga del testo nell'editor (per la selezione).
    function EseguiTesto(const Testo, NomeFile: string; RigaIniziale: Integer; const Impostazioni: TzFbImpostazioniEsecuzione): TzFbEsitoEsecuzione;

    // Chiesta da OnAvanzamento, OnAttesa o da un pulsante: un'istruzione in
    // corso sul server si annulla subito, altrimenti l'esecuzione si ferma
    // prima dell'istruzione successiva; la transazione si annulla.
    procedure Interrompi;

    // Secondi dall'inizio dell'istruzione in corso e dell'esecuzione
    function SecondiIstruzione: Double;
    function SecondiTotali: Double;

    property Parametri: TzFbParametriConnessioneScript read FParametri;
    property Database: TFDConnection read FDatabase;
    property Prestata: Boolean read FPrestata;
    property Connesso: Boolean read GetConnesso;
    property InEsecuzione: Boolean read FInEsecuzione;
    property NumeroIstruzione: Integer read FNumeroIstruzione;
    property TotaleIstruzioni: Integer read FTotaleIstruzioni;
    property RigaCorrente: Integer read FRigaCorrente;
    // file dell'istruzione in corso: vuoto per il testo passato a EseguiTesto
    property ScriptCorrente: string read FScriptCorrente;

    property OnMessaggio: TzFbEventoMessaggioScript read FOnMessaggio write FOnMessaggio;
    property OnRisultato: TzFbEventoRisultatoScript read FOnRisultato write FOnRisultato;
    property OnAvanzamento: TNotifyEvent read FOnAvanzamento write FOnAvanzamento;
    // Chiamato nel thread principale mentre il server lavora, all'inizio e
    // poi ogni quarto di secondo: la finestra si ridisegna e aggiorna il
    // tempo trascorso. Deve smaltire i messaggi di Windows (vedi in testa)
    property OnAttesa: TNotifyEvent read FOnAttesa write FOnAttesa;
  end;

// Il messaggio del server senza i prefissi "[FireDAC][Phys][FB]".
function TestoErroreScript(E: Exception): string;

implementation

uses
  Winapi.Windows,
  System.IOUtils,
  System.StrUtils,
  System.SyncObjs,
  System.RegularExpressions,
  System.Generics.Collections,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  FireDAC.Stan.Error,
  FireDAC.DApt,
  FireDAC.Phys.IBBase,
  FireDAC.Phys.IBWrapper;

const
  ProfonditaMassima = 16;

  // Comandi di isql che cambiano solo come si mostrano i risultati: non
  // hanno senso qui e non devono arrivare al server, che li rifiuterebbe.
  ComandiSetVisualizzazione: array [0 .. 16] of string = ('ECHO', 'LIST', 'COUNT', 'STATS', 'PLAN', 'PLANONLY', 'BLOBDISPLAY', 'BLOB',
    'WARNINGS', 'WNG', 'HEADING', 'ROWCOUNT', 'TIME', 'PER_TABLE_STATS', 'EXPLAIN', 'MAXROWS', 'KEEP_TRAN_PARAMS');

  // Comandi interattivi di isql: non sono SQL e non si possono emulare.
  ComandiIsql: array [0 .. 6] of string = ('SHOW', 'HELP', 'OUTPUT', 'SHELL', 'EDIT', 'BLOBDUMP', 'BLOBVIEW');

  ComandiDdl: array [0 .. 7] of string = ('CREATE', 'ALTER', 'DROP', 'RECREATE', 'DECLARE', 'COMMENT', 'GRANT', 'REVOKE');

function InElenco(const Parola: string; const Elenco: array of string): Boolean;
var
  Voce: string;
begin
  for Voce in Elenco do
    if Voce = Parola then
      Exit(True);

  Result := False;
end;

// Prime parole dell'istruzione, in maiuscolo, finché sono parole separate
// da spazi: bastano a riconoscere il comando.
function PrimeParole(const Testo: string; Quante: Integer): TArray<string>;
var
  Elenco: TList<string>;
  Posizione, Inizio, Lunghezza: Integer;
begin
  Elenco := TList<string>.Create;
  try
    Lunghezza := Length(Testo);
    Posizione := 1;

    while (Elenco.Count < Quante) and (Posizione <= Lunghezza) do
    begin
      while (Posizione <= Lunghezza) and CharInSet(Testo[Posizione], [' ', #9, #10, #13]) do
        Inc(Posizione);

      Inizio := Posizione;

      while (Posizione <= Lunghezza) and CharInSet(Testo[Posizione], ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '_', '$']) do
        Inc(Posizione);

      if Posizione = Inizio then
        Break;

      Elenco.Add(UpperCase(Copy(Testo, Inizio, Posizione - Inizio)));
    end;

    // le posizioni mancanti restano stringhe vuote: Parole[3] si legge
    // sempre senza controllare la lunghezza
    while Elenco.Count < Quante do
      Elenco.Add('');

    Result := Elenco.ToArray;
  finally
    Elenco.Free;
  end;
end;

function PrimaRiga(const Testo: string): string;
var
  Fine: Integer;
begin
  Fine := Testo.IndexOfAny([#13, #10]);

  if Fine >= 0 then
    Result := Testo.Substring(0, Fine).TrimRight + ' ...'
  else
    Result := Testo;
end;

function TestoErroreScript(E: Exception): string;
begin
  Result := TRegEx.Replace(E.Message, '^(\[[^\]]*\])+\s*', '').Trim;
end;

function DescrizioneRigheModificate(Righe: Integer): string;
begin
  if Righe = 1 then
    Result := '1 riga modificata'
  else
    Result := Format('%d righe modificate', [Righe]);
end;

// Un percorso relativo si intende rispetto a Cartella.
function PercorsoAssoluto(const Percorso, Cartella: string): string;
begin
  Result := Trim(Percorso);

  if (Result <> '') and not TPath.IsPathRooted(Result) then
    Result := TPath.GetFullPath(TPath.Combine(Cartella, Result));
end;

{ TzFbImpostazioniEsecuzione }

class function TzFbImpostazioniEsecuzione.Predefinite: TzFbImpostazioniEsecuzione;
begin
  Result := Default (TzFbImpostazioniEsecuzione);
  Result.AutoDdl := True;
end;

{ TzFbEsitoEsecuzione }

function TzFbEsitoEsecuzione.Riuscita: Boolean;
begin
  Result := (Errori = 0) and not Interrotta;
end;

{ TzFbEsecutoreScript }

constructor TzFbEsecutoreScript.Create(Database: TFDConnection);
begin
  inherited Create;

  if not Assigned(Database) then
    raise EArgumentNilException.Create('TzFbEsecutoreScript.Create: connessione mancante');

  FDatabase := Database;
  FPrestata := True;
  FParametri.Descrizione := Database.Params.Database;
end;

constructor TzFbEsecutoreScript.CreaConFabbrica(const Parametri: TzFbParametriConnessioneScript; const Fabbrica: TzFbFabbricaConnessione);
begin
  inherited Create;

  if not Assigned(Fabbrica) then
    raise EArgumentNilException.Create('TzFbEsecutoreScript.CreaConFabbrica: fabbrica mancante');

  FParametri := Parametri;
  FFabbrica := Fabbrica;
  FPrestata := False;
end;

destructor TzFbEsecutoreScript.Destroy;
begin
  // Disconnetti ferma anche il thread di lavoro
  Disconnetti;

  inherited;
end;

function TzFbEsecutoreScript.GetConnesso: Boolean;
begin
  Result := Assigned(FDatabase) and FDatabase.Connected;
end;

// Vero quando SET NAMES, SET SQL DIALECT e SET CLIENTLIB non possono più
// valere: la connessione prestata è aperta per definizione, quella propria
// dopo la prima esecuzione.
function TzFbEsecutoreScript.ConnessioneAperta: Boolean;
begin
  Result := FPrestata or Assigned(FDatabase);
end;

procedure TzFbEsecutoreScript.PreparaComandi;
begin
  if Assigned(FQuery) then
    Exit;

  FTransazione := TFDTransaction.Create(nil);
  FTransazione.Connection := FDatabase;
  FTransazione.Options.Isolation := xiReadCommitted;
  FTransazione.Options.AutoStart := True;
  FTransazione.Options.AutoStop := False;
  FTransazione.Options.ReadOnly := False;

  // la transazione predefinita di una connessione prestata resta quella del
  // proprietario: le sue query non devono finire nella transazione dello
  // script
  if not FPrestata then
  begin
    FDatabase.Transaction := FTransazione;
    FDatabase.UpdateTransaction := FTransazione;
  end;

  FQuery := TFDQuery.Create(nil);
  FQuery.Connection := FDatabase;
  FQuery.Transaction := FTransazione;
  FQuery.UpdateTransaction := FTransazione;

  // il testo va al server così com'è: niente parametri ":nome" (i corpi
  // PSQL ne sono pieni), niente macro "!nome" e "&nome", niente sequenze
  // di escape "{fn ...}"
  FQuery.ResourceOptions.ParamCreate := False;
  FQuery.ResourceOptions.MacroCreate := False;
  FQuery.ResourceOptions.MacroExpand := False;
  FQuery.ResourceOptions.EscapeExpand := False;
  FQuery.ResourceOptions.DirectExecute := True;
  FQuery.ResourceOptions.CmdExecMode := amBlocking;

  // le righe si leggono tutte (fino al limite) all'apertura: chi riceve
  // OnRisultato le copia, poi il cursore si chiude
  FQuery.FetchOptions.Mode := fmAll;
  FQuery.FetchOptions.Unidirectional := False;
  FQuery.FetchOptions.Items := FQuery.FetchOptions.Items - [fiMeta];

  FQuery.UpdateOptions.ReadOnly := True;
  FQuery.UpdateOptions.RequestLive := False;
end;

procedure TzFbEsecutoreScript.LiberaComandi;
begin
  FreeAndNil(FQuery);

  if Assigned(FTransazione) and FTransazione.Active then
    try
      FTransazione.Rollback;
    except
      // una connessione caduta non deve impedire di chiudere
    end;

  FreeAndNil(FTransazione);
end;

procedure TzFbEsecutoreScript.Connetti;
begin
  if FPrestata then
  begin
    if not FDatabase.Connected then
      raise EzFbErroreConnessione.Create('la connessione a ' + FParametri.Descrizione + ' non è aperta');

    PreparaComandi;
    Exit;
  end;

  if Assigned(FDatabase) then
    Exit;

  try
    FDatabase := FFabbrica(FParametri);
    PreparaComandi;
  except
    on E: Exception do
    begin
      // un tentativo a metà non deve restare: il prossimo riparte da zero
      LiberaComandi;
      FreeAndNil(FDatabase);
      raise EzFbErroreConnessione.Create('connessione a ' + FParametri.Descrizione + ' non riuscita: ' + TestoErroreScript(E));
    end;
  end;
end;

procedure TzFbEsecutoreScript.Disconnetti;
begin
  // prima il thread di lavoro: e' l'unico altro che usa la connessione
  FermaLavoratore;
  LiberaComandi;

  if not FPrestata then
    FreeAndNil(FDatabase);
end;

procedure TzFbEsecutoreScript.Interrompi;
begin
  if not FInEsecuzione then
    Exit;

  FInterrompi := True;

  // fb_cancel_operation si chiama da un thread diverso da quello che
  // aspetta il server: qui è il principale, mentre il secondario è fermo
  // nella chiamata al client
  if FSulServer and Assigned(FDatabase) and FDatabase.Connected then
    try
      TIBDatabase(FDatabase.ConnectionIntf.CliObj).Cancel;
    except
      // niente da annullare (l'istruzione è appena finita): resta la
      // fermata prima dell'istruzione successiva
    end;
end;

function TzFbEsecutoreScript.SecondiIstruzione: Double;
begin
  Result := FCronometroIstruzione.Elapsed.TotalSeconds;
end;

function TzFbEsecutoreScript.SecondiTotali: Double;
begin
  Result := FCronometroTotale.Elapsed.TotalSeconds;
end;

type
  // Il thread che lavora sul server per SulServer: uno per esecutore, che
  // aspetta un lavoro, lo esegue, segnala la fine e torna ad aspettare (vedi
  // in testa perche' non uno per istruzione). L'eccezione del lavoro resta
  // al thread e la rilancia chi aspetta, nel thread principale
  TzFbLavoroSulServer = class(TThread)
  private
    FLavoro: TProc;
    FErrore: TObject;
    // c'e' un lavoro da fare, oppure il thread deve finire
    FRichiesta: TEvent;
    // il lavoro affidato con Avvia e' finito
    FFinito: TEvent;
  protected
    procedure Execute; override;
    procedure TerminatedSet; override;
  public
    constructor Create;
    destructor Destroy; override;
    // Un lavoro per volta: il successivo solo dopo che Finito e' scattato
    procedure Avvia(const Lavoro: TProc);
    // da rilanciare: chi la prende diventa proprietario
    function PrendiErrore: TObject;
    property Finito: TEvent read FFinito;
  end;

constructor TzFbLavoroSulServer.Create;
begin
  // prima del thread, che parte subito e li usa
  FRichiesta := TEvent.Create(nil, False, False, '');
  FFinito := TEvent.Create(nil, True, False, '');

  inherited Create(False);
end;

destructor TzFbLavoroSulServer.Destroy;
begin
  // ferma il thread e lo aspetta: gli eventi servono fino a quel momento
  inherited;

  FErrore.Free;
  FRichiesta.Free;
  FFinito.Free;
end;

procedure TzFbLavoroSulServer.TerminatedSet;
begin
  // sveglia il thread fermo in attesa di un lavoro
  FRichiesta.SetEvent;
end;

procedure TzFbLavoroSulServer.Execute;
begin
  while not Terminated do
  begin
    FRichiesta.WaitFor(INFINITE);

    if Terminated then
      Break;

    try
      try
        FLavoro();
      except
        FErrore := AcquireExceptionObject;
      end;
    finally
      FLavoro := nil;
      FFinito.SetEvent;
    end;
  end;
end;

procedure TzFbLavoroSulServer.Avvia(const Lavoro: TProc);
begin
  FreeAndNil(FErrore);
  FFinito.ResetEvent;
  FLavoro := Lavoro;
  FRichiesta.SetEvent;
end;

function TzFbLavoroSulServer.PrendiErrore: TObject;
begin
  Result := FErrore;
  FErrore := nil;
end;

procedure TzFbEsecutoreScript.FermaLavoratore;
begin
  // nessun lavoro puo' essere in corso: SulServer non esce prima della fine
  FreeAndNil(FLavoratore);
end;

procedure TzFbEsecutoreScript.SulServer(const Lavoro: TProc);
var
  Lavoratore: TzFbLavoroSulServer;
  Maniglia: THandle;
  Errore: TObject;
begin
  FCronometroIstruzione := TStopwatch.StartNew;

  // prima di partire: la finestra mostra l'istruzione che sta per andare al
  // server, non quella prima
  if Assigned(FOnAttesa) then
    FOnAttesa(Self);

  if not Assigned(FLavoratore) then
    FLavoratore := TzFbLavoroSulServer.Create;

  Lavoratore := TzFbLavoroSulServer(FLavoratore);
  Lavoratore.Avvia(Lavoro);
  FSulServer := True;
  try
    try
      Maniglia := Lavoratore.Finito.Handle;

      // MsgWaitForMultipleObjects si sveglia anche per i messaggi della
      // finestra: il disegno e i clic su Interrompi non aspettano il quarto
      // di secondo. Senza OnAttesa nessuno toglierebbe i messaggi dalla
      // coda, e l'attesa ripartirebbe subito: si aspetta il lavoro e basta
      if Assigned(FOnAttesa) then
        while MsgWaitForMultipleObjects(1, Maniglia, False, 250, QS_ALLINPUT) <> WAIT_OBJECT_0 do
          FOnAttesa(Self);
    finally
      // anche se OnAttesa ha sollevato un'eccezione: non si esce mentre il
      // thread sta ancora usando la connessione
      Lavoratore.Finito.WaitFor(INFINITE);
    end;
  finally
    FSulServer := False;
  end;

  Errore := Lavoratore.PrendiErrore;

  if Assigned(Errore) then
    raise Errore;
end;

procedure TzFbEsecutoreScript.ConfermaTransazione;
begin
  // il DDL Firebird si applica alla conferma: un CREATE INDEX su una tabella
  // grande lavora qui, non nell'istruzione
  SulServer(
    procedure
    begin
      FTransazione.Commit;
    end);
end;

procedure TzFbEsecutoreScript.IniziaTransazione;
begin
  Connetti;

  if not FTransazione.Active then
    FTransazione.StartTransaction;
end;

procedure TzFbEsecutoreScript.Conferma(const Motivo: string);
begin
  if Assigned(FTransazione) and FTransazione.Active then
  begin
    ConfermaTransazione;

    if Motivo <> '' then
      Messaggio(tmRiepilogo, 0, Motivo);
  end;
end;

procedure TzFbEsecutoreScript.Annulla(const Motivo: string);
begin
  if Assigned(FTransazione) and FTransazione.Active then
  begin
    FTransazione.Rollback;
    FEsito.Annullata := True;

    if Motivo <> '' then
      Messaggio(tmRiepilogo, 0, Motivo);
  end;
end;

procedure TzFbEsecutoreScript.Messaggio(Tipo: TzFbTipoMessaggioScript; Riga: Integer; const Testo: string);
begin
  if Assigned(FOnMessaggio) then
    FOnMessaggio(Self, Tipo, FScriptCorrente, Riga, Testo);
end;

procedure TzFbEsecutoreScript.Esito(const Istruzione: TzFbIstruzioneScript; const Testo: string);
begin
  Messaggio(tmEsito, Istruzione.Riga, Testo);
end;

procedure TzFbEsecutoreScript.Avviso(const Istruzione: TzFbIstruzioneScript; const Testo: string);
begin
  Messaggio(tmAvviso, Istruzione.Riga, Testo);
end;

procedure TzFbEsecutoreScript.Errore(const Istruzione: TzFbIstruzioneScript; const Testo: string);
begin
  Inc(FEsito.Errori);

  if FEsito.RigaErrore = 0 then
  begin
    FEsito.FileErrore := FScriptCorrente;
    FEsito.RigaErrore := Istruzione.Riga;
    FEsito.TestoErrore := Testo;
  end;

  Messaggio(tmErrore, Istruzione.Riga, Testo);
end;

procedure TzFbEsecutoreScript.FermaSeNonContinua(const Motivo: string);
begin
  if FContinua then
    Exit;

  Annulla(Motivo);
  FFermato := True;
end;

function TzFbEsecutoreScript.EseguiTesto(const Testo, NomeFile: string; RigaIniziale: Integer; const Impostazioni: TzFbImpostazioniEsecuzione)
  : TzFbEsitoEsecuzione;
var
  Cronometro: TStopwatch;
begin
  if FInEsecuzione then
    raise Exception.Create('un''esecuzione è già in corso su questa connessione');

  FImpostazioni := Impostazioni;
  FAutoDdl := Impostazioni.AutoDdl and not Impostazioni.Prova;
  FContinua := Impostazioni.Continua;
  FEsito := Default (TzFbEsitoEsecuzione);
  FFermato := False;
  FInterrompi := False;
  FDdlInProva := False;
  FProfondita := 0;
  FScriptCorrente := '';
  FNumeroIstruzione := 0;
  FTotaleIstruzioni := 0;
  FRigaCorrente := 0;
  FCronometroIstruzione := TStopwatch.StartNew;
  FCronometroTotale := TStopwatch.StartNew;

  if NomeFile <> '' then
    FCartellaBase := ExtractFilePath(NomeFile)
  else
    FCartellaBase := GetCurrentDir;

  Cronometro := TStopwatch.StartNew;
  FInEsecuzione := True;
  try
    // la connessione si controlla qui e non alla prima istruzione: un errore
    // di connessione deve uscire subito, non come errore di riga. Prima di
    // aprirla si leggono i SET NAMES, SET SQL DIALECT e SET CLIENTLIB in
    // testa allo script, che altrimenti troverebbero la connessione già
    // aperta e sarebbero ignorati
    ApplicaImpostazioniIniziali(Testo);

    Connetti;

    EseguiIstruzioni(Testo, RigaIniziale);

    // anche quando l'istruzione annullata dal server ha già fermato
    // l'esecuzione come un errore: per chi legge l'esito è un'interruzione
    if FInterrompi then
    begin
      FEsito.Interrotta := True;

      if not FFermato then
      begin
        Annulla('interrotto: transazione annullata');
        FFermato := True;
      end;
    end;

    if not FFermato then
    begin
      if Impostazioni.Prova then
        Annulla('prova: transazione annullata, il database non è stato modificato')
      else if Assigned(FTransazione) and FTransazione.Active then
      begin
        ConfermaTransazione;

        if FEsito.Errori = 0 then
          Messaggio(tmRiepilogo, 0, 'confermato')
        else
          Messaggio(tmRiepilogo, 0, Format('confermato con %d %s (prosegui dopo un errore)', [FEsito.Errori,
            IfThen(FEsito.Errori = 1, 'errore', 'errori')]));
      end;
    end;
  finally
    FInEsecuzione := False;
    FEsito.Fermata := FFermato;
    FEsito.Millisecondi := Cronometro.ElapsedMilliseconds;
    Result := FEsito;
  end;
end;

procedure TzFbEsecutoreScript.EseguiIstruzioni(const Testo: string; RigaIniziale: Integer);
var
  Istruzioni: TzFbIstruzioniScript;
  Istruzione: TzFbIstruzioneScript;
  Indice: Integer;
  NumeroPrecedente, TotalePrecedente, RigaPrecedente: Integer;
begin
  Istruzioni := DividiScript(Testo);

  // l'avanzamento è dello script corrente: con INPUT conta le istruzioni
  // del file incluso, poi torna a quelle di chi lo include
  NumeroPrecedente := FNumeroIstruzione;
  TotalePrecedente := FTotaleIstruzioni;
  RigaPrecedente := FRigaCorrente;
  try
    for Indice := 0 to High(Istruzioni) do
    begin
      if FInterrompi then
        Break;

      // la riga si riporta a quella dell'editor: con una selezione il testo
      // eseguito non comincia dalla riga 1
      Istruzione := Istruzioni[Indice];
      Istruzione.Riga := Istruzione.Riga + RigaIniziale - 1;

      FNumeroIstruzione := Indice + 1;
      FTotaleIstruzioni := Length(Istruzioni);
      FRigaCorrente := Istruzione.Riga;

      try
        EseguiIstruzione(Istruzione);
      except
        on E: EzFbErroreConnessione do
          raise;
        on E: Exception do
        begin
          // imprevisto fuori dal server (file illeggibile, INPUT fallito,
          // conferma rifiutata): stessa regola degli errori del server
          Errore(Istruzione, TestoErroreScript(E));
          FermaSeNonContinua('transazione annullata');
        end;
      end;

      if FFermato then
        Break;

      if Assigned(FOnAvanzamento) then
        FOnAvanzamento(Self);
    end;
  finally
    FNumeroIstruzione := NumeroPrecedente;
    FTotaleIstruzioni := TotalePrecedente;
    FRigaCorrente := RigaPrecedente;
  end;
end;

procedure TzFbEsecutoreScript.EseguiIstruzione(const Istruzione: TzFbIstruzioneScript);
var
  Parole: TArray<string>;
begin
  Parole := PrimeParole(Istruzione.Testo, 4);

  Messaggio(tmIstruzione, Istruzione.Riga, PrimaRiga(Istruzione.Testo));

  if (Parole[0] = 'SET') and GestisciSet(Istruzione, Parole) then
    Exit;

  if ((Parole[0] = 'COMMIT') or (Parole[0] = 'ROLLBACK')) and not InElenco('TO', Parole) then
  begin
    GestisciFineTransazione(Istruzione, Parole);
    Exit;
  end;

  if Parole[0] = 'INPUT' then
  begin
    GestisciInput(Istruzione);
    Exit;
  end;

  if (Parole[0] = 'EXIT') or (Parole[0] = 'QUIT') then
  begin
    if (Parole[0] = 'EXIT') and not FImpostazioni.Prova then
      Conferma('EXIT: transazione confermata, esecuzione terminata')
    else
    begin
      Annulla('QUIT: transazione annullata, esecuzione terminata');
      // anche senza niente da annullare: lo script ha chiesto di non tenere
      FEsito.Annullata := True;
    end;

    FFermato := True;
    Exit;
  end;

  if (Parole[0] = 'CONNECT') or ((Parole[0] = 'CREATE') and ((Parole[1] = 'DATABASE') or (Parole[1] = 'SCHEMA'))) or
    ((Parole[0] = 'DROP') and (Parole[1] = 'DATABASE')) then
    Errore(Istruzione, Format('%s non ammesso: il database è già scelto e uno script non lo può cambiare', [Trim(Parole[0] + ' ' + Parole[1])]))
  else if InElenco(Parole[0], ComandiIsql) then
    Errore(Istruzione, Format('%s è un comando interattivo di isql, non SQL: non si esegue', [Parole[0]]))
  else if (Parole[0] = 'EXECUTE') and (Parole[1] = 'IBEBLOCK') then
    Errore(Istruzione, 'EXECUTE IBEBLOCK è un''estensione di IBExpert: serve IBEScript')
  else if (Parole[0] = 'SET') and (Parole[1] = 'TRANSACTION') then
    Errore(Istruzione, 'SET TRANSACTION non supportato: la transazione dello script è sempre READ COMMITTED')
  else
  begin
    EseguiSulServer(Istruzione, Parole);
    Exit;
  end;

  // errori dei comandi rifiutati qui sopra: stessa regola di quelli del
  // server
  FermaSeNonContinua('transazione annullata');
end;

// Fino al 2026-11-15 SET NAMES, SET SQL DIALECT e SET CLIENTLIB in testa a
// uno script erano sempre ignorati: EseguiTesto apre la connessione prima
// della prima istruzione (già così in zFbScript.Esecutore), e i comandi
// trovavano la connessione aperta. Qui si leggono le istruzioni iniziali,
// finché sono comandi SET gestiti dall'esecutore, e i tre parametri di
// apertura passano a FParametri; le stesse istruzioni, eseguite poi,
// scrivono l'esito senza avviso perché il valore coincide.
procedure TzFbEsecutoreScript.ApplicaImpostazioniIniziali(const Testo: string);
var
  Istruzioni: TzFbIstruzioniScript;
  Indice: Integer;
  Parole: TArray<string>;
  Corrispondenza: TMatch;
  Dialetto: Integer;
begin
  if ConnessioneAperta then
    Exit;

  Istruzioni := DividiScript(Testo);

  for Indice := 0 to High(Istruzioni) do
  begin
    Parole := PrimeParole(Istruzioni[Indice].Testo, 4);

    if Parole[0] <> 'SET' then
      Break;

    if Parole[1] = 'NAMES' then
    begin
      if Parole[2] <> '' then
        FParametri.Charset := Parole[2];
    end
    else if (Parole[1] = 'SQL') and (Parole[2] = 'DIALECT') then
    begin
      if TryStrToInt(Parole[3], Dialetto) and (Dialetto in [1, 3]) then
        FParametri.SqlDialect := Dialetto;
    end
    else if Parole[1] = 'CLIENTLIB' then
    begin
      Corrispondenza := TRegEx.Match(Istruzioni[Indice].Testo, '^SET\s+CLIENTLIB\s+[''"]([^''"]*)[''"]', [roIgnoreCase]);

      if Corrispondenza.Success then
        FParametri.FbClient := Corrispondenza.Groups[1].Value;
    end
    else if (Parole[1] = 'AUTODDL') or (Parole[1] = 'AUTO') or (Parole[1] = 'BAIL') or InElenco(Parole[1], ComandiSetVisualizzazione) then
      // comandi dell'esecutore che non toccano la connessione: si guarda oltre
      Continue
    else
      // SET GENERATOR, SET STATISTICS...: SQL vero, la testa è finita
      Break;
  end;
end;

function TzFbEsecutoreScript.GestisciSet(const Istruzione: TzFbIstruzioneScript; const Parole: TArray<string>): Boolean;
var
  Corrispondenza: TMatch;
  Dialetto: Integer;
begin
  Result := True;

  if (Parole[1] = 'AUTODDL') or (Parole[1] = 'AUTO') then
  begin
    if FImpostazioni.Prova then
      Esito(Istruzione, 'ignorato: in prova AUTODDL resta spento')
    else
    begin
      if Parole[2] = 'ON' then
        FAutoDdl := True
      else if Parole[2] = 'OFF' then
        FAutoDdl := False
      else
        // senza argomento isql lo inverte
        FAutoDdl := not FAutoDdl;

      if FAutoDdl then
        Esito(Istruzione, 'AUTODDL attivo')
      else
        Esito(Istruzione, 'AUTODDL spento');
    end;
  end
  else if Parole[1] = 'NAMES' then
  begin
    // già applicato prima dell'apertura (ApplicaImpostazioniIniziali), o
    // uguale a quello della connessione: niente da ignorare
    if ConnessioneAperta and not SameText(Parole[2], FParametri.Charset) then
      Avviso(Istruzione, 'SET NAMES ignorato: la connessione è già aperta')
    else
    begin
      FParametri.Charset := Parole[2];
      Esito(Istruzione, 'set di caratteri della connessione: ' + Parole[2]);
    end;
  end
  else if (Parole[1] = 'SQL') and (Parole[2] = 'DIALECT') then
  begin
    if not TryStrToInt(Parole[3], Dialetto) or not(Dialetto in [1, 3]) then
      Avviso(Istruzione, 'dialetto non valido: ' + Parole[3])
    else if ConnessioneAperta and (Dialetto <> FParametri.SqlDialect) then
      Avviso(Istruzione, 'SET SQL DIALECT ignorato: la connessione è già aperta')
    else
    begin
      FParametri.SqlDialect := Dialetto;
      Esito(Istruzione, 'dialetto ' + Parole[3]);
    end;
  end
  else if Parole[1] = 'CLIENTLIB' then
  begin
    Corrispondenza := TRegEx.Match(Istruzione.Testo, '^SET\s+CLIENTLIB\s+[''"]([^''"]*)[''"]', [roIgnoreCase]);

    if ConnessioneAperta and not(Corrispondenza.Success and SameText(Corrispondenza.Groups[1].Value, FParametri.FbClient)) then
      Avviso(Istruzione, 'SET CLIENTLIB ignorato: la connessione è già aperta')
    else if Corrispondenza.Success then
    begin
      FParametri.FbClient := Corrispondenza.Groups[1].Value;
      Esito(Istruzione, 'libreria client: ' + FParametri.FbClient);
    end
    else
      Avviso(Istruzione, 'SET CLIENTLIB senza percorso fra apici: ignorato');
  end
  else if Parole[1] = 'BAIL' then
  begin
    FContinua := Parole[2] = 'OFF';

    if FContinua then
      Esito(Istruzione, 'BAIL spento: dopo un errore si prosegue')
    else
      Esito(Istruzione, 'BAIL attivo: ci si ferma al primo errore');
  end
  else if InElenco(Parole[1], ComandiSetVisualizzazione) then
    Esito(Istruzione, 'ignorato: impostazione di visualizzazione di isql')
  else
    // SET GENERATOR, SET STATISTICS, SET DEFAULT, SET BIND, SET ROLE...:
    // SQL vero, va al server
    Result := False;
end;

procedure TzFbEsecutoreScript.GestisciFineTransazione(const Istruzione: TzFbIstruzioneScript; const Parole: TArray<string>);
var
  Mantieni: Boolean;
begin
  Mantieni := InElenco('RETAIN', Parole);

  // capita di solito dopo un DDL con AUTODDL, che ha già confermato
  if not Assigned(FTransazione) or not FTransazione.Active then
  begin
    if Parole[0] = 'COMMIT' then
      Esito(Istruzione, 'niente da confermare: già confermato')
    else
      Esito(Istruzione, 'niente da annullare: nessuna modifica in sospeso');
    Exit;
  end;

  if Parole[0] = 'COMMIT' then
  begin
    if FImpostazioni.Prova then
      Esito(Istruzione, 'COMMIT non eseguito (prova)')
    else if Mantieni then
    begin
      FTransazione.CommitRetaining;
      Esito(Istruzione, 'confermato (RETAIN)');
    end
    else
    begin
      ConfermaTransazione;
      Esito(Istruzione, 'confermato');
    end;
  end
  else if Mantieni then
  begin
    FTransazione.RollbackRetaining;
    Esito(Istruzione, 'annullato (RETAIN)');
  end
  else
  begin
    FTransazione.Rollback;
    Esito(Istruzione, 'annullato');
  end;
end;

procedure TzFbEsecutoreScript.GestisciInput(const Istruzione: TzFbIstruzioneScript);
var
  Corrispondenza: TMatch;
  NomeFile, ScriptPrecedente, Cartella: string;
  Indice: Integer;
begin
  Corrispondenza := TRegEx.Match(Istruzione.Testo, '^INPUT\s+(?:''([^'']*)''|"([^"]*)"|(\S+))', [roIgnoreCase]);

  NomeFile := '';

  // Groups contiene solo fino all'ultimo gruppo catturato: con il nome fra
  // apici il gruppo 2 e il 3 non ci sono, e leggerli solleva
  if Corrispondenza.Success then
    for Indice := 1 to Corrispondenza.Groups.Count - 1 do
      NomeFile := NomeFile + Corrispondenza.Groups[Indice].Value;

  if NomeFile = '' then
  begin
    Errore(Istruzione, 'INPUT senza nome di file');
    FermaSeNonContinua('transazione annullata');
    Exit;
  end;

  // relativo alla cartella dello script che lo include, non alla cartella
  // corrente
  if FScriptCorrente <> '' then
    Cartella := ExtractFilePath(FScriptCorrente)
  else
    Cartella := FCartellaBase;

  NomeFile := PercorsoAssoluto(NomeFile, Cartella);

  if not TFile.Exists(NomeFile) then
  begin
    Errore(Istruzione, 'script non trovato: ' + NomeFile);
    FermaSeNonContinua('transazione annullata');
    Exit;
  end;

  if FProfondita >= ProfonditaMassima then
  begin
    Errore(Istruzione, Format('INPUT annidati oltre %d livelli: probabile ciclo (%s)', [ProfonditaMassima, NomeFile]));
    FermaSeNonContinua('transazione annullata');
    Exit;
  end;

  Esito(Istruzione, 'esegue ' + NomeFile);

  ScriptPrecedente := FScriptCorrente;
  FScriptCorrente := NomeFile;
  Inc(FProfondita);
  try
    EseguiIstruzioni(LeggiScriptTollerante(NomeFile), 1);
  finally
    Dec(FProfondita);
    FScriptCorrente := ScriptPrecedente;
  end;
end;

// Esegue l'istruzione con isc_dsql_execute_immediate, senza passare dal
// preprocessore di FireDAC: quello riscrive sempre gli a capo del comando in
// LF (TFDPhysPreprocessor, piTransformEOLs, nessuna opzione lo spegne) e il
// sorgente di procedure, trigger e package arrivava al database con i soli LF,
// mentre IBExpert li memorizza CRLF e li segnalava come diversi. Usa la
// connessione e la transazione che FireDAC ha già aperto, quindi Conferma e
// Annulla valgono come prima. Non apre cursori: serve alle istruzioni che non
// restituiscono righe.
procedure TzFbEsecutoreScript.EseguiConservandoACapo(const Testo: string);
var
  Database: TIBDatabase;
  Transazione: TIBTransaction;
  Istruzione: TIBStatement;
begin
  Database := TIBDatabase(FDatabase.ConnectionIntf.CliObj);
  Transazione := TIBTransaction(FTransazione.TransactionIntf.CliObj);
  Istruzione := TIBStatement.Create(Database, Transazione, FDatabase);
  try
    Istruzione.ExecuteImmediate(Testo);
  finally
    Istruzione.Free;
  end;
end;

// Vero se l'istruzione appena preparata in FQuery apre un cursore. E' la
// stessa regola di FireDAC (TFDPhysIBCommandBase.InternalOpen): contano le
// colonne di uscita descritte dal server, non il tipo di comando, perche'
// EXECUTE PROCEDURE, EXECUTE BLOCK e INSERT ... RETURNING ne hanno o no
// secondo i casi. Certo = False quando la risposta non si puo' leggere (un
// driver diverso da Firebird, un'istruzione che FireDAC non prepara): chi
// chiama ripiega su OpenOrExecute.
function TzFbEsecutoreScript.RestituisceRighe(out Certo: Boolean): Boolean;
var
  Comando: TObject;
  Istruzione: TIBStatement;
begin
  Result := False;
  Certo := False;

  // SET GENERATOR, SET STATISTICS e simili: FireDAC li esegue senza
  // prepararli, e non restituiscono righe
  if FQuery.Command.CommandKind in [skCreate, skAlter, skDrop, skStartTransaction, skCommit, skRollback, skSet, skSetSchema] then
  begin
    Certo := True;
    Exit;
  end;

  if FQuery.Command.CommandIntf = nil then
    Exit;

  Comando := TObject(FQuery.Command.CommandIntf);

  if not (Comando is TFDPhysIBCommandBase) then
    Exit;

  Istruzione := TFDPhysIBCommandBase(Comando).IBStatement;

  if Istruzione = nil then
    Exit;

  Certo := True;
  Result := Istruzione.OutVars.VarCount > 0;
end;

procedure TzFbEsecutoreScript.EseguiSulServer(const Istruzione: TzFbIstruzioneScript; const Parole: TArray<string>);
var
  Cronometro: TStopwatch;
  EseguiProcedura: Boolean;
  ConservaACapo: Boolean;
  ConRisultato: Boolean;
  Ddl: Boolean;
  Tagliato: Boolean;
  Righe: Integer;
  Testo: string;
begin
  Ddl := InElenco(Parole[0], ComandiDdl) or ((Parole[0] = 'SET') and ((Parole[1] = 'GENERATOR') or (Parole[1] = 'STATISTICS')));
  EseguiProcedura := (Parole[0] = 'EXECUTE') and (Parole[1] = 'PROCEDURE');
  // CREATE, ALTER, DROP, RECREATE e simili: il sorgente di procedure,
  // trigger, viste e package va memorizzato con gli a capo dello script
  ConservaACapo := InElenco(Parole[0], ComandiDdl);

  IniziaTransazione;

  try
    FQuery.Close;

    if ConservaACapo then
    begin
      Cronometro := TStopwatch.StartNew;
      Testo := Istruzione.Testo;
      SulServer(
        procedure
        begin
          EseguiConservandoACapo(Testo);
        end);
      ConRisultato := False;
    end
    else
    begin
      FQuery.Params.Clear;
      // solo per EXECUTE PROCEDURE: i valori restituiti arrivano dal driver
      // come una riga (verificato su Firebird 5), ma senza parametri creati
      // la preparazione li perderebbe
      FQuery.ResourceOptions.ParamCreate := EseguiProcedura;
      FQuery.SQL.Text := Istruzione.Testo;

      // una riga in più del limite: serve a sapere se ce n'erano altre
      if FImpostazioni.RigheMassime > 0 then
        FQuery.FetchOptions.RecsMax := FImpostazioni.RigheMassime + 1
      else
        FQuery.FetchOptions.RecsMax := -1;

      Cronometro := TStopwatch.StartNew;
      ConRisultato := False;
      SulServer(
        procedure
        var
          Certo: Boolean;
        begin
          // Si decide prima se l'istruzione restituisce righe, invece di
          // lasciarlo a OpenOrExecute, che per ogni istruzione senza righe
          // solleva e inghiotte un'eccezione (vedi in testa)
          FQuery.Prepare;

          if not RestituisceRighe(Certo) then
          begin
            if Certo then
            begin
              FQuery.ExecSQL;
              ConRisultato := False;
            end
            else
              ConRisultato := FQuery.OpenOrExecute;
          end
          else
          begin
            FQuery.Open;
            ConRisultato := True;
          end;
        end);
    end;

    if ConRisultato then
    begin
      Righe := FQuery.RecordCount;
      Tagliato := (FImpostazioni.RigheMassime > 0) and (Righe > FImpostazioni.RigheMassime);

      if Tagliato then
        Righe := FImpostazioni.RigheMassime;

      Inc(FEsito.Eseguite);
      Inc(FEsito.Risultati);

      if Assigned(FOnRisultato) then
        FOnRisultato(Self, FScriptCorrente, Istruzione.Riga, Istruzione.Testo, FQuery, Tagliato, Cronometro.ElapsedMilliseconds);

      FQuery.Close;

      if Tagliato then
        Esito(Istruzione, Format('prime %d righe, ce ne sono altre - %d ms', [Righe, Cronometro.ElapsedMilliseconds]))
      else if Righe = 1 then
        Esito(Istruzione, Format('1 riga - %d ms', [Cronometro.ElapsedMilliseconds]))
      else
        Esito(Istruzione, Format('%d righe - %d ms', [Righe, Cronometro.ElapsedMilliseconds]));
    end
    else
    begin
      Inc(FEsito.Eseguite);

      if InElenco(Parole[0], ['INSERT', 'UPDATE', 'DELETE', 'MERGE']) then
        Testo := DescrizioneRigheModificate(FQuery.RowsAffected)
      else
        Testo := 'ok';

      if Ddl and FAutoDdl then
      begin
        ConfermaTransazione;
        Testo := Testo + ', confermato (autoddl)';
      end
      else if Ddl and FImpostazioni.Prova then
        FDdlInProva := True;

      Esito(Istruzione, Format('%s - %d ms', [Testo, Cronometro.ElapsedMilliseconds]));
    end;
  except
    on E: Exception do
    begin
      try
        FQuery.Close;
      except
        // il cursore di un'istruzione fallita può non chiudersi: conta
        // l'errore originale
      end;

      Testo := TestoErroreScript(E);

      // l'errore è l'annullamento chiesto con Interrompi, non un difetto
      // dell'istruzione
      if FInterrompi then
        Testo := 'interrotta dall''utente: ' + Testo;

      // verificato su Firebird 5: una tabella creata e non confermata non
      // si può usare nella stessa transazione ("Table unknown")
      if FImpostazioni.Prova and FDdlInProva then
        Testo := Testo + sLineBreak + 'NOTA: in prova il DDL non si conferma e Firebird non rende utilizzabili gli oggetti appena ' +
          'creati; per collaudare uno script che crea e poi usa oggetti serve una copia del database (rehearse_script di zMCP_Firebird)';

      Errore(Istruzione, Testo);
      FermaSeNonContinua('transazione annullata: resta nel database solo quello già confermato (COMMIT, autoddl)');
    end;
  end;
end;

end.
