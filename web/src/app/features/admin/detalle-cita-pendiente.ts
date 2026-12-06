import { Component, computed, inject, input, output, viewChild } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { AgendaApi } from '../../core/agenda.api';
import { CitaPendiente, DatosAgenda, ETIQUETA_SOLICITUD, EstadoSolicitud } from '../../core/models';
import { fechaHoraBogota } from '../../core/tiempo';
import { AvisoWhatsapp } from './aviso-whatsapp';
import { enlaceLlamada, enlaceWhatsApp, telefonoParaLlamar } from './contacto';
import { GestionEstado } from './gestion-estado';

/**
 * Panel de una cita abierta del bot (lo que la persona pidió y cómo contactarla) con el cambio de estado con el
 * que el administrador lleva su gestión. «Agendada» pide fecha, hora y profesional y avisa por WhatsApp.
 */
@Component({
  selector: 'app-detalle-cita-pendiente',
  imports: [MatButtonModule, MatIconModule, GestionEstado, AvisoWhatsapp],
  host: { class: 'detalle-panel' },
  template: `
    @let c = cita();
    <div class="detalle-cabecera">
      <h2 tabindex="-1">{{ c.nombre_completo }}</h2>
      <span class="chip" [class]="'chip chip--' + c.estado">{{ etiqueta[c.estado] }}</span>
    </div>
    <p class="destacado">
      <span class="destacado__etiqueta">Día y hora que pidió</span>
      <strong>{{ c.preferencia || 'No lo indicó' }}</strong>
    </p>
    <div class="acciones">
      <a mat-flat-button [href]="llamar()">
        <mat-icon aria-hidden="true">call</mat-icon>
        Llamar al {{ telefono() }}
      </a>
      <a mat-stroked-button [href]="whatsapp()" target="_blank" rel="noopener noreferrer" aria-label="Escribir por WhatsApp (se abre en otra pestaña)">
        <mat-icon aria-hidden="true">chat</mat-icon>
        WhatsApp
      </a>
    </div>

    <app-gestion-estado
      [estado]="c.estado"
      [etiquetas]="etiqueta"
      [guardar]="guardar"
      [agendar]="agendar"
      (cambiada)="cambiada.emit()"
    />
    <app-aviso-whatsapp origen="cita" [origenId]="c.id" [version]="c.estado + (c.notas ?? '')" />

    <dl class="datos">
      <div><dt>Servicio</dt>
      <dd>{{ c.servicio }}</dd></div>
      @if (c.grupo) {
        <div><dt>Grupo</dt>
        <dd>{{ c.grupo }}</dd></div>
      }
      <div><dt>Motivo</dt>
      <dd>{{ c.motivo || 'No registrado' }}</dd></div>
      <div><dt>Solicitud</dt>
      <dd>{{ fecha(c.creado) }}</dd></div>
      <div><dt>Documento</dt>
      <dd>{{ c.numero_documento ? c.tipo_documento + ' ' + c.numero_documento : 'No registrado' }}</dd></div>
      <div><dt>WhatsApp</dt>
      <dd>{{ c.telefono }}</dd></div>
      <div><dt>Teléfono de contacto</dt>
      <dd>{{ c.telefono_contacto || 'El mismo de WhatsApp' }}</dd></div>
      @if (c.correo) {
        <div><dt>Correo</dt>
        <dd><a [href]="'mailto:' + c.correo">{{ c.correo }}</a></dd></div>
      }
      <div><dt>Atención</dt>
      <dd>{{ c.modalidad || 'No indicada' }}</dd></div>
      @if (c.direccion) {
        <div><dt>Dirección</dt>
        <dd>{{ c.direccion }}</dd></div>
      }
      <div><dt>Autorizó datos</dt>
      <dd>{{ fecha(c.autoriza_datos_at) }}</dd></div>
    </dl>
    @if (c.detalle) {
      <h3>Lo que contó la persona</h3>
      <p class="destacado destacado__texto">{{ c.detalle }}</p>
    }
    @if (c.notas) {
      <h3>Notas</h3>
      <p class="destacado destacado__texto">{{ c.notas }}</p>
    }
    <p class="ayuda">Marcar «Agendada» avisa a la persona, pero no crea la cita en el calendario de ningún especialista.</p>
  `,
})
export class DetalleCitaPendiente {
  readonly cita = input.required<CitaPendiente>();
  /** Se guardó el estado (o lo que se veía ya no era lo guardado): hay que volver a consultar. */
  readonly cambiada = output<void>();

  private readonly api = inject(AgendaApi);
  private readonly gestion = viewChild(GestionEstado);
  /** Mientras guarda, la pantalla no deja cambiar de solicitud. */
  readonly ocupado = computed(() => this.gestion()?.ocupado() ?? false);

  protected readonly fecha = fechaHoraBogota;
  protected readonly etiqueta = ETIQUETA_SOLICITUD;

  protected readonly llamar = computed(() => enlaceLlamada(this.cita()));
  protected readonly whatsapp = computed(() => enlaceWhatsApp(this.cita()));
  protected readonly telefono = computed(() => telefonoParaLlamar(this.cita()));

  protected readonly guardar = (actual: EstadoSolicitud, nuevo: EstadoSolicitud) => this.api.cambiarEstadoCitaPendiente(this.cita().id, actual, nuevo);
  protected readonly agendar = (actual: EstadoSolicitud, datos: DatosAgenda) => this.api.agendarSolicitud(this.cita().id, 'cita', actual, datos);
}
