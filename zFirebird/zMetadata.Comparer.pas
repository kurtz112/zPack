// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zMetadata.Comparer;

// Confronto fra due modelli dei metadati e script che porta il DETTAGLIO a
// essere uguale al MASTER. Non legge il database: lavora sui due modelli gia'
// caricati (zFb.Session.LoadMetadata, piu' EnsureAllSources per i testi), e
// chiede al chiamante solo se una tabella del dettaglio e' vuota
// (TTableEmptyCallback), per sapere se una colonna NOT NULL si aggiunge in
// un passo o in due.
//
// Dal 2026-11-14 (fase 6 dell'architettura riusabile) sta in zPack\zFirebird,
// da zFbExpert\__src, che a sua volta l'aveva da zFbTools. Cambiato rispetto
// a quella copia:
//  - niente SmartInspect: il confronto dei vincoli scrive nel registro con
//    l'evento OnLog, se assegnato;
//  - funzioni, procedure, viste, trigger e package presenti nei due database
//    si modificano con zMetadata.Alter, la stessa logica degli editor di
//    oggetto (prima AlterProcs, AlterViews, AlterTriggers e AlterPackages
//    erano vuote, e AlterFunctions confrontava la funzione del master con se
//    stessa, quindi le riscriveva tutte). Alter porta da se' SET TERM attorno
//    ai corpi: quei blocchi non si chiudono in un SET TERM del confronto;
//  - i commenti di viste, procedure, funzioni e trigger presenti nei due
//    database li scrive Alter quando quel blocco e' acceso, e AlterComments
//    non li ripete.

interface

uses
  System.SysUtils,
  System.Classes,
  zMetadata,
  zMetadata.Statements,
  zMetadata.Comparer.Params;

type
  TTableEmptyCallback = function(const TableName: string): Boolean of object;

  TMetadataComparerLogEvent = procedure(Sender: TObject; const Text: string) of object;

  TMetadataComparer = class
  private type
    TTableEmpty = (teNone, teEmpty, teNotEmpty);
  private
    FCompareParams: TCompareParams;
    FScript: TStrings;
    NotNullStatements: TStatements;
    TmpStatements: TStatements;
    FStatements: TStatements;
    FOnLog: TMetadataComparerLogEvent;
    procedure SetScript(const Value: TStrings);
  private
    TableEmptyCallback: TTableEmptyCallback;
    metaMaster, metaDetail: TzMetadata;
    procedure Log(const Text: string);
    function SameConstraint(const Master, Detail: string): Boolean;
    procedure GenerateScript(Script: TStrings);
    procedure doProc(proc: TProc; const Header: string; const Condition: Boolean; AddSetTerm: Boolean = False);
    procedure CopyNotNullStatements;
    function isTableEmpty(const TableName: string): TTableEmpty;
    // aggiunge le istruzioni di zMetadata.Alter fra due versioni dello stesso
    // oggetto (vuote = nessuna differenza)
    procedure AddAlter(ObjectKind: TObjectKind; Detail, Master: TzMetadataItem);
    // create
    procedure CreateSequences;
    procedure CreateDomains;
    procedure CreateFunctionsIntf;
    procedure CreateFunctionsImpl;
    procedure CreateTables;
    procedure CreateTableFields;
    procedure CreateTableConstraints;
    procedure CreateTableIndexes;
    procedure CreateProcsIntf;
    procedure CreateProcsImpl;
    procedure CreateViews;
    procedure CreateTriggers;
    procedure CreatePackages;
    //
    // alter
    procedure AlterDomains;
    procedure AlterFunctions;
    procedure AlterTables;
    procedure AlterTableFields;
    procedure AlterTableFieldsNotNull;
    procedure AlterTableConstraints;
    procedure AlterTableFK;
    procedure AlterTableIndexes;
    procedure AlterProcs;
    procedure AlterViews;
    procedure AlterTriggers;
    procedure AlterPackages;
    procedure AlterComments;
    //
    // drop
    procedure DropTriggers;
    procedure DropProcs;
    procedure DropViews;
    procedure DropTableIndexes;
    procedure DropTableConstraints;
    procedure DropTableFields;
    procedure DropTables;
    procedure DropFunctions;
    procedure DropSequences;
    procedure DropDomains;
    procedure DropPackages;
    // detail
    procedure DetailCommentViews;
    procedure DetailCommentProcs;
    procedure DetailCommentFuncs;
    procedure DetailDropTrigger;
    procedure DetailDropProcs;
    procedure DetailDropViews;
    procedure DetailDropFuncs;
    procedure DetailDropPackages;
    procedure DetailDropConstraints;
    // master
    procedure MasterFuncsInterface;
    procedure MasterFuncsImplementation;
    procedure MasterProcsInterface;
    procedure MasterProcsImplementation;
    procedure MasterCreateTriggers;
    procedure MasterCreateViews;
    procedure MasterCreatePackages;
    procedure MasterCreateConstraints;
  public
    constructor Create;
    destructor Destroy; override;

    procedure InitScriptHeader(Script: TStrings);

    procedure Compare(metadataMaster, metadataDetail: TzMetadata; aTableEmptyCallback: TTableEmptyCallback);

  public
    property CompareParams: TCompareParams read FCompareParams write FCompareParams;
    property Statements: TStatements read FStatements;
    property Script: TStrings read FScript write SetScript;
    // registro del confronto, al posto di SmartInspect: vuoto = niente
    property OnLog: TMetadataComparerLogEvent read FOnLog write FOnLog;
  end;

implementation

uses
  zCollection,
  System.Math,
  System.StrUtils,
  zMetadata.Alter;

constructor TMetadataComparer.Create;
begin
  inherited;
  metaMaster := nil;
  metaDetail := nil;
  TableEmptyCallback := nil;
  FCompareParams := TCompareParams.Create;
  NotNullStatements := TStatements.Create(TStatementItem);
  TmpStatements := TStatements.Create(TStatementItem);
  FStatements := TStatements.Create(TStatementItem);
  FScript := TStringList.Create;
end;

destructor TMetadataComparer.Destroy;
begin
  inherited;
  FreeAndNil(FCompareParams);
  FreeAndNil(NotNullStatements);
  FreeAndNil(TmpStatements);
  FreeAndNil(FStatements);
  FreeAndNil(FScript);
end;

procedure TMetadataComparer.Log(const Text: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Text);
end;

function TMetadataComparer.SameConstraint(const Master, Detail: string): Boolean;
var
  s1, s2: string;
begin
  s1 := Trim(StringReplace(Master, 'CHECK', '', [rfIgnoreCase]));
  s2 := Trim(StringReplace(Detail, 'CHECK', '', [rfIgnoreCase]));

  result := SameText(s1, s2);

  if not result then
    Log('Vincolo diverso - master: ' + s1 + ' - dettaglio: ' + s2);
end;

procedure TMetadataComparer.GenerateScript(Script: TStrings);
var
  I: Integer;
begin
  Script.BeginUpdate;
  try
    InitScriptHeader(Script);

    for I := 0 to Statements.Count - 1 do
      if Statements[I].Enabled then
      begin
        if Statements[I].StatementType = stSeparator then
          Script.Add('')
        else
          Script.AddStrings(Statements[I].Statement);
      end;
  finally
    Script.EndUpdate;
  end;
end;

procedure TMetadataComparer.InitScriptHeader(Script: TStrings);
begin
  Script.Clear;

  Script.Add('-- Generato dal confronto dei metadati il ' + DateTimeToStr(now));
  Script.Add('');
  Script.Add('SET NAMES UTF8;');
  Script.Add('');
  Script.Add('SET SQL DIALECT 3;');
  Script.Add('');
  Script.Add('SET AUTODDL ON;');
  Script.Add('');
end;

procedure TMetadataComparer.SetScript(const Value: TStrings);
begin
  FScript.Assign(Value);
end;

procedure TMetadataComparer.Compare(metadataMaster, metadataDetail: TzMetadata; aTableEmptyCallback: TTableEmptyCallback);
begin
  TableEmptyCallback := aTableEmptyCallback;
  metaMaster := metadataMaster;
  metaDetail := metadataDetail;

  Statements.Clear;
  // CREATE
  doProc(CreateSequences, 'CREATE - Sequences', CompareParams.Add.Sequences);
  doProc(CreateDomains, 'CREATE - Domains', CompareParams.Add.Domains);
  doProc(CreateFunctionsIntf, 'CREATE - Functions (interface)', CompareParams.Add.Functions, true);
  doProc(CreateFunctionsImpl, 'CREATE - Functions (implementation)', CompareParams.Add.Functions, true);
  doProc(CreateTables, 'CREATE - Tables', CompareParams.Add.Tables);
  doProc(CreateTableFields, 'CREATE - Tables.Fields', CompareParams.Add.TableFields);
  doProc(CreateTableConstraints, 'CREATE - Tables.Constraints', CompareParams.Add.TableConstraints);
  doProc(CreateTableIndexes, 'CREATE - Tables.Indexes', CompareParams.Add.TableIndexes);
  doProc(CreateProcsIntf, 'CREATE - Procs (interface)', CompareParams.Add.Procs, true);
  doProc(CreateProcsImpl, 'CREATE - Procs (implementation)', CompareParams.Add.Procs, true);
  doProc(CreateViews, 'CREATE - Views', CompareParams.Add.Views, true);
  doProc(CreateTriggers, 'CREATE - Triggers', CompareParams.Add.Triggers, true);
  doProc(CreatePackages, 'CREATE - Packages', CompareParams.Add.Packages, true);
  //
  // ALTER: i blocchi fatti con zMetadata.Alter senza SET TERM del confronto,
  // perche' Alter lo mette da se' attorno ai corpi
  doProc(AlterDomains, 'ALTER - Domains', CompareParams.Alter.Domains);
  doProc(AlterFunctions, 'ALTER - Functions', CompareParams.Alter.Functions);
  doProc(AlterTables, 'ALTER - Tables', CompareParams.Alter.Tables);
  doProc(AlterTableFields, 'ALTER - Tables.Fields', CompareParams.Alter.TableFields);
  doProc(AlterTableConstraints, 'ALTER - Table.Constraints', CompareParams.Alter.TableConstraints);
  doProc(AlterTableFK, 'ALTER - Table.FK', CompareParams.Alter.TableFK);
  doProc(AlterTableIndexes, 'ALTER - Tables.Indexes', CompareParams.Alter.TableIndexes);
  doProc(AlterProcs, 'ALTER - Procs', CompareParams.Alter.Procs);
  doProc(AlterViews, 'ALTER - Views', CompareParams.Alter.Views);
  doProc(AlterTriggers, 'ALTER - Triggers', CompareParams.Alter.Triggers);
  doProc(AlterPackages, 'ALTER - Packages', CompareParams.Alter.Package);
  doProc(AlterComments, 'Comments', CompareParams.Alter.Comments);
  //
  // DROP
  doProc(DropTriggers, 'DROP - Triggers', CompareParams.Drop.Triggers);
  doProc(DropViews, 'DROP - Views', CompareParams.Drop.Views);
  doProc(DropProcs, 'DROP - Procs', CompareParams.Drop.Procs);
  doProc(DropTableIndexes, 'DROP - Tables.Indexes', CompareParams.Drop.TableIndexes);
  doProc(DropTableConstraints, 'DROP - Tables.Constraints', CompareParams.Drop.TableConstraints);
  doProc(DropTableFields, 'DROP - Tables.Fields', CompareParams.Drop.TableFields);
  doProc(DropTables, 'DROP - Tables', CompareParams.Drop.Tables);
  doProc(DropFunctions, 'DROP - Functions', CompareParams.Drop.Functions);
  doProc(DropDomains, 'DROP - Domains', CompareParams.Drop.Domains);
  doProc(DropSequences, 'DROP - Sequences', CompareParams.Drop.Sequences);
  doProc(DropPackages, 'DROP - Packages', CompareParams.Drop.Packages, true);
  //
  // Detail
  doProc(DetailCommentViews, 'Comment - Views', CompareParams.Detail.CommentViews, true);
  doProc(DetailCommentProcs, 'Comment - Procs', CompareParams.Detail.CommentProcs, true);
  doProc(DetailCommentFuncs, 'Comment - Funcs', CompareParams.Detail.CommentFunc, true);
  doProc(DetailDropFuncs, 'DROP - Functions', CompareParams.Detail.DropFuncs);
  doProc(DetailDropProcs, 'DROP - Procs', CompareParams.Detail.DropProcs);
  doProc(DetailDropTrigger, 'DROP - Triggers', CompareParams.Detail.DropTrigger);
  doProc(DetailDropViews, 'DROP - Views', CompareParams.Detail.DropViews);
  doProc(DetailDropConstraints, 'DROP - Constraints', CompareParams.Detail.DropConstraints);
  doProc(DetailDropPackages, 'DROP - Packages', CompareParams.Detail.DropPackages);
  //
  // Master
  doProc(MasterFuncsInterface, 'Functions Interface', CompareParams.Master.FuncsInterface, true);
  doProc(MasterFuncsImplementation, 'Functions Implementation', CompareParams.Master.FuncsImplementation, true);
  doProc(MasterProcsInterface, 'Procedures Interface', CompareParams.Master.ProcsInterface, true);
  doProc(MasterProcsImplementation, 'Procedures Implementation', CompareParams.Master.ProcsImplementation, true);
  doProc(MasterCreateTriggers, 'Create Triggers', CompareParams.Master.Triggers, true);
  doProc(MasterCreateViews, 'Create Views', CompareParams.Master.Views, true);
  doProc(MasterCreateConstraints, 'Create Constraints', CompareParams.Master.Constraints, False);
  doProc(MasterCreatePackages, 'Create Packages', CompareParams.Master.Packages, true);
  //
  // generate
  GenerateScript(Script);

  Log(Format('Confronto finito: %d voci nello script', [Statements.Count]));
end;

procedure TMetadataComparer.CopyNotNullStatements;
var
  I: Integer;
begin

  if NotNullStatements.Count > 0 then
  begin
    TmpStatements.AddSeparator;

    TmpStatements.Header('@NOT NULL');

    for I := 0 to NotNullStatements.Count - 1 do
      TmpStatements.Add.Assign(NotNullStatements[I]);

    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.doProc(proc: TProc; const Header: string; const Condition: Boolean; AddSetTerm: Boolean = False);
var
  I: Integer;
begin
  if not Condition then
    Exit;

  NotNullStatements.Clear;
  TmpStatements.Clear;

  proc;

  if TmpStatements.Count = 0 then
    Exit;

  Statements.Header(Header);

  if AddSetTerm then
    Statements.SetTerm(true);

  for I := 0 to TmpStatements.Count - 1 do
    Statements.Add.Assign(TmpStatements[I]);

  if AddSetTerm then
    Statements.SetTerm(False);

  Statements.AddSeparator;
end;

procedure TMetadataComparer.AddAlter(ObjectKind: TObjectKind; Detail, Master: TzMetadataItem);
var
  Text: string;
begin
  try
    Text := TzmdAlter.ForItem(Detail, Master);
  except
    on E: Exception do
    begin
      // un oggetto che Alter non sa trattare non ferma il confronto: lo si
      // segnala nello script e nel registro
      Log(Master.Name + ': ' + E.Message);
      TmpStatements.AddMessage('-- ' + Master.Name + ': ' + E.Message);
      Exit;
    end;
  end;

  if Trim(Text) = '' then
    Exit;

  TmpStatements.AddText(ObjectKind, Master.Name, skAlter, Text);
  TmpStatements.AddSeparator;
end;

procedure TMetadataComparer.CreateSequences;
var
  item: TzCollectionItem;
begin
  for item in metaMaster.Generators.Join(metaDetail.Generators, joComplement) do
    TmpStatements.CreateSequence(item as TzmdGenerator);
end;

procedure TMetadataComparer.CreateDomains;
var
  item: TzCollectionItem;
  domain: TzmdDomain;
begin
  for item in metaMaster.Domains.Join(metaDetail.Domains, joComplement) do
  begin
    domain := TzmdDomain(item);
    TmpStatements.CreateDomain(domain);
  end;
end;

procedure TMetadataComparer.CreateFunctionsIntf;
var
  item: TzCollectionItem;
begin
  for item in metaMaster.Functions.Join(metaDetail.Functions, joComplement) do
    if TzmdFunction(item).Package.IsEmpty then
    begin
      TmpStatements.CreateFunction(TzmdFunction(item), False);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.CreateFunctionsImpl;
var
  item: TzCollectionItem;
begin
  for item in metaMaster.Functions.Join(metaDetail.Functions, joComplement) do
    if TzmdFunction(item).Package.IsEmpty then
    begin
      TmpStatements.CreateFunction(TzmdFunction(item), true);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.CreateProcsImpl;
var
  item: TzCollectionItem;
begin
  for item in metaMaster.Procedures.Join(metaDetail.Procedures, joComplement) do
    if TzmdProcedure(item).Package.IsEmpty then
    begin
      TmpStatements.CreateProcedure(TzmdProcedure(item), true);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.CreateProcsIntf;
var
  item: TzCollectionItem;
begin
  for item in metaMaster.Procedures.Join(metaDetail.Procedures, joComplement) do
    if TzmdProcedure(item).Package.IsEmpty then
    begin
      TmpStatements.CreateProcedure(TzmdProcedure(item), False);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.CreateTableConstraints;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
  I: Integer;
  checkMaster: TzmdCheckConstraint;
begin
  // tabelle modificate
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];
    // la chiave primaria no, sta fra gli alter; le chiavi esterne dopo tutti
    // i create

    for subItem in tblMaster.UniqueConstraints.Join(tblDetail.UniqueConstraints, joComplement) do
      TmpStatements.CreateTableUnique(TzmdUniqueConstraint(subItem));

    for subItem in tblMaster.CheckConstraints.Join(tblDetail.CheckConstraints, joComplement) do
    begin
      checkMaster := TzmdCheckConstraint(subItem);

      // stesso vincolo con un altro nome: si toglie quello del dettaglio
      for I := 0 to tblDetail.CheckConstraints.Count - 1 do
        if SameText(tblDetail.CheckConstraints[I].CheckConstraint.Text, checkMaster.CheckConstraint.Text) then
        begin
          TmpStatements.DropCheckConstraint(tblDetail.CheckConstraints[I]);
          Break;
        end;

      TmpStatements.CreateTableCheck(checkMaster);
    end;
  end;
end;

procedure TMetadataComparer.CreateTableIndexes;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
begin
  // tabelle modificate
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    for subItem in tblMaster.Indexes.Join(tblDetail.Indexes, joComplement) do
      TmpStatements.CreateTableIndex(TzmdTableIndex(subItem));
  end;
end;

procedure TMetadataComparer.CreateTables;
var
  I: Integer;
  item: TzCollectionItem;
  tbl: TzmdTable;
begin
  for item in metaMaster.Tables.Join(metaDetail.Tables, joComplement) do
  begin
    tbl := TzmdTable(item);

    TmpStatements.CreateTable(tbl);

    // vincoli, senza le chiavi esterne

    if CompareParams.Add.TableConstraints then
      if tbl.PrimaryKeyName <> '' then
        TmpStatements.CreatePrimaryKey(tbl);

    if CompareParams.Add.TableConstraints then
      for I := 0 to tbl.UniqueConstraints.Count - 1 do
        TmpStatements.CreateTableUnique(tbl.UniqueConstraints[I]);

    if CompareParams.Add.TableConstraints then
      for I := 0 to tbl.CheckConstraints.Count - 1 do
        TmpStatements.CreateTableCheck(tbl.CheckConstraints[I]);

    if CompareParams.Add.TableIndexes then
      for I := 0 to tbl.Indexes.Count - 1 do
        TmpStatements.CreateTableIndex(tbl.Indexes[I]);

    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.CreateTableFields;
var
  item: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;

  procedure AddFieldsDDL(tblMaster, tblDetail: TzmdTable);
  var
    s: string;
    nn: TStringList;
    Field: TzmdTableField;
    item: TzCollectionItem;
    IsEmpty: TTableEmpty;
    skipNotNull: Boolean;
  begin
    IsEmpty := teNone;

    nn := TStringList.Create;
    try
      for item in tblMaster.Fields.Join(tblDetail.Fields, joComplement) do
      begin
        Field := TzmdTableField(item);

        skipNotNull := False;

        if Field.NotNull then
        begin
          if IsEmpty = teNone then
            IsEmpty := isTableEmpty(tblMaster.name);

          if IsEmpty = teNotEmpty then
          begin
            skipNotNull := true;

            s := Field.name + ' = ';

            if Field.DefaultValue = '' then
              s := s + 'NULL'
            else
              s := s + Trim(StringReplace(Field.DefaultValue, 'DEFAULT', '', [rfIgnoreCase]));

            nn.Add(s);
          end;
        end;

        TmpStatements.CreateTableField(Field, skipNotNull);
      end;

      if nn.Count > 0 then
      begin
        // update
        NotNullStatements.AddSeparator;
        NotNullStatements.Update_NotNull(skCreate, tblMaster.name, nn);
        NotNullStatements.AddSeparator;

        for item in tblMaster.Fields.Join(tblDetail.Fields, joComplement) do
        begin
          Field := TzmdTableField(item);
          if Field.NotNull then
            NotNullStatements.SetFieldNotNull(skCreate, Field);
        end;
      end;
    finally
      FreeAndNil(nn);
    end;
  end;

begin

  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];
    AddFieldsDDL(tblMaster, tblDetail);
  end;

  CopyNotNullStatements;
end;

procedure TMetadataComparer.CreateTriggers;
var
  item: TzCollectionItem;
begin

  for item in metaMaster.Triggers.Join(metaDetail.Triggers, joComplement) do
  begin
    TmpStatements.CreateTrigger(TzmdTrigger(item));
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.CreateViews;
var
  item: TzCollectionItem;
begin

  for item in metaMaster.Views.Join(metaDetail.Views, joComplement) do
  begin
    TmpStatements.CreateView(TzmdView(item));
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.AlterDomains;
var
  item: TzCollectionItem;
  masterDomain, detailDomain: TzmdDomain;
begin
  for item in metaMaster.Domains.Join(metaDetail.Domains, joIntersect) do
  begin
    masterDomain := TzmdDomain(item);
    detailDomain := metaDetail.Domains[metaDetail.Domains.IndexOf(masterDomain.name)];

    // type
    if masterDomain.FbDataType <> detailDomain.FbDataType then
    begin
      TmpStatements.AlterDomainType(masterDomain);
      TmpStatements.AddSeparator;
    end;

    // check
    if not SameConstraint(masterDomain.CheckConstraint, detailDomain.CheckConstraint) then
    begin
      TmpStatements.AlterDomainDropCheckConstraint(masterDomain);
      TmpStatements.AlterDomainAddCheckConstraint(masterDomain);
      TmpStatements.AddSeparator;
    end;
  end;
end;

procedure TMetadataComparer.AlterFunctions;
var
  item: TzCollectionItem;
  masterFunc: TzmdFunction;
begin
  // le funzioni di package si allineano con il package
  for item in metaMaster.Functions.Join(metaDetail.Functions, joIntersect) do
    if TzmdFunction(item).Package.IsEmpty then
    begin
      masterFunc := TzmdFunction(item);
      AddAlter(okFunctionImpl, metaDetail.Functions[metaDetail.Functions.IndexOf(masterFunc.name)], masterFunc);
    end;
end;

procedure TMetadataComparer.AlterProcs;
var
  item: TzCollectionItem;
  masterProc: TzmdProcedure;
begin
  for item in metaMaster.Procedures.Join(metaDetail.Procedures, joIntersect) do
    if TzmdProcedure(item).Package.IsEmpty then
    begin
      masterProc := TzmdProcedure(item);
      AddAlter(okProcedureImpl, metaDetail.Procedures[metaDetail.Procedures.IndexOf(masterProc.name)], masterProc);
    end;
end;

procedure TMetadataComparer.AlterTableConstraints;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
  checkMaster, checkDetail: TzmdCheckConstraint;
  uniqueMaster, uniqueDetail: TzmdUniqueConstraint;
begin
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    // check
    for subItem in tblMaster.CheckConstraints.Join(tblDetail.CheckConstraints, joIntersect) do
    begin
      checkMaster := TzmdCheckConstraint(subItem);
      checkDetail := tblDetail.CheckConstraints[tblDetail.CheckConstraints.IndexOf(checkMaster.name)];

      if SameConstraint(checkMaster.CheckConstraint.Text, checkDetail.CheckConstraint.Text) then
        Continue;

      TmpStatements.DropCheckConstraint(checkMaster);
      TmpStatements.CreateTableCheck(checkMaster);
      TmpStatements.AddSeparator;
    end;

    // unique
    for subItem in tblMaster.UniqueConstraints.Join(tblDetail.UniqueConstraints, joIntersect) do
    begin
      uniqueMaster := TzmdUniqueConstraint(subItem);
      uniqueDetail := tblDetail.UniqueConstraints[tblDetail.UniqueConstraints.IndexOf(uniqueMaster.name)];

      if uniqueMaster.IndexName = uniqueDetail.IndexName then
        if uniqueMaster.UniqueFieldNames.ItemNames = uniqueDetail.UniqueFieldNames.ItemNames then
          Continue;

      TmpStatements.DropUnique(uniqueMaster);
      TmpStatements.CreateTableUnique(uniqueMaster);
      TmpStatements.AddSeparator;
    end;
  end;
end;

procedure TMetadataComparer.AlterTableFields;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
  fldMaster, fldDetail: TzmdTableField;
begin

  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    // tipo del campo
    for subItem in tblMaster.Fields.Join(tblDetail.Fields, joIntersect) do
    begin
      fldMaster := TzmdTableField(subItem);
      fldDetail := tblDetail.Fields[tblDetail.Fields.IndexOf(fldMaster.name)];

      if (fldMaster.HasDomain and (fldMaster.domain <> fldDetail.domain)) or (fldMaster.FbDataType <> fldDetail.FbDataType) or (fldMaster.Identity <> fldDetail.Identity) then
        if not fldMaster.Calculated then
          TmpStatements.AlterTableFieldType(fldMaster);
    end;

    // valore predefinito
    for subItem in tblMaster.Fields.Join(tblDetail.Fields, joIntersect) do
    begin
      fldMaster := TzmdTableField(subItem);
      fldDetail := tblDetail.Fields[tblDetail.Fields.IndexOf(fldMaster.name)];

      if fldMaster.DefaultFromField <> fldDetail.DefaultFromField then
        TmpStatements.AlterTableFieldDefault(fldMaster);
    end;
  end;

  AlterTableFieldsNotNull;
end;

procedure TMetadataComparer.AlterTableFieldsNotNull;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
  fldMaster, fldDetail: TzmdTableField;
  s: string;
  IsEmpty: TTableEmpty;
  nn: TStringList;

  function HasNonNull: Boolean;
  var
    subItem: TzCollectionItem;
    fldMaster, fldDetail: TzmdTableField;
  begin
    result := False;

    for subItem in tblMaster.Fields.Join(tblDetail.Fields, joIntersect) do
    begin
      fldMaster := TzmdTableField(subItem);
      fldDetail := tblDetail.Fields[tblDetail.Fields.IndexOf(fldMaster.name)];

      if fldMaster.NotNull <> fldDetail.NotNull then
        if fldMaster.NotNull then
        begin
          result := true;
          Exit;
        end;
    end;
  end;

begin
  nn := TStringList.Create;
  try

    for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
    begin
      tblMaster := TzmdTable(item);
      tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

      if HasNonNull then
      begin
        IsEmpty := isTableEmpty(tblMaster.name);

        if IsEmpty = teNotEmpty then
        begin
          // ZC 14.11.2026: l'elenco riparte da vuoto a ogni tabella; prima
          // si portava dietro i campi delle tabelle precedenti
          nn.Clear;

          for subItem in tblMaster.Fields.Join(tblDetail.Fields, joIntersect) do
          begin
            fldMaster := TzmdTableField(subItem);
            fldDetail := tblDetail.Fields[tblDetail.Fields.IndexOf(fldMaster.name)];

            if fldMaster.NotNull <> fldDetail.NotNull then
              if fldMaster.NotNull then
              begin
                s := fldMaster.name + ' = ';

                if fldMaster.DefaultValue = '' then
                  s := s + 'NULL'
                else
                  s := s + Trim(StringReplace(fldMaster.DefaultValue, 'DEFAULT', '', [rfIgnoreCase]));

                nn.Add(s);
              end;
          end;

          if nn.Count > 0 then
          begin
            // update
            NotNullStatements.AddSeparator;
            NotNullStatements.Update_NotNull(skAlter, tblMaster.name, nn);
            NotNullStatements.AddSeparator;
          end;
        end;

        // set not null
        for subItem in tblMaster.Fields.Join(tblDetail.Fields, joIntersect) do
        begin
          fldMaster := TzmdTableField(subItem);
          fldDetail := tblDetail.Fields[tblDetail.Fields.IndexOf(fldMaster.name)];

          if fldMaster.NotNull <> fldDetail.NotNull then
            NotNullStatements.SetFieldNotNull(skAlter, fldMaster);
        end;
      end;
    end;
  finally
    FreeAndNil(nn);
  end;

  CopyNotNullStatements;
end;

procedure TMetadataComparer.AlterTableFK;

  procedure DropUnusedFK;
  var
    I: Integer;
    item, subItem: TzCollectionItem;
    tblMaster, tblDetail: TzmdTable;
  begin
    // chiavi esterne delle tabelle che verranno eliminate: potrebbero
    // impedire la modifica di chiavi primarie
    for item in metaDetail.Tables.Join(metaMaster.Tables, joComplement) do
    begin
      tblDetail := TzmdTable(item);

      for I := 0 to tblDetail.ForeignKeys.Count - 1 do
        TmpStatements.DropForeignKey(tblDetail.ForeignKeys[I]);
    end;

    for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
    begin
      tblMaster := TzmdTable(item);
      tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

      for subItem in tblDetail.ForeignKeys.Join(tblMaster.ForeignKeys, joComplement) do
        TmpStatements.DropForeignKey(subItem as TzmdForeignKey);
    end;
  end;

  function isValidFK(fk: TzmdForeignKey): Boolean;
  var
    tbl: TzmdTable;
    I: Integer;
  begin
    result := False;

    // prima nel dettaglio, dato che l'eventuale chiave primaria o univoca
    // gia' presente non verrebbe modificata
    tbl := metaDetail.Tables.Get(fk.FkTable, 0);
    if not Assigned(tbl) then
      tbl := metaMaster.Tables.Get(fk.FkTable, 0);

    if not Assigned(tbl) then
      Exit(False);

    if SameText(fk.FkFields.ItemNames, tbl.PrimaryKey.ItemNames) then
      Exit(true);

    for I := 0 to tbl.UniqueConstraints.Count - 1 do
      if SameText(fk.FkFields.ItemNames, tbl.UniqueConstraints[I].UniqueFieldNames.ItemNames) then
        Exit(true);
  end;

var
  I: Integer;
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
  fkMaster, fkDetail: TzmdForeignKey;
  needSeparator: Boolean;
begin
  // primo: chiavi esterne non piu' usate
  DropUnusedFK;

  // secondo: chiavi esterne delle tabelle nuove
  needSeparator := False;
  for item in metaMaster.Tables.Join(metaDetail.Tables, joComplement) do
  begin
    tblMaster := TzmdTable(item);

    for I := 0 to tblMaster.ForeignKeys.Count - 1 do
      if isValidFK(tblMaster.ForeignKeys[I]) then
      begin
        TmpStatements.CreateForeignKey(tblMaster.ForeignKeys[I]);
        needSeparator := true;
      end;

    if needSeparator then
      TmpStatements.AddSeparator;
  end;

  // terzo: chiavi esterne nuove o cambiate delle tabelle gia' presenti
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    for subItem in tblMaster.ForeignKeys.Join(tblDetail.ForeignKeys, joIntersect) do
      if isValidFK(subItem as TzmdForeignKey) then
      begin
        fkMaster := TzmdForeignKey(subItem);
        fkDetail := tblDetail.ForeignKeys[tblDetail.ForeignKeys.IndexOf(fkMaster.name)];

        if fkMaster.FkTable = fkDetail.FkTable then
          if fkMaster.UpdateRule = fkDetail.UpdateRule then
            if fkMaster.DeleteRule = fkDetail.DeleteRule then
              if fkMaster.FkFields.ItemNames = fkDetail.FkFields.ItemNames then
                if fkMaster.Fields.ItemNames = fkDetail.Fields.ItemNames then
                  Continue;

        TmpStatements.DropForeignKey(fkMaster);
        TmpStatements.CreateForeignKey(fkMaster);
        TmpStatements.AddSeparator;
      end;
  end;
end;

procedure TMetadataComparer.AlterTableIndexes;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
  idxMaster, idxDetail: TzmdTableIndex;
begin
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    for subItem in tblMaster.Indexes.Join(tblDetail.Indexes, joIntersect) do
    begin
      idxMaster := TzmdTableIndex(subItem);
      idxDetail := tblDetail.Indexes[tblDetail.Indexes.IndexOf(idxMaster.name)];

      if idxMaster.unique = idxDetail.unique then
        if idxMaster.Inactive = idxDetail.Inactive then
          if idxMaster.Descending = idxDetail.Descending then
            if idxMaster.IndexExpression = idxDetail.IndexExpression then
              if idxMaster.IndexFieldNames.ItemNames = idxDetail.IndexFieldNames.ItemNames then
                Continue;

      TmpStatements.DropTableIndex(idxMaster);
      TmpStatements.CreateTableIndex(idxMaster);
    end;
  end;
end;

procedure TMetadataComparer.AlterTables;
begin
  // campi, vincoli e indici delle tabelle hanno i loro blocchi
  // (AlterTableFields, AlterTableConstraints, AlterTableFK,
  // AlterTableIndexes): qui non resta niente da fare
end;

procedure TMetadataComparer.AlterTriggers;
var
  item: TzCollectionItem;
  masterTrigger: TzmdTrigger;
begin
  for item in metaMaster.Triggers.Join(metaDetail.Triggers, joIntersect) do
  begin
    masterTrigger := TzmdTrigger(item);
    AddAlter(okTrigger, metaDetail.Triggers[metaDetail.Triggers.IndexOf(masterTrigger.name)], masterTrigger);
  end;
end;

procedure TMetadataComparer.AlterViews;
var
  item: TzCollectionItem;
  masterView: TzmdView;
begin
  for item in metaMaster.Views.Join(metaDetail.Views, joIntersect) do
  begin
    masterView := TzmdView(item);
    AddAlter(okView, metaDetail.Views[metaDetail.Views.IndexOf(masterView.name)], masterView);
  end;
end;

procedure TMetadataComparer.AlterPackages;
var
  item: TzCollectionItem;
  masterPackage: TzmdPackage;
begin
  for item in metaMaster.Packages.Join(metaDetail.Packages, joIntersect) do
  begin
    masterPackage := TzmdPackage(item);
    AddAlter(okPackage, metaDetail.Packages[metaDetail.Packages.IndexOf(masterPackage.name)], masterPackage);
  end;
end;

procedure TMetadataComparer.DropSequences;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Generators.Join(metaMaster.Generators, joComplement) do
    TmpStatements.DropSequence(item as TzmdGenerator);
end;

procedure TMetadataComparer.DropDomains;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Domains.Join(metaMaster.Domains, joComplement) do
    TmpStatements.DropDomain(item as TzmdDomain);
end;

procedure TMetadataComparer.DropFunctions;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Functions.Join(metaMaster.Functions, joComplement) do
    if TzmdFunction(item).Package.IsEmpty then
      TmpStatements.DropFunction(item as TzmdFunction);
end;

procedure TMetadataComparer.DropTableFields;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
begin
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    for subItem in tblDetail.Fields.Join(tblMaster.Fields, joComplement) do
      TmpStatements.DropTableField(subItem as TzmdTableField);
  end;
end;

procedure TMetadataComparer.DropTableConstraints;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
begin
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    for subItem in tblDetail.CheckConstraints.Join(tblMaster.CheckConstraints, joComplement) do
      TmpStatements.DropCheckConstraint(subItem as TzmdCheckConstraint);

    for subItem in tblDetail.UniqueConstraints.Join(tblMaster.UniqueConstraints, joComplement) do
      TmpStatements.DropUnique(subItem as TzmdUniqueConstraint);

    for subItem in tblDetail.ForeignKeys.Join(tblMaster.ForeignKeys, joComplement) do
      TmpStatements.DropForeignKey(subItem as TzmdForeignKey);

    if tblMaster.PrimaryKeyName = '' then
      if tblDetail.PrimaryKeyName <> '' then
        TmpStatements.DropPrimaryKey(tblDetail);
  end;
end;

procedure TMetadataComparer.DropTableIndexes;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
begin
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    for subItem in tblDetail.Indexes.Join(tblMaster.Indexes, joComplement) do
      TmpStatements.DropTableIndex(subItem as TzmdTableIndex);
  end;
end;

procedure TMetadataComparer.DropTables;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Tables.Join(metaMaster.Tables, joComplement) do
    TmpStatements.DropTable(item as TzmdTable);
end;

procedure TMetadataComparer.DropProcs;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Procedures.Join(metaMaster.Procedures, joComplement) do
    TmpStatements.DropProcedure(item as TzmdProcedure);
end;

procedure TMetadataComparer.DropTriggers;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Triggers.Join(metaMaster.Triggers, joComplement) do
    TmpStatements.DropTrigger(item as TzmdTrigger);
end;

procedure TMetadataComparer.DropViews;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Views.Join(metaMaster.Views, joComplement) do
    TmpStatements.DropView(item as TzmdView);
end;

function TMetadataComparer.isTableEmpty(const TableName: string): TTableEmpty;
begin
  result := teNone;

  if not Assigned(TableEmptyCallback) then
    Exit;

  if TableEmptyCallback(TableName) then
    result := teEmpty
  else
    result := teNotEmpty;
end;

procedure TMetadataComparer.AlterComments;

  // IntersectHandled: gli oggetti presenti nei due database hanno gia' il
  // commento dal loro blocco alter (zMetadata.Alter); qui restano quelli nuovi
  procedure enum(objectKind: TObjectKind; ObjectKindStr: string; masterColl, detailColl: TzCustomCollection; const IntersectHandled: Boolean = False);
  var
    item: TCollectionItem;
    masterItem, detailItem: TzMetadataItem;
  begin

    if not Assigned(detailColl) then
    begin

      for item in masterColl do
      begin
        masterItem := TzMetadataItem(item);
        if masterItem.Description.Text <> '' then
        begin
          TmpStatements.Comment(objectKind, ObjectKindStr, masterItem);
          TmpStatements.AddSeparator;
        end;
      end;
    end
    else
    begin

      for item in masterColl.Join(detailColl, joComplement) do
      begin
        masterItem := TzMetadataItem(item);
        if masterItem.Description.Text <> '' then
        begin
          TmpStatements.Comment(objectKind, ObjectKindStr, masterItem);
          TmpStatements.AddSeparator;
        end;
      end;

      if IntersectHandled then
        Exit;

      for item in masterColl.Join(detailColl, joIntersect) do
      begin
        masterItem := TzMetadataItem(item);
        detailItem := detailColl.Items[detailColl.IndexOf(masterItem.name)] as TzMetadataItem;

        if masterItem.Description.Text <> detailItem.Description.Text then
        begin
          TmpStatements.Comment(objectKind, ObjectKindStr, masterItem);
          TmpStatements.AddSeparator;
        end;
      end;
    end;
  end;

var
  item: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
begin

  enum(okSequence, 'SEQUENCE', metaMaster.Generators, metaDetail.Generators);
  enum(okDomain, 'DOMAIN', metaMaster.Domains, metaDetail.Domains);
  enum(okFunctionIntf, 'FUNCTION', metaMaster.Functions, metaDetail.Functions, CompareParams.Alter.Functions);

  enum(okView, 'VIEW', metaMaster.Views, metaDetail.Views, CompareParams.Alter.Views);
  enum(okProcedureIntf, 'PROCEDURE', metaMaster.Procedures, metaDetail.Procedures, CompareParams.Alter.Procs);
  enum(okTrigger, 'TRIGGER', metaMaster.Triggers, metaDetail.Triggers, CompareParams.Alter.Triggers);
  enum(okTable, 'TABLE', metaMaster.Tables, metaDetail.Tables);

  // campi delle tabelle nuove
  for item in metaMaster.Tables.Join(metaDetail.Tables, joComplement) do
  begin
    tblMaster := TzmdTable(item);
    enum(okField, 'COLUMN', tblMaster.Fields, nil);
  end;

  // campi delle altre tabelle
  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.name)];

    enum(okField, 'COLUMN', tblMaster.Fields, tblDetail.Fields);
  end;
end;

procedure TMetadataComparer.CreatePackages;
var
  item: TzCollectionItem;
begin

  for item in metaMaster.Packages.Join(metaDetail.Packages, joComplement) do
  begin
    TmpStatements.CreatePackage(TzmdPackage(item));
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.DetailCommentViews;
var
  view: TzmdView;
begin
  for view in metaDetail.Views do
  begin
    TmpStatements.CommentView(view);
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.DetailCommentProcs;
var
  proc: TzmdProcedure;
begin
  for proc in metaDetail.Procedures do
    if proc.Package.IsEmpty then
    begin
      TmpStatements.CommentProcedure(proc);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.DetailCommentFuncs;
var
  func: TzmdFunction;
begin
  for func in metaDetail.Functions do
    if func.Package.IsEmpty then
    begin
      TmpStatements.CommentFunction(func);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.DetailDropConstraints;
var
  table: TzmdTable;
  fk: TzmdForeignKey;
  unique: TzmdUniqueConstraint;
begin
  // FK
  TmpStatements.AddSeparator;
  TmpStatements.Header('Drop FK');
  for table in metaDetail.Tables do
    for fk in table.ForeignKeys do
      TmpStatements.DropForeignKey(fk);

  // UNIQUE
  TmpStatements.AddSeparator;
  TmpStatements.Header('Drop Unique');
  for table in metaDetail.Tables do
    for unique in table.UniqueConstraints do
      TmpStatements.DropUnique(unique);

  // PK
  TmpStatements.AddSeparator;
  TmpStatements.Header('Drop PK');
  for table in metaDetail.Tables do
    if not table.PrimaryKeyName.IsEmpty then
      TmpStatements.DropPrimaryKey(table);
end;

procedure TMetadataComparer.DetailDropTrigger;
var
  trigger: TzmdTrigger;
begin
  for trigger in metaDetail.Triggers do
    TmpStatements.DropTrigger(trigger);
end;

procedure TMetadataComparer.DetailDropPackages;
var
  Package: TzmdPackage;
begin
  for package in metaDetail.Packages do
    TmpStatements.DropPackage(package)
end;

procedure TMetadataComparer.DetailDropProcs;
var
  proc: TzmdProcedure;
begin
  for proc in metaDetail.Procedures do
    if proc.Package.IsEmpty then
      TmpStatements.DropProcedure(proc);
end;

procedure TMetadataComparer.DetailDropViews;
var
  view: TzmdView;
begin
  for view in metaDetail.Views do
    TmpStatements.DropView(view);
end;

procedure TMetadataComparer.DetailDropFuncs;
var
  func: TzmdFunction;
begin
  for func in metaDetail.Functions do
    if func.Package.IsEmpty then
    begin
      if not func.RequiredByTable then
        TmpStatements.DropFunction(func)
      else
        TmpStatements.AddMessage('-- ' + func.name);
    end;
end;

procedure TMetadataComparer.DropPackages;
var
  item: TzCollectionItem;
begin
  for item in metaDetail.Packages.Join(metaMaster.Packages, joComplement) do
    TmpStatements.DropPackage(item as TzmdPackage);
end;

procedure TMetadataComparer.MasterCreateConstraints;
var
  table: TzmdTable;
  fk: TzmdForeignKey;
  unique: TzmdUniqueConstraint;
begin
  // PK
  TmpStatements.AddSeparator;
  TmpStatements.Header('Create PK');
  for table in metaMaster.Tables do
    if not table.PrimaryKeyName.IsEmpty then
      TmpStatements.CreatePrimaryKey(table);

  // UNIQUE
  TmpStatements.AddSeparator;
  TmpStatements.Header('Create Unique');
  for table in metaMaster.Tables do
    for unique in table.UniqueConstraints do
      TmpStatements.CreateTableUnique(unique);

  // FK
  TmpStatements.AddSeparator;
  TmpStatements.Header('Create FK');
  for table in metaMaster.Tables do
    for fk in table.ForeignKeys do
      TmpStatements.CreateForeignKey(fk);
end;

procedure TMetadataComparer.MasterCreatePackages;
var
  Package: TzmdPackage;
begin
  for package in metaMaster.Packages do
  begin
    TmpStatements.CreatePackage(package);
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.MasterFuncsInterface;
var
  func: TzmdFunction;
begin
  for func in metaMaster.Functions do
    if func.Package.IsEmpty then
    begin
      TmpStatements.CreateFunction(func, False);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.MasterFuncsImplementation;
var
  func: TzmdFunction;
begin
  for func in metaMaster.Functions do
    if func.Package.IsEmpty then
    begin
      TmpStatements.CreateFunction(func, true);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.MasterProcsInterface;
var
  proc: TzmdProcedure;
begin
  for proc in metaMaster.Procedures do
    if proc.Package.IsEmpty then
    begin
      TmpStatements.CreateProcedure(proc, False);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.MasterProcsImplementation;
var
  proc: TzmdProcedure;
begin
  for proc in metaMaster.Procedures do
    if proc.Package.IsEmpty then
    begin
      TmpStatements.CreateProcedure(proc, true);
      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.MasterCreateTriggers;
var
  trigger: TzmdTrigger;
begin
  for trigger in metaMaster.Triggers do
  begin
    TmpStatements.CreateTrigger(trigger);
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.MasterCreateViews;
var
  maxCreationOrder, idx: Integer;
  view: TzmdView;
begin
  maxCreationOrder := 0;

  for view in metaMaster.Views do
    if view.CreationOrder > maxCreationOrder then
      maxCreationOrder := view.CreationOrder;

  for idx := 0 to maxCreationOrder do
    for view in metaMaster.Views do
      if view.CreationOrder = idx then
      begin
        TmpStatements.CreateView(view);
        TmpStatements.AddSeparator;
      end;
end;

end.
