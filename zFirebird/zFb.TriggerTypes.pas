// ---------------------------------------------------------------------------
// Copyright (c) 2026 Luca Zebro - Tutti i diritti riservati.
// Uso, copia e distribuzione non autorizzati sono vietati.
//
// Ultima modifica: 2026-11-16
// ---------------------------------------------------------------------------
unit zFb.TriggerTypes;

// Tipo di un trigger dal codice RDB$TRIGGER_TYPE, come lo legge
// META.TRIGGERS (TRIGGER_TYPE). Unit senza form (2026-11-16, rilascio 034):
// la classificazione stava in zFb.TriggerEditorFrame, ma serve anche
// all'albero degli oggetti (zFb.ObjectTree), che mette i trigger di database
// e DDL in un nodo a parte e non deve dipendere da un frame di editor.
//
//   1-127          trigger di tabella (BEFORE/AFTER INSERT/UPDATE/DELETE)
//   8192-8196      trigger di database (ON CONNECT, ON DISCONNECT, ON
//                  TRANSACTION START/COMMIT/ROLLBACK)
//   bit 0x4000     trigger DDL (bit 0 = AFTER, istruzioni negli altri bit)
//
// TzmdTrigger.IsDbTrigger di zBase non basta: riconosce i trigger DDL solo
// con ANY DDL STATEMENT, e quelli con istruzioni specifiche finirebbero fra i
// trigger di tabella.

interface

type
  // Tipo del trigger da RDB$TRIGGER_TYPE.
  TzFbTriggerCategory = (trcUnknown, trcTable, trcDatabase, trcDdl);

const
  // RDB$TRIGGER_TYPE: trigger di database da 8192, bit dei trigger DDL
  TriggerTypeDatabase = 8192;
  TriggerTypeDdl = $4000;

// Tipo del trigger dal codice RDB$TRIGGER_TYPE.
function TriggerCategoryOf(TriggerType: Int64): TzFbTriggerCategory;

// True per i trigger di database e DDL, che non appartengono a una tabella.
function IsDatabaseLevelTrigger(TriggerType: Int64): Boolean;

implementation

function TriggerCategoryOf(TriggerType: Int64): TzFbTriggerCategory;
begin
  if (TriggerType >= 1) and (TriggerType <= 127) then
    Result := trcTable
  else if (TriggerType >= TriggerTypeDatabase) and (TriggerType <= TriggerTypeDatabase + 4) then
    Result := trcDatabase
  else if (TriggerType > 0) and (TriggerType and TriggerTypeDdl <> 0) and (TriggerType and TriggerTypeDatabase = 0) then
    Result := trcDdl
  else
    Result := trcUnknown;
end;

function IsDatabaseLevelTrigger(TriggerType: Int64): Boolean;
begin
  Result := TriggerCategoryOf(TriggerType) in [trcDatabase, trcDdl];
end;

end.
