// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit zFb.Registry;

// Modifica (2026-11-26, rilascio 005): ogni registrazione ha un
// identificativo ("id" nel file) e puo' indicare il suo database MASTER di
// confronto ("compareMaster", l'identificativo di un'altra registrazione),
// come in IBExpert: il confronto dei metadati lo preimposta. L'identificativo
// regge un master rinominato o spostato. Un registro scritto prima non li ha:
// gli identificativi nascono alla lettura e restano al primo salvataggio.

// Registro dei database: elenco dei collegamenti salvati, con lettura e
// scrittura su file JSON.
//
// Nasce da zFbExpert.Registry per essere usato da ogni programma che tiene un
// elenco di database Firebird (zFbExpert, GestyTools, zFbScript...): il nome
// dell'applicazione decide la cartella predefinita in %APPDATA%, e il
// percorso del file si può sostituire da riga di comando con
// --registro <file>, così un banco di prova lavora su un registro proprio
// senza toccare quello dell'utente.
//
// Cartelle (dal 2026-11-14): i database si raggruppano in cartelle annidabili,
// ognuna con nome, icona e colore, come in IBExpert. L'icona è il percorso di
// un file (.ico, .png, .svg, .bmp, o un .exe/.dll da cui prenderla, per farla
// puntare all'icona del prodotto) oppure, come nei registri scritti prima, il
// nome di un file svg della lista unica dx.Immagini, senza estensione. Una registrazione indica la
// sua cartella con l'identificativo della cartella, non con il nome: una
// cartella rinominata non perde i suoi database. Un registro scritto prima
// delle cartelle si legge senza cambiamenti (tutti i database alla radice), e
// una cartella sconosciuta riporta il database alla radice invece di perderlo.
//
// Formato del file:
//   { "folders": [ { "id": "{GUID}", "name": "Clienti", "icon": "bo_folder" o un percorso,
//       "color": "#3F51B5", "expanded": true, "folders": [ ... ] } ],
//     "databases": [ { "alias": "...", "server": "localhost", "port": 3050,
//     "database": "...", "user": "SYSDBA", "charset": "UTF8",
//     "clientLibrary": "", "embedded": false, "role": "",
//     "folder": "{GUID}", "id": "{GUID}", "compareMaster": "{GUID}",
//     "password": "<CryptProtectData in Base64>" } ] }

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.Generics.Collections;

type
  TzFbDatabaseFolder = class;

  TzFbDatabaseFolderList = TObjectList<TzFbDatabaseFolder>;

  // Cartella del registro. Le sottocartelle appartengono alla cartella; i
  // database no: stanno nell'elenco del registro e guardano la cartella.
  TzFbDatabaseFolder = class(TPersistent)
  public const
    // icona usata quando la cartella non ne indica una
    IconaPredefinita = 'bo_folder';
  private
    FId: string;
    FName: string;
    FImageName: string;
    FColor: TColor;
    FExpanded: Boolean;
    FParent: TzFbDatabaseFolder;
    FFolders: TzFbDatabaseFolderList;
    function GetPath: string;
    function GetEffectiveColor: TColor;
    function GetEffectiveImageName: string;
  public
    constructor Create;
    destructor Destroy; override;

    // copia nome, icona e colore: non l'identificativo né il contenuto
    procedure Assign(Source: TPersistent); override;

    // True se la cartella è Other o sta dentro Other, a qualunque livello
    function IsInside(Other: TzFbDatabaseFolder): Boolean;

    // True se il nome dell'icona è il percorso di un file e non il nome di
    // un'icona della lista: contiene una barra o i due punti dell'unità
    class function IsImageFile(const aImageName: string): Boolean;

    property Id: string read FId;
    property Parent: TzFbDatabaseFolder read FParent;
    property Folders: TzFbDatabaseFolderList read FFolders;
    // "Clienti / Gesty": per gli elenchi in cui le cartelle stanno in fila
    property Path: string read GetPath;
    // colore della cartella o, se non ne ha, della prima cartella che la
    // contiene e ne ha uno; TColors.SysNone se nessuna
    property EffectiveColor: TColor read GetEffectiveColor;
    property EffectiveImageName: string read GetEffectiveImageName;
    // nodo aperto nell'albero, ricordato fra un avvio e l'altro
    property Expanded: Boolean read FExpanded write FExpanded;
  published
    property Name: string read FName write FName;
    // percorso di un file di immagine o di programma, oppure nome di un svg
    // di dx.Immagini senza estensione (IsImageFile li distingue); vuoto =
    // icona predefinita
    property ImageName: string read FImageName write FImageName;
    // TColors.SysNone = nessun colore
    property Color: TColor read FColor write FColor;
  end;

  // Parametri di un singolo database registrato.
  // Discende da TPersistent con proprieta' pubblicate: una finestra di
  // registrazione la può mostrare con un TcxRTTIInspector senza layout.
  TzFbDatabaseRegistration = class(TPersistent)
  private
    FAlias: string;
    FServerName: string;
    FPort: Integer;
    FDatabaseName: string;
    FUserName: string;
    FPassword: string;
    FCharset: string;
    FClientLibrary: string;
    FEmbedded: Boolean;
    FSavePassword: Boolean;
    FRole: string;
    FFolder: TzFbDatabaseFolder;
    FId: string;
    FCompareMasterId: string;
    function GetDisplayName: string;
  public
    constructor Create;
    // copia anche la cartella e il master di confronto, non l'identificativo:
    // la finestra di registrazione lavora su una copia e la riassegna
    // all'originale
    procedure Assign(Source: TPersistent); override;

    property Id: string read FId;
    // identificativo della registrazione che fa da master nel confronto dei
    // metadati; vuoto = nessuno
    property CompareMasterId: string read FCompareMasterId write FCompareMasterId;

    // Due registrazioni indicano lo stesso database quando coincidono
    // server, porta e percorso: serve al gestore di sessioni per non aprire
    // due volte la stessa connessione.
    function IsSameDatabase(Other: TzFbDatabaseRegistration): Boolean;

    // Descrizione mostrata negli elenchi: l'alias se c'è, altrimenti il nome
    // del file preceduto dal server.
    property DisplayName: string read GetDisplayName;

    // cartella del registro che contiene il database; nil = radice. Non è
    // pubblicata: l'ispettore della registrazione non la mostra, la cartella
    // si cambia con il trascinamento o con TzFbDatabaseRegistry.MoveRegistration
    property Folder: TzFbDatabaseFolder read FFolder write FFolder;
  published
    property Alias: string read FAlias write FAlias;
    property ServerName: string read FServerName write FServerName;
    property Port: Integer read FPort write FPort;
    property DatabaseName: string read FDatabaseName write FDatabaseName;
    property UserName: string read FUserName write FUserName;
    property Password: string read FPassword write FPassword;
    property Charset: string read FCharset write FCharset;
    property ClientLibrary: string read FClientLibrary write FClientLibrary;
    property Embedded: Boolean read FEmbedded write FEmbedded;
    property SavePassword: Boolean read FSavePassword write FSavePassword;
    property Role: string read FRole write FRole;
  end;

  TzFbDatabaseRegistry = class(TObject)
  public const
    // Opzione di riga di comando che sostituisce il file del registro.
    // Accettata come --registro <file>, --registro=<file>, /registro <file>.
    OpzioneRegistro = 'registro';
    NomeFilePredefinito = 'databases.json';
  private
    FItems: TObjectList<TzFbDatabaseRegistration>;
    FFolders: TzFbDatabaseFolderList;
    FApplicationName: string;
    FFileName: string;
    function GetCount: Integer;
    function GetItem(Index: Integer): TzFbDatabaseRegistration;
    function FolderList(Parent: TzFbDatabaseFolder): TzFbDatabaseFolderList;
  public
    // aApplicationName decide la cartella predefinita
    // (%APPDATA%\<aApplicationName>\databases.json) e la descrizione della
    // password protetta. aFileName vuoto = file predefinito.
    constructor Create(const aApplicationName: string; const aFileName: string = '');
    destructor Destroy; override;

    function Add: TzFbDatabaseRegistration;
    procedure Remove(Registration: TzFbDatabaseRegistration);
    function IndexOf(Registration: TzFbDatabaseRegistration): Integer;
    function FindByAlias(const Alias: string): TzFbDatabaseRegistration;
    function FindById(const aId: string): TzFbDatabaseRegistration;
    // master di confronto del database di Registration: la voce del registro
    // indicata dalla sua (o, per una copia come quella di una sessione, dalla
    // voce dello stesso database); nil se non c'e' o non esiste piu'
    function CompareMasterOf(Registration: TzFbDatabaseRegistration): TzFbDatabaseRegistration;
    // registrazione dello stesso database (server, porta e percorso), o nil
    function FindSameDatabase(Registration: TzFbDatabaseRegistration): TzFbDatabaseRegistration;

    // Cartelle. Parent nil = radice.
    function AddFolder(Parent: TzFbDatabaseFolder; const aName: string): TzFbDatabaseFolder;
    // Toglie la cartella; sottocartelle e database passano alla cartella che
    // la conteneva, così nessuna registrazione si perde.
    procedure RemoveFolder(Folder: TzFbDatabaseFolder);
    // Sposta una cartella dentro un'altra (nil = radice). False, senza
    // spostare, se la destinazione è la cartella stessa o sta dentro di lei.
    function MoveFolder(Folder, NewParent: TzFbDatabaseFolder): Boolean;
    procedure MoveRegistration(Registration: TzFbDatabaseRegistration; Folder: TzFbDatabaseFolder);
    function FindFolder(const aId: string): TzFbDatabaseFolder;
    // tutte le cartelle, in profondità, nell'ordine dell'albero
    procedure AllFolders(Target: TList<TzFbDatabaseFolder>);
    // database contenuti direttamente nella cartella (nil = radice)
    function RegistrationCount(Folder: TzFbDatabaseFolder): Integer;

    procedure Load;
    procedure Save;

    // %APPDATA%\<aApplicationName>\databases.json
    class function DefaultFileName(const aApplicationName: string): string;

    // Percorso indicato dalla riga di comando con l'opzione aOptionName,
    // espanso rispetto alla cartella corrente; stringa vuota se l'opzione
    // manca o non ha un valore.
    class function CommandLineFileName(const aOptionName: string = OpzioneRegistro): string;

    property Count: Integer read GetCount;
    property Items[Index: Integer]: TzFbDatabaseRegistration read GetItem; default;
    // cartelle di primo livello
    property Folders: TzFbDatabaseFolderList read FFolders;
    property ApplicationName: string read FApplicationName;
    property FileName: string read FFileName;
  end;

implementation

uses
  Winapi.Windows,
  System.JSON,
  System.IOUtils,
  System.NetEncoding;

// ---------------------------------------------------------------------------
// Protezione della password
//
// La password viene cifrata con l'API di Windows CryptProtectData, legata
// all'utente che ha salvato il registro: il file copiato su un'altra macchina
// o letto da un altro utente restituisce stringa vuota e la password va
// ridigitata. Non è un contenitore di segreti, è l'equivalente di quello che
// fanno i browser per le credenziali salvate. La descrizione passata all'API
// è solo un'etichetta: non entra nella cifratura, quindi un registro scritto
// con un nome di applicazione si legge anche con un altro.
// ---------------------------------------------------------------------------

type
  TDataBlob = record
    cbData: Cardinal;
    pbData: PByte;
  end;
  PDataBlob = ^TDataBlob;

function CryptProtectData(DataIn: PDataBlob; DataDescription: PWideChar; OptionalEntropy: PDataBlob; Reserved: Pointer; PromptStruct: Pointer; Flags: Cardinal; DataOut: PDataBlob): LongBool; stdcall;
  external 'Crypt32.dll' name 'CryptProtectData';

function CryptUnprotectData(DataIn: PDataBlob; DataDescription: PPWideChar; OptionalEntropy: PDataBlob; Reserved: Pointer; PromptStruct: Pointer; Flags: Cardinal; DataOut: PDataBlob): LongBool; stdcall;
  external 'Crypt32.dll' name 'CryptUnprotectData';

function ProteggiPassword(const Password: string; const Descrizione: string): string;
var
  Origine: TBytes;
  BlobIngresso: TDataBlob;
  BlobUscita: TDataBlob;
  Protetta: TBytes;
begin
  Result := '';

  if Password = '' then
    Exit;

  Origine := TEncoding.UTF8.GetBytes(Password);

  BlobIngresso.cbData := Length(Origine);
  BlobIngresso.pbData := @Origine[0];
  FillChar(BlobUscita, SizeOf(BlobUscita), 0);

  if not CryptProtectData(@BlobIngresso, PWideChar(Descrizione), nil, nil, nil, 0, @BlobUscita) then
    RaiseLastOSError;

  try
    if BlobUscita.cbData = 0 then
      Exit;

    SetLength(Protetta, BlobUscita.cbData);
    Move(BlobUscita.pbData^, Protetta[0], BlobUscita.cbData);
  finally
    LocalFree(HLOCAL(BlobUscita.pbData));
  end;

  Result := TNetEncoding.Base64.EncodeBytesToString(Protetta);
end;

function LeggiPassword(const Protetta: string): string;
var
  Origine: TBytes;
  BlobIngresso: TDataBlob;
  BlobUscita: TDataBlob;
  InChiaro: TBytes;
begin
  Result := '';

  if Protetta = '' then
    Exit;

  try
    Origine := TNetEncoding.Base64.DecodeStringToBytes(Protetta);
  except
    // registro manomesso o scritto da una versione precedente: si riparte
    // dalla password vuota invece di impedire l'avvio
    Exit;
  end;

  if Length(Origine) = 0 then
    Exit;

  BlobIngresso.cbData := Length(Origine);
  BlobIngresso.pbData := @Origine[0];
  FillChar(BlobUscita, SizeOf(BlobUscita), 0);

  // fallimento atteso quando il registro arriva da un altro utente o da
  // un'altra macchina: la password si ridigita, non si segnala un errore
  if not CryptUnprotectData(@BlobIngresso, nil, nil, nil, nil, 0, @BlobUscita) then
    Exit;

  try
    if BlobUscita.cbData = 0 then
      Exit;

    SetLength(InChiaro, BlobUscita.cbData);
    Move(BlobUscita.pbData^, InChiaro[0], BlobUscita.cbData);
  finally
    LocalFree(HLOCAL(BlobUscita.pbData));
  end;

  Result := TEncoding.UTF8.GetString(InChiaro);
end;

// ---------------------------------------------------------------------------
// Colore nel file: "#RRGGBB", stringa vuota per nessun colore. Un colore di
// sistema (clWindow e simili) non ha un valore fisso e non si salva:
// l'interfaccia lo converte prima con ColorToRGB.
// ---------------------------------------------------------------------------

function ColoreInTesto(const Colore: TColor): string;
var
  Valore: Cardinal;
begin
  Valore := Cardinal(Colore);

  if (Colore = TColors.SysNone) or ((Valore and $FF000000) <> 0) then
    Exit('');

  Result := Format('#%.2X%.2X%.2X', [Valore and $FF, (Valore shr 8) and $FF, (Valore shr 16) and $FF]);
end;

function TestoInColore(const Testo: string): TColor;
var
  Valore: Integer;
begin
  Result := TColors.SysNone;

  if (Length(Testo) <> 7) or (Testo[1] <> '#') then
    Exit;

  if not TryStrToInt('$' + Copy(Testo, 2, 6), Valore) then
    Exit;

  // da RRGGBB a BBGGRR, l'ordine di TColor
  Result := TColor(((Valore and $FF) shl 16) or (Valore and $FF00) or ((Valore shr 16) and $FF));
end;

// TzFbDatabaseFolder

constructor TzFbDatabaseFolder.Create;
begin
  inherited Create;

  FId := TGUID.NewGuid.ToString;
  FColor := TColors.SysNone;
  FExpanded := True;
  FFolders := TzFbDatabaseFolderList.Create(True);
end;

destructor TzFbDatabaseFolder.Destroy;
begin
  FreeAndNil(FFolders);

  inherited;
end;

procedure TzFbDatabaseFolder.Assign(Source: TPersistent);
var
  Origine: TzFbDatabaseFolder;
begin
  if not(Source is TzFbDatabaseFolder) then
  begin
    inherited Assign(Source);
    Exit;
  end;

  Origine := TzFbDatabaseFolder(Source);

  FName := Origine.Name;
  FImageName := Origine.ImageName;
  FColor := Origine.Color;
end;

function TzFbDatabaseFolder.IsInside(Other: TzFbDatabaseFolder): Boolean;
var
  Cartella: TzFbDatabaseFolder;
begin
  Result := False;

  if not Assigned(Other) then
    Exit;

  Cartella := Self;

  while Assigned(Cartella) do
  begin
    if Cartella = Other then
      Exit(True);

    Cartella := Cartella.Parent;
  end;
end;

class function TzFbDatabaseFolder.IsImageFile(const aImageName: string): Boolean;
begin
  Result := (Pos('\', aImageName) > 0) or (Pos('/', aImageName) > 0) or (Pos(':', aImageName) > 0);
end;

function TzFbDatabaseFolder.GetPath: string;
begin
  if Assigned(FParent) then
    Result := FParent.Path + ' / ' + FName
  else
    Result := FName;
end;

function TzFbDatabaseFolder.GetEffectiveColor: TColor;
var
  Cartella: TzFbDatabaseFolder;
begin
  Cartella := Self;

  while Assigned(Cartella) do
  begin
    if Cartella.Color <> TColors.SysNone then
      Exit(Cartella.Color);

    Cartella := Cartella.Parent;
  end;

  Result := TColors.SysNone;
end;

function TzFbDatabaseFolder.GetEffectiveImageName: string;
begin
  if FImageName <> '' then
    Result := FImageName
  else
    Result := IconaPredefinita;
end;

// TzFbDatabaseRegistration

constructor TzFbDatabaseRegistration.Create;
begin
  inherited Create;

  FId := TGUID.NewGuid.ToString;
  FServerName := 'localhost';
  FPort := 3050;
  FUserName := 'SYSDBA';
  FCharset := 'UTF8';
  FEmbedded := False;
  FSavePassword := True;
end;

procedure TzFbDatabaseRegistration.Assign(Source: TPersistent);
var
  Origine: TzFbDatabaseRegistration;
begin
  if not(Source is TzFbDatabaseRegistration) then
  begin
    inherited Assign(Source);
    Exit;
  end;

  Origine := TzFbDatabaseRegistration(Source);

  FAlias := Origine.Alias;
  FServerName := Origine.ServerName;
  FPort := Origine.Port;
  FDatabaseName := Origine.DatabaseName;
  FUserName := Origine.UserName;
  FPassword := Origine.Password;
  FCharset := Origine.Charset;
  FClientLibrary := Origine.ClientLibrary;
  FEmbedded := Origine.Embedded;
  FSavePassword := Origine.SavePassword;
  FRole := Origine.Role;
  FFolder := Origine.Folder;
  FCompareMasterId := Origine.CompareMasterId;
end;

function TzFbDatabaseRegistration.GetDisplayName: string;
begin
  if FAlias <> '' then
    Exit(FAlias);

  if FDatabaseName = '' then
    Exit('(senza nome)');

  Result := ExtractFileName(FDatabaseName);

  if not FEmbedded and (FServerName <> '') then
    Result := FServerName + ':' + Result;
end;

function TzFbDatabaseRegistration.IsSameDatabase(Other: TzFbDatabaseRegistration): Boolean;
begin
  Result := Assigned(Other) and SameText(FDatabaseName, Other.DatabaseName) and SameText(FServerName, Other.ServerName) and (FPort = Other.Port);
end;

// TzFbDatabaseRegistry

constructor TzFbDatabaseRegistry.Create(const aApplicationName: string; const aFileName: string);
begin
  inherited Create;

  if Trim(aApplicationName) = '' then
    raise EArgumentException.Create('TzFbDatabaseRegistry: nome dell''applicazione mancante');

  FItems := TObjectList<TzFbDatabaseRegistration>.Create(True);
  FFolders := TzFbDatabaseFolderList.Create(True);
  FApplicationName := aApplicationName;

  if aFileName <> '' then
    FFileName := ExpandFileName(aFileName)
  else
    FFileName := DefaultFileName(aApplicationName);
end;

destructor TzFbDatabaseRegistry.Destroy;
begin
  FreeAndNil(FItems);
  FreeAndNil(FFolders);

  inherited;
end;

class function TzFbDatabaseRegistry.DefaultFileName(const aApplicationName: string): string;
begin
  Result := TPath.Combine(TPath.Combine(TPath.GetHomePath, aApplicationName), NomeFilePredefinito);
end;

class function TzFbDatabaseRegistry.CommandLineFileName(const aOptionName: string): string;
var
  Indice: Integer;
  Parametro: string;
  Nome: string;
  Uguale: Integer;
begin
  Result := '';

  for Indice := 1 to ParamCount do
  begin
    Parametro := ParamStr(Indice);

    // --opzione e /opzione; -opzione da sola no, per non confonderla con
    // le opzioni brevi di altri programmi
    if Parametro.StartsWith('--') then
      Nome := Parametro.Substring(2)
    else if Parametro.StartsWith('/') then
      Nome := Parametro.Substring(1)
    else
      Continue;

    Uguale := Nome.IndexOf('=');

    if Uguale >= 0 then
    begin
      if SameText(Nome.Substring(0, Uguale), aOptionName) then
        Result := Nome.Substring(Uguale + 1).DeQuotedString('"');
    end
    else if SameText(Nome, aOptionName) and (Indice < ParamCount) then
      Result := ParamStr(Indice + 1);

    if Result <> '' then
      Exit(ExpandFileName(Result));
  end;
end;

function TzFbDatabaseRegistry.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function TzFbDatabaseRegistry.GetItem(Index: Integer): TzFbDatabaseRegistration;
begin
  Result := FItems[Index];
end;

function TzFbDatabaseRegistry.Add: TzFbDatabaseRegistration;
begin
  Result := TzFbDatabaseRegistration.Create;
  FItems.Add(Result);
end;

procedure TzFbDatabaseRegistry.Remove(Registration: TzFbDatabaseRegistration);
var
  Voce: TzFbDatabaseRegistration;
begin
  // chi la usava come master di confronto resta senza
  if Assigned(Registration) then
    for Voce in FItems do
      if SameText(Voce.CompareMasterId, Registration.Id) then
        Voce.CompareMasterId := '';

  FItems.Remove(Registration);
end;

function TzFbDatabaseRegistry.FindById(const aId: string): TzFbDatabaseRegistration;
var
  Voce: TzFbDatabaseRegistration;
begin
  Result := nil;

  if aId = '' then
    Exit;

  for Voce in FItems do
    if SameText(Voce.Id, aId) then
      Exit(Voce);
end;

function TzFbDatabaseRegistry.CompareMasterOf(Registration: TzFbDatabaseRegistration): TzFbDatabaseRegistration;
var
  Voce: TzFbDatabaseRegistration;
begin
  Result := nil;

  if not Assigned(Registration) then
    Exit;

  if IndexOf(Registration) >= 0 then
    Exit(FindById(Registration.CompareMasterId));

  // una copia: valgono le voci del registro, aggiornate anche se la copia
  // (la sessione collegata) e' di prima della modifica
  for Voce in FItems do
    if Voce.IsSameDatabase(Registration) then
    begin
      Result := FindById(Voce.CompareMasterId);

      if Assigned(Result) then
        Exit;
    end;
end;

function TzFbDatabaseRegistry.IndexOf(Registration: TzFbDatabaseRegistration): Integer;
begin
  Result := FItems.IndexOf(Registration);
end;

function TzFbDatabaseRegistry.FindByAlias(const Alias: string): TzFbDatabaseRegistration;
var
  Registration: TzFbDatabaseRegistration;
begin
  Result := nil;

  for Registration in FItems do
    if SameText(Registration.Alias, Alias) then
      Exit(Registration);
end;

function TzFbDatabaseRegistry.FindSameDatabase(Registration: TzFbDatabaseRegistration): TzFbDatabaseRegistration;
var
  Voce: TzFbDatabaseRegistration;
begin
  Result := nil;

  for Voce in FItems do
    if (Voce <> Registration) and Voce.IsSameDatabase(Registration) then
      Exit(Voce);
end;

// ---------------------------------------------------------------------------
// Cartelle
// ---------------------------------------------------------------------------

function TzFbDatabaseRegistry.FolderList(Parent: TzFbDatabaseFolder): TzFbDatabaseFolderList;
begin
  if Assigned(Parent) then
    Result := Parent.Folders
  else
    Result := FFolders;
end;

function TzFbDatabaseRegistry.AddFolder(Parent: TzFbDatabaseFolder; const aName: string): TzFbDatabaseFolder;
begin
  Result := TzFbDatabaseFolder.Create;
  Result.Name := aName;
  Result.FParent := Parent;

  FolderList(Parent).Add(Result);
end;

procedure TzFbDatabaseRegistry.RemoveFolder(Folder: TzFbDatabaseFolder);
var
  Destinazione: TzFbDatabaseFolder;
  Registration: TzFbDatabaseRegistration;
  Figlia: TzFbDatabaseFolder;
begin
  if not Assigned(Folder) then
    Exit;

  Destinazione := Folder.Parent;

  for Registration in FItems do
    if Registration.Folder = Folder then
      Registration.Folder := Destinazione;

  // le sottocartelle si staccano prima di liberare la cartella, che le
  // possiede e le libererebbe con sé
  while Folder.Folders.Count > 0 do
  begin
    Figlia := Folder.Folders.Extract(Folder.Folders[0]);
    Figlia.FParent := Destinazione;
    FolderList(Destinazione).Add(Figlia);
  end;

  FolderList(Folder.Parent).Remove(Folder);
end;

function TzFbDatabaseRegistry.MoveFolder(Folder, NewParent: TzFbDatabaseFolder): Boolean;
begin
  Result := False;

  if not Assigned(Folder) then
    Exit;

  // una cartella non può finire dentro se stessa o dentro una sua figlia
  if Assigned(NewParent) and NewParent.IsInside(Folder) then
    Exit;

  if Folder.Parent <> NewParent then
  begin
    FolderList(Folder.Parent).Extract(Folder);
    Folder.FParent := NewParent;
    FolderList(NewParent).Add(Folder);
  end;

  Result := True;
end;

procedure TzFbDatabaseRegistry.MoveRegistration(Registration: TzFbDatabaseRegistration; Folder: TzFbDatabaseFolder);
begin
  if Assigned(Registration) then
    Registration.Folder := Folder;
end;

function TzFbDatabaseRegistry.FindFolder(const aId: string): TzFbDatabaseFolder;
var
  Elenco: TList<TzFbDatabaseFolder>;
  Cartella: TzFbDatabaseFolder;
begin
  Result := nil;

  if aId = '' then
    Exit;

  Elenco := TList<TzFbDatabaseFolder>.Create;
  try
    AllFolders(Elenco);

    for Cartella in Elenco do
      if SameText(Cartella.Id, aId) then
        Exit(Cartella);
  finally
    FreeAndNil(Elenco);
  end;
end;

procedure TzFbDatabaseRegistry.AllFolders(Target: TList<TzFbDatabaseFolder>);

  procedure Aggiungi(Elenco: TzFbDatabaseFolderList);
  var
    Cartella: TzFbDatabaseFolder;
  begin
    for Cartella in Elenco do
    begin
      Target.Add(Cartella);
      Aggiungi(Cartella.Folders);
    end;
  end;

begin
  Aggiungi(FFolders);
end;

function TzFbDatabaseRegistry.RegistrationCount(Folder: TzFbDatabaseFolder): Integer;
var
  Registration: TzFbDatabaseRegistration;
begin
  Result := 0;

  for Registration in FItems do
    if Registration.Folder = Folder then
      Inc(Result);
end;

procedure TzFbDatabaseRegistry.Load;
var
  Testo: string;
  Radice: TJSONValue;
  Elenco: TJSONArray;
  Voce: TJSONValue;
  Oggetto: TJSONObject;
  Registration: TzFbDatabaseRegistration;
  Identificativo: string;

  procedure LeggiCartelle(Valore: TJSONValue; Parent: TzFbDatabaseFolder);
  var
    Cartelle: TJSONArray;
    Elemento: TJSONValue;
    Dati: TJSONObject;
    Cartella: TzFbDatabaseFolder;
    Identificativo: string;
  begin
    if not(Valore is TJSONArray) then
      Exit;

    Cartelle := TJSONArray(Valore);

    for Elemento in Cartelle do
    begin
      if not(Elemento is TJSONObject) then
        Continue;

      Dati := TJSONObject(Elemento);

      Cartella := AddFolder(Parent, Dati.GetValue<string>('name', ''));
      Identificativo := Dati.GetValue<string>('id', '');

      // un identificativo ripetuto (registro copiato a mano) ne riceve uno
      // nuovo: i database restano nella prima cartella con quel numero
      if (Identificativo <> '') and not Assigned(FindFolder(Identificativo)) then
        Cartella.FId := Identificativo;

      Cartella.ImageName := Dati.GetValue<string>('icon', '');
      Cartella.Color := TestoInColore(Dati.GetValue<string>('color', ''));
      Cartella.Expanded := Dati.GetValue<Boolean>('expanded', True);

      LeggiCartelle(Dati.GetValue('folders'), Cartella);
    end;
  end;

begin
  FItems.Clear;
  FFolders.Clear;

  if not TFile.Exists(FFileName) then
    Exit;

  Testo := TFile.ReadAllText(FFileName, TEncoding.UTF8);

  Radice := TJSONObject.ParseJSONValue(Testo);

  if not Assigned(Radice) then
    Exit;

  try
    if not(Radice is TJSONObject) then
      Exit;

    // le cartelle prima dei database, che le indicano per identificativo;
    // un registro senza "folders" (scritto prima delle cartelle) resta com'è
    LeggiCartelle(TJSONObject(Radice).GetValue('folders'), nil);

    Elenco := TJSONObject(Radice).GetValue('databases') as TJSONArray;

    if not Assigned(Elenco) then
      Exit;

    for Voce in Elenco do
    begin
      if not(Voce is TJSONObject) then
        Continue;

      Oggetto := TJSONObject(Voce);

      Registration := Add;

      // un identificativo ripetuto (registro copiato a mano) ne riceve uno
      // nuovo, come per le cartelle
      Identificativo := Oggetto.GetValue<string>('id', '');

      if (Identificativo <> '') and not Assigned(FindById(Identificativo)) then
        Registration.FId := Identificativo;

      Registration.CompareMasterId := Oggetto.GetValue<string>('compareMaster', '');
      Registration.Alias := Oggetto.GetValue<string>('alias', '');
      Registration.ServerName := Oggetto.GetValue<string>('server', 'localhost');
      Registration.Port := Oggetto.GetValue<Integer>('port', 3050);
      Registration.DatabaseName := Oggetto.GetValue<string>('database', '');
      Registration.UserName := Oggetto.GetValue<string>('user', 'SYSDBA');
      Registration.Charset := Oggetto.GetValue<string>('charset', 'UTF8');
      Registration.ClientLibrary := Oggetto.GetValue<string>('clientLibrary', '');
      Registration.Embedded := Oggetto.GetValue<Boolean>('embedded', False);
      Registration.Role := Oggetto.GetValue<string>('role', '');
      // cartella sconosciuta: il database torna alla radice
      Registration.Folder := FindFolder(Oggetto.GetValue<string>('folder', ''));
      Registration.SavePassword := Oggetto.GetValue<string>('password', '') <> '';
      Registration.Password := LeggiPassword(Oggetto.GetValue<string>('password', ''));
    end;
  finally
    FreeAndNil(Radice);
  end;
end;

procedure TzFbDatabaseRegistry.Save;
var
  Radice: TJSONObject;
  Elenco: TJSONArray;
  Oggetto: TJSONObject;
  Registration: TzFbDatabaseRegistration;
  Cartella: string;

  function ScriviCartelle(Cartelle: TzFbDatabaseFolderList): TJSONArray;
  var
    Voce: TzFbDatabaseFolder;
    Dati: TJSONObject;
  begin
    Result := TJSONArray.Create;

    for Voce in Cartelle do
    begin
      Dati := TJSONObject.Create;
      Dati.AddPair('id', Voce.Id);
      Dati.AddPair('name', Voce.Name);
      Dati.AddPair('icon', Voce.ImageName);
      Dati.AddPair('color', ColoreInTesto(Voce.Color));
      Dati.AddPair('expanded', TJSONBool.Create(Voce.Expanded));

      if Voce.Folders.Count > 0 then
        Dati.AddPair('folders', ScriviCartelle(Voce.Folders));

      Result.Add(Dati);
    end;
  end;

begin
  Cartella := ExtractFilePath(FFileName);

  if (Cartella <> '') and not TDirectory.Exists(Cartella) then
    TDirectory.CreateDirectory(Cartella);

  Radice := TJSONObject.Create;
  try
    // senza cartelle il file resta uguale a quello di prima delle cartelle
    if FFolders.Count > 0 then
      Radice.AddPair('folders', ScriviCartelle(FFolders));

    Elenco := TJSONArray.Create;
    Radice.AddPair('databases', Elenco);

    for Registration in FItems do
    begin
      Oggetto := TJSONObject.Create;

      Oggetto.AddPair('id', Registration.Id);

      if Registration.CompareMasterId <> '' then
        Oggetto.AddPair('compareMaster', Registration.CompareMasterId);

      Oggetto.AddPair('alias', Registration.Alias);
      Oggetto.AddPair('server', Registration.ServerName);
      Oggetto.AddPair('port', TJSONNumber.Create(Registration.Port));
      Oggetto.AddPair('database', Registration.DatabaseName);
      Oggetto.AddPair('user', Registration.UserName);
      Oggetto.AddPair('charset', Registration.Charset);
      Oggetto.AddPair('clientLibrary', Registration.ClientLibrary);
      Oggetto.AddPair('embedded', TJSONBool.Create(Registration.Embedded));
      Oggetto.AddPair('role', Registration.Role);

      if Assigned(Registration.Folder) then
        Oggetto.AddPair('folder', Registration.Folder.Id);

      if Registration.SavePassword then
        Oggetto.AddPair('password', ProteggiPassword(Registration.Password, FApplicationName))
      else
        Oggetto.AddPair('password', '');

      Elenco.Add(Oggetto);
    end;

    TFile.WriteAllText(FFileName, Radice.Format(2), TEncoding.UTF8);
  finally
    FreeAndNil(Radice);
  end;
end;

end.
