// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.Security;

// Utenti del server Firebird (fase 5, terza parte dell'architettura
// riusabile): lettura da SEC$USERS, istruzioni CREATE USER, ALTER USER e
// COMMENT ON USER, e un editor senza interfaccia (TzFbUserEditor) che tiene
// la copia modificata di un utente e la compila con l'esecutore della
// sessione.
//
// Gli utenti non sono metadati del database ma del database di sicurezza:
// non entrano nel modello TzMetadata (che Gesty e WT salvano su file) e non
// passano per TzFbObjectEditor, il cui ciclo (copia nel modello, rilettura
// con META, ReloadObject) non si adatta senza forzature. SEC$USERS si legge
// direttamente, come le MON$ del monitor: sono dati del server, non
// metadati (analisi, sezione 2.2, riga zFb.Security).
//
// I ruoli concessi a un utente sono metadati del database e si leggono con
// META.OBJECT_PRIVILEGES (package META 3.0.0): per questo gli utenti
// compaiono solo dove il package e' alla 3.0.0 (Available).
//
// LA PASSWORD NON SI MOSTRA E NON SI REGISTRA: l'editor la tiene solo in
// memoria fino alla compilazione, le istruzioni da mostrare (Ddl) hanno
// asterischi al suo posto, durante la compilazione i messaggi
// dell'esecutore sono spenti e l'eventuale testo d'errore viene ripulito.
// Dal server la password non si legge mai: un utente esistente cambia
// password solo se ne viene scritta una nuova.
//
// Dal 2026-11-14 (fase 6e) anche i permessi: lettura di quelli concessi a
// un destinatario e script di GRANT o REVOKE in blocco su tutti gli oggetti
// (GranteePrivilegesSql, PrivilegesScript), presi da zFbExpert.Child.Grants
// e passati al package META. La parte visiva e' TzFbSecurityFrame di
// zFb.SecurityFrame.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  zFb.Session;

type
  TzFbUser = class
  public
    Name: string;
    FirstName: string;
    MiddleName: string;
    LastName: string;
    Active: Boolean;
    // ruolo RDB$ADMIN nel database di sicurezza (gestione degli utenti)
    Admin: Boolean;
    // gestore degli utenti (Srp, Legacy_UserManager): lo stesso nome puo'
    // esistere una volta per gestore
    Plugin: string;
    Description: string;
    constructor Create;
    procedure Assign(Source: TzFbUser);
    function SameAs(Other: TzFbUser): Boolean;
  end;

  TzFbUserList = TObjectList<TzFbUser>;

  TzFbSecurity = class
  public const
    PasswordMask = '********';
  public
    // Gli utenti si mostrano solo con META 3.0.0: i loro ruoli si leggono
    // con META.OBJECT_PRIVILEGES.
    class function Available(Session: TzFbSession): Boolean; static;

    // Utenti visibili al collegamento (un utente senza diritti di
    // amministrazione vede solo se stesso), in ordine di nome.
    class procedure ReadUsers(Session: TzFbSession; List: TzFbUserList); static;

    // Utente con quel nome (e quel gestore, se indicato); nil se non c'e'.
    class function ReadUser(Session: TzFbSession; const Name, Plugin: string): TzFbUser; static;

    // Ruoli concessi all'utente :NOME, per una griglia in sola lettura.
    class function UserRolesSql: string; static;

    // Nome fra virgolette solo quando serve (minuscole, spazi, simboli).
    class function QuoteName(const Name: string): string; static;
    class function QuoteText(const Text: string): string; static;

    // Istruzioni per creare l'utente o per portare Original a Modified.
    // Password vuota = nessuna clausola PASSWORD (obbligatoria per CREATE).
    class function CreateUserDdl(User: TzFbUser; const Password: string): string; static;
    class function AlterUserDdl(Original, Modified: TzFbUser; const Password: string): string; static;
    class function CommentDdl(User: TzFbUser): string; static;

    // Permessi (dal 2026-11-14, fase 6e): parte nata da
    // zFbExpert.Child.Grants. Si leggono con META.OBJECT_PRIVILEGES e con le
    // routine di elenco di META, quindi anche questi solo con Available.
    //
    // Permessi concessi al destinatario :DESTINATARIO, per una griglia in
    // sola lettura.
    class function GranteePrivilegesSql: string; static;

    // Script con un GRANT (Grant vero) o un REVOKE per ogni tabella, vista,
    // procedura, funzione e package fuori dai package, generatore, eccezione
    // e dominio del database, verso o da Grantee. Si legge in una
    // transazione propria e breve; lo script NON si esegue: va letto prima.
    class function PrivilegesScript(Session: TzFbSession; const Grantee: string; const Grant: Boolean): string; static;
  end;

  TzFbUserEditorState = (uesPulito, uesModificato, uesErrore);

  // Copia modificabile di un utente. Open con il nome vuoto prepara un
  // utente nuovo (nome e gestore si scrivono nella copia).
  TzFbUserEditor = class(TComponent)
  private
    FSession: TzFbSession;
    FOriginal: TzFbUser;
    FModified: TzFbUser;
    FPassword: string;
    FState: TzFbUserEditorState;
    FErrorText: string;
    FOnStateChanged: TNotifyEvent;
    procedure SetState(const Value: TzFbUserEditorState);
    function BuildDdl(const Password: string): string;
    function HidePassword(const Text: string): string;
    function GetIsNew: Boolean;
  public
    destructor Destroy; override;

    // Name vuoto = utente nuovo. Solleva un'eccezione se l'utente non c'e'.
    procedure Open(Session: TzFbSession; const Name: string);

    // Da chiamare dopo ogni modifica della copia.
    procedure Changed;
    procedure Revert;

    // Rilegge l'utente dal server, scartando le modifiche.
    procedure Reload;

    procedure SetPassword(const Value: string);
    function HasPassword: Boolean;

    // Istruzioni che Compile eseguira', con la password nascosta.
    function Ddl: string;

    // Esegue le istruzioni in una transazione. False = errore (ErrorText).
    function Compile: Boolean;

    property Session: TzFbSession read FSession;
    property Original: TzFbUser read FOriginal;
    property Modified: TzFbUser read FModified;
    property IsNew: Boolean read GetIsNew;
    property State: TzFbUserEditorState read FState;
    property ErrorText: string read FErrorText;
    property OnStateChanged: TNotifyEvent read FOnStateChanged write FOnStateChanged;
  end;

function UserEditorStateCaption(State: TzFbUserEditorState): string;

implementation

uses
  System.StrUtils,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  FireDAC.Comp.Client,
  zFb.Script.Executor;

const
  SqlUsers = 'SELECT' + sLineBreak + //
    '    SEC$USERS.SEC$USER_NAME,' + sLineBreak + //
    '    SEC$USERS.SEC$FIRST_NAME,' + sLineBreak + //
    '    SEC$USERS.SEC$MIDDLE_NAME,' + sLineBreak + //
    '    SEC$USERS.SEC$LAST_NAME,' + sLineBreak + //
    '    SEC$USERS.SEC$ACTIVE,' + sLineBreak + //
    '    SEC$USERS.SEC$ADMIN,' + sLineBreak + //
    '    SEC$USERS.SEC$DESCRIPTION,' + sLineBreak + //
    '    SEC$USERS.SEC$PLUGIN' + sLineBreak + //
    'FROM' + sLineBreak + //
    '    SEC$USERS' + sLineBreak + //
    'ORDER BY' + sLineBreak + //
    '    SEC$USERS.SEC$USER_NAME,' + sLineBreak + //
    '    SEC$USERS.SEC$PLUGIN';

  // RDB$USER_TYPE 8 = utente; GRANT_OPTION 2 = WITH ADMIN OPTION
  SqlUserRoles = 'SELECT' + sLineBreak + //
    '    OBJECT_NAME AS RUOLO,' + sLineBreak + //
    '    CASE WHEN GRANT_OPTION = 2 THEN ''Si'' ELSE '''' END AS CON_ADMIN_OPTION,' + sLineBreak + //
    '    GRANTOR AS CONCESSO_DA' + sLineBreak + //
    'FROM' + sLineBreak + //
    '    META.OBJECT_PRIVILEGES(NULL)' + sLineBreak + //
    'WHERE' + sLineBreak + //
    '    PRIVILEGE = ''M'' AND' + sLineBreak + //
    '    USER_TYPE = 8 AND' + sLineBreak + //
    '    USER_NAME = :NOME' + sLineBreak + //
    'ORDER BY' + sLineBreak + //
    '    OBJECT_NAME';

  // META.OBJECT_PRIVILEGES dalla 3.0.0
  SecurityVersion = '3.0.0';

  // Codici di OBJECT_TYPE e di PRIVILEGE come in RDB$USER_PRIVILEGES (letti
  // da un database reale, non dedotti): S I U D R sulle relazioni, X su
  // procedure, funzioni e package, G (usage) su domini, generatori,
  // eccezioni, insiemi di caratteri e collazioni, M sui ruoli.
  // GRANT_OPTION 1 = WITH GRANT OPTION, 2 = WITH ADMIN OPTION (ruoli).
  // META.OBJECT_PRIVILEGES salta gli oggetti con il $ nel nome: i permessi
  // di sola lettura che Firebird da' a PUBLIC sulle tabelle di sistema non
  // compaiono.
  SqlGranteePrivileges = 'SELECT' + sLineBreak + //
    '    USER_NAME AS DESTINATARIO,' + sLineBreak + //
    '    OBJECT_NAME AS OGGETTO,' + sLineBreak + //
    '    CASE OBJECT_TYPE' + sLineBreak + //
    '        WHEN 0 THEN ''Tabella o vista'' WHEN 5 THEN ''Procedura'' WHEN 7 THEN ''Eccezione''' + sLineBreak + //
    '        WHEN 9 THEN ''Dominio'' WHEN 11 THEN ''Insieme di caratteri'' WHEN 13 THEN ''Ruolo''' + sLineBreak + //
    '        WHEN 14 THEN ''Generatore'' WHEN 15 THEN ''Funzione'' WHEN 17 THEN ''Collazione''' + sLineBreak + //
    '        WHEN 18 THEN ''Package''' + sLineBreak + //
    '        ELSE ''Tipo '' || OBJECT_TYPE' + sLineBreak + //
    '    END AS TIPO_OGGETTO,' + sLineBreak + //
    '    CASE PRIVILEGE' + sLineBreak + //
    '        WHEN ''S'' THEN ''SELECT'' WHEN ''I'' THEN ''INSERT'' WHEN ''U'' THEN ''UPDATE''' + sLineBreak + //
    '        WHEN ''D'' THEN ''DELETE'' WHEN ''R'' THEN ''REFERENCES'' WHEN ''X'' THEN ''EXECUTE''' + sLineBreak + //
    '        WHEN ''G'' THEN ''USAGE'' WHEN ''M'' THEN ''MEMBRO DEL RUOLO''' + sLineBreak + //
    '        ELSE PRIVILEGE' + sLineBreak + //
    '    END AS PERMESSO,' + sLineBreak + //
    '    FIELD_NAME AS CAMPO,' + sLineBreak + //
    '    CASE COALESCE(GRANT_OPTION, 0) WHEN 1 THEN ''WITH GRANT OPTION'' WHEN 2 THEN ''WITH ADMIN OPTION'' ELSE '''' END AS TRASMISSIBILE,' + sLineBreak + //
    '    GRANTOR AS CONCESSO_DA' + sLineBreak + //
    'FROM' + sLineBreak + //
    '    META.OBJECT_PRIVILEGES(NULL)' + sLineBreak + //
    'WHERE' + sLineBreak + //
    '    USER_NAME = :DESTINATARIO' + sLineBreak + //
    'ORDER BY' + sLineBreak + //
    '    OBJECT_TYPE,' + sLineBreak + //
    '    OBJECT_NAME,' + sLineBreak + //
    '    PRIVILEGE';

  // Elenchi per lo script dei permessi: una colonna NOME. Le routine dentro
  // un package non si concedono una per una: il permesso si da' sul package.
  SqlListTablesAndViews = 'SELECT TABLE_NAME AS NOME FROM META.TABLES' + sLineBreak + //
    'UNION' + sLineBreak + //
    'SELECT VIEW_NAME AS NOME FROM META.VIEWS(FALSE)' + sLineBreak + //
    'ORDER BY 1';
  SqlListProcedures = 'SELECT PROCEDURE_NAME AS NOME FROM META.PROCEDURES(FALSE) WHERE COALESCE(PACKAGE_NAME, '''') = '''' ORDER BY 1';
  SqlListFunctions = 'SELECT DISTINCT FUNCTION_NAME AS NOME FROM META.FUNCTIONS(FALSE) WHERE COALESCE(PACKAGE_NAME, '''') = '''' ORDER BY 1';
  SqlListPackages = 'SELECT PACKAGE_NAME AS NOME FROM META.PACKAGES ORDER BY 1';
  SqlListSequences = 'SELECT GENERATOR_NAME AS NOME FROM META.SEQUENCES ORDER BY 1';
  SqlListExceptions = 'SELECT EXCEPTION_NAME AS NOME FROM META.EXCEPTIONS ORDER BY 1';

function UserEditorStateCaption(State: TzFbUserEditorState): string;
begin
  case State of
    uesPulito:
      Result := 'Uguale al server';
    uesModificato:
      Result := 'Modificato, da compilare';
    uesErrore:
      Result := 'Errore di compilazione';
  else
    Result := '';
  end;
end;

// ---------------------------------------------------------------------------
// TzFbUser
// ---------------------------------------------------------------------------

constructor TzFbUser.Create;
begin
  inherited Create;

  Active := True;
end;

procedure TzFbUser.Assign(Source: TzFbUser);
begin
  Name := Source.Name;
  FirstName := Source.FirstName;
  MiddleName := Source.MiddleName;
  LastName := Source.LastName;
  Active := Source.Active;
  Admin := Source.Admin;
  Plugin := Source.Plugin;
  Description := Source.Description;
end;

function TzFbUser.SameAs(Other: TzFbUser): Boolean;
begin
  Result := Assigned(Other) and (Name = Other.Name) and (FirstName = Other.FirstName) and (MiddleName = Other.MiddleName) and (LastName = Other.LastName) and
    (Active = Other.Active) and (Admin = Other.Admin) and SameText(Plugin, Other.Plugin) and (Description = Other.Description);
end;

// ---------------------------------------------------------------------------
// TzFbSecurity
// ---------------------------------------------------------------------------

class function TzFbSecurity.Available(Session: TzFbSession): Boolean;
begin
  Result := Assigned(Session) and Session.Connected and Session.PackageAtLeast(SecurityVersion);
end;

class procedure TzFbSecurity.ReadUsers(Session: TzFbSession; List: TzFbUserList);
var
  Transaction: TFDTransaction;
  Query: TFDQuery;
  User: TzFbUser;
begin
  List.Clear;

  // transazione propria e breve: SEC$USERS mostra gli utenti come erano
  // all'inizio della transazione, e quella di lettura della sessione resta
  // aperta a lungo (un utente appena creato non si vedrebbe)
  Transaction := TFDTransaction.Create(nil);
  Query := TFDQuery.Create(nil);
  try
    Transaction.Connection := Session.Database;
    Transaction.Options.Isolation := xiReadCommitted;
    Transaction.Options.ReadOnly := True;
    Transaction.Options.AutoCommit := False;
    Transaction.StartTransaction;

    Query.Connection := Session.Database;
    Query.Transaction := Transaction;
    Query.FetchOptions.Unidirectional := True;
    Query.SQL.Text := SqlUsers;
    Query.Open;

    while not Query.Eof do
    begin
      User := TzFbUser.Create;
      User.Name := Trim(Query.FieldByName('SEC$USER_NAME').AsString);
      User.FirstName := Query.FieldByName('SEC$FIRST_NAME').AsString;
      User.MiddleName := Query.FieldByName('SEC$MIDDLE_NAME').AsString;
      User.LastName := Query.FieldByName('SEC$LAST_NAME').AsString;
      // Legacy_UserManager non gestisce lo stato e da' NULL: i suoi utenti
      // sono sempre attivi
      User.Active := Query.FieldByName('SEC$ACTIVE').IsNull or Query.FieldByName('SEC$ACTIVE').AsBoolean;
      User.Admin := Query.FieldByName('SEC$ADMIN').AsBoolean;
      User.Description := Trim(Query.FieldByName('SEC$DESCRIPTION').AsString);
      User.Plugin := Trim(Query.FieldByName('SEC$PLUGIN').AsString);
      List.Add(User);

      Query.Next;
    end;

    Query.Close;
    Transaction.Commit;
  finally
    FreeAndNil(Query);

    if Transaction.Active then
      Transaction.Rollback;

    FreeAndNil(Transaction);
  end;
end;

class function TzFbSecurity.ReadUser(Session: TzFbSession; const Name, Plugin: string): TzFbUser;
var
  List: TzFbUserList;
  Index: Integer;
begin
  Result := nil;

  List := TzFbUserList.Create(True);
  try
    ReadUsers(Session, List);

    for Index := 0 to List.Count - 1 do
      if (List[Index].Name = Name) and ((Plugin = '') or SameText(List[Index].Plugin, Plugin)) then
      begin
        Result := List.Extract(List[Index]);
        Exit;
      end;
  finally
    FreeAndNil(List);
  end;
end;

class function TzFbSecurity.UserRolesSql: string;
begin
  Result := SqlUserRoles;
end;

class function TzFbSecurity.QuoteName(const Name: string): string;
var
  Index: Integer;
  Regular: Boolean;
begin
  // identificatore regolare: lettere maiuscole, cifre, _ e $, non in testa
  // una cifra; i nomi creati fra virgolette restano fra virgolette
  Regular := (Name <> '') and CharInSet(Name[1], ['A' .. 'Z']);

  for Index := 2 to Length(Name) do
    if not CharInSet(Name[Index], ['A' .. 'Z', '0' .. '9', '_', '$']) then
      Regular := False;

  if Regular then
    Result := Name
  else
    Result := '"' + StringReplace(Name, '"', '""', [rfReplaceAll]) + '"';
end;

class function TzFbSecurity.QuoteText(const Text: string): string;
begin
  Result := '''' + StringReplace(Text, '''', '''''', [rfReplaceAll]) + '''';
end;

class function TzFbSecurity.CreateUserDdl(User: TzFbUser; const Password: string): string;
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('CREATE USER ' + QuoteName(User.Name));

    if Password <> '' then
      Lines.Add('    PASSWORD ' + QuoteText(Password));

    if User.FirstName <> '' then
      Lines.Add('    FIRSTNAME ' + QuoteText(User.FirstName));

    if User.MiddleName <> '' then
      Lines.Add('    MIDDLENAME ' + QuoteText(User.MiddleName));

    if User.LastName <> '' then
      Lines.Add('    LASTNAME ' + QuoteText(User.LastName));

    // ACTIVE e' il valore predefinito
    if not User.Active then
      Lines.Add('    INACTIVE');

    if User.Admin then
      Lines.Add('    GRANT ADMIN ROLE');

    if User.Plugin <> '' then
      Lines.Add('    USING PLUGIN ' + User.Plugin);

    Result := TrimRight(Lines.Text) + ';' + sLineBreak;
  finally
    FreeAndNil(Lines);
  end;

  if User.Description <> '' then
    Result := Result + sLineBreak + CommentDdl(User);
end;

class function TzFbSecurity.AlterUserDdl(Original, Modified: TzFbUser; const Password: string): string;
var
  Lines: TStringList;
begin
  Result := '';

  Lines := TStringList.Create;
  try
    if Password <> '' then
      Lines.Add('    PASSWORD ' + QuoteText(Password));

    if Modified.FirstName <> Original.FirstName then
      Lines.Add('    FIRSTNAME ' + QuoteText(Modified.FirstName));

    if Modified.MiddleName <> Original.MiddleName then
      Lines.Add('    MIDDLENAME ' + QuoteText(Modified.MiddleName));

    if Modified.LastName <> Original.LastName then
      Lines.Add('    LASTNAME ' + QuoteText(Modified.LastName));

    if Modified.Active <> Original.Active then
      Lines.Add(IfThen(Modified.Active, '    ACTIVE', '    INACTIVE'));

    if Modified.Admin <> Original.Admin then
      Lines.Add(IfThen(Modified.Admin, '    GRANT ADMIN ROLE', '    REVOKE ADMIN ROLE'));

    // ALTER USER vuole almeno una clausola oltre a USING PLUGIN
    if Lines.Count > 0 then
    begin
      Lines.Insert(0, 'ALTER USER ' + QuoteName(Modified.Name) + ' SET');

      // lo stesso nome puo' esistere per piu' gestori: si cambia quello letto
      if Original.Plugin <> '' then
        Lines.Add('    USING PLUGIN ' + Original.Plugin);

      Result := TrimRight(Lines.Text) + ';' + sLineBreak;
    end;
  finally
    FreeAndNil(Lines);
  end;

  if Modified.Description <> Original.Description then
  begin
    if Result <> '' then
      Result := Result + sLineBreak;

    Result := Result + CommentDdl(Modified);
  end;
end;

class function TzFbSecurity.CommentDdl(User: TzFbUser): string;
var
  Plugin: string;
begin
  Plugin := '';

  if User.Plugin <> '' then
    Plugin := ' USING PLUGIN ' + User.Plugin;

  if User.Description = '' then
    Result := 'COMMENT ON USER ' + QuoteName(User.Name) + Plugin + ' IS NULL;' + sLineBreak
  else
    Result := 'COMMENT ON USER ' + QuoteName(User.Name) + Plugin + ' IS ' + QuoteText(User.Description) + ';' + sLineBreak;
end;

class function TzFbSecurity.GranteePrivilegesSql: string;
begin
  Result := SqlGranteePrivileges;
end;

class function TzFbSecurity.PrivilegesScript(Session: TzFbSession; const Grantee: string; const Grant: Boolean): string;
var
  Transaction: TFDTransaction;
  Query: TFDQuery;
  Script: TStringList;
  Verb: string;
  Preposition: string;

  procedure Title(const Text: string);
  begin
    Script.Add('');
    Script.Add('/* ' + Text + ' */');
  end;

  // Clause contiene gia' la clausola ON con la parola chiave del tipo di
  // oggetto, perche' cambia da tipo a tipo: ON PROCEDURE, ON SEQUENCE,
  // oppure solo ON per le relazioni
  procedure AddCommands(const SQL, Clause: string);
  var
    Name: string;
  begin
    Query.Close;
    Query.SQL.Text := SQL;
    Query.Open;
    try
      while not Query.Eof do
      begin
        Name := Trim(Query.Fields[0].AsString);

        if Name <> '' then
          Script.Add(Verb + ' ' + Clause + ' ' + QuoteName(Name) + ' ' + Preposition + ' ' + QuoteName(Grantee) + ';');

        Query.Next;
      end;
    finally
      Query.Close;
    end;
  end;

begin
  if not Available(Session) then
    raise Exception.Create('Lo script dei permessi richiede il package META alla versione ' + SecurityVersion + ' o successiva');

  if Grant then
  begin
    Verb := 'GRANT';
    Preposition := 'TO';
  end
  else
  begin
    Verb := 'REVOKE';
    Preposition := 'FROM';
  end;

  Script := TStringList.Create;
  Transaction := TFDTransaction.Create(nil);
  Query := TFDQuery.Create(nil);
  try
    Script.Add('/* Permessi su ' + Session.Caption + ' per ' + Grantee + ' */');
    Script.Add('/* Generato il ' + FormatDateTime('yyyy-mm-dd hh:nn', Now) + ' */');

    Transaction.Connection := Session.Database;
    Transaction.Options.Isolation := xiReadCommitted;
    Transaction.Options.ReadOnly := True;
    Transaction.Options.AutoCommit := False;
    Transaction.StartTransaction;

    Query.Connection := Session.Database;
    Query.Transaction := Transaction;
    Query.FetchOptions.Unidirectional := True;

    Title('Tabelle e viste');
    AddCommands(SqlListTablesAndViews, 'SELECT, INSERT, UPDATE, DELETE, REFERENCES ON');

    Title('Procedure');
    AddCommands(SqlListProcedures, 'EXECUTE ON PROCEDURE');

    Title('Funzioni');
    AddCommands(SqlListFunctions, 'EXECUTE ON FUNCTION');

    Title('Package');
    AddCommands(SqlListPackages, 'EXECUTE ON PACKAGE');

    // da qui in poi servono le versioni di Firebird che conoscono USAGE: se
    // il server non le conosce, queste istruzioni falliscono
    Title('Generatori (richiede il permesso USAGE)');
    AddCommands(SqlListSequences, 'USAGE ON SEQUENCE');

    Title('Eccezioni (richiede il permesso USAGE)');
    AddCommands(SqlListExceptions, 'USAGE ON EXCEPTION');

    // niente sezione dei domini (2026-11-14): Firebird 5.0.3 rifiuta GRANT
    // USAGE ON DOMAIN e, su un database con domini, l'errore annullava
    // l'intero script

    Transaction.Commit;

    Result := Script.Text;
  finally
    FreeAndNil(Query);

    if Transaction.Active then
      Transaction.Rollback;

    FreeAndNil(Transaction);
    FreeAndNil(Script);
  end;
end;

// ---------------------------------------------------------------------------
// TzFbUserEditor
// ---------------------------------------------------------------------------

destructor TzFbUserEditor.Destroy;
begin
  FPassword := '';
  FreeAndNil(FOriginal);
  FreeAndNil(FModified);

  inherited;
end;

function TzFbUserEditor.GetIsNew: Boolean;
begin
  Result := not Assigned(FOriginal);
end;

procedure TzFbUserEditor.Open(Session: TzFbSession; const Name: string);
var
  User: TzFbUser;
begin
  FreeAndNil(FOriginal);
  FreeAndNil(FModified);
  FPassword := '';
  FErrorText := '';

  FSession := Session;

  if Name <> '' then
  begin
    User := TzFbSecurity.ReadUser(Session, Name, '');

    if not Assigned(User) then
      raise Exception.Create('L''utente ' + Name + ' non esiste sul server o non e'' visibile da questo collegamento');

    FOriginal := User;
  end;

  FModified := TzFbUser.Create;

  if Assigned(FOriginal) then
    FModified.Assign(FOriginal);

  FState := uesPulito;
  Changed;
end;

procedure TzFbUserEditor.SetState(const Value: TzFbUserEditorState);
begin
  if FState = Value then
    Exit;

  FState := Value;

  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self);
end;

procedure TzFbUserEditor.Changed;
begin
  if not Assigned(FModified) then
    Exit;

  FErrorText := '';

  if IsNew or HasPassword or not FModified.SameAs(FOriginal) then
    SetState(uesModificato)
  else
    SetState(uesPulito);
end;

procedure TzFbUserEditor.Revert;
begin
  if not Assigned(FModified) then
    Exit;

  FPassword := '';

  if Assigned(FOriginal) then
    FModified.Assign(FOriginal)
  else
  begin
    FreeAndNil(FModified);
    FModified := TzFbUser.Create;
  end;

  Changed;
end;

procedure TzFbUserEditor.Reload;
begin
  if not Assigned(FSession) then
    Exit;

  if Assigned(FOriginal) then
    Open(FSession, FOriginal.Name)
  else
    Revert;
end;

procedure TzFbUserEditor.SetPassword(const Value: string);
begin
  FPassword := Value;
  Changed;
end;

function TzFbUserEditor.HasPassword: Boolean;
begin
  Result := FPassword <> '';
end;

function TzFbUserEditor.BuildDdl(const Password: string): string;
begin
  if not Assigned(FModified) then
    Exit('');

  if IsNew then
    Result := TzFbSecurity.CreateUserDdl(FModified, Password)
  else
    Result := TzFbSecurity.AlterUserDdl(FOriginal, FModified, Password);
end;

function TzFbUserEditor.Ddl: string;
begin
  if HasPassword then
    Result := BuildDdl(TzFbSecurity.PasswordMask)
  else
    Result := BuildDdl('');
end;

function TzFbUserEditor.HidePassword(const Text: string): string;
begin
  Result := Text;

  if FPassword = '' then
    Exit;

  // anche nella forma fra apici, con gli apici raddoppiati
  Result := StringReplace(Result, TzFbSecurity.QuoteText(FPassword), '''' + TzFbSecurity.PasswordMask + '''', [rfReplaceAll]);
  Result := StringReplace(Result, FPassword, TzFbSecurity.PasswordMask, [rfReplaceAll]);
end;

function TzFbUserEditor.Compile: Boolean;
var
  Text: string;
  Settings: TzFbImpostazioniEsecuzione;
  Outcome: TzFbEsitoEsecuzione;
  PreviousMessage: TzFbEventoMessaggioScript;
  User: TzFbUser;
begin
  Result := False;

  if not Assigned(FSession) or not Assigned(FModified) then
    Exit;

  FModified.Name := Trim(FModified.Name);

  if FModified.Name = '' then
  begin
    FErrorText := 'Il nome dell''utente non puo'' essere vuoto';
    SetState(uesErrore);
    Exit;
  end;

  if IsNew and not HasPassword then
  begin
    FErrorText := 'Un utente nuovo ha bisogno della password (azione Password)';
    SetState(uesErrore);
    Exit;
  end;

  Text := BuildDdl(FPassword);

  if Trim(Text) = '' then
  begin
    SetState(uesPulito);
    Exit(True);
  end;

  // una sola transazione: o passano tutte le istruzioni o il server resta
  // com'era (CREATE/ALTER USER hanno effetto alla conferma)
  Settings := TzFbImpostazioniEsecuzione.Predefinite;
  Settings.AutoDdl := False;
  Settings.Continua := False;
  Settings.Prova := False;

  // i messaggi dell'esecutore riportano la prima riga di ogni istruzione:
  // con la password non devono arrivare a nessun registro
  PreviousMessage := FSession.ScriptExecutor.OnMessaggio;
  FSession.ScriptExecutor.OnMessaggio := nil;
  try
    try
      Outcome := FSession.ScriptExecutor.EseguiTesto(Text, '', 1, Settings);
    except
      on E: Exception do
      begin
        Outcome := Default (TzFbEsitoEsecuzione);
        Outcome.Errori := 1;
        Outcome.TestoErrore := E.Message;
      end;
    end;
  finally
    FSession.ScriptExecutor.OnMessaggio := PreviousMessage;
    Text := '';
  end;

  if not Outcome.Riuscita then
  begin
    FErrorText := HidePassword(Outcome.TestoErrore);
    FState := uesModificato;
    SetState(uesErrore);
    Exit;
  end;

  FPassword := '';

  // si rilegge dal server: il gestore di un utente nuovo lo sceglie Firebird
  User := TzFbSecurity.ReadUser(FSession, FModified.Name, FModified.Plugin);

  // se il server non lo mostra ancora, l'originale e' la copia compilata:
  // l'utente esiste comunque, e la finestra non deve tornare a "nuovo"
  if not Assigned(User) then
  begin
    User := TzFbUser.Create;
    User.Assign(FModified);
  end;

  FreeAndNil(FOriginal);
  FOriginal := User;
  FModified.Assign(FOriginal);

  FErrorText := '';
  FState := uesModificato;
  SetState(uesPulito);

  // l'albero degli oggetti e le altre finestre sanno che gli utenti sono
  // cambiati
  FSession.NotifyMetadataChanged(TzFbMetadataChange.ForObject('USER', FModified.Name));

  Result := True;
end;

end.
