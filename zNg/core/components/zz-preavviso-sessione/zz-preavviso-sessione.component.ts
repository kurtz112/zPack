/**
 * zz-preavviso-sessione.component.ts
 * ─────────────────────────────────────────────────────────────────────────────
 * Preavviso di scadenza della sessione (WCAG 2.2.1 Regolazione dei tempi di
 * esecuzione, EN 301549 9.2.2.1). Serve alle sessioni senza rinnovo automatico
 * (cittadino di Pipa, 60 minuti): due minuti prima della scadenza apre una
 * finestra modale annunciata dai lettori di schermo (role="alertdialog") con
 * "Resta collegato", che chiama AuthService.prolungaSessione(), ed "Esci".
 * Con il token di rinnovo AuthService.scadenzaSessione() e' null e il
 * componente non compare mai.
 *
 * Accessibilita':
 * - finestra <dialog> nativa aperta con showModal(): la pagina sotto diventa
 *   inerte, il fuoco resta dentro la finestra ed Esc la chiude;
 * - all'apertura il fuoco va su "Resta collegato", alla chiusura torna dove
 *   stava;
 * - il testo annunciato dice l'ora di scadenza; il conto alla rovescia e'
 *   solo visivo (aria-hidden), per non far ripetere al lettore ogni secondo;
 * - Esc equivale a "Resta collegato": chi chiude la finestra vuole continuare,
 *   e lasciarla scadere sarebbe la scelta meno prudente.
 *
 * Si mette una volta sola, alla radice dell'applicazione:
 *   <zz-preavviso-sessione />
 * ─────────────────────────────────────────────────────────────────────────────
 */

import {
  ChangeDetectionStrategy,
  Component,
  DestroyRef,
  effect,
  ElementRef,
  inject,
  signal,
  untracked,
  viewChild,
} from '@angular/core';
import { DxButtonComponent, DxButtonModule } from 'devextreme-angular/ui/button';

import { AuthService } from '../../services/auth.service';

/** Anticipo del preavviso: WCAG chiede almeno 20 secondi, qui due minuti. */
const PREAVVISO_MS = 2 * 60 * 1000;

const FORMATO_ORA = new Intl.DateTimeFormat('it-IT', { hour: '2-digit', minute: '2-digit' });

@Component({
  selector: 'zz-preavviso-sessione',
  imports: [DxButtonModule],
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <dialog
      #finestra
      class="zz-preavviso"
      role="alertdialog"
      aria-labelledby="zz-preavviso-titolo"
      aria-describedby="zz-preavviso-testo"
      (cancel)="annulla($event)"
    >
      <h2 id="zz-preavviso-titolo" class="zz-preavviso__titolo">La sessione sta per scadere</h2>
      <div id="zz-preavviso-testo">
        <p>
          Per sicurezza la sessione si chiude alle {{ orarioScadenza() }}, fra circa
          {{ minutiAnnunciati() }}.
          @if (prolungabile()) {
            Se stai ancora lavorando scegli "Resta collegato": avrai altri 60 minuti e non
            perderai quello che hai scritto.
          } @else {
            Salva quello che stai facendo: dopo la scadenza servirà un nuovo accesso.
          }
        </p>
        @if (errore()) {
          <p class="zz-preavviso__errore" role="alert">{{ errore() }}</p>
        }
      </div>
      <p class="zz-preavviso__conteggio" aria-hidden="true">Tempo rimasto: {{ conteggio() }}</p>
      <div class="zz-preavviso__pulsanti">
        @if (prolungabile()) {
          <dx-button
            #resta
            text="Resta collegato"
            type="default"
            stylingMode="contained"
            [disabled]="inCorso()"
            (onClick)="restaCollegato()"
          />
        }
        <dx-button text="Esci" stylingMode="outlined" (onClick)="esci()" />
      </div>
    </dialog>
  `,
  styles: `
    .zz-preavviso {
      max-width: min(32rem, calc(100vw - 2rem));
      padding: 1.5rem;
      border: 1px solid var(--dx-color-border, currentColor);
      border-radius: 8px;
      background: var(--dx-color-main-bg, Canvas);
      color: var(--dx-color-text, CanvasText);
    }

    .zz-preavviso::backdrop {
      background: rgb(0 0 0 / 50%);
    }

    /* doppia classe: la tipografia Material di DevExtreme mette gli h2 a 60px
       con un selettore piu' forte di una classe sola */
    .zz-preavviso .zz-preavviso__titolo {
      margin: 0 0 0.75rem;
      font-size: 1.25rem;
      line-height: 1.4;
      font-weight: 600;
    }

    .zz-preavviso__conteggio {
      font-weight: 600;
    }

    .zz-preavviso__errore {
      font-weight: 600;
    }

    .zz-preavviso__pulsanti {
      display: flex;
      flex-wrap: wrap;
      gap: 0.75rem;
      justify-content: flex-end;
    }
  `,
})
export class ZzPreavvisoSessioneComponent {
  private auth = inject(AuthService);
  private finestra = viewChild.required<ElementRef<HTMLDialogElement>>('finestra');
  private resta = viewChild<DxButtonComponent>('resta');

  readonly prolungabile = this.auth.sessioneProlungabile;
  readonly orarioScadenza = signal('');
  readonly minutiAnnunciati = signal('');
  readonly conteggio = signal('');
  readonly errore = signal('');
  readonly inCorso = signal(false);

  private aperto = false;
  private scadenza = 0;
  private timerApertura: ReturnType<typeof setTimeout> | null = null;
  private timerConteggio: ReturnType<typeof setInterval> | null = null;
  private fuocoPrecedente: HTMLElement | null = null;

  constructor() {
    // Ogni token nuovo (accesso, prolungamento, uscita) riprogramma il preavviso
    effect(() => {
      const scadenza = this.auth.scadenzaSessione();
      untracked(() => this.programma(scadenza));
    });
    inject(DestroyRef).onDestroy(() => {
      this.fermaTimer();
      this.chiudi();
    });
  }

  restaCollegato(): void {
    if (!this.prolungabile() || this.inCorso()) return;
    this.inCorso.set(true);
    this.errore.set('');
    this.auth.prolungaSessione().subscribe({
      // il token nuovo cambia scadenzaSessione: l'effetto chiude la finestra
      next: () => this.inCorso.set(false),
      error: () => {
        this.inCorso.set(false);
        this.errore.set(
          'Non è stato possibile prolungare la sessione. Salva o copia quello che stai scrivendo: alla scadenza servirà un nuovo accesso.',
        );
      },
    });
  }

  esci(): void {
    this.chiudi();
    this.auth.logout();
  }

  /** Esc: con la sessione prolungabile vale "Resta collegato", altrimenti chiude l'avviso. */
  annulla(evento: Event): void {
    evento.preventDefault();
    if (this.prolungabile()) {
      this.restaCollegato();
    } else {
      this.chiudi();
    }
  }

  private programma(scadenza: number | null): void {
    this.fermaTimer();
    if (scadenza === null) {
      this.chiudi();
      return;
    }
    this.scadenza = scadenza;
    const attesa = scadenza - PREAVVISO_MS - Date.now();
    if (attesa <= 0) {
      this.apri();
    } else {
      this.chiudi();
      this.timerApertura = setTimeout(() => this.apri(), attesa);
    }
  }

  private apri(): void {
    this.errore.set('');
    this.orarioScadenza.set(FORMATO_ORA.format(new Date(this.scadenza)));
    const minuti = Math.max(1, Math.round((this.scadenza - Date.now()) / 60000));
    this.minutiAnnunciati.set(minuti === 1 ? 'un minuto' : `${minuti} minuti`);
    this.aggiornaConteggio();
    this.timerConteggio = setInterval(() => this.aggiornaConteggio(), 1000);

    if (this.aperto) return;
    const finestra = this.finestra().nativeElement;
    this.fuocoPrecedente = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    finestra.showModal();
    this.aperto = true;
    // il fuoco va su "Resta collegato" dopo il disegno del pulsante; senza
    // prolungamento resta dove lo mette showModal, cioe' su "Esci"
    setTimeout(() => this.resta()?.instance.focus());
  }

  private chiudi(): void {
    if (!this.aperto) return;
    this.aperto = false;
    if (this.timerConteggio) {
      clearInterval(this.timerConteggio);
      this.timerConteggio = null;
    }
    this.finestra().nativeElement.close();
    if (this.fuocoPrecedente?.isConnected) this.fuocoPrecedente.focus();
    this.fuocoPrecedente = null;
  }

  private aggiornaConteggio(): void {
    const secondi = Math.max(0, Math.ceil((this.scadenza - Date.now()) / 1000));
    const minuti = Math.floor(secondi / 60);
    this.conteggio.set(`${minuti}:${String(secondi % 60).padStart(2, '0')}`);
  }

  private fermaTimer(): void {
    if (this.timerApertura) {
      clearTimeout(this.timerApertura);
      this.timerApertura = null;
    }
    if (this.timerConteggio) {
      clearInterval(this.timerConteggio);
      this.timerConteggio = null;
    }
  }
}
