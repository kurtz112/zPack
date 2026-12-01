// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit Test.zMsg.NonInterattivo;

// Prove dell'interruttore zMsg.NonInterattivo (console WTServizio, utilita'
// pianificate): con l'interruttore acceso nessuna finestra modale deve aprirsi.
// - falso di norma, cosi' le applicazioni con interfaccia non cambiano;
// - Confirm e i suoi involucri sollevano EDialogoNonInterattivo col testo del
//   messaggio, invece di aprire il dialogo;
// - zSecurityDoLogin restituisce falso senza mostrare la finestra di accesso.
// Ogni prova rimette l'interruttore al valore di partenza anche se fallisce.

interface

uses
  System.SysUtils,
  Vcl.Dialogs,
  DUnitX.TestFramework,
  zMsg;

type
  [TestFixture]
  TTestzMsgNonInterattivo = class
  private
    ValorePrecedente: Boolean;
  public
    [Setup]
    procedure Preparazione;
    [TearDown]
    procedure Ripristino;
    [Test]
    procedure PredefinitoFalso;
    [Test]
    procedure ConfirmSollevaEccezioneConIlTestoDelMessaggio;
    [Test]
    procedure ConfirmOkSollevaEccezione;
    [Test]
    procedure ConfirmOkCancelSollevaEccezione;
    [Test]
    procedure AccessoNonRiuscitoSenzaFinestra;
  end;

implementation

uses
  zSecurityLoginFrm;

{ TTestzMsgNonInterattivo }

procedure TTestzMsgNonInterattivo.Preparazione;
begin
  ValorePrecedente := zMsg.NonInterattivo;
end;

procedure TTestzMsgNonInterattivo.Ripristino;
begin
  zMsg.NonInterattivo := ValorePrecedente;
end;

procedure TTestzMsgNonInterattivo.PredefinitoFalso;
begin
  // il valore all'avvio del programma di test: nessuno lo accende di norma
  Assert.IsFalse(ValorePrecedente, 'L''interruttore deve essere spento di norma');
end;

procedure TTestzMsgNonInterattivo.ConfirmSollevaEccezioneConIlTestoDelMessaggio;
var
  MessaggioEccezione: string;
begin
  zMsg.NonInterattivo := True;
  MessaggioEccezione := '';
  try
    zMsg.Confirm('Vuoi continuare?', [mbYes, mbNo]);
  except
    on E: EDialogoNonInterattivo do
      MessaggioEccezione := E.Message;
  end;
  Assert.Contains(MessaggioEccezione, 'Vuoi continuare?', 'L''eccezione deve riportare il testo del messaggio');
end;

procedure TTestzMsgNonInterattivo.ConfirmOkSollevaEccezione;
begin
  zMsg.NonInterattivo := True;
  Assert.WillRaise(
    procedure
    begin
      zMsg.ConfirmOk('Operazione completata');
    end,
    EDialogoNonInterattivo);
end;

procedure TTestzMsgNonInterattivo.ConfirmOkCancelSollevaEccezione;
begin
  zMsg.NonInterattivo := True;
  Assert.WillRaise(
    procedure
    begin
      zMsg.ConfirmOkCancel('Procedere?');
    end,
    EDialogoNonInterattivo);
end;

procedure TTestzMsgNonInterattivo.AccessoNonRiuscitoSenzaFinestra;
begin
  zMsg.NonInterattivo := True;
  // l'interruttore e' controllato prima di toccare i parametri: bastano valori nulli
  Assert.IsFalse(zSecurityDoLogin(nil, 'utente', 'connessione', nil), 'Senza interfaccia l''accesso interattivo non riesce');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestzMsgNonInterattivo);

end.
