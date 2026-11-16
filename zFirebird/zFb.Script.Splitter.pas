// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-13
// ---------------------------------------------------------------------------
unit zFb.Script.Splitter;

// Divide il testo di uno script nelle singole istruzioni, come fanno isql e
// IBExpert. Viene da zFbScript.Divisore (2026-10-03), di cui conserva le
// regole: e' la base dell'esecutore unico della libreria
// (zFb.Script.Executor).
//
// Regole:
//  - un'istruzione finisce al terminatore corrente (all'inizio ";") quando
//    il terminatore e' fuori da stringhe, identificatori fra virgolette e
//    commenti;
//  - SET TERM <nuovo> cambia il terminatore e non diventa un'istruzione:
//    e' cosi' che i corpi di procedure, trigger ed EXECUTE BLOCK, pieni di
//    ";", arrivano interi al server;
//  - stringhe '...' con l'apice raddoppiato, identificatori "..." con le
//    virgolette raddoppiate, stringhe alternative q'{...}' di Firebird 3;
//  - commenti "--" fino a fine riga e "/* ... */"; quelli in testa a
//    un'istruzione si tolgono, perche' la classificazione guarda la prima
//    parola, quelli interni restano;
//  - il testo dopo l'ultimo terminatore, se non e' vuoto, e' l'ultima
//    istruzione: uno script che dimentica il ";" finale non perde la coda;
//  - il testo di ogni istruzione e' copiato dallo script cosi' com'e',
//    a capo compresi: CRLF resta CRLF.

interface

uses
  System.SysUtils;

type
  TzFbIstruzioneScript = record
    Testo: string;
    // Riga dello script (da 1) in cui comincia il testo dell'istruzione,
    // commenti iniziali esclusi: e' quella che si indica negli errori.
    Riga: Integer;
  end;

  TzFbIstruzioniScript = TArray<TzFbIstruzioneScript>;

function DividiScript(const Testo: string): TzFbIstruzioniScript;

// Testo senza i commenti e gli spazi iniziali.
function TogliCommentiIniziali(const Testo: string): string;

// Testo di uno script su disco: UTF-16 con BOM, UTF-8 con o senza BOM, e in
// mancanza Windows-1252. Non solleva sui byte non validi in UTF-8, come
// farebbe TFile.ReadAllText: gli script vecchi sono spesso in 1252.
function LeggiScriptTollerante(const NomeFile: string): string;

implementation

uses
  System.IOUtils,
  System.Generics.Collections,
  System.RegularExpressions;

function ChiusuraQ(Apertura: Char): Char;
begin
  case Apertura of
    '(':
      Result := ')';
    '[':
      Result := ']';
    '{':
      Result := '}';
    '<':
      Result := '>';
  else
    Result := Apertura;
  end;
end;

function CarattereIdentificatore(Carattere: Char): Boolean;
begin
  Result := CharInSet(Carattere, ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '_', '$']);
end;

// Posizione (da 1) del primo carattere utile dopo spazi e commenti, a
// partire da Inizio; Length + 1 se non ce n'e'.
function SaltaSpaziECommenti(const Testo: string; Inizio: Integer): Integer;
var
  Lunghezza: Integer;
begin
  Result := Inizio;
  Lunghezza := Length(Testo);

  while Result <= Lunghezza do
  begin
    if CharInSet(Testo[Result], [' ', #9, #10, #13, #12]) then
      Inc(Result)
    else if (Testo[Result] = '-') and (Result < Lunghezza) and (Testo[Result + 1] = '-') then
    begin
      while (Result <= Lunghezza) and not CharInSet(Testo[Result], [#10, #13]) do
        Inc(Result);
    end
    else if (Testo[Result] = '/') and (Result < Lunghezza) and (Testo[Result + 1] = '*') then
    begin
      Inc(Result, 2);

      while (Result < Lunghezza) and not((Testo[Result] = '*') and (Testo[Result + 1] = '/')) do
        Inc(Result);

      Inc(Result, 2);
    end
    else
      Break;
  end;
end;

function TogliCommentiIniziali(const Testo: string): string;
begin
  Result := Copy(Testo, SaltaSpaziECommenti(Testo, 1), MaxInt).TrimRight;
end;

function ContaRighe(const Testo: string; DaPosizione, APosizione: Integer; RigaIniziale: Integer): Integer;
var
  Indice: Integer;
begin
  Result := RigaIniziale;

  for Indice := DaPosizione to APosizione - 1 do
    if Testo[Indice] = #10 then
      Inc(Result);
end;

function DividiScript(const Testo: string): TzFbIstruzioniScript;
var
  Elenco: TList<TzFbIstruzioneScript>;
  Terminatore: string;
  LunghezzaTerminatore: Integer;
  Posizione, Lunghezza: Integer;
  InizioIstruzione: Integer;
  // riga corrispondente a UltimaPosizioneContata, per non ricontare ogni
  // volta dall'inizio del testo
  RigaContata, UltimaPosizioneContata: Integer;
  Chiusura: Char;
  SetTerm: TRegEx;

  procedure ChiudiIstruzione(Fine: Integer);
  var
    Grezzo: string;
    InizioUtile: Integer;
    Istruzione: TzFbIstruzioneScript;
    Corrispondenza: TMatch;
  begin
    Grezzo := Copy(Testo, InizioIstruzione, Fine - InizioIstruzione);
    InizioUtile := SaltaSpaziECommenti(Grezzo, 1);
    Istruzione.Testo := Copy(Grezzo, InizioUtile, MaxInt).TrimRight;

    if Istruzione.Testo = '' then
      Exit;

    RigaContata := ContaRighe(Testo, UltimaPosizioneContata, InizioIstruzione + InizioUtile - 1, RigaContata);
    UltimaPosizioneContata := InizioIstruzione + InizioUtile - 1;
    Istruzione.Riga := RigaContata;

    Corrispondenza := SetTerm.Match(Istruzione.Testo);

    if Corrispondenza.Success then
    begin
      Terminatore := Corrispondenza.Groups[1].Value;
      Exit;
    end;

    Elenco.Add(Istruzione);
  end;

begin
  // SET TERM <nuovo>: il vecchio terminatore e' gia' stato tolto, quello
  // che resta e' il nuovo (uno o piu' caratteri qualunque)
  SetTerm := TRegEx.Create('^SET\s+TERM\s+(\S+)\s*$', [roIgnoreCase, roSingleLine]);

  Elenco := TList<TzFbIstruzioneScript>.Create;
  try
    Terminatore := ';';
    Lunghezza := Length(Testo);
    Posizione := 1;
    InizioIstruzione := 1;
    RigaContata := 1;
    UltimaPosizioneContata := 1;

    while Posizione <= Lunghezza do
    begin
      // commento di riga
      if (Testo[Posizione] = '-') and (Posizione < Lunghezza) and (Testo[Posizione + 1] = '-') then
      begin
        while (Posizione <= Lunghezza) and not CharInSet(Testo[Posizione], [#10, #13]) do
          Inc(Posizione);
        Continue;
      end;

      // commento di blocco
      if (Testo[Posizione] = '/') and (Posizione < Lunghezza) and (Testo[Posizione + 1] = '*') then
      begin
        Inc(Posizione, 2);

        while (Posizione < Lunghezza) and not((Testo[Posizione] = '*') and (Testo[Posizione + 1] = '/')) do
          Inc(Posizione);

        Inc(Posizione, 2);
        Continue;
      end;

      // stringa alternativa di Firebird 3: q'<d>...<d>'
      if CharInSet(Testo[Posizione], ['q', 'Q']) and (Posizione + 2 <= Lunghezza) and (Testo[Posizione + 1] = '''') and
        ((Posizione = 1) or not CarattereIdentificatore(Testo[Posizione - 1])) then
      begin
        Chiusura := ChiusuraQ(Testo[Posizione + 2]);
        Inc(Posizione, 3);

        while (Posizione < Lunghezza) and not((Testo[Posizione] = Chiusura) and (Testo[Posizione + 1] = '''')) do
          Inc(Posizione);

        Inc(Posizione, 2);
        Continue;
      end;

      // stringa o identificatore fra virgolette: il raddoppio e' un
      // carattere del testo, non la chiusura
      if CharInSet(Testo[Posizione], ['''', '"']) then
      begin
        Chiusura := Testo[Posizione];
        Inc(Posizione);

        while Posizione <= Lunghezza do
        begin
          if Testo[Posizione] = Chiusura then
          begin
            if (Posizione < Lunghezza) and (Testo[Posizione + 1] = Chiusura) then
              Inc(Posizione, 2)
            else
              Break;
          end
          else
            Inc(Posizione);
        end;

        Inc(Posizione);
        Continue;
      end;

      if (Testo[Posizione] = Terminatore[1]) and (Copy(Testo, Posizione, Length(Terminatore)) = Terminatore) then
      begin
        // la lunghezza va presa prima: se l'istruzione e' un SET TERM,
        // ChiudiIstruzione cambia il terminatore, e "SET TERM ; !!"
        // lascerebbe un "!" in testa all'istruzione successiva
        LunghezzaTerminatore := Length(Terminatore);
        ChiudiIstruzione(Posizione);
        Inc(Posizione, LunghezzaTerminatore);
        InizioIstruzione := Posizione;
        Continue;
      end;

      Inc(Posizione);
    end;

    if InizioIstruzione <= Lunghezza then
      ChiudiIstruzione(Lunghezza + 1);

    Result := Elenco.ToArray;
  finally
    Elenco.Free;
  end;
end;

// Vero se i byte da Inizio in poi formano UTF-8 valido (ASCII compreso).
// Controllo in Pascal puro: TEncoding.UTF8 solleva sui byte non validi e
// non ha una variante tollerante.
function Utf8Valido(const Dati: TBytes; Inizio: Integer): Boolean;
var
  Posizione, Seguenti, Indice: Integer;
  Carattere: Byte;
begin
  Posizione := Inizio;

  while Posizione < Length(Dati) do
  begin
    Carattere := Dati[Posizione];

    if Carattere < $80 then
    begin
      Inc(Posizione);
      Continue;
    end;

    if (Carattere = $C0) or (Carattere = $C1) or (Carattere > $F4) then
      Exit(False);

    if (Carattere and $E0) = $C0 then
      Seguenti := 1
    else if (Carattere and $F0) = $E0 then
      Seguenti := 2
    else if (Carattere and $F8) = $F0 then
      Seguenti := 3
    else
      Exit(False);

    if Posizione + Seguenti > High(Dati) then
      Exit(False);

    for Indice := Posizione + 1 to Posizione + Seguenti do
      if (Dati[Indice] and $C0) <> $80 then
        Exit(False);

    Inc(Posizione, Seguenti + 1);
  end;

  Result := True;
end;

function LeggiScriptTollerante(const NomeFile: string): string;
var
  Dati: TBytes;
  Inizio: Integer;
  Codifica1252: TEncoding;
begin
  Dati := TFile.ReadAllBytes(NomeFile);

  if (Length(Dati) >= 2) and (Dati[0] = $FF) and (Dati[1] = $FE) then
    Exit(TEncoding.Unicode.GetString(Dati, 2, Length(Dati) - 2));

  if (Length(Dati) >= 2) and (Dati[0] = $FE) and (Dati[1] = $FF) then
    Exit(TEncoding.BigEndianUnicode.GetString(Dati, 2, Length(Dati) - 2));

  Inizio := 0;

  if (Length(Dati) >= 3) and (Dati[0] = $EF) and (Dati[1] = $BB) and (Dati[2] = $BF) then
    Inizio := 3;

  if Utf8Valido(Dati, Inizio) then
    Exit(TEncoding.UTF8.GetString(Dati, Inizio, Length(Dati) - Inizio));

  Codifica1252 := TEncoding.GetEncoding(1252);
  try
    Result := Codifica1252.GetString(Dati, Inizio, Length(Dati) - Inizio);
  finally
    Codifica1252.Free;
  end;
end;

end.
