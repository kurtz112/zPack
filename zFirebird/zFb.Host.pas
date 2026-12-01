// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-26
// ---------------------------------------------------------------------------
unit zFb.Host;

// Modifica (2026-11-26): IzFbSessionOpener, facoltativa accanto a IzFbHost,
// con cui un frame chiede all'ospite di collegare una registrazione (password,
// package META, lettura dei metadati come il comando Collega). La usa il
// confronto per il database di dettaglio; SessionOpenerOf la cerca come
// HostOf. IzFbHost non cambia: gli ospiti che non la implementano restano
// validi.

// Contratto fra i frame della libreria e l'applicazione che li ospita.
//
// Un frame (editor SQL con collegamenti, pannello di script, albero degli
// oggetti, editor di oggetto) non sa dove vive: quando deve aprire l'editor
// di un oggetto, aprire uno script o scrivere nel registro lo chiede
// all'ospite tramite IzFbHost. zFbExpert la implementa aprendo una scheda
// MDI; zFbScript e GestyTools potranno aprire una finestra propria, oppure
// mostrare il DDL in sola lettura se non vogliono editor di oggetto.
//
// Le applicazioni la implementano di solito nella finestra principale; i
// frame la cercano con HostOf, che guarda prima il proprietario indicato e
// poi Application.MainForm.

interface

uses
  System.SysUtils,
  System.Classes,
  zMetadata,
  zFb.Registry,
  zFb.Session;

type
  TzFbLogLevel = (llInfo, llWarning, llError);

  IzFbHost = interface
    ['{B1E7D3A2-5C84-4F9E-A06B-2D9C71E4F8A3}']
    // Apre l'editor dell'oggetto indicato. Restituisce False se l'ospite non
    // ha un editor per quel tipo e non ha fatto niente.
    function OpenObject(const Session: TzFbSession; Kind: TMetadataElement; const Name: string): Boolean;

    // Apre uno script (o un'istruzione) in un editor nuovo della sessione.
    procedure OpenScript(const Session: TzFbSession; const Text: string);

    procedure Log(const Text: string; Level: TzFbLogLevel);
  end;

  IzFbSessionOpener = interface
    ['{4C8E2B71-9A3D-4F56-B0E2-7D19A6C3F584}']
    // Collega la registrazione e restituisce la sua sessione, già con i
    // metadati letti; nil se l'utente rinuncia (password non data). Un
    // errore di collegamento esce come eccezione.
    function OpenRegistration(Registration: TzFbDatabaseRegistration): TzFbSession;
  end;

// Ospite di un frame: il primo fra Candidate (di solito la form che contiene
// il frame) e Application.MainForm che implementa IzFbHost; nil se nessuno.
function HostOf(Candidate: TComponent): IzFbHost;

// Come HostOf, per IzFbSessionOpener; nil se l'ospite non la implementa.
function SessionOpenerOf(Candidate: TComponent): IzFbSessionOpener;

// Nome leggibile di un tipo di oggetto, per messaggi e menu.
function MetadataElementCaption(Kind: TMetadataElement): string;

implementation

uses
  Vcl.Forms;

function HostOf(Candidate: TComponent): IzFbHost;
begin
  Result := nil;

  if Assigned(Candidate) and Supports(Candidate, IzFbHost, Result) then
    Exit;

  if Assigned(Application) and Assigned(Application.MainForm) then
    if not Supports(Application.MainForm, IzFbHost, Result) then
      Result := nil;
end;

function SessionOpenerOf(Candidate: TComponent): IzFbSessionOpener;
begin
  Result := nil;

  if Assigned(Candidate) and Supports(Candidate, IzFbSessionOpener, Result) then
    Exit;

  if Assigned(Application) and Assigned(Application.MainForm) then
    if not Supports(Application.MainForm, IzFbSessionOpener, Result) then
      Result := nil;
end;

function MetadataElementCaption(Kind: TMetadataElement): string;
begin
  case Kind of
    meDomain:
      Result := 'dominio';
    meTable:
      Result := 'tabella';
    meView:
      Result := 'vista';
    meStoredProc:
      Result := 'procedura';
    meFunc:
      Result := 'funzione';
    mePackage:
      Result := 'package';
    meTrigger:
      Result := 'trigger';
    meSequence:
      Result := 'generatore';
    meException:
      Result := 'eccezione';
    meRole:
      Result := 'ruolo';
    meIndex:
      Result := 'indice';
    meCharacterSet:
      Result := 'set di caratteri';
    meCollation:
      Result := 'collation';
    meUser:
      Result := 'utente';
  else
    Result := 'oggetto';
  end;
end;

end.
