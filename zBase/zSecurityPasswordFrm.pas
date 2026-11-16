unit zSecurityPasswordFrm;

interface

uses
  SysUtils,
  vcl.StdCtrls,
  vcl.Controls,
  vcl.Dialogs,
  vcl.Forms,
  Classes;

type
  TPasswordChangedFunc = TFunc<string, string, boolean>;

  TzSecurityPasswordForm = class(TForm)
    OldPswdLabel: TLabel;
    OldPswd: TEdit;
    NewPswdLabel: TLabel;
    NewPswd: TEdit;
    ConfirmLabel: TLabel;
    ConfirmNewPswd: TEdit;
    OkBtn: TButton;
    CancelBtn: TButton;
    procedure OkBtnClick(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure PswdChange(Sender: TObject);
  private
    { Private declarations }
    FAttempt: Integer;
    FEnableEmpty: boolean;
    procedure ClearEdits;
    procedure OkEnabled;
  protected
    OldPassword: string;
    NewPassword: string;
    PasswordChangedFunc: TPasswordChangedFunc;
  public
    { Public declarations }
    AttemptNumber: Integer;
    LoginName: string;
    function PasswordChange(const aOldPassword: string; aPasswordChangedFunc: TPasswordChangedFunc): boolean;
  end;

function zSecurityPasswordChange(const OldPassword: string; PasswordChangedFunc: TPasswordChangedFunc): boolean;

implementation

uses
  zMsg;

{$R *.DFM}

function zSecurityPasswordChange(const OldPassword: string; PasswordChangedFunc: TPasswordChangedFunc): boolean;
var
  zSecurityPasswordForm: TzSecurityPasswordForm;
begin
  Assert(Assigned(PasswordChangedFunc));

  zSecurityPasswordForm := TzSecurityPasswordForm.Create(Application);
  try
    Result := zSecurityPasswordForm.PasswordChange(OldPassword, PasswordChangedFunc);
  finally
    FreeAndNil(zSecurityPasswordForm);
  end;
end;

{ TIBXChPswdForm }

procedure TzSecurityPasswordForm.FormCreate(Sender: TObject);
begin
  AttemptNumber := 3;
  OldPswd.MaxLength := 50;
  NewPswd.MaxLength := 50;
  ConfirmNewPswd.MaxLength := 50;
  PasswordChangedFunc := nil;
end;

procedure TzSecurityPasswordForm.ClearEdits;
begin
  OldPswd.Text := '';
  NewPswd.Text := '';
  ConfirmNewPswd.Text := '';
  OkBtn.Enabled := FEnableEmpty;
end;

procedure TzSecurityPasswordForm.OkEnabled;
begin
  OkBtn.Enabled := FEnableEmpty or ((OldPswd.Text <> '') and (NewPswd.Text <> '') and (ConfirmNewPswd.Text <> ''));
end;

procedure TzSecurityPasswordForm.OkBtnClick(Sender: TObject);
type
  TChangePasswordError = (peMismatch, peConfirm, peOther);
var
  Ok: boolean;
  Error: TChangePasswordError;
begin
  Ok := False;
  Inc(FAttempt);
  try
    if not(FAttempt > AttemptNumber) then
    begin
      Error := peOther;

      // 2026-11-01 (DIV-ACC-3): fino a qui una conferma diversa impostava
      // l'errore ma non fermava il cambio, e la password diventava quella
      // del campo "Nuova password" anche con un errore di battitura.
      // La vecchia password si confronta distinguendo maiuscole e minuscole
      // (prima SameText): e' quella digitata all'accesso (DIV-ACC-7).
      if NewPswd.Text <> ConfirmNewPswd.Text then
        Error := peConfirm
      else
        if OldPswd.Text <> OldPassword then
          Error := peMismatch;

      if Error <> peOther then
      begin
        Ok := False;
      end
      else
      begin
        NewPassword := NewPswd.Text;
        Ok := true;
      end;

      if Ok then
        Ok := PasswordChangedFunc(OldPassword, NewPassword);

      if Ok then
        ConfirmOk('Password modificata')
      else
        case Error of
          peConfirm:
            ConfirmOk('La conferma non coincide con la nuova password', mtError);
          peMismatch:
            ConfirmOk('Password errata', mtError);
        else
          ConfirmOk('Password NON modificata', mtError);
        end;

      // 2026-11-01 (DIV-ACC-12): all'ultimo tentativo la finestra si chiude
      // dicendolo; prima restava aperta e la conferma successiva la chiudeva
      // come annullata senza messaggio.
      if (not Ok) and (FAttempt >= AttemptNumber) then
        ConfirmOk('Troppi tentativi: la password non e'' stata modificata', mtError);
    end;
  finally
    if Ok then
      ModalResult := mrOk
    else
    begin
      if FAttempt >= AttemptNumber then
        ModalResult := mrCancel
      else
        ModalResult := mrNone;
    end;
  end;
end;

procedure TzSecurityPasswordForm.FormShow(Sender: TObject);
begin
  ClearEdits;
end;

procedure TzSecurityPasswordForm.PswdChange(Sender: TObject);
begin
  OkEnabled;
end;

function TzSecurityPasswordForm.PasswordChange(const aOldPassword: string; aPasswordChangedFunc: TPasswordChangedFunc): boolean;
begin
  NewPassword := '';
  OldPassword := aOldPassword;
  PasswordChangedFunc := aPasswordChangedFunc;
  Result := ShowModal = mrOk;
end;

end.
