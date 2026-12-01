-- ---------------------------------------------------------------------------
-- Package META 3.2.0
--
-- Package dei metadati letto da zMetadata.Loader (Gesty, WT, zFbExpert e gli
-- strumenti della libreria zPack\zFirebird).
--
-- 3.2.0 (2026-11-27): stessa uscita della 3.1.0 (parametri, colonne, righe e
-- loro ordine), letta piu' in fretta sui database grandi come WT:
-- * il filtro sui nomi (prima la funzione privata FILTER_OK, chiamata due volte
--   per ogni riga letta) sta in linea nelle WHERE;
-- * REQUIRED_BY_TABLE di FUNCTIONS legge una volta sola le dipendenze dei campi
--   calcolati, invece di cercarle funzione per funzione;
-- * TABLE_FIELDS e VIEW_FIELDS scorrono le tabelle (o le viste) in ordine di
--   nome e leggono i campi di una alla volta, invece di ordinare in un colpo
--   solo tutti i campi del database.
--
-- 3.1.0 (2026-11-26): routine nuova DEPENDENCIES in coda, per il confronto
-- delle strutture di zFbExpert (disattivazione e ripristino degli oggetti che
-- dipendono da quelli da modificare). Le routine della 3.0.0 non cambiano.
--
-- 3.0.0, rispetto alla 2.0.0/2.0.1:
-- * VIEW_FIELDS con una vista indicata legge solo le dipendenze di quella
--   vista, e senza vista legge RDB$DEPENDENCIES una volta sola invece che due
--   volte per campo;
-- * routine nuove in coda: VERSION, OBJECT_SOURCE, SEQUENCE_DETAILS, EXCEPTIONS,
--   ROLES, OBJECT_PRIVILEGES, CHARACTER_SETS, COLLATIONS, ROUTINE_DETAILS.
-- Le routine esistenti non cambiano ne' parametri ne' colonne, e tutte usano i
-- domini di Gesty e WT (FB_IDENTIFIER, STR_*, MEMO, SMALL, TRUE_FALSE, INTERO,
-- INT64).
--
-- Il primo blocco crea i domini che mancano, con la definizione che hanno in
-- Gesty e WT: su quei database non fa niente, su un database nuovo (installazione
-- da zFbExpert) li prepara prima del package.
-- Richiede Firebird 4 o successivo (RDB$SQL_SECURITY in ROUTINE_DETAILS).
--
-- CREATE OR ALTER sull'intestazione conserva i permessi gia' concessi sul package.
-- ---------------------------------------------------------------------------

SET TERM ^ ;

-- Domini usati dal package. Firebird 5 non ha CREATE DOMAIN IF NOT EXISTS: si
-- controlla RDB$FIELDS e si crea con EXECUTE STATEMENT solo quello che manca.
-- Il blocco non puo' usare i domini che crea: le sue variabili non ne ha.
EXECUTE BLOCK
AS
BEGIN
  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'FB_IDENTIFIER')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN FB_IDENTIFIER AS VARCHAR(63) CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'STR_20')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN STR_20 AS VARCHAR(20) CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'STR_50')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN STR_50 AS VARCHAR(50) CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'STR_150')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN STR_150 AS VARCHAR(150) CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'STR_255')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN STR_255 AS VARCHAR(255) CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'STR_1000')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN STR_1000 AS VARCHAR(1000) CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'STR_4000')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN STR_4000 AS VARCHAR(4000) CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'MEMO')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN MEMO AS BLOB SUB_TYPE TEXT SEGMENT SIZE 50 CHARACTER SET UTF8';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'SMALL')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN SMALL AS SMALLINT';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'INTERO')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN INTERO AS BIGINT';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'INT64')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN INT64 AS BIGINT';

  IF (NOT EXISTS(SELECT 1 FROM RDB$FIELDS WHERE RDB$FIELDS.RDB$FIELD_NAME = 'TRUE_FALSE')) THEN
    EXECUTE STATEMENT 'CREATE DOMAIN TRUE_FALSE AS BOOLEAN';
END^

CREATE OR ALTER PACKAGE META
AS
BEGIN
  --------------------------------------------------------------
  --
  -- @package     Gesty.META
  -- @author      Luca Zebro
  -- @version     3.2.0
  --
  --------------------------------------------------------------

  PROCEDURE DOMAINS
  RETURNS (
      DOMAIN_NAME          FB_IDENTIFIER,
      DOMAIN_DESCRIPTION   STR_4000,
      DOMAIN_REQUIRED      SMALL,
      DOMAIN_SQL_DATA_TYPE STR_255,
      DOMAIN_TYPE          SMALL,
      DOMAIN_SUB_TYPE      SMALL,
      DOMAIN_LENGTH        SMALL,
      CHECK_CONSTRAINT     STR_4000,
      DEFAULT_VALUE        STR_4000,
      CHARACTER_SET_ID     SMALL,
      CHARACTER_SET_NAME   FB_IDENTIFIER,
      COLLATION_ID         SMALL,
      COLLATION_NAME       FB_IDENTIFIER);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE SEQUENCES
  RETURNS (
      GENERATOR_NAME FB_IDENTIFIER);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE PACKAGES
  RETURNS (
      PACKAGE_NAME        FB_IDENTIFIER,
      PACKAGE_HEADER      MEMO,
      PACKAGE_BODY        MEMO,
      PACKAGE_DESCRIPTION MEMO);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE FUNCTIONS (
      LOAD_SOURCE TRUE_FALSE = FALSE)
  RETURNS (
      FUNCTION_NAME         FB_IDENTIFIER,
      PACKAGE_NAME          FB_IDENTIFIER,
      DESCRIPTION           STR_4000,
      FUNCTION_SOURCE       MEMO,
      RETURN_SQL_DATA_TYPE  STR_255,
      RETURN_DOMAIN         FB_IDENTIFIER,
      RETURN_MECHANISM      INTERO,
      RETURN_TYPE_OF_COLUMN STR_150,
      RETURN_TYPE           SMALL,
      RETURN_SUB_TYPE       SMALL,
      RETURN_LENGTH         SMALL,
      REQUIRED_BY_TABLE     TRUE_FALSE);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE FUNCTION_PARAMS (
      PARAM_PACKAGE_NAME  FB_IDENTIFIER = NULL,
      PARAM_FUNCTION_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      FUNCTION_NAME        FB_IDENTIFIER,
      PACKAGE_NAME         FB_IDENTIFIER,
      ARGUMENT_NAME        FB_IDENTIFIER,
      DESCRIPTION          STR_4000,
      PARAM_SQL_DATA_TYPE  STR_255,
      PARAM_DOMAIN         FB_IDENTIFIER,
      PARAM_MECHANISM      INTERO,
      PARAM_TYPE_OF_COLUMN STR_150,
      PARAM_TYPE           SMALL,
      PARAM_SUB_TYPE       SMALL,
      PARAM_LENGTH         SMALL,
      PARAM_POSITION       SMALL,
      DEFAULT_SOURCE       STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLES
  RETURNS (
      TABLE_NAME        FB_IDENTIFIER,
      TABLE_DESCRIPTION STR_4000,
      TABLE_TYPE        SMALL,
      IDENTITY_FIELD    STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_FIELDS (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      TABLE_NAME              FB_IDENTIFIER,
      FIELD_NAME              FB_IDENTIFIER,
      DOMAIN_NAME             FB_IDENTIFIER,
      FIELD_NOT_NULL          SMALL,
      DOMAIN_NOT_NULL         SMALL,
      FIELD_DEFAULT           STR_4000,
      DOMAIN_DEFAULT          STR_4000,
      DOMAIN_TYPE             SMALL,
      DOMAIN_CHARACTER_LENGTH SMALL,
      DOMAIN_LENGTH           SMALL,
      DOMAIN_PRECISION        SMALL,
      DOMAIN_SCALE            SMALL,
      DOMAIN_SUB_TYPE         SMALL,
      DOMAIN_SEGMENT_LENGTH   SMALL,
      DOMAIN_SOURCE           STR_4000,
      FIELD_SQL_DATA_TYPE     STR_255,
      FIELD_IDENTITY_TYPE     SMALL,
      FIELD_POSITION          SMALL,
      FIELD_IS_CALCULATED     TRUE_FALSE,
      FIELD_DESCRIPTION       STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_PRIMARY_KEYS (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      TABLE_NAME       FB_IDENTIFIER,
      PRIMARY_KEY_NAME FB_IDENTIFIER,
      FIELD_NAME       FB_IDENTIFIER,
      FIELD_POSITION   INTERO);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_FOREIGN_KEYS (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      FK_NAME            FB_IDENTIFIER,
      TABLE_NAME         FB_IDENTIFIER,
      FIELD_NAME         FB_IDENTIFIER,
      FK_FIELD_NAME      FB_IDENTIFIER,
      FK_TABLE_NAME      FB_IDENTIFIER,
      FK_CONSTRAINT_TYPE FB_IDENTIFIER,
      FK_CONSTRAINT_NAME FB_IDENTIFIER,
      UPD_RULE           FB_IDENTIFIER,
      DEL_RULE           FB_IDENTIFIER);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_UNIQUES (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      CONSTRAINT_NAME FB_IDENTIFIER,
      RELATION_NAME   FB_IDENTIFIER,
      INDEX_NAME      FB_IDENTIFIER,
      FIELD_NAME      FB_IDENTIFIER,
      FIELD_POSITION  SMALL);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_CHECKS (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      CONSTRAINT_NAME FB_IDENTIFIER,
      RELATION_NAME   FB_IDENTIFIER,
      TRIGGER_SOURCE  STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_INDEXES (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      RELATION_NAME     FB_IDENTIFIER,
      INDEX_NAME        FB_IDENTIFIER,
      DESCRIPTION       MEMO,
      UNIQUE_FLAG       INTERO,
      INDEX_INACTIVE    INTERO,
      INDEX_TYPE        INTERO,
      EXPRESSION_SOURCE MEMO,
      FIELD_NAME        FB_IDENTIFIER,
      FIELD_POSITION    SMALL);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_DEPENDENCIES (
      PARAM_TABLE_NAME FB_IDENTIFIER = '')
  RETURNS (
      TABLE_NAME        FB_IDENTIFIER,
      CONSTRAINT_TYPE   STR_20,
      CONSTRAINT_NAME   FB_IDENTIFIER,
      DEPENDENT_TABLE   FB_IDENTIFIER,
      DEPENDENT_FK_NAME FB_IDENTIFIER);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TRIGGERS (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL,
      LOAD_SOURCE      TRUE_FALSE = FALSE)
  RETURNS (
      TRIGGER_NAME     FB_IDENTIFIER,
      RELATION_NAME    FB_IDENTIFIER,
      DESCRIPTION      STR_4000,
      TRIGGER_SOURCE   MEMO,
      TRIGGER_SEQUENCE SMALL,
      TRIGGER_INACTIVE SMALL,
      TRIGGER_TYPE     INT64,
      BEFORE_INSERT    TRUE_FALSE,
      BEFORE_UPDATE    TRUE_FALSE,
      BEFORE_DELETE    TRUE_FALSE,
      AFTER_INSERT     TRUE_FALSE,
      AFTER_UPDATE     TRUE_FALSE,
      AFTER_DELETE     TRUE_FALSE);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE VIEWS (
      LOAD_SOURCE TRUE_FALSE = FALSE)
  RETURNS (
      VIEW_NAME        FB_IDENTIFIER,
      VIEW_DESCRIPTION STR_4000,
      VIEW_SOURCE      MEMO,
      TRIGGER_INS      TRUE_FALSE,
      TRIGGER_UPD      TRUE_FALSE,
      TRIGGER_DEL      TRUE_FALSE,
      CREATION_ORDER   INTERO);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE VIEW_FIELDS (
      PARAM_VIEW_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      VIEW_NAME               FB_IDENTIFIER,
      FIELD_NAME              FB_IDENTIFIER,
      DOMAIN_NAME             FB_IDENTIFIER,
      SRC_RELATION_NAME       FB_IDENTIFIER,
      SRC_RELATION_FIELD      FB_IDENTIFIER,
      FIELD_NOT_NULL          SMALL,
      DOMAIN_NOT_NULL         SMALL,
      FIELD_DEFAULT           STR_4000,
      FIELD_LENGTH            SMALL,
      DOMAIN_DEFAULT          STR_4000,
      DOMAIN_TYPE             SMALL,
      DOMAIN_CHARACTER_LENGTH SMALL,
      DOMAIN_LENGTH           SMALL,
      DOMAIN_PRECISION        SMALL,
      DOMAIN_SCALE            SMALL,
      DOMAIN_SUB_TYPE         SMALL,
      DOMAIN_SEGMENT_LENGTH   SMALL,
      DOMAIN_SOURCE           STR_4000,
      FIELD_SQL_DATA_TYPE     STR_255,
      FIELD_POSITION          SMALL,
      FIELD_DESCRIPTION       STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE PROCEDURES (
      LOAD_SOURCE TRUE_FALSE = FALSE)
  RETURNS (
      PROCEDURE_NAME        FB_IDENTIFIER,
      PACKAGE_NAME          FB_IDENTIFIER,
      PROCEDURE_DESCRIPTION STR_4000,
      PROCEDURE_SOURCE      MEMO,
      PROCEDURE_TYPE        SMALL);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE PROCEDURE_PARAMS (
      PARAM_PACKAGE_NAME   FB_IDENTIFIER = NULL,
      PARAM_PROCEDURE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      PROCEDURE_NAME          FB_IDENTIFIER,
      PACKAGE_NAME            FB_IDENTIFIER,
      PARAM_NAME              FB_IDENTIFIER,
      PARAM_TYPE              SMALL,
      DOMAIN_NAME             FB_IDENTIFIER,
      MECHANISM               INTERO,
      TYPE_OF_COLUMN          STR_150,
      FIELD_DEFAULT           STR_4000,
      FIELD_LENGTH            SMALL,
      PARAM_SQL_DATA_TYPE     STR_255,
      DOMAIN_TYPE             SMALL,
      DOMAIN_SUB_TYPE         SMALL,
      DOMAIN_LENGTH           SMALL,
      DOMAIN_SCALE            SMALL,
      DOMAIN_PRECISION        SMALL,
      DOMAIN_SEGMENT_LENGTH   SMALL,
      PARAMETER_NUMBER        SMALL,
      DOMAIN_CHARACTER_LENGTH SMALL,
      PARAM_POSITION          SMALL,
      PARAM_DESCRIPTION       STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE AUTO_INCS
  RETURNS (
      TABLE_NAME    FB_IDENTIFIER,
      FIELD_NAME    FB_IDENTIFIER,
      SEQUENCE_NAME FB_IDENTIFIER,
      TRIGGER_NAME  FB_IDENTIFIER,
      TRIGGER_TYPE  STR_50);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE OBJECTS_HIERARCHY (
      PARAM_TABLE_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      LEVEL FB_IDENTIFIER,
      TABLE_MASTER  FB_IDENTIFIER,
      TABLE_NAME    FB_IDENTIFIER,
      FK_NAME       FB_IDENTIFIER,
      PATH          STR_1000);

------------------------------------------------------------------------------------------------------------------------

  -- 3.0.0 (2026-11-13): routine nuove, in coda. Le routine della 2.0.0 non cambiano
  -- ne' parametri ne' colonne.
  ------------------------------------------------------------------------------------------------------------------------

  -- Versione del package installata. zFb.MetaPackage la confronta con quella attesa
  -- dalla libreria per decidere se proporre l'aggiornamento.
  FUNCTION VERSION
  RETURNS STR_20;

------------------------------------------------------------------------------------------------------------------------

  -- Testo di un solo oggetto, letto quando serve (editor, confronto, generatori)
  -- invece che per tutti all'apertura del database. PARAM_OBJECT_TYPE: PROCEDURE,
  -- FUNCTION, VIEW, TRIGGER, PACKAGE_HEADER, PACKAGE_BODY.
  PROCEDURE OBJECT_SOURCE (
      PARAM_OBJECT_TYPE  STR_20,
      PARAM_PACKAGE_NAME FB_IDENTIFIER,
      PARAM_OBJECT_NAME  FB_IDENTIFIER)
  RETURNS (
      OBJECT_SOURCE MEMO);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE SEQUENCE_DETAILS
  RETURNS (
      GENERATOR_NAME  FB_IDENTIFIER,
      INITIAL_VALUE   INTERO,
      INCREMENT_VALUE INTERO,
      DESCRIPTION     STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE EXCEPTIONS
  RETURNS (
      EXCEPTION_NAME    FB_IDENTIFIER,
      EXCEPTION_NUMBER  INTERO,
      EXCEPTION_MESSAGE STR_4000,
      DESCRIPTION       STR_4000);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE ROLES
  RETURNS (
      ROLE_NAME   FB_IDENTIFIER,
      OWNER_NAME  FB_IDENTIFIER,
      DESCRIPTION STR_4000);

------------------------------------------------------------------------------------------------------------------------

  -- Permessi concessi su un oggetto (o su tutti con PARAM_OBJECT_NAME vuoto).
  -- PRIVILEGE: S, I, U, D, R, X, G, A, M come in RDB$USER_PRIVILEGES.
  PROCEDURE OBJECT_PRIVILEGES (
      PARAM_OBJECT_NAME FB_IDENTIFIER = NULL)
  RETURNS (
      OBJECT_NAME  FB_IDENTIFIER,
      OBJECT_TYPE  SMALL,
      FIELD_NAME   FB_IDENTIFIER,
      USER_NAME    FB_IDENTIFIER,
      USER_TYPE    SMALL,
      GRANTOR      FB_IDENTIFIER,
      PRIVILEGE    STR_20,
      GRANT_OPTION SMALL);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE CHARACTER_SETS
  RETURNS (
      CHARACTER_SET_ID     SMALL,
      CHARACTER_SET_NAME   FB_IDENTIFIER,
      DEFAULT_COLLATE_NAME FB_IDENTIFIER,
      BYTES_PER_CHARACTER  SMALL,
      SYSTEM_FLAG          SMALL);

------------------------------------------------------------------------------------------------------------------------

  PROCEDURE COLLATIONS
  RETURNS (
      COLLATION_ID         SMALL,
      COLLATION_NAME       FB_IDENTIFIER,
      CHARACTER_SET_ID     SMALL,
      CHARACTER_SET_NAME   FB_IDENTIFIER,
      BASE_COLLATION_NAME  FB_IDENTIFIER,
      SPECIFIC_ATTRIBUTES  MEMO,
      COLLATION_ATTRIBUTES SMALL,
      SYSTEM_FLAG          SMALL);

------------------------------------------------------------------------------------------------------------------------

  -- Dettagli di procedure e funzioni che le routine 2.0.0 non danno: motore e punto
  -- di ingresso delle routine esterne (UDR), SQL SECURITY, DETERMINISTIC (DETERMINISTIC_FLAG).
  -- ROUTINE_TYPE: PROCEDURE o FUNCTION. SQL_SECURITY: TRUE = DEFINER, FALSE = INVOKER,
  -- NULL = predefinita del database.
  PROCEDURE ROUTINE_DETAILS
  RETURNS (
      ROUTINE_TYPE  STR_20,
      PACKAGE_NAME  FB_IDENTIFIER,
      ROUTINE_NAME  FB_IDENTIFIER,
      ENGINE_NAME   FB_IDENTIFIER,
      ENTRY_POINT   STR_255,
      SQL_SECURITY  TRUE_FALSE,
      DETERMINISTIC_FLAG TRUE_FALSE);

------------------------------------------------------------------------------------------------------------------------

  -- 3.1.0 (2026-11-26): routine nuova, in coda. Le routine della 3.0.0 non cambiano.
  ------------------------------------------------------------------------------------------------------------------------

  -- Dipendenze fra oggetti (RDB$DEPENDENCIES) senza gli oggetti di sistema. Tipi di
  -- Firebird: 0 tabella, 1 vista, 2 trigger, 3 campo calcolato, 5 procedura, 6 indice
  -- su espressione, 7 eccezione, 9 dominio, 10 indice, 14 generatore, 15 funzione,
  -- 17 collazione, 18 intestazione di package, 19 corpo di package.
  -- Per un campo calcolato (DEPENDENT_TYPE 3) DEPENDENT_NAME e' la tabella e
  -- DEPENDENT_FIELD_NAME la colonna, al posto del dominio interno RDB$nnn.
  -- FIELD_NAME: colonna o parametro usato; PACKAGE_NAME: package della routine usata.
  PROCEDURE DEPENDENCIES
  RETURNS (
      DEPENDENT_NAME       FB_IDENTIFIER,
      DEPENDENT_TYPE       SMALL,
      DEPENDENT_FIELD_NAME FB_IDENTIFIER,
      DEPENDED_ON_NAME     FB_IDENTIFIER,
      DEPENDED_ON_TYPE     SMALL,
      FIELD_NAME           FB_IDENTIFIER,
      PACKAGE_NAME         FB_IDENTIFIER);

------------------------------------------------------------------------------------------------------------------------
END^

RECREATE PACKAGE BODY META
AS
BEGIN
  -- 3.2.0 (2026-11-27): stessa uscita, letture piu' veloci (filtro sui nomi in linea, FUNCTIONS,
  -- TABLE_FIELDS e VIEW_FIELDS).
  -- 3.1.0 (2026-11-26): routine nuova DEPENDENCIES in coda.
  -- 3.0.0 (2026-11-13): routine nuove in coda e VIEW_FIELDS filtrata sulla vista richiesta.
  -- 2.0.1 (2026-09-28): parentesi nei filtri di FUNCTION_PARAMS e PROCEDURE_PARAMS, lunghezza di CHAR e
  -- VARCHAR da RDB$CHARACTER_LENGTH, tipi DECFLOAT e con fuso orario. L'intestazione resta la 2.0.0.
  ------------------------------------------------------------------------------------------------------------------------

  -- ZC 27.11.2026: tolta la funzione privata FILTER_OK. Le routine la chiamavano nella
  -- WHERE una o due volte per ogni riga letta (130.000 chiamate su WT, 1,9 s dei 5,0 s
  -- dell'apertura). Ora ogni WHERE contiene la stessa regola in linea:
  --   (NOME IS NULL OR (NOME NOT CONTAINING '$' AND CAST(NOME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
  -- Un nome vuoto o di soli spazi passava e passa ancora (non contiene '$' e non comincia
  -- con 'AAA_'). Il CAST al dominio serve a confrontare con la collazione di FB_IDENTIFIER,
  -- come faceva il parametro della funzione: in WT e' UNICODE_CI_AI, e 'aaa_' resta escluso.

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE DOMAINS
  RETURNS (
      DOMAIN_NAME          FB_IDENTIFIER,
      DOMAIN_DESCRIPTION   STR_4000,
      DOMAIN_REQUIRED      SMALL,
      DOMAIN_SQL_DATA_TYPE STR_255,
      DOMAIN_TYPE          SMALL,
      DOMAIN_SUB_TYPE      SMALL,
      DOMAIN_LENGTH        SMALL,
      CHECK_CONSTRAINT     STR_4000,
      DEFAULT_VALUE        STR_4000,
      CHARACTER_SET_ID     SMALL,
      CHARACTER_SET_NAME   FB_IDENTIFIER,
      COLLATION_ID         SMALL,
      COLLATION_NAME       FB_IDENTIFIER)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$FIELDS.RDB$FIELD_NAME) DOMAIN_NAME,
          SUBSTRING(RDB$FIELDS.RDB$DESCRIPTION FROM 1 FOR 4000) DOMAIN_DESCRIPTION,
          RDB$FIELDS.RDB$NULL_FLAG,
          CASE RDB$FIELDS.RDB$FIELD_TYPE
            WHEN 007 THEN 'SMALLINT'
            WHEN 008 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'INTEGER', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 010 THEN 'FLOAT'
            WHEN 012 THEN 'DATE'
            WHEN 013 THEN 'TIME'
            WHEN 014 THEN 'CHAR(' ||(RDB$FIELDS.RDB$CHARACTER_LENGTH) || ')'
            WHEN 016 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'BIGINT', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 023 THEN 'BOOLEAN'
            WHEN 026 THEN 'INT128'
            WHEN 027 THEN 'DOUBLE PRECISION'
            WHEN 024 THEN 'DECFLOAT(16)'
            WHEN 025 THEN 'DECFLOAT(34)'
            WHEN 028 THEN 'TIME WITH TIME ZONE'
            WHEN 029 THEN 'TIMESTAMP WITH TIME ZONE'
            WHEN 035 THEN 'TIMESTAMP'
            WHEN 037 THEN 'VARCHAR(' ||(RDB$FIELDS.RDB$CHARACTER_LENGTH) || ')'
            WHEN 261 THEN 'BLOB' || ' SUB_TYPE ' || RDB$FIELDS.RDB$FIELD_SUB_TYPE || ' SEGMENT SIZE ' || RDB$FIELDS.RDB$SEGMENT_LENGTH
            ELSE '--UNKNOWN--' || RDB$FIELDS.RDB$FIELD_TYPE
          END DOMAIN_SQL,
          RDB$FIELDS.RDB$FIELD_TYPE DOMAIN_TYPE,
          RDB$FIELDS.RDB$FIELD_SUB_TYPE DOMAIN_SUB_TYPE,
          RDB$FIELDS.RDB$CHARACTER_LENGTH DOMAIN_LENGTH,
          RDB$FIELDS.RDB$VALIDATION_SOURCE CHECK_CONSTRAINT,
          RDB$FIELDS.RDB$DEFAULT_SOURCE DEFAULT_VALUE,
          RDB$FIELDS.RDB$CHARACTER_SET_ID,
          RDB$CHARACTER_SETS.RDB$CHARACTER_SET_NAME,
          RDB$FIELDS.RDB$COLLATION_ID,
          RDB$COLLATIONS.RDB$COLLATION_NAME
      FROM
          RDB$FIELDS
                LEFT OUTER JOIN RDB$CHARACTER_SETS ON RDB$CHARACTER_SETS.RDB$CHARACTER_SET_ID = RDB$FIELDS.RDB$CHARACTER_SET_ID
                LEFT OUTER JOIN RDB$COLLATIONS ON RDB$COLLATIONS.RDB$CHARACTER_SET_ID = RDB$FIELDS.RDB$CHARACTER_SET_ID AND
                      RDB$COLLATIONS.RDB$COLLATION_ID = RDB$FIELDS.RDB$COLLATION_ID
      WHERE
          (RDB$FIELDS.RDB$FIELD_NAME IS NULL OR (RDB$FIELDS.RDB$FIELD_NAME NOT CONTAINING '$' AND CAST(RDB$FIELDS.RDB$FIELD_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$FIELDS.RDB$FIELD_NAME
      INTO
          :DOMAIN_NAME,
          :DOMAIN_DESCRIPTION,
          :DOMAIN_REQUIRED,
          :DOMAIN_SQL_DATA_TYPE,
          :DOMAIN_TYPE,
          :DOMAIN_SUB_TYPE,
          :DOMAIN_LENGTH,
          :CHECK_CONSTRAINT,
          :DEFAULT_VALUE,
          :CHARACTER_SET_ID,
          :CHARACTER_SET_NAME,
          :COLLATION_ID,
          :COLLATION_NAME
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE SEQUENCES
  RETURNS (
      GENERATOR_NAME FB_IDENTIFIER)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$GENERATORS.RDB$GENERATOR_NAME) GENERATOR_NAME
      FROM
          RDB$GENERATORS
      WHERE
          COALESCE(RDB$GENERATORS.RDB$SYSTEM_FLAG, 0) <> 1 AND
          (RDB$GENERATORS.RDB$GENERATOR_NAME IS NULL OR (RDB$GENERATORS.RDB$GENERATOR_NAME NOT CONTAINING '$' AND CAST(RDB$GENERATORS.RDB$GENERATOR_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$GENERATORS.RDB$GENERATOR_NAME
      INTO
          :GENERATOR_NAME
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE PACKAGES
  RETURNS (
      PACKAGE_NAME        FB_IDENTIFIER,
      PACKAGE_HEADER      MEMO,
      PACKAGE_BODY        MEMO,
      PACKAGE_DESCRIPTION MEMO)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$PACKAGES.RDB$PACKAGE_NAME) PACKAGE_NAME,
          RDB$PACKAGES.RDB$PACKAGE_HEADER_SOURCE PACKAGE_HEADER,
          RDB$PACKAGES.RDB$PACKAGE_BODY_SOURCE PACKAGE_BODY,
          RDB$PACKAGES.RDB$DESCRIPTION DESCRIPTION
      FROM
          RDB$PACKAGES
      WHERE
          RDB$PACKAGES.RDB$SYSTEM_FLAG <> 1
      ORDER BY
          RDB$PACKAGES.RDB$PACKAGE_NAME
      INTO
          :PACKAGE_NAME,
          :PACKAGE_HEADER,
          :PACKAGE_BODY,
          :PACKAGE_DESCRIPTION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE FUNCTIONS (
      LOAD_SOURCE TRUE_FALSE)
  RETURNS (
      FUNCTION_NAME         FB_IDENTIFIER,
      PACKAGE_NAME          FB_IDENTIFIER,
      DESCRIPTION           STR_4000,
      FUNCTION_SOURCE       MEMO,
      RETURN_SQL_DATA_TYPE  STR_255,
      RETURN_DOMAIN         FB_IDENTIFIER,
      RETURN_MECHANISM      INTERO,
      RETURN_TYPE_OF_COLUMN STR_150,
      RETURN_TYPE           SMALL,
      RETURN_SUB_TYPE       SMALL,
      RETURN_LENGTH         SMALL,
      REQUIRED_BY_TABLE     TRUE_FALSE)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$FUNCTIONS.RDB$FUNCTION_NAME),
          TRIM(RDB$FUNCTIONS.RDB$PACKAGE_NAME),
          RDB$FUNCTIONS.RDB$DESCRIPTION,
          IIF(:LOAD_SOURCE, RDB$FUNCTIONS.RDB$FUNCTION_SOURCE, NULL) FUNCTION_SOURCE,
          CASE RDB$FIELDS.RDB$FIELD_TYPE
            WHEN 007 THEN 'SMALL'
            WHEN 008 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'INTEGER', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 010 THEN 'FLOAT'
            WHEN 012 THEN 'DATE'
            WHEN 013 THEN 'TIME'
            WHEN 014 THEN 'CHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 016 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'BIGINT', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 023 THEN 'BOOLEAN'
            WHEN 026 THEN 'INT128'
            WHEN 027 THEN 'DOUBLE PRECISION'
            WHEN 024 THEN 'DECFLOAT(16)'
            WHEN 025 THEN 'DECFLOAT(34)'
            WHEN 028 THEN 'TIME WITH TIME ZONE'
            WHEN 029 THEN 'TIMESTAMP WITH TIME ZONE'
            WHEN 035 THEN 'TIMESTAMP'
            WHEN 037 THEN 'VARCHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 261 THEN 'BLOB' || ' SUB_TYPE ' || RDB$FIELDS.RDB$FIELD_SUB_TYPE || ' SEGMENT SIZE ' || RDB$FIELDS.RDB$SEGMENT_LENGTH
            ELSE '--UNKNOWN--' || RDB$FIELDS.RDB$FIELD_TYPE
          END RETURN_SQL_DATA_TYPE,
          IIF(RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SOURCE STARTING WITH 'RDB$', NULL, RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SOURCE) RETURN_DOMAIN,
          COALESCE(RDB$FUNCTION_ARGUMENTS.RDB$MECHANISM, 0),
          TRIM(RDB$FUNCTION_ARGUMENTS.RDB$RELATION_NAME) || '.' || TRIM(RDB$FUNCTION_ARGUMENTS.RDB$FIELD_NAME) RETURN_TYPE_OF_COLUMN,
          RDB$FUNCTION_ARGUMENTS.RDB$FIELD_TYPE RETURN_TYPE,
          RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SUB_TYPE RETURN_SUB_TYPE,
          RDB$FUNCTION_ARGUMENTS.RDB$CHARACTER_LENGTH RETURN_LENGTH,
          -- ZC 27.11.2026: prima un EXISTS per ogni funzione cercava in RDB$DEPENDENCIES
          -- i campi calcolati di tabella che la usano (0,8 s su WT: l'indice sul nome
          -- usato restituisce tutte le dipendenze della funzione, anche quelle di
          -- procedure e trigger, scartate dopo una per una). Ora la tabella derivata
          -- USATA_DA_TABELLA raccoglie una volta sola i nomi usati dai campi calcolati,
          -- con le stesse condizioni, e il LEFT OUTER JOIN dice se la funzione c'e'.
          -- Il collegamento resta sul solo nome, come prima: il package non conta.
          USATA_DA_TABELLA.DEPENDED_ON_NAME IS NOT NULL REQUIRED_BY_TABLE
      FROM
          RDB$FUNCTIONS
                INNER JOIN RDB$FUNCTION_ARGUMENTS ON RDB$FUNCTION_ARGUMENTS.RDB$PACKAGE_NAME IS NOT DISTINCT FROM RDB$FUNCTIONS.RDB$PACKAGE_NAME AND
                      RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME = RDB$FUNCTIONS.RDB$FUNCTION_NAME AND
                      RDB$FUNCTION_ARGUMENTS.RDB$ARGUMENT_POSITION = RDB$FUNCTIONS.RDB$RETURN_ARGUMENT
                LEFT OUTER JOIN RDB$FIELDS ON RDB$FIELDS.RDB$FIELD_NAME = RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SOURCE
                LEFT OUTER JOIN (SELECT DISTINCT
                                     RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME DEPENDED_ON_NAME
                                 FROM
                                     RDB$DEPENDENCIES
                                           INNER JOIN RDB$RELATION_FIELDS ON RDB$DEPENDENCIES.RDB$DEPENDENT_NAME = RDB$RELATION_FIELDS.RDB$FIELD_SOURCE
                                           INNER JOIN RDB$RELATIONS ON RDB$RELATION_FIELDS.RDB$RELATION_NAME = RDB$RELATIONS.RDB$RELATION_NAME AND
                                                 RDB$RELATIONS.RDB$VIEW_BLR IS NULL AND
                                                 RDB$RELATIONS.RDB$RELATION_TYPE IN (0, 2, 4, 5)
                                 WHERE
                                     RDB$DEPENDENCIES.RDB$DEPENDENT_TYPE = 3) USATA_DA_TABELLA ON USATA_DA_TABELLA.DEPENDED_ON_NAME = RDB$FUNCTIONS.RDB$FUNCTION_NAME
      WHERE
          (RDB$FUNCTIONS.RDB$FUNCTION_SOURCE IS NOT NULL OR
          RDB$FUNCTIONS.RDB$PACKAGE_NAME IS NOT NULL) AND
          (RDB$FUNCTIONS.RDB$PACKAGE_NAME IS NULL OR (RDB$FUNCTIONS.RDB$PACKAGE_NAME NOT CONTAINING '$' AND CAST(RDB$FUNCTIONS.RDB$PACKAGE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$FUNCTIONS.RDB$FUNCTION_NAME IS NULL OR (RDB$FUNCTIONS.RDB$FUNCTION_NAME NOT CONTAINING '$' AND CAST(RDB$FUNCTIONS.RDB$FUNCTION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$FUNCTIONS.RDB$PACKAGE_NAME,
          RDB$FUNCTIONS.RDB$FUNCTION_NAME
      INTO
          :FUNCTION_NAME,
          :PACKAGE_NAME,
          :DESCRIPTION,
          :FUNCTION_SOURCE,
          :RETURN_SQL_DATA_TYPE,
          :RETURN_DOMAIN,
          :RETURN_MECHANISM,
          :RETURN_TYPE_OF_COLUMN,
          :RETURN_TYPE,
          :RETURN_SUB_TYPE,
          :RETURN_LENGTH,
          :REQUIRED_BY_TABLE
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE FUNCTION_PARAMS (
      PARAM_PACKAGE_NAME  FB_IDENTIFIER,
      PARAM_FUNCTION_NAME FB_IDENTIFIER)
  RETURNS (
      FUNCTION_NAME        FB_IDENTIFIER,
      PACKAGE_NAME         FB_IDENTIFIER,
      ARGUMENT_NAME        FB_IDENTIFIER,
      DESCRIPTION          STR_4000,
      PARAM_SQL_DATA_TYPE  STR_255,
      PARAM_DOMAIN         FB_IDENTIFIER,
      PARAM_MECHANISM      INTERO,
      PARAM_TYPE_OF_COLUMN STR_150,
      PARAM_TYPE           SMALL,
      PARAM_SUB_TYPE       SMALL,
      PARAM_LENGTH         SMALL,
      PARAM_POSITION       SMALL,
      DEFAULT_SOURCE       STR_4000)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME),
          TRIM(RDB$FUNCTION_ARGUMENTS.RDB$PACKAGE_NAME),
          RDB$FUNCTION_ARGUMENTS.RDB$ARGUMENT_NAME,
          RDB$FUNCTION_ARGUMENTS.RDB$DESCRIPTION,
          CASE RDB$FIELDS.RDB$FIELD_TYPE
            WHEN 007 THEN 'SMALL'
            WHEN 008 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'INTEGER', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 010 THEN 'FLOAT'
            WHEN 012 THEN 'DATE'
            WHEN 013 THEN 'TIME'
            WHEN 014 THEN 'CHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 016 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'BIGINT', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 023 THEN 'BOOLEAN'
            WHEN 026 THEN 'INT128'
            WHEN 027 THEN 'DOUBLE PRECISION'
            WHEN 024 THEN 'DECFLOAT(16)'
            WHEN 025 THEN 'DECFLOAT(34)'
            WHEN 028 THEN 'TIME WITH TIME ZONE'
            WHEN 029 THEN 'TIMESTAMP WITH TIME ZONE'
            WHEN 035 THEN 'TIMESTAMP'
            WHEN 037 THEN 'VARCHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 261 THEN 'BLOB' || ' SUB_TYPE ' || RDB$FIELDS.RDB$FIELD_SUB_TYPE || ' SEGMENT SIZE ' || RDB$FIELDS.RDB$SEGMENT_LENGTH
            ELSE '--UNKNOWN--' || RDB$FIELDS.RDB$FIELD_TYPE
          END PARAM_SQL_DATA_TYPE,
          IIF(RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SOURCE STARTING WITH 'RDB$', NULL, RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SOURCE) PARAM_DOMAIN,
          COALESCE(RDB$FUNCTION_ARGUMENTS.RDB$MECHANISM, 0),
          TRIM(RDB$FUNCTION_ARGUMENTS.RDB$RELATION_NAME) || '.' || TRIM(RDB$FUNCTION_ARGUMENTS.RDB$FIELD_NAME) PARAM_TYPE_OF_COLUM,
          IIF(RDB$FIELDS.RDB$FIELD_NAME IS NOT NULL, RDB$FIELDS.RDB$FIELD_TYPE, RDB$FUNCTION_ARGUMENTS.RDB$FIELD_TYPE) PARAM_TYPE,
          IIF(RDB$FIELDS.RDB$FIELD_NAME IS NOT NULL, RDB$FIELDS.RDB$FIELD_SUB_TYPE, RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SUB_TYPE) PARAM_SUB_TYPE,
          IIF(RDB$FIELDS.RDB$FIELD_NAME IS NOT NULL, COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, 0), RDB$FUNCTION_ARGUMENTS.RDB$CHARACTER_LENGTH) PARAM_LENGTH,
          RDB$FUNCTION_ARGUMENTS.RDB$ARGUMENT_POSITION PARAM_POSITION,
          RDB$FUNCTION_ARGUMENTS.RDB$DEFAULT_SOURCE
      FROM
          RDB$FUNCTIONS
                INNER JOIN RDB$FUNCTION_ARGUMENTS ON RDB$FUNCTION_ARGUMENTS.RDB$PACKAGE_NAME IS NOT DISTINCT FROM RDB$FUNCTIONS.RDB$PACKAGE_NAME AND
                      RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME = RDB$FUNCTIONS.RDB$FUNCTION_NAME AND
                      RDB$FUNCTION_ARGUMENTS.RDB$ARGUMENT_POSITION <> RDB$FUNCTIONS.RDB$RETURN_ARGUMENT
                LEFT OUTER JOIN RDB$FIELDS ON RDB$FUNCTION_ARGUMENTS.RDB$FIELD_SOURCE = RDB$FIELDS.RDB$FIELD_NAME
      WHERE
          -- RDB$FUNCTIONS.RDB$PACKAGE_NAME IS NOT DISTINCT FROM NULLIF(TRIM(:PARAM_PACKAGE_NAME), '') AND
          -- TRIM(RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_FUNCTION_NAME), ''), TRIM(RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME)) AND
          -- 2.0.1: parentesi attorno agli OR; prima, con package e funzione indicati, tornavano tutte le
          -- funzioni del package, e i filtri seguenti valevano solo per l'ultimo ramo
          ((NULLIF(TRIM(:PARAM_PACKAGE_NAME), '') IS NULL) OR (TRIM(RDB$FUNCTIONS.RDB$PACKAGE_NAME) = TRIM(:PARAM_PACKAGE_NAME))) AND
          ((NULLIF(TRIM(:PARAM_FUNCTION_NAME), '') IS NULL) OR (TRIM(RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME) = TRIM(:PARAM_FUNCTION_NAME))) AND

          RDB$FUNCTION_ARGUMENTS.RDB$ARGUMENT_NAME IS NOT NULL AND
          (RDB$FUNCTION_ARGUMENTS.RDB$PACKAGE_NAME IS NULL OR (RDB$FUNCTION_ARGUMENTS.RDB$PACKAGE_NAME NOT CONTAINING '$' AND CAST(RDB$FUNCTION_ARGUMENTS.RDB$PACKAGE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME IS NULL OR (RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME NOT CONTAINING '$' AND CAST(RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$FUNCTION_ARGUMENTS.RDB$PACKAGE_NAME,
          RDB$FUNCTION_ARGUMENTS.RDB$FUNCTION_NAME,
          RDB$FUNCTION_ARGUMENTS.RDB$ARGUMENT_POSITION
      INTO
          :FUNCTION_NAME,
          :PACKAGE_NAME,
          :ARGUMENT_NAME,
          :DESCRIPTION,
          :PARAM_SQL_DATA_TYPE,
          :PARAM_DOMAIN,
          :PARAM_MECHANISM,
          :PARAM_TYPE_OF_COLUMN,
          :PARAM_TYPE,
          :PARAM_SUB_TYPE,
          :PARAM_LENGTH,
          :PARAM_POSITION,
          :DEFAULT_SOURCE
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLES
  RETURNS (
      TABLE_NAME        FB_IDENTIFIER,
      TABLE_DESCRIPTION STR_4000,
      TABLE_TYPE        SMALL,
      IDENTITY_FIELD    STR_4000)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$RELATIONS.RDB$RELATION_NAME) TABLE_NAME,
          RDB$RELATIONS.RDB$DESCRIPTION TABLE_DESCRIPTION,
          RDB$RELATIONS.RDB$RELATION_TYPE TABLE_TYPE,
          (SELECT FIRST 1
               TRIM(RDB$INDEX_SEGMENTS.RDB$FIELD_NAME) FIELD_NAME
           FROM
               RDB$RELATION_CONSTRAINTS
                     INNER JOIN RDB$INDICES ON RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME = RDB$INDICES.RDB$RELATION_NAME AND
                           RDB$RELATION_CONSTRAINTS.RDB$INDEX_NAME = RDB$INDICES.RDB$INDEX_NAME
                     INNER JOIN RDB$INDEX_SEGMENTS ON RDB$INDICES.RDB$INDEX_NAME = RDB$INDEX_SEGMENTS.RDB$INDEX_NAME

                     INNER JOIN RDB$RELATION_FIELDS ON RDB$RELATION_FIELDS.RDB$RELATION_NAME = RDB$INDICES.RDB$RELATION_NAME AND
                           RDB$RELATION_FIELDS.RDB$FIELD_NAME = RDB$INDEX_SEGMENTS.RDB$FIELD_NAME
           WHERE
               RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_TYPE = 'PRIMARY KEY' AND
               RDB$INDICES.RDB$RELATION_NAME = RDB$RELATIONS.RDB$RELATION_NAME AND
               RDB$RELATION_FIELDS.RDB$IDENTITY_TYPE = 1
           ORDER BY
               RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION)
      FROM
          RDB$RELATIONS
      WHERE
          RDB$RELATIONS.RDB$VIEW_SOURCE IS NULL AND
          RDB$RELATIONS.RDB$SYSTEM_FLAG = 0 AND
          (RDB$RELATIONS.RDB$RELATION_NAME IS NULL OR (RDB$RELATIONS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$RELATIONS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATIONS.RDB$RELATION_NAME
      INTO
          :TABLE_NAME,
          :TABLE_DESCRIPTION,
          :TABLE_TYPE,
          :IDENTITY_FIELD
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_FIELDS (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      TABLE_NAME              FB_IDENTIFIER,
      FIELD_NAME              FB_IDENTIFIER,
      DOMAIN_NAME             FB_IDENTIFIER,
      FIELD_NOT_NULL          SMALL,
      DOMAIN_NOT_NULL         SMALL,
      FIELD_DEFAULT           STR_4000,
      DOMAIN_DEFAULT          STR_4000,
      DOMAIN_TYPE             SMALL,
      DOMAIN_CHARACTER_LENGTH SMALL,
      DOMAIN_LENGTH           SMALL,
      DOMAIN_PRECISION        SMALL,
      DOMAIN_SCALE            SMALL,
      DOMAIN_SUB_TYPE         SMALL,
      DOMAIN_SEGMENT_LENGTH   SMALL,
      DOMAIN_SOURCE           STR_4000,
      FIELD_SQL_DATA_TYPE     STR_255,
      FIELD_IDENTITY_TYPE     SMALL,
      FIELD_POSITION          SMALL,
      FIELD_IS_CALCULATED     TRUE_FALSE,
      FIELD_DESCRIPTION       STR_4000)
  AS
  DECLARE VARIABLE NOME_TABELLA TYPE OF COLUMN RDB$RELATIONS.RDB$RELATION_NAME;
  BEGIN
    -- ZC 27.11.2026: prima una sola SELECT ordinava per tabella e posizione tutti i campi
    -- di tutte le tabelle (31.000 righe larghe su WT, 0,7 s di solo ordinamento). Ora il
    -- ciclo esterno scorre le tabelle con gli stessi filtri, in ordine di nome (l'indice
    -- sul nome evita l'ordinamento), e quello interno legge e ordina per posizione i
    -- campi di una tabella alla volta. Righe e ordine restano quelli di prima.
    FOR
      SELECT
          RDB$RELATIONS.RDB$RELATION_NAME
      FROM
          RDB$RELATIONS
      WHERE
          TRIM(RDB$RELATIONS.RDB$RELATION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_TABLE_NAME), ''), TRIM(RDB$RELATIONS.RDB$RELATION_NAME)) AND
          RDB$RELATIONS.RDB$VIEW_SOURCE IS NULL AND
          RDB$RELATIONS.RDB$SYSTEM_FLAG = 0 AND
          (RDB$RELATIONS.RDB$RELATION_NAME IS NULL OR (RDB$RELATIONS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$RELATIONS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATIONS.RDB$RELATION_NAME
      INTO
          :NOME_TABELLA
    DO
    FOR
      SELECT
          TRIM(RDB$RELATION_FIELDS.RDB$RELATION_NAME) TABLE_NAME,
          TRIM(RDB$RELATION_FIELDS.RDB$FIELD_NAME) FIELD_NAME,
          TRIM(RDB$RELATION_FIELDS.RDB$FIELD_SOURCE) DOMAIN_NAME,
          RDB$RELATION_FIELDS.RDB$NULL_FLAG FIELD_NOT_NULL,
          RDB$FIELDS.RDB$NULL_FLAG DOMAIN_NOT_NULL,
          RDB$RELATION_FIELDS.RDB$DEFAULT_SOURCE FIELD_DEFAULT,
          RDB$FIELDS.RDB$DEFAULT_SOURCE DOMAIN_DEFAULT,
          RDB$FIELDS.RDB$FIELD_TYPE DOMAIN_TYPE,
          RDB$FIELDS.RDB$CHARACTER_LENGTH DOMAIN_CHARACTER_LENGTH,
          RDB$FIELDS.RDB$CHARACTER_LENGTH DOMAIN_LENGTH,
          RDB$FIELDS.RDB$FIELD_PRECISION DOMAIN_PRECISION,
          RDB$FIELDS.RDB$FIELD_SCALE DOMAIN_SCALE,
          RDB$FIELDS.RDB$FIELD_SUB_TYPE DOMAIN_SUB_TYPE,
          RDB$FIELDS.RDB$SEGMENT_LENGTH DOMAIN_SEGMENT_LENGTH,
          RDB$FIELDS.RDB$COMPUTED_SOURCE DOMAIN_SOURCE,
          CASE RDB$FIELDS.RDB$FIELD_TYPE
            WHEN 007 THEN 'SMALL'
            WHEN 008 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'INTEGER', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 010 THEN 'FLOAT'
            WHEN 012 THEN 'DATE'
            WHEN 013 THEN 'TIME'
            WHEN 014 THEN 'CHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 016 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'BIGINT', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 023 THEN 'BOOLEAN'
            WHEN 026 THEN 'INT128'
            WHEN 027 THEN 'DOUBLE PRECISION'
            WHEN 024 THEN 'DECFLOAT(16)'
            WHEN 025 THEN 'DECFLOAT(34)'
            WHEN 028 THEN 'TIME WITH TIME ZONE'
            WHEN 029 THEN 'TIMESTAMP WITH TIME ZONE'
            WHEN 035 THEN 'TIMESTAMP'
            WHEN 037 THEN 'VARCHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 261 THEN 'BLOB' || ' SUB_TYPE ' || RDB$FIELDS.RDB$FIELD_SUB_TYPE || ' SEGMENT SIZE ' || RDB$FIELDS.RDB$SEGMENT_LENGTH
            ELSE '--UNKNOWN--' || RDB$FIELDS.RDB$FIELD_TYPE
          END FIELD_SQL_DATA_TYPE,
          RDB$RELATION_FIELDS.RDB$IDENTITY_TYPE,
          RDB$RELATION_FIELDS.RDB$FIELD_POSITION,
          RDB$FIELDS.RDB$COMPUTED_SOURCE IS NOT NULL FIELD_IS_CALCULATED,
          RDB$RELATION_FIELDS.RDB$DESCRIPTION FIELD_DESCRIPTION
      FROM
          RDB$RELATION_FIELDS
                LEFT OUTER JOIN RDB$FIELDS ON RDB$FIELDS.RDB$FIELD_NAME = RDB$RELATION_FIELDS.RDB$FIELD_SOURCE
      WHERE
          RDB$RELATION_FIELDS.RDB$RELATION_NAME = :NOME_TABELLA
      ORDER BY
          RDB$RELATION_FIELDS.RDB$FIELD_POSITION
      INTO
          :TABLE_NAME,
          :FIELD_NAME,
          :DOMAIN_NAME,
          :FIELD_NOT_NULL,
          :DOMAIN_NOT_NULL,
          :FIELD_DEFAULT,
          :DOMAIN_DEFAULT,
          :DOMAIN_TYPE,
          :DOMAIN_CHARACTER_LENGTH,
          :DOMAIN_LENGTH,
          :DOMAIN_PRECISION,
          :DOMAIN_SCALE,
          :DOMAIN_SUB_TYPE,
          :DOMAIN_SEGMENT_LENGTH,
          :DOMAIN_SOURCE,
          :FIELD_SQL_DATA_TYPE,
          :FIELD_IDENTITY_TYPE,
          :FIELD_POSITION,
          :FIELD_IS_CALCULATED,
          :FIELD_DESCRIPTION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_PRIMARY_KEYS (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      TABLE_NAME       FB_IDENTIFIER,
      PRIMARY_KEY_NAME FB_IDENTIFIER,
      FIELD_NAME       FB_IDENTIFIER,
      FIELD_POSITION   INTERO)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$INDICES.RDB$RELATION_NAME) TABLE_NAME,
          TRIM(RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME),
          TRIM(RDB$INDEX_SEGMENTS.RDB$FIELD_NAME) FIELD_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION
      FROM
          RDB$RELATION_CONSTRAINTS
                INNER JOIN RDB$INDICES ON RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME = RDB$INDICES.RDB$RELATION_NAME AND
                      RDB$RELATION_CONSTRAINTS.RDB$INDEX_NAME = RDB$INDICES.RDB$INDEX_NAME
                INNER JOIN RDB$INDEX_SEGMENTS ON RDB$INDICES.RDB$INDEX_NAME = RDB$INDEX_SEGMENTS.RDB$INDEX_NAME
      WHERE
          TRIM(RDB$INDICES.RDB$RELATION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_TABLE_NAME), ''), TRIM(RDB$INDICES.RDB$RELATION_NAME)) AND
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_TYPE = 'PRIMARY KEY' AND
          (RDB$INDICES.RDB$RELATION_NAME IS NULL OR (RDB$INDICES.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$INDICES.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$INDICES.RDB$RELATION_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION
      INTO
          :TABLE_NAME,
          :PRIMARY_KEY_NAME,
          :FIELD_NAME,
          :FIELD_POSITION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_FOREIGN_KEYS (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      FK_NAME            FB_IDENTIFIER,
      TABLE_NAME         FB_IDENTIFIER,
      FIELD_NAME         FB_IDENTIFIER,
      FK_FIELD_NAME      FB_IDENTIFIER,
      FK_TABLE_NAME      FB_IDENTIFIER,
      FK_CONSTRAINT_TYPE FB_IDENTIFIER,
      FK_CONSTRAINT_NAME FB_IDENTIFIER,
      UPD_RULE           FB_IDENTIFIER,
      DEL_RULE           FB_IDENTIFIER)
  AS
  BEGIN
    FOR
      SELECT DISTINCT
          TRIM(RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME) FK_NAME,
          TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME) TABLE_NAME,
          TRIM(RDB$INDEX_SEGMENTS.RDB$FIELD_NAME) FIELD_NAME,
          TRIM(FK_INDEX_SEGMENTS.RDB$FIELD_NAME) FK_FIELD_NAME,
          TRIM(FK_CONSTRAINTS.RDB$RELATION_NAME) FK_TABLE_NAME,
          TRIM(FK_CONSTRAINTS.RDB$CONSTRAINT_TYPE) FK_CONSTRAINT_TYPE,
          TRIM(FK_CONSTRAINTS.RDB$CONSTRAINT_NAME) FK_CONSTRAINT_NAME,
          TRIM(RDB$REF_CONSTRAINTS.RDB$UPDATE_RULE) UPD_RULE,
          TRIM(RDB$REF_CONSTRAINTS.RDB$DELETE_RULE) DEL_RULE
      FROM
          RDB$RELATION_CONSTRAINTS
                INNER JOIN RDB$REF_CONSTRAINTS ON RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME = RDB$REF_CONSTRAINTS.RDB$CONSTRAINT_NAME
                INNER JOIN RDB$INDEX_SEGMENTS ON RDB$RELATION_CONSTRAINTS.RDB$INDEX_NAME = RDB$INDEX_SEGMENTS.RDB$INDEX_NAME
                INNER JOIN RDB$RELATION_CONSTRAINTS FK_CONSTRAINTS ON FK_CONSTRAINTS.RDB$CONSTRAINT_NAME = RDB$REF_CONSTRAINTS.RDB$CONST_NAME_UQ
                INNER JOIN RDB$INDEX_SEGMENTS FK_INDEX_SEGMENTS ON FK_INDEX_SEGMENTS.RDB$INDEX_NAME = FK_CONSTRAINTS.RDB$INDEX_NAME AND
                      FK_INDEX_SEGMENTS.RDB$FIELD_POSITION = RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION
      WHERE
          TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_TABLE_NAME), ''), TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME)) AND
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_TYPE = 'FOREIGN KEY' AND
          (RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME IS NULL OR (RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION
      INTO
          :FK_NAME,
          :TABLE_NAME,
          :FIELD_NAME,
          :FK_FIELD_NAME,
          :FK_TABLE_NAME,
          :FK_CONSTRAINT_TYPE,
          :FK_CONSTRAINT_NAME,
          :UPD_RULE,
          :DEL_RULE
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_UNIQUES (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      CONSTRAINT_NAME FB_IDENTIFIER,
      RELATION_NAME   FB_IDENTIFIER,
      INDEX_NAME      FB_IDENTIFIER,
      FIELD_NAME      FB_IDENTIFIER,
      FIELD_POSITION  SMALL)
  AS
  BEGIN
    FOR
      SELECT
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$INDEX_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION
      FROM
          RDB$RELATION_CONSTRAINTS
                INNER JOIN RDB$INDEX_SEGMENTS ON RDB$INDEX_SEGMENTS.RDB$INDEX_NAME = RDB$RELATION_CONSTRAINTS.RDB$INDEX_NAME
      WHERE
          TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_TABLE_NAME), ''), TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME)) AND
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_TYPE = 'UNIQUE' AND
          (RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME IS NULL OR (RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION
      INTO
          :CONSTRAINT_NAME,
          :RELATION_NAME,
          :INDEX_NAME,
          :FIELD_NAME,
          :FIELD_POSITION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_CHECKS (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      CONSTRAINT_NAME FB_IDENTIFIER,
      RELATION_NAME   FB_IDENTIFIER,
      TRIGGER_SOURCE  STR_4000)
  AS
  BEGIN
    FOR
      SELECT
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME,
          RDB$TRIGGERS.RDB$TRIGGER_SOURCE
      FROM
          RDB$RELATION_CONSTRAINTS
                INNER JOIN RDB$CHECK_CONSTRAINTS ON RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME = RDB$CHECK_CONSTRAINTS.RDB$CONSTRAINT_NAME
                INNER JOIN RDB$TRIGGERS ON RDB$CHECK_CONSTRAINTS.RDB$TRIGGER_NAME = RDB$TRIGGERS.RDB$TRIGGER_NAME
      WHERE
          TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_TABLE_NAME), ''), TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME)) AND
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_TYPE = 'CHECK' AND
          RDB$TRIGGERS.RDB$TRIGGER_TYPE = 1 AND
          (RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME IS NULL OR (RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME
      INTO
          :CONSTRAINT_NAME,
          :RELATION_NAME,
          :TRIGGER_SOURCE
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_INDEXES (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      RELATION_NAME     FB_IDENTIFIER,
      INDEX_NAME        FB_IDENTIFIER,
      DESCRIPTION       MEMO,
      UNIQUE_FLAG       INTERO,
      INDEX_INACTIVE    INTERO,
      INDEX_TYPE        INTERO,
      EXPRESSION_SOURCE MEMO,
      FIELD_NAME        FB_IDENTIFIER,
      FIELD_POSITION    SMALL)
  AS
  BEGIN
    FOR
      SELECT
          RDB$INDICES.RDB$RELATION_NAME RELATION_NAME,
          RDB$INDICES.RDB$INDEX_NAME INDEX_NAME,
          RDB$INDICES.RDB$DESCRIPTION DESCRIPTION,
          COALESCE(RDB$INDICES.RDB$UNIQUE_FLAG, 0) UNIQUE_FLAG,
          COALESCE(RDB$INDICES.RDB$INDEX_INACTIVE, 0) INDEX_INACTIVE,
          COALESCE(RDB$INDICES.RDB$INDEX_TYPE, 0) INDEX_TYPE,
          RDB$INDICES.RDB$EXPRESSION_SOURCE EXPRESSION_SOURCE,
          RDB$INDEX_SEGMENTS.RDB$FIELD_NAME FIELD_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION FIELD_POSITION
      FROM
          RDB$INDICES
                LEFT JOIN RDB$INDEX_SEGMENTS ON RDB$INDEX_SEGMENTS.RDB$INDEX_NAME = RDB$INDICES.RDB$INDEX_NAME
                LEFT JOIN RDB$RELATION_CONSTRAINTS ON RDB$RELATION_CONSTRAINTS.RDB$INDEX_NAME = RDB$INDICES.RDB$INDEX_NAME
      WHERE
          TRIM(RDB$INDICES.RDB$RELATION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_TABLE_NAME), ''), TRIM(RDB$INDICES.RDB$RELATION_NAME)) AND
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME IS NULL AND
          (RDB$INDICES.RDB$RELATION_NAME IS NULL OR (RDB$INDICES.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$INDICES.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$INDICES.RDB$RELATION_NAME,
          RDB$INDICES.RDB$INDEX_NAME,
          RDB$INDEX_SEGMENTS.RDB$FIELD_POSITION
      INTO
          :RELATION_NAME,
          :INDEX_NAME,
          :DESCRIPTION,
          :UNIQUE_FLAG,
          :INDEX_INACTIVE,
          :INDEX_TYPE,
          :EXPRESSION_SOURCE,
          :FIELD_NAME,
          :FIELD_POSITION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TABLE_DEPENDENCIES (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      TABLE_NAME        FB_IDENTIFIER,
      CONSTRAINT_TYPE   STR_20,
      CONSTRAINT_NAME   FB_IDENTIFIER,
      DEPENDENT_TABLE   FB_IDENTIFIER,
      DEPENDENT_FK_NAME FB_IDENTIFIER)
  AS
  BEGIN
    FOR
      SELECT
          RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME TABLE_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_TYPE CONSTRAINT_TYPE,
          RDB$INDICES.RDB$FOREIGN_KEY CONSTRAINT_NAME,
          RDB$INDICES.RDB$RELATION_NAME DEPENDENT_TABLE,
          RDB$INDICES.RDB$INDEX_NAME DEPENDENT_FK_NAME
      FROM
          RDB$INDICES
                INNER JOIN RDB$REF_CONSTRAINTS ON RDB$REF_CONSTRAINTS.RDB$CONSTRAINT_NAME = RDB$INDICES.RDB$INDEX_NAME
                INNER JOIN RDB$RELATION_CONSTRAINTS ON RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_NAME = RDB$REF_CONSTRAINTS.RDB$CONST_NAME_UQ
      WHERE
          TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME) = COALESCE(NULLIF(TRIM(:PARAM_TABLE_NAME), ''), TRIM(RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME)) AND
          RDB$INDICES.RDB$FOREIGN_KEY IS NOT NULL AND
          (RDB$INDICES.RDB$RELATION_NAME IS NULL OR (RDB$INDICES.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$INDICES.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATION_CONSTRAINTS.RDB$RELATION_NAME,
          RDB$RELATION_CONSTRAINTS.RDB$CONSTRAINT_TYPE,
          RDB$INDICES.RDB$FOREIGN_KEY,
          RDB$INDICES.RDB$RELATION_NAME
      INTO
          :TABLE_NAME,
          :CONSTRAINT_TYPE,
          :CONSTRAINT_NAME,
          :DEPENDENT_TABLE,
          :DEPENDENT_FK_NAME
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE TRIGGERS (
      PARAM_TABLE_NAME FB_IDENTIFIER,
      LOAD_SOURCE      TRUE_FALSE)
  RETURNS (
      TRIGGER_NAME     FB_IDENTIFIER,
      RELATION_NAME    FB_IDENTIFIER,
      DESCRIPTION      STR_4000,
      TRIGGER_SOURCE   MEMO,
      TRIGGER_SEQUENCE SMALL,
      TRIGGER_INACTIVE SMALL,
      TRIGGER_TYPE     INT64,
      BEFORE_INSERT    TRUE_FALSE,
      BEFORE_UPDATE    TRUE_FALSE,
      BEFORE_DELETE    TRUE_FALSE,
      AFTER_INSERT     TRUE_FALSE,
      AFTER_UPDATE     TRUE_FALSE,
      AFTER_DELETE     TRUE_FALSE)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$TRIGGERS.RDB$TRIGGER_NAME),
          TRIM(RDB$TRIGGERS.RDB$RELATION_NAME),
          RDB$TRIGGERS.RDB$DESCRIPTION,
          IIF(:LOAD_SOURCE = TRUE, RDB$TRIGGERS.RDB$TRIGGER_SOURCE, NULL) TRIGGER_SOURCE,
          RDB$TRIGGERS.RDB$TRIGGER_SEQUENCE,
          RDB$TRIGGERS.RDB$TRIGGER_INACTIVE,
          RDB$TRIGGERS.RDB$TRIGGER_TYPE,
          IIF(RDB$TRIGGERS.RDB$TRIGGER_TYPE IN (1, 17, 25, 113), TRUE, FALSE) BEFORE_INSERT,
          IIF(RDB$TRIGGERS.RDB$TRIGGER_TYPE IN (3, 17, 27, 113), TRUE, FALSE) BEFORE_UPDATE,
          IIF(RDB$TRIGGERS.RDB$TRIGGER_TYPE IN (5, 25, 27, 113), TRUE, FALSE) BEFORE_DELETE,
          IIF(RDB$TRIGGERS.RDB$TRIGGER_TYPE IN (2, 18, 26, 114), TRUE, FALSE) AFTER_INSERT,
          IIF(RDB$TRIGGERS.RDB$TRIGGER_TYPE IN (4, 18, 28, 114), TRUE, FALSE) AFTER_UPDATE,
          IIF(RDB$TRIGGERS.RDB$TRIGGER_TYPE IN (6, 26, 28, 114), TRUE, FALSE) AFTER_DELETE
      FROM
          RDB$TRIGGERS
      WHERE
          -- DEVE INCLUDERE I TRIGGER DI SISTEMA!
          -- Se il parametro è NULL o vuoto, prendi tutto.
          -- Se è valorizzato, filtra per nome tabella.
          (:PARAM_TABLE_NAME IS NULL OR
          :PARAM_TABLE_NAME = '' OR
          TRIM(RDB$TRIGGERS.RDB$RELATION_NAME) = TRIM(:PARAM_TABLE_NAME)) AND
          -----
          RDB$TRIGGERS.RDB$SYSTEM_FLAG = 0 AND
          (RDB$TRIGGERS.RDB$RELATION_NAME IS NULL OR (RDB$TRIGGERS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$TRIGGERS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$TRIGGERS.RDB$TRIGGER_NAME
      INTO
          :TRIGGER_NAME,
          :RELATION_NAME,
          :DESCRIPTION,
          :TRIGGER_SOURCE,
          :TRIGGER_SEQUENCE,
          :TRIGGER_INACTIVE,
          :TRIGGER_TYPE,
          :BEFORE_INSERT,
          :BEFORE_UPDATE,
          :BEFORE_DELETE,
          :AFTER_INSERT,
          :AFTER_UPDATE,
          :AFTER_DELETE
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE VIEWS (
      LOAD_SOURCE TRUE_FALSE)
  RETURNS (
      VIEW_NAME        FB_IDENTIFIER,
      VIEW_DESCRIPTION STR_4000,
      VIEW_SOURCE      MEMO,
      TRIGGER_INS      TRUE_FALSE,
      TRIGGER_UPD      TRUE_FALSE,
      TRIGGER_DEL      TRUE_FALSE,
      CREATION_ORDER   INTERO)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$RELATIONS.RDB$RELATION_NAME) VIEW_NAME,
          RDB$RELATIONS.RDB$DESCRIPTION VIEW_DESCRIPTION,
          IIF(:LOAD_SOURCE = TRUE, RDB$RELATIONS.RDB$VIEW_SOURCE, NULL) VIEW_SOURCE,
          -- Insert
          IIF(EXISTS(SELECT
                         1
                     FROM
                         RDB$TRIGGERS
                               LEFT OUTER JOIN RDB$CHECK_CONSTRAINTS ON RDB$TRIGGERS.RDB$TRIGGER_NAME = RDB$CHECK_CONSTRAINTS.RDB$TRIGGER_NAME
                     WHERE
                         RDB$TRIGGERS.RDB$RELATION_NAME = RDB$RELATIONS.RDB$RELATION_NAME AND
                         COALESCE(RDB$TRIGGERS.RDB$SYSTEM_FLAG, 0) = 0 AND
                         RDB$CHECK_CONSTRAINTS.RDB$TRIGGER_NAME IS NULL AND
                         COALESCE(RDB$TRIGGERS.RDB$TRIGGER_TYPE, 0) IN (1, 17, 25, 113)), TRUE, FALSE) TRIGGER_INS,
          -- Update
          IIF(EXISTS(SELECT
                         1
                     FROM
                         RDB$TRIGGERS
                               LEFT OUTER JOIN RDB$CHECK_CONSTRAINTS ON RDB$TRIGGERS.RDB$TRIGGER_NAME = RDB$CHECK_CONSTRAINTS.RDB$TRIGGER_NAME
                     WHERE
                         RDB$TRIGGERS.RDB$RELATION_NAME = RDB$RELATIONS.RDB$RELATION_NAME AND
                         COALESCE(RDB$TRIGGERS.RDB$SYSTEM_FLAG, 0) = 0 AND
                         RDB$CHECK_CONSTRAINTS.RDB$TRIGGER_NAME IS NULL AND
                         COALESCE(RDB$TRIGGERS.RDB$TRIGGER_TYPE, 0) IN (3, 17, 27, 113)), TRUE, FALSE) TRIGGER_UPD,
          -- Delete
          IIF(EXISTS(SELECT
                         1
                     FROM
                         RDB$TRIGGERS
                               LEFT OUTER JOIN RDB$CHECK_CONSTRAINTS ON RDB$TRIGGERS.RDB$TRIGGER_NAME = RDB$CHECK_CONSTRAINTS.RDB$TRIGGER_NAME
                     WHERE
                         RDB$TRIGGERS.RDB$RELATION_NAME = RDB$RELATIONS.RDB$RELATION_NAME AND
                         COALESCE(RDB$TRIGGERS.RDB$SYSTEM_FLAG, 0) = 0 AND
                         RDB$CHECK_CONSTRAINTS.RDB$TRIGGER_NAME IS NULL AND
                         COALESCE(RDB$TRIGGERS.RDB$TRIGGER_TYPE, 0) IN (5, 25, 27, 113)), TRUE, FALSE) TRIGGER_DEL,
          COALESCE((SELECT
                        COUNT(DISTINCT RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME)
                    FROM
                        RDB$DEPENDENCIES
                              INNER JOIN RDB$RELATIONS VIEWS ON VIEWS.RDB$RELATION_NAME = RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME
                    WHERE
                        RDB$DEPENDENCIES.RDB$DEPENDENT_NAME = RDB$RELATIONS.RDB$RELATION_NAME AND
                        RDB$DEPENDENCIES.RDB$DEPENDENT_TYPE = 1 AND
                        RDB$DEPENDENCIES.RDB$PACKAGE_NAME IS NULL AND
                        VIEWS.RDB$RELATION_TYPE = 1), 0) NUM_DETAIL_VIEWS
      FROM
          RDB$RELATIONS
      WHERE
          RDB$RELATIONS.RDB$VIEW_BLR IS NOT NULL AND
          (RDB$RELATIONS.RDB$RELATION_NAME IS NULL OR (RDB$RELATIONS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$RELATIONS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATIONS.RDB$RELATION_NAME
      INTO
          :VIEW_NAME,
          :VIEW_DESCRIPTION,
          :VIEW_SOURCE,
          :TRIGGER_INS,
          :TRIGGER_UPD,
          :TRIGGER_DEL,
          :CREATION_ORDER
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE VIEW_FIELDS (
      PARAM_VIEW_NAME FB_IDENTIFIER)
  RETURNS (
      VIEW_NAME               FB_IDENTIFIER,
      FIELD_NAME              FB_IDENTIFIER,
      DOMAIN_NAME             FB_IDENTIFIER,
      SRC_RELATION_NAME       FB_IDENTIFIER,
      SRC_RELATION_FIELD      FB_IDENTIFIER,
      FIELD_NOT_NULL          SMALL,
      DOMAIN_NOT_NULL         SMALL,
      FIELD_DEFAULT           STR_4000,
      FIELD_LENGTH            SMALL,
      DOMAIN_DEFAULT          STR_4000,
      DOMAIN_TYPE             SMALL,
      DOMAIN_CHARACTER_LENGTH SMALL,
      DOMAIN_LENGTH           SMALL,
      DOMAIN_PRECISION        SMALL,
      DOMAIN_SCALE            SMALL,
      DOMAIN_SUB_TYPE         SMALL,
      DOMAIN_SEGMENT_LENGTH   SMALL,
      DOMAIN_SOURCE           STR_4000,
      FIELD_SQL_DATA_TYPE     STR_255,
      FIELD_POSITION          SMALL,
      FIELD_DESCRIPTION       STR_4000)
  AS
  DECLARE VARIABLE NOME_VISTA FB_IDENTIFIER;
  DECLARE VARIABLE VISTA TYPE OF COLUMN RDB$RELATIONS.RDB$RELATION_NAME;
  BEGIN
    -- ZC 13.11.2026: la 2.0 contava le dipendenze di ogni campo con una sottoquery
    -- nella lista della SELECT e, quando ne trovava una sola, la rileggeva con una
    -- seconda SELECT: due accessi a RDB$DEPENDENCIES per ogni campo di ogni vista
    -- (0,8 s su GESTY per tutte le viste). Ora le dipendenze uniche si raggruppano
    -- nella tabella derivata DIPENDENZA_UNICA e si collegano con un LEFT OUTER JOIN:
    -- la sorgente del campo resta valorizzata solo se la vista dipende da un unico
    -- oggetto per quel nome di campo, come prima.
    -- Con PARAM_VIEW_NAME valorizzato sia la vista sia DIPENDENZA_UNICA si filtrano
    -- con STARTING WITH, che usa l'indice: senza il filtro la tabella derivata
    -- raggruppava tutto RDB$DEPENDENCIES anche per una vista sola (1,5 s per
    -- INCARICHI_ELENCO). L'uguaglianza esatta sul nome della vista resta nella WHERE.
    -- Il confronto sul nome non passa piu' da TRIM, che impediva l'uso dell'indice:
    -- RDB$RELATION_NAME e' CHAR e il confronto ignora gli spazi in coda.
    -- ZC 27.11.2026: come in TABLE_FIELDS, prima una sola SELECT ordinava per vista e
    -- posizione tutti i campi di tutte le viste (8.000 righe su WT, 0,7 s di ordinamento).
    -- Ora il ciclo esterno scorre le viste con gli stessi filtri in ordine di nome, e
    -- quello interno legge i campi di una vista alla volta, con DIPENDENZA_UNICA ristretta
    -- alle dipendenze di quella vista (uguaglianza sul nome, con l'indice). Le dipendenze
    -- uniche si contano per vista e nome di campo come prima: il risultato non cambia.
    -- Uscita verificata identica alla 3.1.0 su WT, ordine delle righe compreso.
    NOME_VISTA = NULLIF(TRIM(:PARAM_VIEW_NAME), '');

    FOR
      SELECT
          RDB$RELATIONS.RDB$RELATION_NAME
      FROM
          RDB$RELATIONS
      WHERE
          RDB$RELATIONS.RDB$RELATION_NAME STARTING WITH COALESCE(:NOME_VISTA, '') AND
          (:NOME_VISTA IS NULL OR RDB$RELATIONS.RDB$RELATION_NAME = :NOME_VISTA) AND
          RDB$RELATIONS.RDB$VIEW_BLR IS NOT NULL AND
          RDB$RELATIONS.RDB$SYSTEM_FLAG = 0 AND
          (RDB$RELATIONS.RDB$RELATION_NAME IS NULL OR (RDB$RELATIONS.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$RELATIONS.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$RELATIONS.RDB$RELATION_NAME
      INTO
          :VISTA
    DO
    FOR
      SELECT
          TRIM(RDB$RELATION_FIELDS.RDB$RELATION_NAME) VIEW_NAME,
          TRIM(RDB$RELATION_FIELDS.RDB$FIELD_NAME) FIELD_NAME,
          TRIM(RDB$RELATION_FIELDS.RDB$FIELD_SOURCE) DOMAIN_NAME,
          RDB$RELATION_FIELDS.RDB$NULL_FLAG FIELD_NOT_NULL,
          RDB$FIELDS.RDB$NULL_FLAG DOMAIN_NOT_NULL,
          RDB$RELATION_FIELDS.RDB$DEFAULT_SOURCE FIELD_DEFAULT,
          RDB$FIELDS.RDB$FIELD_LENGTH FIELD_LENGTH,
          RDB$RELATION_FIELDS.RDB$FIELD_POSITION FIELD_POSITION,
          RDB$FIELDS.RDB$DEFAULT_SOURCE DOMAIN_DEFAULT,
          RDB$FIELDS.RDB$FIELD_TYPE DOMAIN_TYPE,
          RDB$FIELDS.RDB$CHARACTER_LENGTH DOMAIN_CHARACTER_LENGTH,
          RDB$FIELDS.RDB$CHARACTER_LENGTH DOMAIN_LENGTH,
          RDB$FIELDS.RDB$FIELD_PRECISION DOMAIN_PRECISION,
          RDB$FIELDS.RDB$FIELD_SCALE DOMAIN_SCALE,
          RDB$FIELDS.RDB$FIELD_SUB_TYPE DOMAIN_SUB_TYPE,
          RDB$FIELDS.RDB$SEGMENT_LENGTH DOMAIN_SEGMENT_LENGTH,
          RDB$FIELDS.RDB$COMPUTED_SOURCE DOMAIN_SOURCE,
          RDB$RELATION_FIELDS.RDB$DESCRIPTION FIELD_DESCRIPTION,
          TRIM(DIPENDENZA_UNICA.DEPENDED_ON_NAME) SRC_RELATION_NAME,
          TRIM(DIPENDENZA_UNICA.FIELD_NAME) SRC_RELATION_FIELD
      FROM
          RDB$RELATION_FIELDS
                LEFT OUTER JOIN RDB$FIELDS ON RDB$FIELDS.RDB$FIELD_NAME = RDB$RELATION_FIELDS.RDB$FIELD_SOURCE
                LEFT OUTER JOIN (SELECT
                                     RDB$DEPENDENCIES.RDB$DEPENDENT_NAME DEPENDENT_NAME,
                                     RDB$DEPENDENCIES.RDB$FIELD_NAME FIELD_NAME,
                                     MIN(RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME) DEPENDED_ON_NAME
                                 FROM
                                     RDB$DEPENDENCIES
                                 WHERE
                                     RDB$DEPENDENCIES.RDB$DEPENDENT_NAME = :VISTA AND
                                     RDB$DEPENDENCIES.RDB$FIELD_NAME IS NOT NULL
                                 GROUP BY
                                     RDB$DEPENDENCIES.RDB$DEPENDENT_NAME,
                                     RDB$DEPENDENCIES.RDB$FIELD_NAME
                                 HAVING
                                     COUNT(*) = 1) DIPENDENZA_UNICA ON DIPENDENZA_UNICA.DEPENDENT_NAME = RDB$RELATION_FIELDS.RDB$RELATION_NAME AND
                      DIPENDENZA_UNICA.FIELD_NAME = RDB$RELATION_FIELDS.RDB$FIELD_NAME
      WHERE
          RDB$RELATION_FIELDS.RDB$RELATION_NAME = :VISTA
      ORDER BY
          RDB$RELATION_FIELDS.RDB$FIELD_POSITION
      INTO
          :VIEW_NAME,
          :FIELD_NAME,
          :DOMAIN_NAME,
          :FIELD_NOT_NULL,
          :DOMAIN_NOT_NULL,
          :FIELD_DEFAULT,
          :FIELD_LENGTH,
          :FIELD_POSITION,
          :DOMAIN_DEFAULT,
          :DOMAIN_TYPE,
          :DOMAIN_CHARACTER_LENGTH,
          :DOMAIN_LENGTH,
          :DOMAIN_PRECISION,
          :DOMAIN_SCALE,
          :DOMAIN_SUB_TYPE,
          :DOMAIN_SEGMENT_LENGTH,
          :DOMAIN_SOURCE,
          :FIELD_DESCRIPTION,
          :SRC_RELATION_NAME,
          :SRC_RELATION_FIELD
    DO
    BEGIN

      -- buco firebird: per le view può ritornare una dimensione dei decimali errata
      IF (:DOMAIN_TYPE IN (8, 16)) THEN
        IF (COALESCE(:DOMAIN_SUB_TYPE, 0) <> 0) THEN
          IF (:DOMAIN_PRECISION = 0) THEN
          BEGIN
            DOMAIN_PRECISION = CASE :FIELD_LENGTH
                                 WHEN 2 THEN 5 + :DOMAIN_SCALE
                                 WHEN 4 THEN 10 + :DOMAIN_SCALE
                                 WHEN 8 THEN 20 + :DOMAIN_SCALE
                               END;
          END

      -- buco firebird: per le view può ritornare una dimensione char/varchar errata
      IF (:DOMAIN_TYPE IN (14, 37)) THEN -- char
        IF (DOMAIN_LENGTH IS NULL) THEN
          DOMAIN_LENGTH = :FIELD_LENGTH / COALESCE(:DOMAIN_CHARACTER_LENGTH, 4);

      FIELD_SQL_DATA_TYPE = CASE :DOMAIN_TYPE
                              WHEN 007 THEN 'SMALL'
                              WHEN 008 THEN IIF(COALESCE(:DOMAIN_SUB_TYPE, 0) = 0, 'INTEGER', 'NUMERIC(' || :DOMAIN_PRECISION || ',' || ABS(:DOMAIN_SCALE) || ')')
                              WHEN 010 THEN 'FLOAT'
                              WHEN 012 THEN 'DATE'
                              WHEN 013 THEN 'TIME'
                              WHEN 014 THEN 'CHAR(' ||(:DOMAIN_LENGTH) || ')'
                              WHEN 016 THEN IIF(COALESCE(:DOMAIN_SUB_TYPE, 0) = 0, 'BIGINT', 'NUMERIC(' || :DOMAIN_PRECISION || ',' || ABS(:DOMAIN_SCALE) || ')')
                              WHEN 023 THEN 'BOOLEAN'
                              WHEN 026 THEN 'INT128'
                              WHEN 027 THEN 'DOUBLE PRECISION'
                              WHEN 024 THEN 'DECFLOAT(16)'
                              WHEN 025 THEN 'DECFLOAT(34)'
                              WHEN 028 THEN 'TIME WITH TIME ZONE'
                              WHEN 029 THEN 'TIMESTAMP WITH TIME ZONE'
                              WHEN 035 THEN 'TIMESTAMP'
                              WHEN 037 THEN 'VARCHAR(' ||(:DOMAIN_LENGTH) || ')'
                              WHEN 261 THEN 'BLOB' || ' SUB_TYPE ' || :DOMAIN_SUB_TYPE || COALESCE(' SEGMENT SIZE ' || :DOMAIN_SEGMENT_LENGTH, '')
                              ELSE '--UNKNOWN--' || :DOMAIN_TYPE
                            END;

      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE PROCEDURES (
      LOAD_SOURCE TRUE_FALSE)
  RETURNS (
      PROCEDURE_NAME        FB_IDENTIFIER,
      PACKAGE_NAME          FB_IDENTIFIER,
      PROCEDURE_DESCRIPTION STR_4000,
      PROCEDURE_SOURCE      MEMO,
      PROCEDURE_TYPE        SMALL)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$PROCEDURES.RDB$PROCEDURE_NAME) PROCEDURE_NAME,
          TRIM(RDB$PROCEDURES.RDB$PACKAGE_NAME) PACKAGE_NAME,
          RDB$PROCEDURES.RDB$DESCRIPTION PROCEDURE_DESCRIPTION,
          IIF(:LOAD_SOURCE, RDB$PROCEDURES.RDB$PROCEDURE_SOURCE, NULL) PROCEDURE_SOURCE,
          RDB$PROCEDURES.RDB$PROCEDURE_TYPE PROCEDURE_TYPE
      FROM
          RDB$PROCEDURES
      WHERE
          (RDB$PROCEDURES.RDB$PACKAGE_NAME IS NULL OR (RDB$PROCEDURES.RDB$PACKAGE_NAME NOT CONTAINING '$' AND CAST(RDB$PROCEDURES.RDB$PACKAGE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$PROCEDURES.RDB$PROCEDURE_NAME IS NULL OR (RDB$PROCEDURES.RDB$PROCEDURE_NAME NOT CONTAINING '$' AND CAST(RDB$PROCEDURES.RDB$PROCEDURE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$PROCEDURES.RDB$PACKAGE_NAME,
          RDB$PROCEDURES.RDB$PROCEDURE_NAME
      INTO
          :PROCEDURE_NAME,
          :PACKAGE_NAME,
          :PROCEDURE_DESCRIPTION,
          :PROCEDURE_SOURCE,
          :PROCEDURE_TYPE
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE PROCEDURE_PARAMS (
      PARAM_PACKAGE_NAME   FB_IDENTIFIER,
      PARAM_PROCEDURE_NAME FB_IDENTIFIER)
  RETURNS (
      PROCEDURE_NAME          FB_IDENTIFIER,
      PACKAGE_NAME            FB_IDENTIFIER,
      PARAM_NAME              FB_IDENTIFIER,
      PARAM_TYPE              SMALL,
      DOMAIN_NAME             FB_IDENTIFIER,
      MECHANISM               INTERO,
      TYPE_OF_COLUMN          STR_150,
      FIELD_DEFAULT           STR_4000,
      FIELD_LENGTH            SMALL,
      PARAM_SQL_DATA_TYPE     STR_255,
      DOMAIN_TYPE             SMALL,
      DOMAIN_SUB_TYPE         SMALL,
      DOMAIN_LENGTH           SMALL,
      DOMAIN_SCALE            SMALL,
      DOMAIN_PRECISION        SMALL,
      DOMAIN_SEGMENT_LENGTH   SMALL,
      PARAMETER_NUMBER        SMALL,
      DOMAIN_CHARACTER_LENGTH SMALL,
      PARAM_POSITION          SMALL,
      PARAM_DESCRIPTION       STR_4000)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$PROCEDURES.RDB$PROCEDURE_NAME) PROCEDURE_NAME,
          TRIM(RDB$PROCEDURES.RDB$PACKAGE_NAME) PACKAGE_NAME,
          TRIM(RDB$PROCEDURE_PARAMETERS.RDB$PARAMETER_NAME) PARAM_NAME,
          RDB$PROCEDURE_PARAMETERS.RDB$PARAMETER_TYPE PARAM_TYPE,

          CASE RDB$FIELDS.RDB$FIELD_TYPE
            WHEN 007 THEN 'SMALL'
            WHEN 008 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'INTEGER', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 010 THEN 'FLOAT'
            WHEN 012 THEN 'DATE'
            WHEN 013 THEN 'TIME'
            WHEN 014 THEN 'CHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 016 THEN IIF(RDB$FIELDS.RDB$FIELD_SUB_TYPE = 0, 'BIGINT', 'NUMERIC(' || RDB$FIELDS.RDB$FIELD_PRECISION || ',' || ABS(RDB$FIELDS.RDB$FIELD_SCALE) || ')')
            WHEN 023 THEN 'BOOLEAN'
            WHEN 026 THEN 'INT128'
            WHEN 027 THEN 'DOUBLE PRECISION'
            WHEN 024 THEN 'DECFLOAT(16)'
            WHEN 025 THEN 'DECFLOAT(34)'
            WHEN 028 THEN 'TIME WITH TIME ZONE'
            WHEN 029 THEN 'TIMESTAMP WITH TIME ZONE'
            WHEN 035 THEN 'TIMESTAMP'
            WHEN 037 THEN 'VARCHAR(' ||COALESCE(RDB$FIELDS.RDB$CHARACTER_LENGTH, RDB$FIELDS.RDB$FIELD_LENGTH / 4) || ')'
            WHEN 261 THEN 'BLOB' || ' SUB_TYPE ' || RDB$FIELDS.RDB$FIELD_SUB_TYPE || ' SEGMENT SIZE ' || RDB$FIELDS.RDB$SEGMENT_LENGTH
            ELSE '--UNKNOWN--' || RDB$FIELDS.RDB$FIELD_TYPE
          END PARAM_SQL_DATA_TYPE,
          TRIM(RDB$FIELDS.RDB$FIELD_NAME) DOMAIN_NAME,
          RDB$FIELDS.RDB$FIELD_TYPE DOMAIN_TYPE,
          RDB$FIELDS.RDB$CHARACTER_LENGTH DOMAIN_LENGTH,
          RDB$FIELDS.RDB$FIELD_SCALE DOMAIN_SCALE,
          RDB$FIELDS.RDB$FIELD_SUB_TYPE DOMAIN_SUB_TYPE,
          RDB$FIELDS.RDB$SEGMENT_LENGTH DOMAIN_SEGMENT_LENGTH,
          RDB$PROCEDURE_PARAMETERS.RDB$PARAMETER_NUMBER PARAMETER_NUMBER,
          RDB$FIELDS.RDB$CHARACTER_LENGTH DOMAIN_CHARACTER_LENGTH,
          RDB$PROCEDURE_PARAMETERS.RDB$DESCRIPTION PARAM_DESCRIPTION,
          RDB$PROCEDURE_PARAMETERS.RDB$DEFAULT_SOURCE FIELD_DEFAULT,
          RDB$FIELDS.RDB$FIELD_LENGTH FIELD_LENGTH,
          RDB$FIELDS.RDB$FIELD_PRECISION DOMAIN_PRECISION,
          RDB$PROCEDURE_PARAMETERS.RDB$PARAMETER_MECHANISM MECHANISM,
          TRIM(RDB$PROCEDURE_PARAMETERS.RDB$RELATION_NAME) || '.' || TRIM(RDB$PROCEDURE_PARAMETERS.RDB$FIELD_NAME) TYPE_OF_COLUMN,
          RDB$PROCEDURE_PARAMETERS.RDB$PARAMETER_NUMBER PARAM_POSITION
      FROM
          RDB$PROCEDURES
                INNER JOIN RDB$PROCEDURE_PARAMETERS ON RDB$PROCEDURE_PARAMETERS.RDB$PACKAGE_NAME IS NOT DISTINCT FROM RDB$PROCEDURES.RDB$PACKAGE_NAME AND
                      RDB$PROCEDURE_PARAMETERS.RDB$PROCEDURE_NAME = RDB$PROCEDURES.RDB$PROCEDURE_NAME
                INNER JOIN RDB$FIELDS ON RDB$FIELDS.RDB$FIELD_NAME = RDB$PROCEDURE_PARAMETERS.RDB$FIELD_SOURCE
      WHERE
          -- RDB$PROCEDURES.RDB$PACKAGE_NAME IS NOT DISTINCT FROM NULLIF(TRIM(:PARAM_PACKAGE_NAME), '') AND
          -- TRIM(RDB$PROCEDURES.RDB$PROCEDURE_NAME) = COALESCE(NULLIF(TRIM(:PARAM_PROCEDURE_NAME), ''), TRIM(RDB$PROCEDURES.RDB$PROCEDURE_NAME)) AND
          -- 2.0.1: parentesi attorno agli OR; prima, con package e procedura indicati (SQL_BUILDER),
          -- tornavano i parametri di tutte le procedure del package
          ((NULLIF(TRIM(:PARAM_PACKAGE_NAME), '') IS NULL) OR (TRIM(RDB$PROCEDURES.RDB$PACKAGE_NAME) = TRIM(:PARAM_PACKAGE_NAME))) AND
          ((NULLIF(TRIM(:PARAM_PROCEDURE_NAME), '') IS NULL) OR (TRIM(RDB$PROCEDURES.RDB$PROCEDURE_NAME) = TRIM(:PARAM_PROCEDURE_NAME))) AND
          (RDB$PROCEDURES.RDB$PACKAGE_NAME IS NULL OR (RDB$PROCEDURES.RDB$PACKAGE_NAME NOT CONTAINING '$' AND CAST(RDB$PROCEDURES.RDB$PACKAGE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$PROCEDURES.RDB$PROCEDURE_NAME IS NULL OR (RDB$PROCEDURES.RDB$PROCEDURE_NAME NOT CONTAINING '$' AND CAST(RDB$PROCEDURES.RDB$PROCEDURE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$PROCEDURES.RDB$PACKAGE_NAME,
          RDB$PROCEDURES.RDB$PROCEDURE_NAME,
          RDB$PROCEDURE_PARAMETERS.RDB$PARAMETER_TYPE,
          RDB$PROCEDURE_PARAMETERS.RDB$PARAMETER_NUMBER
      INTO
          :PROCEDURE_NAME,
          :PACKAGE_NAME,
          :PARAM_NAME,
          :PARAM_TYPE,
          :PARAM_SQL_DATA_TYPE,
          :DOMAIN_NAME,
          :DOMAIN_TYPE,
          :DOMAIN_LENGTH,
          :DOMAIN_SCALE,
          :DOMAIN_SUB_TYPE,
          :DOMAIN_SEGMENT_LENGTH,
          :PARAMETER_NUMBER,
          :DOMAIN_CHARACTER_LENGTH,
          :PARAM_DESCRIPTION,
          :FIELD_DEFAULT,
          :FIELD_LENGTH,
          :DOMAIN_PRECISION,
          :MECHANISM,
          :TYPE_OF_COLUMN,
          :PARAM_POSITION
    DO
    BEGIN

      -- buco firebird: per le view può ritornare una dimensione dei decimali errata
      IF (:DOMAIN_TYPE IN (8, 16)) THEN
        IF (COALESCE(:DOMAIN_SUB_TYPE, 0) <> 0) THEN
          IF (:DOMAIN_PRECISION = 0) THEN
          BEGIN
            DOMAIN_PRECISION = CASE :FIELD_LENGTH
                                 WHEN 2 THEN 5 + :DOMAIN_SCALE
                                 WHEN 4 THEN 10 + :DOMAIN_SCALE
                                 WHEN 8 THEN 20 + :DOMAIN_SCALE
                               END;
          END

      -- buco firebird: per le view può ritornare una dimensione char/varchar errata
      IF (:DOMAIN_TYPE IN (14, 37)) THEN -- char
        IF (DOMAIN_LENGTH IS NULL) THEN
          DOMAIN_LENGTH = :FIELD_LENGTH / COALESCE(:DOMAIN_CHARACTER_LENGTH, 4);

      PARAM_SQL_DATA_TYPE = CASE :DOMAIN_TYPE
                              WHEN 007 THEN 'SMALL'
                              WHEN 008 THEN IIF(COALESCE(:DOMAIN_SUB_TYPE, 0) = 0, 'INTEGER', 'NUMERIC(' || :DOMAIN_PRECISION || ',' || ABS(:DOMAIN_SCALE) || ')')
                              WHEN 010 THEN 'FLOAT'
                              WHEN 012 THEN 'DATE'
                              WHEN 013 THEN 'TIME'
                              WHEN 014 THEN 'CHAR(' ||(:DOMAIN_LENGTH) || ')'
                              WHEN 016 THEN IIF(COALESCE(:DOMAIN_SUB_TYPE, 0) = 0, 'BIGINT', 'NUMERIC(' || :DOMAIN_PRECISION || ',' || ABS(:DOMAIN_SCALE) || ')')
                              WHEN 023 THEN 'BOOLEAN'
                              WHEN 026 THEN 'INT128'
                              WHEN 027 THEN 'DOUBLE PRECISION'
                              WHEN 024 THEN 'DECFLOAT(16)'
                              WHEN 025 THEN 'DECFLOAT(34)'
                              WHEN 028 THEN 'TIME WITH TIME ZONE'
                              WHEN 029 THEN 'TIMESTAMP WITH TIME ZONE'
                              WHEN 035 THEN 'TIMESTAMP'
                              WHEN 037 THEN 'VARCHAR(' ||(:DOMAIN_LENGTH) || ')'
                              WHEN 261 THEN 'BLOB' || ' SUB_TYPE ' || :DOMAIN_SUB_TYPE || COALESCE(' SEGMENT SIZE ' || :DOMAIN_SEGMENT_LENGTH, '')
                              ELSE '--UNKNOWN--' || :DOMAIN_TYPE
                            END;

      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE AUTO_INCS
  RETURNS (
      TABLE_NAME    FB_IDENTIFIER,
      FIELD_NAME    FB_IDENTIFIER,
      SEQUENCE_NAME FB_IDENTIFIER,
      TRIGGER_NAME  FB_IDENTIFIER,
      TRIGGER_TYPE  STR_50)
  AS
  BEGIN
    FOR
      SELECT DISTINCT
          RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME AS TABLE_NAME,
          RDB$DEPENDENCIES.RDB$FIELD_NAME AS FIELD_NAME,
          SEQUENCE_DEPENDENCIES.RDB$DEPENDED_ON_NAME AS SEQUENCE_NAME,
          RDB$TRIGGERS.RDB$TRIGGER_NAME AS TRIGGER_NAME,
          CASE
            WHEN RDB$TRIGGERS.RDB$TRIGGER_TYPE = 1 THEN 'Before Insert'
            WHEN RDB$TRIGGERS.RDB$TRIGGER_TYPE = 3 THEN 'Before Update'
            WHEN RDB$TRIGGERS.RDB$TRIGGER_TYPE = 5 THEN 'Before Delete'
            WHEN RDB$TRIGGERS.RDB$TRIGGER_TYPE = 17 THEN 'Before Insert or Update'
            WHEN RDB$TRIGGERS.RDB$TRIGGER_TYPE = 25 THEN 'Before Insert or Delete'
            WHEN RDB$TRIGGERS.RDB$TRIGGER_TYPE = 113 THEN 'Before Insert/Update/Delete'
            ELSE 'Other Before (Type ' || RDB$TRIGGERS.RDB$TRIGGER_TYPE || ')'
          END AS TRIGGER_TYPE
      FROM
          RDB$DEPENDENCIES
                JOIN RDB$TRIGGERS ON RDB$DEPENDENCIES.RDB$DEPENDENT_NAME = RDB$TRIGGERS.RDB$TRIGGER_NAME
                JOIN RDB$DEPENDENCIES SEQUENCE_DEPENDENCIES ON RDB$TRIGGERS.RDB$TRIGGER_NAME = SEQUENCE_DEPENDENCIES.RDB$DEPENDENT_NAME
      WHERE
          -- 1. Il trigger dipende da una colonna di una tabella
          RDB$DEPENDENCIES.RDB$DEPENDED_ON_TYPE = 0 AND -- Relation (Table)
          RDB$DEPENDENCIES.RDB$FIELD_NAME IS NOT NULL AND
          -- 2. Lo stesso trigger dipende anche da una Sequence (Generator)
          SEQUENCE_DEPENDENCIES.RDB$DEPENDED_ON_TYPE = 14 AND -- Generator (Sequence)
          -- 3. Il trigger deve essere attivo e di tipo Before Insert (1)
          RDB$TRIGGERS.RDB$TRIGGER_TYPE IN (1, 17, 113) AND -- BEFORE INSERT
          RDB$TRIGGERS.RDB$TRIGGER_INACTIVE = 0
      ORDER BY
          RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME,
          RDB$DEPENDENCIES.RDB$FIELD_NAME
      INTO
          :TABLE_NAME,
          :FIELD_NAME,
          :SEQUENCE_NAME,
          :TRIGGER_NAME,
          :TRIGGER_TYPE
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  -- deroga regole-sql: routine della 3.0.0 invariata, letta con SELECT da zMetadata.Loader
  PROCEDURE OBJECTS_HIERARCHY (
      PARAM_TABLE_NAME FB_IDENTIFIER)
  RETURNS (
      LEVEL FB_IDENTIFIER,
      TABLE_MASTER  FB_IDENTIFIER,
      TABLE_NAME    FB_IDENTIFIER,
      FK_NAME       FB_IDENTIFIER,
      PATH          STR_1000)
  AS
  BEGIN
    FOR
        WITH RECURSIVE DIPENDENZE (LEVEL, TABLE_MASTER, TABLE_NAME, FK_NAME, PATH)
        AS (
        -- Caso base: dipendenze dirette da OBJECTS
        SELECT
            1 LEVEL,
            TRIM(RC2.RDB$RELATION_NAME) TABLE_MASTER,
            TRIM(RC1.RDB$RELATION_NAME) TABLE_NAME,
            TRIM(RC1.RDB$CONSTRAINT_NAME) FK_NAME,
            CAST(TRIM(RC1.RDB$RELATION_NAME) AS VARCHAR(1000)) PATH
        FROM
            RDB$RELATION_CONSTRAINTS RC1
                  INNER JOIN RDB$REF_CONSTRAINTS REF ON RC1.RDB$CONSTRAINT_NAME = REF.RDB$CONSTRAINT_NAME
                  INNER JOIN RDB$RELATION_CONSTRAINTS RC2 ON REF.RDB$CONST_NAME_UQ = RC2.RDB$CONSTRAINT_NAME
        WHERE
            RC1.RDB$CONSTRAINT_TYPE = 'FOREIGN KEY' AND
            TRIM(RC2.RDB$RELATION_NAME) = 'OBJECTS' AND
            -- Verifica che TUTTE le colonne della FK siano nella PK
            NOT EXISTS(SELECT
                           1
                       FROM
                           RDB$INDICES IDX_FK
                                 INNER JOIN RDB$INDEX_SEGMENTS ISEG_FK ON ISEG_FK.RDB$INDEX_NAME = IDX_FK.RDB$INDEX_NAME
                       WHERE
                           IDX_FK.RDB$INDEX_NAME = RC1.RDB$INDEX_NAME AND
                           NOT EXISTS(SELECT
                                          1
                                      FROM
                                          RDB$RELATION_CONSTRAINTS RC_PK
                                                INNER JOIN RDB$INDICES IDX_PK ON IDX_PK.RDB$INDEX_NAME = RC_PK.RDB$INDEX_NAME
                                                INNER JOIN RDB$INDEX_SEGMENTS ISEG_PK ON ISEG_PK.RDB$INDEX_NAME = IDX_PK.RDB$INDEX_NAME
                                      WHERE
                                          RC_PK.RDB$RELATION_NAME = RC1.RDB$RELATION_NAME AND
                                          RC_PK.RDB$CONSTRAINT_TYPE = 'PRIMARY KEY' AND
                                          ISEG_PK.RDB$FIELD_NAME = ISEG_FK.RDB$FIELD_NAME))
        UNION ALL
        -- Caso ricorsivo: dipendenze indirette
        SELECT
            DEP.LEVEL + 1 LEVEL,
            TRIM(RC2.RDB$RELATION_NAME) TABLE_MASTER,
            TRIM(RC1.RDB$RELATION_NAME) TABLE_NAME,
            TRIM(RC1.RDB$CONSTRAINT_NAME) FK_NAME,
            CAST(DEP.PATH || ' -> ' || TRIM(RC1.RDB$RELATION_NAME) AS VARCHAR(1000)) PATH
        FROM
            DIPENDENZE DEP
                  INNER JOIN RDB$RELATION_CONSTRAINTS RC1 ON TRIM(RC1.RDB$RELATION_NAME) != DEP.TABLE_MASTER
                  INNER JOIN RDB$REF_CONSTRAINTS REF ON RC1.RDB$CONSTRAINT_NAME = REF.RDB$CONSTRAINT_NAME
                  INNER JOIN RDB$RELATION_CONSTRAINTS RC2 ON REF.RDB$CONST_NAME_UQ = RC2.RDB$CONSTRAINT_NAME
        WHERE
            RC1.RDB$CONSTRAINT_TYPE = 'FOREIGN KEY' AND
            TRIM(RC2.RDB$RELATION_NAME) = DEP.TABLE_NAME AND
            -- OTTIMIZZAZIONE: smetti di espandere quando hai trovato il target
            (:PARAM_TABLE_NAME IS NULL OR
            DEP.TABLE_NAME != :PARAM_TABLE_NAME) AND
            DEP.LEVEL < 10 AND
            -- Evita cicli: la tabella non deve essere già nel percorso
            DEP.PATH NOT CONTAINING TRIM(RC1.RDB$RELATION_NAME) AND
            -- Verifica che TUTTE le colonne della FK siano nella PK
            NOT EXISTS(SELECT
                           1
                       FROM
                           RDB$INDICES IDX_FK
                                 INNER JOIN RDB$INDEX_SEGMENTS ISEG_FK ON ISEG_FK.RDB$INDEX_NAME = IDX_FK.RDB$INDEX_NAME
                       WHERE
                           IDX_FK.RDB$INDEX_NAME = RC1.RDB$INDEX_NAME AND
                           NOT EXISTS(SELECT
                                          1
                                      FROM
                                          RDB$RELATION_CONSTRAINTS RC_PK
                                                INNER JOIN RDB$INDICES IDX_PK ON IDX_PK.RDB$INDEX_NAME = RC_PK.RDB$INDEX_NAME
                                                INNER JOIN RDB$INDEX_SEGMENTS ISEG_PK ON ISEG_PK.RDB$INDEX_NAME = IDX_PK.RDB$INDEX_NAME
                                      WHERE
                                          RC_PK.RDB$RELATION_NAME = RC1.RDB$RELATION_NAME AND
                                          RC_PK.RDB$CONSTRAINT_TYPE = 'PRIMARY KEY' AND
                                          ISEG_PK.RDB$FIELD_NAME = ISEG_FK.RDB$FIELD_NAME)))
        -------------------------------------------
        -------------------------------------------
        -------------------------------------------
        -------------------------------------------
        -------------------------------------------
        SELECT DISTINCT
          DIPENDENZE.LEVEL,
          DIPENDENZE.TABLE_NAME,
          DIPENDENZE.TABLE_MASTER,
          DIPENDENZE.FK_NAME,
          DIPENDENZE.PATH
      FROM
          DIPENDENZE
      WHERE
          :PARAM_TABLE_NAME IS NULL OR
          DIPENDENZE.TABLE_NAME = :PARAM_TABLE_NAME
      ORDER BY
          DIPENDENZE.LEVEL,
          DIPENDENZE.TABLE_MASTER
      INTO
          :LEVEL, :TABLE_NAME, :TABLE_MASTER, :FK_NAME, :PATH
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  -- 3.0.0 (2026-11-13): routine nuove.
  ------------------------------------------------------------------------------------------------------------------------

  FUNCTION VERSION
  RETURNS STR_20
  AS
  BEGIN
    -- ZC 27.11.2026: 3.2.0, stessa uscita letta piu' in fretta
    -- ZC 26.11.2026: 3.1.0, routine DEPENDENCIES
    RETURN '3.2.0';
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  -- deroga regole-sql: routine della 3.0.0 invariata, letta con SELECT da zFb.Session
  PROCEDURE OBJECT_SOURCE (
      PARAM_OBJECT_TYPE  STR_20,
      PARAM_PACKAGE_NAME FB_IDENTIFIER,
      PARAM_OBJECT_NAME  FB_IDENTIFIER)
  RETURNS (
      OBJECT_SOURCE MEMO)
  AS
  BEGIN
    OBJECT_SOURCE = NULL;

    IF (:PARAM_OBJECT_TYPE = 'PROCEDURE') THEN
      OBJECT_SOURCE = (SELECT
                           RDB$PROCEDURES.RDB$PROCEDURE_SOURCE
                       FROM
                           RDB$PROCEDURES
                       WHERE
                           RDB$PROCEDURES.RDB$PACKAGE_NAME IS NOT DISTINCT FROM NULLIF(TRIM(:PARAM_PACKAGE_NAME), '') AND
                           RDB$PROCEDURES.RDB$PROCEDURE_NAME = TRIM(:PARAM_OBJECT_NAME));
    ELSE
    IF (:PARAM_OBJECT_TYPE = 'FUNCTION') THEN
      OBJECT_SOURCE = (SELECT
                           RDB$FUNCTIONS.RDB$FUNCTION_SOURCE
                       FROM
                           RDB$FUNCTIONS
                       WHERE
                           RDB$FUNCTIONS.RDB$PACKAGE_NAME IS NOT DISTINCT FROM NULLIF(TRIM(:PARAM_PACKAGE_NAME), '') AND
                           RDB$FUNCTIONS.RDB$FUNCTION_NAME = TRIM(:PARAM_OBJECT_NAME));
    ELSE
    IF (:PARAM_OBJECT_TYPE = 'VIEW') THEN
      OBJECT_SOURCE = (SELECT
                           RDB$RELATIONS.RDB$VIEW_SOURCE
                       FROM
                           RDB$RELATIONS
                       WHERE
                           RDB$RELATIONS.RDB$RELATION_NAME = TRIM(:PARAM_OBJECT_NAME));
    ELSE
    IF (:PARAM_OBJECT_TYPE = 'TRIGGER') THEN
      OBJECT_SOURCE = (SELECT
                           RDB$TRIGGERS.RDB$TRIGGER_SOURCE
                       FROM
                           RDB$TRIGGERS
                       WHERE
                           RDB$TRIGGERS.RDB$TRIGGER_NAME = TRIM(:PARAM_OBJECT_NAME));
    ELSE
    IF (:PARAM_OBJECT_TYPE = 'PACKAGE_HEADER') THEN
      OBJECT_SOURCE = (SELECT
                           RDB$PACKAGES.RDB$PACKAGE_HEADER_SOURCE
                       FROM
                           RDB$PACKAGES
                       WHERE
                           RDB$PACKAGES.RDB$PACKAGE_NAME = TRIM(:PARAM_OBJECT_NAME));
    ELSE
    IF (:PARAM_OBJECT_TYPE = 'PACKAGE_BODY') THEN
      OBJECT_SOURCE = (SELECT
                           RDB$PACKAGES.RDB$PACKAGE_BODY_SOURCE
                       FROM
                           RDB$PACKAGES
                       WHERE
                           RDB$PACKAGES.RDB$PACKAGE_NAME = TRIM(:PARAM_OBJECT_NAME));

    SUSPEND;
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE SEQUENCE_DETAILS
  RETURNS (
      GENERATOR_NAME  FB_IDENTIFIER,
      INITIAL_VALUE   INTERO,
      INCREMENT_VALUE INTERO,
      DESCRIPTION     STR_4000)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$GENERATORS.RDB$GENERATOR_NAME),
          RDB$GENERATORS.RDB$INITIAL_VALUE,
          RDB$GENERATORS.RDB$GENERATOR_INCREMENT,
          RDB$GENERATORS.RDB$DESCRIPTION
      FROM
          RDB$GENERATORS
      WHERE
          COALESCE(RDB$GENERATORS.RDB$SYSTEM_FLAG, 0) <> 1 AND
          (RDB$GENERATORS.RDB$GENERATOR_NAME IS NULL OR (RDB$GENERATORS.RDB$GENERATOR_NAME NOT CONTAINING '$' AND CAST(RDB$GENERATORS.RDB$GENERATOR_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$GENERATORS.RDB$GENERATOR_NAME
      INTO
          :GENERATOR_NAME,
          :INITIAL_VALUE,
          :INCREMENT_VALUE,
          :DESCRIPTION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE EXCEPTIONS
  RETURNS (
      EXCEPTION_NAME    FB_IDENTIFIER,
      EXCEPTION_NUMBER  INTERO,
      EXCEPTION_MESSAGE STR_4000,
      DESCRIPTION       STR_4000)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$EXCEPTIONS.RDB$EXCEPTION_NAME),
          RDB$EXCEPTIONS.RDB$EXCEPTION_NUMBER,
          RDB$EXCEPTIONS.RDB$MESSAGE,
          RDB$EXCEPTIONS.RDB$DESCRIPTION
      FROM
          RDB$EXCEPTIONS
      WHERE
          COALESCE(RDB$EXCEPTIONS.RDB$SYSTEM_FLAG, 0) = 0 AND
          (RDB$EXCEPTIONS.RDB$EXCEPTION_NAME IS NULL OR (RDB$EXCEPTIONS.RDB$EXCEPTION_NAME NOT CONTAINING '$' AND CAST(RDB$EXCEPTIONS.RDB$EXCEPTION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$EXCEPTIONS.RDB$EXCEPTION_NAME
      INTO
          :EXCEPTION_NAME,
          :EXCEPTION_NUMBER,
          :EXCEPTION_MESSAGE,
          :DESCRIPTION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE ROLES
  RETURNS (
      ROLE_NAME   FB_IDENTIFIER,
      OWNER_NAME  FB_IDENTIFIER,
      DESCRIPTION STR_4000)
  AS
  BEGIN
    FOR
      SELECT
          TRIM(RDB$ROLES.RDB$ROLE_NAME),
          TRIM(RDB$ROLES.RDB$OWNER_NAME),
          RDB$ROLES.RDB$DESCRIPTION
      FROM
          RDB$ROLES
      WHERE
          COALESCE(RDB$ROLES.RDB$SYSTEM_FLAG, 0) = 0
      ORDER BY
          RDB$ROLES.RDB$ROLE_NAME
      INTO
          :ROLE_NAME,
          :OWNER_NAME,
          :DESCRIPTION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE OBJECT_PRIVILEGES (
      PARAM_OBJECT_NAME FB_IDENTIFIER)
  RETURNS (
      OBJECT_NAME  FB_IDENTIFIER,
      OBJECT_TYPE  SMALL,
      FIELD_NAME   FB_IDENTIFIER,
      USER_NAME    FB_IDENTIFIER,
      USER_TYPE    SMALL,
      GRANTOR      FB_IDENTIFIER,
      PRIVILEGE    STR_20,
      GRANT_OPTION SMALL)
  AS
  BEGIN
    -- i permessi impliciti del proprietario (SYSDBA e il creatore dell'oggetto) non
    -- si escludono: servono al confronto dei GRANT fra due database
    FOR
      SELECT
          TRIM(RDB$USER_PRIVILEGES.RDB$RELATION_NAME),
          RDB$USER_PRIVILEGES.RDB$OBJECT_TYPE,
          TRIM(RDB$USER_PRIVILEGES.RDB$FIELD_NAME),
          TRIM(RDB$USER_PRIVILEGES.RDB$USER),
          RDB$USER_PRIVILEGES.RDB$USER_TYPE,
          TRIM(RDB$USER_PRIVILEGES.RDB$GRANTOR),
          TRIM(RDB$USER_PRIVILEGES.RDB$PRIVILEGE),
          RDB$USER_PRIVILEGES.RDB$GRANT_OPTION
      FROM
          RDB$USER_PRIVILEGES
      WHERE
          (NULLIF(TRIM(:PARAM_OBJECT_NAME), '') IS NULL OR
          RDB$USER_PRIVILEGES.RDB$RELATION_NAME = TRIM(:PARAM_OBJECT_NAME)) AND
          (RDB$USER_PRIVILEGES.RDB$RELATION_NAME IS NULL OR (RDB$USER_PRIVILEGES.RDB$RELATION_NAME NOT CONTAINING '$' AND CAST(RDB$USER_PRIVILEGES.RDB$RELATION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      ORDER BY
          RDB$USER_PRIVILEGES.RDB$RELATION_NAME,
          RDB$USER_PRIVILEGES.RDB$USER,
          RDB$USER_PRIVILEGES.RDB$PRIVILEGE,
          RDB$USER_PRIVILEGES.RDB$FIELD_NAME
      INTO
          :OBJECT_NAME,
          :OBJECT_TYPE,
          :FIELD_NAME,
          :USER_NAME,
          :USER_TYPE,
          :GRANTOR,
          :PRIVILEGE,
          :GRANT_OPTION
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE CHARACTER_SETS
  RETURNS (
      CHARACTER_SET_ID     SMALL,
      CHARACTER_SET_NAME   FB_IDENTIFIER,
      DEFAULT_COLLATE_NAME FB_IDENTIFIER,
      BYTES_PER_CHARACTER  SMALL,
      SYSTEM_FLAG          SMALL)
  AS
  BEGIN
    FOR
      SELECT
          RDB$CHARACTER_SETS.RDB$CHARACTER_SET_ID,
          TRIM(RDB$CHARACTER_SETS.RDB$CHARACTER_SET_NAME),
          TRIM(RDB$CHARACTER_SETS.RDB$DEFAULT_COLLATE_NAME),
          RDB$CHARACTER_SETS.RDB$BYTES_PER_CHARACTER,
          COALESCE(RDB$CHARACTER_SETS.RDB$SYSTEM_FLAG, 0)
      FROM
          RDB$CHARACTER_SETS
      ORDER BY
          RDB$CHARACTER_SETS.RDB$CHARACTER_SET_NAME
      INTO
          :CHARACTER_SET_ID,
          :CHARACTER_SET_NAME,
          :DEFAULT_COLLATE_NAME,
          :BYTES_PER_CHARACTER,
          :SYSTEM_FLAG
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE COLLATIONS
  RETURNS (
      COLLATION_ID         SMALL,
      COLLATION_NAME       FB_IDENTIFIER,
      CHARACTER_SET_ID     SMALL,
      CHARACTER_SET_NAME   FB_IDENTIFIER,
      BASE_COLLATION_NAME  FB_IDENTIFIER,
      SPECIFIC_ATTRIBUTES  MEMO,
      COLLATION_ATTRIBUTES SMALL,
      SYSTEM_FLAG          SMALL)
  AS
  BEGIN
    FOR
      SELECT
          RDB$COLLATIONS.RDB$COLLATION_ID,
          TRIM(RDB$COLLATIONS.RDB$COLLATION_NAME),
          RDB$COLLATIONS.RDB$CHARACTER_SET_ID,
          TRIM(RDB$CHARACTER_SETS.RDB$CHARACTER_SET_NAME),
          TRIM(RDB$COLLATIONS.RDB$BASE_COLLATION_NAME),
          RDB$COLLATIONS.RDB$SPECIFIC_ATTRIBUTES,
          RDB$COLLATIONS.RDB$COLLATION_ATTRIBUTES,
          COALESCE(RDB$COLLATIONS.RDB$SYSTEM_FLAG, 0)
      FROM
          RDB$COLLATIONS
                LEFT OUTER JOIN RDB$CHARACTER_SETS ON RDB$CHARACTER_SETS.RDB$CHARACTER_SET_ID = RDB$COLLATIONS.RDB$CHARACTER_SET_ID
      ORDER BY
          RDB$CHARACTER_SETS.RDB$CHARACTER_SET_NAME,
          RDB$COLLATIONS.RDB$COLLATION_NAME
      INTO
          :COLLATION_ID,
          :COLLATION_NAME,
          :CHARACTER_SET_ID,
          :CHARACTER_SET_NAME,
          :BASE_COLLATION_NAME,
          :SPECIFIC_ATTRIBUTES,
          :COLLATION_ATTRIBUTES,
          :SYSTEM_FLAG
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  PROCEDURE ROUTINE_DETAILS
  RETURNS (
      ROUTINE_TYPE       STR_20,
      PACKAGE_NAME       FB_IDENTIFIER,
      ROUTINE_NAME       FB_IDENTIFIER,
      ENGINE_NAME        FB_IDENTIFIER,
      ENTRY_POINT        STR_255,
      SQL_SECURITY       TRUE_FALSE,
      DETERMINISTIC_FLAG TRUE_FALSE)
  AS
  BEGIN
    FOR
      SELECT
          CAST('PROCEDURE' AS STR_20),
          TRIM(RDB$PROCEDURES.RDB$PACKAGE_NAME),
          TRIM(RDB$PROCEDURES.RDB$PROCEDURE_NAME),
          TRIM(RDB$PROCEDURES.RDB$ENGINE_NAME),
          TRIM(RDB$PROCEDURES.RDB$ENTRYPOINT),
          RDB$PROCEDURES.RDB$SQL_SECURITY,
          CAST(NULL AS TRUE_FALSE)
      FROM
          RDB$PROCEDURES
      WHERE
          COALESCE(RDB$PROCEDURES.RDB$SYSTEM_FLAG, 0) = 0 AND
          (RDB$PROCEDURES.RDB$PACKAGE_NAME IS NULL OR (RDB$PROCEDURES.RDB$PACKAGE_NAME NOT CONTAINING '$' AND CAST(RDB$PROCEDURES.RDB$PACKAGE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$PROCEDURES.RDB$PROCEDURE_NAME IS NULL OR (RDB$PROCEDURES.RDB$PROCEDURE_NAME NOT CONTAINING '$' AND CAST(RDB$PROCEDURES.RDB$PROCEDURE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      UNION ALL
      SELECT
          CAST('FUNCTION' AS STR_20),
          TRIM(RDB$FUNCTIONS.RDB$PACKAGE_NAME),
          TRIM(RDB$FUNCTIONS.RDB$FUNCTION_NAME),
          TRIM(RDB$FUNCTIONS.RDB$ENGINE_NAME),
          TRIM(RDB$FUNCTIONS.RDB$ENTRYPOINT),
          RDB$FUNCTIONS.RDB$SQL_SECURITY,
          RDB$FUNCTIONS.RDB$DETERMINISTIC_FLAG = 1
      FROM
          RDB$FUNCTIONS
      WHERE
          COALESCE(RDB$FUNCTIONS.RDB$SYSTEM_FLAG, 0) = 0 AND
          (RDB$FUNCTIONS.RDB$PACKAGE_NAME IS NULL OR (RDB$FUNCTIONS.RDB$PACKAGE_NAME NOT CONTAINING '$' AND CAST(RDB$FUNCTIONS.RDB$PACKAGE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$FUNCTIONS.RDB$FUNCTION_NAME IS NULL OR (RDB$FUNCTIONS.RDB$FUNCTION_NAME NOT CONTAINING '$' AND CAST(RDB$FUNCTIONS.RDB$FUNCTION_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      INTO
          :ROUTINE_TYPE,
          :PACKAGE_NAME,
          :ROUTINE_NAME,
          :ENGINE_NAME,
          :ENTRY_POINT,
          :SQL_SECURITY,
          :DETERMINISTIC_FLAG
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

  -- ZC 26.11.2026: 3.1.0. I campi calcolati compaiono in RDB$DEPENDENCIES con il
  -- dominio interno (RDB$nnn) come oggetto dipendente: si risale alla tabella e alla
  -- colonna da RDB$RELATION_FIELDS.RDB$FIELD_SOURCE, altrimenti FILTER_OK li
  -- scarterebbe con gli oggetti di sistema.
  PROCEDURE DEPENDENCIES
  RETURNS (
      DEPENDENT_NAME       FB_IDENTIFIER,
      DEPENDENT_TYPE       SMALL,
      DEPENDENT_FIELD_NAME FB_IDENTIFIER,
      DEPENDED_ON_NAME     FB_IDENTIFIER,
      DEPENDED_ON_TYPE     SMALL,
      FIELD_NAME           FB_IDENTIFIER,
      PACKAGE_NAME         FB_IDENTIFIER)
  AS
  BEGIN
    FOR
      SELECT DISTINCT
          TRIM(COALESCE(RDB$RELATION_FIELDS.RDB$RELATION_NAME, RDB$DEPENDENCIES.RDB$DEPENDENT_NAME)),
          RDB$DEPENDENCIES.RDB$DEPENDENT_TYPE,
          TRIM(RDB$RELATION_FIELDS.RDB$FIELD_NAME),
          TRIM(RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME),
          RDB$DEPENDENCIES.RDB$DEPENDED_ON_TYPE,
          TRIM(RDB$DEPENDENCIES.RDB$FIELD_NAME),
          TRIM(RDB$DEPENDENCIES.RDB$PACKAGE_NAME)
      FROM
          RDB$DEPENDENCIES
                LEFT OUTER JOIN RDB$RELATION_FIELDS ON RDB$DEPENDENCIES.RDB$DEPENDENT_TYPE = 3 AND
                      RDB$RELATION_FIELDS.RDB$FIELD_SOURCE = RDB$DEPENDENCIES.RDB$DEPENDENT_NAME
      WHERE
          (RDB$DEPENDENCIES.RDB$DEPENDENT_TYPE <> 3 OR
          RDB$RELATION_FIELDS.RDB$RELATION_NAME IS NOT NULL) AND
          (COALESCE(RDB$RELATION_FIELDS.RDB$RELATION_NAME, RDB$DEPENDENCIES.RDB$DEPENDENT_NAME) IS NULL OR (COALESCE(RDB$RELATION_FIELDS.RDB$RELATION_NAME, RDB$DEPENDENCIES.RDB$DEPENDENT_NAME) NOT CONTAINING '$' AND CAST(COALESCE(RDB$RELATION_FIELDS.RDB$RELATION_NAME, RDB$DEPENDENCIES.RDB$DEPENDENT_NAME) AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME IS NULL OR (RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME NOT CONTAINING '$' AND CAST(RDB$DEPENDENCIES.RDB$DEPENDED_ON_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_')) AND
          (RDB$DEPENDENCIES.RDB$PACKAGE_NAME IS NULL OR (RDB$DEPENDENCIES.RDB$PACKAGE_NAME NOT CONTAINING '$' AND CAST(RDB$DEPENDENCIES.RDB$PACKAGE_NAME AS FB_IDENTIFIER) NOT STARTING WITH 'AAA_'))
      INTO
          :DEPENDENT_NAME,
          :DEPENDENT_TYPE,
          :DEPENDENT_FIELD_NAME,
          :DEPENDED_ON_NAME,
          :DEPENDED_ON_TYPE,
          :FIELD_NAME,
          :PACKAGE_NAME
    DO
    BEGIN
      SUSPEND;
    END
  END

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------

------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------------------------------
END^

SET TERM ; ^

COMMIT;
