-- Migración 33 · aviso_direccion_sede (2 dic 2026)
-- Pedido del usuario: el WhatsApp de confirmación debe llevar la dirección de la fundación. Antes salía el texto
-- del menú del bot (en asesorías solo «Sede Chapinero.»; en Fonoaudiología, con el horario). Ahora toda atención
-- en sede usa bot_config.direccion_sede; domicilio y virtual no cambian. Sin punto final: lo pone la plantilla.

insert into public.bot_config (clave, valor)
select 'direccion_sede', 'Sede Chapinero, Carrera 13 # 63-21, Oficina 207, Edificio Pasaje 63, Bogotá'
 where not exists (select 1 from public.bot_config where clave = 'direccion_sede');

create or replace function public.admin_agendar_solicitud(p_id bigint, p_tipo text, p_estado_actual text,
                                                          p_inicio timestamptz, p_profesional text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prof text := trim(regexp_replace(coalesce(p_profesional, ''), '[\s|]+', ' ', 'g'));
  v_res jsonb;
  s public.bot_solicitudes;
  v_lugar text;
  v_fecha text;
  v_aviso boolean;
  v_autor text;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_tipo is null or p_tipo not in ('cita', 'servicio') then return jsonb_build_object('ok', false, 'code', 'request_not_found'); end if;
  if v_prof = '' or length(v_prof) > 80 then return jsonb_build_object('ok', false, 'code', 'professional_required'); end if;
  if p_inicio is null or p_inicio <= now() or p_inicio > now() + interval '1 year' then
    return jsonb_build_object('ok', false, 'code', 'invalid_date');
  end if;

  v_res := agenda.cambiar_estado_solicitud(p_id, p_tipo, p_estado_actual, 'agendada');
  if not (v_res->>'ok')::boolean then return v_res; end if;
  select * into s from public.bot_solicitudes where id = p_id;

  v_lugar := case
    when s.modalidad ilike '%domicilio%' then 'Atención a domicilio en ' || coalesce(nullif(trim(s.direccion), ''), 'la dirección registrada')
    when s.modalidad ilike '%virtual%' then 'Atención virtual'
    else coalesce((select nullif(trim(c.valor), '') from public.bot_config c where c.clave = 'direccion_sede'), 'Sede de la fundación')
         -- Los servicios para empresas también pueden prestarse donde la empresa (así lo dice el menú del bot).
         || case when exists (select 1 from public.bot_heredado(s.servicio_id) h where h.horario_ubicacion ilike '%instalaciones de tu empresa%')
                 then ', o en las instalaciones de tu empresa' else '' end
  end;
  v_fecha := public.bot_fecha_texto((p_inicio at time zone 'America/Bogota')::date) || ', '
             || public.bot_hora_texto(p_inicio, 'America/Bogota');

  v_aviso := agenda.encolar_aviso(p_tipo, p_id, s.telefono, 'atencion_confirmada', array[
      agenda.variable_plantilla(initcap(split_part(trim(s.nombre_completo), ' ', 1)), 40),
      agenda.variable_plantilla(s.servicio, 80),
      agenda.variable_plantilla(v_fecha, 60),
      agenda.variable_plantilla(v_prof, 80),
      agenda.variable_plantilla(v_lugar, 200)], p_inicio);

  select p.full_name into v_autor from public.profiles p where p.id = (select auth.uid());
  update public.bot_solicitudes
     set notas = concat_ws(' | ', nullif(notas, ''),
                           to_char(now() at time zone 'America/Bogota', 'YYYY-MM-DD HH24:MI') || ' · '
                           || coalesce(v_autor, 'Administración') || ': Agendada para ' || v_fecha || ' con ' || v_prof)
   where id = p_id;
  return jsonb_build_object('ok', true, 'aviso', v_aviso);
end $$;

revoke all on function public.admin_agendar_solicitud(bigint, text, text, timestamptz, text) from public, anon;
grant execute on function public.admin_agendar_solicitud(bigint, text, text, timestamptz, text) to authenticated;
