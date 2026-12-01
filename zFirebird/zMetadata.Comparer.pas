// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit zMetadata.Comparer;

// Confronto fra due modelli dei metadati e script che porta il DETTAGLIO a
// essere uguale al MASTER. Non legge il database: lavora sui due modelli già
// caricati (zFb.Session.LoadMetadata, più EnsureAllSources per i testi), e
// chiede al chiamante solo se una tabella del dettaglio è vuota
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
//    stessa, quindi le riscriveva tutte). Alter porta da sé SET TERM attorno
//    ai corpi: quei blocchi non si chiudono in un SET TERM del confronto;
//  - i commenti di viste, procedure, funzioni e trigger presenti nei due
//    database li scrive Alter quando quel blocco è acceso, e AlterComments
//    non li ripete.
//
// Dal 2026-11-26 (fase 3 del compare completo di zFbExpert, lavoro
// OUT\20261125-archivio-script-dml\zFbExpert-compare) il blocco
// "ALTER - Tables.Positions" rimette le colonne nell'ordine del master.
// Prima i campi aggiunti finivano in fondo e i campi spostati nel master non
// si notavano. Come IBExpert ("Updating column positions"), per ogni tabella
// fuori ordine si riscrive la posizione di tutti i campi del master, da 1 a
// N: cosi' l'esito non dipende dai campi in piu' del dettaglio, che il blocco
// DROP - Tables.Fields toglie solo dopo, o non toglie se e' spento.
//
// Dal 2026-11-26 (fase 4) le eccezioni: "CREATE - Exceptions" prima delle
// funzioni e delle procedure, che non si compilano se un'EXCEPTION che usano
// non esiste; "ALTER - Exceptions" per il messaggio cambiato (ALTER EXCEPTION
// tiene il numero); "DROP - Exceptions" spento di predefinito. Le istruzioni
// sono quelle di TzmdAlter.StoredException. Le eccezioni nel modello ci sono
// solo se il package META dei due database e' alla 3.0.0: lo dice il
// chiamante con ExceptionsAvailable, e se e' falso i blocchi scrivono un
// avviso invece delle istruzioni (altrimenti E risulterebbe da creare e lo
// script si fermerebbe su "eccezione gia' esistente").
//
// Dal 2026-11-26 (fase 6) le dipendenze. Firebird rifiuta di modificare o
// eliminare un oggetto usato da un altro quando cambia quello che l'altro
// usa: la colonna di una tabella, le colonne di una vista, i parametri di una
// procedura o di una funzione, l'intestazione di un package, un indice. Come
// IBExpert, lo script lavora per tempi:
//  0 "DEPENDENCIES - Deactivation": gli oggetti del dettaglio che dipendono
//    da uno di quelli (RDB$DEPENDENCIES, letto con META.DEPENDENCIES nel
//    modello del dettaglio) si svuotano con la loro interfaccia di oggi:
//    procedure con EXIT o SUSPEND, funzioni con RETURN NULL, trigger con
//    EXIT, viste con SELECT CAST(NULL ...) FROM RDB$DATABASE, corpo dei
//    package eliminato;
//  1 CREATE di sequenze, domini, eccezioni, interfacce di funzioni, tabelle,
//    campi, vincoli, indici, interfacce di procedure;
//  2 ALTER di domini, eccezioni, interfacce cambiate di funzioni e procedure
//    (corpo vuoto: i corpi che le chiamano si compilano dopo in qualunque
//    ordine), tabelle, campi, posizioni, vincoli, indici;
//  3 corpi: funzioni e procedure nuove e modificate, viste, trigger, package;
//  4 DROP;
//  5 "DEPENDENCIES - Restore": gli oggetti svuotati nel tempo 0, rimessi
//    dallo stesso elenco (DeactivatedObjects), non da un secondo calcolo,
//    con la versione del master (o quella di oggi del dettaglio, se il loro
//    blocco ALTER e' spento o se nel master non ci sono e non si eliminano);
//  6 commenti.
// Gli oggetti svuotati non passano dai blocchi ALTER normali: li rimette il
// tempo 5. Senza le dipendenze (META del dettaglio piu' vecchio della 3.1.0,
// DependenciesAvailable falso) il blocco 0 scrive un avviso e non svuota
// niente. I campi calcolati e le intestazioni di package che dipendono da un
// oggetto che cambia non si possono svuotare: il blocco 0 li segnala con un
// commento (i campi calcolati sono la fase 5).

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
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
    FExceptionsAvailable: Boolean;
    FExceptionsWarned: Boolean;
    // ZC 26.11.2026: dipendenze (fase 6)
    FDependenciesAvailable: Boolean;
    FDependenciesWarned: Boolean;
    // chiavi degli oggetti del dettaglio che cambiano in modo da toccare chi li usa
    FChanging: TStringList;
    // chiavi degli oggetti del dettaglio svuotati nel tempo 0 (V: T: P: U: K:)
    FDeactivated: TStringList;
    // oggetti che dipendono da uno che cambia ma non si possono svuotare
    FNotDeactivated: TStringList;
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
    procedure CreateExceptions;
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
    procedure AlterExceptions;
    procedure AlterFunctions;
    procedure AlterTables;
    procedure AlterTableFields;
    procedure AlterTableFieldsNotNull;
    procedure AlterTablePositions;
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
    procedure DropExceptions;
    // vero = eccezioni non lette su un lato: scrive l'avviso una volta sola
    function ExceptionsSkipped: Boolean;
    procedure DropSequences;
    procedure DropDomains;
    procedure DropPackages;
    // dipendenze (ZC 26.11.2026)
    procedure CollectChanging;
    procedure CollectDeactivated;
    function DependencyTouchesChanging(Dependency: TzmdObjectDependency): Boolean;
    function IsDeactivated(const Prefix, Name: string): Boolean;
    function DependenciesSkipped: Boolean;
    procedure DeactivateDependencies;
    procedure AlterFunctionsInterface;
    procedure AlterProcsInterface;
    procedure RestoreDependencies;
    function RestoreText(const Key: string): string;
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

    // Posizioni delle colonne (blocco "ALTER - Tables.Positions").
    //
    // Ordine che la tabella del dettaglio avra' dopo i blocchi CREATE: i suoi
    // campi, poi quelli del master che le mancano, che CreateTableFields
    // aggiunge in fondo (AddFields falso = quel blocco e' spento e non li
    // aggiunge). Detail nil = tabella nuova, creata da CreateTables: i campi
    // normali nell'ordine del master, poi quelli calcolati, che
    // TScriptGenerator.CreateTable aggiunge dopo la tabella.
    class procedure SimulatedFieldOrder(Master, Detail: TzmdTable; AddFields: Boolean; Order: TStrings); static;
    // Righe ALTER TABLE ... ALTER COLUMN ... POSITION n per i campi del master
    // che ci saranno, da 1 a N nell'ordine del master, se nell'ordine
    // simulato non sono gia' in quell'ordine; falso e nessuna riga se lo sono.
    class function TablePositionLines(Master, Detail: TzmdTable; AddFields: Boolean; Lines: TStrings): Boolean; static;
    // nomi di sistema o dei plugin di Firebird (PLG$PROFILER, RDB$...): non
    // si confrontano, come fa FILTER_OK di META
    class function IsSystemName(const Name: string): Boolean; static;

    // ZC 26.11.2026: versioni vuote degli oggetti da disattivare, con
    // l'interfaccia che hanno oggi (fase 6). Terminate da ^, per un blocco
    // dentro SET TERM.
    class function EmptyViewText(View: TzmdView): string; static;
    class function EmptyTriggerText(Trigger: TzmdTrigger): string; static;
    class function EmptyProcedureText(Proc: TzmdProcedure): string; static;
    class function EmptyFunctionText(Func: TzmdFunction): string; static;
    // vero se l'interfaccia (parametri, valori restituiti) e' diversa
    class function ProcedureInterfaceChanged(Master, Detail: TzmdProcedure): Boolean; static;
    class function FunctionInterfaceChanged(Master, Detail: TzmdFunction): Boolean; static;

  public
    property CompareParams: TCompareParams read FCompareParams write FCompareParams;
    property Statements: TStatements read FStatements;
    property Script: TStrings read FScript write SetScript;
    // registro del confronto, al posto di SmartInspect: vuoto = niente
    property OnLog: TMetadataComparerLogEvent read FOnLog write FOnLog;
    // vero = le eccezioni sono state lette in tutti e due i modelli (package
    // META alla 3.0.0 su tutti e due i database, TzFbSession.
    // ExceptionsAndRolesAvailable); falso, il predefinito = i blocchi delle
    // eccezioni scrivono solo un avviso
    property ExceptionsAvailable: Boolean read FExceptionsAvailable write FExceptionsAvailable;
    // ZC 26.11.2026: vero = le dipendenze del dettaglio sono state lette
    // (Dependencies del modello del dettaglio, META 3.1.0, TzFbSession.
    // EnsureDependencies); falso, il predefinito = niente disattivazione, il
    // blocco scrive un avviso
    property DependenciesAvailable: Boolean read FDependenciesAvailable write FDependenciesAvailable;
    // Oggetti svuotati dall'ultimo Compare, una chiave per oggetto: V:vista,
    // T:trigger, P:procedura, U:funzione, K:package (corpo eliminato)
    property DeactivatedObjects: TStringList read FDeactivated;
    // Oggetti che dipendono da uno che cambia e che non si possono svuotare
    // (C:tabella.campo calcolato, H:intestazione di package, X:indice su espressione)
    property NotDeactivatedObjects: TStringList read FNotDeactivated;
  end;

implementation

uses
  zCollection,
  System.Math,
  System.StrUtils,
  zFb.SqlNames,
  zMetadata.ScriptGenerator,
  zMetadata.Alter;

constructor TMetadataComparer.Create;
begin
  inherited;
  metaMaster := nil;
  metaDetail := nil;
  TableEmptyCallback := nil;
  FExceptionsAvailable := False;
  FDependenciesAvailable := False;
  FChanging := TStringList.Create;
  FChanging.Sorted := True;
  FChanging.Duplicates := dupIgnore;
  FChanging.CaseSensitive := True;
  FDeactivated := TStringList.Create;
  FDeactivated.Sorted := True;
  FDeactivated.Duplicates := dupIgnore;
  FDeactivated.CaseSensitive := True;
  FNotDeactivated := TStringList.Create;
  FNotDeactivated.Sorted := True;
  FNotDeactivated.Duplicates := dupIgnore;
  FNotDeactivated.CaseSensitive := True;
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
  FreeAndNil(FChanging);
  FreeAndNil(FDeactivated);
  FreeAndNil(FNotDeactivated);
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
  FExceptionsWarned := False;
  FDependenciesWarned := False;
  FChanging.Clear;
  FDeactivated.Clear;
  FNotDeactivated.Clear;

  // ZC 26.11.2026: oggetti che cambiano e oggetti da svuotare, calcolati una
  // volta sola: la disattivazione e il ripristino leggono lo stesso elenco
  if CompareParams.Alter.Dependencies and FDependenciesAvailable then
  begin
    CollectChanging;
    CollectDeactivated;
  end;

  // ZC 26.11.2026: tempo 0, disattivazione delle dipendenze
  doProc(DeactivateDependencies, 'DEPENDENCIES - Deactivation', CompareParams.Alter.Dependencies, true);
  //
  // tempo 1: CREATE delle strutture e delle interfacce
  doProc(CreateSequences, 'CREATE - Sequences', CompareParams.Add.Sequences);
  doProc(CreateDomains, 'CREATE - Domains', CompareParams.Add.Domains);
  // ZC 26.11.2026: prima di funzioni e procedure, che le usano
  doProc(CreateExceptions, 'CREATE - Exceptions', CompareParams.Add.Exceptions);
  doProc(CreateFunctionsIntf, 'CREATE - Functions (interface)', CompareParams.Add.Functions, true);
  doProc(CreateTables, 'CREATE - Tables', CompareParams.Add.Tables);
  doProc(CreateTableFields, 'CREATE - Tables.Fields', CompareParams.Add.TableFields);
  doProc(CreateTableConstraints, 'CREATE - Tables.Constraints', CompareParams.Add.TableConstraints);
  doProc(CreateTableIndexes, 'CREATE - Tables.Indexes', CompareParams.Add.TableIndexes);
  doProc(CreateProcsIntf, 'CREATE - Procs (interface)', CompareParams.Add.Procs, true);
  //
  // tempo 2: ALTER delle strutture e delle interfacce. I blocchi fatti con
  // zMetadata.Alter non hanno il SET TERM del confronto: Alter lo mette da
  // sé attorno ai corpi
  doProc(AlterDomains, 'ALTER - Domains', CompareParams.Alter.Domains);
  // ZC 26.11.2026
  doProc(AlterExceptions, 'ALTER - Exceptions', CompareParams.Alter.Exceptions);
  // ZC 26.11.2026: interfacce cambiate con il corpo vuoto, prima dei corpi
  doProc(AlterFunctionsInterface, 'ALTER - Functions (interface)', CompareParams.Alter.Functions, true);
  doProc(AlterProcsInterface, 'ALTER - Procs (interface)', CompareParams.Alter.Procs, true);
  doProc(AlterTables, 'ALTER - Tables', CompareParams.Alter.Tables);
  doProc(AlterTableFields, 'ALTER - Tables.Fields', CompareParams.Alter.TableFields);
  // ZC 26.11.2026: dopo tutti gli ADD e le modifiche dei campi, prima di
  // vincoli e indici, come la sezione "Updating column positions" di IBExpert
  doProc(AlterTablePositions, 'ALTER - Tables.Positions', CompareParams.Alter.TablePositions);
  doProc(AlterTableConstraints, 'ALTER - Table.Constraints', CompareParams.Alter.TableConstraints);
  doProc(AlterTableFK, 'ALTER - Table.FK', CompareParams.Alter.TableFK);
  doProc(AlterTableIndexes, 'ALTER - Tables.Indexes', CompareParams.Alter.TableIndexes);
  //
  // ZC 26.11.2026: tempo 3, i corpi, dopo tutte le strutture e le
  // interfacce (prima i corpi nuovi di funzioni e procedure stavano fra le
  // tabelle, e quelli modificati prima dei campi nuovi che potevano usare)
  doProc(CreateFunctionsImpl, 'CREATE - Functions (implementation)', CompareParams.Add.Functions, true);
  doProc(AlterFunctions, 'ALTER - Functions', CompareParams.Alter.Functions);
  doProc(CreateProcsImpl, 'CREATE - Procs (implementation)', CompareParams.Add.Procs, true);
  doProc(AlterProcs, 'ALTER - Procs', CompareParams.Alter.Procs);
  doProc(CreateViews, 'CREATE - Views', CompareParams.Add.Views, true);
  doProc(AlterViews, 'ALTER - Views', CompareParams.Alter.Views);
  doProc(CreateTriggers, 'CREATE - Triggers', CompareParams.Add.Triggers, true);
  doProc(AlterTriggers, 'ALTER - Triggers', CompareParams.Alter.Triggers);
  doProc(CreatePackages, 'CREATE - Packages', CompareParams.Add.Packages, true);
  doProc(AlterPackages, 'ALTER - Packages', CompareParams.Alter.Package);
  //
  // tempo 4: DROP
  doProc(DropTriggers, 'DROP - Triggers', CompareParams.Drop.Triggers);
  doProc(DropViews, 'DROP - Views', CompareParams.Drop.Views);
  doProc(DropProcs, 'DROP - Procs', CompareParams.Drop.Procs);
  doProc(DropTableIndexes, 'DROP - Tables.Indexes', CompareParams.Drop.TableIndexes);
  doProc(DropTableConstraints, 'DROP - Tables.Constraints', CompareParams.Drop.TableConstraints);
  doProc(DropTableFields, 'DROP - Tables.Fields', CompareParams.Drop.TableFields);
  doProc(DropTables, 'DROP - Tables', CompareParams.Drop.Tables);
  doProc(DropFunctions, 'DROP - Functions', CompareParams.Drop.Functions);
  // ZC 26.11.2026: dopo procedure e funzioni, che potevano usarle
  doProc(DropExceptions, 'DROP - Exceptions', CompareParams.Drop.Exceptions);
  doProc(DropDomains, 'DROP - Domains', CompareParams.Drop.Domains);
  doProc(DropSequences, 'DROP - Sequences', CompareParams.Drop.Sequences);
  doProc(DropPackages, 'DROP - Packages', CompareParams.Drop.Packages, true);
  //
  // ZC 26.11.2026: tempo 5, ripristino degli oggetti svuotati nel tempo 0
  doProc(RestoreDependencies, 'DEPENDENCIES - Restore', CompareParams.Alter.Dependencies);
  //
  // ZC 26.11.2026: tempo 6, i commenti, che prima stavano prima dei DROP:
  // gli oggetti svuotati hanno il commento dal ripristino
  doProc(AlterComments, 'Comments', CompareParams.Alter.Comments);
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
    // ZC 26.11.2026: le funzioni svuotate le rimette il ripristino
    if TzmdFunction(item).Package.IsEmpty and not IsDeactivated('U:', item.Name) then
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
    // ZC 26.11.2026: le procedure svuotate le rimette il ripristino
    if TzmdProcedure(item).Package.IsEmpty and not IsDeactivated('P:', item.Name) then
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

class procedure TMetadataComparer.SimulatedFieldOrder(Master, Detail: TzmdTable; AddFields: Boolean; Order: TStrings);
var
  Index: Integer;
begin
  Order.Clear;

  if Assigned(Detail) then
  begin
    for Index := 0 to Detail.Fields.Count - 1 do
      Order.Add(Detail.Fields[Index].Name);

    if AddFields then
      for Index := 0 to Master.Fields.Count - 1 do
        if Order.IndexOf(Master.Fields[Index].Name) < 0 then
          Order.Add(Master.Fields[Index].Name);
  end
  else
  begin
    for Index := 0 to Master.Fields.Count - 1 do
      if not Master.Fields[Index].Calculated then
        Order.Add(Master.Fields[Index].Name);

    for Index := 0 to Master.Fields.Count - 1 do
      if Master.Fields[Index].Calculated then
        Order.Add(Master.Fields[Index].Name);
  end;
end;

class function TMetadataComparer.TablePositionLines(Master, Detail: TzmdTable; AddFields: Boolean; Lines: TStrings): Boolean;
var
  Order, Expected: TStringList;
  Index, Position: Integer;
  Prefix: string;
begin
  Result := False;

  Order := TStringList.Create;
  Expected := TStringList.Create;
  try
    // i nomi fra virgolette distinguono maiuscole e minuscole
    Order.CaseSensitive := True;
    Expected.CaseSensitive := True;

    SimulatedFieldOrder(Master, Detail, AddFields, Order);

    // campi del master che ci saranno, nell'ordine del master
    for Index := 0 to Master.Fields.Count - 1 do
      if Order.IndexOf(Master.Fields[Index].Name) >= 0 then
        Expected.Add(Master.Fields[Index].Name);

    // gli stessi campi nell'ordine simulato: i campi in piu' del dettaglio
    // non contano, finiscono in coda
    Position := 0;
    for Index := 0 to Order.Count - 1 do
      if Expected.IndexOf(Order[Index]) >= 0 then
      begin
        if Order[Index] <> Expected[Position] then
        begin
          Result := True;
          Break;
        end;

        Inc(Position);
      end;

    if not Result then
      Exit;

    Prefix := 'ALTER TABLE ' + TzFbSqlNames.Quote(Master.Name) + ' ALTER COLUMN ';

    for Index := 0 to Expected.Count - 1 do
      Lines.Add(Prefix + TzFbSqlNames.Quote(Expected[Index]) + ' POSITION ' + IntToStr(Index + 1) + ';');
  finally
    FreeAndNil(Order);
    FreeAndNil(Expected);
  end;
end;

procedure TMetadataComparer.AlterTablePositions;
var
  item: TzCollectionItem;
  tblMaster: TzmdTable;
  Lines: TStringList;

  procedure AddPositions(Master, Detail: TzmdTable; AddFields: Boolean);
  begin
    Lines.Clear;

    if not TablePositionLines(Master, Detail, AddFields, Lines) then
      Exit;

    TmpStatements.AddText(okTable, Master.Name, skAlter, Lines.Text);
    TmpStatements.AddSeparator;
  end;

begin
  Lines := TStringList.Create;
  try
    // tabelle presenti nei due database
    for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
    begin
      tblMaster := TzmdTable(item);
      AddPositions(tblMaster, metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.Name)], CompareParams.Add.TableFields);
    end;

    // tabelle nuove: fuori ordine solo se hanno campi calcolati in mezzo
    if CompareParams.Add.Tables then
      for item in metaMaster.Tables.Join(metaDetail.Tables, joComplement) do
        AddPositions(TzmdTable(item), nil, True);
  finally
    FreeAndNil(Lines);
  end;
end;

class function TMetadataComparer.IsSystemName(const Name: string): Boolean;
begin
  Result := Pos('$', Name) > 0;
end;

function TMetadataComparer.ExceptionsSkipped: Boolean;
begin
  Result := not FExceptionsAvailable;

  if not Result or FExceptionsWarned then
    Exit;

  FExceptionsWarned := True;
  Log('Eccezioni non confrontate: package META piu'' vecchio della 3.0.0 su uno dei due database');
  TmpStatements.AddMessage('-- Eccezioni non confrontate: il package META di uno dei due database e'' piu'' vecchio della 3.0.0.');
  TmpStatements.AddMessage('-- Aggiornare META e rifare il confronto, se le eccezioni del master vanno portate nel dettaglio.');
end;

procedure TMetadataComparer.CreateExceptions;
var
  item: TzCollectionItem;
  Text: string;
begin
  if ExceptionsSkipped then
    Exit;

  for item in metaMaster.Exceptions.Join(metaDetail.Exceptions, joComplement) do
  begin
    if IsSystemName(item.Name) then
      Continue;

    Text := TzmdAlter.StoredException(nil, TzmdException(item));
    TmpStatements.AddText(okException, item.Name, skCreate, Text);
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.AlterExceptions;
var
  item: TzCollectionItem;
  Master: TzmdException;
  Text: string;
begin
  if ExceptionsSkipped then
    Exit;

  for item in metaMaster.Exceptions.Join(metaDetail.Exceptions, joIntersect) do
  begin
    if IsSystemName(item.Name) then
      Continue;

    Master := TzmdException(item);
    Text := TzmdAlter.StoredException(metaDetail.Exceptions[metaDetail.Exceptions.IndexOf(Master.Name)], Master);

    if Trim(Text) = '' then
      Continue;

    TmpStatements.AddText(okException, Master.Name, skAlter, Text);
    TmpStatements.AddSeparator;
  end;
end;

procedure TMetadataComparer.DropExceptions;
var
  item: TzCollectionItem;
begin
  if ExceptionsSkipped then
    Exit;

  for item in metaDetail.Exceptions.Join(metaMaster.Exceptions, joComplement) do
  begin
    if IsSystemName(item.Name) then
      Continue;

    TmpStatements.AddText(okException, item.Name, skDrop, 'DROP EXCEPTION ' + TzFbSqlNames.Quote(item.Name) + ';');
    TmpStatements.AddSeparator;
  end;
end;

// ---------------------------------------------------------------------------
// Dipendenze (ZC 26.11.2026, fase 6 del compare completo)
// ---------------------------------------------------------------------------

const
  // chiavi di FChanging: oggetti del dettaglio che cambiano
  ChangingRelation = 'R:';
  ChangingField = 'F:';
  ChangingProcedure = 'P:';
  ChangingFunction = 'U:';
  ChangingPackage = 'K:';
  ChangingIndex = 'I:';
  ChangingException = 'E:';
  ChangingSequence = 'S:';
  // chiavi di FDeactivated: oggetti del dettaglio svuotati
  DeactivatedView = 'V:';
  DeactivatedTrigger = 'T:';
  DeactivatedProcedure = 'P:';
  DeactivatedFunction = 'U:';
  DeactivatedPackage = 'K:';
  // ordine della disattivazione, come IBExpert: package, trigger, procedure,
  // funzioni, viste
  DeactivationOrder: array [0 .. 4] of string = (DeactivatedPackage, DeactivatedTrigger, DeactivatedProcedure, DeactivatedFunction, DeactivatedView);
  // ordine del ripristino dopo le viste
  RestoreOrder: array [0 .. 3] of string = (DeactivatedFunction, DeactivatedProcedure, DeactivatedTrigger, DeactivatedPackage);

function WrapSetTerm(const Text: string): string;
begin
  Result := 'SET TERM ^ ;' + sLineBreak + sLineBreak + TrimRight(Text) + sLineBreak + sLineBreak + 'SET TERM ; ^' + sLineBreak;
end;

class function TMetadataComparer.ProcedureInterfaceChanged(Master, Detail: TzmdProcedure): Boolean;
begin
  Result := TScriptGenerator.CreateProcIntf(Master, True) <> TScriptGenerator.CreateProcIntf(Detail, True);
end;

class function TMetadataComparer.FunctionInterfaceChanged(Master, Detail: TzmdFunction): Boolean;
begin
  Result := TScriptGenerator.CreateFunctionIntf(Master, True) <> TScriptGenerator.CreateFunctionIntf(Detail, True);
end;

class function TMetadataComparer.EmptyTriggerText(Trigger: TzmdTrigger): string;
begin
  // ALTER senza ACTIVE e POSITION: il trigger resta com'e', solo vuoto
  Result := 'ALTER TRIGGER ' + TzFbSqlNames.Quote(Trigger.Name) + sLineBreak + 'AS' + sLineBreak + 'BEGIN' + sLineBreak + '  EXIT;' + sLineBreak + 'END' + sLineBreak +
    '^' + sLineBreak;
end;

class function TMetadataComparer.EmptyProcedureText(Proc: TzmdProcedure): string;
begin
  // la stessa interfaccia vuota di TStatements.CreateProcedure
  Result := TScriptGenerator.CreateProcIntf(Proc, not Proc.HasTypeOfColumnParams);
end;

class function TMetadataComparer.EmptyFunctionText(Func: TzmdFunction): string;
begin
  // la stessa interfaccia vuota di TStatements.CreateFunction
  Result := TScriptGenerator.CreateFunctionIntf(Func, False);
end;

class function TMetadataComparer.EmptyViewText(View: TzmdView): string;
var
  Lines: TStringList;
  Index: Integer;
  Separator, FieldType: string;
begin
  // stesse colonne, con i tipi di oggi, e nessuna tabella: la vista non
  // dipende piu' da niente e chi la usa trova le colonne che si aspetta
  Lines := TStringList.Create;
  try
    Lines.Add('ALTER VIEW ' + TzFbSqlNames.Quote(View.Name) + ' (');

    for Index := 0 to View.Fields.Count - 1 do
    begin
      Separator := ',';
      if Index = View.Fields.Count - 1 then
        Separator := ')';

      Lines.Add('    ' + TzFbSqlNames.Quote(View.Fields[Index].Name) + Separator);
    end;

    Lines.Add('AS');
    Lines.Add('SELECT');

    for Index := 0 to View.Fields.Count - 1 do
    begin
      FieldType := View.Fields[Index].FbDataType;

      if FieldType = '' then
        if (View.Fields[Index].Domain <> '') and not IsSystemName(View.Fields[Index].Domain) then
          FieldType := TzFbSqlNames.Quote(View.Fields[Index].Domain)
        else
          FieldType := 'VARCHAR(1)';

      Separator := ',';
      if Index = View.Fields.Count - 1 then
        Separator := '';

      Lines.Add('    CAST(NULL AS ' + FieldType + ')' + Separator);
    end;

    Lines.Add('FROM RDB$DATABASE');
    Lines.Add('^');

    Result := Lines.Text;
  finally
    FreeAndNil(Lines);
  end;
end;

function TMetadataComparer.IsDeactivated(const Prefix, Name: string): Boolean;
begin
  Result := FDeactivated.IndexOf(Prefix + Name) >= 0;
end;

procedure TMetadataComparer.CollectChanging;
var
  item, subItem: TzCollectionItem;
  tblMaster, tblDetail: TzmdTable;
  fldMaster, fldDetail: TzmdTableField;
  idxMaster, idxDetail: TzmdTableIndex;
  procMaster: TzmdProcedure;
  funcMaster: TzmdFunction;
  pkgMaster: TzmdPackage;
  viewMaster: TzmdView;
begin
  // tabelle eliminate: tutto quello che le usa
  if CompareParams.Drop.Tables then
    for item in metaDetail.Tables.Join(metaMaster.Tables, joComplement) do
      FChanging.Add(ChangingRelation + item.Name);

  for item in metaMaster.Tables.Join(metaDetail.Tables, joIntersect) do
  begin
    tblMaster := TzmdTable(item);
    tblDetail := metaDetail.Tables[metaDetail.Tables.IndexOf(tblMaster.Name)];

    // campi eliminati
    if CompareParams.Drop.TableFields then
      for subItem in tblDetail.Fields.Join(tblMaster.Fields, joComplement) do
        FChanging.Add(ChangingField + tblMaster.Name + #9 + subItem.Name);

    // campi con il tipo cambiato: la stessa condizione di AlterTableFields
    if CompareParams.Alter.TableFields then
      for subItem in tblMaster.Fields.Join(tblDetail.Fields, joIntersect) do
      begin
        fldMaster := TzmdTableField(subItem);
        fldDetail := tblDetail.Fields[tblDetail.Fields.IndexOf(fldMaster.Name)];

        if not fldMaster.Calculated then
          if (fldMaster.HasDomain and (fldMaster.Domain <> fldDetail.Domain)) or (fldMaster.FbDataType <> fldDetail.FbDataType) or
            (fldMaster.Identity <> fldDetail.Identity) then
            FChanging.Add(ChangingField + tblMaster.Name + #9 + fldMaster.Name);
      end;

    // indici eliminati o ricreati: un PLAN che li nomina li usa
    if CompareParams.Drop.TableIndexes then
      for subItem in tblDetail.Indexes.Join(tblMaster.Indexes, joComplement) do
        FChanging.Add(ChangingIndex + subItem.Name);

    if CompareParams.Alter.TableIndexes then
      for subItem in tblMaster.Indexes.Join(tblDetail.Indexes, joIntersect) do
      begin
        idxMaster := TzmdTableIndex(subItem);
        idxDetail := tblDetail.Indexes[tblDetail.Indexes.IndexOf(idxMaster.Name)];

        if (idxMaster.Unique <> idxDetail.Unique) or (idxMaster.Inactive <> idxDetail.Inactive) or (idxMaster.Descending <> idxDetail.Descending) or
          (idxMaster.IndexExpression <> idxDetail.IndexExpression) or (idxMaster.IndexFieldNames.ItemNames <> idxDetail.IndexFieldNames.ItemNames) then
          FChanging.Add(ChangingIndex + idxMaster.Name);
      end;
  end;

  // viste modificate o eliminate
  if CompareParams.Alter.Views then
    for item in metaMaster.Views.Join(metaDetail.Views, joIntersect) do
    begin
      viewMaster := TzmdView(item);
      if TScriptGenerator.CreateView(viewMaster) <> TScriptGenerator.CreateView(metaDetail.Views[metaDetail.Views.IndexOf(viewMaster.Name)]) then
        FChanging.Add(ChangingRelation + viewMaster.Name);
    end;

  if CompareParams.Drop.Views then
    for item in metaDetail.Views.Join(metaMaster.Views, joComplement) do
      FChanging.Add(ChangingRelation + item.Name);

  // procedure e funzioni con l'interfaccia cambiata o eliminate (quelle dei
  // package cambiano con l'intestazione del package)
  if CompareParams.Alter.Procs then
    for item in metaMaster.Procedures.Join(metaDetail.Procedures, joIntersect) do
    begin
      procMaster := TzmdProcedure(item);
      if procMaster.Package.IsEmpty then
        if ProcedureInterfaceChanged(procMaster, metaDetail.Procedures[metaDetail.Procedures.IndexOf(procMaster.Name)]) then
          FChanging.Add(ChangingProcedure + procMaster.Name);
    end;

  if CompareParams.Drop.Procs then
    for item in metaDetail.Procedures.Join(metaMaster.Procedures, joComplement) do
      if TzmdProcedure(item).Package.IsEmpty then
        FChanging.Add(ChangingProcedure + item.Name);

  if CompareParams.Alter.Functions then
    for item in metaMaster.Functions.Join(metaDetail.Functions, joIntersect) do
    begin
      funcMaster := TzmdFunction(item);
      if funcMaster.Package.IsEmpty then
        if FunctionInterfaceChanged(funcMaster, metaDetail.Functions[metaDetail.Functions.IndexOf(funcMaster.Name)]) then
          FChanging.Add(ChangingFunction + funcMaster.Name);
    end;

  if CompareParams.Drop.Functions then
    for item in metaDetail.Functions.Join(metaMaster.Functions, joComplement) do
      if TzmdFunction(item).Package.IsEmpty then
        FChanging.Add(ChangingFunction + item.Name);

  // package con l'intestazione cambiata o eliminati
  if CompareParams.Alter.Package then
    for item in metaMaster.Packages.Join(metaDetail.Packages, joIntersect) do
    begin
      pkgMaster := TzmdPackage(item);
      if Trim(pkgMaster.Header.Text) <> Trim(metaDetail.Packages[metaDetail.Packages.IndexOf(pkgMaster.Name)].Header.Text) then
        FChanging.Add(ChangingPackage + pkgMaster.Name);
    end;

  if CompareParams.Drop.Packages then
    for item in metaDetail.Packages.Join(metaMaster.Packages, joComplement) do
      FChanging.Add(ChangingPackage + item.Name);

  // eccezioni e sequenze eliminate
  if CompareParams.Drop.Exceptions and FExceptionsAvailable then
    for item in metaDetail.Exceptions.Join(metaMaster.Exceptions, joComplement) do
      if not IsSystemName(item.Name) then
        FChanging.Add(ChangingException + item.Name);

  if CompareParams.Drop.Sequences then
    for item in metaDetail.Generators.Join(metaMaster.Generators, joComplement) do
      FChanging.Add(ChangingSequence + item.Name);
end;

function TMetadataComparer.DependencyTouchesChanging(Dependency: TzmdObjectDependency): Boolean;
begin
  case Dependency.DependedOnType of
    TzmdObjectDependency.dtTable, TzmdObjectDependency.dtView:
      // Firebird registra le viste usate a volte come tabella (0), a volte come vista (1)
      Result := (FChanging.IndexOf(ChangingRelation + Dependency.DependedOnName) >= 0) or
        ((Dependency.FieldName <> '') and (FChanging.IndexOf(ChangingField + Dependency.DependedOnName + #9 + Dependency.FieldName) >= 0));
    TzmdObjectDependency.dtProcedure:
      if Dependency.PackageName <> '' then
        Result := FChanging.IndexOf(ChangingPackage + Dependency.PackageName) >= 0
      else
        Result := FChanging.IndexOf(ChangingProcedure + Dependency.DependedOnName) >= 0;
    TzmdObjectDependency.dtFunction:
      if Dependency.PackageName <> '' then
        Result := FChanging.IndexOf(ChangingPackage + Dependency.PackageName) >= 0
      else
        Result := FChanging.IndexOf(ChangingFunction + Dependency.DependedOnName) >= 0;
    TzmdObjectDependency.dtPackageHeader, TzmdObjectDependency.dtPackageBody:
      Result := FChanging.IndexOf(ChangingPackage + Dependency.DependedOnName) >= 0;
    TzmdObjectDependency.dtIndex:
      Result := FChanging.IndexOf(ChangingIndex + Dependency.DependedOnName) >= 0;
    TzmdObjectDependency.dtException:
      Result := FChanging.IndexOf(ChangingException + Dependency.DependedOnName) >= 0;
    TzmdObjectDependency.dtGenerator:
      Result := FChanging.IndexOf(ChangingSequence + Dependency.DependedOnName) >= 0;
  else
    Result := False;
  end;
end;

procedure TMetadataComparer.CollectDeactivated;
var
  Dependency: TzmdObjectDependency;
  Index: Integer;
begin
  if FChanging.Count = 0 then
    Exit;

  for Dependency in metaDetail.ObjectDependencies do
  begin
    if not DependencyTouchesChanging(Dependency) then
      Continue;

    case Dependency.DependentType of
      TzmdObjectDependency.dtView:
        if metaDetail.Views.IndexOf(Dependency.DependentName) >= 0 then
          FDeactivated.Add(DeactivatedView + Dependency.DependentName);
      TzmdObjectDependency.dtComputedField:
        // le colonne delle viste compaiono come campi calcolati della vista
        if metaDetail.Views.IndexOf(Dependency.DependentName) >= 0 then
          FDeactivated.Add(DeactivatedView + Dependency.DependentName)
        else
          FNotDeactivated.Add('C:' + Dependency.DependentName + '.' + Dependency.DependentFieldName + ' usa ' + Dependency.DependedOnName);
      TzmdObjectDependency.dtTrigger:
        if metaDetail.Triggers.IndexOf(Dependency.DependentName) >= 0 then
          FDeactivated.Add(DeactivatedTrigger + Dependency.DependentName);
      TzmdObjectDependency.dtProcedure:
        begin
          Index := metaDetail.Procedures.IndexOf(Dependency.DependentName);
          if (Index >= 0) and metaDetail.Procedures[Index].Package.IsEmpty then
            FDeactivated.Add(DeactivatedProcedure + Dependency.DependentName);
        end;
      TzmdObjectDependency.dtFunction:
        begin
          Index := metaDetail.Functions.IndexOf(Dependency.DependentName);
          if (Index >= 0) and metaDetail.Functions[Index].Package.IsEmpty then
            FDeactivated.Add(DeactivatedFunction + Dependency.DependentName);
        end;
      TzmdObjectDependency.dtPackageBody:
        begin
          Index := metaDetail.Packages.IndexOf(Dependency.DependentName);
          if (Index >= 0) and (Trim(metaDetail.Packages[Index].Body.Text) <> '') then
            FDeactivated.Add(DeactivatedPackage + Dependency.DependentName);
        end;
      TzmdObjectDependency.dtPackageHeader:
        FNotDeactivated.Add('H:' + Dependency.DependentName + ' usa ' + Dependency.DependedOnName);
      TzmdObjectDependency.dtExpressionIndex:
        FNotDeactivated.Add('X:' + Dependency.DependentName + ' usa ' + Dependency.DependedOnName);
    end;
  end;

  Log(Format('Dipendenze: %d oggetti che cambiano, %d oggetti da svuotare, %d non svuotabili', [FChanging.Count, FDeactivated.Count, FNotDeactivated.Count]));
end;

function TMetadataComparer.DependenciesSkipped: Boolean;
begin
  Result := not FDependenciesAvailable;

  if not Result or FDependenciesWarned then
    Exit;

  FDependenciesWarned := True;
  Log('Dipendenze non lette: package META del dettaglio piu'' vecchio della 3.1.0');
  TmpStatements.AddMessage('-- Dipendenze non disattivate: il package META del dettaglio e'' piu'' vecchio della 3.1.0.');
  TmpStatements.AddMessage('-- Un oggetto usato da altri con interfaccia o colonne cambiate puo'' fermare lo script:');
  TmpStatements.AddMessage('-- aggiornare META sul dettaglio e rifare il confronto.');
end;

procedure TMetadataComparer.DeactivateDependencies;
var
  Prefix, Key, Name: string;
  Index: Integer;
begin
  if DependenciesSkipped then
    Exit;

  // oggetti che non si possono svuotare: lo script potrebbe fermarsi su di loro
  for Index := 0 to FNotDeactivated.Count - 1 do
    TmpStatements.AddMessage('-- Non disattivato (da controllare): ' + Copy(FNotDeactivated[Index], 3, MaxInt));

  for Prefix in DeactivationOrder do
    for Index := 0 to FDeactivated.Count - 1 do
    begin
      Key := FDeactivated[Index];
      if not Key.StartsWith(Prefix) then
        Continue;

      Name := Copy(Key, Length(Prefix) + 1, MaxInt);

      if Prefix = DeactivatedPackage then
        TmpStatements.AddText(okPackage, Name, skAlter, 'DROP PACKAGE BODY ' + TzFbSqlNames.Quote(Name) + sLineBreak + '^' + sLineBreak)
      else
        if Prefix = DeactivatedTrigger then
          TmpStatements.AddText(okTrigger, Name, skAlter, EmptyTriggerText(metaDetail.Triggers[metaDetail.Triggers.IndexOf(Name)]))
        else
          if Prefix = DeactivatedProcedure then
            TmpStatements.AddText(okProcedureIntf, Name, skAlter, EmptyProcedureText(metaDetail.Procedures[metaDetail.Procedures.IndexOf(Name)]))
          else
            if Prefix = DeactivatedFunction then
              TmpStatements.AddText(okFunctionIntf, Name, skAlter, EmptyFunctionText(metaDetail.Functions[metaDetail.Functions.IndexOf(Name)]))
            else
              TmpStatements.AddText(okView, Name, skAlter, EmptyViewText(metaDetail.Views[metaDetail.Views.IndexOf(Name)]));

      TmpStatements.AddSeparator;
    end;
end;

procedure TMetadataComparer.AlterFunctionsInterface;
var
  item: TzCollectionItem;
  funcMaster: TzmdFunction;
begin
  for item in metaMaster.Functions.Join(metaDetail.Functions, joIntersect) do
  begin
    funcMaster := TzmdFunction(item);

    if funcMaster.Package.IsEmpty then
      if FunctionInterfaceChanged(funcMaster, metaDetail.Functions[metaDetail.Functions.IndexOf(funcMaster.Name)]) then
      begin
        TmpStatements.CreateFunction(funcMaster, False);
        TmpStatements.AddSeparator;
      end;
  end;
end;

procedure TMetadataComparer.AlterProcsInterface;
var
  item: TzCollectionItem;
  procMaster: TzmdProcedure;
begin
  for item in metaMaster.Procedures.Join(metaDetail.Procedures, joIntersect) do
  begin
    procMaster := TzmdProcedure(item);

    if procMaster.Package.IsEmpty then
      if ProcedureInterfaceChanged(procMaster, metaDetail.Procedures[metaDetail.Procedures.IndexOf(procMaster.Name)]) then
      begin
        TmpStatements.CreateProcedure(procMaster, False);
        TmpStatements.AddSeparator;
      end;
  end;
end;

function TMetadataComparer.RestoreText(const Key: string): string;
var
  Prefix, Name: string;
  MasterIndex, DetailIndex: Integer;
  AlterOn, DropOn: Boolean;
  Body: string;
  DetailTrigger: TzmdTrigger;

  // vero = si rimette la versione del master; falso con Result vuoto = non
  // si rimette (l'oggetto c'e' solo nel dettaglio e il blocco DROP lo toglie)
  function UseMaster: Boolean;
  begin
    Result := (MasterIndex >= 0) and AlterOn;
  end;

  function Skip: Boolean;
  begin
    Result := (MasterIndex < 0) and DropOn;
  end;

begin
  Result := '';
  Prefix := Copy(Key, 1, 2);
  Name := Copy(Key, 3, MaxInt);

  if Prefix = DeactivatedView then
  begin
    MasterIndex := metaMaster.Views.IndexOf(Name);
    DetailIndex := metaDetail.Views.IndexOf(Name);
    AlterOn := CompareParams.Alter.Views;
    DropOn := CompareParams.Drop.Views;
    if Skip then
      Exit;
    if UseMaster then
      Result := TzmdAlter.View(nil, metaMaster.Views[MasterIndex])
    else
      Result := TzmdAlter.View(nil, metaDetail.Views[DetailIndex]);
  end
  else
    if Prefix = DeactivatedProcedure then
    begin
      MasterIndex := metaMaster.Procedures.IndexOf(Name);
      DetailIndex := metaDetail.Procedures.IndexOf(Name);
      AlterOn := CompareParams.Alter.Procs;
      DropOn := CompareParams.Drop.Procs;
      if Skip then
        Exit;
      if UseMaster then
        Result := TzmdAlter.StoredProcedure(nil, metaMaster.Procedures[MasterIndex])
      else
        Result := TzmdAlter.StoredProcedure(nil, metaDetail.Procedures[DetailIndex]);
    end
    else
      if Prefix = DeactivatedFunction then
      begin
        MasterIndex := metaMaster.Functions.IndexOf(Name);
        DetailIndex := metaDetail.Functions.IndexOf(Name);
        AlterOn := CompareParams.Alter.Functions;
        DropOn := CompareParams.Drop.Functions;
        if Skip then
          Exit;
        if UseMaster then
          Result := TzmdAlter.StoredFunction(nil, metaMaster.Functions[MasterIndex])
        else
          Result := TzmdAlter.StoredFunction(nil, metaDetail.Functions[DetailIndex]);
      end
      else
        if Prefix = DeactivatedTrigger then
        begin
          MasterIndex := metaMaster.Triggers.IndexOf(Name);
          DetailIndex := metaDetail.Triggers.IndexOf(Name);
          AlterOn := CompareParams.Alter.Triggers;
          DropOn := CompareParams.Drop.Triggers;
          if Skip then
            Exit;

          DetailTrigger := metaDetail.Triggers[DetailIndex];

          // trigger del solo dettaglio su una tabella che il blocco DROP toglie
          if (MasterIndex < 0) and not DetailTrigger.IsDbTrigger and CompareParams.Drop.Tables and (metaMaster.Tables.IndexOf(DetailTrigger.TableName) < 0) and
            (metaMaster.Views.IndexOf(DetailTrigger.TableName) < 0) then
            Exit;

          if UseMaster then
            Result := TzmdAlter.Trigger(nil, metaMaster.Triggers[MasterIndex])
          else
            Result := TzmdAlter.Trigger(nil, DetailTrigger);
        end
        else
          if Prefix = DeactivatedPackage then
          begin
            MasterIndex := metaMaster.Packages.IndexOf(Name);
            DetailIndex := metaDetail.Packages.IndexOf(Name);
            AlterOn := CompareParams.Alter.Package;
            DropOn := CompareParams.Drop.Packages;
            if Skip then
              Exit;

            if UseMaster then
              Body := Trim(metaMaster.Packages[MasterIndex].Body.Text)
            else
              Body := Trim(metaDetail.Packages[DetailIndex].Body.Text);

            if Body <> '' then
              Result := WrapSetTerm('RECREATE PACKAGE BODY ' + TzFbSqlNames.Quote(Name) + sLineBreak + 'AS' + sLineBreak + Body + sLineBreak + '^');
          end;
end;

procedure TMetadataComparer.RestoreDependencies;
var
  Views: TStringList;
  Prefix, Key, Name, Text: string;
  Index, Order, MasterIndex: Integer;

  procedure AddRestore(ObjectKind: TObjectKind; const Key, Name: string);
  begin
    try
      Text := RestoreText(Key);
    except
      on E: Exception do
      begin
        // un oggetto che non si sa rimettere non ferma il confronto, ma va
        // visto: e' rimasto vuoto
        Log(Name + ': ' + E.Message);
        TmpStatements.AddMessage('-- ' + Name + ' resta svuotato: ' + E.Message);
        Exit;
      end;
    end;

    if Trim(Text) = '' then
      Exit;

    TmpStatements.AddText(ObjectKind, Name, skAlter, Text);
    TmpStatements.AddSeparator;
  end;

begin
  if FDeactivated.Count = 0 then
    Exit;

  // viste nell'ordine di creazione del master (quelle del solo dettaglio in
  // fondo): una vista rimessa puo' usare le colonne nuove di un'altra
  Views := TStringList.Create;
  try
    Views.Sorted := True;
    Views.Duplicates := dupAccept;

    for Index := 0 to FDeactivated.Count - 1 do
    begin
      Key := FDeactivated[Index];
      if not Key.StartsWith(DeactivatedView) then
        Continue;

      Name := Copy(Key, 3, MaxInt);
      MasterIndex := metaMaster.Views.IndexOf(Name);

      if MasterIndex >= 0 then
        Order := metaMaster.Views[MasterIndex].CreationOrder
      else
        Order := 100000 + metaDetail.Views[metaDetail.Views.IndexOf(Name)].CreationOrder;

      Views.Add(Format('%.8d', [Order]) + #9 + Name);
    end;

    for Index := 0 to Views.Count - 1 do
    begin
      Name := Copy(Views[Index], Pos(#9, Views[Index]) + 1, MaxInt);
      AddRestore(okView, DeactivatedView + Name, Name);
    end;
  finally
    FreeAndNil(Views);
  end;

  // poi funzioni, procedure, trigger e corpi dei package: le interfacce ci
  // sono gia' tutte, l'ordine fra loro non conta
  for Prefix in RestoreOrder do
    for Index := 0 to FDeactivated.Count - 1 do
    begin
      Key := FDeactivated[Index];
      if not Key.StartsWith(Prefix) then
        Continue;

      Name := Copy(Key, 3, MaxInt);

      if Prefix = DeactivatedFunction then
        AddRestore(okFunctionImpl, Key, Name)
      else
        if Prefix = DeactivatedProcedure then
          AddRestore(okProcedureImpl, Key, Name)
        else
          if Prefix = DeactivatedTrigger then
            AddRestore(okTrigger, Key, Name)
          else
            AddRestore(okPackage, Key, Name);
    end;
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
    // già presente non verrebbe modificata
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
  // primo: chiavi esterne non più usate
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

  // terzo: chiavi esterne nuove o cambiate delle tabelle già presenti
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
    // ZC 26.11.2026: i trigger svuotati li rimette il ripristino
    if IsDeactivated('T:', item.Name) then
      Continue;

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
    // ZC 26.11.2026: le viste svuotate le rimette il ripristino
    if IsDeactivated('V:', item.Name) then
      Continue;

    masterView := TzmdView(item);
    AddAlter(okView, metaDetail.Views[metaDetail.Views.IndexOf(masterView.name)], masterView);
  end;
end;

procedure TMetadataComparer.AlterPackages;
var
  item: TzCollectionItem;
  masterPackage, detailPackage: TzmdPackage;
begin
  for item in metaMaster.Packages.Join(metaDetail.Packages, joIntersect) do
  begin
    masterPackage := TzmdPackage(item);

    // ZC 26.11.2026: il corpo di un package svuotato lo rimette il
    // ripristino; qui resta solo l'intestazione, se e' cambiata
    if IsDeactivated('K:', masterPackage.Name) then
    begin
      detailPackage := metaDetail.Packages[metaDetail.Packages.IndexOf(masterPackage.Name)];

      if Trim(detailPackage.Header.Text) <> Trim(masterPackage.Header.Text) then
      begin
        TmpStatements.AddText(okPackage, masterPackage.Name, skAlter, WrapSetTerm('CREATE OR ALTER PACKAGE ' + TzFbSqlNames.Quote(masterPackage.Name) + sLineBreak +
          'AS' + sLineBreak + Trim(masterPackage.Header.Text) + sLineBreak + '^'));
        TmpStatements.AddSeparator;
      end;

      Continue;
    end;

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

  // IntersectHandled: gli oggetti presenti nei due database hanno già il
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
