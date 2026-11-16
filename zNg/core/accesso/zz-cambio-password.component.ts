/**
 * zz-cambio-password.component.ts
 * ─────────────────────────────────────────────────────────────────────────────
 * Modulo di cambio della password dell'utente collegato: password attuale,
 * nuova e conferma, controllate nel browser, poi AuthService.cambiaPassword()
 * (POST /auth/password di zServer). Il rifiuto del server (password attuale
 * sbagliata, utente non attivo) compare sotto il modulo, la riuscita con una
 * notifica.
 *
 * Solo il modulo: titolo, riquadro e testi intorno restano della pagina
 * dell'applicazione, che lo mette con <zz-cambio-password />.
 * ─────────────────────────────────────────────────────────────────────────────
 */

import { Component, inject, signal, viewChild } from '@angular/core';
import notify from 'devextreme/ui/notify';
import { DxButtonModule } from 'devextreme-angular/ui/button';
import { DxFormComponent, DxFormModule, DxFormTypes } from 'devextreme-angular/ui/form';

import { isAppError } from '../models/app-error.model';
import { AuthService } from '../services/auth.service';

interface DatiCambioPassword {
  attuale: string;
  nuova: string;
  conferma: string;
}

// Le procedure di zServer non pongono regole sulla nuova password: le pone
// questo modulo, uguale per tutte le applicazioni
const LUNGHEZZA_MINIMA = 8;

@Component({
  // eslint-disable-next-line @angular-eslint/component-selector
  selector: 'zz-cambio-password',
  imports: [DxFormModule, DxButtonModule],
  template: `
    <dx-form
      [formData]="dati"
      [items]="voci"
      labelLocation="top"
      [showColonAfterLabel]="false"
      [disabled]="inCorso()"
    />
    @if (errore()) {
      <p class="zz-cambio-password-errore" role="alert">{{ errore() }}</p>
    }
    <dx-button
      class="zz-cambio-password-pulsante"
      text="Cambia password"
      type="default"
      icon="check"
      width="100%"
      [disabled]="inCorso()"
      (onClick)="conferma()"
    />
  `,
  styles: [
    `
      :host {
        display: block;
      }

      .zz-cambio-password-errore {
        margin: 12px 0 0;
        color: var(--dx-color-danger, #d32f2f);
        font-weight: 600;
      }

      .zz-cambio-password-pulsante {
        margin-top: 20px;
      }
    `,
  ],
})
export class ZzCambioPasswordComponent {
  private readonly auth = inject(AuthService);
  private readonly modulo = viewChild.required(DxFormComponent);

  protected readonly inCorso = signal(false);
  protected readonly errore = signal('');

  protected readonly dati: DatiCambioPassword = { attuale: '', nuova: '', conferma: '' };

  protected readonly voci: DxFormTypes.SimpleItem[] = [
    {
      dataField: 'attuale',
      label: { text: 'Password attuale' },
      editorType: 'dxTextBox',
      editorOptions: { mode: 'password', inputAttr: { autocomplete: 'current-password' } },
      validationRules: [{ type: 'required', message: 'Indica la password attuale' }],
    },
    {
      dataField: 'nuova',
      label: { text: 'Nuova password' },
      editorType: 'dxTextBox',
      editorOptions: {
        mode: 'password',
        placeholder: `Almeno ${LUNGHEZZA_MINIMA} caratteri`,
        inputAttr: { autocomplete: 'new-password' },
      },
      validationRules: [
        { type: 'required', message: 'Indica la nuova password' },
        {
          type: 'stringLength',
          min: LUNGHEZZA_MINIMA,
          message: `La nuova password deve avere almeno ${LUNGHEZZA_MINIMA} caratteri`,
        },
        {
          type: 'custom',
          validationCallback: (e: { value?: string }) => e.value !== this.dati.attuale,
          message: 'La nuova password deve essere diversa da quella attuale',
        },
      ],
    },
    {
      dataField: 'conferma',
      label: { text: 'Conferma la nuova password' },
      editorType: 'dxTextBox',
      editorOptions: { mode: 'password', inputAttr: { autocomplete: 'new-password' } },
      validationRules: [
        { type: 'required', message: 'Ripeti la nuova password' },
        {
          type: 'compare',
          comparisonTarget: () => this.dati.nuova,
          message: 'Le due password non coincidono',
        },
      ],
    },
  ];

  protected conferma(): void {
    this.errore.set('');
    if (!this.modulo().instance.validate().isValid) return;

    this.inCorso.set(true);
    this.auth.cambiaPassword(this.dati.attuale, this.dati.nuova).subscribe({
      next: () => {
        this.inCorso.set(false);
        this.modulo().instance.reset();
        notify('Password cambiata: vale dal prossimo accesso', 'success', 4000);
      },
      error: (errore: unknown) => {
        this.inCorso.set(false);
        this.errore.set(testoErrore(errore));
      },
    });
  }
}

// AppError porta in testa il messaggio per l'utente (in sviluppo seguito dal
// dettaglio tecnico, dopo un a capo): sotto il modulo va solo la prima riga
function testoErrore(errore: unknown): string {
  const testo = isAppError(errore) ? errore.message : '';
  return testo.split('\n')[0] || 'Cambio della password non riuscito. Riprova.';
}
