// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-17
// ---------------------------------------------------------------------------
unit zFb.SqlNames;

// Nomi di oggetti e colonne come vanno scritti nella SQL di Firebird.
//
// Nasce il 2026-11-17 (rilascio 042): la stessa regola stava in quattro
// posti (TzFbGridServerFilter.NomeSql, TzFbSecurity.QuoteName, una funzione
// locale di zFbExpert.Main e TScriptGenerator.NomeSql). Le unit di
// zPack\zFirebird e di zFbExpert usano questa; TScriptGenerator
// (zMetadata.ScriptGenerator) tiene la sua copia, con la stessa regola,
// perché è la copia di una unit di zBase che non dipende da zFirebird.
//
// Regola, identica a quella delle copie di prima: un nome resta com'è se è
// un identificatore semplice in maiuscolo (lettera A-Z in testa, poi A-Z,
// 0-9, _ e $), altrimenti va fra virgolette, con le virgolette interne
// raddoppiate. Le parole riservate non si guardano: nessuna delle copie lo
// faceva, e un oggetto con quel nome si crea solo fra virgolette, quindi nel
// modello compare comunque com'è stato scritto.
//
// Non dipende da niente altro della libreria.
//
// Rilascio 043: FromText e SimplePart, per i nomi scritti a mano nelle
// finestre (vincoli, trigger) e per i nomi proposti.

interface

type
  TzFbSqlNames = record
    // "minuscola" o "con spazio" senza virgolette diventano MINUSCOLA o un
    // errore di sintassi
    class function Quote(const Name: string): string; static;
    // vero se il nome si può scrivere senza virgolette
    class function IsSimple(const Name: string): Boolean; static;
    // nome come lo registra Firebird dal testo scritto in una finestra:
    // identificatore semplice in maiuscolo (pk_a -> PK_A, come fa Firebird
    // senza virgolette), testo fra virgolette senza le virgolette
    // ("pk a" -> pk a), il resto com'è (pk a -> pk a, che Quote metterà fra
    // virgolette)
    class function FromText(const Text: string): string; static;
    // parte di un nome proposto ricavata da un altro nome: maiuscolo, e i
    // caratteri che non stanno in un identificatore semplice (spazi, accenti)
    // diventano _, così il nome proposto non ha bisogno delle virgolette
    class function SimplePart(const Name: string): string; static;
  end;

implementation

uses
  System.SysUtils;

class function TzFbSqlNames.IsSimple(const Name: string): Boolean;
var
  Index: Integer;
begin
  Result := (Name <> '') and CharInSet(Name[1], ['A' .. 'Z']);

  for Index := 2 to Length(Name) do
    if not CharInSet(Name[Index], ['A' .. 'Z', '0' .. '9', '_', '$']) then
      Exit(False);
end;

class function TzFbSqlNames.FromText(const Text: string): string;
begin
  Result := Trim(Text);

  if (Length(Result) >= 2) and (Result[1] = '"') and (Result[Length(Result)] = '"') then
    Exit(Copy(Result, 2, Length(Result) - 2).Replace('""', '"'));

  if IsSimple(UpperCase(Result)) then
    Result := UpperCase(Result);
end;

class function TzFbSqlNames.SimplePart(const Name: string): string;
var
  Index: Integer;
begin
  Result := UpperCase(Trim(Name));

  for Index := 1 to Length(Result) do
    if not CharInSet(Result[Index], ['A' .. 'Z', '0' .. '9', '_', '$']) then
      Result[Index] := '_';
end;

class function TzFbSqlNames.Quote(const Name: string): string;
begin
  if IsSimple(Name) then
    Result := Name
  else
    Result := '"' + Name.Replace('"', '""') + '"';
end;

end.
