-- Migración 30 · gestion_inscripciones_asesorias (26 nov 2026)
-- Pedido del usuario: en Cursos y Asesorías el administrador cambia el estado de cada registro y ve por
-- separado los pendientes de confirmación, los confirmados y los cancelados. Sin tablas nuevas y sin tocar
-- el código del bot; solo se escribe la columna «estado».
--   Pestaña          Inscripciones            Asesorías
--   por_confirmar    pendiente, contactado    pendiente, contactado
--   confirmados      matriculado              agendada, atendida
--   cancelados       cancelado                cancelada

create or replace function agenda.vista_gestion(p_estado text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_estado in ('pendiente', 'contactado') then 'por_confirmar'
              when p_estado in ('matriculado', 'agendada', 'atendida') then 'confirmados'
              else 'cancelados' end
$$;
revoke all on function agenda.vista_gestion(text) from public, anon, authenticated;

-- ---------- Listas con filtro por pestaña (cambia la firma de las migraciones 20 y 21) ----------
drop function if exists public.admin_inscripciones(text, text, text, text);
create or replace function public.admin_inscripciones(p_curso_id text default null, p_categoria_id text default null,
                                                      p_estado text default null, p_busqueda text default null,
                                                      p_vista text default null)
returns table(id bigint, creado timestamptz, curso_id text, curso text, categoria text, nombre_completo text,
              tipo_documento text, numero_documento text, telefono text, telefono_contacto text, correo text,
              ciudad text, direccion text, modalidad text, estado text, autoriza_datos_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_q text := nullif(lower(trim(coalesce(p_busqueda, ''))), '');
  v_doc text := nullif(regexp_replace(upper(coalesce(p_busqueda, '')), '[^0-9A-Z]', '', 'g'), '');
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return query
    select i.id, i.creado, i.curso_id, coalesce(c.titulo, n.titulo, i.curso), coalesce(c.categoria, i.categoria),
           i.nombre_completo, i.tipo_documento, i.numero_documento, i.telefono, i.telefono_contacto, i.correo,
           i.ciudad, i.direccion, i.modalidad, i.estado, i.autoriza_datos_at
    from public.bot_inscripciones i
    left join agenda.cursos_catalogo() c on c.id = i.curso_id
    left join public.bot_nodos n on n.id = i.curso_id
    where (p_curso_id is null or (p_curso_id = '__sin_curso' and i.curso_id is null) or i.curso_id = p_curso_id)
      and (p_categoria_id is null or c.categoria_id = p_categoria_id)
      and (p_estado is null or i.estado = p_estado)
      and (p_vista is null or agenda.vista_gestion(i.estado) = p_vista)
      and (v_q is null
           or position(v_q in lower(i.nombre_completo)) > 0
           or (v_doc is not null and position(v_doc in regexp_replace(upper(i.numero_documento), '[^0-9A-Z]', '', 'g')) > 0))
    order by i.creado desc
    limit 500;
end $$;

drop function if exists public.admin_solicitudes_asesoria(text, text, text, text);
create or replace function public.admin_solicitudes_asesoria(p_servicio_id text default null, p_categoria_id text default null,
                                                             p_estado text default null, p_busqueda text default null,
                                                             p_vista text default null)
returns table(id bigint, creado timestamptz, servicio_id text, servicio text, categoria text, nombre_completo text,
              tipo_documento text, numero_documento text, telefono text, telefono_contacto text, correo text,
              modalidad text, direccion text, detalle text, preferencia text, estado text, notas text,
              autoriza_datos_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_q text := nullif(lower(trim(coalesce(p_busqueda, ''))), '');
  v_doc text := nullif(regexp_replace(upper(coalesce(p_busqueda, '')), '[^0-9A-Z]', '', 'g'), '');
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return query
    select s.id, s.creado, s.servicio_id,
           case when x.tipo = 'info' then x.titulo when x.id is not null then x.titulo || ': sin tipo específico'
                else coalesce(b.titulo, s.servicio) end,
           coalesce(x.categoria, s.categoria),
           s.nombre_completo, s.tipo_documento, s.numero_documento, s.telefono, s.telefono_contacto, s.correo,
           s.modalidad, s.direccion, s.detalle, s.preferencia, s.estado, s.notas, s.autoriza_datos_at
    from public.bot_solicitudes s
    left join agenda.asesorias_nodos() x on x.id = s.servicio_id
    left join public.bot_nodos b on b.id = s.servicio_id
    where s.tipo = 'servicio'
      and (p_servicio_id is null or (p_servicio_id = '__sin_servicio' and s.servicio_id is null) or s.servicio_id = p_servicio_id)
      and (p_categoria_id is null or x.categoria_id = p_categoria_id)
      and (p_estado is null or s.estado = p_estado)
      and (p_vista is null or agenda.vista_gestion(s.estado) = p_vista)
      and (v_q is null
           or position(v_q in lower(s.nombre_completo)) > 0
           or (v_doc is not null and position(v_doc in regexp_replace(upper(coalesce(s.numero_documento, '')), '[^0-9A-Z]', '', 'g')) > 0))
    order by s.creado desc
    limit 500;
end $$;

-- ---------- Cifras de las pestañas ----------
create or replace function public.admin_conteo_gestion()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  select jsonb_build_object(
    'inscripciones', (select jsonb_build_object(
        'por_confirmar', count(*) filter (where agenda.vista_gestion(i.estado) = 'por_confirmar'),
        'confirmados',   count(*) filter (where agenda.vista_gestion(i.estado) = 'confirmados'),
        'cancelados',    count(*) filter (where agenda.vista_gestion(i.estado) = 'cancelados'))
      from public.bot_inscripciones i),
    'asesorias', (select jsonb_build_object(
        'por_confirmar', count(*) filter (where agenda.vista_gestion(s.estado) = 'por_confirmar'),
        'confirmados',   count(*) filter (where agenda.vista_gestion(s.estado) = 'confirmados'),
        'cancelados',    count(*) filter (where agenda.vista_gestion(s.estado) = 'cancelados'))
      from public.bot_solicitudes s where s.tipo = 'servicio'))
    into v;
  return v;
end $$;

-- ---------- Cambio de estado ----------
create or replace function public.admin_cambiar_estado_asesoria(p_id bigint, p_estado_actual text, p_estado text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return agenda.cambiar_estado_solicitud(p_id, 'servicio', p_estado_actual, p_estado);
end $$;

create or replace function public.admin_cambiar_estado_inscripcion(p_id bigint, p_estado_actual text, p_estado text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actual text;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_estado is null or p_estado not in ('pendiente', 'contactado', 'matriculado', 'cancelado') then
    return jsonb_build_object('ok', false, 'code', 'invalid_status');
  end if;
  select i.estado into v_actual from public.bot_inscripciones i where i.id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'code', 'request_not_found'); end if;
  if v_actual is distinct from p_estado_actual then
    return jsonb_build_object('ok', false, 'code', 'status_changed');
  end if;
  update public.bot_inscripciones set estado = p_estado where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.admin_inscripciones(text, text, text, text, text) from public, anon;
revoke all on function public.admin_solicitudes_asesoria(text, text, text, text, text) from public, anon;
revoke all on function public.admin_conteo_gestion() from public, anon;
revoke all on function public.admin_cambiar_estado_asesoria(bigint, text, text) from public, anon;
revoke all on function public.admin_cambiar_estado_inscripcion(bigint, text, text) from public, anon;
grant execute on function public.admin_inscripciones(text, text, text, text, text) to authenticated;
grant execute on function public.admin_solicitudes_asesoria(text, text, text, text, text) to authenticated;
grant execute on function public.admin_conteo_gestion() to authenticated;
grant execute on function public.admin_cambiar_estado_asesoria(bigint, text, text) to authenticated;
grant execute on function public.admin_cambiar_estado_inscripcion(bigint, text, text) to authenticated;
