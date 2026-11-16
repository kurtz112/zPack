// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-13
// ---------------------------------------------------------------------------
unit zFb.Connection;

// Connessione a un database Firebird registrato: componente di connessione,
// transazione di lettura e transazione di scrittura, collegamento di driver
// con la libreria client indicata dalla registrazione.
//
// Nasce dalla parte di connessione di zFbExpert.Session per essere usata da
// ogni programma che apre database Firebird (zFbExpert, zFbScript,
// GestyTools...). Non apre finestre e non mostra messaggi: gli errori
// arrivano al chiamante come eccezioni.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.UI.Intf,
  FireDAC.Phys.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Pool,
  FireDAC.Stan.Async,
  FireDAC.Phys,
  FireDAC.Phys.FB,
  FireDAC.Phys.FBDef,
  FireDAC.Phys.IBBase,
  FireDAC.Stan.Param,
  FireDAC.DatS,
  FireDAC.DApt.Intf,
  FireDAC.DApt,
  FireDAC.Comp.DataSet,
  FireDAC.Comp.Client,
  zFbDataSet,
  zFb.Registry;

type
  // Collegamenti di driver condivisi fra le connessioni di un processo.
  //
  // FireDAC ammette un solo TFDPhysFBDriverLink per DriverID. Per consentire
  // connessioni aperte con librerie client diverse se ne tiene uno per
  // ciascuna libreria, con DriverID derivato dal percorso: ogni DriverID
  // corrisponde a un'istanza di driver distinta, e ogni istanza carica la
  // propria copia della libreria (TFDPhysIBDriverBase.Create costruisce il
  // suo TIBLib), quindi fbclient di versioni diverse convivono.
  TzFbDriverLinks = class(TComponent)
  private
    FDriverLinks: TDictionary<string, TFDPhysFBDriverLink>;
    function DriverIDPerLibreria(const ClientLibrary: string): string;
  public
    constructor Create(aOwner: TComponent); override;
    destructor Destroy; override;

    function DriverLinkFor(const ClientLibrary: string; const Embedded: Boolean): TFDPhysFBDriverLink;
  end;

  TzFbConnection = class(TComponent)
  private
    FRegistration: TzFbDatabaseRegistration;
    FDriverLink: TFDPhysFBDriverLink;
    FDatabase: TzFbDatabase;
    FReadTransaction: TzFbTransaction;
    FWriteTransaction: TzFbTransaction;
    FServerVersion: string;
    FOnStateChanged: TNotifyEvent;
    function GetCaption: string;
    function GetConnected: Boolean;
    procedure ApplyConnectionParams;
    procedure CreateComponents(DriverLinks: TzFbDriverLinks);
  protected
    // Richiamati dopo l'apertura e prima della chiusura: le discendenti vi
    // agganciano cio' che dipende dal collegamento (modello dei metadati,
    // versione del package META).
    procedure AfterConnect; virtual;
    procedure BeforeDisconnect; virtual;
    procedure DoStateChanged;
  public
    // La registrazione viene copiata: la connessione non dipende dalla vita
    // dell'oggetto del registro.
    constructor Create(aOwner: TComponent; DriverLinks: TzFbDriverLinks; aRegistration: TzFbDatabaseRegistration); reintroduce;
    destructor Destroy; override;

    procedure Connect;
    procedure Disconnect;

    // DataSet gia' agganciato alla connessione e alla transazione giusta.
    function NewReadDataSet(aOwner: TComponent): TzFbDataSet;
    function NewWriteDataSet(aOwner: TComponent): TzFbDataSet;

    procedure Commit;
    procedure Rollback;

    property Registration: TzFbDatabaseRegistration read FRegistration;
    property Database: TzFbDatabase read FDatabase;

    // Serve ai componenti di servizio (TFDIBBackup, TFDIBRestore, TFDIBConfig):
    // vanno agganciati al collegamento di driver di QUESTA connessione,
    // altrimenti operano con una libreria client diversa da quella con cui
    // il database e' collegato.
    property DriverLink: TFDPhysFBDriverLink read FDriverLink;
    property ReadTransaction: TzFbTransaction read FReadTransaction;
    property WriteTransaction: TzFbTransaction read FWriteTransaction;

    property Connected: Boolean read GetConnected;
    property Caption: string read GetCaption;
    property ServerVersion: string read FServerVersion;

    property OnStateChanged: TNotifyEvent read FOnStateChanged write FOnStateChanged;
  end;

implementation

uses
  System.IOUtils,
  FireDAC.Stan.Util;

{ TzFbDriverLinks }

constructor TzFbDriverLinks.Create(aOwner: TComponent);
begin
  inherited Create(aOwner);

  FDriverLinks := TDictionary<string, TFDPhysFBDriverLink>.Create;
end;

destructor TzFbDriverLinks.Destroy;
begin
  // i TFDPhysFBDriverLink appartengono a questo componente e vengono
  // liberati da inherited: il dizionario tiene solo i riferimenti
  FreeAndNil(FDriverLinks);

  inherited;
end;

function TzFbDriverLinks.DriverIDPerLibreria(const ClientLibrary: string): string;
var
  Base: string;
  Carattere: Char;
  Progressivo: Integer;
  Candidato: string;
  DriverLink: TFDPhysFBDriverLink;
  Occupato: Boolean;
begin
  // identificativo leggibile, derivato dal nome del file della libreria:
  // in diagnostica e nei messaggi di errore FireDAC riporta il DriverID, e
  // "FB_FBCLIENT50" dice quale libreria e' in gioco, "FB_2" no
  Base := '';

  for Carattere in UpperCase(TPath.GetFileNameWithoutExtension(ClientLibrary)) do
    if CharInSet(Carattere, ['A' .. 'Z', '0' .. '9']) then
      Base := Base + Carattere;

  if Base = '' then
    Base := 'CLI';

  Base := 'FB_' + Base;

  Candidato := Base;
  Progressivo := 1;

  repeat
    Occupato := False;

    for DriverLink in FDriverLinks.Values do
      if SameText(DriverLink.DriverID, Candidato) then
      begin
        Occupato := True;
        Break;
      end;

    if not Occupato then
      Exit(Candidato);

    Inc(Progressivo);
    Candidato := Base + '_' + Progressivo.ToString;
  until False;
end;

function TzFbDriverLinks.DriverLinkFor(const ClientLibrary: string; const Embedded: Boolean): TFDPhysFBDriverLink;
var
  Chiave: string;
  DriverLink: TFDPhysFBDriverLink;
begin
  Chiave := UpperCase(ClientLibrary) + '|' + BoolToStr(Embedded, True);

  if FDriverLinks.TryGetValue(Chiave, Result) then
    Exit;

  DriverLink := TFDPhysFBDriverLink.Create(Self);

  // Il primo collegamento lascia il DriverID vuoto: ActualDriverID vale
  // allora BaseDriverID, cioe' 'FB', e configura il driver Firebird di
  // fabbrica. Gli altri ne ricevono uno proprio. Due TFDPhysFBDriverLink con
  // lo stesso DriverID si sovrascrivono a vicenda senza segnalare nulla.
  if FDriverLinks.Count > 0 then
    DriverLink.DriverID := DriverIDPerLibreria(ClientLibrary);

  DriverLink.VendorLib := ClientLibrary;
  DriverLink.Embedded := Embedded;

  FDriverLinks.Add(Chiave, DriverLink);

  Result := DriverLink;
end;

{ TzFbConnection }

constructor TzFbConnection.Create(aOwner: TComponent; DriverLinks: TzFbDriverLinks; aRegistration: TzFbDatabaseRegistration);
begin
  inherited Create(aOwner);

  Assert(Assigned(DriverLinks));

  FRegistration := TzFbDatabaseRegistration.Create;
  FRegistration.Assign(aRegistration);

  CreateComponents(DriverLinks);
end;

destructor TzFbConnection.Destroy;
begin
  Disconnect;

  FreeAndNil(FRegistration);

  inherited;
end;

procedure TzFbConnection.CreateComponents(DriverLinks: TzFbDriverLinks);
begin
  FDriverLink := DriverLinks.DriverLinkFor(FRegistration.ClientLibrary, FRegistration.Embedded);

  FDatabase := TzFbDatabase.Create(Self);
  FDatabase.LoginPrompt := False;

  FReadTransaction := TzFbTransaction.Create(Self);
  FReadTransaction.Connection := FDatabase;
  FReadTransaction.Options.Isolation := xiReadCommitted;
  FReadTransaction.Options.ReadOnly := True;
  FReadTransaction.Options.AutoCommit := False;

  FWriteTransaction := TzFbTransaction.Create(Self);
  FWriteTransaction.Connection := FDatabase;
  FWriteTransaction.Options.Isolation := xiReadCommitted;
  FWriteTransaction.Options.ReadOnly := False;
  FWriteTransaction.Options.AutoCommit := False;

  FDatabase.Transaction := FReadTransaction;
  FDatabase.UpdateTransaction := FWriteTransaction;
end;

procedure TzFbConnection.ApplyConnectionParams;
begin
  FDatabase.Params.Clear;

  // ActualDriverID e non DriverID: il collegamento di fabbrica ha DriverID
  // vuoto e va identificato con 'FB'
  FDatabase.Params.Add('DriverID=' + FDriverLink.ActualDriverID);
  FDatabase.Params.Add('Database=' + FRegistration.DatabaseName);
  FDatabase.Params.Add('User_Name=' + FRegistration.UserName);
  FDatabase.Params.Add('Password=' + FRegistration.Password);
  FDatabase.Params.Add('CharacterSet=' + FRegistration.Charset);

  if FRegistration.Role <> '' then
    FDatabase.Params.Add('RoleName=' + FRegistration.Role);

  if FRegistration.Embedded then
    FDatabase.Params.Add('Protocol=Local')
  else
  begin
    FDatabase.Params.Add('Protocol=TCPIP');
    FDatabase.Params.Add('Server=' + FRegistration.ServerName);
    FDatabase.Params.Add('Port=' + FRegistration.Port.ToString);
  end;
end;

procedure TzFbConnection.Connect;
begin
  if FDatabase.Connected then
    Exit;

  ApplyConnectionParams;

  FDatabase.Connected := True;

  // ServerVersion e' un TFDVersion (UInt64: 50000 = 5.0), non una stringa;
  // la forma leggibile si ottiene con FDVerInt2Str. L'interfaccia dei
  // metadati e' disponibile solo a connessione aperta.
  FServerVersion := FDVerInt2Str(FDatabase.ConnectionMetaDataIntf.ServerVersion);

  AfterConnect;

  DoStateChanged;
end;

procedure TzFbConnection.Disconnect;
begin
  if not Assigned(FDatabase) then
    Exit;

  if not FDatabase.Connected then
    Exit;

  BeforeDisconnect;

  // la transazione di scrittura viene chiusa in modo esplicito: lasciarla
  // aperta alla disconnessione lascia le modifiche non confermate senza
  // che l'utente veda un errore
  if FWriteTransaction.Active then
    FWriteTransaction.Rollback;

  if FReadTransaction.Active then
    FReadTransaction.Rollback;

  FDatabase.Connected := False;

  DoStateChanged;
end;

procedure TzFbConnection.AfterConnect;
begin
  // ridefinita dalle discendenti
end;

procedure TzFbConnection.BeforeDisconnect;
begin
  // ridefinita dalle discendenti
end;

procedure TzFbConnection.DoStateChanged;
begin
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self);
end;

function TzFbConnection.GetConnected: Boolean;
begin
  Result := Assigned(FDatabase) and FDatabase.Connected;
end;

function TzFbConnection.GetCaption: string;
begin
  Result := FRegistration.DisplayName;
end;

function TzFbConnection.NewReadDataSet(aOwner: TComponent): TzFbDataSet;
begin
  Result := TzFbDataSet.Create(aOwner);
  Result.Connection := FDatabase;
  Result.Transaction := FReadTransaction;
  Result.UpdateTransaction := FWriteTransaction;
end;

function TzFbConnection.NewWriteDataSet(aOwner: TComponent): TzFbDataSet;
begin
  Result := TzFbDataSet.Create(aOwner);
  Result.Connection := FDatabase;
  Result.Transaction := FWriteTransaction;
  Result.UpdateTransaction := FWriteTransaction;
end;

procedure TzFbConnection.Commit;
begin
  if FWriteTransaction.Active then
    FWriteTransaction.Commit;
end;

procedure TzFbConnection.Rollback;
begin
  if FWriteTransaction.Active then
    FWriteTransaction.Rollback;
end;

end.
