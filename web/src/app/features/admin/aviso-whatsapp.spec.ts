import { TestBed } from '@angular/core/testing';
import { describe, expect, it, vi } from 'vitest';
import { AgendaApi } from '../../core/agenda.api';
import { Aviso } from '../../core/models';
import { AvisoWhatsapp } from './aviso-whatsapp';

async function renderizar(aviso: Aviso | null) {
  const api = { aviso: vi.fn().mockResolvedValue(aviso), reintentarAviso: vi.fn().mockResolvedValue(undefined) };
  TestBed.configureTestingModule({ providers: [{ provide: AgendaApi, useValue: api }] });
  const fixture = TestBed.createComponent(AvisoWhatsapp);
  fixture.componentRef.setInput('origen', 'cita');
  fixture.componentRef.setInput('origenId', 8);
  await fixture.whenStable();
  fixture.detectChanges();
  return { html: fixture.nativeElement as HTMLElement, api, fixture };
}

const aviso = (estado: Aviso['estado']): Aviso => ({ id: 3, estado, creado: '2026-12-02T15:00:00Z', enviado_en: null });

describe('AvisoWhatsapp', () => {
  it('sin avisos no muestra nada', async () => {
    const { html, api } = await renderizar(null);
    expect(api.aviso).toHaveBeenCalledWith('cita', 8);
    expect(html.textContent?.trim()).toBe('');
  });

  it('en cola ofrece actualizar, no reintentar', async () => {
    const { html } = await renderizar(aviso('pendiente'));
    expect(html.textContent).toContain('en cola');
    expect(html.querySelector('button')?.textContent?.trim()).toBe('Actualizar');
  });

  it('si falló permite reintentar y vuelve a consultar', async () => {
    const { html, api } = await renderizar(aviso('fallido'));
    expect(html.textContent).toContain('no se pudo enviar');
    html.querySelector<HTMLButtonElement>('button')!.click();
    await vi.waitFor(() => expect(api.aviso).toHaveBeenCalledTimes(2));
    expect(api.reintentarAviso).toHaveBeenCalledWith(3);
  });
});
