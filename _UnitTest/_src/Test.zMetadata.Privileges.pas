// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit Test.zMetadata.Privileges;

// Test DUnitX del modello dei permessi (fase 1 del compare completo di
// zFbExpert, lavoro OUT\20261125-archivio-script-dml\zFbExpert-compare):
// - TzmdPrivileges di zMetadata: chiave senza opzione ne' concedente,
//   ricerca che segue aggiunte ed eliminazioni, doppioni di concedenti
//   diversi, copia indipendente;
// - TzmdPrivilegeScript di zMetadata.Privileges: differenze fra due insiemi
//   (mancanti, in piu', opzione aggiunta o tolta, filtro) e testo delle
//   istruzioni GRANT e REVOKE raggruppate come le scrive IBExpert.
// Modelli costruiti in memoria: niente Firebird.

interface

uses
  System.SysUtils,
  System.Classes,
  DUnitX.TestFramework,
  zMetadata,
  zMetadata.Privileges;

type
  [TestFixture]
  TTestPrivilegiModello = class
  public
    [Test]
    procedure Chiave_IgnoraOpzioneEConcedente;
    [Test]
    procedure Ricerca_SegueAggiunteEdEliminazioni;
    [Test]
    procedure Ricerca_DoppioniPrendeOpzionePiuAlta;
    [Test]
    procedure Copia_IndipendenteConLoaded;
    [Test]
    procedure Modello_ClearSvuotaIPermessi;
  end;

  [TestFixture]
  TTestPrivilegiScript = class
  private
    FCurrent: TzmdPrivileges;
    FTarget: TzmdPrivileges;
    FChanges: TzmdPrivilegeChanges;
    FLines: TStringList;
    function Script: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Confronto_UgualiNessunaIstruzione;
    [Test]
    procedure Confronto_MancanteDaConcedere;
    [Test]
    procedure Confronto_InPiuDaRevocare;
    [Test]
    procedure Confronto_OpzioneAggiuntaConGrant;
    [Test]
    procedure Confronto_OpzioneTolta;
    [Test]
    procedure Confronto_ConcedenteDiversoNonConta;
    [Test]
    procedure Confronto_FiltroEscludeDaiDueLati;
    [Test]
    procedure Confronto_DominiNonSiScrivono;

    [Test]
    procedure Testo_PermessiRaggruppatiNellOrdineDiIBExpert;
    [Test]
    procedure Testo_OpzioneSeparaIGruppi;
    [Test]
    procedure Testo_TipoDelDestinatario;
    [Test]
    procedure Testo_TipiDiOggetto;
    [Test]
    procedure Testo_PermessiSuColonne;
    [Test]
    procedure Testo_RevocaDellaSolaOpzione;
    [Test]
    procedure Testo_Ruoli;
    [Test]
    procedure Testo_NomiFraVirgolette;
    [Test]
    procedure Testo_OrdineRevokePoiGrant;
  end;

implementation

const
  Utente = TzmdPrivilegeScript.gtUser;

// ---------------------------------------------------------------------------
// TTestPrivilegiModello
// ---------------------------------------------------------------------------

procedure TTestPrivilegiModello.Chiave_IgnoraOpzioneEConcedente;
var
  Permessi: TzmdPrivileges;
  Primo, Secondo: TzmdPrivilege;
begin
  Permessi := TzmdPrivileges.Create;
  try
    Primo := Permessi.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0, 'SYSDBA');
    Secondo := Permessi.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 1, 'ALTRO');
    Assert.AreEqual(Primo.Key, Secondo.Key);

    Secondo.Privilege := 'I';
    Assert.AreNotEqual(Primo.Key, Secondo.Key);
  finally
    FreeAndNil(Permessi);
  end;
end;

procedure TTestPrivilegiModello.Ricerca_SegueAggiunteEdEliminazioni;
var
  Permessi: TzmdPrivileges;
  Permesso: TzmdPrivilege;
  Chiave: string;
begin
  Permessi := TzmdPrivileges.Create;
  try
    Permesso := Permessi.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0);
    Chiave := Permesso.Key;
    Assert.AreSame(Permesso, Permessi.Find(Chiave));

    Permessi.Delete(0);
    Assert.IsNull(Permessi.Find(Chiave));

    Permesso := Permessi.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0);
    Assert.AreSame(Permesso, Permessi.Find(Chiave));
  finally
    FreeAndNil(Permessi);
  end;
end;

procedure TTestPrivilegiModello.Ricerca_DoppioniPrendeOpzionePiuAlta;
var
  Permessi: TzmdPrivileges;
  ConOpzione: TzmdPrivilege;
begin
  Permessi := TzmdPrivileges.Create;
  try
    Permessi.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 0, 'SYSDBA');
    ConOpzione := Permessi.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 1, 'ALTRO');
    Permessi.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 0, 'TERZO');

    Assert.AreSame(ConOpzione, Permessi.Find(ConOpzione.Key));
  finally
    FreeAndNil(Permessi);
  end;
end;

procedure TTestPrivilegiModello.Copia_IndipendenteConLoaded;
var
  Origine, Copia: TzmdPrivileges;
begin
  Origine := TzmdPrivileges.Create;
  Copia := TzmdPrivileges.Create;
  try
    Origine.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0);
    Origine.Loaded := True;

    Copia.AssignFrom(Origine);
    Assert.AreEqual(1, Copia.Count);
    Assert.IsTrue(Copia.Loaded);
    Assert.AreNotSame(Origine[0], Copia[0]);

    Copia[0].Privilege := 'I';
    Assert.AreEqual('S', Origine[0].Privilege);
  finally
    FreeAndNil(Copia);
    FreeAndNil(Origine);
  end;
end;

procedure TTestPrivilegiModello.Modello_ClearSvuotaIPermessi;
var
  Modello: TzMetadata;
begin
  Modello := TzMetadata.Create(nil);
  try
    Modello.Privileges.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0);
    Modello.Privileges.Loaded := True;

    Modello.Clear;
    Assert.AreEqual(0, Modello.Privileges.Count);
    Assert.IsFalse(Modello.Privileges.Loaded);
  finally
    FreeAndNil(Modello);
  end;
end;

// ---------------------------------------------------------------------------
// TTestPrivilegiScript
// ---------------------------------------------------------------------------

procedure TTestPrivilegiScript.Setup;
begin
  FCurrent := TzmdPrivileges.Create;
  FTarget := TzmdPrivileges.Create;
  FChanges := TzmdPrivilegeChanges.Create;
  FLines := TStringList.Create;
end;

procedure TTestPrivilegiScript.TearDown;
begin
  FreeAndNil(FLines);
  FreeAndNil(FChanges);
  FreeAndNil(FTarget);
  FreeAndNil(FCurrent);
end;

function TTestPrivilegiScript.Script: string;
begin
  FLines.Clear;
  TzmdPrivilegeScript.Compare(FCurrent, FTarget, FChanges);
  TzmdPrivilegeScript.ChangesStatements(FChanges, FLines);
  Result := TrimRight(FLines.Text);
end;

procedure TTestPrivilegiScript.Confronto_UgualiNessunaIstruzione;
begin
  FCurrent.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0);
  FTarget.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0);

  Assert.AreEqual('', Script);
  Assert.IsTrue(FChanges.IsEmpty);
end;

procedure TTestPrivilegiScript.Confronto_MancanteDaConcedere;
begin
  FTarget.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0);

  Assert.AreEqual('GRANT SELECT ON T TO PUBLIC;', Script);
  Assert.AreEqual(1, FChanges.ToGrant.Count);
end;

procedure TTestPrivilegiScript.Confronto_InPiuDaRevocare;
begin
  FCurrent.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'D', 0);

  Assert.AreEqual('REVOKE DELETE ON T FROM PUBLIC;', Script);
  Assert.AreEqual(1, FChanges.ToRevoke.Count);
end;

procedure TTestPrivilegiScript.Confronto_OpzioneAggiuntaConGrant;
begin
  FCurrent.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 0);
  FTarget.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 1);

  Assert.AreEqual('GRANT SELECT ON T TO U1 WITH GRANT OPTION;', Script);
  Assert.AreEqual(0, FChanges.ToRevoke.Count);
end;

procedure TTestPrivilegiScript.Confronto_OpzioneTolta;
begin
  FCurrent.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 1);
  FTarget.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 0);

  Assert.AreEqual('REVOKE GRANT OPTION FOR SELECT ON T FROM U1;', Script);
  Assert.AreEqual(1, FChanges.ToRevokeOption.Count);
  Assert.AreEqual(0, FChanges.ToRevoke.Count);
end;

procedure TTestPrivilegiScript.Confronto_ConcedenteDiversoNonConta;
begin
  FCurrent.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0, 'SYSDBA');
  FTarget.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0, 'ALTRO');
  FTarget.AddPrivilege('T', 0, '', 'PUBLIC', Utente, 'S', 0, 'TERZO');

  Assert.AreEqual('', Script);
end;

procedure TTestPrivilegiScript.Confronto_FiltroEscludeDaiDueLati;
begin
  FCurrent.AddPrivilege('VECCHIA', 0, '', 'PUBLIC', Utente, 'S', 0);
  FTarget.AddPrivilege('NUOVA', 0, '', 'PUBLIC', Utente, 'S', 0);
  FTarget.AddPrivilege('ALTRA', 0, '', 'PUBLIC', Utente, 'S', 0);

  TzmdPrivilegeScript.Compare(FCurrent, FTarget, FChanges,
    function(Privilege: TzmdPrivilege): Boolean
    begin
      Result := Privilege.ObjectName <> 'VECCHIA';
    end);

  Assert.AreEqual(0, FChanges.ToRevoke.Count);
  Assert.AreEqual(2, FChanges.ToGrant.Count);
end;

procedure TTestPrivilegiScript.Confronto_DominiNonSiScrivono;
begin
  FTarget.AddPrivilege('D_IMPORTO', TzmdPrivilegeScript.otDomain, '', 'PUBLIC', Utente, 'G', 0);
  FTarget.AddPrivilege('UTF8', TzmdPrivilegeScript.otCharacterSet, '', 'PUBLIC', Utente, 'G', 0);
  FTarget.AddPrivilege('UNICODE_CI', TzmdPrivilegeScript.otCollation, '', 'PUBLIC', Utente, 'G', 0);

  Assert.AreEqual('', Script);
end;

procedure TTestPrivilegiScript.Testo_PermessiRaggruppatiNellOrdineDiIBExpert;
begin
  // inseriti in disordine: l'istruzione li elenca nell'ordine di IBExpert
  FTarget.AddPrivilege('T', 0, '', 'SYSDBA', Utente, 'R', 1);
  FTarget.AddPrivilege('T', 0, '', 'SYSDBA', Utente, 'D', 1);
  FTarget.AddPrivilege('T', 0, '', 'SYSDBA', Utente, 'S', 1);
  FTarget.AddPrivilege('T', 0, '', 'SYSDBA', Utente, 'U', 1);
  FTarget.AddPrivilege('T', 0, '', 'SYSDBA', Utente, 'I', 1);

  Assert.AreEqual('GRANT SELECT, INSERT, UPDATE, DELETE, REFERENCES ON T TO SYSDBA WITH GRANT OPTION;', Script);
end;

procedure TTestPrivilegiScript.Testo_OpzioneSeparaIGruppi;
begin
  FTarget.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 1);
  FTarget.AddPrivilege('T', 0, '', 'U1', Utente, 'I', 0);

  Assert.AreEqual('GRANT INSERT ON T TO U1;' + sLineBreak + 'GRANT SELECT ON T TO U1 WITH GRANT OPTION;', Script);
end;

procedure TTestPrivilegiScript.Testo_TipoDelDestinatario;
begin
  FTarget.AddPrivilege('A', 0, '', 'P', TzmdPrivilegeScript.gtProcedure, 'S', 0);
  FTarget.AddPrivilege('B', 0, '', 'TR', TzmdPrivilegeScript.gtTrigger, 'S', 0);
  FTarget.AddPrivilege('C', 0, '', 'V', TzmdPrivilegeScript.gtView, 'S', 0);
  FTarget.AddPrivilege('D', 0, '', 'F', TzmdPrivilegeScript.gtFunction, 'S', 0);
  FTarget.AddPrivilege('E', 0, '', 'PK', TzmdPrivilegeScript.gtPackage, 'S', 0);
  FTarget.AddPrivilege('F', 0, '', 'R', TzmdPrivilegeScript.gtRole, 'S', 0);

  Assert.AreEqual( //
    'GRANT SELECT ON A TO PROCEDURE P;' + sLineBreak + //
    'GRANT SELECT ON B TO TRIGGER TR;' + sLineBreak + //
    'GRANT SELECT ON C TO VIEW V;' + sLineBreak + //
    'GRANT SELECT ON D TO FUNCTION F;' + sLineBreak + //
    'GRANT SELECT ON E TO PACKAGE PK;' + sLineBreak + //
    'GRANT SELECT ON F TO ROLE R;', Script);
end;

procedure TTestPrivilegiScript.Testo_TipiDiOggetto;
begin
  FTarget.AddPrivilege('A_PROC', TzmdPrivilegeScript.otProcedure, '', 'PUBLIC', Utente, 'X', 0);
  FTarget.AddPrivilege('B_FUNC', TzmdPrivilegeScript.otFunction, '', 'PUBLIC', Utente, 'X', 0);
  FTarget.AddPrivilege('C_PACK', TzmdPrivilegeScript.otPackage, '', 'PUBLIC', Utente, 'X', 0);
  FTarget.AddPrivilege('D_GEN', TzmdPrivilegeScript.otGenerator, '', 'PUBLIC', Utente, 'G', 0);
  FTarget.AddPrivilege('E', TzmdPrivilegeScript.otException, '', 'P', TzmdPrivilegeScript.gtProcedure, 'G', 0);

  Assert.AreEqual( //
    'GRANT EXECUTE ON PROCEDURE A_PROC TO PUBLIC;' + sLineBreak + //
    'GRANT EXECUTE ON FUNCTION B_FUNC TO PUBLIC;' + sLineBreak + //
    'GRANT EXECUTE ON PACKAGE C_PACK TO PUBLIC;' + sLineBreak + //
    'GRANT USAGE ON SEQUENCE D_GEN TO PUBLIC;' + sLineBreak + //
    'GRANT USAGE ON EXCEPTION E TO PROCEDURE P;', Script);
end;

procedure TTestPrivilegiScript.Testo_PermessiSuColonne;
begin
  FTarget.AddPrivilege('T', 0, 'NOME', 'U1', Utente, 'U', 0);
  FTarget.AddPrivilege('T', 0, 'CODICE', 'U1', Utente, 'U', 0);
  FTarget.AddPrivilege('T', 0, 'CODICE', 'U1', Utente, 'R', 0);
  FTarget.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 0);

  Assert.AreEqual( //
    'GRANT SELECT ON T TO U1;' + sLineBreak + //
    'GRANT UPDATE (CODICE, NOME) ON T TO U1;' + sLineBreak + //
    'GRANT REFERENCES (CODICE) ON T TO U1;', Script);
end;

procedure TTestPrivilegiScript.Testo_RevocaDellaSolaOpzione;
begin
  FTarget.AddPrivilege('T', 0, '', 'U1', Utente, 'S', 1);
  FTarget.AddPrivilege('T', 0, '', 'U1', Utente, 'I', 1);

  FLines.Clear;
  TzmdPrivilegeScript.RevokeStatements(FTarget, FLines, True);
  Assert.AreEqual('REVOKE GRANT OPTION FOR SELECT, INSERT ON T FROM U1;', TrimRight(FLines.Text));

  FLines.Clear;
  TzmdPrivilegeScript.RevokeStatements(FTarget, FLines, False);
  Assert.AreEqual('REVOKE SELECT, INSERT ON T FROM U1;', TrimRight(FLines.Text));
end;

procedure TTestPrivilegiScript.Testo_Ruoli;
begin
  FTarget.AddPrivilege('AMMINISTRATORI', TzmdPrivilegeScript.otRole, '', 'U1', Utente, 'M', 2);
  Assert.AreEqual('GRANT AMMINISTRATORI TO U1 WITH ADMIN OPTION;', Script);

  FLines.Clear;
  TzmdPrivilegeScript.RevokeStatements(FTarget, FLines, True);
  Assert.AreEqual('REVOKE ADMIN OPTION FOR AMMINISTRATORI FROM U1;', TrimRight(FLines.Text));

  FLines.Clear;
  TzmdPrivilegeScript.RevokeStatements(FTarget, FLines, False);
  Assert.AreEqual('REVOKE AMMINISTRATORI FROM U1;', TrimRight(FLines.Text));
end;

procedure TTestPrivilegiScript.Testo_NomiFraVirgolette;
begin
  FTarget.AddPrivilege('Tabella Mista', 0, 'campo', 'utente', Utente, 'U', 0);

  Assert.AreEqual('GRANT UPDATE ("campo") ON "Tabella Mista" TO "utente";', Script);
end;

procedure TTestPrivilegiScript.Testo_OrdineRevokePoiGrant;
begin
  FCurrent.AddPrivilege('A', 0, '', 'PUBLIC', Utente, 'D', 0);
  FCurrent.AddPrivilege('B', 0, '', 'U1', Utente, 'S', 1);
  FTarget.AddPrivilege('B', 0, '', 'U1', Utente, 'S', 0);
  FTarget.AddPrivilege('C', 0, '', 'PUBLIC', Utente, 'S', 0);

  Assert.AreEqual( //
    'REVOKE DELETE ON A FROM PUBLIC;' + sLineBreak + //
    'REVOKE GRANT OPTION FOR SELECT ON B FROM U1;' + sLineBreak + //
    'GRANT SELECT ON C TO PUBLIC;', Script);
end;

initialization

TDUnitX.RegisterTestFixture(TTestPrivilegiModello);
TDUnitX.RegisterTestFixture(TTestPrivilegiScript);

end.
