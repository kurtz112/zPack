// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-13
// ---------------------------------------------------------------------------
unit zFb.ObjectEditor;

// Ciclo comune degli editor di oggetto (analisi zFbExpert, sezione 2.4).
//
// L'editor lavora su una copia dell'oggetto del modello della sessione
// (Modified), accanto a quella presa all'apertura (Original). Chi ospita
// l'editor cambia Modified e chiama Changed: l'anteprima DDL (Ddl) si
// ricalcola con zMetadata.Alter. Compile esegue l'anteprima in una sola
// transazione con l'esecutore della sessione, poi rilegge dal database il
// solo oggetto (TzFbSession.ReloadObject), che avvisa tutte le finestre.
//
//   Pulito         copia uguale al database
//   Modificato     copia diversa dall'originale, c'e' qualcosa da eseguire
//   InCompilazione istruzioni in esecuzione
//   Errore         il server ha rifiutato: la modifica resta, ErrorText e
//                  ErrorLine dicono dove
//   Superato       l'oggetto e' cambiato nel database dopo l'apertura: Reload
//                  riparte da quello nuovo, Compile(True) scrive lo stesso
//
// Non apre finestre e non mostra messaggi: chi lo ospita legge State e
// ascolta OnStateChanged e OnReloaded.

interface

uses
  System.SysUtils,
  System.Classes,
  zCollection,
  zMetadata,
  zFb.Session;

type
  TzFbObjectEditorState = (oesPulito, oesModificato, oesInCompilazione, oesErrore, oesSuperato);

  TzFbObjectEditor = class(TComponent)
  private
    FSession: TzFbSession;
    FObjectType: string;
    FObjectName: string;
    FOriginalModel: TzMetadata;
    FModifiedModel: TzMetadata;
    FOriginal: TzMetadataItem;
    FModified: TzMetadataItem;
    FState: TzFbObjectEditorState;
    FDdl: string;
    FErrorText: string;
    FErrorLine: Integer;
    FCompiling: Boolean;
    FOnStateChanged: TNotifyEvent;
    FOnReloaded: TNotifyEvent;
    procedure SetSession(const Value: TzFbSession);
    procedure SetState(const Value: TzFbObjectEditorState);
    procedure SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
    procedure CopyFromSession;
    function DifferentFrom(Item: TzMetadataItem): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    // Prende la copia dell'oggetto dal modello della sessione, testo
    // compreso. ObjectType come TzFbMetadataChange: TABLE, VIEW, PROCEDURE,
    // FUNCTION, TRIGGER, DOMAIN, SEQUENCE (con META 3.0.0), PACKAGE,
    // EXCEPTION e ROLE (con META 3.0.0). Un indice si modifica aprendo la
    // sua tabella (TABLE) e cambiando solo quell'indice nella copia.
    procedure Open(aSession: TzFbSession; const aObjectType, aObjectName: string);

    // Da chiamare dopo ogni modifica di Modified: ricalcola Ddl e lo stato.
    procedure Changed;

    // Torna all'originale, scartando le modifiche.
    procedure Revert;

    // Riparte dall'oggetto com'e' ora nel modello della sessione (dopo
    // Superato, o per scartare le modifiche e prendere quelle di altri).
    procedure Reload;

    // True se nel database l'oggetto non e' piu' quello aperto: lo rilegge
    // da solo, senza toccare il modello della sessione.
    function CheckSuperseded: Boolean;

    // Esegue Ddl in una transazione. Con Force a False si ferma su Superato
    // se l'oggetto e' cambiato nel database. Restituisce True se il database
    // ora e' uguale alla copia.
    function Compile(Force: Boolean = False): Boolean;

    property Session: TzFbSession read FSession;
    property ObjectType: string read FObjectType;
    property ObjectName: string read FObjectName;
    property Original: TzMetadataItem read FOriginal;
    property Modified: TzMetadataItem read FModified;
    property State: TzFbObjectEditorState read FState;
    property Ddl: string read FDdl;
    property ErrorText: string read FErrorText;
    property ErrorLine: Integer read FErrorLine;

    property OnStateChanged: TNotifyEvent read FOnStateChanged write FOnStateChanged;
    // la copia e' stata ripresa dalla sessione (apertura, compilazione
    // riuscita, Reload, Revert): chi ospita l'editor ridisegna le schede
    property OnReloaded: TNotifyEvent read FOnReloaded write FOnReloaded;
  end;

// Descrizione leggibile dello stato, per la barra della finestra.
function ObjectEditorStateCaption(State: TzFbObjectEditorState): string;

// Collezione del modello che contiene gli oggetti del tipo indicato; nil per
// i tipi che l'editor non gestisce.
function ObjectEditorCollection(Model: TzMetadata; const ObjectType: string): TzCustomCollection;

implementation

uses
  zMetadata.Alter,
  zMetadata.Loader,
  zFb.Script.Executor;

function ObjectEditorStateCaption(State: TzFbObjectEditorState): string;
begin
  case State of
    oesPulito:
      Result := 'Uguale al database';
    oesModificato:
      Result := 'Modificato, da compilare';
    oesInCompilazione:
      Result := 'Compilazione in corso';
    oesErrore:
      Result := 'Compilazione non riuscita';
    oesSuperato:
      Result := 'Cambiato nel database da un''altra parte';
  else
    Result := '';
  end;
end;

function ObjectEditorCollection(Model: TzMetadata; const ObjectType: string): TzCustomCollection;
begin
  if SameText(ObjectType, 'TABLE') then
    Result := Model.Tables
  else if SameText(ObjectType, 'VIEW') then
    Result := Model.Views
  else if SameText(ObjectType, 'PROCEDURE') then
    Result := Model.Procedures
  else if SameText(ObjectType, 'FUNCTION') then
    Result := Model.Functions
  else if SameText(ObjectType, 'TRIGGER') then
    Result := Model.Triggers
  else if SameText(ObjectType, 'DOMAIN') then
    Result := Model.Domains
  else if SameText(ObjectType, 'SEQUENCE') then
    Result := Model.Generators
  else if SameText(ObjectType, 'PACKAGE') then
    Result := Model.Packages
  // ZC 13.11.2026: eccezioni e ruoli (fase 5, seconda parte)
  else if SameText(ObjectType, 'EXCEPTION') then
    Result := Model.Exceptions
  else if SameText(ObjectType, 'ROLE') then
    Result := Model.Roles
  else
    Result := nil;
end;

function FindItem(Model: TzMetadata; const ObjectType, ObjectName: string): TzMetadataItem;
var
  Collection: TzCustomCollection;
  Index: Integer;
begin
  Result := nil;
  Collection := ObjectEditorCollection(Model, ObjectType);

  if not Assigned(Collection) then
    Exit;

  Index := Collection.IndexOf(ObjectName);

  if Index >= 0 then
    Result := TzMetadataItem(Collection.Items[Index]);
end;

// Copia Source in una collezione vuota del modello Target. Assign di
// tabella, vista e procedura non copia nome e descrizione.
function CopyItem(Target: TzMetadata; const ObjectType: string; Source: TzMetadataItem): TzMetadataItem;
var
  Collection: TzCustomCollection;
begin
  Collection := ObjectEditorCollection(Target, ObjectType);
  Collection.Clear;

  Result := TzMetadataItem(Collection.Add);
  Result.Assign(Source);
  Result.Name := Source.Name;
  Result.Description.Text := Source.Description.Text;
end;

{ TzFbObjectEditor }

constructor TzFbObjectEditor.Create(AOwner: TComponent);
begin
  inherited;

  FOriginalModel := TzMetadata.Create(Self);
  FModifiedModel := TzMetadata.Create(Self);
  FState := oesPulito;
end;

destructor TzFbObjectEditor.Destroy;
begin
  SetSession(nil);

  inherited;
end;

procedure TzFbObjectEditor.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and (AComponent = FSession) then
  begin
    FSession := nil;
    FOriginal := nil;
    FModified := nil;
  end;
end;

procedure TzFbObjectEditor.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  if Assigned(FSession) then
  begin
    FSession.Unsubscribe(SessionMetadataChanged);
    FSession.RemoveFreeNotification(Self);
  end;

  FSession := Value;

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);
    FSession.Subscribe(SessionMetadataChanged);
  end;
end;

procedure TzFbObjectEditor.SetState(const Value: TzFbObjectEditorState);
begin
  if FState = Value then
    Exit;

  FState := Value;

  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self);
end;

procedure TzFbObjectEditor.Open(aSession: TzFbSession; const aObjectType, aObjectName: string);
begin
  if not Assigned(ObjectEditorCollection(FOriginalModel, aObjectType)) then
    raise Exception.Create('Editor di oggetto non disponibile per il tipo ' + aObjectType);

  SetSession(aSession);

  FObjectType := UpperCase(aObjectType);
  FObjectName := aObjectName;

  CopyFromSession;
end;

procedure TzFbObjectEditor.CopyFromSession;
var
  Item: TzMetadataItem;
begin
  FOriginal := nil;
  FModified := nil;
  FDdl := '';
  FErrorText := '';
  FErrorLine := 0;

  if not Assigned(FSession) or not FSession.Metadata.Loaded then
    raise Exception.Create('Metadati della sessione non caricati');

  // il testo di procedure, funzioni, viste e trigger si legge su richiesta
  if SameText(FObjectType, 'PROCEDURE') then
    FSession.EnsureSource(skProcedure, FObjectName)
  else if SameText(FObjectType, 'FUNCTION') then
    FSession.EnsureSource(skFunction, FObjectName)
  else if SameText(FObjectType, 'VIEW') then
    FSession.EnsureSource(skView, FObjectName)
  else if SameText(FObjectType, 'TRIGGER') then
    FSession.EnsureSource(skTrigger, FObjectName)
  else if SameText(FObjectType, 'SEQUENCE') then
  begin
    // incremento e descrizione stanno in META.SEQUENCE_DETAILS (3.0.0):
    // senza, la copia non saprebbe cosa c'e' nel database
    if not FSession.EnsureSequenceDetails(FObjectName) then
      raise Exception.Create('per modificare un generatore serve il package META 3.0.0 o successivo');
  end
  else if SameText(FObjectType, 'EXCEPTION') or SameText(FObjectType, 'ROLE') then
  begin
    // META 2.0 non ha META.EXCEPTIONS ne' META.ROLES: il modello non li
    // contiene e non ci sarebbe niente da copiare
    if not FSession.ExceptionsAndRolesAvailable then
      raise Exception.Create('per modificare eccezioni e ruoli serve il package META 3.0.0 o successivo');
  end;

  Item := FindItem(FSession.Metadata, FObjectType, FObjectName);

  if not Assigned(Item) then
    raise Exception.Create(FObjectName + ' non esiste nel database');

  FOriginal := CopyItem(FOriginalModel, FObjectType, Item);
  FModified := CopyItem(FModifiedModel, FObjectType, Item);

  // le due copie devono produrre lo stesso DDL: se no la copia perde
  // qualcosa per strada e l'anteprima proporrebbe modifiche mai fatte
  FDdl := TzmdAlter.ForItem(FOriginal, FModified);

  if Trim(FDdl) <> '' then
    raise Exception.Create('Copia di ' + FObjectName + ' non fedele, l''editor non puo'' lavorarci:' + sLineBreak + FDdl);

  FState := oesPulito;

  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self);

  if Assigned(FOnReloaded) then
    FOnReloaded(Self);
end;

procedure TzFbObjectEditor.Changed;
begin
  if not Assigned(FModified) or (FState = oesInCompilazione) then
    Exit;

  FErrorText := '';
  FErrorLine := 0;

  try
    FDdl := TzmdAlter.ForItem(FOriginal, FModified);
  except
    on E: Exception do
    begin
      FDdl := '';
      FErrorText := E.Message;
    end;
  end;

  // Superato resta tale finche' non si ricarica o si forza la compilazione
  if FState = oesSuperato then
  begin
    if Assigned(FOnStateChanged) then
      FOnStateChanged(Self);
    Exit;
  end;

  if FErrorText <> '' then
    FState := oesErrore
  else if Trim(FDdl) = '' then
    FState := oesPulito
  else
    FState := oesModificato;

  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self);
end;

procedure TzFbObjectEditor.Revert;
begin
  if not Assigned(FOriginal) then
    Exit;

  FModified := CopyItem(FModifiedModel, FObjectType, FOriginal);
  FDdl := '';
  FErrorText := '';
  FErrorLine := 0;

  if FState <> oesSuperato then
    FState := oesPulito;

  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self);

  if Assigned(FOnReloaded) then
    FOnReloaded(Self);
end;

procedure TzFbObjectEditor.Reload;
begin
  CopyFromSession;
end;

function TzFbObjectEditor.DifferentFrom(Item: TzMetadataItem): Boolean;
begin
  if not Assigned(Item) then
    Exit(True);

  try
    Result := Trim(TzmdAlter.ForItem(FOriginal, Item)) <> '';
  except
    Result := True;
  end;
end;

function TzFbObjectEditor.CheckSuperseded: Boolean;
var
  Fresh: TzMetadata;
begin
  Result := False;

  if not Assigned(FSession) or not FSession.Connected or not Assigned(FOriginal) then
    Exit;

  Fresh := TzMetadata.Create(nil);
  try
    if not ReloadFirebirdObject(Fresh, FSession.Database, FSession.ReadTransaction, FObjectType, FObjectName) then
      Exit(True);

    // il caricatore legge solo il nome del generatore: i dettagli a parte,
    // come all'apertura
    if SameText(FObjectType, 'SEQUENCE') and (Fresh.Generators.Count > 0) then
      FSession.ReadSequenceDetails(Fresh.Generators[0]);

    Result := DifferentFrom(FindItem(Fresh, FObjectType, FObjectName));
  finally
    FreeAndNil(Fresh);
  end;
end;

function TzFbObjectEditor.Compile(Force: Boolean): Boolean;
var
  Settings: TzFbImpostazioniEsecuzione;
  Outcome: TzFbEsitoEsecuzione;
begin
  Result := False;

  if not Assigned(FSession) or (FState = oesInCompilazione) then
    Exit;

  if not Force and CheckSuperseded then
  begin
    SetState(oesSuperato);
    Exit;
  end;

  if Trim(FDdl) = '' then
  begin
    SetState(oesPulito);
    Exit(True);
  end;

  FErrorText := '';
  FErrorLine := 0;
  SetState(oesInCompilazione);

  // una sola transazione: o passano tutte le istruzioni o il database resta
  // com'era, e ci si ferma al primo errore
  Settings := TzFbImpostazioniEsecuzione.Predefinite;
  Settings.AutoDdl := False;
  Settings.Continua := False;
  Settings.Prova := False;

  FCompiling := True;
  try
    try
      Outcome := FSession.ScriptExecutor.EseguiTesto(FDdl, '', 1, Settings);
    except
      on E: Exception do
      begin
        Outcome := Default (TzFbEsitoEsecuzione);
        Outcome.Errori := 1;
        Outcome.TestoErrore := E.Message;
      end;
    end;

    if not Outcome.Riuscita then
    begin
      FErrorText := Outcome.TestoErrore;
      FErrorLine := Outcome.RigaErrore;
      SetState(oesErrore);
      Exit;
    end;

    // il resto del modello non e' cambiato: si rilegge il solo oggetto, e
    // la sessione avvisa le altre finestre
    FSession.ReloadObject(FObjectType, FObjectName);
  finally
    FCompiling := False;
  end;

  CopyFromSession;
  Result := True;
end;

procedure TzFbObjectEditor.SessionMetadataChanged(Session: TzFbSession; const Change: TzFbMetadataChange);
begin
  // l'avviso della propria compilazione: la copia si riprende in Compile
  if FCompiling or not Assigned(FOriginal) then
    Exit;

  if not Change.WholeModel and not (SameText(Change.ObjectType, FObjectType) and SameText(Change.ObjectName, FObjectName)) then
    Exit;

  // senza modifiche in corso si segue il database; con modifiche in corso
  // si avvisa che l'originale non e' piu' quello
  if FState = oesPulito then
  begin
    try
      CopyFromSession;
    except
      SetState(oesSuperato);
    end;
  end
  else if FState in [oesModificato, oesErrore] then
  begin
    // dopo una rilettura completa i dettagli dei generatori non ci sono:
    // senza, ogni incremento diverso da 1 sembrerebbe cambiato
    if SameText(FObjectType, 'SEQUENCE') then
      FSession.EnsureSequenceDetails(FObjectName);

    if DifferentFrom(FindItem(FSession.Metadata, FObjectType, FObjectName)) then
      SetState(oesSuperato);
  end;
end;

end.
