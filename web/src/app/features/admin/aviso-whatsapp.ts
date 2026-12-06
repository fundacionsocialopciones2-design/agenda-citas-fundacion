import { Component, inject, input, resource, signal } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { AgendaApi } from '../../core/agenda.api';
import { mensajeDeError } from '../../core/errores';
import { Aviso, OrigenAviso } from '../../core/models';
import { fechaHoraBogota } from '../../core/tiempo';

/**
 * Situación del último WhatsApp de confirmación de un registro (admin_aviso). Lo envía n8n; aquí solo se consulta
 * y, si falló, se vuelve a poner en cola. Si el registro no tiene avisos, no muestra nada.
 */
@Component({
  selector: 'app-aviso-whatsapp',
  imports: [MatButtonModule],
  template: `
    @if (consulta.error()) {
      <p class="ayuda">No se pudo consultar el estado del WhatsApp de confirmación.</p>
    } @else if (consulta.value(); as a) {
      <div class="aviso" [class.aviso--error]="a.estado === 'fallido'" role="status">
        <span>{{ texto(a) }}</span>
        @if (a.estado === 'fallido') {
          <button mat-button type="button" [disabled]="reintentando()" (click)="reintentar(a.id)">Reintentar</button>
        } @else if (a.estado !== 'enviado') {
          <button mat-button type="button" [disabled]="consulta.isLoading()" (click)="consulta.reload()">Actualizar</button>
        }
      </div>
      @if (error()) {
        <p class="ayuda" role="alert">{{ error() }}</p>
      }
    }
  `,
  styles: `
    .aviso {
      flex-wrap: wrap;
      align-items: center;
      justify-content: space-between;
      padding: 6px 12px;
    }
  `,
})
export class AvisoWhatsapp {
  readonly origen = input.required<OrigenAviso>();
  readonly origenId = input.required<number>();
  /** Cambia cuando el registro cambia (estado o notas): se vuelve a consultar. */
  readonly version = input('');

  private readonly api = inject(AgendaApi);
  protected readonly reintentando = signal(false);
  protected readonly error = signal<string | null>(null);

  protected readonly consulta = resource({
    params: () => ({ origen: this.origen(), id: this.origenId(), version: this.version() }),
    loader: ({ params }) => this.api.aviso(params.origen, params.id),
  });

  protected texto(a: Aviso): string {
    switch (a.estado) {
      case 'pendiente':
        return 'WhatsApp de confirmación en cola.';
      case 'enviando':
        return 'WhatsApp de confirmación enviándose.';
      case 'enviado':
        return `WhatsApp de confirmación enviado${a.enviado_en ? ' el ' + fechaHoraBogota(a.enviado_en) : ''}.`;
      case 'fallido':
        return 'El WhatsApp de confirmación no se pudo enviar. Reintenta o avísale por teléfono.';
    }
  }

  protected async reintentar(id: number): Promise<void> {
    if (this.reintentando()) return;
    this.reintentando.set(true);
    this.error.set(null);
    try {
      await this.api.reintentarAviso(id);
    } catch (e) {
      this.error.set(mensajeDeError(e));
    } finally {
      this.reintentando.set(false);
      this.consulta.reload();
    }
  }
}
