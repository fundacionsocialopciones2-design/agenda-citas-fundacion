-- Pruebas de la migración 30 (gestion_inscripciones_asesorias). No deja datos: el bloque final lanza un error
-- con los resultados, que revierte todo. Registros ficticios con documentos 99900000xx.
begin;

create temp table t_res (n int, prueba text, ok boolean, detalle text);
create temp table t_out (clave text, valor jsonb);
grant all on t_out to authenticated, anon;

insert into auth.users (id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin.prueba@example.com'),
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'esp.prueba@example.com');
insert into public.profiles (id, full_name, role) values
  ('00000000-0000-0000-0000-0000000000a1', 'Admin Prueba', 'admin'),
  ('00000000-0000-0000-0000-0000000000a2', 'Especialista Prueba', 'especialista');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
insert into t_out select 'antes', public.admin_conteo_gestion();
reset role;

insert into public.bot_inscripciones (telefono, curso, nombre_completo, tipo_documento, numero_documento,
                                      telefono_contacto, correo, ciudad, modalidad, estado, autoriza_datos_at)
select '570000000001', 'Curso x', 'Insc ' || e, 'CC', '999000000' || n, '3000000000', 'x@example.com', 'Bogotá', 'Virtual', e, now()
  from unnest(array['pendiente', 'contactado', 'matriculado', 'cancelado']) with ordinality u(e, n);
insert into public.bot_solicitudes (tipo, telefono, servicio, nombre_completo, numero_documento, estado, autoriza_datos_at)
select 'servicio', '570000000001', 'x', 'Ases ' || e, '999000001' || n, e, now()
  from unnest(array['pendiente', 'contactado', 'agendada', 'atendida', 'cancelada']) with ordinality u(e, n);
insert into public.bot_solicitudes (tipo, telefono, servicio, nombre_completo, numero_documento, estado, autoriza_datos_at)
values ('urgencia', '570000000001', 'x', 'Urg', '9990000020', 'pendiente', now());

create temp table t_ids as
select (select id from public.bot_inscripciones where numero_documento = '9990000001') as insc,
       (select id from public.bot_solicitudes where numero_documento = '9990000011') as ases,
       (select id from public.bot_solicitudes where numero_documento = '9990000020') as urg;
grant select on t_ids to authenticated, anon;

do $$
declare
  c record; v jsonb; v_anon text; vista text;
begin
  select * into c from t_ids;
  set local role authenticated;
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
  insert into t_out values ('despues', public.admin_conteo_gestion());
  foreach vista in array array['por_confirmar', 'confirmados', 'cancelados'] loop
    insert into t_out select 'insc_' || vista, jsonb_agg(i.estado order by i.numero_documento)
      from public.admin_inscripciones(p_vista => vista) i where i.numero_documento like '999000000%';
    insert into t_out select 'ases_' || vista, jsonb_agg(s.estado order by s.numero_documento)
      from public.admin_solicitudes_asesoria(p_vista => vista) s where s.numero_documento like '999000001%';
  end loop;
  insert into t_out select 'sin_vista', to_jsonb(count(*)) from public.admin_inscripciones() i where i.numero_documento like '999000000%';
  insert into t_out values
    ('insc_ok', public.admin_cambiar_estado_inscripcion(c.insc, 'pendiente', 'matriculado')),
    ('insc_viejo', public.admin_cambiar_estado_inscripcion(c.insc, 'pendiente', 'cancelado')),
    ('insc_malo', public.admin_cambiar_estado_inscripcion(c.insc, 'matriculado', 'agendada')),
    ('insc_nada', public.admin_cambiar_estado_inscripcion(-1, 'pendiente', 'matriculado')),
    ('ases_ok', public.admin_cambiar_estado_asesoria(c.ases, 'pendiente', 'atendida')),
    ('ases_urg', public.admin_cambiar_estado_asesoria(c.urg, 'pendiente', 'atendida'));
  insert into t_out select 'movidos', jsonb_build_object(
    'insc', exists (select 1 from public.admin_inscripciones(p_vista => 'confirmados') i where i.id = c.insc),
    'ases', exists (select 1 from public.admin_solicitudes_asesoria(p_vista => 'confirmados') s where s.id = c.ases));

  v := '[]';
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
  begin perform public.admin_conteo_gestion(); exception when others then v := v || to_jsonb(sqlerrm); end;
  begin perform public.admin_inscripciones(); exception when others then v := v || to_jsonb(sqlerrm); end;
  begin perform public.admin_solicitudes_asesoria(); exception when others then v := v || to_jsonb(sqlerrm); end;
  begin perform public.admin_cambiar_estado_inscripcion(c.insc, 'matriculado', 'cancelado'); exception when others then v := v || to_jsonb(sqlerrm); end;
  begin perform public.admin_cambiar_estado_asesoria(c.ases, 'atendida', 'cancelada'); exception when others then v := v || to_jsonb(sqlerrm); end;
  reset role;
  set local role anon;
  begin perform public.admin_cambiar_estado_inscripcion(c.insc, 'matriculado', 'cancelado'); exception when others then v := v || to_jsonb(sqlstate); end;
  reset role;
  insert into t_out values ('permisos', v);
end $$;

insert into t_res
select 1, 'Cada pestaña de inscripciones trae sus estados',
  (select valor from t_out where clave = 'insc_por_confirmar') = '["pendiente","contactado"]'::jsonb
  and (select valor from t_out where clave = 'insc_confirmados') = '["matriculado"]'::jsonb
  and (select valor from t_out where clave = 'insc_cancelados') = '["cancelado"]'::jsonb
  and (select valor from t_out where clave = 'sin_vista') = '4'::jsonb, null;
insert into t_res
select 2, 'Cada pestaña de asesorías trae sus estados',
  (select valor from t_out where clave = 'ases_por_confirmar') = '["pendiente","contactado"]'::jsonb
  and (select valor from t_out where clave = 'ases_confirmados') = '["agendada","atendida"]'::jsonb
  and (select valor from t_out where clave = 'ases_cancelados') = '["cancelada"]'::jsonb, null;
insert into t_res
select 3, 'Conteos: +2/+1/+1 inscripciones y +2/+2/+1 asesorías',
  (d.valor->'inscripciones'->>'por_confirmar')::int = (a.valor->'inscripciones'->>'por_confirmar')::int + 2
  and (d.valor->'inscripciones'->>'confirmados')::int = (a.valor->'inscripciones'->>'confirmados')::int + 1
  and (d.valor->'inscripciones'->>'cancelados')::int = (a.valor->'inscripciones'->>'cancelados')::int + 1
  and (d.valor->'asesorias'->>'por_confirmar')::int = (a.valor->'asesorias'->>'por_confirmar')::int + 2
  and (d.valor->'asesorias'->>'confirmados')::int = (a.valor->'asesorias'->>'confirmados')::int + 2
  and (d.valor->'asesorias'->>'cancelados')::int = (a.valor->'asesorias'->>'cancelados')::int + 1, d.valor::text
  from t_out a, t_out d where a.clave = 'antes' and d.clave = 'despues';
insert into t_res
select 4, 'Cambiar estado mueve a Confirmados',
  (select valor->>'ok' from t_out where clave = 'insc_ok') = 'true'
  and (select valor->>'ok' from t_out where clave = 'ases_ok') = 'true'
  and (select (valor->>'insc')::boolean and (valor->>'ases')::boolean from t_out where clave = 'movidos'), null;
insert into t_res
select 5, 'Estado viejo, ajeno, inexistente o de otro tipo → rechazado',
  (select valor->>'code' from t_out where clave = 'insc_viejo') = 'status_changed'
  and (select valor->>'code' from t_out where clave = 'insc_malo') = 'invalid_status'
  and (select valor->>'code' from t_out where clave = 'insc_nada') = 'request_not_found'
  and (select valor->>'code' from t_out where clave = 'ases_urg') = 'request_not_found', null;
insert into t_res
select 6, 'Especialista → forbidden; anon sin permiso',
  valor = '["forbidden","forbidden","forbidden","forbidden","forbidden","42501"]'::jsonb, valor::text from t_out where clave = 'permisos';

do $$ begin
  raise exception 'RESULTADOS %', (select json_agg(json_build_object('n', n, 'prueba', prueba,
    'resultado', case when ok then 'OK' else 'FALLO' end, 'detalle', detalle) order by n) from t_res);
end $$;
