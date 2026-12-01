// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit zFb.ConstraintDialog;

// Finestra di un vincolo di tabella: chiave primaria, chiave esterna, univoco,
// check (richiesta dell'utente del 2026-11-16, rilascio 032).
//
// Lavora su una tabella del modello zMetadata, di norma la copia di un editor
// di oggetto (TzFbObjectEditor.Modified): conferma = il vincolo entra nella
// copia (o la cambia), e sono le istruzioni di zMetadata.Alter a portarlo sul
// database (ADD CONSTRAINT, DROP CONSTRAINT). La finestra non scrive mai sul
// database.
//
// I campi sono quelli della copia (anche quelli appena aggiunti e non ancora
// compilati). Le tabelle di destinazione delle chiavi esterne e i nomi già
// usati vengono dal modello della sessione (Model): in Firebird i nomi dei
// vincoli e degli indici sono unici in tutto il database, non per tabella.
//
// I controlli nascono da codice (CreateNew, nessun .dfm): una griglia
// verticale DevExpress con una riga per proprietà, come la registrazione dei
// database.
//
// Nomi (rilascio 043): tabelle e campi di destinazione si scelgono fra quelli
// del modello e si scrivono col nome esatto, anche minuscolo o con spazi (le
// virgolette le mette zMetadata.Alter). Il nome del vincolo scritto a mano
// segue la regola di Firebird: un identificatore semplice va in maiuscolo
// (pk_prova diventa PK_PROVA), gli altri nomi restano come sono scritti e
// vanno fra virgolette; un nome scritto già fra virgolette ("pk_prova") resta
// com'è, senza le virgolette.

interface

uses
  System.SysUtils,
  System.Classes,
  zMetadata;

type
  TzFbConstraintKind = (ckPrimaryKey, ckForeignKey, ckUnique, ckCheck);

// Apre la finestra del vincolo e, alla conferma, lo scrive in Table. Con
// ConstraintName vuoto il vincolo è nuovo; altrimenti si cambia quello con
// quel nome (per la chiave primaria il nome non serve). True se Table è
// cambiata.
function EditTableConstraint(Table: TzmdTable; Kind: TzFbConstraintKind; Model: TzMetadata; const ConstraintName: string = ''): Boolean;

// Didascalia del tipo di vincolo: Chiave primaria, Chiave esterna, ...
function ConstraintKindCaption(Kind: TzFbConstraintKind): string;

// Parola chiave SQL del tipo di vincolo: PRIMARY KEY, FOREIGN KEY, ...
function ConstraintKindKeyword(Kind: TzFbConstraintKind): string;

// Nome proposto per un vincolo nuovo, libero nella tabella e nel modello:
// PK_<tabella>, FK_<tabella>_<destinazione>, UQ_<tabella>_<n>, CHK_<tabella>_<n>.
function ProposeConstraintName(Table: TzmdTable; Kind: TzFbConstraintKind; Model: TzMetadata; const Target: string = ''): string;

// Condizione di un vincolo check senza la parola CHECK e senza le parentesi
// esterne: 'CHECK (IMPORTO > 0)' -> 'IMPORTO > 0'.
function CheckExpression(const Text: string): string;

// True se il nome è già di un vincolo o di un indice della tabella (salvo
// Excluded) o di un'altra tabella del modello. I nomi si confrontano esatti,
// come fa Firebird: PK_A e "pk_a" sono due nomi diversi.
function ConstraintNameInUse(Table: TzmdTable; Model: TzMetadata; const Name, Excluded: string): Boolean;

implementation

uses
  Winapi.Windows,
  System.Variants,
  System.StrUtils,
  System.Math,
  System.UITypes,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Dialogs,
  Vcl.StdCtrls,
  cxGraphics,
  cxControls,
  cxContainer,
  cxEdit,
  cxTextEdit,
  cxMemo,
  cxDropDownEdit,
  cxCheckBox,
  cxCheckComboBox,
  cxInplaceContainer,
  cxVGrid,
  cxButtons,
  dxPanel,
  zCollection,
  zdx,
  zMsg,
  zFb.SqlNames,
  zFb.VerticalGridFit;

const
  // regole delle chiavi esterne come le scrive RDB$REF_CONSTRAINTS: RESTRICT
  // è quella che Firebird registra quando la regola non si scrive
  ForeignKeyRules: array [0 .. 4] of string = ('RESTRICT', 'NO ACTION', 'CASCADE', 'SET NULL', 'SET DEFAULT');

  MaxIdentifierLength = 63;

type
  TzFbConstraintForm = class(TForm)
  private
    FTable: TzmdTable;
    FModel: TzMetadata;
    FKind: TzFbConstraintKind;
    FOriginalName: string;

    FGrid: TcxVerticalGrid;
    FRowName: TcxEditorRow;
    FRowFields: TcxEditorRow;
    FRowTarget: TcxEditorRow;
    FRowTargetFields: TcxEditorRow;
    FRowUpdateRule: TcxEditorRow;
    FRowDeleteRule: TcxEditorRow;
    FRowExpression: TcxEditorRow;

    procedure CreateControls;
    procedure CreateRows;
    procedure FillFields;
    procedure FillTargetFields(Propose: Boolean);
    procedure ShowConstraint;
    procedure GridEdited(Sender: TObject; ARowProperties: TcxCustomEditorRowProperties);
    procedure OkClick(Sender: TObject);

    function RowText(Row: TcxEditorRow): string;
    function CheckedFields: TStringList;
    procedure SetCheckedFields(const Names: string);
    function TargetTable: TzmdTable;
    function Validate(out Message: string): Boolean;
    procedure Apply;
  public
    constructor CreateFor(aTable: TzmdTable; aKind: TzFbConstraintKind; aModel: TzMetadata; const aName: string);
  end;

// ---------------------------------------------------------------------------
// Funzioni
// ---------------------------------------------------------------------------

function ConstraintKindCaption(Kind: TzFbConstraintKind): string;
begin
  case Kind of
    ckPrimaryKey:
      Result := 'Chiave primaria';
    ckForeignKey:
      Result := 'Chiave esterna';
    ckUnique:
      Result := 'Univoco';
  else
    Result := 'Check';
  end;
end;

function ConstraintKindKeyword(Kind: TzFbConstraintKind): string;
begin
  case Kind of
    ckPrimaryKey:
      Result := 'PRIMARY KEY';
    ckForeignKey:
      Result := 'FOREIGN KEY';
    ckUnique:
      Result := 'UNIQUE';
  else
    Result := 'CHECK';
  end;
end;

function NamesOf(Table: TzmdTable; const Excluded: string): TStringList;
var
  Index: Integer;

  procedure AddName(const Name: string);
  begin
    // nomi esatti (rilascio 043): prima si confrontavano in maiuscolo
    if (Trim(Name) <> '') and (Trim(Name) <> Excluded) then
      Result.Add(Trim(Name));
  end;

begin
  Result := TStringList.Create;
  Result.CaseSensitive := True;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;

  AddName(Table.PrimaryKeyName);

  for Index := 0 to Table.ForeignKeys.Count - 1 do
    AddName(Table.ForeignKeys[Index].Name);

  for Index := 0 to Table.UniqueConstraints.Count - 1 do
  begin
    AddName(Table.UniqueConstraints[Index].Name);
    AddName(Table.UniqueConstraints[Index].IndexName);
  end;

  for Index := 0 to Table.CheckConstraints.Count - 1 do
    AddName(Table.CheckConstraints[Index].Name);

  for Index := 0 to Table.Indexes.Count - 1 do
    AddName(Table.Indexes[Index].Name);
end;

function ConstraintNameInUse(Table: TzmdTable; Model: TzMetadata; const Name, Excluded: string): Boolean;
var
  Names: TStringList;
  Index: Integer;
begin
  Names := NamesOf(Table, Excluded);
  try
    if Names.IndexOf(Trim(Name)) >= 0 then
      Exit(True);
  finally
    FreeAndNil(Names);
  end;

  Result := False;

  if not Assigned(Model) then
    Exit;

  // la tabella stessa nel modello della sessione è la versione vecchia della
  // copia: i suoi nomi contano solo nella copia
  for Index := 0 to Model.Tables.Count - 1 do
  begin
    if Model.Tables[Index].Name = Table.Name then
      Continue;

    Names := NamesOf(Model.Tables[Index], '');
    try
      if Names.IndexOf(Trim(Name)) >= 0 then
        Exit(True);
    finally
      FreeAndNil(Names);
    end;
  end;
end;

function ProposeConstraintName(Table: TzmdTable; Kind: TzFbConstraintKind; Model: TzMetadata; const Target: string): string;
var
  Base: string;
  Number: Integer;
begin
  case Kind of
    ckPrimaryKey:
      Base := 'PK_' + TzFbSqlNames.SimplePart(Table.Name);
    ckForeignKey:
      if Trim(Target) <> '' then
        Base := 'FK_' + TzFbSqlNames.SimplePart(Table.Name) + '_' + TzFbSqlNames.SimplePart(Target)
      else
        Base := 'FK_' + TzFbSqlNames.SimplePart(Table.Name);
    ckUnique:
      Base := 'UQ_' + TzFbSqlNames.SimplePart(Table.Name);
  else
    Base := 'CHK_' + TzFbSqlNames.SimplePart(Table.Name);
  end;

  Base := Copy(Base, 1, MaxIdentifierLength - 3);

  // la chiave primaria e la prima chiave esterna verso una tabella senza
  // numero; univoci e check sempre numerati
  if Kind in [ckPrimaryKey, ckForeignKey] then
  begin
    Result := Base;
    Number := 1;
  end
  else
  begin
    Number := 1;
    Result := Base + '_1';
  end;

  while ConstraintNameInUse(Table, Model, Result, '') do
  begin
    Inc(Number);
    Result := Base + '_' + IntToStr(Number);
  end;
end;

function CheckExpression(const Text: string): string;
var
  Depth, Index: Integer;
  Closes: Boolean;
begin
  Result := Trim(Text);

  if StartsText('CHECK', Result) then
    Result := Trim(Copy(Result, Length('CHECK') + 1, MaxInt));

  // parentesi esterne solo se la prima chiude all'ultimo carattere:
  // '(A > 0) AND (B > 0)' resta com'è
  if (Length(Result) >= 2) and (Result[1] = '(') and (Result[Length(Result)] = ')') then
  begin
    Depth := 0;
    Closes := True;

    for Index := 1 to Length(Result) - 1 do
    begin
      if Result[Index] = '(' then
        Inc(Depth)
      else if Result[Index] = ')' then
        Dec(Depth);

      if Depth = 0 then
      begin
        Closes := False;
        Break;
      end;
    end;

    if Closes then
      Result := Trim(Copy(Result, 2, Length(Result) - 2));
  end;
end;

// nomi separati da virgola, come sono scritti (rilascio 043: prima in
// maiuscolo); le virgolette attorno a un nome si tolgono
function SplitNames(const Text: string): TStringList;
var
  Part, Name: string;
begin
  Result := TStringList.Create;

  for Part in Text.Split([',', ';']) do
  begin
    Name := Trim(Part);

    if (Length(Name) >= 2) and (Name[1] = '"') and (Name[Length(Name)] = '"') then
      Name := Copy(Name, 2, Length(Name) - 2).Replace('""', '"');

    if Name <> '' then
      Result.Add(Name);
  end;
end;

// nome esatto del campo della tabella: prima uguale, poi senza distinzione di
// maiuscole se un solo campo corrisponde; vuoto se non c'è
function ExactFieldName(Table: TzmdTable; const Name: string): string;
var
  Index: Integer;
begin
  Result := '';

  for Index := 0 to Table.Fields.Count - 1 do
    if Table.Fields[Index].Name = Name then
      Exit(Name);

  for Index := 0 to Table.Fields.Count - 1 do
    if SameText(Table.Fields[Index].Name, Name) then
    begin
      if Result <> '' then
        Exit('');

      Result := Table.Fields[Index].Name;
    end;
end;

function EditTableConstraint(Table: TzmdTable; Kind: TzFbConstraintKind; Model: TzMetadata; const ConstraintName: string): Boolean;
var
  Form: TzFbConstraintForm;
begin
  Form := TzFbConstraintForm.CreateFor(Table, Kind, Model, ConstraintName);
  try
    Result := Form.ShowModal = mrOk;
  finally
    FreeAndNil(Form);
  end;
end;

// ---------------------------------------------------------------------------
// Finestra
// ---------------------------------------------------------------------------

constructor TzFbConstraintForm.CreateFor(aTable: TzmdTable; aKind: TzFbConstraintKind; aModel: TzMetadata; const aName: string);
begin
  inherited CreateNew(Application);

  FTable := aTable;
  FKind := aKind;
  FModel := aModel;
  FOriginalName := Trim(aName);

  // la chiave primaria è una sola: se c'è si modifica quella
  if (FKind = ckPrimaryKey) and (FOriginalName = '') then
    FOriginalName := Trim(FTable.PrimaryKeyName);

  if FOriginalName = '' then
    Caption := 'Nuovo vincolo su ' + FTable.Name + ': ' + ConstraintKindCaption(FKind)
  else
    Caption := 'Vincolo ' + FOriginalName + ' di ' + FTable.Name + ': ' + ConstraintKindCaption(FKind);

  BorderStyle := bsSizeable;
  BorderIcons := [biSystemMenu];
  Position := poOwnerFormCenter;
  ClientWidth := 620;

  case FKind of
    ckForeignKey:
      ClientHeight := 260;
    ckCheck:
      ClientHeight := 250;
  else
    ClientHeight := 150;
  end;

  CreateControls;
  CreateRows;
  ShowConstraint;

  // intestazioni sulla didascalia più lunga, appena la finestra si mostra
  // (rilascio 036)
  TzFbVerticalGridLayout.Create(FGrid).QueueFitHeaders;
end;

procedure TzFbConstraintForm.CreateControls;
var
  Buttons: TdxPanel;
  Ok, Cancel: TcxButton;
begin
  Buttons := TdxPanel.Create(Self);
  Buttons.Parent := Self;
  Buttons.Align := alBottom;
  Buttons.Height := 44;
  Buttons.Frame.Visible := False;

  Cancel := TcxButton.Create(Self);
  Cancel.Name := 'Annulla';
  Cancel.Parent := Buttons;
  Cancel.Caption := 'Annulla';
  Cancel.Width := 100;
  Cancel.Left := ClientWidth - Cancel.Width - 12;
  Cancel.Top := 8;
  Cancel.Anchors := [akTop, akRight];
  Cancel.Cancel := True;
  Cancel.ModalResult := mrCancel;
  Cancel.OptionsImage.Images := dx.Immagini;
  Cancel.OptionsImage.ImageIndex := dx.IndiceIcona('cancel');

  Ok := TcxButton.Create(Self);
  Ok.Name := 'Conferma';
  Ok.Parent := Buttons;
  Ok.Caption := 'Conferma';
  Ok.Width := 100;
  Ok.Left := Cancel.Left - Ok.Width - 8;
  Ok.Top := 8;
  Ok.Anchors := [akTop, akRight];
  Ok.Default := True;
  Ok.OnClick := OkClick;
  Ok.OptionsImage.Images := dx.Immagini;
  Ok.OptionsImage.ImageIndex := dx.IndiceIcona('actions_check');

  FGrid := TcxVerticalGrid.Create(Self);
  FGrid.Name := 'Vincolo';
  FGrid.Parent := Self;
  FGrid.Align := alClient;
  FGrid.OptionsView.RowHeaderWidth := 190;
  FGrid.OptionsView.ShowEditButtons := ecsbFocused;
  FGrid.OptionsBehavior.GoToNextCellOnTab := True;
  FGrid.ShowHint := True;
  FGrid.OnEdited := GridEdited;
end;

procedure TzFbConstraintForm.CreateRows;

  function Row(const Name, Title, Hint: string; PropertiesClass: TcxCustomEditPropertiesClass): TcxEditorRow;
  begin
    Result := TcxEditorRow(FGrid.Add(TcxEditorRow));
    Result.Name := Name;
    Result.Properties.Caption := Title;
    Result.Properties.Hint := Hint;
    Result.Properties.EditPropertiesClass := PropertiesClass;
  end;

  function ChoiceRow(const Name, Title, Hint: string; const Items: array of string; Fixed: Boolean): TcxEditorRow;
  var
    Properties: TcxComboBoxProperties;
    Item: string;
  begin
    Result := Row(Name, Title, Hint, TcxComboBoxProperties);
    Properties := TcxComboBoxProperties(Result.Properties.EditProperties);
    Properties.DropDownRows := 20;
    Properties.ImmediatePost := True;
    // niente CharCase (rilascio 043): tabelle e campi col loro nome esatto

    if Fixed then
      Properties.DropDownListStyle := lsFixedList
    else
      Properties.DropDownListStyle := lsEditList;

    for Item in Items do
      Properties.Items.Add(Item);
  end;

var
  Tables: TStringList;
  Index: Integer;
  Memo: TcxMemoProperties;
  Text: TcxTextEditProperties;
begin
  FGrid.BeginUpdate;
  try
    FRowName := Row('rigaNome', 'Nome del vincolo', 'Nome del vincolo: unico in tutto il database', TcxTextEditProperties);
    Text := TcxTextEditProperties(FRowName.Properties.EditProperties);
    // niente CharCase (rilascio 043): il maiuscolo lo decide
    // TzFbSqlNames.FromText, come Firebird; due caratteri per le virgolette
    Text.MaxLength := MaxIdentifierLength + 2;

    if FKind in [ckPrimaryKey, ckForeignKey, ckUnique] then
    begin
      FRowFields := Row('rigaCampi', 'Campi', 'Campi della tabella che formano il vincolo, nell''ordine della tabella', TcxCheckComboBoxProperties);
      // un carattere per voce, 1 = scelta: il formato più semplice da
      // leggere e scrivere
      TcxCheckComboBoxProperties(FRowFields.Properties.EditProperties).EditValueFormat := cvfStatesString;
      TcxCheckComboBoxProperties(FRowFields.Properties.EditProperties).Delimiter := ', ';
      TcxCheckComboBoxProperties(FRowFields.Properties.EditProperties).DropDownRows := 20;
      FillFields;
    end;

    if FKind = ckForeignKey then
    begin
      Tables := TStringList.Create;
      try
        Tables.Sorted := True;
        Tables.Duplicates := dupIgnore;
        Tables.Add(FTable.Name);

        if Assigned(FModel) then
          for Index := 0 to FModel.Tables.Count - 1 do
            Tables.Add(FModel.Tables[Index].Name);

        FRowTarget := ChoiceRow('rigaDestinazione', 'Tabella di destinazione', 'Tabella a cui la chiave esterna si riferisce', Tables.ToStringArray, True);
      finally
        FreeAndNil(Tables);
      end;

      FRowTargetFields := ChoiceRow('rigaCampiDestinazione', 'Campi di destinazione',
        'Campi della tabella di destinazione, separati da virgola, nello stesso ordine dei campi: chiave primaria o univoco', [], False);
      FRowUpdateRule := ChoiceRow('rigaOnUpdate', 'ON UPDATE', 'Cosa succede alle righe di questa tabella quando cambia la chiave riferita (RESTRICT = la modifica si rifiuta)', ForeignKeyRules, True);
      FRowDeleteRule := ChoiceRow('rigaOnDelete', 'ON DELETE', 'Cosa succede alle righe di questa tabella quando la riga riferita si elimina (RESTRICT = l''eliminazione si rifiuta)', ForeignKeyRules, True);
    end;

    if FKind = ckCheck then
    begin
      FRowExpression := Row('rigaEspressione', 'Condizione', 'Condizione che ogni riga deve rispettare, senza CHECK: IMPORTO >= 0', TcxMemoProperties);
      FRowExpression.Height := 120;
      Memo := TcxMemoProperties(FRowExpression.Properties.EditProperties);
      Memo.ScrollBars := ssVertical;
      Memo.WantReturns := True;
      Memo.WordWrap := True;
    end;
  finally
    FGrid.EndUpdate;
  end;
end;

procedure TzFbConstraintForm.FillFields;
var
  Properties: TcxCheckComboBoxProperties;
  Index: Integer;
begin
  Properties := TcxCheckComboBoxProperties(FRowFields.Properties.EditProperties);
  Properties.Items.Clear;

  for Index := 0 to FTable.Fields.Count - 1 do
    Properties.Items.AddCheckItem(FTable.Fields[Index].Name);
end;

function TzFbConstraintForm.TargetTable: TzmdTable;
var
  Name: string;
  Index: Integer;
begin
  Result := nil;
  Name := RowText(FRowTarget);

  if Name = '' then
    Exit;

  // verso se stessa: la copia, con i campi appena aggiunti
  if Name = FTable.Name then
    Exit(FTable);

  if not Assigned(FModel) then
    Exit;

  // nome esatto (rilascio 043): IndexOf non distingue le maiuscole, e "a" e
  // A sono due tabelle diverse
  for Index := 0 to FModel.Tables.Count - 1 do
    if FModel.Tables[Index].Name = Name then
      Exit(FModel.Tables[Index]);
end;

procedure TzFbConstraintForm.FillTargetFields(Propose: Boolean);
var
  Target: TzmdTable;
  Properties: TcxComboBoxProperties;
  Index: Integer;
begin
  Properties := TcxComboBoxProperties(FRowTargetFields.Properties.EditProperties);
  Properties.Items.Clear;

  Target := TargetTable;

  if not Assigned(Target) then
    Exit;

  // prima le chiavi a cui una chiave esterna può riferirsi, poi i campi
  if Target.PrimaryKey.Count > 0 then
    Properties.Items.Add(Target.PrimaryKey.ItemNames);

  for Index := 0 to Target.UniqueConstraints.Count - 1 do
    Properties.Items.Add(Target.UniqueConstraints[Index].UniqueFieldNames.ItemNames);

  for Index := 0 to Target.Fields.Count - 1 do
    if Properties.Items.IndexOf(Target.Fields[Index].Name) < 0 then
      Properties.Items.Add(Target.Fields[Index].Name);

  if Propose and (Target.PrimaryKey.Count > 0) then
    FRowTargetFields.Properties.Value := Target.PrimaryKey.ItemNames;
end;

function TzFbConstraintForm.RowText(Row: TcxEditorRow): string;
begin
  if not Assigned(Row) then
    Exit('');

  Result := Trim(VarToStr(Row.Properties.Value));
end;

function TzFbConstraintForm.CheckedFields: TStringList;
var
  States: string;
  Index: Integer;
begin
  Result := TStringList.Create;
  States := VarToStr(FRowFields.Properties.Value);

  for Index := 0 to FTable.Fields.Count - 1 do
    if (Index < Length(States)) and (States[Index + 1] = '1') then
      Result.Add(FTable.Fields[Index].Name);
end;

procedure TzFbConstraintForm.SetCheckedFields(const Names: string);
var
  Chosen: TStringList;
  States: string;
  Index: Integer;
begin
  Chosen := SplitNames(Names);
  try
    States := '';

    Chosen.CaseSensitive := True;

    for Index := 0 to FTable.Fields.Count - 1 do
      if Chosen.IndexOf(FTable.Fields[Index].Name) >= 0 then
        States := States + '1'
      else
        States := States + '0';

    FRowFields.Properties.Value := States;
  finally
    FreeAndNil(Chosen);
  end;
end;

procedure TzFbConstraintForm.ShowConstraint;
var
  Index: Integer;
  Key: TzmdForeignKey;
begin
  if FOriginalName = '' then
  begin
    FRowName.Properties.Value := ProposeConstraintName(FTable, FKind, FModel);

    if FKind = ckForeignKey then
    begin
      FRowUpdateRule.Properties.Value := 'RESTRICT';
      FRowDeleteRule.Properties.Value := 'RESTRICT';
    end;

    Exit;
  end;

  FRowName.Properties.Value := FOriginalName;

  case FKind of
    ckPrimaryKey:
      SetCheckedFields(FTable.PrimaryKey.ItemNames);
    ckForeignKey:
      begin
        Index := FTable.ForeignKeys.IndexOf(FOriginalName);

        if Index < 0 then
          Exit;

        Key := FTable.ForeignKeys[Index];
        SetCheckedFields(Key.Fields.ItemNames);
        FRowTarget.Properties.Value := Key.FkTable;
        FillTargetFields(False);
        FRowTargetFields.Properties.Value := Key.FkFields.ItemNames;
        FRowUpdateRule.Properties.Value := System.StrUtils.IfThen(Trim(Key.UpdateRule) = '', 'RESTRICT', UpperCase(Trim(Key.UpdateRule)));
        FRowDeleteRule.Properties.Value := System.StrUtils.IfThen(Trim(Key.DeleteRule) = '', 'RESTRICT', UpperCase(Trim(Key.DeleteRule)));
      end;
    ckUnique:
      begin
        Index := FTable.UniqueConstraints.IndexOf(FOriginalName);

        if Index >= 0 then
          SetCheckedFields(FTable.UniqueConstraints[Index].UniqueFieldNames.ItemNames);
      end;
    ckCheck:
      begin
        Index := FTable.CheckConstraints.IndexOf(FOriginalName);

        if Index >= 0 then
          FRowExpression.Properties.Value := CheckExpression(FTable.CheckConstraints[Index].CheckConstraint.Text);
      end;
  end;
end;

procedure TzFbConstraintForm.GridEdited(Sender: TObject; ARowProperties: TcxCustomEditorRowProperties);
var
  Name: string;
begin
  if not Assigned(FRowTarget) or (ARowProperties <> FRowTarget.Properties) then
    Exit;

  // nuova destinazione: campi della sua chiave primaria e, per un vincolo
  // nuovo, il nome che la cita
  FillTargetFields(True);

  if FOriginalName = '' then
  begin
    Name := ProposeConstraintName(FTable, FKind, FModel, RowText(FRowTarget));
    FRowName.Properties.Value := Name;
  end;
end;

function TzFbConstraintForm.Validate(out Message: string): Boolean;
var
  Name: string;
  Fields, TargetFields: TStringList;
  Target: TzmdTable;
  Index: Integer;
begin
  Result := False;
  Name := TzFbSqlNames.FromText(RowText(FRowName));

  if Name = '' then
  begin
    Message := 'Il nome del vincolo non può essere vuoto.';
    Exit;
  end;

  // rilascio 043: i nomi che non sono identificatori semplici si accettano e
  // vanno fra virgolette; restano fuori solo quelli che Firebird rifiuta
  if Length(Name) > MaxIdentifierLength then
  begin
    Message := Format('Il nome %s è troppo lungo: al massimo %d caratteri.', [TzFbSqlNames.Quote(Name), MaxIdentifierLength]);
    Exit;
  end;

  if Name <> TrimRight(Name) then
  begin
    Message := 'Il nome ' + TzFbSqlNames.Quote(Name) + ' finisce con uno spazio: Firebird lo toglierebbe.';
    Exit;
  end;

  if ConstraintNameInUse(FTable, FModel, Name, FOriginalName) then
  begin
    Message := 'Il nome ' + Name + ' è già usato da un vincolo o da un indice del database.';
    Exit;
  end;

  if FKind = ckCheck then
  begin
    if CheckExpression(RowText(FRowExpression)) = '' then
    begin
      Message := 'Scrivere la condizione del vincolo.';
      Exit;
    end;

    Exit(True);
  end;

  Fields := CheckedFields;
  try
    if Fields.Count = 0 then
    begin
      Message := 'Scegliere almeno un campo.';
      Exit;
    end;

    if FKind <> ckForeignKey then
      Exit(True);

    Target := TargetTable;

    if not Assigned(Target) then
    begin
      Message := 'Scegliere la tabella di destinazione.';
      Exit;
    end;

    TargetFields := SplitNames(RowText(FRowTargetFields));
    try
      if TargetFields.Count <> Fields.Count then
      begin
        Message := Format('I campi di destinazione devono essere quanti i campi della chiave (%d).', [Fields.Count]);
        Exit;
      end;

      for Index := 0 to TargetFields.Count - 1 do
        if ExactFieldName(Target, TargetFields[Index]) = '' then
        begin
          Message := 'Il campo ' + TargetFields[Index] + ' non esiste nella tabella ' + Target.Name + ': sceglierlo dall''elenco.';
          Exit;
        end;
    finally
      FreeAndNil(TargetFields);
    end;

    Result := True;
  finally
    FreeAndNil(Fields);
  end;
end;

procedure FillNames(Names: TzCollection<TzmdFieldName>; Values: TStrings);
var
  Value: string;
begin
  Names.Clear;

  for Value in Values do
    Names.Add.Name := Value;
end;

procedure TzFbConstraintForm.Apply;
var
  Name, Expression: string;
  Fields, TargetFields: TStringList;
  Index: Integer;
  Key: TzmdForeignKey;
  Unique: TzmdUniqueConstraint;
  Check: TzmdCheckConstraint;
begin
  Name := TzFbSqlNames.FromText(RowText(FRowName));
  Fields := nil;
  TargetFields := nil;
  try
    if Assigned(FRowFields) then
      Fields := CheckedFields;

    case FKind of
      ckPrimaryKey:
        begin
          FTable.PrimaryKeyName := Name;
          FillNames(FTable.PrimaryKey, Fields);
        end;
      ckForeignKey:
        begin
          Index := -1;

          if FOriginalName <> '' then
            Index := FTable.ForeignKeys.IndexOf(FOriginalName);

          if Index >= 0 then
            Key := FTable.ForeignKeys[Index]
          else
            Key := FTable.ForeignKeys.Add;

          TargetFields := SplitNames(RowText(FRowTargetFields));

          // nomi esatti dei campi di destinazione (Validate li ha trovati)
          for Index := 0 to TargetFields.Count - 1 do
            TargetFields[Index] := ExactFieldName(TargetTable, TargetFields[Index]);

          Key.Name := Name;
          FillNames(Key.Fields, Fields);
          Key.FkTable := TargetTable.Name;
          FillNames(Key.FkFields, TargetFields);
          Key.UpdateRule := RowText(FRowUpdateRule);
          Key.DeleteRule := RowText(FRowDeleteRule);
        end;
      ckUnique:
        begin
          Index := -1;

          if FOriginalName <> '' then
            Index := FTable.UniqueConstraints.IndexOf(FOriginalName);

          if Index >= 0 then
            Unique := FTable.UniqueConstraints[Index]
          else
            Unique := FTable.UniqueConstraints.Add;

          // l'indice si chiama come il vincolo: con nome o campi cambiati
          // Firebird lo ricrea, e USING INDEX col nome vecchio sbaglierebbe
          if not SameText(Unique.Name, Name) or not SameText(Unique.UniqueFieldNames.ItemNames, string.Join(', ', Fields.ToStringArray)) then
            Unique.IndexName := '';

          Unique.Name := Name;
          FillNames(Unique.UniqueFieldNames, Fields);
        end;
      ckCheck:
        begin
          Index := -1;

          if FOriginalName <> '' then
            Index := FTable.CheckConstraints.IndexOf(FOriginalName);

          if Index >= 0 then
            Check := FTable.CheckConstraints[Index]
          else
            Check := FTable.CheckConstraints.Add;

          Expression := CheckExpression(RowText(FRowExpression));

          // il testo letto dal database resta com'è se la condizione non è
          // cambiata: rimesso a mano differirebbe negli spazi e il vincolo
          // risulterebbe da ricreare
          if (Index < 0) or (CheckExpression(Check.CheckConstraint.Text) <> Expression) then
            Check.CheckConstraint.Text := 'CHECK (' + Expression + ')';

          Check.Name := Name;
        end;
    end;
  finally
    FreeAndNil(TargetFields);
    FreeAndNil(Fields);
  end;
end;

procedure TzFbConstraintForm.OkClick(Sender: TObject);
var
  Message: string;
begin
  // il valore della cella in modifica arriva alla riga solo uscendo dalla cella
  FGrid.HideEdit;

  if not Validate(Message) then
  begin
    ConfirmOk(Message, mtWarning);
    Exit;
  end;

  Apply;
  ModalResult := mrOk;
end;

end.
