-- Migración 32 · avisos_whatsapp (2 dic 2026)
-- Decisiones del usuario: al agendar una cita pendiente o una asesoría (fecha, hora y profesional) y al
-- matricular un curso, la persona recibe un WhatsApp automático; y se cierra revisar_inactividad al público.
--
-- Diseño: «bandeja de salida» en el esquema agenda. El dashboard encola dentro de la misma transacción que
-- cambia el estado; n8n la lee cada minuto (solo service_role), envía una plantilla de Meta y reporta el
-- resultado. No hay reintento automático: un envío sin confirmación queda «fallido» para no duplicar mensajes.

create table agenda.avisos_whatsapp (
  id bigint generated always as identity primary key,
  origen text not null check (origen in ('cita', 'servicio', 'inscripcion')),
  origen_id bigint not null,
  destino text not null check (destino ~ '^[0-9]{7,15}$'),
  plantilla text not null,
  variables text[] not null,
  inicio timestamptz,
  estado text not null default 'pendiente' check (estado in ('pendiente', 'enviando', 'enviado', 'fallido', 'anulado')),
  intentos smallint not null default 0,
  wa_id text,
  error text,
  creado timestamptz not null default now(),
  creado_por uuid references auth.users (id) on delete set null,
  tomado_en timestamptz,
  enviado_en timestamptz
);
create index on agenda.avisos_whatsapp (origen, origen_id, id desc);
create index on agenda.avisos_whatsapp (creado) where estado in ('pendiente', 'enviando');
create index on agenda.avisos_whatsapp (creado_por);
alter table agenda.avisos_whatsapp enable row level security;   -- sin políticas: solo las funciones
revoke all on agenda.avisos_whatsapp from public, anon, authenticated;

insert into public.bot_config (clave, valor)
select 'idioma_plantillas', 'es_CO'
 where not exists (select 1 from public.bot_config where clave = 'idioma_plantillas');

-- Meta no admite saltos de línea, tabulaciones ni espacios repetidos dentro de una variable.
create or replace function agenda.variable_plantilla(p_texto text, p_max int default 120)
returns text
language sql
immutable
set search_path = ''
as $$
  select left(coalesce(nullif(trim(regexp_replace(coalesce(p_texto, ''), '\s+', ' ', 'g')), ''), '-'), p_max)
$$;

create or replace function agenda.anular_avisos(p_origen text, p_origen_id bigint)
returns void
language sql
set search_path = ''
as $$
  update agenda.avisos_whatsapp set estado = 'anulado'
   where origen = p_origen and origen_id = p_origen_id and estado in ('pendiente', 'fallido')
$$;

create or replace function agenda.encolar_aviso(p_origen text, p_origen_id bigint, p_telefono text,
                                                p_plantilla text, p_variables text[], p_inicio timestamptz)
returns boolean
language plpgsql
set search_path = ''
as $$
declare
  v_destino text := regexp_replace(coalesce(p_telefono, ''), '\D', '', 'g');
begin
  perform agenda.anular_avisos(p_origen, p_origen_id);
  if v_destino !~ '^[0-9]{7,15}$' then return false; end if;
  insert into agenda.avisos_whatsapp (origen, origen_id, destino, plantilla, variables, inicio, creado_por)
  values (p_origen, p_origen_id, v_destino, p_plantilla, p_variables, p_inicio, (select auth.uid()));
  return true;
end $$;

revoke all on function agenda.variable_plantilla(text, int) from public, anon, authenticated;
revoke all on function agenda.anular_avisos(text, bigint) from public, anon, authenticated;
revoke all on function agenda.encolar_aviso(text, bigint, text, text, text[], timestamptz) from public, anon, authenticated;

-- ---------- Agendar una solicitud (cita abierta o asesoría) y avisar ----------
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
    else coalesce((select h.horario_ubicacion from public.bot_heredado(s.servicio_id) h), 'Sede de la fundación')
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

-- «Agendada» ahora exige fecha y profesional (admin_agendar_solicitud); salir de ella anula lo no enviado.
create or replace function public.admin_cambiar_estado_cita_pendiente(p_id bigint, p_estado_actual text, p_estado text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_estado = 'agendada' then return jsonb_build_object('ok', false, 'code', 'schedule_required'); end if;
  v_res := agenda.cambiar_estado_solicitud(p_id, 'cita', p_estado_actual, p_estado);
  if (v_res->>'ok')::boolean and p_estado <> 'atendida' then perform agenda.anular_avisos('cita', p_id); end if;
  return v_res;
end $$;

create or replace function public.admin_cambiar_estado_asesoria(p_id bigint, p_estado_actual text, p_estado text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_estado = 'agendada' then return jsonb_build_object('ok', false, 'code', 'schedule_required'); end if;
  v_res := agenda.cambiar_estado_solicitud(p_id, 'servicio', p_estado_actual, p_estado);
  if (v_res->>'ok')::boolean and p_estado <> 'atendida' then perform agenda.anular_avisos('servicio', p_id); end if;
  return v_res;
end $$;

create or replace function public.admin_cambiar_estado_inscripcion(p_id bigint, p_estado_actual text, p_estado text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  i public.bot_inscripciones;
  v_aviso boolean := false;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_estado is null or p_estado not in ('pendiente', 'contactado', 'matriculado', 'cancelado') then
    return jsonb_build_object('ok', false, 'code', 'invalid_status');
  end if;
  select * into i from public.bot_inscripciones where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'code', 'request_not_found'); end if;
  if i.estado is distinct from p_estado_actual then return jsonb_build_object('ok', false, 'code', 'status_changed'); end if;
  update public.bot_inscripciones set estado = p_estado where id = p_id;

  if p_estado = 'matriculado' and i.estado <> 'matriculado' then
    v_aviso := agenda.encolar_aviso('inscripcion', p_id, i.telefono, 'inscripcion_confirmada', array[
        agenda.variable_plantilla(initcap(split_part(trim(i.nombre_completo), ' ', 1)), 40),
        agenda.variable_plantilla(i.curso, 120)], null);
  elsif p_estado <> 'matriculado' then
    perform agenda.anular_avisos('inscripcion', p_id);
  end if;
  return jsonb_build_object('ok', true, 'aviso', v_aviso);
end $$;

-- ---------- Estado del aviso en el dashboard ----------
create or replace function public.admin_aviso(p_origen text, p_origen_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return (select jsonb_build_object('id', a.id, 'estado', a.estado, 'creado', a.creado, 'enviado_en', a.enviado_en)
            from agenda.avisos_whatsapp a
           where a.origen = p_origen and a.origen_id = p_origen_id and a.estado <> 'anulado'
           order by a.id desc limit 1);
end $$;

create or replace function public.admin_reintentar_aviso(p_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  update agenda.avisos_whatsapp set estado = 'pendiente', error = null, tomado_en = null
   where id = p_id and estado = 'fallido';
  if not found then return jsonb_build_object('ok', false, 'code', 'notice_not_retryable'); end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- Solo n8n (service_role) ----------
-- Entrega y reserva los avisos pendientes, cada uno con el cuerpo listo para la API de WhatsApp.
create or replace function public.bot_avisos_pendientes(p_limite int default 10)
returns table(id bigint, cuerpo jsonb)
language plpgsql
security definer
set search_path = ''
as $$
begin
  update agenda.avisos_whatsapp a set estado = 'fallido', error = 'sin_confirmacion'
   where a.estado = 'enviando' and a.tomado_en < now() - interval '15 minutes';
  return query
    with elegidos as (
      select a.id from agenda.avisos_whatsapp a
       where a.estado = 'pendiente'
       order by a.creado, a.id
       limit least(greatest(coalesce(p_limite, 10), 1), 50)
       for update skip locked
    )
    update agenda.avisos_whatsapp a
       set estado = 'enviando', tomado_en = now(), intentos = a.intentos + 1
      from elegidos e
     where a.id = e.id
    returning a.id, jsonb_build_object(
      'messaging_product', 'whatsapp', 'to', a.destino, 'type', 'template',
      'template', jsonb_build_object(
        'name', a.plantilla,
        'language', jsonb_build_object('code', coalesce((select c.valor from public.bot_config c where c.clave = 'idioma_plantillas'), 'es_CO')),
        'components', jsonb_build_array(jsonb_build_object('type', 'body', 'parameters',
          (select jsonb_agg(jsonb_build_object('type', 'text', 'text', v.texto) order by v.n)
             from unnest(a.variables) with ordinality v(texto, n))))));
end $$;

create or replace function public.bot_aviso_resultado(p_id bigint, p_ok boolean, p_wa_id text default null, p_error text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  update agenda.avisos_whatsapp
     set estado = case when p_ok then 'enviado' else 'fallido' end,
         enviado_en = case when p_ok then now() end,
         wa_id = left(p_wa_id, 200),
         error = case when p_ok then null else left(p_error, 300) end
   where id = p_id and estado = 'enviando';
  return jsonb_build_object('ok', found);
end $$;

revoke all on function public.admin_agendar_solicitud(bigint, text, text, timestamptz, text) from public, anon;
revoke all on function public.admin_aviso(text, bigint) from public, anon;
revoke all on function public.admin_reintentar_aviso(bigint) from public, anon;
grant execute on function public.admin_agendar_solicitud(bigint, text, text, timestamptz, text) to authenticated;
grant execute on function public.admin_aviso(text, bigint) to authenticated;
grant execute on function public.admin_reintentar_aviso(bigint) to authenticated;
revoke all on function public.bot_avisos_pendientes(int) from public, anon, authenticated;
revoke all on function public.bot_aviso_resultado(bigint, boolean, text, text) from public, anon, authenticated;
grant execute on function public.bot_avisos_pendientes(int) to service_role;
grant execute on function public.bot_aviso_resultado(bigint, boolean, text, text) to service_role;

-- Devolvía teléfonos y cambiaba sesiones con la clave pública. n8n la llama con la clave secreta.
revoke execute on function public.revisar_inactividad() from public, anon, authenticated;
grant execute on function public.revisar_inactividad() to service_role;
