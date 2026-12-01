// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-18
// ---------------------------------------------------------------------------
unit Test.zCollection.NomiDoppi;

// Test DUnitX della prevenzione dei nomi doppi nel dizionario LZ (lavoro
// OUT\20261111-voci-doppie-nel-dizionario-lz, rilascio 004):
// - indice per nome di TzCollection<T> (IndexEnabled): senza distinzione di
//   maiuscole e allineato dopo aggiunte, eliminazioni, rinomine e riordini;
// - ValidateName con NameDuplicates (ndAllow, ndAutoRename, ndRaiseError),
//   sospeso durante il caricamento e fra DisableValidateName ed EnableValidateName;
// - caricamento di un dizionario che ha gia' nomi doppi: deve riuscire;
// - TzSystem: ndRaiseError sulle collection di primo livello, elenco dei doppi;
// - Patcher: "modifica" di un nome doppio in conflitto, "elimina" ammessa;
// - TzSystemVerifier.VerifyDuplicates: tutte le collection, gravita' errore.
//
// TzSystem e' un oggetto unico di processo (la variabile Base): la seconda
// classe di prove ne crea uno in Setup e lo libera in TearDown.

interface

uses
  System.SysUtils,
  System.Classes,
  DUnitX.TestFramework,
  zCollection,
  zCollection.Patcher,
  zSystem,
  zSystem.Collections,
  zSystemVerifier;

type
  [TestFixture]
  TTestNomiDoppiCollection = class
  private
    FVoci: TzTips;
    function Aggiungi(const Nome: string): TzTip;
    function TestoConDoppi: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Indice_SenzaDistinzioneDiMaiuscole;
    [Test]
    procedure Indice_SegueGetConAggiunta;
    [Test]
    procedure Indice_SegueEliminazione;
    [Test]
    procedure Indice_SegueRinomina;
    [Test]
    procedure Indice_SegueRiordino;
    [Test]
    procedure Indice_StartPosEsclusioneUsanoLaScansione;
    [Test]
    procedure Indice_ADoppioniTrovaLaPrima;
    [Test]
    procedure Domini_IndiceAccesoESpento_TrovaLeVoci;

    [Test]
    procedure Validazione_ndAllow_AmmetteIlDoppio;
    [Test]
    procedure Validazione_ndRaiseError_RifiutaIlDoppio;
    [Test]
    procedure Validazione_ndRaiseError_RifiutaAncheConAltreMaiuscole;
    [Test]
    procedure Validazione_ndRaiseError_StessoNomeAltreMaiuscole_Ammesso;
    [Test]
    procedure Validazione_ndAutoRename_AggiungeIlSuffisso;
    [Test]
    procedure Validazione_Sospesa_AmmetteIlDoppio;
    [Test]
    procedure Validazione_SospensioneAnnidata;
    [Test]
    procedure Caricamento_ConDoppi_Riesce;

    [Test]
    procedure Doppi_SenzaDistinzioneDiMaiuscole;

    // ZBASE-COL-015 (ex DIV-COL-1, corretta il 2026-11-18, voce R-201): una collezione
    // letta dall'archivio e poi svuotata si salva vuota; una mai letta no
    [Test]
    procedure LoadedFromStream_MaiLetta_Falso;
    [Test]
    procedure LoadedFromStream_DopoLaLettura_VeroAncheSeSiSvuota;
    [Test]
    procedure CollezioneSvuotata_ViaDiAndataERitorno_RestaVuota;
  end;

  [TestFixture]
  TTestNomiDoppiDizionario = class
  private
    FSistema: TzSystem;
    procedure CaricaTipsConDoppi;
    function Patch(const Operazioni: string): TzCollectionPatch;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Sistema_CollectionDiPrimoLivello_RifiutanoIDoppi;
    [Test]
    procedure Sistema_CaricamentoConDoppi_RiesceEDElencaIDoppi;
    [Test]
    procedure Patcher_ModificaDiUnNomeDoppio_Conflitto;
    [Test]
    procedure Patcher_ModificaDiUnNomeUnico_Applicabile;
    [Test]
    procedure Patcher_DueEliminazioni_TolgonoEntrambeLeVoci;
    [Test]
    procedure Verificatore_DoppioInUnaCollectionQualunque_Errore;
  end;

implementation

{ TTestNomiDoppiCollection }

procedure TTestNomiDoppiCollection.Setup;
begin
  // non ordinata: le posizioni restano quelle di inserimento
  FVoci := TzTips.Create(TzTip, 'Tips', -1, nil, False);
end;

procedure TTestNomiDoppiCollection.TearDown;
begin
  FreeAndNil(FVoci);
end;

function TTestNomiDoppiCollection.Aggiungi(const Nome: string): TzTip;
begin
  Result := FVoci.Add;
  Result.Name := Nome;
end;

// Testo DFM di una collection con due voci "DOPPIA" (e una "UNICA"),
// prodotto da una collection che ammette i doppi
function TTestNomiDoppiCollection.TestoConDoppi: string;
var
  Origine: TzTips;
  Voce: TzTip;
begin
  Origine := TzTips.Create(TzTip, 'Tips', -1, nil, False);
  try
    Voce := Origine.Add;
    Voce.Name := 'DOPPIA';
    Voce.Description := 'prima';
    Voce := Origine.Add;
    Voce.Name := 'UNICA';
    Voce := Origine.Add;
    Voce.Name := 'DOPPIA';
    Voce.Description := 'seconda';
    Result := Origine.AsDFM;
  finally
    Origine.Free;
  end;
end;

procedure TTestNomiDoppiCollection.Indice_SenzaDistinzioneDiMaiuscole;
begin
  Aggiungi('ANAGRAFICA');
  Aggiungi('CLIENTI');
  FVoci.IndexEnabled := True;

  Assert.AreEqual(1, FVoci.IndexOf('clienti'), 'con l''indice acceso la ricerca non deve distinguere le maiuscole');
  Assert.AreEqual(1, FVoci.IndexOf('Clienti'));
end;

procedure TTestNomiDoppiCollection.Indice_SegueGetConAggiunta;
var
  Voce: TzTip;
begin
  Aggiungi('A');
  FVoci.IndexEnabled := True;

  Voce := FVoci.Get('B', True);
  Assert.IsTrue(Voce.IsNew);
  Assert.AreEqual(1, FVoci.IndexOf('B'), 'la voce aggiunta da Get deve entrare nell''indice');
  Assert.AreSame(Voce, FVoci.Get('b', True), 'una seconda Get non deve creare un doppione');
  Assert.AreEqual(2, FVoci.Count);
end;

procedure TTestNomiDoppiCollection.Indice_SegueEliminazione;
begin
  Aggiungi('A');
  Aggiungi('B');
  Aggiungi('C');
  FVoci.IndexEnabled := True;

  FVoci.Delete(0);

  Assert.AreEqual(-1, FVoci.IndexOf('A'));
  Assert.AreEqual(0, FVoci.IndexOf('B'), 'dopo un''eliminazione le posizioni scalano');
  Assert.AreEqual(1, FVoci.IndexOf('C'));
end;

procedure TTestNomiDoppiCollection.Indice_SegueRinomina;
begin
  Aggiungi('A');
  Aggiungi('B');
  FVoci.IndexEnabled := True;

  FVoci[0].Name := 'Z';

  Assert.AreEqual(-1, FVoci.IndexOf('A'), 'il nome vecchio non deve piu'' trovarsi');
  Assert.AreEqual(0, FVoci.IndexOf('Z'));
  Assert.AreEqual(1, FVoci.IndexOf('B'));
end;

procedure TTestNomiDoppiCollection.Indice_SegueRiordino;
var
  Ordinata: TzTips;
  Voce: TzTip;
  Nome: string;
begin
  Ordinata := TzTips.Create(TzTip, 'Tips', -1, nil, True);
  try
    Ordinata.IndexEnabled := True;

    // ogni aggiunta riordina la collection (Update -> Sort)
    for Nome in TArray<string>.Create('M', 'C', 'X', 'A', 'K') do
    begin
      Voce := Ordinata.Add;
      Voce.Name := Nome;
      Ordinata.Sort;
    end;

    for Nome in TArray<string>.Create('A', 'C', 'K', 'M', 'X') do
      Assert.AreEqual(Nome, Ordinata[Ordinata.IndexOf(Nome)].Name, 'dopo il riordino l''indice deve dare la posizione giusta di ' + Nome);
  finally
    Ordinata.Free;
  end;
end;

procedure TTestNomiDoppiCollection.Indice_StartPosEsclusioneUsanoLaScansione;
begin
  FVoci.NameDuplicates := ndAllow;
  Aggiungi('A');
  Aggiungi('B');
  Aggiungi('A');
  FVoci.IndexEnabled := True;

  Assert.AreEqual(2, FVoci.IndexOf('A', 1), 'StartPos deve valere anche con l''indice acceso');
  Assert.AreEqual(2, FVoci.IndexOf('A', 0, 0), 'ExcludeIndex deve valere anche con l''indice acceso');
  Assert.AreEqual(1, FVoci.IndexOf('b', 0, -1, True), 'UseStartingWith deve valere anche con l''indice acceso');
end;

procedure TTestNomiDoppiCollection.Indice_ADoppioniTrovaLaPrima;
begin
  Aggiungi('A');
  Aggiungi('B');
  Aggiungi('a');
  FVoci.IndexEnabled := True;

  Assert.AreEqual(0, FVoci.IndexOf('A'), 'come la scansione, a parita'' di nome vale la posizione piu'' bassa');
  FVoci.IndexEnabled := False;
  Assert.AreEqual(0, FVoci.IndexOf('A'));
end;

procedure TTestNomiDoppiCollection.Domini_IndiceAccesoESpento_TrovaLeVoci;
var
  Domini: TzDomains;
  Dominio: TzDomain;
begin
  Domini := TzDomains.Create(TzDomain, 'DataDictionary', -1, nil, False);
  try
    Domini.NameDuplicates := ndRaiseError;
    Dominio := Domini.Add;
    Dominio.Name := 'CLIENTI.ID_CLIENTE';

    // come InitDataDictionary: indice acceso, Get con aggiunta e nome riassegnato
    Domini.BeginUpdate;
    try
      Domini.IndexEnabled := True;
      Dominio := Domini.Get('CLIENTI.NOME', True);
      Dominio.Name := 'CLIENTI.NOME';
      Dominio := Domini.Get('clienti.id_cliente', True);
      Dominio.Name := 'clienti.id_cliente';
      Domini.IndexEnabled := False;
    finally
      Domini.EndUpdate;
    end;

    Assert.AreEqual(2, Domini.Count, 'Get non deve creare doppioni con l''indice acceso');
    Assert.AreEqual(0, Domini.IndexOf('CLIENTI.ID_CLIENTE'));
    Assert.AreEqual(1, Domini.IndexOf('clienti.nome'), 'spento l''indice, la ricerca passa dall''indice di TzDomains');
  finally
    Domini.Free;
  end;
end;

procedure TTestNomiDoppiCollection.Validazione_ndAllow_AmmetteIlDoppio;
begin
  FVoci.NameDuplicates := ndAllow;
  Aggiungi('A');
  Aggiungi('A');

  Assert.AreEqual(2, FVoci.Count);
  Assert.AreEqual('A', FVoci[1].Name);
end;

procedure TTestNomiDoppiCollection.Validazione_ndRaiseError_RifiutaIlDoppio;
var
  Voce: TzTip;
begin
  FVoci.NameDuplicates := ndRaiseError;
  Aggiungi('A');
  Voce := FVoci.Add;

  Assert.WillRaise(
    procedure
    begin
      Voce.Name := 'A';
    end, EzCollectionDuplicateName);

  Assert.AreEqual('', Voce.Name, 'il nome rifiutato non deve restare assegnato');
end;

procedure TTestNomiDoppiCollection.Validazione_ndRaiseError_RifiutaAncheConAltreMaiuscole;
var
  Voce: TzTip;
begin
  FVoci.NameDuplicates := ndRaiseError;
  Aggiungi('Clienti');
  Voce := Aggiungi('Altro');

  Assert.WillRaise(
    procedure
    begin
      Voce.Name := 'CLIENTI';
    end, EzCollectionDuplicateName);
end;

procedure TTestNomiDoppiCollection.Validazione_ndRaiseError_StessoNomeAltreMaiuscole_Ammesso;
var
  Voce: TzTip;
begin
  FVoci.NameDuplicates := ndRaiseError;
  Voce := Aggiungi('clienti');
  Aggiungi('ALTRO');

  Voce.Name := 'CLIENTI';

  Assert.AreEqual('CLIENTI', Voce.Name, 'cambiare solo le maiuscole del proprio nome non crea un doppione');
end;

procedure TTestNomiDoppiCollection.Validazione_ndAutoRename_AggiungeIlSuffisso;
begin
  FVoci.NameDuplicates := ndAutoRename;
  Aggiungi('A');
  Aggiungi('A_1');

  Assert.AreEqual('A_2', Aggiungi('A').Name);
end;

procedure TTestNomiDoppiCollection.Validazione_Sospesa_AmmetteIlDoppio;
var
  Copia: TzTip;
begin
  FVoci.NameDuplicates := ndRaiseError;
  Aggiungi('LK_PARTENZA').Description := 'descrizione';

  // come "Nuovo Lookup": Add, Assign (ricopia il nome), poi rinomina
  FVoci.DisableValidateName;
  try
    Copia := FVoci.Add;
    Copia.Assign(FVoci[0]);
  finally
    FVoci.EnableValidateName;
  end;

  Assert.AreEqual('LK_PARTENZA', Copia.Name, 'con il controllo sospeso il nome doppio temporaneo e'' ammesso');
  Copia.Name := 'LK_COPIA';
  Assert.AreEqual('LK_COPIA', Copia.Name);
  Assert.IsTrue(FVoci.ValidateNameEnabled, 'EnableValidateName deve rimettere il controllo');

  Assert.WillRaise(
    procedure
    begin
      Copia.Name := 'LK_PARTENZA';
    end, EzCollectionDuplicateName, 'riacceso il controllo, la rinomina verso un nome esistente si rifiuta');
end;

procedure TTestNomiDoppiCollection.Validazione_SospensioneAnnidata;
begin
  FVoci.NameDuplicates := ndRaiseError;

  FVoci.DisableValidateName;
  FVoci.DisableValidateName;
  FVoci.EnableValidateName;
  Assert.IsFalse(FVoci.ValidateNameEnabled, 'le sospensioni si annidano');
  FVoci.EnableValidateName;
  Assert.IsTrue(FVoci.ValidateNameEnabled);

  // una chiamata in piu' non porta il contatore sotto zero
  FVoci.EnableValidateName;
  FVoci.DisableValidateName;
  Assert.IsFalse(FVoci.ValidateNameEnabled);
  FVoci.EnableValidateName;
end;

procedure TTestNomiDoppiCollection.Caricamento_ConDoppi_Riesce;
begin
  FVoci.NameDuplicates := ndRaiseError;

  FVoci.AsDFM := TestoConDoppi;

  Assert.AreEqual(3, FVoci.Count, 'un dizionario con nomi doppi deve potersi aprire');
  Assert.AreEqual('DOPPIA', FVoci.GetDuplicateNames);
  Assert.IsFalse(FVoci.Loading, 'finito il caricamento il controllo torna attivo');

  Assert.WillRaise(
    procedure
    begin
      FVoci.Add.Name := 'UNICA';
    end, EzCollectionDuplicateName, 'dopo il caricamento i nomi nuovi si controllano');
end;

procedure TTestNomiDoppiCollection.LoadedFromStream_MaiLetta_Falso;
begin
  Aggiungi('A');
  FVoci.Clear;

  Assert.IsFalse(FVoci.LoadedFromStream, 'una collezione costruita a mano non e'' stata letta dall''archivio');
end;

procedure TTestNomiDoppiCollection.LoadedFromStream_DopoLaLettura_VeroAncheSeSiSvuota;
begin
  FVoci.AsDFM := TestoConDoppi;

  Assert.IsTrue(FVoci.LoadedFromStream);

  FVoci.Clear;

  Assert.AreEqual(0, FVoci.Count);
  Assert.IsTrue(FVoci.LoadedFromStream, 'svuotata dopo la lettura: va salvata vuota, non saltata');
end;

procedure TTestNomiDoppiCollection.CollezioneSvuotata_ViaDiAndataERitorno_RestaVuota;
var
  Letta: TzTips;
  Testo: string;
begin
  FVoci.AsDFM := TestoConDoppi;
  FVoci.Clear;
  // il JSON e' il formato di scrittura dell'archivio: una collezione vuota produce un testo non vuoto
  Testo := FVoci.AsJSON;
  Assert.AreNotEqual('', Trim(Testo), 'la collezione vuota deve produrre un membro da scrivere nell''archivio');

  Letta := TzTips.Create(TzTip, 'Tips', -1, nil, False);
  try
    Letta.AsDFM := TestoConDoppi;
    Assert.AreEqual(3, Letta.Count);

    Letta.AsJSON := Testo;

    Assert.AreEqual(0, Letta.Count, 'rileggere la collezione salvata vuota non deve far ricomparire gli elementi');
  finally
    Letta.Free;
  end;
end;

procedure TTestNomiDoppiCollection.Doppi_SenzaDistinzioneDiMaiuscole;
begin
  FVoci.NameDuplicates := ndAllow;
  Aggiungi('Clienti');
  Aggiungi('B');
  Aggiungi('CLIENTI');
  Aggiungi('b');
  Aggiungi('B');

  Assert.AreEqual('Clienti' + sLineBreak + 'B (3)', FVoci.GetDuplicateNames);
  Assert.AreEqual(FVoci.GetDuplicateNames, FVoci.GetDuplicates);
end;

{ TTestNomiDoppiDizionario }

procedure TTestNomiDoppiDizionario.Setup;
begin
  FSistema := TzSystem.Create(nil);
end;

procedure TTestNomiDoppiDizionario.TearDown;
begin
  FreeAndNil(FSistema);
end;

// zTips con due voci "DOPPIA" e una "UNICA", caricate come da un archivio
procedure TTestNomiDoppiDizionario.CaricaTipsConDoppi;
var
  Origine: TzTips;
  Voce: TzTip;
begin
  Origine := TzTips.Create(TzTip, 'Tips', -1, nil, False);
  try
    Voce := Origine.Add;
    Voce.Name := 'DOPPIA';
    Voce.Description := 'prima';
    Voce := Origine.Add;
    Voce.Name := 'UNICA';
    Voce := Origine.Add;
    Voce.Name := 'DOPPIA';
    Voce.Description := 'seconda';

    FSistema.zTips.AsDFM := Origine.AsDFM;
  finally
    Origine.Free;
  end;
end;

function TTestNomiDoppiDizionario.Patch(const Operazioni: string): TzCollectionPatch;
begin
  Result := TzCollectionPatch.Create(
    '{"formato": "zCollection.Patch", "versione": 1, "applicazione": "Prova", "id": "PROVA-NOMI-DOPPI", ' +
    '"operazioni": [' + Operazioni + ']}');
end;

procedure TTestNomiDoppiDizionario.Sistema_CollectionDiPrimoLivello_RifiutanoIDoppi;
var
  Raccolta: TzCustomCollection;
begin
  for Raccolta in FSistema.DictionaryCollections do
    Assert.AreEqual(Ord(ndRaiseError), Ord(Raccolta.NameDuplicates), Raccolta.ClassName + ' deve rifiutare i nomi doppi');

  Assert.AreEqual(Length(LzCollections(FSistema)), Length(FSistema.DictionaryCollections), 'DictionaryCollections e LzCollections devono elencare le stesse collection');

  FSistema.zDbViews.Add.Name := 'VISTA';
  Assert.WillRaise(
    procedure
    begin
      FSistema.zDbViews.Add.Name := 'vista';
    end, EzCollectionDuplicateName);
end;

procedure TTestNomiDoppiDizionario.Sistema_CaricamentoConDoppi_RiesceEDElencaIDoppi;
begin
  Assert.AreEqual('', FSistema.DuplicateNamesReport, 'un dizionario vuoto non ha doppi');

  CaricaTipsConDoppi;

  Assert.AreEqual(3, FSistema.zTips.Count);
  Assert.AreEqual('TzTips: DOPPIA', FSistema.DuplicateNamesReport);
end;

procedure TTestNomiDoppiDizionario.Patcher_ModificaDiUnNomeDoppio_Conflitto;
var
  Documento: TzCollectionPatch;
begin
  CaricaTipsConDoppi;

  Documento := Patch('{"op": "modifica", "collection": "TzTips", "item": "DOPPIA", "imposta": {"Description": "nuova"}}');
  try
    Assert.IsFalse(Documento.Verify(LzCollectionResolver(FSistema)), 'la modifica di un nome doppio deve andare in conflitto');
    Assert.AreEqual(Ord(poConflitto), Ord(Documento.Operations[0].Outcome));
    Assert.Contains(Documento.Operations[0].Message, 'piu'' voci');
  finally
    Documento.Free;
  end;
end;

procedure TTestNomiDoppiDizionario.Patcher_ModificaDiUnNomeUnico_Applicabile;
var
  Documento: TzCollectionPatch;
begin
  CaricaTipsConDoppi;

  Documento := Patch('{"op": "modifica", "collection": "TzTips", "item": "UNICA", "imposta": {"Description": "nuova"}}');
  try
    Documento.Apply(LzCollectionResolver(FSistema));
    Assert.AreEqual('nuova', FSistema.zTips.Get('UNICA', False).Description);
  finally
    Documento.Free;
  end;
end;

procedure TTestNomiDoppiDizionario.Patcher_DueEliminazioni_TolgonoEntrambeLeVoci;
var
  Documento: TzCollectionPatch;
begin
  CaricaTipsConDoppi;

  Documento := Patch(
    '{"op": "elimina", "collection": "TzTips", "item": "DOPPIA"}, ' +
    '{"op": "elimina", "collection": "TzTips", "item": "DOPPIA"}, ' +
    '{"op": "aggiungi", "collection": "TzTips", "valore": {"Name": "DOPPIA", "Description": "giusta"}}');
  try
    Documento.Apply(LzCollectionResolver(FSistema));

    Assert.AreEqual(2, FSistema.zTips.Count);
    Assert.AreEqual('giusta', FSistema.zTips.Get('DOPPIA', False).Description);
    Assert.AreEqual('', FSistema.DuplicateNamesReport, 'dopo la sanatura non restano doppi');
  finally
    Documento.Free;
  end;
end;

procedure TTestNomiDoppiDizionario.Verificatore_DoppioInUnaCollectionQualunque_Errore;
var
  Verificatore: TzSystemVerifier;
  Risultati: TzVerifyResults;
  Risultato: TzVerifyResult;
  Trovati: Integer;
begin
  // zTips: prima del rilascio 004 VerifyDuplicates guardava solo DataSets, Lookups e DataDictionary
  CaricaTipsConDoppi;

  Risultati := TzVerifyResults.Create;
  try
    Verificatore := TzSystemVerifier.Create(FSistema, nil);
    try
      Verificatore.StopOnFirstError := False;
      Verificatore.CheckSql := False;
      Verificatore.CheckEmptySelect := False;
      Verificatore.CheckStoredProcs := False;
      Verificatore.CheckLookups := False;
      Verificatore.CheckDuplicates := True;
      Verificatore.VerifyAll(Risultati);
    finally
      Verificatore.Free;
    end;

    Trovati := 0;
    for Risultato in Risultati do
      if Risultato.Category = vcDuplicate then
      begin
        Inc(Trovati);
        Assert.AreEqual(Ord(vsError), Ord(Risultato.Severity), 'un nome doppio e'' un errore');
        Assert.AreEqual('DOPPIA', Risultato.ObjectName);
      end;

    Assert.AreEqual(1, Trovati);
  finally
    Risultati.Free;
  end;
end;

initialization

TDUnitX.RegisterTestFixture(TTestNomiDoppiCollection);
TDUnitX.RegisterTestFixture(TTestNomiDoppiDizionario);

end.
