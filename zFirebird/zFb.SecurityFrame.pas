// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-14
// ---------------------------------------------------------------------------
unit zFb.SecurityFrame;

// Permessi di un database della libreria: quelli gia' concessi a un
// destinatario e lo script per concederli o revocarli in blocco su tutti gli
// oggetti. Lo stesso in zFbExpert (finestra Permessi) e poi nelle altre
// applicazioni (fase 6e dell'architettura riusabile).
//
//   +---------------------------------------------------------------+
//   | Destinatario dei permessi: [PUBLIC / utenti di SEC$USERS   v] |
//   +---------------------------------------------------------------+
//   | Permessi concessi | Script                                    |
//   | griglia dei permessi (Permessi) / editor dello script (Script)|
//   +---------------------------------------------------------------+
//
// Il caso d'uso e' PUBLIC su un database di sviluppo, dove ogni oggetto nuovo
// nasce senza permessi e le applicazioni smettono di funzionare finche' non
// glieli si concede.
//
// LO SCRIPT NON VIENE ESEGUITO DA SOLO: si genera, si legge e si esegue con un
// comando separato (ExecuteScript), con conferma. Concedere o revocare
// permessi in blocco su un database di produzione cambia chi puo' fare cosa,
// e va guardato prima.
//
// Il lavoro lo fa TzFbSecurity di zFb.Security, con il package META 3.0.0
// (TzFbSecurity.Available): senza, il frame si apre ma non legge e lo dice.
// L'elenco dei destinatari propone PUBLIC e gli utenti che il collegamento
// vede in SEC$USERS; se ne puo' scrivere un altro (un ruolo, un utente di un
// altro gestore).
//
// I controlli nascono da codice e non da un .dfm, come TzFbMonitorFrame.

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.ExtCtrls,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  FireDAC.DApt,
  FireDAC.Comp.DataSet,
  FireDAC.Comp.Client,
  cxControls,
  cxContainer,
  cxEdit,
  cxLabel,
  cxTextEdit,
  cxMaskEdit,
  cxDropDownEdit,
  cxPC,
  Frame_Editor_SQL,
  zMetadata,
  zFb.Session,
  zFb.ResultGrid;

type
  TzFbSecurityMessageEvent = procedure(Sender: TObject; const Text: string) of object;

  TzFbSecurityFrame = class(TCustomPanel)
  private
    FSession: TzFbSession;
    FEmptyMetadata: TzMetadata;
    FTransaction: TFDTransaction;
    FPrivileges: TFDQuery;

    FTopPanel: TPanel;
    FGranteeLabel: TcxLabel;
    FGranteeCombo: TcxComboBox;
    FPages: TcxPageControl;
    FPrivilegesTab: TcxTabSheet;
    FScriptTab: TcxTabSheet;
    FGrid: TzSqlResultGrid;
    FEditor: TFrameEditor_Sql;
    FBusy: Boolean;
    FOnMessage: TzFbSecurityMessageEvent;

    procedure CreateControls;
    procedure CreateComponents;
    procedure FreeComponents;
    procedure SetSession(const Value: TzFbSession);
    procedure UpdateEditorMetadata;
    procedure FillGrantees;
    function GetGrantee: string;
    procedure SetGrantee(const Value: string);
    function GenerateScript(const Grant: Boolean): Boolean;
    procedure DoMessage(const Text: string; const IsError: Boolean);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    // Comandi. False se non e' stato fatto niente (manca la sessione, manca
    // META 3.0.0, annullato, errore gia' mostrato).
    function Available: Boolean;
    function CanRefresh: Boolean;
    // Rilegge i permessi concessi al destinatario.
    function Refresh: Boolean;

    function CanGenerateScript: Boolean;
    function GenerateGrantScript: Boolean;
    function GenerateRevokeScript: Boolean;

    function CanExecuteScript: Boolean;
    // Esegue lo script dell'editor con l'esecutore della sessione, dopo la
    // conferma, e rilegge i permessi. L'esito va nel registro dell'editor.
    function ExecuteScript: Boolean;

    // Stacca la griglia e chiude la lettura: prima di uno scollegamento.
    procedure CloseData;

    property Session: TzFbSession read FSession write SetSession;
    // destinatario in maiuscolo; vuoto = PUBLIC
    property Grantee: string read GetGrantee write SetGrantee;
    property Grid: TzSqlResultGrid read FGrid;
    property Editor: TFrameEditor_Sql read FEditor;
    property Pages: TcxPageControl read FPages;
    property Privileges: TFDQuery read FPrivileges;
    property Busy: Boolean read FBusy;

    property OnMessage: TzFbSecurityMessageEvent read FOnMessage write FOnMessage;
  end;

implementation

uses
  System.UITypes,
  Vcl.Forms,
  zMsg,
  zFb.Host,
  zFb.Security,
  zFb.Script.Executor;

const
  DestinatarioPredefinito = 'PUBLIC';

// ---------------------------------------------------------------------------
// Costruzione
// ---------------------------------------------------------------------------

constructor TzFbSecurityFrame.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  BevelOuter := bvNone;
  ShowCaption := False;
  Width := 900;
  Height := 600;

  FEmptyMetadata := TzMetadata.Create(Self);

  CreateControls;
end;

destructor TzFbSecurityFrame.Destroy;
begin
  Session := nil;

  inherited;
end;

procedure TzFbSecurityFrame.CreateControls;
begin
  // in alto il destinatario, sotto le due schede
  FTopPanel := TPanel.Create(Self);
  FTopPanel.Name := 'PannelloDestinatario';
  FTopPanel.Parent := Self;
  FTopPanel.Align := alTop;
  FTopPanel.Height := 32;
  FTopPanel.BevelOuter := bvNone;
  FTopPanel.ShowCaption := False;

  FGranteeLabel := TcxLabel.Create(Self);
  FGranteeLabel.Name := 'EtichettaDestinatario';
  FGranteeLabel.Parent := FTopPanel;
  FGranteeLabel.Left := 8;
  FGranteeLabel.Top := 7;
  // senza, la skin disegna l'etichetta con lo sfondo di un editor
  FGranteeLabel.Transparent := True;
  FGranteeLabel.Caption := 'Destinatario dei permessi:';

  FGranteeCombo := TcxComboBox.Create(Self);
  // senza csSetCaption il nome non diventa il testo della casella
  FGranteeCombo.ControlStyle := FGranteeCombo.ControlStyle - [csSetCaption];
  FGranteeCombo.Name := 'Destinatario';
  FGranteeCombo.Parent := FTopPanel;
  FGranteeCombo.Left := 176;
  FGranteeCombo.Top := 5;
  FGranteeCombo.Width := 240;
  FGranteeCombo.Properties.Items.Add(DestinatarioPredefinito);
  FGranteeCombo.Text := DestinatarioPredefinito;

  FPages := TcxPageControl.Create(Self);
  FPages.Name := 'Schede';
  FPages.Parent := Self;
  FPages.Align := alClient;

  FPrivilegesTab := TcxTabSheet.Create(Self);
  FPrivilegesTab.Name := 'SchedaPermessi';
  FPrivilegesTab.Caption := 'Permessi concessi';
  FPrivilegesTab.PageControl := FPages;

  FScriptTab := TcxTabSheet.Create(Self);
  FScriptTab.Name := 'SchedaScript';
  FScriptTab.Caption := 'Script';
  FScriptTab.PageControl := FPages;

  FGrid := TzSqlResultGrid.Create(Self);
  FGrid.Name := 'Permessi';
  FGrid.Parent := FPrivilegesTab;
  FGrid.Align := alClient;
  FGrid.SetEditing(False, False, False);

  FEditor := TFrameEditor_Sql.Create(Self);
  FEditor.Name := 'Script';
  FEditor.Parent := FScriptTab;
  FEditor.Align := alClient;
  FEditor.Readonly := False;
  FEditor.Metadata := FEmptyMetadata;

  FPages.ActivePage := FPrivilegesTab;
end;

procedure TzFbSecurityFrame.CreateComponents;
begin
  FTransaction := TFDTransaction.Create(Self);
  FTransaction.Connection := FSession.Database;
  FTransaction.Options.Isolation := xiReadCommitted;
  FTransaction.Options.ReadOnly := True;
  FTransaction.Options.AutoCommit := False;

  FPrivileges := TFDQuery.Create(Self);
  FPrivileges.Connection := FSession.Database;
  FPrivileges.Transaction := FTransaction;
  // tutte le righe prima della conferma: la transazione si chiude subito
  FPrivileges.FetchOptions.Mode := fmAll;
  FPrivileges.UpdateOptions.ReadOnly := True;
  FPrivileges.SQL.Text := TzFbSecurity.GranteePrivilegesSql;
end;

procedure TzFbSecurityFrame.FreeComponents;
begin
  FreeAndNil(FPrivileges);
  FreeAndNil(FTransaction);
end;

// ---------------------------------------------------------------------------
// Proprieta'
// ---------------------------------------------------------------------------

procedure TzFbSecurityFrame.SetSession(const Value: TzFbSession);
begin
  if FSession = Value then
    Exit;

  if not (csDestroying in ComponentState) then
    FGrid.Detach;

  FreeComponents;

  if Assigned(FSession) then
    FSession.RemoveFreeNotification(Self);

  FSession := Value;

  if Assigned(FSession) then
  begin
    FSession.FreeNotification(Self);
    CreateComponents;
  end;

  if csDestroying in ComponentState then
    Exit;

  UpdateEditorMetadata;
  FillGrantees;

  if not CanRefresh then
    Exit;

  // senza META 3.0.0 il frame si apre lo stesso (lo script scritto a mano
  // si esegue): lo dice al registro, la finestra d'errore resta per il
  // comando Refresh chiesto dall'utente
  if Available then
    Refresh
  else
    DoMessage('Il database non ha il package META alla versione 3.0.0: i permessi concessi non si leggono e lo script non si genera.', False);
end;

procedure TzFbSecurityFrame.UpdateEditorMetadata;
begin
  if Assigned(FSession) and Assigned(FSession.Metadata) then
  begin
    FEditor.Metadata := FSession.Metadata;
    FEditor.BuilMetadata;
  end
  else
    FEditor.Metadata := FEmptyMetadata;
end;

procedure TzFbSecurityFrame.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;

  if (Operation = opRemove) and Assigned(FSession) and (AComponent = FSession) then
  begin
    // transazione e dataset stanno sul collegamento che sparisce, il
    // modello dei metadati con la sessione
    if not (csDestroying in ComponentState) then
    begin
      if Assigned(FGrid) then
        FGrid.Detach;

      if Assigned(FEditor) then
        FEditor.Metadata := FEmptyMetadata;
    end;

    FreeComponents;
    FSession := nil;
  end;
end;

// Destinatari proposti: PUBLIC e gli utenti visibili al collegamento. Quello
// scritto resta.
procedure TzFbSecurityFrame.FillGrantees;
var
  Scritto: string;
  Utenti: TzFbUserList;
  Utente: TzFbUser;
begin
  Scritto := FGranteeCombo.Text;

  FGranteeCombo.Properties.Items.BeginUpdate;
  try
    FGranteeCombo.Properties.Items.Clear;
    FGranteeCombo.Properties.Items.Add(DestinatarioPredefinito);

    if Available then
    begin
      Utenti := TzFbUserList.Create(True);
      try
        try
          TzFbSecurity.ReadUsers(FSession, Utenti);

          for Utente in Utenti do
            if (Utente.Name <> '') and (FGranteeCombo.Properties.Items.IndexOf(Utente.Name) < 0) then
              FGranteeCombo.Properties.Items.Add(Utente.Name);
        except
          // senza gli utenti resta PUBLIC e il destinatario si scrive a mano
          on E: Exception do
            DoMessage('Lettura degli utenti non riuscita: ' + E.Message, False);
        end;
      finally
        FreeAndNil(Utenti);
      end;
    end;
  finally
    FGranteeCombo.Properties.Items.EndUpdate;
  end;

  if Trim(Scritto) = '' then
    Scritto := DestinatarioPredefinito;

  FGranteeCombo.Text := Scritto;
end;

function TzFbSecurityFrame.GetGrantee: string;
begin
  Result := UpperCase(Trim(FGranteeCombo.Text));

  if Result = '' then
    Result := DestinatarioPredefinito;
end;

procedure TzFbSecurityFrame.SetGrantee(const Value: string);
begin
  if Trim(Value) = '' then
    FGranteeCombo.Text := DestinatarioPredefinito
  else
    FGranteeCombo.Text := UpperCase(Trim(Value));
end;

// ---------------------------------------------------------------------------
// Messaggi
// ---------------------------------------------------------------------------

procedure TzFbSecurityFrame.DoMessage(const Text: string; const IsError: Boolean);
var
  Host: IzFbHost;
begin
  if Assigned(FOnMessage) then
  begin
    FOnMessage(Self, Text);
    Exit;
  end;

  // senza ascoltatore gli errori si mostrano, gli esiti vanno al registro
  // dell'ospite se c'e'
  if IsError then
  begin
    ConfirmOk(Text, TMsgDlgType.mtError);
    Exit;
  end;

  Host := HostOf(Owner);

  if Assigned(Host) then
    Host.Log('Permessi: ' + Text, llInfo);
end;

// ---------------------------------------------------------------------------
// Permessi concessi
// ---------------------------------------------------------------------------

function TzFbSecurityFrame.Available: Boolean;
begin
  Result := TzFbSecurity.Available(FSession);
end;

function TzFbSecurityFrame.CanRefresh: Boolean;
begin
  Result := Assigned(FSession) and FSession.Connected and Assigned(FPrivileges) and not FBusy;
end;

function TzFbSecurityFrame.Refresh: Boolean;
begin
  Result := False;

  if not CanRefresh then
    Exit;

  if not Available then
  begin
    DoMessage('I permessi si leggono con il package META alla versione 3.0.0 o successiva, che il database non ha.', True);
    Exit;
  end;

  FBusy := True;
  try
    FGrid.Detach;

    try
      FPrivileges.Close;
      FPrivileges.ParamByName('DESTINATARIO').AsString := Grantee;

      if FTransaction.Active then
        FTransaction.Commit;

      FTransaction.StartTransaction;
      try
        FPrivileges.Open;
      finally
        if FTransaction.Active then
          FTransaction.Commit;
      end;

      FGrid.Attach(FPrivileges);
      Result := True;
    except
      on E: Exception do
        DoMessage('Lettura dei permessi non riuscita:' + sLineBreak + E.Message, True);
    end;
  finally
    FBusy := False;
  end;
end;

procedure TzFbSecurityFrame.CloseData;
begin
  FGrid.Detach;

  if Assigned(FPrivileges) then
    FPrivileges.Close;

  if Assigned(FTransaction) and FTransaction.Active then
    FTransaction.Commit;
end;

// ---------------------------------------------------------------------------
// Script
// ---------------------------------------------------------------------------

function TzFbSecurityFrame.CanGenerateScript: Boolean;
begin
  Result := CanRefresh and Available;
end;

function TzFbSecurityFrame.GenerateScript(const Grant: Boolean): Boolean;
var
  Testo: string;
begin
  Result := False;

  if not CanGenerateScript then
    Exit;

  FBusy := True;
  Screen.Cursor := crHourGlass;
  try
    try
      Testo := TzFbSecurity.PrivilegesScript(FSession, Grantee, Grant);
      Result := True;
    except
      on E: Exception do
        DoMessage('Generazione dello script non riuscita:' + sLineBreak + E.Message, True);
    end;
  finally
    Screen.Cursor := crDefault;
    FBusy := False;
  end;

  if not Result then
    Exit;

  FEditor.ClearLog;
  FEditor.SQL := Testo;
  FPages.ActivePage := FScriptTab;
end;

function TzFbSecurityFrame.GenerateGrantScript: Boolean;
begin
  Result := GenerateScript(True);
end;

function TzFbSecurityFrame.GenerateRevokeScript: Boolean;
begin
  Result := GenerateScript(False);
end;

function TzFbSecurityFrame.CanExecuteScript: Boolean;
begin
  Result := CanRefresh and not FEditor.Empty and not FSession.ScriptExecutor.InEsecuzione;
end;

function TzFbSecurityFrame.ExecuteScript: Boolean;
var
  Esito: TzFbEsitoEsecuzione;
  Impostazioni: TzFbImpostazioniEsecuzione;
begin
  Result := False;

  if not CanExecuteScript then
    Exit;

  if not ConfirmOkCancel('Eseguire lo script dei permessi su ' + FSession.Caption + '?' + sLineBreak + 'Cambia chi puo'' fare cosa su tutti gli oggetti del database.',
    TMsgDlgType.mtWarning) then
    Exit;

  FEditor.ClearLog;

  // AUTODDL spento: i permessi entrano tutti insieme o nessuno; non servono
  // conferme intermedie, perche' nessuna istruzione dello script usa cio'
  // che crea quella prima
  Impostazioni := TzFbImpostazioniEsecuzione.Predefinite;
  Impostazioni.AutoDdl := False;

  FBusy := True;
  Screen.Cursor := crHourGlass;
  try
    Esito := FSession.ScriptExecutor.EseguiTesto(FEditor.SQL, '', 1, Impostazioni);
  finally
    Screen.Cursor := crDefault;
    FBusy := False;
  end;

  FEditor.Log.Lines.Add(Format('Istruzioni eseguite: %d - errori: %d (%d ms)', [Esito.Eseguite, Esito.Errori, Esito.Millisecondi]));

  if Esito.Errori > 0 then
  begin
    FEditor.Log.Lines.Add(Format('Primo errore alla riga %d: %s', [Esito.RigaErrore, Esito.TestoErrore]));
    FEditor.Log.Lines.Add('Transazione annullata: resta solo cio'' che lo script aveva gia'' confermato con COMMIT. Gli errori sono di norma i permessi USAGE su una versione di Firebird che non li conosce.');
  end
  else
    DoMessage(Format('Script dei permessi eseguito: %d istruzioni.', [Esito.Eseguite]), False);

  Result := Esito.Errori = 0;

  if Available then
    Refresh;
end;

end.
