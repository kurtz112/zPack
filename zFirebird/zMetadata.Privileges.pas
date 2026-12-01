// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit zMetadata.Privileges;

// Differenze fra due insiemi di permessi e istruzioni GRANT e REVOKE che
// portano il primo al secondo (fase 1 del compare completo di zFbExpert,
// lavoro OUT\20261125-archivio-script-dml\zFbExpert-compare).
//
// Serve a due chiamanti con lo stesso calcolo:
// * il confronto delle strutture (TMetadataComparer, fase 2): Current sono
//   i permessi del database da aggiornare, Target quelli del master;
// * il Grant Manager di zFbExpert (fase 7): Current sono i permessi letti
//   dal database, Target la copia modificata nella griglia.
//
// Le regole, prese dal confronto di IBExpert (analisi, paragrafo 2.2):
// * un GRANT per terna oggetto, destinatario, opzione di concessione, con i
//   permessi elencati insieme nell'ordine SELECT, INSERT, UPDATE, DELETE,
//   REFERENCES, EXECUTE, USAGE; i permessi su alcune colonne (UPDATE e
//   REFERENCES con il campo) in un'istruzione a parte per permesso, con le
//   colonne fra parentesi;
// * il tipo del destinatario nella clausola TO (PROCEDURE, TRIGGER, VIEW,
//   FUNCTION, PACKAGE, ROLE), niente per gli utenti e per PUBLIC;
// * niente domini, insiemi di caratteri e collazioni (Scriptable): IBExpert
//   non li scrive, e Firebird 5.0.3 rifiuta GRANT USAGE ON DOMAIN;
// * il concedente (GRANTOR) non conta: due righe uguali concesse da utenti
//   diversi sono lo stesso permesso;
// * l'opzione si confronta a parte: se cresce si scrive un GRANT con
//   l'opzione (Firebird la aggiunge al permesso che c'e'), se cala un
//   REVOKE GRANT OPTION FOR (o ADMIN OPTION FOR per i ruoli), che lascia il
//   permesso.
//
// Non legge il database e non conosce le regole del confronto (oggetti
// eliminati e ricreati, META vecchio): quelle le applica il chiamante, con
// il filtro di Compare o scegliendo quali permessi passare.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  zMetadata;

type
  // Esito di Compare. Le tre liste contengono copie: si liberano con
  // l'oggetto.
  TzmdPrivilegeChanges = class
  private
    FToRevoke: TzmdPrivileges;
    FToRevokeOption: TzmdPrivileges;
    FToGrant: TzmdPrivileges;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    function IsEmpty: Boolean;
    // permessi da togliere del tutto
    property ToRevoke: TzmdPrivileges read FToRevoke;
    // permessi che restano ma perdono l'opzione di concessione
    property ToRevokeOption: TzmdPrivileges read FToRevokeOption;
    // permessi da concedere, o a cui aggiungere l'opzione
    property ToGrant: TzmdPrivileges read FToGrant;
  end;

  // Vero = il permesso entra nel confronto. Si applica a tutti e due i lati.
  TzmdPrivilegeFilter = reference to function(Privilege: TzmdPrivilege): Boolean;

  TzmdPrivilegeScript = class
  public const
    // RDB$OBJECT_TYPE
    otRelation = 0;
    otProcedure = 5;
    otException = 7;
    otDomain = 9;
    otCharacterSet = 11;
    otRole = 13;
    otGenerator = 14;
    otFunction = 15;
    otCollation = 17;
    otPackage = 18;
    // RDB$USER_TYPE
    gtView = 1;
    gtTrigger = 2;
    gtProcedure = 5;
    gtUser = 8;
    gtRole = 13;
    gtFunction = 15;
    gtPackage = 18;
  public
    // Vero se il permesso si scrive come istruzione: oggetto e destinatario
    // di un tipo conosciuto, permesso conosciuto, niente domini, insiemi di
    // caratteri e collazioni.
    class function Scriptable(Privilege: TzmdPrivilege): Boolean; static;

    // Riempie Changes con quello che serve per portare Current a Target.
    // Considera solo i permessi Scriptable che passano Filter (nil = tutti).
    class procedure Compare(Current, Target: TzmdPrivileges; Changes: TzmdPrivilegeChanges; const Filter: TzmdPrivilegeFilter = nil); static;

    // Istruzioni, una per riga di Statements, ognuna chiusa dal punto e
    // virgola, in ordine di oggetto e di destinatario. RevokeStatements con
    // OnlyOption vero toglie solo l'opzione (GRANT OPTION FOR, ADMIN OPTION
    // FOR per i ruoli).
    class procedure GrantStatements(Privileges: TzmdPrivileges; Statements: TStrings); static;
    class procedure RevokeStatements(Privileges: TzmdPrivileges; Statements: TStrings; const OnlyOption: Boolean); static;

    // Tutte le istruzioni di Changes nell'ordine giusto: prima i REVOKE dei
    // permessi in piu', poi quelli delle opzioni, poi i GRANT (come
    // IBExpert: "Revoking excess privileges", poi "Granting missing
    // privileges").
    class procedure ChangesStatements(Changes: TzmdPrivilegeChanges; Statements: TStrings); static;

    // Parole chiave: tipo dell'oggetto nella clausola ON (vuota per tabelle
    // e viste), tipo del destinatario nella clausola TO o FROM (vuota per
    // utenti e PUBLIC), nome del permesso.
    class function ObjectKeyword(const ObjectType: Integer): string; static;
    class function GranteeKeyword(const GranteeType: Integer): string; static;
    class function PrivilegeKeyword(const Privilege: string): string; static;
  end;

implementation

uses
  zFb.SqlNames;

const
  // ordine dei permessi dentro un'istruzione, come IBExpert
  PrivilegeOrder = 'SIUDRXG';

// ---------------------------------------------------------------------------
// TzmdPrivilegeChanges
// ---------------------------------------------------------------------------

constructor TzmdPrivilegeChanges.Create;
begin
  inherited Create;
  FToRevoke := TzmdPrivileges.Create;
  FToRevokeOption := TzmdPrivileges.Create;
  FToGrant := TzmdPrivileges.Create;
end;

destructor TzmdPrivilegeChanges.Destroy;
begin
  FreeAndNil(FToRevoke);
  FreeAndNil(FToRevokeOption);
  FreeAndNil(FToGrant);
  inherited;
end;

procedure TzmdPrivilegeChanges.Clear;
begin
  FToRevoke.Clear;
  FToRevokeOption.Clear;
  FToGrant.Clear;
end;

function TzmdPrivilegeChanges.IsEmpty: Boolean;
begin
  Result := (FToRevoke.Count = 0) and (FToRevokeOption.Count = 0) and (FToGrant.Count = 0);
end;

// ---------------------------------------------------------------------------
// TzmdPrivilegeScript
// ---------------------------------------------------------------------------

class function TzmdPrivilegeScript.ObjectKeyword(const ObjectType: Integer): string;
begin
  case ObjectType of
    otProcedure:
      Result := 'PROCEDURE';
    otException:
      Result := 'EXCEPTION';
    otDomain:
      Result := 'DOMAIN';
    otCharacterSet:
      Result := 'CHARACTER SET';
    otGenerator:
      Result := 'SEQUENCE';
    otFunction:
      Result := 'FUNCTION';
    otCollation:
      Result := 'COLLATION';
    otPackage:
      Result := 'PACKAGE';
  else
    // tabelle e viste (e i ruoli, che non hanno la clausola ON)
    Result := '';
  end;
end;

class function TzmdPrivilegeScript.GranteeKeyword(const GranteeType: Integer): string;
begin
  case GranteeType of
    gtView:
      Result := 'VIEW';
    gtTrigger:
      Result := 'TRIGGER';
    gtProcedure:
      Result := 'PROCEDURE';
    gtRole:
      Result := 'ROLE';
    gtFunction:
      Result := 'FUNCTION';
    gtPackage:
      Result := 'PACKAGE';
  else
    // utenti e PUBLIC
    Result := '';
  end;
end;

class function TzmdPrivilegeScript.PrivilegeKeyword(const Privilege: string): string;
begin
  if Privilege = 'S' then
    Result := 'SELECT'
  else if Privilege = 'I' then
    Result := 'INSERT'
  else if Privilege = 'U' then
    Result := 'UPDATE'
  else if Privilege = 'D' then
    Result := 'DELETE'
  else if Privilege = 'R' then
    Result := 'REFERENCES'
  else if Privilege = 'X' then
    Result := 'EXECUTE'
  else if Privilege = 'G' then
    Result := 'USAGE'
  else
    Result := '';
end;

class function TzmdPrivilegeScript.Scriptable(Privilege: TzmdPrivilege): Boolean;
begin
  Result := False;

  if not Assigned(Privilege) or (Privilege.ObjectName = '') or (Privilege.Grantee = '') then
    Exit;

  case Privilege.GranteeType of
    gtView, gtTrigger, gtProcedure, gtUser, gtRole, gtFunction, gtPackage:
      ;
  else
    Exit;
  end;

  case Privilege.ObjectType of
    otRelation:
      Result := (Length(Privilege.Privilege) = 1) and (Pos(Privilege.Privilege, 'SIUDR') > 0);
    otProcedure, otFunction, otPackage:
      Result := Privilege.Privilege = 'X';
    otException, otGenerator:
      Result := Privilege.Privilege = 'G';
    otRole:
      Result := Privilege.Privilege = 'M';
  else
    // domini, insiemi di caratteri, collazioni e tipi sconosciuti
    Result := False;
  end;
end;

class procedure TzmdPrivilegeScript.Compare(Current, Target: TzmdPrivileges; Changes: TzmdPrivilegeChanges; const Filter: TzmdPrivilegeFilter);

  function Accepted(Privilege: TzmdPrivilege): Boolean;
  begin
    Result := Scriptable(Privilege) and (not Assigned(Filter) or Filter(Privilege));
  end;

var
  Item: TzmdPrivilege;
  Wanted: TzmdPrivilege;
  Present: TzmdPrivilege;
begin
  Changes.Clear;

  // permessi del lato di arrivo: mancanti, o con l'opzione diversa. Per ogni
  // chiave si guarda una sola riga, quella che Find restituisce (l'opzione
  // piu' alta), cosi' i doppioni di concedenti diversi non contano
  for Item in Target do
  begin
    Wanted := Target.Find(Item.Key);

    if (Wanted <> Item) or not Accepted(Item) then
      Continue;

    Present := Current.Find(Item.Key);

    if Assigned(Present) and not Accepted(Present) then
      Present := nil;

    if not Assigned(Present) then
      Changes.ToGrant.Add(Wanted.Clone)
    else
      if Wanted.GrantOption > Present.GrantOption then
        Changes.ToGrant.Add(Wanted.Clone)
      else
        if Wanted.GrantOption < Present.GrantOption then
          Changes.ToRevokeOption.Add(Present.Clone);
  end;

  // permessi del lato di partenza che all'arrivo non ci sono
  for Item in Current do
  begin
    Present := Current.Find(Item.Key);

    if (Present <> Item) or not Accepted(Item) then
      Continue;

    Wanted := Target.Find(Item.Key);

    if not Assigned(Wanted) or not Accepted(Wanted) then
      Changes.ToRevoke.Add(Present.Clone);
  end;
end;

// Raggruppa per oggetto e destinatario (e opzione, se WithOption) e scrive
// un'istruzione per gruppo, piu' una per ogni permesso su alcune colonne.
// Grant vero scrive GRANT, falso REVOKE.
procedure BuildStatements(Privileges: TzmdPrivileges; Statements: TStrings; const Grant, OnlyOption: Boolean);
var
  Groups: TObjectDictionary<string, TList<TzmdPrivilege>>;
  GroupKeys: TStringList;
  Item: TzmdPrivilege;
  GroupKey: string;
  Group: TList<TzmdPrivilege>;
  First: TzmdPrivilege;
  Target: string;
  Grantee: string;
  OptionText: string;
  Prefix: string;
  TableNames: TStringList;
  ColumnNames: TStringList;
  PrivilegeIndex: Integer;
  Code: string;
  Keyword: string;
  Columns: string;

  function JoinNames(Names: TStrings): string;
  var
    NameIndex: Integer;
  begin
    Result := '';

    for NameIndex := 0 to Names.Count - 1 do
    begin
      if Result <> '' then
        Result := Result + ', ';

      Result := Result + Names[NameIndex];
    end;
  end;

  function Statement(const PrivilegeText: string): string;
  begin
    if Grant then
      Result := 'GRANT ' + PrivilegeText + ' ON ' + Target + ' TO ' + Grantee + OptionText + ';'
    else
      Result := 'REVOKE ' + Prefix + PrivilegeText + ' ON ' + Target + ' FROM ' + Grantee + ';';
  end;

begin
  if Privileges.Count = 0 then
    Exit;

  Groups := TObjectDictionary<string, TList<TzmdPrivilege>>.Create([doOwnsValues]);
  GroupKeys := TStringList.Create;
  TableNames := TStringList.Create;
  ColumnNames := TStringList.Create;
  try
    for Item in Privileges do
    begin
      if not TzmdPrivilegeScript.Scriptable(Item) then
        Continue;

      // l'opzione separa i gruppi solo nei GRANT: un REVOKE toglie il
      // permesso comunque sia stato concesso
      GroupKey := Item.ObjectName + #9 + Format('%.3d', [Item.ObjectType]) + #9 + Format('%.3d', [Item.GranteeType]) + #9 + Item.Grantee;

      if Grant then
        GroupKey := GroupKey + #9 + IntToStr(Item.GrantOption);

      if not Groups.TryGetValue(GroupKey, Group) then
      begin
        Group := TList<TzmdPrivilege>.Create;
        Groups.Add(GroupKey, Group);
        GroupKeys.Add(GroupKey);
      end;

      Group.Add(Item);
    end;

    // ordine fisso, per avere sempre lo stesso script dagli stessi permessi:
    // confronto carattere per carattere, non quello della lingua di Windows
    GroupKeys.UseLocale := False;
    GroupKeys.CaseSensitive := True;
    GroupKeys.Sort;

    for GroupKey in GroupKeys do
    begin
      Group := Groups[GroupKey];
      First := Group[0];

      Grantee := TzmdPrivilegeScript.GranteeKeyword(First.GranteeType);

      if Grantee <> '' then
        Grantee := Grantee + ' ';

      Grantee := Grantee + TzFbSqlNames.Quote(First.Grantee);

      // appartenenza a un ruolo: niente clausola ON, il ruolo e' l'oggetto
      if First.ObjectType = TzmdPrivilegeScript.otRole then
      begin
        if Grant then
        begin
          OptionText := '';

          if First.GrantOption > 0 then
            OptionText := ' WITH ADMIN OPTION';

          Statements.Add('GRANT ' + TzFbSqlNames.Quote(First.ObjectName) + ' TO ' + Grantee + OptionText + ';');
        end
        else
        begin
          Prefix := '';

          if OnlyOption then
            Prefix := 'ADMIN OPTION FOR ';

          Statements.Add('REVOKE ' + Prefix + TzFbSqlNames.Quote(First.ObjectName) + ' FROM ' + Grantee + ';');
        end;

        Continue;
      end;

      Target := TzmdPrivilegeScript.ObjectKeyword(First.ObjectType);

      if Target <> '' then
        Target := Target + ' ';

      Target := Target + TzFbSqlNames.Quote(First.ObjectName);

      OptionText := '';

      if Grant and (First.GrantOption > 0) then
        OptionText := ' WITH GRANT OPTION';

      Prefix := '';

      if OnlyOption then
        Prefix := 'GRANT OPTION FOR ';

      // permessi sull'oggetto intero, nell'ordine di IBExpert
      TableNames.Clear;

      for PrivilegeIndex := 1 to Length(PrivilegeOrder) do
      begin
        Code := PrivilegeOrder[PrivilegeIndex];

        for Item in Group do
          if (Item.Privilege = Code) and (Item.FieldName = '') then
          begin
            Keyword := TzmdPrivilegeScript.PrivilegeKeyword(Code);

            if TableNames.IndexOf(Keyword) < 0 then
              TableNames.Add(Keyword);
          end;
      end;

      if TableNames.Count > 0 then
        Statements.Add(Statement(JoinNames(TableNames)));

      // permessi su alcune colonne: un'istruzione per permesso, colonne in
      // ordine di nome
      for PrivilegeIndex := 1 to Length(PrivilegeOrder) do
      begin
        Code := PrivilegeOrder[PrivilegeIndex];
        ColumnNames.Clear;
        ColumnNames.Sorted := False;

        for Item in Group do
          if (Item.Privilege = Code) and (Item.FieldName <> '') then
            if ColumnNames.IndexOf(TzFbSqlNames.Quote(Item.FieldName)) < 0 then
              ColumnNames.Add(TzFbSqlNames.Quote(Item.FieldName));

        if ColumnNames.Count = 0 then
          Continue;

        ColumnNames.UseLocale := False;
        ColumnNames.CaseSensitive := True;
        ColumnNames.Sort;
        Columns := JoinNames(ColumnNames);
        Statements.Add(Statement(TzmdPrivilegeScript.PrivilegeKeyword(Code) + ' (' + Columns + ')'));
      end;
    end;
  finally
    FreeAndNil(ColumnNames);
    FreeAndNil(TableNames);
    FreeAndNil(GroupKeys);
    FreeAndNil(Groups);
  end;
end;

class procedure TzmdPrivilegeScript.GrantStatements(Privileges: TzmdPrivileges; Statements: TStrings);
begin
  BuildStatements(Privileges, Statements, True, False);
end;

class procedure TzmdPrivilegeScript.RevokeStatements(Privileges: TzmdPrivileges; Statements: TStrings; const OnlyOption: Boolean);
begin
  BuildStatements(Privileges, Statements, False, OnlyOption);
end;

class procedure TzmdPrivilegeScript.ChangesStatements(Changes: TzmdPrivilegeChanges; Statements: TStrings);
begin
  RevokeStatements(Changes.ToRevoke, Statements, False);
  RevokeStatements(Changes.ToRevokeOption, Statements, True);
  GrantStatements(Changes.ToGrant, Statements);
end;

end.
