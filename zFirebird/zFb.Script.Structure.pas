// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-13
// ---------------------------------------------------------------------------
unit zFb.Script.Structure;

// Riepilogo della struttura di uno script, per l'albero a sinistra
// dell'editor (come lo "Script Explorer" di IBExpert): cosa crea, modifica
// o elimina lo script, raggruppato per tipo di oggetto, e cosa fa ai dati.
//
// Viene da zFbScript.Struttura (2026-10-20), con gli stessi identificatori
// italiani e il prefisso TzFb, come zFb.Script.Splitter: la migrazione di
// zFbScript alla libreria e' un cambio di uses. Rispetto all'originale ogni
// nodo porta anche Oggetto, il nome dell'oggetto a cui appartiene, perche'
// il pannello di script (zFb.ScriptPanel) ne fa un collegamento all'editor
// dell'oggetto.
//
//   Tabelle (3)
//     ASR_MODULI                ALTER
//       ADD DATA_SCADENZA       ALTER
//       DATA_SCADENZA POSITION  ALTER
//     ...
//   Procedure (5)
//   DML (12)
//     ASR_MODULI                INSERT x10
//
// Non ha niente di grafico: da il testo di uno script restituisce l'elenco
// piatto dei nodi nell'ordine in cui vanno mostrati, ciascuno col suo
// livello e la riga dello script a cui portare l'editor. Le istruzioni le
// da' DividiScript di zFb.Script.Splitter, le stesse che esegue l'esecutore, quindi anche i corpi
// di procedure e trigger con SET TERM arrivano interi e il loro contenuto
// non finisce nell'albero.
//
// Regole:
//  - per ogni istruzione si leggono solo le prime parole (la testa): il
//    corpo non si analizza, salvo la ricerca della prima FROM di una SELECT;
//  - gli oggetti stanno nell'ordine in cui compaiono nello script, non in
//    ordine alfabetico: lo script si legge dall'alto, e l'albero deve
//    seguirlo;
//  - piu' istruzioni uguali di fila sullo stesso oggetto (cento INSERT in
//    una tabella) diventano una voce sola con il conteggio, che porta alla
//    prima;
//  - un'istruzione che il riconoscitore non conosce va in "Altro", mai
//    scartata: un albero che nasconde un'istruzione fa credere che lo
//    script non la contenga.

interface

type
  TzFbCategoriaStruttura = (csComandi, csDomini, csGeneratori, csEccezioni, csTabelle, csViste, csIndici, csProcedure, csFunzioni, csPacchetti, csTrigger,
    csRuoli, csPrivilegi, csAltro, csDml);

  TzFbNodoStruttura = record
    // 0 categoria, 1 oggetto, 2 istruzione dell'oggetto
    Livello: Integer;
    Categoria: TzFbCategoriaStruttura;
    Testo: string;
    Operazione: string;
    // riga dello script (da 1) a cui portare l'editor
    Riga: Integer;
    // nome dell'oggetto (livelli 1 e 2) come compare nello script, senza le
    // virgolette; vuoto per le categorie e per i nodi che non sono un
    // oggetto del database (comandi, blocchi anonimi, sottoquery)
    Oggetto: string;
  end;

  TzFbStruttura = TArray<TzFbNodoStruttura>;

function AnalizzaStruttura(const Testo: string): TzFbStruttura;

function NomeCategoriaStruttura(Categoria: TzFbCategoriaStruttura): string;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  zFb.Script.Splitter;

type
  TzFbVoceStruttura = record
    Categoria: TzFbCategoriaStruttura;
    Oggetto: string;
    Operazione: string;
    Dettaglio: string;
    Riga: Integer;
    // istruzioni uguali di fila riunite in questa voce
    Conteggio: Integer;
  end;

  TParole = TArray<string>;

const
  // Fra quante parole si cerca la FROM di una SELECT: una SELECT con una
  // lista di colonne lunga oltre questo limite finisce senza tabella
  ParoleMassimeSelect = 400;
  ParoleMassimeTesta = 40;

function NomeCategoriaStruttura(Categoria: TzFbCategoriaStruttura): string;
begin
  case Categoria of
    csComandi:
      Result := 'Comandi';
    csDomini:
      Result := 'Domini';
    csGeneratori:
      Result := 'Generatori';
    csEccezioni:
      Result := 'Eccezioni';
    csTabelle:
      Result := 'Tabelle';
    csViste:
      Result := 'Viste';
    csIndici:
      Result := 'Indici';
    csProcedure:
      Result := 'Procedure';
    csFunzioni:
      Result := 'Funzioni';
    csPacchetti:
      Result := 'Pacchetti';
    csTrigger:
      Result := 'Trigger';
    csRuoli:
      Result := 'Ruoli e utenti';
    csPrivilegi:
      Result := 'Privilegi';
    csDml:
      Result := 'DML';
  else
    Result := 'Altro';
  end;
end;

// ---------------------------------------------------------------------------
// Lettura delle parole
// ---------------------------------------------------------------------------

function CarattereParola(Carattere: Char): Boolean;
begin
  Result := CharInSet(Carattere, ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '_', '$']) or (Carattere > #127);
end;

// Le prime Massimo parole del testo: commenti e spazi saltati, identificatori
// fra virgolette senza le virgolette, ogni stringa ridotta a un apice, ogni
// segno di punteggiatura una parola a se'.
function LeggiParole(const Testo: string; Massimo: Integer): TParole;
var
  Elenco: TList<string>;
  Posizione, Lunghezza, Inizio: Integer;
  Identificatore: string;
begin
  Elenco := TList<string>.Create;
  try
    Lunghezza := Length(Testo);
    Posizione := 1;

    while (Posizione <= Lunghezza) and (Elenco.Count < Massimo) do
    begin
      if CharInSet(Testo[Posizione], [' ', #9, #10, #13, #12]) then
        Inc(Posizione)
      else if (Testo[Posizione] = '-') and (Posizione < Lunghezza) and (Testo[Posizione + 1] = '-') then
      begin
        while (Posizione <= Lunghezza) and not CharInSet(Testo[Posizione], [#10, #13]) do
          Inc(Posizione);
      end
      else if (Testo[Posizione] = '/') and (Posizione < Lunghezza) and (Testo[Posizione + 1] = '*') then
      begin
        Inc(Posizione, 2);

        while (Posizione < Lunghezza) and not((Testo[Posizione] = '*') and (Testo[Posizione + 1] = '/')) do
          Inc(Posizione);

        Inc(Posizione, 2);
      end
      else if Testo[Posizione] = '''' then
      begin
        Inc(Posizione);

        while Posizione <= Lunghezza do
        begin
          if Testo[Posizione] = '''' then
          begin
            if (Posizione < Lunghezza) and (Testo[Posizione + 1] = '''') then
              Inc(Posizione, 2)
            else
              Break;
          end
          else
            Inc(Posizione);
        end;

        Inc(Posizione);
        Elenco.Add('''');
      end
      else if Testo[Posizione] = '"' then
      begin
        Identificatore := '';
        Inc(Posizione);

        while Posizione <= Lunghezza do
        begin
          if Testo[Posizione] = '"' then
          begin
            if (Posizione < Lunghezza) and (Testo[Posizione + 1] = '"') then
            begin
              Identificatore := Identificatore + '"';
              Inc(Posizione, 2);
            end
            else
              Break;
          end
          else
          begin
            Identificatore := Identificatore + Testo[Posizione];
            Inc(Posizione);
          end;
        end;

        Inc(Posizione);
        Elenco.Add(Identificatore);
      end
      else if CarattereParola(Testo[Posizione]) then
      begin
        Inizio := Posizione;

        while (Posizione <= Lunghezza) and CarattereParola(Testo[Posizione]) do
          Inc(Posizione);

        Elenco.Add(Copy(Testo, Inizio, Posizione - Inizio));
      end
      else
      begin
        Elenco.Add(Testo[Posizione]);
        Inc(Posizione);
      end;
    end;

    Result := Elenco.ToArray;
  finally
    Elenco.Free;
  end;
end;

function Parola(const Parole: TParole; Indice: Integer): string;
begin
  if (Indice >= 0) and (Indice < Length(Parole)) then
    Result := Parole[Indice]
  else
    Result := '';
end;

function Uguale(const Parole: TParole; Indice: Integer; const Chiave: string): Boolean;
begin
  Result := SameText(Parola(Parole, Indice), Chiave);
end;

function EUnaDi(const Parole: TParole; Indice: Integer; const Chiavi: array of string): Boolean;
var
  Chiave: string;
begin
  Result := False;

  for Chiave in Chiavi do
    if Uguale(Parole, Indice, Chiave) then
      Exit(True);
end;

// Un nome con i suoi qualificatori (A.B.C), da Indice in poi; Indice resta
// sulla parola successiva.
function LeggiNome(const Parole: TParole; var Indice: Integer): string;
begin
  Result := Parola(Parole, Indice);
  Inc(Indice);

  while (Parola(Parole, Indice) = '.') and (Parola(Parole, Indice + 1) <> '') do
  begin
    Result := Result + '.' + Parola(Parole, Indice + 1);
    Inc(Indice, 2);
  end;
end;

// Le parole da Indice, al massimo Quante, unite da spazi: il dettaglio di
// un ALTER (ADD CAMPO, ALTER CAMPO POSITION 3). Si ferma alla parentesi e al
// punto e virgola.
function Seguito(const Parole: TParole; Indice, Quante: Integer): string;
var
  Contate: Integer;
begin
  Result := '';
  Contate := 0;

  while (Contate < Quante) and (Indice < Length(Parole)) and (Parole[Indice] <> '(') and (Parole[Indice] <> ';') do
  begin
    if Result <> '' then
      Result := Result + ' ';

    Result := Result + Parole[Indice];
    Inc(Contate);
    Inc(Indice);
  end;
end;

// ---------------------------------------------------------------------------
// Riconoscimento di un'istruzione
// ---------------------------------------------------------------------------

// La categoria del tipo di oggetto che comincia a Indice; Saltate e' il
// numero di parole del tipo (PACKAGE BODY ne ha due). Falso se non e' un tipo
// noto.
function TipoOggetto(const Parole: TParole; Indice: Integer; out Categoria: TzFbCategoriaStruttura; out Saltate: Integer): Boolean;
begin
  Result := True;
  Saltate := 1;

  if Uguale(Parole, Indice, 'DOMAIN') then
    Categoria := csDomini
  else if EUnaDi(Parole, Indice, ['SEQUENCE', 'GENERATOR']) then
    Categoria := csGeneratori
  else if Uguale(Parole, Indice, 'EXCEPTION') then
    Categoria := csEccezioni
  else if EUnaDi(Parole, Indice, ['TABLE', 'COLUMN']) then
    Categoria := csTabelle
  else if Uguale(Parole, Indice, 'VIEW') then
    Categoria := csViste
  else if Uguale(Parole, Indice, 'INDEX') then
    Categoria := csIndici
  else if EUnaDi(Parole, Indice, ['PROCEDURE', 'PARAMETER']) then
    Categoria := csProcedure
  else if Uguale(Parole, Indice, 'FUNCTION') then
    Categoria := csFunzioni
  else if Uguale(Parole, Indice, 'PACKAGE') then
  begin
    Categoria := csPacchetti;

    if Uguale(Parole, Indice + 1, 'BODY') then
      Saltate := 2;
  end
  else if Uguale(Parole, Indice, 'TRIGGER') then
    Categoria := csTrigger
  else if EUnaDi(Parole, Indice, ['ROLE', 'USER']) then
    Categoria := csRuoli
  else
  begin
    Categoria := csAltro;
    Result := False;
  end;
end;

procedure ClassificaDdl(const Parole: TParole; var Voce: TzFbVoceStruttura);
var
  Indice, Saltate: Integer;
  Categoria: TzFbCategoriaStruttura;
  Azione: string;
begin
  Azione := UpperCase(Parola(Parole, 0));
  Indice := 1;

  if (Azione = 'CREATE') and Uguale(Parole, 1, 'OR') and EUnaDi(Parole, 2, ['ALTER', 'REPLACE']) then
  begin
    Azione := 'CREATE OR ' + UpperCase(Parola(Parole, 2));
    Indice := 3;
  end
  else if Azione = 'DECLARE' then
  begin
    // DECLARE EXTERNAL FUNCTION (UDF) e DECLARE FILTER
    Azione := 'CREATE';

    if Uguale(Parole, Indice, 'EXTERNAL') then
      Inc(Indice);
  end;

  // prima del tipo: GLOBAL TEMPORARY TABLE, UNIQUE e il verso dell'indice
  while EUnaDi(Parole, Indice, ['GLOBAL', 'TEMPORARY', 'UNIQUE', 'ASC', 'ASCENDING', 'DESC', 'DESCENDING']) do
    Inc(Indice);

  if TipoOggetto(Parole, Indice, Categoria, Saltate) then
  begin
    Inc(Indice, Saltate);
    Voce.Categoria := Categoria;
    Voce.Operazione := Azione;
    Voce.Oggetto := LeggiNome(Parole, Indice);

    // Un ALTER che tocca una parte dell'oggetto: quale parte. Per procedure,
    // funzioni, pacchetti e viste l'ALTER rifa' l'oggetto intero e il corpo
    // non si guarda.
    if Azione = 'ALTER' then
    begin
      if Categoria in [csTabelle, csDomini, csIndici, csGeneratori, csEccezioni] then
        Voce.Dettaglio := Seguito(Parole, Indice, 4)
      else if Categoria = csTrigger then
        Voce.Dettaglio := Seguito(Parole, Indice, 3);
    end
    else if (Categoria = csTrigger) and Uguale(Parole, Indice, 'FOR') then
      Voce.Dettaglio := 'FOR ' + Parola(Parole, Indice + 1);
  end
  else
  begin
    // un tipo che l'albero non conosce (COLLATION, SHADOW, FILTER...): si
    // mostra com'e', nel gruppo "Altro"
    Voce.Categoria := csAltro;
    Voce.Operazione := Azione;
    Voce.Oggetto := Seguito(Parole, Indice, 2);
  end;
end;

procedure ClassificaCommento(const Parole: TParole; var Voce: TzFbVoceStruttura);
var
  Indice, Saltate, Punto: Integer;
  Categoria: TzFbCategoriaStruttura;
  Nome: string;
begin
  Voce.Operazione := 'COMMENT';
  Indice := 2;

  if TipoOggetto(Parole, Indice, Categoria, Saltate) then
  begin
    Voce.Categoria := Categoria;
    Inc(Indice, Saltate);
    Nome := LeggiNome(Parole, Indice);

    // COMMENT ON COLUMN TABELLA.CAMPO e ON PARAMETER PROCEDURA.PARAMETRO:
    // l'oggetto e' la tabella (o la procedura), il campo e' il dettaglio
    if EUnaDi(Parole, 2, ['COLUMN', 'PARAMETER']) then
    begin
      Punto := LastDelimiter('.', Nome);

      if Punto > 0 then
      begin
        Voce.Oggetto := Copy(Nome, 1, Punto - 1);
        Voce.Dettaglio := Copy(Nome, Punto + 1, MaxInt);
        Exit;
      end;
    end;

    Voce.Oggetto := Nome;
  end
  else
  begin
    Voce.Categoria := csAltro;
    Voce.Oggetto := Seguito(Parole, 2, 2);
  end;
end;

procedure ClassificaPrivilegio(const Parole: TParole; var Voce: TzFbVoceStruttura);
var
  Indice, PosizioneOn: Integer;
  Privilegi: string;
begin
  Voce.Categoria := csPrivilegi;
  Voce.Operazione := UpperCase(Parola(Parole, 0));

  PosizioneOn := -1;

  for Indice := 1 to Length(Parole) - 1 do
    if Uguale(Parole, Indice, 'ON') then
    begin
      PosizioneOn := Indice;
      Break;
    end;

  if PosizioneOn < 0 then
  begin
    // GRANT RUOLO TO UTENTE: l'oggetto e' il ruolo
    Voce.Oggetto := Parola(Parole, 1);
    Exit;
  end;

  Privilegi := '';

  for Indice := 1 to PosizioneOn - 1 do
    Privilegi := Privilegi + Parole[Indice];

  Voce.Dettaglio := Privilegi;

  Indice := PosizioneOn + 1;

  // GRANT ... ON PROCEDURE NOME: la parola del tipo non e' il nome
  if EUnaDi(Parole, Indice, ['TABLE', 'PROCEDURE', 'FUNCTION', 'PACKAGE', 'VIEW', 'SEQUENCE', 'GENERATOR', 'DOMAIN', 'EXCEPTION', 'TRIGGER']) and
    (Parola(Parole, Indice + 1) <> '') and (Parola(Parole, Indice + 1) <> 'TO') then
    Inc(Indice);

  Voce.Oggetto := LeggiNome(Parole, Indice);
end;

procedure ClassificaSet(const Parole: TParole; var Voce: TzFbVoceStruttura);
begin
  if Uguale(Parole, 1, 'GENERATOR') then
  begin
    Voce.Categoria := csGeneratori;
    Voce.Oggetto := Parola(Parole, 2);
    Voce.Operazione := 'SET';
    Voce.Dettaglio := Seguito(Parole, 3, 2);
  end
  else if Uguale(Parole, 1, 'STATISTICS') and Uguale(Parole, 2, 'INDEX') then
  begin
    Voce.Categoria := csIndici;
    Voce.Oggetto := Parola(Parole, 3);
    Voce.Operazione := 'SET STATISTICS';
  end
  else
  begin
    // SET NAMES, SET SQL DIALECT, SET AUTODDL...: il comando e' l'oggetto, il
    // valore l'operazione
    Voce.Categoria := csComandi;

    if Uguale(Parole, 1, 'SQL') and Uguale(Parole, 2, 'DIALECT') then
    begin
      Voce.Oggetto := 'SET SQL DIALECT';
      Voce.Operazione := Seguito(Parole, 3, 1);
    end
    else
    begin
      Voce.Oggetto := 'SET ' + UpperCase(Parola(Parole, 1));
      Voce.Operazione := Seguito(Parole, 2, 3);
    end;
  end;
end;

// Il nome della prima tabella dopo la FROM di primo livello, fuori dalle
// parentesi; vuoto se non c'e'.
function PrimaTabella(const Parole: TParole): string;
var
  Indice, Seguente, Profondita: Integer;
begin
  Result := '';
  Profondita := 0;

  for Indice := 0 to Length(Parole) - 1 do
  begin
    if Parole[Indice] = '(' then
      Inc(Profondita)
    else if Parole[Indice] = ')' then
      Dec(Profondita)
    else if (Profondita = 0) and Uguale(Parole, Indice, 'FROM') then
    begin
      if Parola(Parole, Indice + 1) = '(' then
        Exit('(sottoquery)');

      Seguente := Indice + 1;
      Exit(LeggiNome(Parole, Seguente));
    end;
  end;
end;

procedure ClassificaDml(const Parole: TParole; var Voce: TzFbVoceStruttura);
var
  Indice: Integer;
begin
  Voce.Categoria := csDml;
  Voce.Operazione := UpperCase(Parola(Parole, 0));

  if Uguale(Parole, 0, 'INSERT') then
  begin
    Indice := 1;

    if Uguale(Parole, Indice, 'INTO') then
      Inc(Indice);

    Voce.Oggetto := LeggiNome(Parole, Indice);
  end
  else if Uguale(Parole, 0, 'UPDATE') then
  begin
    if Uguale(Parole, 1, 'OR') and Uguale(Parole, 2, 'INSERT') then
    begin
      Voce.Operazione := 'UPDATE OR INSERT';
      Indice := 3;

      if Uguale(Parole, Indice, 'INTO') then
        Inc(Indice);
    end
    else
      Indice := 1;

    Voce.Oggetto := LeggiNome(Parole, Indice);
  end
  else if Uguale(Parole, 0, 'DELETE') or Uguale(Parole, 0, 'MERGE') then
  begin
    Indice := 1;

    if EUnaDi(Parole, Indice, ['FROM', 'INTO']) then
      Inc(Indice);

    Voce.Oggetto := LeggiNome(Parole, Indice);
  end
  else if Uguale(Parole, 0, 'EXECUTE') and Uguale(Parole, 1, 'BLOCK') then
  begin
    Voce.Operazione := 'EXECUTE BLOCK';
    Voce.Oggetto := '(blocco anonimo)';
  end
  else if Uguale(Parole, 0, 'EXECUTE') and Uguale(Parole, 1, 'PROCEDURE') then
  begin
    Voce.Operazione := 'EXECUTE PROCEDURE';
    Indice := 2;
    Voce.Oggetto := LeggiNome(Parole, Indice);
  end
  else
  begin
    // SELECT e WITH: la tabella e' la prima dopo la FROM, se si trova
    Voce.Oggetto := PrimaTabella(Parole);

    if Voce.Oggetto = '' then
      Voce.Oggetto := '(senza tabella)';

    Voce.Operazione := 'SELECT';
  end;
end;

function Classifica(const Istruzione: TzFbIstruzioneScript; out Voce: TzFbVoceStruttura): Boolean;
var
  Parole: TParole;
  Prima: string;
begin
  Voce := Default (TzFbVoceStruttura);
  Voce.Riga := Istruzione.Riga;
  Voce.Conteggio := 1;

  // la testa dell'istruzione: per una SELECT serve di piu', per il resto
  // bastano le prime parole
  if SameText(Copy(TrimLeft(Istruzione.Testo), 1, 6), 'SELECT') or SameText(Copy(TrimLeft(Istruzione.Testo), 1, 4), 'WITH') then
    Parole := LeggiParole(Istruzione.Testo, ParoleMassimeSelect)
  else
    Parole := LeggiParole(Istruzione.Testo, ParoleMassimeTesta);

  Result := Length(Parole) > 0;

  if not Result then
    Exit;

  Prima := UpperCase(Parole[0]);

  if (Prima = 'CREATE') or (Prima = 'ALTER') or (Prima = 'RECREATE') or (Prima = 'DROP') or (Prima = 'DECLARE') then
    ClassificaDdl(Parole, Voce)
  else if Prima = 'COMMENT' then
    ClassificaCommento(Parole, Voce)
  else if (Prima = 'GRANT') or (Prima = 'REVOKE') then
    ClassificaPrivilegio(Parole, Voce)
  else if Prima = 'SET' then
    ClassificaSet(Parole, Voce)
  else if (Prima = 'INSERT') or (Prima = 'UPDATE') or (Prima = 'DELETE') or (Prima = 'MERGE') or (Prima = 'EXECUTE') or (Prima = 'SELECT') or
    (Prima = 'WITH') then
    ClassificaDml(Parole, Voce)
  else if (Prima = 'COMMIT') or (Prima = 'ROLLBACK') or (Prima = 'SAVEPOINT') or (Prima = 'RELEASE') or (Prima = 'CONNECT') or (Prima = 'INPUT') or
    (Prima = 'EXIT') or (Prima = 'QUIT') then
  begin
    Voce.Categoria := csComandi;
    Voce.Oggetto := Prima;
    Voce.Operazione := Seguito(Parole, 1, 3);
  end
  else
  begin
    Voce.Categoria := csAltro;
    Voce.Oggetto := Seguito(Parole, 0, 2);
  end;

  if Voce.Oggetto = '' then
    Voce.Oggetto := '(senza nome)';
end;

// ---------------------------------------------------------------------------
// Dalle voci ai nodi
// ---------------------------------------------------------------------------

function TestoOperazione(const Voce: TzFbVoceStruttura): string;
begin
  Result := Voce.Operazione;

  if Voce.Conteggio > 1 then
  begin
    if Result <> '' then
      Result := Result + ' ';

    Result := Result + 'x' + IntToStr(Voce.Conteggio);
  end;
end;

procedure AggiungiNodo(Nodi: TList<TzFbNodoStruttura>; Livello: Integer; Categoria: TzFbCategoriaStruttura; const Testo, Operazione: string; Riga: Integer; const Oggetto: string = '');
var
  Nodo: TzFbNodoStruttura;
begin
  Nodo.Livello := Livello;
  Nodo.Categoria := Categoria;
  Nodo.Testo := Testo;
  Nodo.Operazione := Operazione;
  Nodo.Riga := Riga;

  // i segnaposto fra parentesi non sono nomi di oggetti
  if (Categoria in [csComandi, csAltro]) or Oggetto.StartsWith('(') then
    Nodo.Oggetto := ''
  else
    Nodo.Oggetto := Oggetto;

  Nodi.Add(Nodo);
end;

// Le operazioni distinte di un oggetto, nell'ordine in cui compaiono:
// "CREATE, ALTER"
function ElencoOperazioni(Voci: TList<TzFbVoceStruttura>): string;
var
  Voce: TzFbVoceStruttura;
begin
  Result := '';

  for Voce in Voci do
    if (Voce.Operazione <> '') and (Pos(', ' + Voce.Operazione + ',', ', ' + Result + ',') = 0) then
    begin
      if Result <> '' then
        Result := Result + ', ';

      Result := Result + Voce.Operazione;
    end;
end;

procedure NodiDellaCategoria(Nodi: TList<TzFbNodoStruttura>; Categoria: TzFbCategoriaStruttura; Voci: TList<TzFbVoceStruttura>);
var
  Oggetti: TList<TList<TzFbVoceStruttura>>;
  Indici: TDictionary<string, Integer>;
  Voce: TzFbVoceStruttura;
  Chiave: string;
  Posizione, Istruzioni: Integer;
  VociOggetto: TList<TzFbVoceStruttura>;
begin
  Oggetti := TObjectList<TList<TzFbVoceStruttura>>.Create(True);
  Indici := TDictionary<string, Integer>.Create;
  try
    Istruzioni := 0;

    for Voce in Voci do
    begin
      Inc(Istruzioni, Voce.Conteggio);
      Chiave := UpperCase(Voce.Oggetto);

      if not Indici.TryGetValue(Chiave, Posizione) then
      begin
        Posizione := Oggetti.Add(TList<TzFbVoceStruttura>.Create);
        Indici.Add(Chiave, Posizione);
      end;

      Oggetti[Posizione].Add(Voce);
    end;

    // Nelle categorie dove ogni istruzione conta (DML, comandi) il numero
    // fra parentesi e' quello delle istruzioni; altrove quello degli oggetti
    if Categoria in [csDml, csComandi] then
      AggiungiNodo(Nodi, 0, Categoria, Format('%s (%d)', [NomeCategoriaStruttura(Categoria), Istruzioni]), '', Voci[0].Riga)
    else
      AggiungiNodo(Nodi, 0, Categoria, Format('%s (%d)', [NomeCategoriaStruttura(Categoria), Oggetti.Count]), '', Voci[0].Riga);

    for VociOggetto in Oggetti do
    begin
      // Una sola istruzione senza dettaglio: l'oggetto basta, non serve un
      // figlio che ripeta la stessa cosa
      if (VociOggetto.Count = 1) and (VociOggetto[0].Dettaglio = '') then
        AggiungiNodo(Nodi, 1, Categoria, VociOggetto[0].Oggetto, TestoOperazione(VociOggetto[0]), VociOggetto[0].Riga, VociOggetto[0].Oggetto)
      else
      begin
        AggiungiNodo(Nodi, 1, Categoria, VociOggetto[0].Oggetto, ElencoOperazioni(VociOggetto), VociOggetto[0].Riga, VociOggetto[0].Oggetto);

        for Voce in VociOggetto do
          if Voce.Dettaglio <> '' then
            AggiungiNodo(Nodi, 2, Categoria, Voce.Dettaglio, TestoOperazione(Voce), Voce.Riga, Voce.Oggetto)
          else
            AggiungiNodo(Nodi, 2, Categoria, Voce.Operazione, TestoOperazione(Voce), Voce.Riga, Voce.Oggetto);
      end;
    end;
  finally
    Indici.Free;
    Oggetti.Free;
  end;
end;

function AnalizzaStruttura(const Testo: string): TzFbStruttura;
var
  Istruzioni: TzFbIstruzioniScript;
  Istruzione: TzFbIstruzioneScript;
  Voce, Precedente: TzFbVoceStruttura;
  PerCategoria: array [TzFbCategoriaStruttura] of TList<TzFbVoceStruttura>;
  Sequenza: TList<TzFbVoceStruttura>;
  Nodi: TList<TzFbNodoStruttura>;
  Categoria: TzFbCategoriaStruttura;
begin
  Sequenza := TList<TzFbVoceStruttura>.Create;
  Nodi := TList<TzFbNodoStruttura>.Create;

  for Categoria := Low(TzFbCategoriaStruttura) to High(TzFbCategoriaStruttura) do
    PerCategoria[Categoria] := TList<TzFbVoceStruttura>.Create;

  try
    Istruzioni := DividiScript(Testo);

    // Prima la sequenza, riunendo le istruzioni uguali di fila; poi si
    // distribuisce per categoria. Riunire dopo la distribuzione unirebbe
    // anche istruzioni separate da altre, e il conteggio mentirebbe sulla
    // posizione.
    for Istruzione in Istruzioni do
      if Classifica(Istruzione, Voce) then
      begin
        if Sequenza.Count > 0 then
        begin
          Precedente := Sequenza[Sequenza.Count - 1];

          if (Precedente.Categoria = Voce.Categoria) and SameText(Precedente.Oggetto, Voce.Oggetto) and
            (Precedente.Operazione = Voce.Operazione) and (Precedente.Dettaglio = Voce.Dettaglio) then
          begin
            Inc(Precedente.Conteggio);
            Sequenza[Sequenza.Count - 1] := Precedente;
            Continue;
          end;
        end;

        Sequenza.Add(Voce);
      end;

    for Voce in Sequenza do
      PerCategoria[Voce.Categoria].Add(Voce);

    for Categoria := Low(TzFbCategoriaStruttura) to High(TzFbCategoriaStruttura) do
      if PerCategoria[Categoria].Count > 0 then
        NodiDellaCategoria(Nodi, Categoria, PerCategoria[Categoria]);

    Result := Nodi.ToArray;
  finally
    for Categoria := Low(TzFbCategoriaStruttura) to High(TzFbCategoriaStruttura) do
      PerCategoria[Categoria].Free;

    Nodi.Free;
    Sequenza.Free;
  end;
end;

end.
