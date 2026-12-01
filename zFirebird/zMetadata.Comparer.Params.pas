// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit zMetadata.Comparer.Params;

// Parametri del confronto dei metadati (zMetadata.Comparer): quali blocchi
// di istruzioni generare, divisi in create, alter, drop e nei due gruppi che
// riscrivono tutto il dettaglio o tutto il master. Classi pubblicate, così
// si mostrano in un ispettore (TcxRTTIInspector di zFb.CompareFrame).
//
// Dal 2026-11-14 sta in zPack\zFirebird. Select([ddlAlter]) accende anche
// funzioni, procedure, viste, trigger e package, che il confronto ora sa
// modificare con zMetadata.Alter (prima erano spenti: non erano fatti).
//
// Dal 2026-11-26 (fase 3 del compare completo di zFbExpert) Alter ha
// TablePositions: le posizioni delle colonne delle tabelle, riscritte da 1
// a N quando l'ordine del dettaglio non e' quello del master.
//
// Dal 2026-11-26 (fase 4) Add, Alter e Drop hanno Exceptions. Drop.Exceptions
// resta spento anche con Select([ddlDrop]): un'eccezione ancora usata da una
// procedura del dettaglio non si puo' eliminare, e lo script si fermerebbe.
//
// Dal 2026-11-26 (fase 6) Alter ha Dependencies: gli oggetti del dettaglio
// che dipendono da quelli da modificare o eliminare si svuotano in testa allo
// script e si rimettono in fondo, come fa IBExpert. Acceso da Select([ddlAlter]).

interface

uses
  System.SysUtils,
  System.Classes;

type
  TDDLBlock = (ddlCreate, ddlAlter, ddlDrop);
  TDDLBlocks = set of TDDLBlock;

  TCompareParams = class(TPersistent)
  public Type

    TCompareAdd = class(TPersistent)
    private
      FSequences: boolean;
      FDomains: boolean;
      FExceptions: boolean;
      FFunctions: boolean;
      FPackages: boolean;
      FTables: boolean;
      FTableFields: boolean;
      FTableConstraints: boolean;
      FTableIndexes: boolean;
      FProcs: boolean;
      FViews: boolean;
      FTriggers: boolean;
    public
      constructor Create;
      procedure Assign(Source: TPersistent); override;
      procedure Select(const Enabled: boolean);
    published
      property Sequences: boolean read FSequences write FSequences default true;
      property Domains: boolean read FDomains write FDomains default true;
      // ZC 26.11.2026: eccezioni del solo master
      property Exceptions: boolean read FExceptions write FExceptions default true;
      property Tables: boolean read FTables write FTables default true;
      property TableFields: boolean read FTableFields write FTableFields default true;
      property TableConstraints: boolean read FTableConstraints write FTableConstraints default true;
      property TableIndexes: boolean read FTableIndexes write FTableIndexes default true;
      property Functions: boolean read FFunctions write FFunctions default true;
      property Procs: boolean read FProcs write FProcs default true;
      property Views: boolean read FViews write FViews default true;
      property Triggers: boolean read FTriggers write FTriggers default true;
      property Packages: boolean read FPackages write FPackages default true;
    end;

    TCompareAlter = class(TPersistent)
    private
      FDomains: boolean;
      FExceptions: boolean;
      FFunctions: boolean;
      FTables: boolean;
      FTableFields: boolean;
      FTablePositions: boolean;
      FTableConstraints: boolean;
      FTableFK: boolean;
      FTableIndexes: boolean;
      FProcs: boolean;
      FViews: boolean;
      FTriggers: boolean;
      FPackage: boolean;
      FComments: boolean;
      FDependencies: boolean;
    public
      constructor Create;
      procedure Assign(Source: TPersistent); override;
      procedure Select(const Enabled: boolean);
    published
      property Domains: boolean read FDomains write FDomains default true;
      // ZC 26.11.2026: eccezioni con il messaggio cambiato
      property Exceptions: boolean read FExceptions write FExceptions default true;
      property Tables: boolean read FTables write FTables default true;
      property TableFields: boolean read FTableFields write FTableFields default true;
      // ZC 26.11.2026: posizioni delle colonne come nel master
      property TablePositions: boolean read FTablePositions write FTablePositions default true;
      property TableConstraints: boolean read FTableConstraints write FTableConstraints default true;
      property TableFK: boolean read FTableFK write FTableFK default true;
      property TableIndexes: boolean read FTableIndexes write FTableIndexes default true;
      property Functions: boolean read FFunctions write FFunctions default true;
      property Procs: boolean read FProcs write FProcs default true;
      property Views: boolean read FViews write FViews default true;
      property Triggers: boolean read FTriggers write FTriggers default true;
      property Package: boolean read FPackage write FPackage default true;
      property Comments: boolean read FComments write FComments default true;
      // ZC 26.11.2026: disattivazione e ripristino degli oggetti che
      // dipendono da quelli da modificare (richiede META 3.1.0 sul dettaglio)
      property Dependencies: boolean read FDependencies write FDependencies default true;
    end;

    TCompareDrop = class(TPersistent)
    private
      FExceptions: boolean;
      FTriggers: boolean;
      FProcs: boolean;
      FViews: boolean;
      FTableIndexes: boolean;
      FTableConstraints: boolean;
      FTableFields: boolean;
      FTables: boolean;
      FFunctions: boolean;
      FSequences: boolean;
      FDomains: boolean;
      FPackages: boolean;
    public
      constructor Create;
      procedure Assign(Source: TPersistent); override;
      procedure Select(const Enabled: boolean);
    published
      property Sequences: boolean read FSequences write FSequences default true;
      property Domains: boolean read FDomains write FDomains default true;
      property Tables: boolean read FTables write FTables default true;
      property TableFields: boolean read FTableFields write FTableFields default true;
      property TableConstraints: boolean read FTableConstraints write FTableConstraints default true;
      property TableIndexes: boolean read FTableIndexes write FTableIndexes default true;
      property Functions: boolean read FFunctions write FFunctions default true;
      property Procs: boolean read FProcs write FProcs default true;
      property Views: boolean read FViews write FViews default true;
      property Triggers: boolean read FTriggers write FTriggers default true;
      property Packages: boolean read FPackages write FPackages default true;
      // ZC 26.11.2026: eccezioni del solo dettaglio, spento di predefinito
      property Exceptions: boolean read FExceptions write FExceptions default false;
    end;

    TDetail = class(TPersistent)
    private
      FCommentFunc: boolean;
      FCommentProcs: boolean;
      FCommentViews: boolean;
      FDropConstraints: boolean;
      FDropFuncs: boolean;
      FDropPackages: boolean;
      FDropProcs: boolean;
      FDropTrigger: boolean;
      FDropViews: boolean;
    public
      constructor Create;
      procedure Assign(Source: TPersistent); override;
      procedure Select(const Enabled: boolean);
    published
      property CommentViews: boolean read FCommentViews write FCommentViews;
      property CommentProcs: boolean read FCommentProcs write FCommentProcs;
      property CommentFunc: boolean read FCommentFunc write FCommentFunc;

      property DropTrigger: boolean read FDropTrigger write FDropTrigger;
      property DropProcs: boolean read FDropProcs write FDropProcs;
      property DropViews: boolean read FDropViews write FDropViews;
      property DropFuncs: boolean read FDropFuncs write FDropFuncs;
      property DropConstraints: boolean read FDropConstraints write FDropConstraints;
      property DropPackages: boolean read FDropPackages write FDropPackages;
    end;

    TMaster = class(TPersistent)
    private
      FConstraints: boolean;
      FPackages: boolean;
      FFuncsImplementation: boolean;
      FFuncsInterface: boolean;
      FProcsImplementation: boolean;
      FProcsInterface: boolean;
      FTriggers: boolean;
      FViews: boolean;
    public
      constructor Create;
      procedure Assign(Source: TPersistent); override;
      procedure Select(const Enabled: boolean);
    published
      property FuncsInterface: boolean read FFuncsInterface write FFuncsInterface;
      property ProcsInterface: boolean read FProcsInterface write FProcsInterface;
      property Views: boolean read FViews write FViews;
      property FuncsImplementation: boolean read FFuncsImplementation write FFuncsImplementation;
      property ProcsImplementation: boolean read FProcsImplementation write FProcsImplementation;
      property Triggers: boolean read FTriggers write FTriggers;
      property Constraints: boolean read FConstraints write FConstraints;
      property Packages: boolean read FPackages write FPackages;
    end;

  private
    FAdd: TCompareAdd;
    FAlter: TCompareAlter;
    FDrop: TCompareDrop;
    FDetail: TDetail;
    FMaster: TMaster;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;

    procedure Select(SelectionBlocks: TDDLBlocks);
  published
    property Add: TCompareAdd read FAdd write FAdd;
    property Alter: TCompareAlter read FAlter write FAlter;
    property Drop: TCompareDrop read FDrop write FDrop;

    property Detail: TDetail read FDetail write FDetail;
    property Master: TMaster read FMaster write FMaster;
  end;

implementation

constructor TCompareParams.Create;
begin
  inherited;

  FAdd := TCompareAdd.Create;
  FAlter := TCompareAlter.Create;
  FDrop := TCompareDrop.Create;

  FDetail := TDetail.Create;
  FMaster := TMaster.Create;

  Select([ddlCreate]);
end;

destructor TCompareParams.Destroy;
begin
  FreeAndNil(FAdd);
  FreeAndNil(FAlter);
  FreeAndNil(FDrop);
  FreeAndNil(FDetail);
  FreeAndNil(FMaster);
  inherited;
end;

procedure TCompareParams.Assign(Source: TPersistent);
var
  src: TCompareParams;
begin

  if Source is TCompareParams then
  begin
    src := TCompareParams(Source);
    FAdd.Assign(src.Add);
    FAlter.Assign(src.Alter);
    FDrop.Assign(src.Drop);
    FDetail.Assign(src.Detail);
    FMaster.Assign(src.Master);
  end
  else
    inherited;
end;

procedure TCompareParams.Select(SelectionBlocks: TDDLBlocks);
begin
  Add.Select(ddlCreate in SelectionBlocks);
  Alter.Select(ddlAlter in SelectionBlocks);
  Drop.Select(ddlDrop in SelectionBlocks);

  Detail.Select(False);
  Master.Select(False);
end;

constructor TCompareParams.TDetail.Create;
begin
  inherited;
  Select(False);
end;

procedure TCompareParams.TDetail.Select(const Enabled: boolean);
begin
  FCommentFunc := Enabled;
  FCommentProcs := Enabled;
  FCommentViews := Enabled;
  FDropFuncs := Enabled;
  FDropProcs := Enabled;
  FDropTrigger := Enabled;
  FDropViews := Enabled;
  FDropConstraints := Enabled;
  FDropPackages := Enabled;
end;

procedure TCompareParams.TDetail.Assign(Source: TPersistent);
var
  src: TDetail;
begin

  if Source is TDetail then
  begin
    src := TDetail(Source);
    FCommentFunc := src.CommentFunc;
    FCommentProcs := src.FCommentProcs;
    FCommentViews := src.FCommentViews;
    FDropFuncs := src.FDropFuncs;
    FDropProcs := src.FDropProcs;
    FDropTrigger := src.FDropTrigger;
    FDropViews := src.FDropViews;
    FDropConstraints := src.FDropConstraints;
    FDropPackages := src.DropPackages;
  end
  else
    inherited;
end;

// TCompareParams.TMasterParams

constructor TCompareParams.TMaster.Create;
begin
  inherited;
  Select(False);
end;

procedure TCompareParams.TMaster.Assign(Source: TPersistent);
var
  src: TMaster;
begin

  if Source is TMaster then
  begin
    src := TMaster(Source);
    FFuncsInterface := src.FFuncsInterface;
    FFuncsImplementation := src.FFuncsImplementation;
    FProcsInterface := src.FProcsInterface;
    FProcsImplementation := src.FProcsImplementation;
    FTriggers := src.FTriggers;
    FViews := src.FViews;
    FConstraints := src.FConstraints;
    FPackages := src.FPackages;
  end
  else
    inherited;
end;

procedure TCompareParams.TMaster.Select(const Enabled: boolean);
begin
  FFuncsInterface := Enabled;
  FFuncsImplementation := Enabled;
  FProcsInterface := Enabled;
  FProcsImplementation := Enabled;
  FTriggers := Enabled;
  FViews := Enabled;
  FConstraints := Enabled;
  FPackages := Enabled;
end;

// TCompareParams.TCompareAdd

constructor TCompareParams.TCompareAdd.Create;
begin
  inherited;
  Select(False);
end;

procedure TCompareParams.TCompareAdd.Assign(Source: TPersistent);
var
  src: TCompareAdd;
begin

  if Source is TCompareAdd then
  begin
    src := TCompareAdd(Source);
    FSequences := src.Sequences;
    FDomains := src.Domains;
    FExceptions := src.Exceptions;
    FFunctions := src.Functions;
    FTables := src.Tables;
    FTableFields := src.TableFields;
    FTableConstraints := src.TableConstraints;
    FTableIndexes := src.TableIndexes;
    FProcs := src.Procs;
    FViews := src.Views;
    FTriggers := src.Triggers;
    FPackages := src.Packages;
  end
  else
    inherited;
end;

procedure TCompareParams.TCompareAdd.Select(const Enabled: boolean);
begin
  FSequences := Enabled;
  FDomains := Enabled;
  FExceptions := Enabled;
  FFunctions := False; // Enabled;
  FTables := Enabled;
  FTableFields := Enabled;
  FTableConstraints := False; // Enabled;
  FTableIndexes := False; // Enabled;
  FProcs := False; // Enabled;
  FViews := False; // Enabled;
  FTriggers := False; // Enabled;
  FPackages := False; // Enabled;
end;

// TCompareParams.TCompareAlter

constructor TCompareParams.TCompareAlter.Create;
begin
  inherited;
  Select(False);
end;

procedure TCompareParams.TCompareAlter.Assign(Source: TPersistent);
var
  src: TCompareAlter;
begin

  if Source is TCompareAlter then
  begin
    src := TCompareAlter(Source);
    FDomains := src.Domains;
    FExceptions := src.Exceptions;
    FFunctions := src.Functions;
    FTables := src.Tables;
    FTableFields := src.TableFields;
    FTablePositions := src.TablePositions;
    FTableConstraints := src.TableConstraints;
    FTableFK := src.TableFK;
    FTableIndexes := src.TableIndexes;
    FProcs := src.Procs;
    FViews := src.Views;
    FTriggers := src.Triggers;
    FPackage := src.Package;
    FComments := src.Comments;
    FDependencies := src.Dependencies;
  end
  else
    inherited;
end;

procedure TCompareParams.TCompareAlter.Select(const Enabled: boolean);
begin
  // ZC 26.11.2026
  FDependencies := Enabled;
  FDomains := Enabled;
  FExceptions := Enabled;
  FFunctions := Enabled;
  FTables := Enabled;
  FTableFields := Enabled;
  FTablePositions := Enabled;
  FTableConstraints := False; // Enabled;
  FTableFK := False; // Enabled;
  FTableIndexes := False; // Enabled;
  // ZC 14.11.2026: funzioni, procedure, viste, trigger e package si
  // modificano con zMetadata.Alter
  FProcs := Enabled;
  FViews := Enabled;
  FTriggers := Enabled;
  FPackage := Enabled;
  FComments := Enabled;
end;

// TCompareParams.TCompareDrop

constructor TCompareParams.TCompareDrop.Create;
begin
  inherited;
  Select(False);
end;

procedure TCompareParams.TCompareDrop.Assign(Source: TPersistent);
var
  src: TCompareDrop;
begin

  if Source is TCompareDrop then
  begin
    src := TCompareDrop(Source);
    FTriggers := src.Triggers;
    FProcs := src.Procs;
    FViews := src.Views;
    FTableIndexes := src.TableIndexes;
    FTableConstraints := src.TableConstraints;
    FTableFields := src.TableFields;
    FTables := src.Tables;
    FFunctions := src.Functions;
    FSequences := src.Sequences;
    FDomains := src.Domains;
    FPackages := src.Packages;
    FExceptions := src.Exceptions;
  end
  else
    inherited;
end;

procedure TCompareParams.TCompareDrop.Select(const Enabled: boolean);
begin
  FTriggers := Enabled;
  FProcs := Enabled;
  FViews := Enabled;
  FTableIndexes := Enabled;
  FTableConstraints := Enabled;
  FTableFields := Enabled;
  FTables := Enabled;
  FFunctions := Enabled;
  FSequences := Enabled;
  FDomains := Enabled;
  FPackages := Enabled;
  // ZC 26.11.2026: spento anche qui, si accende solo a mano
  FExceptions := False;
end;

end.
