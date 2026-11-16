// Formati dei numeri e degli importi, uguali in tutte le applicazioni.
//
// Perche' esiste: `new Intl.NumberFormat('it-IT')` segue le regole dei dati CLDR per
// l'italiano, che NON mettono il punto delle migliaia sui numeri di quattro cifre
// ("1563,00 €" invece di "1.563,00 €"). In un avviso di pagamento una cifra scritta cosi'
// si legge male e non coincide con il PDF e con le griglie DevExtreme, che raggruppano
// sempre. `useGrouping: 'always'` forza il punto anche sotto le diecimila.
//
// Regola: nessun `new Intl.NumberFormat` o `toLocaleString` di numeri nelle applicazioni
// (lo controlla ESLint, `no-restricted-syntax`): si usano queste funzioni, e se serve una
// variante (decimali, unita') si passa da `formatoNumerico(opzioni)`.

/** Lingua dei formati: tutte le applicazioni sono in italiano. */
const LINGUA = 'it-IT';

/**
 * Formato numerico italiano con il punto delle migliaia sempre presente.
 * Se ne crea uno per ciascun insieme di opzioni (costa: si tiene in una costante).
 */
export function formatoNumerico(opzioni: Intl.NumberFormatOptions = {}): Intl.NumberFormat {
  // 'always' e' valido da ES2023; i tipi di ES2022 ammettono solo boolean.
  const useGrouping = 'always' as unknown as boolean;
  return new Intl.NumberFormat(LINGUA, { ...opzioni, useGrouping });
}

/** Numero senza simbolo, con le cifre decimali che servono (nessuna se intero). */
export const FORMATO_NUMERO = formatoNumerico();

/** Importo in euro con due decimali: "1.563,00 €". */
export const FORMATO_EURO = formatoNumerico({ style: 'currency', currency: 'EUR' });
