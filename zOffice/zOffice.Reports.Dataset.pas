// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-18
// ---------------------------------------------------------------------------
unit zOffice.Reports.Dataset;

// Ricerca dei dataset per nome nel gestore dei report (TzReportsManager).
// Logica isolata dal gestore per poterla provare senza FastReport ne' Word.
// Regola: un nome dichiarato dal modello che non e' fra i dataset registrati
// NON si sostituisce in silenzio con il dataset selezionato (Mantis #246):
// la ricerca risponde "non trovato" e chi ha dichiarato il nome lo segnala.

interface

uses
  System.SysUtils;

type
  TzRicercaDataSet = class
  public
    // Indice del dataset il cui nome, o il cui nome di pipe, coincide con
    // quello richiesto (senza distinzione fra maiuscole e minuscole).
    // -1 se il nome e' vuoto o non c'e' fra quelli elencati.
    class function Trova(const Richiesto: string; const Nomi, NomiPipe: TArray<string>): Integer; static;

    // Messaggio per l'utente quando un modello dichiara un dataset che non
    // esiste fra quelli registrati per la videata.
    class function MessaggioMancante(const Richiesto: string; const Registrati: TArray<string>): string; static;
  end;

implementation

class function TzRicercaDataSet.Trova(const Richiesto: string; const Nomi, NomiPipe: TArray<string>): Integer;
var
  Indice: Integer;
begin
  result := -1;

  if Richiesto.IsEmpty then
    exit;

  for Indice := 0 to High(Nomi) do
    if SameText(Nomi[Indice], Richiesto) or ((Indice <= High(NomiPipe)) and SameText(NomiPipe[Indice], Richiesto)) then
      exit(Indice);
end;

class function TzRicercaDataSet.MessaggioMancante(const Richiesto: string; const Registrati: TArray<string>): string;
var
  Elenco: string;
begin
  if Length(Registrati) = 0 then
    Elenco := 'in questa videata non e'' registrato nessun dataset'
  else
    Elenco := 'i dataset registrati sono: ' + string.Join(', ', Registrati);

  result := 'Il modello richiede il dataset "' + Richiesto + '" ma non e'' registrato per questa videata (' + Elenco +
    '). Il documento non usa i dati di un altro dataset: controllare il nome nel modello o nel file .json.';
end;

end.
