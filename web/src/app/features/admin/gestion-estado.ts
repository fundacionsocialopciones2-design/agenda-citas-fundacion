import { Component, computed, DestroyRef, inject, input, linkedSignal, output, signal } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatSnackBar } from '@angular/material/snack-bar';
import { ErrorApi, mensajeDeError } from '../../core/errores';
import { DatosAgenda } from '../../core/models';
import { bogotaAIso, hoyBogota } from '../../core/tiempo';
import { valorDe } from '../../shared/eventos-formulario';

/**
 * Selector «Estado de la gestión» de un panel de detalle. Guarda con la función que recibe (que envía el estado
 * que se estaba viendo, para no pisar un cambio hecho por otra persona) y avisa en qué pestaña quedó. Si recibe
 * `agendar`, al elegir «Agendada» pide fecha, hora y profesional (también para reprogramar). Los mensajes de
 * WhatsApp los decide y encola la base de datos.
 */
@Component({
  selector: 'app-gestion-estado',
  imports: [MatButtonModule],
  template: `
    @if (error()) {
      <div class="aviso aviso--error" role="alert">{{ error() }}</div>
    }
    <form class="gestion" (submit)="$event.preventDefault(); enviar()">
      <div class="campo">
        <label for="g-estado">Estado de la gestión</label>
        <select id="g-estado" [disabled]="ocupado()" (change)="elegir(valor($event))">
          @for (o of opciones(); track o.valor) {
            <option [value]="o.valor" [selected]="elegido() === o.valor">{{ o.texto }}</option>
          }
        </select>
      </div>
      @if (agendando()) {
        <div class="campo">
          <label for="g-fecha">Fecha</label>
          <input id="g-fecha" type="date" required [min]="hoy" [value]="fecha()" [disabled]="ocupado()" (input)="fecha.set(valor($event))" />
        </div>
        <div class="campo">
          <label for="g-hora">Hora</label>
          <input id="g-hora" type="time" required [value]="hora()" [disabled]="ocupado()" (input)="hora.set(valor($event))" />
        </div>
        <div class="campo">
          <label for="g-profesional">Profesional que atiende</label>
          <input id="g-profesional" type="text" required maxlength="80" autocomplete="off" [value]="profesional()" [disabled]="ocupado()" (input)="profesional.set(valor($event))" />
        </div>
      }
      <button mat-flat-button type="submit" [disabled]="!puedeGuardar()">
        {{ textoBoton() }}
      </button>
    </form>
    @if (agendando()) {
      <p class="ayuda">Al guardar, la persona recibirá un WhatsApp con el servicio, la fecha, la hora, el profesional y el lugar.</p>
    } @else if (elegido() === avisaAl() && elegido() !== estado()) {
      <p class="ayuda">Al guardar, la persona recibirá un WhatsApp de confirmación.</p>
    }
  `,
})
export class GestionEstado<E extends string> {
  readonly estado = input.required<E>();
  readonly etiquetas = input.required<Record<E, string>>();
  /** Pestaña en la que queda cada estado (si la pantalla tiene pestañas). */
  readonly destino = input<((estado: E) => string) | null>(null);
  /** Devuelve `true`/`false` si el cambio debía enviar un WhatsApp y quedó o no en cola. */
  readonly guardar = input.required<(actual: E, nuevo: E) => Promise<boolean | void>>();
  /** Solo para solicitudes: guarda «Agendada» con fecha, hora y profesional. */
  readonly agendar = input<((actual: E, datos: DatosAgenda) => Promise<boolean>) | null>(null);
  /** Estado que, sin pedir datos, envía un WhatsApp (p. ej. «Matriculado»). */
  readonly avisaAl = input<E | null>(null);
  /** Se guardó (o lo que se veía ya no era lo guardado): hay que volver a consultar. */
  readonly cambiada = output<void>();
  readonly ocupado = signal(false);

  private readonly aviso = inject(MatSnackBar);
  private readonly destruccion = inject(DestroyRef);

  protected readonly valor = valorDe;
  protected readonly opciones = computed(() => (Object.keys(this.etiquetas()) as E[]).map((valor) => ({ valor, texto: this.etiquetas()[valor] })));
  /** Aparte para que una recarga sin cambio de estado no borre lo elegido en la lista. */
  private readonly estadoGuardado = computed(() => this.estado());
  protected readonly elegido = linkedSignal<E>(() => this.estadoGuardado());
  protected readonly error = signal<string | null>(null);

  protected readonly hoy = hoyBogota();
  protected readonly fecha = signal('');
  protected readonly hora = signal('');
  protected readonly profesional = signal('');
  protected readonly agendando = computed(() => this.agendar() !== null && this.elegido() === 'agendada');
  protected readonly puedeGuardar = computed(() => {
    if (this.ocupado()) return false;
    return this.agendando() ? !!(this.fecha() && this.hora() && this.profesional().trim()) : this.elegido() !== this.estado();
  });
  protected readonly textoBoton = computed(() => {
    if (this.ocupado()) return 'Guardando…';
    if (!this.agendando()) return 'Guardar estado';
    return this.estado() === 'agendada' ? 'Reprogramar y avisar' : 'Agendar y avisar';
  });

  protected elegir(valor: string): void {
    this.elegido.set(valor as E);
  }

  protected async enviar(): Promise<void> {
    const actual = this.estado();
    const nuevo = this.elegido();
    if (!this.puedeGuardar()) return;
    const agendar = this.agendando() ? this.agendar() : null;
    this.ocupado.set(true);
    this.error.set(null);
    try {
      const aviso = agendar
        ? await agendar(actual, { inicio: bogotaAIso(this.fecha(), this.hora()), profesional: this.profesional().trim() })
        : await this.guardar()(actual, nuevo);
      this.fecha.set('');
      this.hora.set('');
      this.profesional.set('');
      this.terminar(this.resumen(nuevo, aviso));
    } catch (e) {
      // Si lo que se ve ya no es lo que hay guardado, se avisa y se vuelve a consultar.
      if (e instanceof ErrorApi && (e.codigo === 'status_changed' || e.codigo === 'request_not_found')) {
        this.terminar(e.message);
      } else {
        this.error.set(mensajeDeError(e));
      }
    } finally {
      this.ocupado.set(false);
    }
  }

  private resumen(nuevo: E, aviso: boolean | void): string {
    const destino = this.destino();
    let texto = `Estado actualizado a «${this.etiquetas()[nuevo]}».`;
    if (destino) texto += ` Quedó en «${destino(nuevo)}».`;
    if (aviso === true) texto += ' El WhatsApp de confirmación quedó en cola.';
    if (aviso === false) texto += ' No se pudo preparar el WhatsApp porque el número no es válido: avísale por teléfono.';
    return texto;
  }

  private terminar(mensaje: string): void {
    this.aviso.open(mensaje, 'Cerrar', { duration: 7000 });
    // Si se salió de la pantalla mientras guardaba, ya no hay a quién avisar.
    if (!this.destruccion.destroyed) this.cambiada.emit();
  }
}
