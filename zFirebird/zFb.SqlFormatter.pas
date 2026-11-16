// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-15
// ---------------------------------------------------------------------------
unit zFb.SqlFormatter;

// Formattatore di SQL e PSQL di Firebird 5.
//
// Il testo si legge in simboli (parole, numeri, stringhe, operatori, commenti),
// e dai simboli si costruisce un documento di impaginazione fatto di testi,
// spazi, punti di a capo facoltativi, a capo obbligatori, rientri e gruppi:
// un gruppo si scrive su una riga sola se ci sta entro 100 caratteri,
// altrimenti tutti i suoi a capo facoltativi diventano a capo veri.
//
// Garanzie:
// - nessuna perdita: ogni simbolo del testo esce una volta sola e nello stesso
//   ordine; cambiano solo gli spazi, gli a capo e le maiuscole delle parole
//   chiave;
// - idempotenza: l'impaginazione dipende solo dalla sequenza dei simboli, da
//   dove stanno i commenti (sulla riga del simbolo precedente o su una riga
//   propria) e dalle righe vuote, che il risultato conserva;
// - robustezza: un'istruzione che non si riesce a impaginare esce com'era;
//   le istruzioni di script non riconosciute (COMMIT, SET, INPUT...) escono
//   com'erano.
//
// Con la direttiva ZFB_SQLFORMATTER_SENZA_SYNEDIT la unit si compila senza la
// SynEdit (solo FormatSql), per le prove da console.

interface

uses
  System.SysUtils,
  System.Classes
{$IFNDEF ZFB_SQLFORMATTER_SENZA_SYNEDIT}
  , SynEdit
{$ENDIF}
  ;

// formatta SQL e PSQL di Firebird 5; con UppercaseKeywords le parole chiave in maiuscolo
function FormatSql(const Sql: string; IndentSize: Integer = 2; UppercaseKeywords: Boolean = True): string;

{$IFDEF ZFB_SQLFORMATTER_DIAGNOSTICA}
var
  // solo per il banco di prova: istruzioni lasciate com'erano per un errore
  // interno, e istruzioni di script non riconosciute
  DiagnosticaErrori: Integer;
  DiagnosticaNonRiconosciute: Integer;
{$ENDIF}

{$IFNDEF ZFB_SQLFORMATTER_SENZA_SYNEDIT}
// formatta la selezione dell'editor (estesa a righe intere), o tutto il testo
// se non c'e' selezione; la sostituzione si annulla con un solo Ctrl+Z; il
// cursore resta sullo stesso simbolo; non fa niente se l'editor e' in sola lettura
procedure FormatSqlEditor(Editor: TCustomSynEdit);
{$ENDIF}

implementation

uses
  System.StrUtils,
  System.Character,
  System.Generics.Collections
{$IFNDEF ZFB_SQLFORMATTER_SENZA_SYNEDIT}
  , SynEditTypes
{$ENDIF}
  ;

const
  LarghezzaMassima = 100;
  LarghezzaForzata = MaxInt div 2;
  ACapoWindows = #13#10;

  // Parole chiave riservate e non riservate di Firebird 5 (Language Reference,
  // appendice C), con i nomi delle funzioni interne, piu' NEW, OLD e TERM
  TestoParoleChiave =
    'ABS ABSOLUTE ACCENT ACOS ACOSH ACTION ACTIVE ADD ADMIN AFTER ALL ALTER ALWAYS AND ANY AS ASC ' +
    'ASCENDING ASCII_CHAR ASCII_VAL ASIN ASINH AT ATAN ATAN2 ATANH AUTO AUTONOMOUS AVG BACKUP ' +
    'BASE64_DECODE BASE64_ENCODE BEFORE BEGIN BETWEEN BIGINT BINARY BIND BIN_AND BIN_NOT BIN_OR BIN_SHL ' +
    'BIN_SHR BIN_XOR BIT_LENGTH BLOB BLOB_APPEND BLOB_ID BLOCK BLR BODY BOOLEAN BOTH BREAK BY CALLER ' +
    'CASCADE CASE CAST CEIL CEILING CHAR CHARACTER CHARACTER_LENGTH CHAR_LENGTH CHAR_TO_UUID CHECK CLEAR ' +
    'CLOSE COALESCE COLLATE COLLATION COLUMN COMMENT COMMIT COMMITTED COMMON COMPARE_DECFLOAT COMPUTED ' +
    'CONDITIONAL CONNECT CONNECTIONS CONSISTENCY CONSTRAINT CONTAINING CONTINUE CORR COS COSH COT COUNT ' +
    'COUNTER COVAR_POP COVAR_SAMP CREATE CROSS CRYPT_HASH CSTRING CTR_BIG_ENDIAN CTR_LENGTH ' +
    'CTR_LITTLE_ENDIAN CUME_DIST CURRENT CURRENT_CONNECTION CURRENT_DATE CURRENT_ROLE CURRENT_TIME ' +
    'CURRENT_TIMESTAMP CURRENT_TRANSACTION CURRENT_USER CURSOR DATA DATABASE DATE DATEADD DATEDIFF DAY ' +
    'DDL DEBUG DEBUG_INFORMATION DEC DECFLOAT DECIMAL DECLARE DECODE DECRYPT DEFAULT DEFINER DELETE ' +
    'DELETING DENSE_RANK DESC DESCENDING DESCRIPTOR DETERMINISTIC DIFFERENCE DISABLE DISCONNECT DISTINCT ' +
    'DO DOMAIN DOUBLE DPB DROP ELSE ENABLE ENCRYPT END ENGINE ENTRY_POINT ESCAPE EXCEPTION EXCESS EXCLUDE ' +
    'EXECUTE EXISTS EXIT EXP EXTENDED EXTERNAL EXTRACT FALSE FETCH FILE FILTER FIRST FIRSTNAME FIRST_DAY ' +
    'FIRST_VALUE FLOAT FLOOR FOLLOWING FOR FOREIGN FORMAT FREE_IT FROM FULL FUNCTION GDSCODE GENERATED ' +
    'GENERATOR GEN_ID GEN_UUID GLOBAL GRANT GRANTED GROUP HASH HAVING HEX_DECODE HEX_ENCODE HOUR IDENTITY ' +
    'IDLE IF IGNORE IIF IN INACTIVE INCLUDE INCREMENT INDEX INNER INPUT_TYPE INSENSITIVE INSERT INSERTING ' +
    'INT INT128 INTEGER INTO INVOKER IS ISOLATION IV JOIN KEY LAG LAST LASTNAME LAST_DAY ' +
    'LAST_VALUE LATERAL LEAD LEADING LEAVE LEFT LEGACY LENGTH LEVEL LIFETIME LIKE LIMBO LINGER LIST LN ' +
    'LOCAL LOCALTIME LOCALTIMESTAMP LOCK LOCKED LOG LOG10 LONG LOWER LPAD LPARAM MAKE_DBKEY MANUAL ' +
    'MAPPING MATCHED MATCHING MAX MAXVALUE MERGE MESSAGE MIDDLENAME MILLISECOND MIN MINUTE MINVALUE MOD ' +
    'MODE MODULE_NAME MONTH NAME NAMES NATIONAL NATIVE NATURAL NCHAR NEW NEXT NO NORMALIZE_DECFLOAT NOT ' +
    'NTH_VALUE NTILE NULL NULLIF NULLS NUMBER NUMERIC OCTET_LENGTH OF OFFSET OLD OLDEST ON ONLY OPEN ' +
    'OPTIMIZE OPTION OR ORDER OS_NAME OTHERS OUTER OUTPUT_TYPE OVER OVERFLOW OVERLAY OVERRIDING PACKAGE ' +
    'PAD PAGE PAGES PAGE_SIZE PARAMETER PARTITION PASSWORD PERCENT_RANK PI PKCS_1_5 PLACING PLAN PLUGIN ' +
    'POOL POSITION POST_EVENT POWER PRECEDING PRECISION PRESERVE PRIMARY PRIOR PRIVILEGE PRIVILEGES ' +
    'PROCEDURE PROTECTED PSQL PUBLICATION QUANTIZE QUARTER RAND RANGE RANK RDB$DB_KEY RDB$ERROR ' +
    'RDB$GET_CONTEXT RDB$GET_TRANSACTION_CN RDB$RECORD_VERSION RDB$ROLE_IN_USE RDB$SET_CONTEXT ' +
    'RDB$SYSTEM_PRIVILEGE READ REAL RECORD_VERSION RECREATE RECURSIVE REFERENCES REGR_AVGX REGR_AVGY ' +
    'REGR_COUNT REGR_INTERCEPT REGR_R2 REGR_SLOPE REGR_SXX REGR_SXY REGR_SYY RELATIVE RELEASE REPLACE ' +
    'REQUESTS RESERV RESERVING RESET RESETTING RESTART RESTRICT RETAIN RETURN RETURNING RETURNING_VALUES ' +
    'RETURNS REVERSE REVOKE RIGHT ROLE ROLLBACK ROUND ROW ROWS ROW_COUNT ROW_NUMBER RPAD RSA_DECRYPT ' +
    'RSA_ENCRYPT RSA_PRIVATE RSA_PUBLIC RSA_SIGN_HASH RSA_VERIFY_HASH SALT_LENGTH SAVEPOINT SCALAR_ARRAY ' +
    'SCHEMA SCROLL SECOND SECURITY SEGMENT SELECT SENSITIVE SEQUENCE SERVERWIDE SESSION SET SHADOW SHARED ' +
    'SIGN SIGNATURE SIMILAR SIN SINGULAR SIZE SKIP SMALLINT SNAPSHOT SOME SORT SOURCE SPACE SQL SQLCODE ' +
    'SQLSTATE SQRT STABILITY START STARTING STARTS STATEMENT STATISTICS STDDEV_POP STDDEV_SAMP SUBSTRING ' +
    'SUB_TYPE SUM SUSPEND SYSTEM TABLE TAGS TAN TANH TARGET TEMPORARY TERM TEXT THEN TIES TIME TIMEOUT ' +
    'TIMESTAMP TIMEZONE_HOUR TIMEZONE_MINUTE TIMEZONE_NAME TO TOTALORDER TRAILING TRANSACTION TRAPS ' +
    'TRIGGER TRIM TRUE TRUNC TRUSTED TWO_PHASE TYPE UDF UDR UNBOUNDED UNCOMMITTED UNDO UNICODE_CHAR ' +
    'UNICODE_VAL UNION UNIQUE UNKNOWN UPDATE UPDATING UPPER USAGE USER USING UUID_TO_CHAR VALUE VALUES ' +
    'VARBINARY VARCHAR VARIABLE VARYING VAR_POP VAR_SAMP VIEW WAIT WEEK WEEKDAY WHEN WHERE WHILE WINDOW ' +
    'WITH WITHOUT WORK WRITE YEAR YEARDAY ZONE';

  // Parole chiave seguite da uno spazio prima della parentesi: tutte le altre
  // (funzioni, tipi di dato) hanno la parentesi attaccata, come COALESCE(:A, 0)
  TestoParoleSpazioParentesi =
    'AND OR NOT IN EXISTS SINGULAR ANY SOME ALL AS ON VALUES THEN ELSE WHEN IF WHILE RETURNS ' +
    'RETURNING_VALUES RETURNING INTO FROM SELECT WHERE BY RETURN DO JOIN USING WITH BETWEEN LIKE IS ' +
    'DISTINCT CONTAINING STARTING SIMILAR UNION CASE OVER FILTER KEY UNIQUE CHECK REFERENCES MATCHING ' +
    'STATEMENT BLOCK SET ESCAPE EXCEPTION FOR CURSOR TABLE VIEW PROCEDURE FUNCTION DEFAULT COMPUTED ' +
    'HAVING ORDER GROUP FULL INNER OUTER CROSS NATURAL LATERAL PARTITION ROWS RANGE FIRST SKIP OFFSET ' +
    'FETCH EXECUTE PLAN SORT MERGE INDEX TO GRANT PRIMARY FOREIGN CONSTRAINT ADD ALTER COLUMN DOMAIN ' +
    'RECURSIVE TRIGGER DECLARE WINDOW INSERT UPDATE DELETE IDENTITY SUSPEND EXIT LEAVE CONTINUE NULL ' +
    'END BEGIN OPTION';

  // Parole chiave che valgono come un valore: un segno - o + dopo di loro e'
  // un operatore binario, non un segno del numero che segue
  TestoParoleValore =
    'NULL TRUE FALSE UNKNOWN CURRENT_DATE CURRENT_TIME CURRENT_TIMESTAMP CURRENT_USER CURRENT_ROLE ' +
    'CURRENT_CONNECTION CURRENT_TRANSACTION LOCALTIME LOCALTIMESTAMP ROW_COUNT USER END VALUE NEW OLD ' +
    'SQLSTATE';

type
  TTipoSimbolo = (tsParola, tsIdentificatoreQuotato, tsStringa, tsNumero, tsParametro,
    tsOperatore, tsVirgola, tsPuntoEVirgola, tsParentesiAperta, tsParentesiChiusa,
    tsQuadraAperta, tsQuadraChiusa, tsPunto, tsCommentoRiga, tsCommentoBlocco,
    tsTerminatore, tsSetTerm, tsAltro);

  TSimbolo = record
    Tipo: TTipoSimbolo;
    Testo: string;
    Maiuscolo: string;
    Inizio: Integer;
    Fine: Integer;
    ACapoPrima: Boolean;
    RigaVuotaPrima: Boolean;
    ACapoDopo: Boolean;
    ParolaChiave: Boolean;
    ChiudeIstruzione: Boolean;
  end;

  TTipoNodo = (tnTesto, tnSpazio, tnRiga, tnRigaMorbida, tnRigaForzata, tnRigaVuota,
    tnRientro, tnAllineamento, tnGruppo, tnSequenza);

  // Nodo del documento di impaginazione
  TNodo = class
  public
    Tipo: TTipoNodo;
    Testo: string;
    Rientro: Integer;
    Figli: TList<TNodo>;
    Larghezza: Integer;
    LarghezzaInCoda: Integer;
    constructor Create(TipoNodo: TTipoNodo);
    destructor Destroy; override;
  end;

  // Scrittura del documento di impaginazione in testo
  TResa = class
  private
    FUscita: TStringBuilder;
    FColonna: Integer;
    FInizioRiga: Boolean;
    FRientroInAttesa: Integer;
    FSpazioInAttesa: Boolean;
    FRigaVuotaRichiesta: Boolean;
    FScritto: Boolean;
    function ColonnaCorrente: Integer;
    procedure ACapo(Rientro: Integer);
    procedure Scrivi(const Valore: string);
    function Larghezza(Nodo: TNodo; InCoda: Boolean): Integer;
    procedure Rendi(Nodo: TNodo; Rientro: Integer; Piatto: Boolean);
  public
    constructor Create;
    destructor Destroy; override;
    function Esegui(Radice: TNodo): string;
  end;

  TStileElenco = (seColonne, seInLinea, seAllineato);

  TFormattatore = class
  private
    FTesto: string;
    FSimboli: TArray<TSimbolo>;
    FNumeroSimboli: Integer;
    FSpazioForzato: TArray<ShortInt>;
    FPosizione: Integer;
    FLimite: Integer;
    FUltimoEmesso: Integer;
    FUltimoUnario: Integer;
    FPasso: Integer;
    FNodi: TObjectList<TNodo>;
    FPila: TList<TNodo>;
    FRadice: TNodo;
    // documento
    function NuovoNodo(TipoNodo: TTipoNodo): TNodo;
    procedure Aggiungi(Nodo: TNodo);
    procedure AggiungiTesto(const Valore: string);
    procedure AggiungiSpazio;
    procedure AggiungiRiga;
    procedure AggiungiRigaMorbida;
    procedure AggiungiRigaForzata;
    procedure AggiungiRigaVuota;
    procedure Apri(TipoNodo: TTipoNodo; Rientro: Integer = 0);
    procedure Chiudi;
    // navigazione fra i simboli
    function ECommento(Indice: Integer): Boolean;
    function Prossimo(Da: Integer): Integer;
    function Successivo(Indice: Integer): Integer;
    function Precedente(Indice: Integer): Integer;
    function ETipo(Indice: Integer; Tipo: TTipoSimbolo): Boolean;
    function EFrammentoPsql(Indice: Integer): Boolean;
    function EParola(Indice: Integer; const Parola: string): Boolean;
    function EParolaTra(Indice: Integer; const Parole: array of string): Boolean;
    function EOperatore(Indice: Integer; const Operatore: string): Boolean;
    function EFermata(Indice: Integer; const Fermate: TArray<string>): Boolean;
    function TrovaFine(Da: Integer; const Fermate: TArray<string>; FermaAllaVirgola: Boolean;
      Confine: Integer): Integer;
    function TrovaChiusura(Apertura: Integer): Integer;
    function ContaVirgole(Da, Fine: Integer): Integer;
    function PrimaParentesi(Da, Fine: Integer): Integer;
    procedure TrovaSeparatori(Da, Fine: Integer; Logici: Boolean; Separatori: TList<Integer>);
    // emissione dei simboli
    function EUnario(Prima: Integer): Boolean;
    function ServeSpazio(Prima, Dopo: Integer): Boolean;
    procedure EmettiUno;
    procedure EmettiFinoA(Indice: Integer);
    procedure EmettiCommentiFinali;
    procedure EmettiCommentiIniziali;
    procedure Emetti(Indice: Integer);
    procedure EmettiTestoOriginale(Da, Fine: Integer);
    // espressioni
    procedure CostruisciEspressione(Fine: Integer; RientroLogico: Integer);
    procedure CostruisciConcatenazione(Fine: Integer);
    procedure CostruisciConfronto(Fine: Integer);
    function TrovaConfronto(Da, Fine: Integer): Integer;
    procedure CostruisciAtomi(Fine: Integer);
    procedure CostruisciParentesi(Apertura: Integer);
    procedure CostruisciCase(Inizio: Integer);
    procedure CostruisciElementi(Fine: Integer);
    procedure CostruisciElenco(Fine: Integer; Stile: TStileElenco);
    procedure CostruisciElencoVerticale(Apertura: Integer; ChiusaSuRigaPropria: Boolean);
    procedure CostruisciNome;
    // SQL
    procedure CostruisciSelect(Forzata: Boolean; const FermateEsterne: TArray<string>);
    function CostruisciClausoleSelect(Forzata: Boolean; const FermateEsterne: TArray<string>): Boolean;
    procedure CostruisciFrom(Forzata: Boolean; const Fermate: TArray<string>);
    procedure CostruisciWith;
    procedure CostruisciCodaDml;
    procedure CostruisciInsert;
    procedure CostruisciUpdate;
    procedure CostruisciDelete;
    procedure CostruisciMerge;
    procedure CostruisciEseguiProcedura;
    procedure CostruisciEseguiIstruzione(const FermateEsterne: TArray<string>);
    // PSQL
    procedure CostruisciIstruzionePsql;
    procedure CostruisciSottoistruzione(ApriGruppo: Boolean);
    procedure CostruisciBlocco;
    procedure CostruisciIf;
    procedure CostruisciDeclare;
    procedure CostruisciRoutine;
    // DDL e script
    procedure CostruisciModulo;
    procedure CostruisciVista;
    procedure CostruisciTabella;
    procedure CostruisciAlterTable;
    procedure CostruisciIstruzione;
    function FineIstruzione(Inizio: Integer): Integer;
    procedure FormattaIstruzione(Inizio, Fine: Integer);
  public
    constructor Create(const Testo: string; Passo: Integer; Maiuscole: Boolean);
    destructor Destroy; override;
    function Esegui: string;
  end;

var
  ParoleChiave: TDictionary<string, Boolean>;
  ParoleSpazioParentesi: TDictionary<string, Boolean>;
  ParoleValore: TDictionary<string, Boolean>;

const
  FermateSelect: TArray<string> = ['FROM', 'INTO', 'WHERE', 'GROUP', 'HAVING', 'WINDOW', 'PLAN',
    'UNION', 'ORDER', 'ROWS', 'OFFSET', 'FETCH', 'FOR', 'WITH LOCK'];
  FermateCodaDml: TArray<string> = ['SET', 'WHERE', 'PLAN', 'ORDER', 'ROWS', 'RETURNING', 'INTO',
    'MATCHING', 'VALUES', 'SELECT', 'WITH', 'DEFAULT', 'OVERRIDING'];
  FermateEseguiIstruzione: TArray<string> = ['INTO', 'WITH', 'ON', 'AS', 'PASSWORD', 'ROLE'];
  ParoleJoin: array [0..7] of string = ('INNER', 'LEFT', 'RIGHT', 'FULL', 'OUTER', 'CROSS',
    'NATURAL', 'JOIN');

procedure RiempiDizionario(Dizionario: TDictionary<string, Boolean>; const Testo: string);
var
  Parola: string;
begin
  for Parola in Testo.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    Dizionario.AddOrSetValue(Parola, True);
end;

function NellElenco(const Parola: string; const Elenco: TArray<string>): Boolean;
var
  Voce: string;
begin
  Result := False;
  for Voce in Elenco do
    if Voce = Parola then
      Exit(True);
end;

function Senza(const Elenco: TArray<string>; const Parola: string): TArray<string>;
var
  Voce: string;
begin
  Result := nil;
  for Voce in Elenco do
    if Voce <> Parola then
      Result := Result + [Voce];
end;

{ Lettura dei simboli }

function ECarattereParola(Carattere: Char): Boolean; inline;
begin
  Result := Carattere.IsLetterOrDigit or (Carattere = '_') or (Carattere = '$');
end;

function ESpazioBianco(Carattere: Char): Boolean; inline;
begin
  Result := (Carattere = ' ') or (Carattere = #9) or (Carattere = #11) or (Carattere = #12) or
    (Carattere = #$FEFF);
end;

function LeggiSimboli(const Testo: string; Maiuscole: Boolean): TArray<TSimbolo>;
const
  OperatoriDoppi: array [0..14] of string = ('||', '<>', '!=', '^=', '~=', '>=', '<=', '!<', '!>',
    '^<', '^>', '~<', '~>', ':=', '::');
var
  Risultato: TArray<TSimbolo>;
  Numero: Integer;
  Lunghezza: Integer;
  Posizione: Integer;
  ACapi: Integer;
  Terminatore: string;
  UltimoChiude: Boolean;
  Simbolo: TSimbolo;
  Carattere: Char;
  Successivo: Char;
  Indice: Integer;
  Altro: Integer;
  Trovato: Integer;
  Operatore: string;
  Parola: string;
  Prova: Integer;
  InizioNuovo: Integer;
  Nuovo: string;
  Chiusura: Char;

  procedure LeggiStringa;
  begin
    // Posizione sull'apice di apertura
    Inc(Posizione);
    while Posizione <= Lunghezza do
    begin
      if Testo[Posizione] = '''' then
      begin
        if (Posizione < Lunghezza) and (Testo[Posizione + 1] = '''') then
          Inc(Posizione, 2)
        else
        begin
          Inc(Posizione);
          Exit;
        end;
      end
      else
        Inc(Posizione);
    end;
  end;

  procedure LeggiQuotato;
  begin
    Inc(Posizione);
    while Posizione <= Lunghezza do
    begin
      if Testo[Posizione] = '"' then
      begin
        if (Posizione < Lunghezza) and (Testo[Posizione + 1] = '"') then
          Inc(Posizione, 2)
        else
        begin
          Inc(Posizione);
          Exit;
        end;
      end
      else
        Inc(Posizione);
    end;
  end;

  function ProvaSetTerm: Boolean;
  begin
    // SET gia' letto: Posizione dopo la parola
    Result := False;
    Prova := Posizione;
    while (Prova <= Lunghezza) and ((Testo[Prova] = ' ') or (Testo[Prova] = #9)) do
      Inc(Prova);
    if (Prova = Posizione) or (Prova + 3 > Lunghezza) then
      Exit;
    if not SameText(Copy(Testo, Prova, 4), 'TERM') then
      Exit;
    Inc(Prova, 4);
    if (Prova > Lunghezza) or not ((Testo[Prova] = ' ') or (Testo[Prova] = #9)) then
      Exit;
    while (Prova <= Lunghezza) and ((Testo[Prova] = ' ') or (Testo[Prova] = #9)) do
      Inc(Prova);
    InizioNuovo := Prova;
    while (Prova <= Lunghezza) and not CharInSet(Testo[Prova], [' ', #9, #13, #10]) do
      Inc(Prova);
    Nuovo := Copy(Testo, InizioNuovo, Prova - InizioNuovo);
    if (Length(Nuovo) > Length(Terminatore)) and EndsStr(Terminatore, Nuovo) then
      SetLength(Nuovo, Length(Nuovo) - Length(Terminatore));
    if (Nuovo = '') or (Nuovo[1] = '=') or (Nuovo[1] = '-') then
      Exit;
    while (Prova <= Lunghezza) and not CharInSet(Testo[Prova], [#13, #10]) do
      Inc(Prova);
    Posizione := Prova;
    Terminatore := Nuovo;
    Result := True;
  end;

begin
  Lunghezza := Length(Testo);
  SetLength(Risultato, 256);
  Numero := 0;
  Posizione := 1;
  ACapi := 0;
  Terminatore := ';';
  UltimoChiude := True;
  while Posizione <= Lunghezza do
  begin
    Carattere := Testo[Posizione];
    if Carattere = #10 then
    begin
      Inc(ACapi);
      Inc(Posizione);
      Continue;
    end;
    if Carattere = #13 then
    begin
      if (Posizione < Lunghezza) and (Testo[Posizione + 1] = #10) then
        Inc(Posizione);
      Inc(ACapi);
      Inc(Posizione);
      Continue;
    end;
    if ESpazioBianco(Carattere) then
    begin
      Inc(Posizione);
      Continue;
    end;

    Simbolo := Default(TSimbolo);
    Simbolo.ACapoPrima := (ACapi > 0) or (Numero = 0);
    Simbolo.RigaVuotaPrima := (ACapi >= 2) and (Numero > 0);
    if Numero > 0 then
      Risultato[Numero - 1].ACapoDopo := ACapi > 0;
    ACapi := 0;
    Simbolo.Inizio := Posizione;
    if Posizione < Lunghezza then
      Successivo := Testo[Posizione + 1]
    else
      Successivo := #0;

    if (Terminatore <> ';') and (Copy(Testo, Posizione, Length(Terminatore)) = Terminatore) then
    begin
      Simbolo.Tipo := tsTerminatore;
      Simbolo.ChiudeIstruzione := True;
      Inc(Posizione, Length(Terminatore));
    end
    else if (Carattere = '-') and (Successivo = '-') then
    begin
      Simbolo.Tipo := tsCommentoRiga;
      while (Posizione <= Lunghezza) and not CharInSet(Testo[Posizione], [#13, #10]) do
        Inc(Posizione);
    end
    else if (Carattere = '/') and (Successivo = '*') then
    begin
      Simbolo.Tipo := tsCommentoBlocco;
      Trovato := PosEx('*/', Testo, Posizione + 2);
      if Trovato = 0 then
        Posizione := Lunghezza + 1
      else
        Posizione := Trovato + 2;
    end
    else if Carattere = '''' then
    begin
      Simbolo.Tipo := tsStringa;
      LeggiStringa;
    end
    else if Carattere = '"' then
    begin
      Simbolo.Tipo := tsIdentificatoreQuotato;
      LeggiQuotato;
    end
    else if CharInSet(Carattere, ['q', 'Q']) and (Successivo = '''') and (Posizione + 2 <= Lunghezza) then
    begin
      // stringa Q'{...}': il delimitatore e' il carattere dopo l'apice
      Simbolo.Tipo := tsStringa;
      case Testo[Posizione + 2] of
        '{': Chiusura := '}';
        '(': Chiusura := ')';
        '[': Chiusura := ']';
        '<': Chiusura := '>';
      else
        Chiusura := Testo[Posizione + 2];
      end;
      Indice := Posizione + 3;
      Trovato := 0;
      while Indice < Lunghezza do
      begin
        if (Testo[Indice] = Chiusura) and (Testo[Indice + 1] = '''') then
        begin
          Trovato := Indice;
          Break;
        end;
        Inc(Indice);
      end;
      if Trovato = 0 then
        Posizione := Lunghezza + 1
      else
        Posizione := Trovato + 2;
    end
    else if CharInSet(Carattere, ['x', 'X', 'n', 'N']) and (Successivo = '''') then
    begin
      Simbolo.Tipo := tsStringa;
      Inc(Posizione);
      LeggiStringa;
    end
    else if Carattere.IsLetter or (Carattere = '_') then
    begin
      Simbolo.Tipo := tsParola;
      while (Posizione <= Lunghezza) and ECarattereParola(Testo[Posizione]) do
        Inc(Posizione);
      if UltimoChiude and SameText(Copy(Testo, Simbolo.Inizio, Posizione - Simbolo.Inizio), 'SET') then
        if ProvaSetTerm then
        begin
          Simbolo.Tipo := tsSetTerm;
          Simbolo.ChiudeIstruzione := True;
        end;
    end
    else if CharInSet(Carattere, ['0'..'9']) or ((Carattere = '.') and CharInSet(Successivo, ['0'..'9'])) then
    begin
      Simbolo.Tipo := tsNumero;
      if (Carattere = '0') and CharInSet(Successivo, ['x', 'X']) then
      begin
        Inc(Posizione, 2);
        while (Posizione <= Lunghezza) and CharInSet(Testo[Posizione], ['0'..'9', 'a'..'f', 'A'..'F']) do
          Inc(Posizione);
      end
      else
      begin
        while (Posizione <= Lunghezza) and CharInSet(Testo[Posizione], ['0'..'9']) do
          Inc(Posizione);
        if (Posizione <= Lunghezza) and (Testo[Posizione] = '.') then
        begin
          Inc(Posizione);
          while (Posizione <= Lunghezza) and CharInSet(Testo[Posizione], ['0'..'9']) do
            Inc(Posizione);
        end;
        if (Posizione < Lunghezza) and CharInSet(Testo[Posizione], ['e', 'E']) then
        begin
          Altro := Posizione + 1;
          if (Altro <= Lunghezza) and CharInSet(Testo[Altro], ['+', '-']) then
            Inc(Altro);
          if (Altro <= Lunghezza) and CharInSet(Testo[Altro], ['0'..'9']) then
          begin
            Posizione := Altro;
            while (Posizione <= Lunghezza) and CharInSet(Testo[Posizione], ['0'..'9']) do
              Inc(Posizione);
          end;
        end;
      end;
    end
    else if (Carattere = ':') and (Successivo.IsLetter or (Successivo = '_')) then
    begin
      Simbolo.Tipo := tsParametro;
      Inc(Posizione);
      while (Posizione <= Lunghezza) and ECarattereParola(Testo[Posizione]) do
        Inc(Posizione);
    end
    else if (Carattere = ':') and (Successivo = '"') then
    begin
      Simbolo.Tipo := tsParametro;
      Inc(Posizione);
      LeggiQuotato;
    end
    else
    begin
      case Carattere of
        '(': Simbolo.Tipo := tsParentesiAperta;
        ')': Simbolo.Tipo := tsParentesiChiusa;
        '[': Simbolo.Tipo := tsQuadraAperta;
        ']': Simbolo.Tipo := tsQuadraChiusa;
        ',': Simbolo.Tipo := tsVirgola;
        ';':
          begin
            Simbolo.Tipo := tsPuntoEVirgola;
            Simbolo.ChiudeIstruzione := Terminatore = ';';
          end;
        '.': Simbolo.Tipo := tsPunto;
        '=', '<', '>', '+', '-', '*', '/', '|', '!', '^', '~', '%', '&', '?', '@', '#', ':':
          Simbolo.Tipo := tsOperatore;
      else
        Simbolo.Tipo := tsAltro;
      end;
      if Simbolo.Tipo = tsOperatore then
      begin
        Operatore := Copy(Testo, Posizione, 2);
        Trovato := 0;
        for Indice := Low(OperatoriDoppi) to High(OperatoriDoppi) do
          if OperatoriDoppi[Indice] = Operatore then
          begin
            Trovato := 1;
            Break;
          end;
        if Trovato = 1 then
          Inc(Posizione, 2)
        else
          Inc(Posizione);
      end
      else if (Simbolo.Tipo = tsAltro) and Carattere.IsHighSurrogate and (Posizione < Lunghezza) then
        Inc(Posizione, 2)
      else
        Inc(Posizione);
    end;

    Simbolo.Fine := Posizione;
    Simbolo.Testo := Copy(Testo, Simbolo.Inizio, Posizione - Simbolo.Inizio);
    if Simbolo.Tipo in [tsCommentoRiga, tsSetTerm] then
      Simbolo.Testo := TrimRight(Simbolo.Testo);
    if Simbolo.Tipo in [tsParola, tsParametro] then
      Simbolo.Maiuscolo := UpperCase(Simbolo.Testo);
    if not (Simbolo.Tipo in [tsCommentoRiga, tsCommentoBlocco]) then
      UltimoChiude := Simbolo.ChiudeIstruzione;
    if Numero = Length(Risultato) then
      SetLength(Risultato, Numero * 2);
    Risultato[Numero] := Simbolo;
    Inc(Numero);
  end;
  if Numero > 0 then
    Risultato[Numero - 1].ACapoDopo := True;
  SetLength(Risultato, Numero);

  // parole chiave: non lo sono le parole dopo un punto (TABELLA.POSITION) e
  // quelle prima di un punto (qualificatori), salvo NEW e OLD
  for Indice := 0 to Numero - 1 do
    if Risultato[Indice].Tipo = tsParola then
    begin
      Parola := Risultato[Indice].Maiuscolo;
      Altro := Indice - 1;
      while (Altro >= 0) and (Risultato[Altro].Tipo in [tsCommentoRiga, tsCommentoBlocco]) do
        Dec(Altro);
      if (Altro >= 0) and (Risultato[Altro].Tipo = tsPunto) then
        Continue;
      Altro := Indice + 1;
      while (Altro < Numero) and (Risultato[Altro].Tipo in [tsCommentoRiga, tsCommentoBlocco]) do
        Inc(Altro);
      if (Altro < Numero) and (Risultato[Altro].Tipo = tsPunto) and (Parola <> 'NEW') and (Parola <> 'OLD') then
        Continue;
      if ParoleChiave.ContainsKey(Parola) then
      begin
        Risultato[Indice].ParolaChiave := True;
        if Maiuscole then
          Risultato[Indice].Testo := Parola;
      end;
    end;
  Result := Risultato;
end;

{ TNodo }

constructor TNodo.Create(TipoNodo: TTipoNodo);
begin
  inherited Create;
  Tipo := TipoNodo;
  Larghezza := -1;
  LarghezzaInCoda := -1;
  if TipoNodo in [tnRientro, tnAllineamento, tnGruppo, tnSequenza] then
    Figli := TList<TNodo>.Create;
end;

destructor TNodo.Destroy;
begin
  Figli.Free;
  inherited;
end;

{ TResa }

constructor TResa.Create;
begin
  inherited Create;
  FUscita := TStringBuilder.Create;
  FInizioRiga := True;
end;

destructor TResa.Destroy;
begin
  FUscita.Free;
  inherited;
end;

function TResa.ColonnaCorrente: Integer;
begin
  if FInizioRiga then
    Result := FRientroInAttesa
  else
    Result := FColonna + Ord(FSpazioInAttesa);
end;

procedure TResa.ACapo(Rientro: Integer);
begin
  // l'a capo vero si scrive solo al testo successivo: due a capo di fila ne
  // fanno uno, e vince il rientro dell'ultimo
  FInizioRiga := True;
  FRientroInAttesa := Rientro;
  FSpazioInAttesa := False;
end;

procedure TResa.Scrivi(const Valore: string);
var
  Indice: Integer;
  Inizio: Integer;
begin
  if Valore = '' then
    Exit;
  if FInizioRiga then
  begin
    if FScritto then
    begin
      FUscita.Append(ACapoWindows);
      if FRigaVuotaRichiesta then
        FUscita.Append(ACapoWindows);
    end;
    FUscita.Append(' ', FRientroInAttesa);
    FColonna := FRientroInAttesa;
    FInizioRiga := False;
  end
  else if FSpazioInAttesa then
  begin
    FUscita.Append(' ');
    Inc(FColonna);
  end;
  FSpazioInAttesa := False;
  FRigaVuotaRichiesta := False;
  FScritto := True;

  // il testo puo' contenere a capo (commenti di blocco, stringhe, testo
  // lasciato com'era): si scrivono tutti come CRLF
  Inizio := 1;
  Indice := 1;
  while Indice <= Length(Valore) do
  begin
    if (Valore[Indice] = #13) or (Valore[Indice] = #10) then
    begin
      FUscita.Append(Valore, Inizio - 1, Indice - Inizio);
      FUscita.Append(ACapoWindows);
      if (Valore[Indice] = #13) and (Indice < Length(Valore)) and (Valore[Indice + 1] = #10) then
        Inc(Indice);
      Inc(Indice);
      Inizio := Indice;
      FColonna := 0;
    end
    else
      Inc(Indice);
  end;
  FUscita.Append(Valore, Inizio - 1, Length(Valore) - Inizio + 1);
  Inc(FColonna, Length(Valore) - Inizio + 1);
end;

function TResa.Larghezza(Nodo: TNodo; InCoda: Boolean): Integer;
var
  Numero: Integer;
begin
  // larghezza su una riga sola; un a capo obbligatorio la rende infinita,
  // salvo quello in coda (dopo un commento di riga finale), che non impedisce
  // di scrivere su una riga quello che lo precede
  if InCoda and (Nodo.LarghezzaInCoda >= 0) then
    Exit(Nodo.LarghezzaInCoda);
  if not InCoda and (Nodo.Larghezza >= 0) then
    Exit(Nodo.Larghezza);
  case Nodo.Tipo of
    tnTesto:
      if (Pos(#10, Nodo.Testo) > 0) or (Pos(#13, Nodo.Testo) > 0) then
        Result := LarghezzaForzata
      else
        Result := Length(Nodo.Testo);
    tnSpazio, tnRiga:
      Result := 1;
    tnRigaMorbida, tnRigaVuota:
      Result := 0;
    tnRigaForzata:
      if InCoda then
        Result := 0
      else
        Result := LarghezzaForzata;
  else
    Result := 0;
    for Numero := 0 to Nodo.Figli.Count - 1 do
    begin
      Inc(Result, Larghezza(Nodo.Figli[Numero], InCoda and (Numero = Nodo.Figli.Count - 1)));
      if Result >= LarghezzaForzata then
      begin
        Result := LarghezzaForzata;
        Break;
      end;
    end;
  end;
  if InCoda then
    Nodo.LarghezzaInCoda := Result
  else
    Nodo.Larghezza := Result;
end;

procedure TResa.Rendi(Nodo: TNodo; Rientro: Integer; Piatto: Boolean);
var
  Figlio: TNodo;
  Colonna: Integer;
  Entra: Boolean;
begin
  case Nodo.Tipo of
    tnTesto:
      Scrivi(Nodo.Testo);
    tnSpazio:
      if not FInizioRiga then
        FSpazioInAttesa := True;
    tnRiga:
      // a inizio riga un a capo facoltativo fissa solo il rientro
      if Piatto and not FInizioRiga then
        FSpazioInAttesa := True
      else
        ACapo(Rientro);
    tnRigaMorbida:
      if not Piatto or FInizioRiga then
        ACapo(Rientro);
    tnRigaForzata:
      ACapo(Rientro);
    tnRigaVuota:
      if FInizioRiga and FScritto then
        FRigaVuotaRichiesta := True;
    tnRientro:
      for Figlio in Nodo.Figli do
        Rendi(Figlio, Rientro + Nodo.Rientro, Piatto);
    tnAllineamento:
      begin
        Colonna := ColonnaCorrente;
        for Figlio in Nodo.Figli do
          Rendi(Figlio, Colonna, Piatto);
      end;
    tnGruppo:
      begin
        Entra := Piatto or ((Larghezza(Nodo, True) < LarghezzaForzata) and
          (ColonnaCorrente + Larghezza(Nodo, True) <= LarghezzaMassima));
        for Figlio in Nodo.Figli do
          Rendi(Figlio, Rientro, Entra);
      end;
    tnSequenza:
      for Figlio in Nodo.Figli do
        Rendi(Figlio, Rientro, Piatto);
  end;
end;

function TResa.Esegui(Radice: TNodo): string;
begin
  Rendi(Radice, 0, False);
  Result := FUscita.ToString;
end;

{ TFormattatore }

constructor TFormattatore.Create(const Testo: string; Passo: Integer; Maiuscole: Boolean);
begin
  inherited Create;
  FTesto := Testo;
  FPasso := Passo;
  FSimboli := LeggiSimboli(Testo, Maiuscole);
  FNumeroSimboli := Length(FSimboli);
  SetLength(FSpazioForzato, FNumeroSimboli + 1);
  FNodi := TObjectList<TNodo>.Create(True);
  FPila := TList<TNodo>.Create;
  FUltimoEmesso := -1;
  FUltimoUnario := -1;
end;

destructor TFormattatore.Destroy;
begin
  FPila.Free;
  FNodi.Free;
  inherited;
end;

function TFormattatore.NuovoNodo(TipoNodo: TTipoNodo): TNodo;
begin
  Result := TNodo.Create(TipoNodo);
  FNodi.Add(Result);
end;

procedure TFormattatore.Aggiungi(Nodo: TNodo);
begin
  FPila.Last.Figli.Add(Nodo);
end;

procedure TFormattatore.AggiungiTesto(const Valore: string);
var
  Nodo: TNodo;
begin
  Nodo := NuovoNodo(tnTesto);
  Nodo.Testo := Valore;
  Aggiungi(Nodo);
end;

procedure TFormattatore.AggiungiSpazio;
begin
  Aggiungi(NuovoNodo(tnSpazio));
end;

procedure TFormattatore.AggiungiRiga;
begin
  Aggiungi(NuovoNodo(tnRiga));
end;

procedure TFormattatore.AggiungiRigaMorbida;
begin
  Aggiungi(NuovoNodo(tnRigaMorbida));
end;

procedure TFormattatore.AggiungiRigaForzata;
begin
  Aggiungi(NuovoNodo(tnRigaForzata));
end;

procedure TFormattatore.AggiungiRigaVuota;
begin
  Aggiungi(NuovoNodo(tnRigaVuota));
end;

procedure TFormattatore.Apri(TipoNodo: TTipoNodo; Rientro: Integer);
var
  Nodo: TNodo;
begin
  // i commenti su righe proprie che precedono un gruppo stanno fuori dal
  // gruppo: dentro lo costringerebbero a spezzarsi
  if TipoNodo in [tnGruppo, tnAllineamento] then
    EmettiCommentiIniziali;
  Nodo := NuovoNodo(TipoNodo);
  Nodo.Rientro := Rientro;
  Aggiungi(Nodo);
  FPila.Add(Nodo);
end;

procedure TFormattatore.Chiudi;
begin
  if FPila.Count > 1 then
    FPila.Delete(FPila.Count - 1);
end;

function TFormattatore.ECommento(Indice: Integer): Boolean;
begin
  Result := FSimboli[Indice].Tipo in [tsCommentoRiga, tsCommentoBlocco];
end;

function TFormattatore.Prossimo(Da: Integer): Integer;
begin
  Result := Da;
  while (Result < FLimite) and ECommento(Result) do
    Inc(Result);
  if Result > FLimite then
    Result := FLimite;
end;

function TFormattatore.Successivo(Indice: Integer): Integer;
begin
  Result := Prossimo(Indice + 1);
end;

function TFormattatore.Precedente(Indice: Integer): Integer;
begin
  Result := Indice - 1;
  while (Result >= 0) and ECommento(Result) do
    Dec(Result);
end;

function TFormattatore.ETipo(Indice: Integer; Tipo: TTipoSimbolo): Boolean;
begin
  Result := (Indice >= 0) and (Indice < FLimite) and (FSimboli[Indice].Tipo = Tipo);
end;

function TFormattatore.EFrammentoPsql(Indice: Integer): Boolean;
var
  Altro: Integer;
begin
  // un testo che comincia con un'istruzione PSQL o con un'assegnazione
  Result := False;
  if (Indice < 0) or (Indice >= FNumeroSimboli) then
    Exit;
  if (FSimboli[Indice].Tipo = tsParola) and FSimboli[Indice].ParolaChiave then
    Result := NellElenco(FSimboli[Indice].Maiuscolo, ['IF', 'BEGIN', 'FOR', 'WHILE', 'WHEN', 'DECLARE',
      'ELSE', 'END', 'SUSPEND', 'EXIT', 'LEAVE', 'CONTINUE', 'BREAK', 'EXCEPTION', 'RETURN', 'PROCEDURE',
      'FUNCTION', 'IN', 'POST_EVENT', 'OPEN', 'FETCH', 'CLOSE']);
  if Result then
  begin
    // DECLARE EXTERNAL FUNCTION e DECLARE FILTER sono istruzioni di script
    if FSimboli[Indice].Maiuscolo = 'DECLARE' then
    begin
      Altro := Indice + 1;
      while (Altro < FNumeroSimboli) and (FSimboli[Altro].Tipo in [tsCommentoRiga, tsCommentoBlocco]) do
        Inc(Altro);
      Result := not ((Altro < FNumeroSimboli) and ((UpperCase(FSimboli[Altro].Testo) = 'EXTERNAL') or
        (UpperCase(FSimboli[Altro].Testo) = 'FILTER')));
    end;
    Exit;
  end;
  // NOME = espressione; NEW.CAMPO = espressione;
  if FSimboli[Indice].Tipo in [tsParola, tsIdentificatoreQuotato, tsParametro] then
  begin
    Altro := Indice + 1;
    while (Altro < FNumeroSimboli) and ((FSimboli[Altro].Tipo in [tsCommentoRiga, tsCommentoBlocco, tsPunto]) or
      ((FSimboli[Altro].Tipo in [tsParola, tsIdentificatoreQuotato]) and (FSimboli[Altro - 1].Tipo = tsPunto))) do
      Inc(Altro);
    Result := (Altro < FNumeroSimboli) and (FSimboli[Altro].Tipo = tsOperatore) and (FSimboli[Altro].Testo = '=') and
      not ((FSimboli[Indice].Tipo = tsParola) and (FSimboli[Indice].Maiuscolo = 'SET'));
  end;
end;

function TFormattatore.EParola(Indice: Integer; const Parola: string): Boolean;
begin
  Result := (Indice >= 0) and (Indice < FLimite) and (FSimboli[Indice].Tipo = tsParola) and
    FSimboli[Indice].ParolaChiave and (FSimboli[Indice].Maiuscolo = Parola);
end;

function TFormattatore.EParolaTra(Indice: Integer; const Parole: array of string): Boolean;
var
  Parola: string;
begin
  Result := False;
  if (Indice < 0) or (Indice >= FLimite) or (FSimboli[Indice].Tipo <> tsParola) or
    not FSimboli[Indice].ParolaChiave then
    Exit;
  for Parola in Parole do
    if FSimboli[Indice].Maiuscolo = Parola then
      Exit(True);
end;

function TFormattatore.EOperatore(Indice: Integer; const Operatore: string): Boolean;
begin
  Result := (Indice >= 0) and (Indice < FLimite) and (FSimboli[Indice].Tipo = tsOperatore) and
    (FSimboli[Indice].Testo = Operatore);
end;

function TFormattatore.EFermata(Indice: Integer; const Fermate: TArray<string>): Boolean;
var
  Parola: string;
  Altro: Integer;
begin
  Result := False;
  if (FSimboli[Indice].Tipo <> tsParola) or not FSimboli[Indice].ParolaChiave then
    Exit;
  Parola := FSimboli[Indice].Maiuscolo;
  if Parola = 'WITH' then
  begin
    // STARTING WITH e i tipi WITH TIME ZONE non sono clausole
    Altro := Precedente(Indice);
    if (Altro >= 0) and FSimboli[Altro].ParolaChiave and (FSimboli[Altro].Maiuscolo = 'STARTING') then
      Exit;
    Altro := Successivo(Indice);
    if EParolaTra(Altro, ['TIME', 'TIMEZONE_HOUR']) then
      Exit;
    if NellElenco('WITH', Fermate) then
      Exit(True);
    Result := NellElenco('WITH LOCK', Fermate) and EParola(Altro, 'LOCK');
    Exit;
  end;
  if not NellElenco(Parola, Fermate) then
    Exit;
  // DEFAULT e' una clausola solo in DEFAULT VALUES; SET non lo e' in CHARACTER SET
  if (Parola = 'DEFAULT') and not EParola(Successivo(Indice), 'VALUES') then
    Exit;
  if Parola = 'SET' then
  begin
    Altro := Precedente(Indice);
    if (Altro >= 0) and FSimboli[Altro].ParolaChiave and (FSimboli[Altro].Maiuscolo = 'CHARACTER') then
      Exit;
  end;
  if Parola = 'FROM' then
  begin
    // IS [NOT] DISTINCT FROM
    Altro := Precedente(Indice);
    if (Altro >= 0) and FSimboli[Altro].ParolaChiave and (FSimboli[Altro].Maiuscolo = 'DISTINCT') then
      Exit;
  end;
  Result := True;
end;

function TFormattatore.TrovaFine(Da: Integer; const Fermate: TArray<string>; FermaAllaVirgola: Boolean;
  Confine: Integer): Integer;
var
  Indice: Integer;
  Profondita: Integer;
  ProfonditaCase: Integer;
begin
  if (Confine < 0) or (Confine > FLimite) then
    Confine := FLimite;
  Profondita := 0;
  ProfonditaCase := 0;
  Indice := Da;
  while Indice < Confine do
  begin
    case FSimboli[Indice].Tipo of
      tsParentesiAperta, tsQuadraAperta:
        Inc(Profondita);
      tsParentesiChiusa, tsQuadraChiusa:
        if Profondita = 0 then
          Exit(Indice)
        else
          Dec(Profondita);
      tsPuntoEVirgola, tsTerminatore, tsSetTerm:
        Exit(Indice);
      tsVirgola:
        if FermaAllaVirgola and (Profondita = 0) and (ProfonditaCase = 0) then
          Exit(Indice);
      tsParola:
        if (Profondita = 0) and FSimboli[Indice].ParolaChiave then
        begin
          if FSimboli[Indice].Maiuscolo = 'CASE' then
            Inc(ProfonditaCase)
          else if (FSimboli[Indice].Maiuscolo = 'END') and (ProfonditaCase > 0) then
            Dec(ProfonditaCase)
          else if (ProfonditaCase = 0) and EFermata(Indice, Fermate) then
            Exit(Indice);
        end;
    end;
    Inc(Indice);
  end;
  Result := Confine;
end;

function TFormattatore.TrovaChiusura(Apertura: Integer): Integer;
var
  Indice: Integer;
  Profondita: Integer;
begin
  Result := -1;
  Profondita := 0;
  Indice := Apertura;
  while Indice < FLimite do
  begin
    case FSimboli[Indice].Tipo of
      tsParentesiAperta, tsQuadraAperta:
        Inc(Profondita);
      tsParentesiChiusa, tsQuadraChiusa:
        begin
          Dec(Profondita);
          if Profondita = 0 then
          begin
            if FSimboli[Indice].Tipo = tsParentesiChiusa then
              Result := Indice;
            Exit;
          end;
        end;
      tsPuntoEVirgola, tsTerminatore, tsSetTerm:
        Exit;
    end;
    Inc(Indice);
  end;
end;

function TFormattatore.ContaVirgole(Da, Fine: Integer): Integer;
var
  Indice: Integer;
  Profondita: Integer;
  ProfonditaCase: Integer;
begin
  Result := 0;
  Profondita := 0;
  ProfonditaCase := 0;
  for Indice := Da to Fine - 1 do
    case FSimboli[Indice].Tipo of
      tsParentesiAperta, tsQuadraAperta:
        Inc(Profondita);
      tsParentesiChiusa, tsQuadraChiusa:
        Dec(Profondita);
      tsVirgola:
        if (Profondita = 0) and (ProfonditaCase = 0) then
          Inc(Result);
      tsParola:
        if (Profondita = 0) and FSimboli[Indice].ParolaChiave then
        begin
          if FSimboli[Indice].Maiuscolo = 'CASE' then
            Inc(ProfonditaCase)
          else if (FSimboli[Indice].Maiuscolo = 'END') and (ProfonditaCase > 0) then
            Dec(ProfonditaCase);
        end;
    end;
end;

function TFormattatore.PrimaParentesi(Da, Fine: Integer): Integer;
var
  Indice: Integer;
begin
  Result := -1;
  for Indice := Da to Fine - 1 do
    if FSimboli[Indice].Tipo = tsParentesiAperta then
      Exit(Indice);
end;

procedure TFormattatore.TrovaSeparatori(Da, Fine: Integer; Logici: Boolean; Separatori: TList<Integer>);
var
  Indice: Integer;
  Profondita: Integer;
  ProfonditaCase: Integer;
  DentroBetween: Boolean;
begin
  Profondita := 0;
  ProfonditaCase := 0;
  DentroBetween := False;
  for Indice := Da to Fine - 1 do
    case FSimboli[Indice].Tipo of
      tsParentesiAperta, tsQuadraAperta:
        Inc(Profondita);
      tsParentesiChiusa, tsQuadraChiusa:
        Dec(Profondita);
      tsOperatore:
        // concatenazioni e somme: a capo prima di ||, + e - binari
        if not Logici and (Profondita = 0) and (ProfonditaCase = 0) and (Precedente(Indice) >= Da) and
          ((FSimboli[Indice].Testo = '||') or (((FSimboli[Indice].Testo = '+') or (FSimboli[Indice].Testo = '-')) and
          not EUnario(Precedente(Indice)))) then
          Separatori.Add(Indice);
      tsParola:
        if (Profondita = 0) and FSimboli[Indice].ParolaChiave then
        begin
          if FSimboli[Indice].Maiuscolo = 'CASE' then
            Inc(ProfonditaCase)
          else if (FSimboli[Indice].Maiuscolo = 'END') and (ProfonditaCase > 0) then
            Dec(ProfonditaCase)
          else if Logici and (ProfonditaCase = 0) then
          begin
            if FSimboli[Indice].Maiuscolo = 'BETWEEN' then
              DentroBetween := True
            else if (FSimboli[Indice].Maiuscolo = 'AND') and DentroBetween then
              DentroBetween := False
            else if ((FSimboli[Indice].Maiuscolo = 'AND') or (FSimboli[Indice].Maiuscolo = 'OR')) and
              (Precedente(Indice) >= Da) then
              Separatori.Add(Indice);
          end;
        end;
    end;
end;

function TFormattatore.EUnario(Prima: Integer): Boolean;
begin
  if Prima < 0 then
    Exit(True);
  case FSimboli[Prima].Tipo of
    tsParentesiAperta, tsQuadraAperta, tsVirgola, tsOperatore:
      Exit(True);
    tsParola:
      Exit(FSimboli[Prima].ParolaChiave and not ParoleValore.ContainsKey(FSimboli[Prima].Maiuscolo));
  end;
  Result := False;
end;

function TFormattatore.ServeSpazio(Prima, Dopo: Integer): Boolean;
var
  TipoPrima: TTipoSimbolo;
  TipoDopo: TTipoSimbolo;
begin
  if Prima < 0 then
    Exit(False);
  if FSpazioForzato[Dopo] > 0 then
    Exit(True);
  if FSpazioForzato[Dopo] < 0 then
    Exit(False);
  TipoPrima := FSimboli[Prima].Tipo;
  TipoDopo := FSimboli[Dopo].Tipo;
  if TipoDopo in [tsVirgola, tsPuntoEVirgola, tsParentesiChiusa, tsQuadraChiusa, tsPunto, tsTerminatore] then
    Exit(False);
  if TipoPrima in [tsParentesiAperta, tsQuadraAperta, tsPunto] then
    Exit(False);
  if Prima = FUltimoUnario then
    Exit(False);
  if TipoDopo = tsParentesiAperta then
  begin
    case TipoPrima of
      tsParola:
        Exit(FSimboli[Prima].ParolaChiave and ParoleSpazioParentesi.ContainsKey(FSimboli[Prima].Maiuscolo));
      tsIdentificatoreQuotato:
        Exit(False);
    end;
    Exit(True);
  end;
  if (TipoDopo = tsQuadraAperta) and (TipoPrima in [tsParola, tsIdentificatoreQuotato, tsParametro]) then
    Exit(False);
  // etichetta: NOME:
  if (TipoDopo = tsOperatore) and (FSimboli[Dopo].Testo = ':') and (TipoPrima = tsParola) then
    Exit(False);
  Result := True;
end;

procedure TFormattatore.EmettiUno;
var
  Indice: Integer;
begin
  Indice := FPosizione;
  Inc(FPosizione);
  if ECommento(Indice) then
  begin
    if FSimboli[Indice].ACapoPrima then
    begin
      AggiungiRigaForzata;
      if FSimboli[Indice].RigaVuotaPrima then
        AggiungiRigaVuota;
    end
    else
      AggiungiSpazio;
    AggiungiTesto(FSimboli[Indice].Testo);
    // un commento di riga resta l'ultima cosa della sua riga
    if (FSimboli[Indice].Tipo = tsCommentoRiga) or FSimboli[Indice].ACapoDopo then
      AggiungiRigaForzata;
    Exit;
  end;
  if FSimboli[Indice].RigaVuotaPrima then
    AggiungiRigaVuota;
  if ServeSpazio(FUltimoEmesso, Indice) then
    AggiungiSpazio;
  AggiungiTesto(FSimboli[Indice].Testo);
  if (FSimboli[Indice].Tipo = tsOperatore) and ((FSimboli[Indice].Testo = '-') or (FSimboli[Indice].Testo = '+')) and
    EUnario(FUltimoEmesso) then
    FUltimoUnario := Indice;
  FUltimoEmesso := Indice;
end;

procedure TFormattatore.EmettiFinoA(Indice: Integer);
begin
  if Indice >= FLimite then
    Indice := FLimite - 1;
  while FPosizione <= Indice do
    EmettiUno;
end;

procedure TFormattatore.EmettiCommentiFinali;
begin
  // commenti sulla stessa riga del simbolo appena emesso
  while (FPosizione < FLimite) and ECommento(FPosizione) and not FSimboli[FPosizione].ACapoPrima do
    EmettiUno;
end;

procedure TFormattatore.EmettiCommentiIniziali;
begin
  // commenti su righe proprie prima del prossimo simbolo
  while (FPosizione < FLimite) and ECommento(FPosizione) do
    EmettiUno;
end;

procedure TFormattatore.Emetti(Indice: Integer);
begin
  if (Indice < FPosizione) or (Indice >= FLimite) then
    Exit;
  EmettiFinoA(Indice);
  EmettiCommentiFinali;
end;

procedure TFormattatore.EmettiTestoOriginale(Da, Fine: Integer);
begin
  // testo com'era, dal primo all'ultimo simbolo
  if Da >= Fine then
    Exit;
  if FSimboli[Da].RigaVuotaPrima then
    AggiungiRigaVuota;
  AggiungiTesto(Copy(FTesto, FSimboli[Da].Inizio, FSimboli[Fine - 1].Fine - FSimboli[Da].Inizio));
  if (FSimboli[Fine - 1].Tipo = tsCommentoRiga) or FSimboli[Fine - 1].ACapoDopo then
    AggiungiRigaForzata;
  FUltimoEmesso := Fine - 1;
  FPosizione := Fine;
end;

{ Espressioni }

procedure TFormattatore.CostruisciEspressione(Fine: Integer; RientroLogico: Integer);
var
  Separatori: TList<Integer>;
  Separatore: Integer;
begin
  Separatori := TList<Integer>.Create;
  try
    TrovaSeparatori(FPosizione, Fine, True, Separatori);
    if Separatori.Count = 0 then
      CostruisciConfronto(Fine)
    else
    begin
      // condizioni AND/OR: tutte sulla stessa riga o una per riga
      Apri(tnGruppo);
      Apri(tnRientro, RientroLogico);
      for Separatore in Separatori do
      begin
        CostruisciConfronto(Separatore);
        AggiungiRiga;
        Emetti(Separatore);
      end;
      CostruisciConfronto(Fine);
      Chiudi;
      Chiudi;
    end;
  finally
    Separatori.Free;
  end;
end;

function TFormattatore.TrovaConfronto(Da, Fine: Integer): Integer;
var
  Indice: Integer;
  Profondita: Integer;
  ProfonditaCase: Integer;
  Altro: Integer;
begin
  // primo operatore di confronto al livello esterno; per BETWEEN, LIKE, IS...
  // il punto di a capo e' davanti alla parola (o al NOT che la precede)
  Result := -1;
  Profondita := 0;
  ProfonditaCase := 0;
  for Indice := Da to Fine - 1 do
    case FSimboli[Indice].Tipo of
      tsParentesiAperta, tsQuadraAperta:
        Inc(Profondita);
      tsParentesiChiusa, tsQuadraChiusa:
        Dec(Profondita);
      tsOperatore:
        if (Profondita = 0) and (ProfonditaCase = 0) and (Precedente(Indice) >= Da) and
          NellElenco(FSimboli[Indice].Testo, ['=', '<>', '!=', '^=', '~=', '<', '>', '<=', '>=', '!<', '!>', '^<', '^>',
          '~<', '~>']) then
          Exit(Indice);
      tsParola:
        if (Profondita = 0) and FSimboli[Indice].ParolaChiave then
        begin
          if FSimboli[Indice].Maiuscolo = 'CASE' then
            Inc(ProfonditaCase)
          else if (FSimboli[Indice].Maiuscolo = 'END') and (ProfonditaCase > 0) then
            Dec(ProfonditaCase)
          else if (ProfonditaCase = 0) and NellElenco(FSimboli[Indice].Maiuscolo,
            ['BETWEEN', 'LIKE', 'CONTAINING', 'STARTING', 'SIMILAR', 'IS']) then
          begin
            Altro := Precedente(Indice);
            if (Altro >= Da) and EParola(Altro, 'NOT') then
              Result := Altro
            else
              Result := Indice;
            if Precedente(Result) < Da then
              Result := -1;
            Exit;
          end;
        end;
    end;
end;

procedure TFormattatore.CostruisciConfronto(Fine: Integer);
var
  Confronto: Integer;
begin
  Confronto := TrovaConfronto(FPosizione, Fine);
  // X = CASE ...: il CASE si impagina da se', senza andare a capo dopo l'uguale
  if (Confronto >= 0) and (FSimboli[Confronto].Tipo = tsOperatore) and EParola(Successivo(Confronto), 'CASE') then
    Confronto := -1;
  if Confronto < 0 then
  begin
    CostruisciConcatenazione(Fine);
    Exit;
  end;
  // A = B: se non ci sta, a capo dopo l'operatore; A BETWEEN ...: prima della parola
  Apri(tnGruppo);
  CostruisciConcatenazione(Confronto);
  if FSimboli[Confronto].Tipo = tsOperatore then
    Emetti(Confronto);
  Apri(tnRientro, FPasso);
  AggiungiRiga;
  CostruisciConcatenazione(Fine);
  Chiudi;
  Chiudi;
end;

procedure TFormattatore.CostruisciConcatenazione(Fine: Integer);
var
  Separatori: TList<Integer>;
  Separatore: Integer;
begin
  Separatori := TList<Integer>.Create;
  try
    TrovaSeparatori(FPosizione, Fine, False, Separatori);
    if Separatori.Count = 0 then
      CostruisciAtomi(Fine)
    else
    begin
      Apri(tnGruppo);
      Apri(tnRientro, FPasso);
      for Separatore in Separatori do
      begin
        CostruisciAtomi(Separatore);
        AggiungiRiga;
        Emetti(Separatore);
      end;
      CostruisciAtomi(Fine);
      Chiudi;
      Chiudi;
    end;
  finally
    Separatori.Free;
  end;
end;

procedure TFormattatore.CostruisciAtomi(Fine: Integer);
var
  Indice: Integer;
begin
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if (Indice >= Fine) or (Indice >= FLimite) then
      Break;
    if FSimboli[Indice].Tipo = tsParentesiAperta then
      CostruisciParentesi(Indice)
    else if EParola(Indice, 'CASE') then
      CostruisciCase(Indice)
    else
      Emetti(Indice);
  end;
end;

procedure TFormattatore.CostruisciParentesi(Apertura: Integer);
var
  Chiusura: Integer;
  Primo: Integer;
  LimiteSalvato: Integer;
begin
  Chiusura := TrovaChiusura(Apertura);
  if Chiusura < 0 then
  begin
    Emetti(Apertura);
    Exit;
  end;
  Primo := Prossimo(Apertura + 1);
  if Primo >= Chiusura then
  begin
    Emetti(Apertura);
    Emetti(Chiusura);
    Exit;
  end;
  LimiteSalvato := FLimite;
  if EParolaTra(Primo, ['SELECT', 'WITH']) then
  begin
    // sottoquery: sulla riga se ci sta, altrimenti le clausole allineate
    // sotto SELECT
    Emetti(Apertura);
    Apri(tnAllineamento);
    FLimite := Chiusura;
    try
      CostruisciSelect(False, nil);
      CostruisciAtomi(Chiusura);
      EmettiCommentiIniziali;
    finally
      FLimite := LimiteSalvato;
    end;
    Chiudi;
    Emetti(Chiusura);
  end
  else if ContaVirgole(Apertura + 1, Chiusura) = 0 then
  begin
    // un solo elemento: le condizioni AND/OR si allineano dopo la parentesi
    Emetti(Apertura);
    Apri(tnAllineamento);
    FLimite := Chiusura;
    try
      CostruisciEspressione(Chiusura, 0);
      EmettiCommentiIniziali;
    finally
      FLimite := LimiteSalvato;
    end;
    Chiudi;
    Emetti(Chiusura);
  end
  else
  begin
    // elenco: sulla riga se ci sta, altrimenti un elemento per riga
    Apri(tnGruppo);
    Emetti(Apertura);
    Apri(tnRientro, FPasso);
    AggiungiRigaMorbida;
    FLimite := Chiusura;
    try
      CostruisciElementi(Chiusura);
      EmettiCommentiIniziali;
    finally
      FLimite := LimiteSalvato;
    end;
    Chiudi;
    Emetti(Chiusura);
    Chiudi;
  end;
end;

procedure TFormattatore.CostruisciCase(Inizio: Integer);
var
  Indice: Integer;
  Fine: Integer;
begin
  // CASE allineato su se stesso: WHEN rientrati, END sotto CASE
  EmettiFinoA(Inizio - 1);
  if ServeSpazio(FUltimoEmesso, Inizio) then
    AggiungiSpazio;
  Apri(tnAllineamento);
  Apri(tnGruppo);
  Emetti(Inizio);
  Indice := Prossimo(FPosizione);
  if (Indice < FLimite) and not EParola(Indice, 'WHEN') then
  begin
    Fine := TrovaFine(FPosizione, ['WHEN', 'ELSE', 'END'], False, -1);
    CostruisciEspressione(Fine, FPasso);
  end;
  Apri(tnRientro, FPasso);
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if EParola(Indice, 'WHEN') then
    begin
      AggiungiRiga;
      Emetti(Indice);
      Fine := TrovaFine(FPosizione, ['THEN', 'WHEN', 'ELSE', 'END'], False, -1);
      CostruisciEspressione(Fine, FPasso);
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'THEN') then
      begin
        Emetti(Indice);
        Fine := TrovaFine(FPosizione, ['WHEN', 'ELSE', 'END'], False, -1);
        CostruisciEspressione(Fine, FPasso);
      end;
    end
    else if EParola(Indice, 'ELSE') then
    begin
      AggiungiRiga;
      Emetti(Indice);
      Fine := TrovaFine(FPosizione, ['WHEN', 'ELSE', 'END'], False, -1);
      CostruisciEspressione(Fine, FPasso);
    end
    else
      Break;
  end;
  EmettiCommentiIniziali;
  Chiudi;
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'END') then
  begin
    AggiungiRiga;
    Emetti(Indice);
  end;
  Chiudi;
  Chiudi;
end;

procedure TFormattatore.CostruisciElementi(Fine: Integer);
var
  FineElemento: Integer;
begin
  while True do
  begin
    FineElemento := TrovaFine(FPosizione, nil, True, Fine);
    CostruisciEspressione(FineElemento, FPasso);
    if (FineElemento < Fine) and (FSimboli[FineElemento].Tipo = tsVirgola) then
    begin
      Emetti(FineElemento);
      AggiungiRiga;
    end
    else
      Break;
  end;
end;

procedure TFormattatore.CostruisciElenco(Fine: Integer; Stile: TStileElenco);
begin
  if Prossimo(FPosizione) >= Fine then
    Exit;
  case Stile of
    seColonne:
      if ContaVirgole(FPosizione, Fine) = 0 then
        CostruisciEspressione(Fine, FPasso)
      else
      begin
        Apri(tnGruppo);
        Apri(tnRientro, FPasso);
        AggiungiRiga;
        CostruisciElementi(Fine);
        Chiudi;
        Chiudi;
      end;
    seInLinea:
      begin
        Apri(tnGruppo);
        Apri(tnRientro, FPasso);
        CostruisciElementi(Fine);
        Chiudi;
        Chiudi;
      end;
    seAllineato:
      begin
        AggiungiSpazio;
        Apri(tnAllineamento);
        Apri(tnGruppo);
        CostruisciElementi(Fine);
        Chiudi;
        Chiudi;
      end;
  end;
end;

procedure TFormattatore.CostruisciElencoVerticale(Apertura: Integer; ChiusaSuRigaPropria: Boolean);
var
  Chiusura: Integer;
  LimiteSalvato: Integer;
  FineElemento: Integer;
begin
  // parametri, colonne di una vista o di una tabella: uno per riga se piu' di uno
  Chiusura := TrovaChiusura(Apertura);
  if Chiusura < 0 then
  begin
    CostruisciParentesi(Apertura);
    Exit;
  end;
  FSpazioForzato[Apertura] := 1;
  if ContaVirgole(Apertura + 1, Chiusura) = 0 then
  begin
    Emetti(Apertura);
    LimiteSalvato := FLimite;
    FLimite := Chiusura;
    try
      CostruisciEspressione(Chiusura, FPasso);
      EmettiCommentiIniziali;
    finally
      FLimite := LimiteSalvato;
    end;
    Emetti(Chiusura);
    Exit;
  end;
  Emetti(Apertura);
  Apri(tnRientro, FPasso);
  LimiteSalvato := FLimite;
  FLimite := Chiusura;
  try
    while True do
    begin
      AggiungiRigaForzata;
      FineElemento := TrovaFine(FPosizione, nil, True, Chiusura);
      CostruisciEspressione(FineElemento, FPasso);
      if (FineElemento < Chiusura) and (FSimboli[FineElemento].Tipo = tsVirgola) then
        Emetti(FineElemento)
      else
        Break;
    end;
    EmettiCommentiIniziali;
  finally
    FLimite := LimiteSalvato;
  end;
  Chiudi;
  if ChiusaSuRigaPropria then
    AggiungiRigaForzata;
  Emetti(Chiusura);
end;

procedure TFormattatore.CostruisciNome;
var
  Indice: Integer;
begin
  // nome semplice o qualificato (PACCHETTO.PROCEDURA)
  Indice := Prossimo(FPosizione);
  if not (ETipo(Indice, tsParola) or ETipo(Indice, tsIdentificatoreQuotato)) then
    Exit;
  Emetti(Indice);
  while ETipo(Prossimo(FPosizione), tsPunto) do
  begin
    Emetti(Prossimo(FPosizione));
    Indice := Prossimo(FPosizione);
    if ETipo(Indice, tsParola) or ETipo(Indice, tsIdentificatoreQuotato) then
      Emetti(Indice)
    else
      Break;
  end;
end;

{ SQL }

procedure TFormattatore.CostruisciSelect(Forzata: Boolean; const FermateEsterne: TArray<string>);
var
  Fermate: TArray<string>;
  Indice: Integer;
  Fine: Integer;
  Valore: Integer;
begin
  Fermate := FermateSelect + FermateEsterne;
  Apri(tnGruppo);
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'WITH') then
  begin
    CostruisciWith;
    if Forzata then
      AggiungiRigaForzata
    else
      AggiungiRiga;
  end;
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if EParola(Indice, 'SELECT') then
    begin
      Emetti(Indice);
      while True do
      begin
        Indice := Prossimo(FPosizione);
        Valore := Successivo(Indice);
        if EParolaTra(Indice, ['FIRST', 'SKIP']) and (Valore < FLimite) and
          (FSimboli[Valore].Tipo in [tsNumero, tsParametro, tsParentesiAperta]) then
        begin
          Emetti(Indice);
          if FSimboli[Valore].Tipo = tsParentesiAperta then
            CostruisciParentesi(Valore)
          else
            Emetti(Valore);
        end
        else if EParolaTra(Indice, ['DISTINCT', 'ALL']) then
          Emetti(Indice)
        else
          Break;
      end;
      Fine := TrovaFine(FPosizione, Fermate, False, -1);
      CostruisciElenco(Fine, seColonne);
    end
    else if ETipo(Indice, tsParentesiAperta) then
      CostruisciParentesi(Indice)
    else
      Break;
    if not CostruisciClausoleSelect(Forzata, FermateEsterne) then
      Break;
  end;
  Chiudi;
end;

function TFormattatore.CostruisciClausoleSelect(Forzata: Boolean; const FermateEsterne: TArray<string>): Boolean;
var
  Fermate: TArray<string>;
  Indice: Integer;
  Fine: Integer;
  Parola: string;
begin
  Result := False;
  Fermate := FermateSelect + FermateEsterne;
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if (Indice >= FLimite) or (FSimboli[Indice].Tipo <> tsParola) then
      Exit;
    if not EFermata(Indice, FermateSelect) or EFermata(Indice, FermateEsterne) then
      Exit;
    Parola := FSimboli[Indice].Maiuscolo;
    if Forzata then
      AggiungiRigaForzata
    else
      AggiungiRiga;
    Emetti(Indice);
    if Parola = 'FROM' then
      CostruisciFrom(Forzata, Fermate)
    else if (Parola = 'WHERE') or (Parola = 'HAVING') then
    begin
      Fine := TrovaFine(FPosizione, Fermate, False, -1);
      CostruisciEspressione(Fine, FPasso);
    end
    else if (Parola = 'GROUP') or (Parola = 'ORDER') then
    begin
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'BY') then
        Emetti(Indice);
      Fine := TrovaFine(FPosizione, Fermate, False, -1);
      CostruisciElenco(Fine, seInLinea);
    end
    else if Parola = 'UNION' then
    begin
      Indice := Prossimo(FPosizione);
      if EParolaTra(Indice, ['ALL', 'DISTINCT']) then
        Emetti(Indice);
      if Forzata then
        AggiungiRigaForzata
      else
        AggiungiRiga;
      Exit(True);
    end
    else if Parola = 'INTO' then
    begin
      Fine := TrovaFine(FPosizione, Fermate, False, -1);
      CostruisciElenco(Fine, seAllineato);
    end
    else if (Parola = 'OFFSET') or (Parola = 'FETCH') then
    begin
      Fine := TrovaFine(FPosizione, Senza(Fermate, 'ROWS'), False, -1);
      CostruisciEspressione(Fine, FPasso);
    end
    else
    begin
      Fine := TrovaFine(FPosizione, Fermate, False, -1);
      CostruisciEspressione(Fine, FPasso);
    end;
  end;
end;

procedure TFormattatore.CostruisciFrom(Forzata: Boolean; const Fermate: TArray<string>);
var
  Fine: Integer;
  Inizi: TList<Integer>;
  Indice: Integer;
  Altro: Integer;
  Profondita: Integer;
  ProfonditaCase: Integer;
  Numero: Integer;
  FineJoin: Integer;
  FineTabella: Integer;
begin
  Fine := TrovaFine(FPosizione, Fermate, False, -1);
  Inizi := TList<Integer>.Create;
  try
    // inizio di ogni JOIN (LEFT OUTER JOIN comincia da LEFT)
    Profondita := 0;
    ProfonditaCase := 0;
    for Indice := FPosizione to Fine - 1 do
      case FSimboli[Indice].Tipo of
        tsParentesiAperta, tsQuadraAperta:
          Inc(Profondita);
        tsParentesiChiusa, tsQuadraChiusa:
          Dec(Profondita);
        tsParola:
          if (Profondita = 0) and FSimboli[Indice].ParolaChiave then
          begin
            if FSimboli[Indice].Maiuscolo = 'CASE' then
              Inc(ProfonditaCase)
            else if (FSimboli[Indice].Maiuscolo = 'END') and (ProfonditaCase > 0) then
              Dec(ProfonditaCase)
            else if (ProfonditaCase = 0) and EParolaTra(Indice, ParoleJoin) and
              (FSimboli[Indice].Maiuscolo <> 'OUTER') and not ETipo(Successivo(Indice), tsParentesiAperta) then
            begin
              Altro := Precedente(Indice);
              if not ((Altro >= FPosizione) and EParolaTra(Altro, ParoleJoin)) then
                Inizi.Add(Indice);
            end;
          end;
      end;
    if Inizi.Count = 0 then
      CostruisciElenco(Fine, seInLinea)
    else
      CostruisciElenco(Inizi[0], seInLinea);
    for Numero := 0 to Inizi.Count - 1 do
    begin
      if Numero < Inizi.Count - 1 then
        FineJoin := Inizi[Numero + 1]
      else
        FineJoin := Fine;
      if Forzata then
        AggiungiRigaForzata
      else
        AggiungiRiga;
      while True do
      begin
        Indice := Prossimo(FPosizione);
        if (Indice < FineJoin) and EParolaTra(Indice, ParoleJoin) and not EParola(Indice, 'JOIN') then
          Emetti(Indice)
        else
          Break;
      end;
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'JOIN') and (Indice < FineJoin) then
        Emetti(Indice);
      FineTabella := TrovaFine(FPosizione, ['ON', 'USING'], False, FineJoin);
      CostruisciEspressione(FineTabella, FPasso);
      if (FineTabella < FineJoin) and EParolaTra(FineTabella, ['ON', 'USING']) then
      begin
        // ON sulla riga del JOIN se ci sta, altrimenti a capo rientrato
        Apri(tnGruppo);
        Apri(tnRientro, FPasso);
        AggiungiRiga;
        Emetti(FineTabella);
        CostruisciEspressione(FineJoin, FPasso);
        Chiudi;
        Chiudi;
      end;
      CostruisciAtomi(FineJoin);
    end;
  finally
    Inizi.Free;
  end;
end;

procedure TFormattatore.CostruisciWith;
var
  Indice: Integer;
  Fine: Integer;
  Chiusura: Integer;
  LimiteSalvato: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'RECURSIVE') then
    Emetti(Indice);
  while True do
  begin
    Fine := TrovaFine(FPosizione, ['AS'], False, -1);
    Indice := PrimaParentesi(FPosizione, Fine);
    if Indice >= 0 then
      FSpazioForzato[Indice] := 1;
    CostruisciEspressione(Fine, FPasso);
    Indice := Prossimo(FPosizione);
    if not EParola(Indice, 'AS') then
      Exit;
    Emetti(Indice);
    Indice := Prossimo(FPosizione);
    if not ETipo(Indice, tsParentesiAperta) then
      Exit;
    Chiusura := TrovaChiusura(Indice);
    if Chiusura < 0 then
      Exit;
    Emetti(Indice);
    Apri(tnRientro, FPasso);
    AggiungiRigaForzata;
    LimiteSalvato := FLimite;
    FLimite := Chiusura;
    try
      CostruisciSelect(True, nil);
      CostruisciAtomi(Chiusura);
      EmettiCommentiIniziali;
    finally
      FLimite := LimiteSalvato;
    end;
    Chiudi;
    AggiungiRigaForzata;
    Emetti(Chiusura);
    Indice := Prossimo(FPosizione);
    if ETipo(Indice, tsVirgola) then
    begin
      Emetti(Indice);
      AggiungiRigaForzata;
    end
    else
      Exit;
  end;
end;

procedure TFormattatore.CostruisciCodaDml;
var
  Indice: Integer;
  Fine: Integer;
  Parola: string;
begin
  // clausole di INSERT, UPDATE, DELETE, UPDATE OR INSERT, MERGE
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if (Indice >= FLimite) or not EFermata(Indice, FermateCodaDml) then
      Exit;
    Parola := FSimboli[Indice].Maiuscolo;
    AggiungiRigaForzata;
    if (Parola = 'SELECT') or (Parola = 'WITH') then
    begin
      CostruisciSelect(True, ['RETURNING', 'MATCHING']);
      Continue;
    end;
    Emetti(Indice);
    if Parola = 'SET' then
    begin
      Fine := TrovaFine(FPosizione, FermateCodaDml, False, -1);
      CostruisciElenco(Fine, seColonne);
    end
    else if Parola = 'ORDER' then
    begin
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'BY') then
        Emetti(Indice);
      Fine := TrovaFine(FPosizione, FermateCodaDml, False, -1);
      CostruisciElenco(Fine, seInLinea);
    end
    else if Parola = 'RETURNING' then
    begin
      Fine := TrovaFine(FPosizione, FermateCodaDml, False, -1);
      CostruisciElenco(Fine, seInLinea);
    end
    else if Parola = 'INTO' then
    begin
      Fine := TrovaFine(FPosizione, FermateCodaDml, False, -1);
      CostruisciElenco(Fine, seAllineato);
    end
    else
    begin
      Fine := TrovaFine(FPosizione, Senza(FermateCodaDml, 'VALUES'), False, -1);
      CostruisciEspressione(Fine, FPasso);
    end;
  end;
end;

procedure TFormattatore.CostruisciInsert;
var
  Indice: Integer;
  Fine: Integer;
begin
  // INSERT INTO e UPDATE OR INSERT INTO
  while EParolaTra(Prossimo(FPosizione), ['INSERT', 'UPDATE', 'OR', 'INTO']) do
    Emetti(Prossimo(FPosizione));
  Fine := TrovaFine(FPosizione, FermateCodaDml, False, -1);
  Indice := PrimaParentesi(FPosizione, Fine);
  if Indice >= 0 then
    FSpazioForzato[Indice] := 1;
  CostruisciEspressione(Fine, FPasso);
  CostruisciCodaDml;
end;

procedure TFormattatore.CostruisciUpdate;
var
  Fine: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Fine := TrovaFine(FPosizione, FermateCodaDml, False, -1);
  CostruisciEspressione(Fine, FPasso);
  CostruisciCodaDml;
end;

procedure TFormattatore.CostruisciDelete;
var
  Indice: Integer;
  Fine: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'FROM') then
    Emetti(Indice);
  Fine := TrovaFine(FPosizione, FermateCodaDml, False, -1);
  CostruisciEspressione(Fine, FPasso);
  CostruisciCodaDml;
end;

procedure TFormattatore.CostruisciMerge;
var
  Indice: Integer;
  Fine: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'INTO') then
    Emetti(Indice);
  Fine := TrovaFine(FPosizione, ['USING'], False, -1);
  CostruisciEspressione(Fine, FPasso);
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'USING') then
  begin
    AggiungiRigaForzata;
    Emetti(Indice);
    Fine := TrovaFine(FPosizione, ['ON'], False, -1);
    CostruisciEspressione(Fine, FPasso);
  end;
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'ON') then
  begin
    AggiungiRigaForzata;
    Emetti(Indice);
    Fine := TrovaFine(FPosizione, ['WHEN'], False, -1);
    CostruisciEspressione(Fine, FPasso);
  end;
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if not EParola(Indice, 'WHEN') then
      Break;
    AggiungiRigaForzata;
    Emetti(Indice);
    Fine := TrovaFine(FPosizione, ['THEN', 'WHEN'], False, -1);
    CostruisciEspressione(Fine, FPasso);
    Indice := Prossimo(FPosizione);
    if not EParola(Indice, 'THEN') then
      Continue;
    Emetti(Indice);
    Apri(tnRientro, FPasso);
    AggiungiRigaForzata;
    Indice := Prossimo(FPosizione);
    if EParola(Indice, 'UPDATE') then
    begin
      Emetti(Indice);
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'SET') then
      begin
        Emetti(Indice);
        Fine := TrovaFine(FPosizione, ['WHEN', 'RETURNING'], False, -1);
        CostruisciElenco(Fine, seColonne);
      end;
    end
    else if EParola(Indice, 'INSERT') then
    begin
      Emetti(Indice);
      Fine := TrovaFine(FPosizione, ['VALUES', 'WHEN', 'RETURNING'], False, -1);
      Indice := PrimaParentesi(FPosizione, Fine);
      if Indice >= 0 then
        FSpazioForzato[Indice] := 1;
      CostruisciEspressione(Fine, FPasso);
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'VALUES') then
      begin
        AggiungiRigaForzata;
        Emetti(Indice);
      end;
    end;
    Fine := TrovaFine(FPosizione, ['WHEN', 'RETURNING'], False, -1);
    CostruisciEspressione(Fine, FPasso);
    Chiudi;
  end;
  CostruisciCodaDml;
end;

procedure TFormattatore.CostruisciEseguiProcedura;
var
  Indice: Integer;
  Fine: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'PROCEDURE') then
    Emetti(Indice);
  CostruisciNome;
  Indice := Prossimo(FPosizione);
  if ETipo(Indice, tsParentesiAperta) then
    CostruisciParentesi(Indice)
  else if (Indice < FLimite) and not EParola(Indice, 'RETURNING_VALUES') and
    not (FSimboli[Indice].Tipo in [tsPuntoEVirgola, tsTerminatore]) then
  begin
    Fine := TrovaFine(FPosizione, ['RETURNING_VALUES'], False, -1);
    CostruisciElenco(Fine, seAllineato);
  end;
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'RETURNING_VALUES') then
  begin
    Apri(tnGruppo);
    Apri(tnRientro, FPasso);
    AggiungiRiga;
    Emetti(Indice);
    Fine := TrovaFine(FPosizione, nil, False, -1);
    CostruisciElenco(Fine, seAllineato);
    Chiudi;
    Chiudi;
  end;
end;

procedure TFormattatore.CostruisciEseguiIstruzione(const FermateEsterne: TArray<string>);
var
  Fermate: TArray<string>;
  Indice: Integer;
  Fine: Integer;
  Parola: string;
begin
  // EXECUTE STATEMENT testo [(parametri)] [WITH ...] [ON EXTERNAL ...] [AS USER ...] [INTO ...]
  Fermate := FermateEseguiIstruzione + FermateEsterne;
  Emetti(Prossimo(FPosizione));
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'STATEMENT') then
    Emetti(Indice);
  Fine := TrovaFine(FPosizione, Fermate, False, -1);
  CostruisciEspressione(Fine, FPasso);
  Apri(tnGruppo);
  Apri(tnRientro, FPasso);
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if (Indice >= FLimite) or not EFermata(Indice, FermateEseguiIstruzione) or EFermata(Indice, FermateEsterne) then
      Break;
    Parola := FSimboli[Indice].Maiuscolo;
    AggiungiRiga;
    Emetti(Indice);
    Fine := TrovaFine(FPosizione, Fermate, False, -1);
    if Parola = 'INTO' then
      CostruisciElenco(Fine, seAllineato)
    else
      CostruisciEspressione(Fine, FPasso);
  end;
  Chiudi;
  Chiudi;
end;

{ PSQL }

procedure TFormattatore.CostruisciIstruzionePsql;
var
  Indice: Integer;
  Altro: Integer;
  Fine: Integer;
  Parola: string;
  Gestita: Boolean;
begin
  Indice := Prossimo(FPosizione);
  if Indice >= FLimite then
    Exit;
  Altro := Successivo(Indice);
  // etichetta: NOME: FOR ... / WHILE ...
  if (FSimboli[Indice].Tipo = tsParola) and EOperatore(Altro, ':') then
  begin
    Emetti(Indice);
    Emetti(Altro);
    AggiungiRigaForzata;
    CostruisciIstruzionePsql;
    Exit;
  end;
  Gestita := False;
  if (FSimboli[Indice].Tipo = tsParola) and FSimboli[Indice].ParolaChiave and not EOperatore(Altro, '=') then
  begin
    Parola := FSimboli[Indice].Maiuscolo;
    Gestita := True;
    if Parola = 'BEGIN' then
      CostruisciBlocco
    else if Parola = 'IF' then
      CostruisciIf
    else if (Parola = 'WHILE') or (Parola = 'WHEN') or (Parola = 'IN') then
    begin
      // tutto su una riga se ci sta, altrimenti l'istruzione va a capo
      EmettiFinoA(Indice - 1);
      Apri(tnGruppo);
      Emetti(Indice);
      Fine := TrovaFine(FPosizione, ['DO'], False, -1);
      CostruisciEspressione(Fine, FPasso);
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'DO') then
      begin
        Emetti(Indice);
        CostruisciSottoistruzione(False);
      end;
      Chiudi;
    end
    else if Parola = 'FOR' then
    begin
      Emetti(Indice);
      Indice := Prossimo(FPosizione);
      AggiungiSpazio;
      Apri(tnAllineamento);
      if EParolaTra(Indice, ['SELECT', 'WITH']) then
        CostruisciSelect(True, ['DO'])
      else if EParola(Indice, 'EXECUTE') then
        CostruisciEseguiIstruzione(['DO'])
      else
      begin
        Fine := TrovaFine(FPosizione, ['DO'], False, -1);
        CostruisciEspressione(Fine, FPasso);
      end;
      Fine := TrovaFine(FPosizione, ['DO'], False, -1);
      CostruisciAtomi(Fine);
      Chiudi;
      Indice := Prossimo(FPosizione);
      if EParola(Indice, 'DO') then
      begin
        AggiungiRigaForzata;
        EmettiFinoA(Indice - 1);
        Apri(tnGruppo);
        Emetti(Indice);
        CostruisciSottoistruzione(False);
        Chiudi;
      end;
    end
    else if Parola = 'DECLARE' then
      CostruisciDeclare
    else if (Parola = 'SELECT') or (Parola = 'WITH') then
      CostruisciSelect(True, nil)
    else if Parola = 'INSERT' then
      CostruisciInsert
    else if Parola = 'UPDATE' then
    begin
      if EParola(Altro, 'OR') then
        CostruisciInsert
      else
        CostruisciUpdate;
    end
    else if Parola = 'DELETE' then
      CostruisciDelete
    else if Parola = 'MERGE' then
      CostruisciMerge
    else if (Parola = 'EXECUTE') and EParola(Altro, 'PROCEDURE') then
      CostruisciEseguiProcedura
    else if (Parola = 'EXECUTE') and EParola(Altro, 'STATEMENT') then
      CostruisciEseguiIstruzione(nil)
    else
      Gestita := False;
  end;
  if not Gestita then
  begin
    Fine := TrovaFine(FPosizione, ['END', 'BEGIN'], False, -1);
    if Fine = Prossimo(FPosizione) then
      Emetti(Fine)
    else
      CostruisciEspressione(Fine, FPasso);
  end;
  Indice := Prossimo(FPosizione);
  if ETipo(Indice, tsPuntoEVirgola) then
    Emetti(Indice);
end;

procedure TFormattatore.CostruisciSottoistruzione(ApriGruppo: Boolean);
var
  Indice: Integer;
begin
  // dopo THEN, ELSE, DO: un blocco va a capo allineato, un'istruzione
  // semplice resta sulla riga se ci sta, altrimenti va a capo rientrata
  Indice := Prossimo(FPosizione);
  if Indice >= FLimite then
    Exit;
  if EParola(Indice, 'BEGIN') then
  begin
    AggiungiRigaForzata;
    CostruisciIstruzionePsql;
  end
  else
  begin
    // il gruppo e' quello del chiamante (IF ... THEN, WHILE ... DO), cosi'
    // l'istruzione va a capo anche quando la condizione non sta sulla riga
    if ApriGruppo then
      Apri(tnGruppo);
    Apri(tnRientro, FPasso);
    AggiungiRiga;
    CostruisciIstruzionePsql;
    Chiudi;
    if ApriGruppo then
      Chiudi;
  end;
end;

procedure TFormattatore.CostruisciBlocco;
var
  Indice: Integer;
  Salvata: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Apri(tnRientro, FPasso);
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if (Indice >= FLimite) or EParola(Indice, 'END') then
      Break;
    if FSimboli[Indice].Tipo = tsTerminatore then
      Break;
    AggiungiRigaForzata;
    Salvata := FPosizione;
    CostruisciIstruzionePsql;
    if FPosizione = Salvata then
      Emetti(Indice);
  end;
  EmettiCommentiIniziali;
  Chiudi;
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'END') then
  begin
    AggiungiRigaForzata;
    Emetti(Indice);
  end;
end;

procedure TFormattatore.CostruisciIf;
var
  Indice: Integer;
  Fine: Integer;
begin
  Indice := Prossimo(FPosizione);
  EmettiFinoA(Indice - 1);
  Apri(tnGruppo);
  Emetti(Indice);
  Fine := TrovaFine(FPosizione, ['THEN'], False, -1);
  CostruisciEspressione(Fine, FPasso);
  Indice := Prossimo(FPosizione);
  if not EParola(Indice, 'THEN') then
  begin
    Chiudi;
    Exit;
  end;
  Emetti(Indice);
  CostruisciSottoistruzione(False);
  Chiudi;
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'ELSE') then
  begin
    AggiungiRigaForzata;
    Emetti(Indice);
    Indice := Prossimo(FPosizione);
    if EParola(Indice, 'IF') then
      CostruisciIstruzionePsql
    else
      CostruisciSottoistruzione(True);
  end;
end;

procedure TFormattatore.CostruisciDeclare;
var
  Indice: Integer;
  Fine: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Indice := Prossimo(FPosizione);
  if EParolaTra(Indice, ['PROCEDURE', 'FUNCTION']) then
  begin
    // sottoroutine locale
    CostruisciRoutine;
    Exit;
  end;
  Fine := TrovaFine(FPosizione, ['CURSOR'], False, -1);
  CostruisciEspressione(Fine, FPasso);
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'CURSOR') then
  begin
    Emetti(Indice);
    Fine := TrovaFine(FPosizione, nil, False, -1);
    CostruisciEspressione(Fine, FPasso);
  end;
end;

procedure TFormattatore.CostruisciRoutine;
var
  Indice: Integer;
  Fine: Integer;
  Tipo: string;
  Pacchetto: Boolean;
  Salvata: Integer;
  Attivazione: Integer;
begin
  // PROCEDURE, FUNCTION, TRIGGER, PACKAGE [BODY], BLOCK: testata e corpo
  Indice := Prossimo(FPosizione);
  if Indice >= FLimite then
    Exit;
  Tipo := FSimboli[Indice].Maiuscolo;
  Emetti(Indice);
  Pacchetto := Tipo = 'PACKAGE';
  Indice := Prossimo(FPosizione);
  if Pacchetto and EParola(Indice, 'BODY') then
    Emetti(Indice);
  if Tipo <> 'BLOCK' then
    CostruisciNome;
  Indice := Prossimo(FPosizione);
  if ETipo(Indice, tsParentesiAperta) then
    CostruisciElencoVerticale(Indice, False);

  if Tipo = 'TRIGGER' then
  begin
    // FOR TABELLA / ACTIVE BEFORE INSERT POSITION 0 su righe proprie
    Fine := TrovaFine(FPosizione, ['AS', 'SQL', 'EXTERNAL'], False, -1);
    Attivazione := -1;
    for Indice := FPosizione to Fine - 1 do
      if EParolaTra(Indice, ['ACTIVE', 'INACTIVE']) then
      begin
        Attivazione := Indice;
        Break;
      end;
    if Attivazione < 0 then
      for Indice := FPosizione to Fine - 1 do
        if EParolaTra(Indice, ['BEFORE', 'AFTER']) then
        begin
          Attivazione := Indice;
          Break;
        end;
    if Attivazione >= 0 then
    begin
      CostruisciEspressione(Attivazione, FPasso);
      AggiungiRigaForzata;
    end;
    CostruisciEspressione(Fine, FPasso);
  end;

  // resto della testata fino ad AS
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if (Indice >= FLimite) or (FSimboli[Indice].Tipo in [tsPuntoEVirgola, tsTerminatore]) or EParola(Indice, 'AS') then
      Break;
    if EParola(Indice, 'RETURNS') then
    begin
      AggiungiRigaForzata;
      Emetti(Indice);
      Indice := Prossimo(FPosizione);
      if ETipo(Indice, tsParentesiAperta) then
        CostruisciElencoVerticale(Indice, False)
      else
      begin
        Fine := TrovaFine(FPosizione, ['AS', 'EXTERNAL', 'SQL'], False, -1);
        CostruisciEspressione(Fine, FPasso);
      end;
    end
    else if EParolaTra(Indice, ['EXTERNAL', 'SQL']) then
    begin
      AggiungiRigaForzata;
      Emetti(Indice);
      Fine := TrovaFine(FPosizione, ['AS', 'RETURNS', 'EXTERNAL', 'SQL'], False, -1);
      CostruisciEspressione(Fine, FPasso);
    end
    else
    begin
      Fine := TrovaFine(FPosizione, ['AS', 'RETURNS', 'EXTERNAL', 'SQL'], False, -1);
      if Fine <= Indice then
        Emetti(Indice)
      else
        CostruisciEspressione(Fine, FPasso);
    end;
  end;

  Indice := Prossimo(FPosizione);
  if not EParola(Indice, 'AS') then
    Exit;
  AggiungiRigaForzata;
  Emetti(Indice);

  if Pacchetto then
  begin
    // corpo del pacchetto: dichiarazioni e routine fra BEGIN e END
    Indice := Prossimo(FPosizione);
    if not EParola(Indice, 'BEGIN') then
      Exit;
    AggiungiRigaForzata;
    Emetti(Indice);
    Apri(tnRientro, FPasso);
    while True do
    begin
      Indice := Prossimo(FPosizione);
      if (Indice >= FLimite) or EParola(Indice, 'END') or (FSimboli[Indice].Tipo = tsTerminatore) then
        Break;
      AggiungiRigaForzata;
      Salvata := FPosizione;
      if EParolaTra(Indice, ['PROCEDURE', 'FUNCTION']) then
      begin
        CostruisciRoutine;
        Indice := Prossimo(FPosizione);
        if ETipo(Indice, tsPuntoEVirgola) then
          Emetti(Indice);
      end
      else
        CostruisciIstruzionePsql;
      if FPosizione = Salvata then
        Emetti(Indice);
    end;
    EmettiCommentiIniziali;
    Chiudi;
    Indice := Prossimo(FPosizione);
    if EParola(Indice, 'END') then
    begin
      AggiungiRigaForzata;
      Emetti(Indice);
    end;
    Exit;
  end;

  // dichiarazioni, poi il blocco BEGIN ... END
  while True do
  begin
    Indice := Prossimo(FPosizione);
    if (Indice >= FLimite) or EParola(Indice, 'BEGIN') or (FSimboli[Indice].Tipo = tsTerminatore) then
      Break;
    // corpo esterno senza BEGIN (EXTERNAL dopo AS): si chiude al terminatore
    if FSimboli[Indice].Tipo = tsPuntoEVirgola then
      Break;
    AggiungiRigaForzata;
    Salvata := FPosizione;
    CostruisciIstruzionePsql;
    if FPosizione = Salvata then
      Emetti(Indice);
  end;
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'BEGIN') then
  begin
    AggiungiRigaForzata;
    CostruisciBlocco;
  end;
end;

{ DDL e script }

procedure TFormattatore.CostruisciModulo;
var
  Indice: Integer;
begin
  while EParolaTra(Prossimo(FPosizione), ['CREATE', 'OR', 'ALTER', 'RECREATE', 'EXECUTE']) do
    Emetti(Prossimo(FPosizione));
  CostruisciRoutine;
  Indice := Prossimo(FPosizione);
  if (Indice < FLimite) and ((FSimboli[Indice].Tipo in [tsPuntoEVirgola, tsTerminatore]) or
    EOperatore(Indice, '^')) then
    FSpazioForzato[Indice] := -1;
end;

procedure TFormattatore.CostruisciVista;
var
  Indice: Integer;
  Fine: Integer;
begin
  while EParolaTra(Prossimo(FPosizione), ['CREATE', 'OR', 'ALTER', 'RECREATE', 'VIEW']) do
    Emetti(Prossimo(FPosizione));
  CostruisciNome;
  Indice := Prossimo(FPosizione);
  if ETipo(Indice, tsParentesiAperta) then
    CostruisciElencoVerticale(Indice, False);
  Indice := Prossimo(FPosizione);
  if not EParola(Indice, 'AS') then
    Exit;
  AggiungiRigaForzata;
  Emetti(Indice);
  AggiungiRigaForzata;
  CostruisciSelect(True, ['WITH']);
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'WITH') then
  begin
    AggiungiRigaForzata;
    Fine := TrovaFine(FPosizione, nil, False, -1);
    CostruisciEspressione(Fine, FPasso);
  end;
end;

procedure TFormattatore.CostruisciTabella;
var
  Indice: Integer;
  Fine: Integer;
begin
  Fine := TrovaFine(FPosizione, nil, False, -1);
  Indice := PrimaParentesi(FPosizione, Fine);
  if Indice < 0 then
  begin
    CostruisciEspressione(Fine, FPasso);
    Exit;
  end;
  // CREATE TABLE NOME [EXTERNAL FILE '...'] (colonne una per riga)
  while Prossimo(FPosizione) < Indice do
    Emetti(Prossimo(FPosizione));
  CostruisciElencoVerticale(Indice, True);
  Fine := TrovaFine(FPosizione, nil, False, -1);
  CostruisciEspressione(Fine, FPasso);
end;

procedure TFormattatore.CostruisciAlterTable;
var
  Indice: Integer;
  Fine: Integer;
begin
  Emetti(Prossimo(FPosizione));
  Indice := Prossimo(FPosizione);
  if EParola(Indice, 'TABLE') then
    Emetti(Indice);
  CostruisciNome;
  Fine := TrovaFine(FPosizione, nil, False, -1);
  if Prossimo(FPosizione) >= Fine then
    Exit;
  // azioni: sulla riga se ci stanno, altrimenti una per riga
  Apri(tnGruppo);
  Apri(tnRientro, FPasso);
  AggiungiRiga;
  CostruisciElementi(Fine);
  Chiudi;
  Chiudi;
end;

procedure TFormattatore.CostruisciIstruzione;
var
  Parole: array [0..5] of string;
  Indice: Integer;
  Numero: Integer;
  Primo: Integer;
  Oggetto: Integer;
  Fine: Integer;
  Prima: string;
begin
  Primo := Prossimo(FPosizione);
  if Primo >= FLimite then
    Exit;
  if FSimboli[Primo].Tipo = tsSetTerm then
  begin
    Emetti(Primo);
    Exit;
  end;
  Indice := Primo;
  for Numero := 0 to High(Parole) do
  begin
    if (Indice < FLimite) and (FSimboli[Indice].Tipo = tsParola) and FSimboli[Indice].ParolaChiave then
      Parole[Numero] := FSimboli[Indice].Maiuscolo
    else
      Parole[Numero] := '';
    Indice := Successivo(Indice);
  end;
  Prima := Parole[0];
  Oggetto := 0;
  if (Prima = 'CREATE') or (Prima = 'ALTER') or (Prima = 'RECREATE') then
  begin
    Oggetto := 1;
    if (Parole[1] = 'OR') and (Parole[2] = 'ALTER') then
      Oggetto := 3;
  end;

  if ((Oggetto > 0) and ((Parole[Oggetto] = 'PROCEDURE') or (Parole[Oggetto] = 'FUNCTION') or
    (Parole[Oggetto] = 'TRIGGER') or (Parole[Oggetto] = 'PACKAGE'))) or
    ((Prima = 'EXECUTE') and (Parole[1] = 'BLOCK')) then
    CostruisciModulo
  else if (Oggetto > 0) and (Parole[Oggetto] = 'VIEW') then
    CostruisciVista
  else if ((Prima = 'CREATE') or (Prima = 'RECREATE')) and ((Parole[1] = 'TABLE') or (Parole[1] = 'GLOBAL')) then
    CostruisciTabella
  else if (Prima = 'ALTER') and (Parole[1] = 'TABLE') then
    CostruisciAlterTable
  else if (Prima = 'SELECT') or (Prima = 'WITH') then
    CostruisciSelect(True, nil)
  else if Prima = 'INSERT' then
    CostruisciInsert
  else if (Prima = 'UPDATE') and (Parole[1] = 'OR') then
    CostruisciInsert
  else if Prima = 'UPDATE' then
    CostruisciUpdate
  else if Prima = 'DELETE' then
    CostruisciDelete
  else if Prima = 'MERGE' then
    CostruisciMerge
  else if (Prima = 'EXECUTE') and (Parole[1] = 'PROCEDURE') then
    CostruisciEseguiProcedura
  else if (Prima = 'CREATE') or (Prima = 'ALTER') or (Prima = 'RECREATE') or (Prima = 'DROP') or
    (Prima = 'GRANT') or (Prima = 'REVOKE') or (Prima = 'COMMENT') or (Prima = 'DECLARE') then
  begin
    Fine := TrovaFine(FPosizione, nil, False, -1);
    CostruisciEspressione(Fine, FPasso);
  end
  else if EFrammentoPsql(Primo) then
  begin
    // parte del corpo di una routine (per esempio la selezione nell'editor)
    while Prossimo(FPosizione) < FLimite do
    begin
      Indice := Prossimo(FPosizione);
      if FSimboli[Indice].Tipo = tsTerminatore then
        Break;
      AggiungiRigaForzata;
      Numero := FPosizione;
      if EParolaTra(Indice, ['PROCEDURE', 'FUNCTION']) then
        CostruisciRoutine
      else if EParola(Indice, 'ELSE') then
      begin
        Emetti(Indice);
        CostruisciSottoistruzione(True);
      end
      else
        CostruisciIstruzionePsql;
      Indice := Prossimo(FPosizione);
      if ETipo(Indice, tsPuntoEVirgola) then
        Emetti(Indice);
      if FPosizione = Numero then
        Emetti(Prossimo(FPosizione));
    end;
  end
  else
  begin
    // istruzione di script non riconosciuta (COMMIT, SET, INPUT...): com'era
{$IFDEF ZFB_SQLFORMATTER_DIAGNOSTICA}
    Inc(DiagnosticaNonRiconosciute);
{$ENDIF}
    EmettiCommentiIniziali;
    EmettiTestoOriginale(FPosizione, FLimite);
    Exit;
  end;

  // terminatore attaccato
  Indice := Prossimo(FPosizione);
  if (Indice < FLimite) and ((FSimboli[Indice].Tipo in [tsPuntoEVirgola, tsTerminatore]) or
    EOperatore(Indice, '^')) then
  begin
    FSpazioForzato[Indice] := -1;
    Emetti(Indice);
  end;
end;

function TFormattatore.FineIstruzione(Inizio: Integer): Integer;
var
  Indice: Integer;
  Primo: Integer;
  Altro: Integer;
  Profondita: Integer;
  Modulo: Boolean;
  BloccoVisto: Boolean;
  CorpoVisto: Boolean;
  Parentesi: Integer;
  Sottoroutine: Integer;
  SottoroutineInTestata: Boolean;
  Parola: string;
  Oggetto: Integer;

  function ParolaA(Posizione: Integer): string;
  begin
    if (Posizione < FNumeroSimboli) and (FSimboli[Posizione].Tipo = tsParola) and FSimboli[Posizione].ParolaChiave then
      Result := FSimboli[Posizione].Maiuscolo
    else
      Result := '';
  end;

  function Dopo(Posizione: Integer): Integer;
  begin
    Result := Posizione + 1;
    while (Result < FNumeroSimboli) and ECommento(Result) do
      Inc(Result);
  end;

  function ConCommentiFinali(Posizione: Integer): Integer;
  begin
    // i commenti sulla stessa riga dell'ultimo simbolo appartengono all'istruzione
    Result := Posizione;
    while (Result < FNumeroSimboli) and ECommento(Result) and not FSimboli[Result].ACapoPrima do
      Inc(Result);
  end;

begin
  Primo := Inizio;
  while (Primo < FNumeroSimboli) and ECommento(Primo) do
    Inc(Primo);
  if Primo >= FNumeroSimboli then
    Exit(FNumeroSimboli);
  if FSimboli[Primo].Tipo = tsSetTerm then
    Exit(ConCommentiFinali(Primo + 1));

  // moduli PSQL: finiscono con l'END che chiude il primo BEGIN
  Modulo := False;
  Parola := ParolaA(Primo);
  if (Parola = 'CREATE') or (Parola = 'ALTER') or (Parola = 'RECREATE') then
  begin
    Oggetto := Dopo(Primo);
    if ParolaA(Oggetto) = 'OR' then
      Oggetto := Dopo(Dopo(Oggetto));
    Parola := ParolaA(Oggetto);
    Modulo := (Parola = 'PROCEDURE') or (Parola = 'FUNCTION') or (Parola = 'TRIGGER') or (Parola = 'PACKAGE');
  end
  else if Parola = 'EXECUTE' then
    Modulo := ParolaA(Dopo(Primo)) = 'BLOCK';

  if EFrammentoPsql(Primo) then
  begin
    // frammento di corpo: fino al terminatore cambiato con SET TERM o alla fine
    for Indice := Primo to FNumeroSimboli - 1 do
      if FSimboli[Indice].Tipo = tsSetTerm then
        Exit(Indice)
      else if FSimboli[Indice].Tipo = tsTerminatore then
        Exit(ConCommentiFinali(Indice + 1));
    Exit(FNumeroSimboli);
  end;

  Profondita := 0;
  Parentesi := 0;
  Sottoroutine := 0;
  SottoroutineInTestata := False;
  BloccoVisto := False;
  CorpoVisto := False;
  Indice := Primo;
  while Indice < FNumeroSimboli do
  begin
    if ECommento(Indice) then
    begin
      Inc(Indice);
      Continue;
    end;
    if FSimboli[Indice].Tipo in [tsTerminatore, tsSetTerm] then
    begin
      if FSimboli[Indice].Tipo = tsSetTerm then
        Exit(Indice);
      Exit(ConCommentiFinali(Indice + 1));
    end;
    // in un modulo, dopo AS i punti e virgola delle dichiarazioni e del corpo
    // non chiudono l'istruzione
    if FSimboli[Indice].ChiudeIstruzione and (not Modulo or ((Profondita = 0) and not CorpoVisto)) then
      Exit(ConCommentiFinali(Indice + 1));
    // dichiarazione anticipata di una sottoroutine: finisce al punto e virgola
    if SottoroutineInTestata and (FSimboli[Indice].Tipo = tsPuntoEVirgola) and (Parentesi = 0) and
      (Profondita = 0) then
    begin
      SottoroutineInTestata := False;
      if Sottoroutine > 0 then
        Dec(Sottoroutine);
    end;
    if FSimboli[Indice].Tipo = tsParentesiAperta then
      Inc(Parentesi)
    else if (FSimboli[Indice].Tipo = tsParentesiChiusa) and (Parentesi > 0) then
      Dec(Parentesi);
    if Modulo and (FSimboli[Indice].Tipo = tsParola) and FSimboli[Indice].ParolaChiave then
    begin
      Parola := FSimboli[Indice].Maiuscolo;
      if (Parola = 'AS') and (Parentesi = 0) and (Profondita = 0) then
      begin
        CorpoVisto := True;
        SottoroutineInTestata := False;
      end
      else if (Parola = 'DECLARE') and (Profondita = 0) and
        ((ParolaA(Dopo(Indice)) = 'PROCEDURE') or (ParolaA(Dopo(Indice)) = 'FUNCTION')) then
      begin
        // sottoroutine locale: il suo END non chiude il modulo
        Inc(Sottoroutine);
        SottoroutineInTestata := True;
      end
      else if (Parola = 'BEGIN') or (Parola = 'CASE') then
      begin
        Inc(Profondita);
        if Parola = 'BEGIN' then
          BloccoVisto := True;
      end
      else if Parola = 'END' then
      begin
        if Profondita > 0 then
          Dec(Profondita);
        if (Profondita = 0) and (Sottoroutine > 0) then
          Dec(Sottoroutine)
        else if (Profondita = 0) and BloccoVisto then
        begin
          Altro := Dopo(Indice);
          if (Altro < FNumeroSimboli) and (FSimboli[Altro].ChiudeIstruzione or
            (FSimboli[Altro].Tipo = tsTerminatore) or
            ((FSimboli[Altro].Tipo = tsOperatore) and (FSimboli[Altro].Testo = '^'))) and
            (FSimboli[Altro].Tipo <> tsSetTerm) then
            Exit(ConCommentiFinali(Altro + 1));
          Exit(ConCommentiFinali(Indice + 1));
        end;
      end;
    end;
    Inc(Indice);
  end;
  Result := FNumeroSimboli;
end;

procedure TFormattatore.FormattaIstruzione(Inizio, Fine: Integer);
var
  Contenitore: TNodo;
begin
  Contenitore := NuovoNodo(tnSequenza);
  FRadice.Figli.Add(Contenitore);
  FPila.Add(Contenitore);
  FLimite := Fine;
  FPosizione := Inizio;
  try
    AggiungiRigaForzata;
    CostruisciIstruzione;
    // quello che resta dell'istruzione, se la struttura non l'ha preso
    CostruisciAtomi(FLimite);
    EmettiFinoA(FLimite - 1);
  except
    // l'istruzione esce com'era
{$IFDEF ZFB_SQLFORMATTER_DIAGNOSTICA}
    Inc(DiagnosticaErrori);
{$ENDIF}
    FPila.Count := 1;
    FRadice.Figli.Remove(Contenitore);
    Contenitore := NuovoNodo(tnSequenza);
    FRadice.Figli.Add(Contenitore);
    FPila.Add(Contenitore);
    FLimite := Fine;
    AggiungiRigaForzata;
    while (Inizio < Fine) and ECommento(Inizio) do
    begin
      FPosizione := Inizio;
      EmettiUno;
      Inizio := FPosizione;
    end;
    EmettiTestoOriginale(Inizio, Fine);
  end;
  FPila.Count := 1;
  FPosizione := Fine;
end;

function TFormattatore.Esegui: string;
var
  Inizio: Integer;
  Fine: Integer;
  Resa: TResa;
  Ultimo: Char;
begin
  FRadice := NuovoNodo(tnSequenza);
  FPila.Add(FRadice);
  Inizio := 0;
  while Inizio < FNumeroSimboli do
  begin
    FLimite := FNumeroSimboli;
    Fine := FineIstruzione(Inizio);
    if Fine <= Inizio then
      Fine := Inizio + 1;
    FormattaIstruzione(Inizio, Fine);
    Inizio := Fine;
  end;
  Resa := TResa.Create;
  try
    Result := Resa.Esegui(FRadice);
  finally
    Resa.Free;
  end;
  if FTesto <> '' then
  begin
    Ultimo := FTesto[Length(FTesto)];
    if ((Ultimo = #13) or (Ultimo = #10)) and (Result <> '') then
      Result := Result + ACapoWindows;
  end;
end;

{ Funzioni pubbliche }

function FormatSql(const Sql: string; IndentSize: Integer; UppercaseKeywords: Boolean): string;
var
  Formattatore: TFormattatore;
begin
  if Trim(Sql) = '' then
    Exit(Sql);
  if IndentSize < 0 then
    IndentSize := 0;
  if IndentSize > 8 then
    IndentSize := 8;
  try
    Formattatore := TFormattatore.Create(Sql, IndentSize, UppercaseKeywords);
    try
      Result := Formattatore.Esegui;
    finally
      Formattatore.Free;
    end;
  except
    // al peggio il testo resta com'era
{$IFDEF ZFB_SQLFORMATTER_DIAGNOSTICA}
    Inc(DiagnosticaErrori);
{$ENDIF}
    Result := Sql;
  end;
end;

{$IFNDEF ZFB_SQLFORMATTER_SENZA_SYNEDIT}

function ESpazioOACapo(Carattere: Char): Boolean; inline;
begin
  Result := (Carattere <= ' ') or (Carattere = #$FEFF);
end;

function IndiceDaCoordinata(const Testo: string; Riga, Colonna: Integer): Integer;
var
  Indice: Integer;
  RigaCorrente: Integer;
begin
  // Riga e Colonna da 1, relative all'inizio di Testo
  Indice := 1;
  RigaCorrente := 1;
  while (RigaCorrente < Riga) and (Indice <= Length(Testo)) do
  begin
    if Testo[Indice] = #13 then
    begin
      if (Indice < Length(Testo)) and (Testo[Indice + 1] = #10) then
        Inc(Indice);
      Inc(RigaCorrente);
    end
    else if Testo[Indice] = #10 then
      Inc(RigaCorrente);
    Inc(Indice);
  end;
  Result := Indice + Colonna - 1;
  if Result > Length(Testo) + 1 then
    Result := Length(Testo) + 1;
end;

function ContaSignificativi(const Testo: string; Fino: Integer): Integer;
var
  Indice: Integer;
begin
  Result := 0;
  for Indice := 1 to Fino - 1 do
    if (Indice <= Length(Testo)) and not ESpazioOACapo(Testo[Indice]) then
      Inc(Result);
end;

function CoordinataDaConteggio(const Testo: string; Conteggio: Integer): TBufferCoord;
var
  Indice: Integer;
  Visti: Integer;
  Riga: Integer;
  InizioRiga: Integer;
begin
  // posizione davanti al carattere significativo numero Conteggio + 1
  Riga := 1;
  InizioRiga := 1;
  Visti := 0;
  Indice := 1;
  while Indice <= Length(Testo) do
  begin
    if Testo[Indice] = #13 then
    begin
      if (Indice < Length(Testo)) and (Testo[Indice + 1] = #10) then
        Inc(Indice);
      Inc(Riga);
      InizioRiga := Indice + 1;
    end
    else if Testo[Indice] = #10 then
    begin
      Inc(Riga);
      InizioRiga := Indice + 1;
    end
    else if not ESpazioOACapo(Testo[Indice]) then
    begin
      if Visti = Conteggio then
        Break;
      Inc(Visti);
    end;
    Inc(Indice);
  end;
  Result := BufferCoord(Indice - InizioRiga + 1, Riga);
end;

function ContaRighe(const Testo: string): Integer;
var
  Indice: Integer;
begin
  Result := 1;
  Indice := 1;
  while Indice <= Length(Testo) do
  begin
    if Testo[Indice] = #13 then
    begin
      if (Indice < Length(Testo)) and (Testo[Indice + 1] = #10) then
        Inc(Indice);
      Inc(Result);
    end
    else if Testo[Indice] = #10 then
      Inc(Result);
    Inc(Indice);
  end;
end;

procedure FormatSqlEditor(Editor: TCustomSynEdit);
var
  Inizio: TBufferCoord;
  Fine: TBufferCoord;
  Cursore: TBufferCoord;
  NuovoCursore: TBufferCoord;
  RigaInAlto: Integer;
  Originale: string;
  Formattato: string;
  Conteggio: Integer;
begin
  if (Editor = nil) or Editor.ReadOnly or (Editor.Lines.CountNative = 0) then
    Exit;
  Cursore := Editor.CaretXY;
  RigaInAlto := Editor.TopLine;
  if Editor.SelAvail then
  begin
    // selezione estesa a righe intere
    Inizio := Editor.BlockBegin;
    Fine := Editor.BlockEnd;
    Inizio.Char := 1;
    if (Fine.Char = 1) and (Fine.Line > Inizio.Line) then
      Dec(Fine.Line);
  end
  else
  begin
    Inizio := BufferCoord(1, 1);
    Fine := BufferCoord(1, Editor.Lines.CountNative);
  end;
  if Fine.Line > Editor.Lines.CountNative then
    Fine.Line := Editor.Lines.CountNative;
  Fine.Char := Length(Editor.Lines[Fine.Line - 1]) + 1;

  Originale := Editor.SelectionText(Inizio, Fine);
  Formattato := FormatSql(Originale);
  if Formattato = Originale then
    Exit;

  // il cursore resta davanti allo stesso carattere significativo
  if Cursore < Inizio then
    NuovoCursore := Cursore
  else if Cursore > Fine then
    NuovoCursore := BufferCoord(Cursore.Char, Cursore.Line + ContaRighe(Formattato) - ContaRighe(Originale))
  else
  begin
    Conteggio := ContaSignificativi(Originale,
      IndiceDaCoordinata(Originale, Cursore.Line - Inizio.Line + 1, Cursore.Char));
    NuovoCursore := CoordinataDaConteggio(Formattato, Conteggio);
    NuovoCursore.Line := NuovoCursore.Line + Inizio.Line - 1;
  end;

  Editor.BeginUndoBlock;
  try
    Editor.SetSelectionText(Formattato, Inizio, Fine);
    if NuovoCursore.Line > Editor.Lines.CountNative then
      NuovoCursore.Line := Editor.Lines.CountNative;
    if NuovoCursore.Line < 1 then
      NuovoCursore.Line := 1;
    if NuovoCursore.Char < 1 then
      NuovoCursore.Char := 1;
    Editor.CaretXY := NuovoCursore;
    Editor.TopLine := RigaInAlto;
  finally
    Editor.EndUndoBlock;
  end;
end;

{$ENDIF}

initialization
  ParoleChiave := TDictionary<string, Boolean>.Create;
  RiempiDizionario(ParoleChiave, TestoParoleChiave);
  ParoleSpazioParentesi := TDictionary<string, Boolean>.Create;
  RiempiDizionario(ParoleSpazioParentesi, TestoParoleSpazioParentesi);
  ParoleValore := TDictionary<string, Boolean>.Create;
  RiempiDizionario(ParoleValore, TestoParoleValore);

finalization
  ParoleValore.Free;
  ParoleSpazioParentesi.Free;
  ParoleChiave.Free;

end.
