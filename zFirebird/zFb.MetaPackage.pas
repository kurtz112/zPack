// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-27
// ---------------------------------------------------------------------------
unit zFb.MetaPackage;

// Stato del package META di un database e sua installazione.
//
// I metadati si leggono sempre dal package META (zMetadata.Loader), che
// esiste nei database di Gesty e WT ma non in un database Firebird qualunque.
// Questa unit dice se il package c'è, in quale versione, e lo installa o lo
// aggiorna con lo script META-3.2.0.sql tenuto come risorsa della libreria
// (zFb.MetaPackage.res, compilato da zFb.MetaPackage.rc).
//
// ZC 27.11.2026: versione attesa 3.2.0. Stessa uscita della 3.1.0, letta piu'
// in fretta sui database grandi (apertura di WT): un database con la 3.1.0
// risulta da aggiornare e funziona come prima.
//
// ZC 26.11.2026: versione attesa 3.1.0 (routine META.DEPENDENCIES per il
// confronto delle strutture). Un database con la 3.0.0 risulta da aggiornare
// e funziona come prima: solo la disattivazione delle dipendenze nel confronto
// richiede la 3.1.0.
//
// Non installa mai da sé: Check restituisce lo stato, e la decisione spetta
// a chi ospita la libreria, che deve chiedere conferma all'utente prima di
// chiamare Install.
//
// Eccezione dichiarata alla regola "metadati solo dal package META": per
// sapere se il package esiste non si può interrogare il package stesso.
// Check legge quindi RDB$PACKAGES e RDB$FUNCTIONS, una sola volta, e
// MON$DATABASE per la versione della struttura su disco (ODS).

interface

uses
  System.SysUtils,
  System.Classes,
  FireDAC.Comp.Client;

type
  TzFbMetaPackageState = (
    // il database non ha il package META
    mpsMissing,
    // c'è una versione precedente a quella attesa dalla libreria
    mpsOutdated,
    // c'è la versione attesa
    mpsCurrent,
    // c'è una versione successiva: la libreria è più vecchia del database
    mpsNewer);

  TzFbMetaPackageInfo = record
    State: TzFbMetaPackageState;
    // vuota se il package manca; '2.0' per le versioni senza META.VERSION
    InstalledVersion: string;
    OdsMajor: Integer;
    OdsMinor: Integer;
    // Firebird 4 o successivo (ODS 13): richiesto dalla 3.0.0, che legge
    // RDB$SQL_SECURITY
    function ServerSupported: Boolean;
    function Description: string;
  end;

  TzFbMetaPackage = class
  public const
    // ZC 27.11.2026: 3.2.0 (prima 3.1.0)
    ExpectedVersion = '3.2.0';
    // versione attribuita ai package senza la funzione VERSION (2.0.0, 2.0.1)
    LegacyVersion = '2.0';
    ResourceName = 'ZFB_META_PACKAGE';
  public
    // Transaction: una transazione qualunque della connessione, anche di sola
    // lettura.
    class function Check(Connection: TFDConnection; Transaction: TFDTransaction): TzFbMetaPackageInfo;

    // Esegue lo script della risorsa con l'esecutore della libreria
    // (zFb.Script.Executor), in una transazione sua sulla connessione
    // indicata, che deve essere aperta: domini e package entrano insieme o
    // non entrano. Il sorgente del package resta con gli a capo dello script
    // (CRLF). Un errore arriva come EzFbMetaPackageInstall, con la
    // transazione annullata.
    class procedure Install(Connection: TFDConnection);

    // Testo dello script, come sta nella risorsa.
    class function Script: string;

    // Confronto fra versioni a numeri separati da punti: -1, 0, 1.
    class function CompareVersions(const Left, Right: string): Integer;
  end;

  // Installazione di META non riuscita: niente è rimasto nel database.
  EzFbMetaPackageInstall = class(Exception);

implementation

uses
  System.Types,
  Data.DB,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  zFb.Script.Executor;

{$R zFb.MetaPackage.res}

{ TzFbMetaPackageInfo }

function TzFbMetaPackageInfo.ServerSupported: Boolean;
begin
  Result := OdsMajor >= 13;
end;

function TzFbMetaPackageInfo.Description: string;
begin
  case State of
    mpsMissing:
      Result := 'Il database non contiene il package META.';
    mpsOutdated:
      Result := Format('Il database contiene il package META %s; la versione attesa è la %s.', [InstalledVersion, TzFbMetaPackage.ExpectedVersion]);
    mpsCurrent:
      Result := Format('Package META %s.', [InstalledVersion]);
    mpsNewer:
      Result := Format('Il database contiene il package META %s, più recente della %s attesa dal programma.', [InstalledVersion, TzFbMetaPackage.ExpectedVersion]);
  end;

  if not ServerSupported then
    Result := Result + Format(' La struttura del database (ODS %d.%d) è precedente a Firebird 4: META %s non si può installare.', [OdsMajor, OdsMinor, TzFbMetaPackage.ExpectedVersion]);
end;

{ TzFbMetaPackage }

function NewQuery(Connection: TFDConnection; Transaction: TFDTransaction): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  Result.Connection := Connection;
  Result.Transaction := Transaction;
  Result.UpdateTransaction := Transaction;
end;

class function TzFbMetaPackage.Check(Connection: TFDConnection; Transaction: TFDTransaction): TzFbMetaPackageInfo;
var
  Query: TFDQuery;
  PackageExists: Boolean;
  VersionExists: Boolean;
begin
  Result := Default (TzFbMetaPackageInfo);

  Query := NewQuery(Connection, Transaction);
  try
    Query.SQL.Text :=
      'SELECT ' +
      '    MON$DATABASE.MON$ODS_MAJOR, ' +
      '    MON$DATABASE.MON$ODS_MINOR, ' +
      '    (SELECT COUNT(*) FROM RDB$PACKAGES WHERE RDB$PACKAGES.RDB$PACKAGE_NAME = ''META'') PACKAGE_COUNT, ' +
      '    (SELECT COUNT(*) FROM RDB$FUNCTIONS WHERE RDB$FUNCTIONS.RDB$PACKAGE_NAME = ''META'' AND RDB$FUNCTIONS.RDB$FUNCTION_NAME = ''VERSION'') VERSION_COUNT ' +
      'FROM ' +
      '    MON$DATABASE';
    Query.Open;

    Result.OdsMajor := Query.Fields[0].AsInteger;
    Result.OdsMinor := Query.Fields[1].AsInteger;
    PackageExists := Query.Fields[2].AsInteger > 0;
    VersionExists := Query.Fields[3].AsInteger > 0;
    Query.Close;

    if not PackageExists then
    begin
      Result.State := mpsMissing;
      Exit;
    end;

    if VersionExists then
    begin
      Query.SQL.Text := 'SELECT META.VERSION() FROM RDB$DATABASE';
      Query.Open;
      Result.InstalledVersion := Trim(Query.Fields[0].AsString);
      Query.Close;
    end
    else
      Result.InstalledVersion := LegacyVersion;
  finally
    FreeAndNil(Query);
  end;

  case CompareVersions(Result.InstalledVersion, ExpectedVersion) of
    - 1:
      Result.State := mpsOutdated;
    0:
      Result.State := mpsCurrent;
  else
    Result.State := mpsNewer;
  end;
end;

class function TzFbMetaPackage.CompareVersions(const Left, Right: string): Integer;
var
  PartsLeft, PartsRight: TArray<string>;
  Index: Integer;
  NumberLeft, NumberRight: Integer;
begin
  PartsLeft := Left.Split(['.']);
  PartsRight := Right.Split(['.']);

  for Index := 0 to Length(PartsLeft) + Length(PartsRight) do
  begin
    if (Index >= Length(PartsLeft)) and (Index >= Length(PartsRight)) then
      Exit(0);

    NumberLeft := 0;
    NumberRight := 0;

    if Index < Length(PartsLeft) then
      NumberLeft := StrToIntDef(PartsLeft[Index], 0);

    if Index < Length(PartsRight) then
      NumberRight := StrToIntDef(PartsRight[Index], 0);

    if NumberLeft < NumberRight then
      Exit(-1);

    if NumberLeft > NumberRight then
      Exit(1);
  end;

  Result := 0;
end;

class function TzFbMetaPackage.Script: string;
var
  Stream: TResourceStream;
  Reader: TStreamReader;
begin
  Stream := TResourceStream.Create(HInstance, ResourceName, RT_RCDATA);
  try
    // il file è in UTF-8 con BOM: TStreamReader lo riconosce e lo salta
    Reader := TStreamReader.Create(Stream, TEncoding.UTF8, True);
    try
      Result := Reader.ReadToEnd;
    finally
      FreeAndNil(Reader);
    end;
  finally
    FreeAndNil(Stream);
  end;
end;

class procedure TzFbMetaPackage.Install(Connection: TFDConnection);
var
  Executor: TzFbEsecutoreScript;
  Settings: TzFbImpostazioniEsecuzione;
  Outcome: TzFbEsitoEsecuzione;
begin
  // AUTODDL spento: domini, intestazione e corpo del package in una
  // transazione sola, confermata dal COMMIT finale dello script. Un errore
  // nel corpo non lascia un'intestazione nuova senza corpo, né i domini
  // senza il package. Verificato sul banco (rilascio 009): Firebird 5 lascia
  // usare nel package i domini creati poco prima nella stessa transazione
  Settings := TzFbImpostazioniEsecuzione.Predefinite;
  Settings.AutoDdl := False;

  Executor := TzFbEsecutoreScript.Create(Connection);
  try
    Outcome := Executor.EseguiTesto(Script, '', 1, Settings);
  finally
    FreeAndNil(Executor);
  end;

  if not Outcome.Riuscita then
    raise EzFbMetaPackageInstall.CreateFmt('Installazione del package META %s non riuscita (riga %d dello script): %s', [ExpectedVersion,
      Outcome.RigaErrore, Outcome.TestoErrore]);
end;

end.
