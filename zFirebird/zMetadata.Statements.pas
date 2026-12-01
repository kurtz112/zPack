// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit zMetadata.Statements;

// Elenco delle istruzioni di uno script di allineamento, una voce per
// istruzione con tipo, oggetto e testo: è quello che zMetadata.Comparer
// riempie e poi scrive come script.
//
// Dal 2026-11-14 (fase 6 dell'architettura riusabile) sta in zPack\zFirebird
// insieme al confronto; prima era nei sorgenti di zFbExpert e zFbTools.
// Unica aggiunta: AddText, per le istruzioni già pronte di zMetadata.Alter.
//
// Dal 2026-11-26 (compare completo, fase 1) anche i permessi: okPrivilege,
// skGrant e skRevoke in fondo ai tipi (gli ordinali di prima non cambiano) e
// AddPrivileges, che scrive le istruzioni di zMetadata.Privileges una per
// voce.
//
// Dal 2026-11-26 (fase 4) anche okException, per i blocchi delle eccezioni.

interface

uses
  SysUtils,
  Classes,
  zMetadata,
  zMetadata.Privileges;

type
  TStatementType = (stNone, stStatement, stHeader, stSeparator, stSetTermOpen, stSetTermClose, stMessage);
  // ZC 26.11.2026: skGrant e skRevoke in fondo
  TStatementKind = (skNone, skCreate, skAlter, skDrop, skComment, skGrant, skRevoke);
  // ZC 26.11.2026: okPrivilege e okException in fondo
  TObjectKind = (okNone, okDomain, okFunctionIntf, okFunctionImpl, okSequence, okTable, okField, okPrimaryKey, okForeignKey, okUnique, okCheck, okIndex, okView, okProcedureIntf, okProcedureImpl,
    okTrigger, okPackage, okDML, okPrivilege, okException);
  TExecResult = (erNone, erOk, erError);

  TStatementItem = class(TCollectionItem)
  private
    FEnabled: Boolean;
    FErrorMsg: TStringList;
    FExecResult: TExecResult;
    FObjectKind: TObjectKind;
    FObjectName: string;
    FStatement: TStringList;
    FStatementKind: TStatementKind;
    FStatementType: TStatementType;
    procedure SetErrorMsg(const Value: TStringList);
    procedure SetStatement(const Value: TStringList);
  private
    procedure SetProperties(aObjectKind: TObjectKind; aObjectName: string; aStatementKind: TStatementKind; aStatementType: TStatementType);
  public
    constructor Create(Collection: TCollection); override;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
    function DebugInfo: string;
  published
    property ObjectKind: TObjectKind read FObjectKind;
    property ObjectName: string read FObjectName;
    property StatementType: TStatementType read FStatementType;
    property StatementKind: TStatementKind read FStatementKind;
    property Statement: TStringList read FStatement write SetStatement;
    property Enabled: Boolean read FEnabled write FEnabled;
    property ExecResult: TExecResult read FExecResult write FExecResult;
    property ErrorMsg: TStringList read FErrorMsg write SetErrorMsg;
  end;

  TStatements = class(TCollection)
  private
    function GetItem(Index: Integer): TStatementItem;
    procedure SetItem(Index: Integer; const Value: TStatementItem);
    function AddStatement(ObjectKind: TObjectKind; ObjectName: string; StatementKind: TStatementKind; Statement: TStrings): TStatementItem; overload;
    function AddStatement(ObjectKind: TObjectKind; ObjectName: string; StatementKind: TStatementKind; Statement: String): TStatementItem; overload;
  public
    function Add: TStatementItem;
    function Insert(Index: Integer): TStatementItem;
    property Items[Index: Integer]: TStatementItem read GetItem write SetItem; default;
  public
    // create
    function CreateSequence(generator: TzmdGenerator): TStatementItem;
    function CreateDomain(domain: TzmdDomain): TStatementItem;
    function CreateTable(tbl: TzmdTable): TStatementItem;
    function CreateTableField(Field: TzmdTableField; skipNotNull: Boolean = false): TStatementItem;

    function CreatePrimaryKey(tbl: TzmdTable): TStatementItem;
    function CreateForeignKey(fk: TzmdForeignKey): TStatementItem;
    function CreateTableUnique(unique: TzmdUniqueConstraint): TStatementItem;
    function CreateTableCheck(check: TzmdCheckConstraint): TStatementItem;
    function CreateTableIndex(tableIndex: TzmdTableIndex): TStatementItem;
    function CreateFunction(func: TzmdFunction; const WithCode: Boolean = true): TStatementItem;
    function CreateProcedure(proc: TzmdProcedure; const WithCode: Boolean = true): TStatementItem;
    function CreateView(view: TzmdView): TStatementItem;
    function CreateTrigger(trigger: TzmdTrigger): TStatementItem;
    function CreatePackage(package: TzmdPackage): TStatementItem;
    // alter
    function AlterDomainType(domain: TzmdDomain): TStatementItem;
    function AlterDomainAddCheckConstraint(domain: TzmdDomain): TStatementItem;
    function AlterDomainDropCheckConstraint(domain: TzmdDomain): TStatementItem;
    function AlterTableFieldDefault(Fld: TzmdTableField): TStatementItem;
    function AlterTableFieldType(Fld: TzmdTableField): TStatementItem;
    // drop
    function DropSequence(sequence: TzmdGenerator): TStatementItem;
    function DropDomain(domain: TzmdDomain): TStatementItem;
    function DropTable(tbl: TzmdTable): TStatementItem;
    function DropTableField(Fld: TzmdTableField): TStatementItem;

    function DropCheckConstraint(check: TzmdCheckConstraint): TStatementItem;
    function DropUnique(unique: TzmdUniqueConstraint): TStatementItem;
    function DropForeignKey(fk: TzmdForeignKey): TStatementItem;
    function DropPrimaryKey(tbl: TzmdTable): TStatementItem;
    function DropTableIndex(tblIndex: TzmdTableIndex): TStatementItem;

    function DropTrigger(trigger: TzmdTrigger): TStatementItem;
    function DropProcedure(prc: TzmdProcedure): TStatementItem;
    function DropView(view: TzmdView): TStatementItem;
    function DropFunction(func: TzmdFunction): TStatementItem;
    function DropPackage(package: TzmdPackage): TStatementItem;
    //
    function CommentView(view: TzmdView): TStatementItem;
    function CommentProcedure(prc: TzmdProcedure): TStatementItem;
    function CommentFunction(func: TzmdFunction): TStatementItem;
    //
    function SetFieldNotNull(StatementKind: TStatementKind; Fld: TzmdTableField): TStatementItem;
    // DML
    function Update_NotNull(StatementKind: TStatementKind; const TableName: string; Fields: TStrings): TStatementItem;
    //
    function Comment(ObjectKind: TObjectKind; const objectTypeStr: string; item: TzMetadataItem): TStatementItem;
    // Istruzioni già scritte, per esempio da zMetadata.Alter, che porta da
    // sé SET TERM attorno ai corpi: non vanno dentro un blocco SET TERM.
    function AddText(ObjectKind: TObjectKind; const ObjectName: string; StatementKind: TStatementKind; const Text: string): TStatementItem;
    // ZC 26.11.2026: istruzioni dei permessi, una voce per istruzione, nell'ordine di
    // TzmdPrivilegeScript.ChangesStatements (REVOKE dei permessi in piu', REVOKE delle
    // opzioni, GRANT). Restituisce quante voci ha aggiunto.
    function AddPrivileges(Changes: TzmdPrivilegeChanges): Integer;
    // varie
    function AddSeparator: TStatementItem;
    function AddMessage(const msg: string): TStatementItem;
    function Header(const Header: string): TStatementItem;
    function SetTerm(const Open: Boolean): TStatementItem;
  end;

function StatementTypeStr(StatementType: TStatementType): string;
function StatementKindStr(StatementKind: TStatementKind): string;
function ObjectKindStr(ObjectKind: TObjectKind): string;
function ExecResultStr(ExecResult: TExecResult): string;

implementation

uses
  System.StrUtils,
  zMetadata.ScriptGenerator;

function StatementTypeStr(StatementType: TStatementType): string;
begin
  result := '';
  case StatementType of
    stNone:
      ;
    stStatement:
      result := 'Statement';
    stHeader:
      result := 'Header';
    stSeparator:
      result := 'Separator';
    stSetTermOpen:
      result := 'Set Term ^';
    stSetTermClose:
      result := 'Set Term ;';
    stMessage:
      result := 'Message'; // linea di commento
  end;

end;

function StatementKindStr(StatementKind: TStatementKind): string;
begin
  result := '';
  case StatementKind of
    skNone:
      result := '';
    skCreate:
      result := 'Create';
    skAlter:
      result := 'Alter';
    skDrop:
      result := 'Drop';
    skComment:
      result := 'Comment';
    // ZC 26.11.2026
    skGrant:
      result := 'Grant';
    skRevoke:
      result := 'Revoke';
  end;
end;

function ObjectKindStr(ObjectKind: TObjectKind): string;
begin
  result := '';

  case ObjectKind of
    okNone:
      ;
    okDomain:
      result := 'domain';
    okFunctionIntf:
      result := 'function';
    okFunctionImpl:
      result := 'function';
    okSequence:
      result := 'sequence';
    okTable:
      result := 'table';
    okField:
      result := 'field';
    okPrimaryKey:
      result := 'PK';
    okForeignKey:
      result := 'FK';
    okUnique:
      result := 'unique';
    okCheck:
      result := 'constraint';
    okIndex:
      result := 'index';
    okView:
      result := 'view';
    okProcedureIntf:
      result := 'proc';
    okProcedureImpl:
      result := 'proc';
    okTrigger:
      result := 'trigger';
    okDML:
      result := 'DML';
    // ZC 26.11.2026
    okPrivilege:
      result := 'privilege';
    okException:
      result := 'exception';
  end;
end;

function ExecResultStr(ExecResult: TExecResult): string;
begin
  result := '';
  case ExecResult of
    erNone:
      result := '';
    erOk:
      ;
    erError:
      ;
  end;
end;

function TStatements.Add: TStatementItem;
begin
  result := TStatementItem(inherited Add);
end;

function TStatements.Header(const Header: string): TStatementItem;
var
  Sep80: string;
begin
  result := Add;
  result.SetProperties(okNone, '', skNone, stHeader);
  Sep80 := System.StrUtils.DupeString('-', 80);
  result.Statement.Add(Sep80);
  result.Statement.Add(Sep80);
  result.Statement.Add(Sep80);
  result.Statement.Add('-- ' + Header);
  result.Statement.Add('');
end;

function TStatements.AddSeparator: TStatementItem;
begin
  result := Add;
  result.SetProperties(okNone, '', skNone, stSeparator);
  result.Statement.Text := '';
end;

function TStatements.AddMessage(const msg: string): TStatementItem;
begin
  result := Add;
  result.SetProperties(okNone, '', skNone, stMessage);
  result.Statement.Text := msg;
end;

function TStatements.SetTerm(const Open: Boolean): TStatementItem;
begin
  result := Add;

  if Open then
    result.SetProperties(okNone, '', skNone, stSetTermOpen)
  else
    result.SetProperties(okNone, '', skNone, stSetTermClose);

  if Open then
    result.Statement.Text := 'SET TERM ^ ;'
  else
    result.Statement.Text := 'SET TERM ; ^';
end;

function TStatements.AddStatement(ObjectKind: TObjectKind; ObjectName: string; StatementKind: TStatementKind; Statement: TStrings): TStatementItem;
begin
  result := Add;
  result.SetProperties(ObjectKind, ObjectName, StatementKind, stStatement);
  result.Statement.Assign(Statement);
end;

function TStatements.AddStatement(ObjectKind: TObjectKind; ObjectName: string; StatementKind: TStatementKind; Statement: String): TStatementItem;
begin
  result := Add;
  result.SetProperties(ObjectKind, ObjectName, StatementKind, stStatement);
  result.Statement.Text := Statement;
end;

function TStatements.AddText(ObjectKind: TObjectKind; const ObjectName: string; StatementKind: TStatementKind; const Text: string): TStatementItem;
begin
  result := AddStatement(ObjectKind, ObjectName, StatementKind, TrimRight(Text));
end;

function TStatements.AddPrivileges(Changes: TzmdPrivilegeChanges): Integer;

  procedure AddLines(Lines: TStrings; StatementKind: TStatementKind);
  var
    Index: Integer;
  begin
    for Index := 0 to Lines.Count - 1 do
      AddStatement(okPrivilege, '', StatementKind, Lines[Index]);
  end;

var
  Lines: TStringList;
begin
  result := 0;

  if not Assigned(Changes) or Changes.IsEmpty then
    Exit;

  Lines := TStringList.Create;
  try
    TzmdPrivilegeScript.RevokeStatements(Changes.ToRevoke, Lines, false);
    TzmdPrivilegeScript.RevokeStatements(Changes.ToRevokeOption, Lines, true);
    AddLines(Lines, skRevoke);
    result := Lines.Count;

    Lines.Clear;
    TzmdPrivilegeScript.GrantStatements(Changes.ToGrant, Lines);
    AddLines(Lines, skGrant);
    result := result + Lines.Count;
  finally
    FreeAndNil(Lines);
  end;
end;

function TStatements.AlterDomainAddCheckConstraint(domain: TzmdDomain): TStatementItem;
begin
  result := AddStatement(okDomain, domain.Name, skAlter, TScriptGenerator.AlterDomainAddCheckConstraint(domain));;
end;

function TStatements.AlterDomainDropCheckConstraint(domain: TzmdDomain): TStatementItem;
begin
  result := AddStatement(okDomain, domain.Name, skAlter, TScriptGenerator.AlterDomainDropCheckConstraint(domain));
end;

function TStatements.AlterDomainType(domain: TzmdDomain): TStatementItem;
begin
  result := AddStatement(okDomain, domain.Name, skAlter, TScriptGenerator.AlterDomainType(domain));
end;

function TStatements.AlterTableFieldDefault(Fld: TzmdTableField): TStatementItem;
begin
  result := AddStatement(okField, Fld.Name, skAlter, TScriptGenerator.AlterTableFieldDefault(Fld));
end;

function TStatements.AlterTableFieldType(Fld: TzmdTableField): TStatementItem;
begin
  result := AddStatement(okField, Fld.Name, skAlter, TScriptGenerator.AlterTableFieldType(Fld));
end;

function TStatements.Comment(ObjectKind: TObjectKind; const objectTypeStr: string; item: TzMetadataItem): TStatementItem;
begin
  result := AddStatement(ObjectKind, item.Name, skComment, TScriptGenerator.Comment(objectTypeStr, item));
end;

function TStatements.CommentFunction(func: TzmdFunction): TStatementItem;
begin
  result := AddStatement(okFunctionIntf, func.Name, skAlter, TScriptGenerator.CommentFunction(func));
end;

function TStatements.CommentView(view: TzmdView): TStatementItem;
begin
  result := AddStatement(okView, view.Name, skAlter, TScriptGenerator.CommentView(view));
end;

function TStatements.CommentProcedure(prc: TzmdProcedure): TStatementItem;
begin
  result := AddStatement(okProcedureIntf, prc.Name, skAlter, TScriptGenerator.CommentProc(prc));
end;

function TStatements.CreateDomain(domain: TzmdDomain): TStatementItem;
begin
  result := AddStatement(okDomain, domain.Name, skCreate, TScriptGenerator.domain(domain));
end;

function TStatements.CreateForeignKey(fk: TzmdForeignKey): TStatementItem;
begin
  result := AddStatement(okForeignKey, fk.Name, skCreate, TScriptGenerator.CreateForeignKey(fk));
end;

function TStatements.CreateFunction(func: TzmdFunction; const WithCode: Boolean = true): TStatementItem;
begin
  if WithCode then
    result := AddStatement(okFunctionImpl, func.Name, skCreate, TScriptGenerator.CreateFunctionImpl(TzmdFunction(func)))
  else
    result := AddStatement(okFunctionIntf, func.Name, skCreate, TScriptGenerator.CreateFunctionIntf(TzmdFunction(func), false));
end;

function TStatements.CreatePackage(package: TzmdPackage): TStatementItem;
begin
  result := AddStatement(okPackage, package.Name, skCreate, TScriptGenerator.CreatePackage(package));
end;

function TStatements.CreatePrimaryKey(tbl: TzmdTable): TStatementItem;
begin
  result := AddStatement(okPrimaryKey, tbl.Name, skCreate, TScriptGenerator.CreatePrimaryKey(tbl));
end;

function TStatements.CreateProcedure(proc: TzmdProcedure; const WithCode: Boolean = true): TStatementItem;
begin
  if WithCode then
    result := AddStatement(okProcedureImpl, proc.Name, skCreate, TScriptGenerator.CreateProcImpl(TzmdProcedure(proc)))
  else
    // result := AddStatement(okProcedureIntf, proc.Name, skCreate, TScriptGenerator.CreateProcIntf(TzmdProcedure(proc), false));
    result := AddStatement(okProcedureIntf, proc.Name, skCreate, TScriptGenerator.CreateProcIntf(TzmdProcedure(proc), not proc.HasTypeOfColumnParams));
end;

function TStatements.CreateSequence(generator: TzmdGenerator): TStatementItem;
begin
  result := AddStatement(okSequence, generator.Name, skCreate, TScriptGenerator.sequence(generator));
end;

function TStatements.CreateTable(tbl: TzmdTable): TStatementItem;
begin
  result := AddStatement(okTable, tbl.Name, skCreate, TScriptGenerator.CreateTable(tbl));
end;

function TStatements.CreateTableCheck(check: TzmdCheckConstraint): TStatementItem;
begin
  result := AddStatement(okCheck, check.Name, skCreate, TScriptGenerator.CreateTableCheck(check));
end;

function TStatements.CreateTableField(Field: TzmdTableField; skipNotNull: Boolean = false): TStatementItem;
begin
  result := AddStatement(okField, Field.Name, skCreate, TScriptGenerator.CreateTableField(Field, skipNotNull));
end;

function TStatements.CreateTableIndex(tableIndex: TzmdTableIndex): TStatementItem;
begin
  result := AddStatement(okIndex, tableIndex.Name, skCreate, TScriptGenerator.CreateTableIndex(tableIndex));
end;

function TStatements.CreateTableUnique(unique: TzmdUniqueConstraint): TStatementItem;
begin
  result := AddStatement(okUnique, unique.Name, skCreate, TScriptGenerator.CreateTableUnique(unique));
end;

function TStatements.CreateTrigger(trigger: TzmdTrigger): TStatementItem;
begin
  result := AddStatement(okTrigger, trigger.Name, skCreate, TScriptGenerator.CreateTrigger(trigger));
end;

function TStatements.CreateView(view: TzmdView): TStatementItem;
begin
  result := AddStatement(okView, view.Name, skCreate, TScriptGenerator.CreateView(view));
end;

function TStatements.DropCheckConstraint(check: TzmdCheckConstraint): TStatementItem;
begin
  result := AddStatement(okCheck, check.Name, skDrop, TScriptGenerator.DropTableConstraint(check));
end;

function TStatements.DropDomain(domain: TzmdDomain): TStatementItem;
begin
  result := AddStatement(okDomain, domain.Name, skDrop, TScriptGenerator.DropDomain(domain));
end;

function TStatements.DropForeignKey(fk: TzmdForeignKey): TStatementItem;
begin
  result := AddStatement(okForeignKey, fk.Name, skDrop, TScriptGenerator.DropTableConstraint(fk));
end;

function TStatements.DropFunction(func: TzmdFunction): TStatementItem;
begin
  result := AddStatement(okFunctionIntf, func.Name, skDrop, TScriptGenerator.DropFunction(func));
end;

function TStatements.DropPackage(package: TzmdPackage): TStatementItem;
begin
  result := AddStatement(okPackage, package.Name, skDrop, TScriptGenerator.DropPackage(package));
end;

function TStatements.DropPrimaryKey(tbl: TzmdTable): TStatementItem;
begin
  result := AddStatement(okPrimaryKey, tbl.Name, skDrop, TScriptGenerator.DropTablePrimatyKey(tbl));
end;

function TStatements.DropProcedure(prc: TzmdProcedure): TStatementItem;
begin
  result := AddStatement(okProcedureIntf, prc.Name, skDrop, TScriptGenerator.DropProc(prc));
end;

function TStatements.DropSequence(sequence: TzmdGenerator): TStatementItem;
begin
  result := AddStatement(okSequence, sequence.Name, skDrop, TScriptGenerator.DropSequence(sequence));
end;

function TStatements.DropTable(tbl: TzmdTable): TStatementItem;
begin
  result := AddStatement(okTable, tbl.Name, skDrop, TScriptGenerator.DropTable(tbl));
end;

function TStatements.DropTableField(Fld: TzmdTableField): TStatementItem;
begin
  result := AddStatement(okField, Fld.Name, skDrop, TScriptGenerator.DropTableField(Fld));
end;

function TStatements.DropTableIndex(tblIndex: TzmdTableIndex): TStatementItem;
begin
  result := AddStatement(okIndex, tblIndex.Name, skDrop, TScriptGenerator.DropTableIndex(tblIndex));
end;

function TStatements.DropTrigger(trigger: TzmdTrigger): TStatementItem;
begin
  result := AddStatement(okTrigger, trigger.Name, skDrop, TScriptGenerator.DropTrigger(trigger));
end;

function TStatements.DropUnique(unique: TzmdUniqueConstraint): TStatementItem;
begin
  result := AddStatement(okUnique, unique.Name, skDrop, TScriptGenerator.DropTableConstraint(unique));
end;

function TStatements.DropView(view: TzmdView): TStatementItem;
begin
  result := AddStatement(okView, view.Name, skDrop, TScriptGenerator.DropView(view));
end;

function TStatements.GetItem(Index: Integer): TStatementItem;
begin
  result := TStatementItem(inherited Items[Index]);
end;

function TStatements.Insert(Index: Integer): TStatementItem;
begin
  result := TStatementItem(inherited Insert(Index));
end;

function TStatements.SetFieldNotNull(StatementKind: TStatementKind; Fld: TzmdTableField): TStatementItem;
begin
  result := AddStatement(okField, Fld.Name, StatementKind, TScriptGenerator.AlterTableFieldNotNull(Fld));
end;

procedure TStatements.SetItem(Index: Integer; const Value: TStatementItem);
begin
  Items[Index].Assign(Value);
end;

function TStatements.Update_NotNull(StatementKind: TStatementKind; const TableName: string; Fields: TStrings): TStatementItem;
begin
  result := AddStatement(okDML, TableName, StatementKind, TScriptGenerator.InitializeNotNull(TableName, Fields));
end;

constructor TStatementItem.Create(Collection: TCollection);
begin
  inherited;
  FObjectKind := okNone;;
  FObjectName := '';
  FStatementType := stNone;
  FStatementKind := skNone;
  FEnabled := true;
  FExecResult := erNone;
  FStatement := TStringList.Create;
  FErrorMsg := TStringList.Create;
end;

destructor TStatementItem.Destroy;
begin
  inherited;
  FreeAndNil(FStatement);
  FreeAndNil(FErrorMsg);
end;

procedure TStatementItem.Assign(Source: TPersistent);
var
  src: TStatementItem;
begin
  if Source is TStatementItem then
  begin
    src := TStatementItem(Source);
    FObjectKind := src.ObjectKind;
    FObjectName := src.ObjectName;
    FStatementType := src.StatementType;
    FStatementKind := src.StatementKind;
    Statement := src.Statement;
    Enabled := src.Enabled;
    ExecResult := src.ExecResult;
    ErrorMsg := src.ErrorMsg;
  end
  else
    inherited;
end;

function TStatementItem.DebugInfo: string;
begin
  result := StatementKindStr(StatementKind) + ' ' + ObjectKindStr(ObjectKind);

  if ObjectName <> '' then
    result := result + ': ' + ObjectName;

  result := trim(result);
end;

procedure TStatementItem.SetErrorMsg(const Value: TStringList);
begin
  FErrorMsg.Assign(Value);
end;

procedure TStatementItem.SetProperties(aObjectKind: TObjectKind; aObjectName: string; aStatementKind: TStatementKind; aStatementType: TStatementType);
begin
  FObjectKind := aObjectKind;
  FObjectName := aObjectName;
  FStatementKind := aStatementKind;
  FStatementType := aStatementType;
end;

procedure TStatementItem.SetStatement(const Value: TStringList);
begin
  FStatement.Assign(Value);
end;

end.
