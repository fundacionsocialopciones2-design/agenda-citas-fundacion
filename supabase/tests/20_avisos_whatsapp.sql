-- Pruebas de la migración 32 (avisos_whatsapp). No deja datos: el bloque final lanza un error con los
-- resultados, que revierte todo (no se envía ningún mensaje). Registros ficticios con documentos 99900001xx.
begin;

create temp table t_res (n int, prueba text, ok boolean, detalle text);
create temp table t_out (clave text, valor jsonb);
grant all on t_out to authenticated, anon, service_role;

insert into auth.users (id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin.prueba@example.com'),
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'esp.prueba@example.com');
insert into public.profiles (id, full_name, role) values
  ('00000000-0000-0000-0000-0000000000a1', 'Admin Prueba', 'admin'),
  ('00000000-0000-0000-0000-0000000000a2', 'Especialista Prueba', 'especialista');

insert into public.bot_solicitudes (tipo, telefono, servicio, nombre_completo, numero_documento, modalidad, direccion, estado, autoriza_datos_at)
values
  ('cita', '570000000001', 'Fonoaudiología', 'ana maría prueba', '9990000101', 'A domicilio', E'Calle 1\n  # 2-3', 'pendiente', now()),
  ('servicio', '570000000002', 'Asesoría jurídica', 'Beto Prueba', '9990000102', 'Virtual', null, 'pendiente', now()),
  ('cita', '123', 'Optometría', 'Caro Prueba', '9990000103', null, null, 'pendiente', now()),
  ('urgencia', '570000000001', 'x', 'Urg Prueba', '9990000104', null, null, 'pendiente', now());
insert into public.bot_inscripciones (telefono, curso, nombre_completo, tipo_documento, numero_documento,
                                      telefono_contacto, correo, ciudad, modalidad, estado, autoriza_datos_at)
values ('570000000003', 'Curso de prueba', 'Dani Prueba', 'CC', '9990000105', '3000000000', 'x@example.com', 'Bogotá', 'Virtual', 'pendiente', now());

create temp table t_ids as
select (select id from public.bot_solicitudes where numero_documento = '9990000101') as cita,
       (select id from public.bot_solicitudes where numero_documento = '9990000102') as ases,
       (select id from public.bot_solicitudes where numero_documento = '9990000103') as sintel,
       (select id from public.bot_solicitudes where numero_documento = '9990000104') as urg,
       (select id from public.bot_inscripciones where numero_documento = '9990000105') as insc,
       now() + interval '10 days' as cuando;
grant select on t_ids to authenticated, anon, service_role;

do $$
declare
  c record; v jsonb; a record;
begin
  select * into c from t_ids;
  set local role authenticated;
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

  insert into t_out values
    ('exige_cita', public.admin_cambiar_estado_cita_pendiente(c.cita, 'pendiente', 'agendada')),
    ('exige_ases', public.admin_cambiar_estado_asesoria(c.ases, 'pendiente', 'agendada')),
    ('sin_prof', public.admin_agendar_solicitud(c.cita, 'cita', 'pendiente', c.cuando, ' | ')),
    ('pasada', public.admin_agendar_solicitud(c.cita, 'cita', 'pendiente', now() - interval '1 hour', 'Dra. X')),
    ('urgencia', public.admin_agendar_solicitud(c.urg, 'cita', 'pendiente', c.cuando, 'Dra. X')),
    ('tipo_malo', public.admin_agendar_solicitud(c.urg, 'urgencia', 'pendiente', c.cuando, 'Dra. X')),
    ('viejo', public.admin_agendar_solicitud(c.cita, 'cita', 'contactado', c.cuando, 'Dra. X'));
  insert into t_out values ('sin_aviso', coalesce(public.admin_aviso('cita', c.cita), 'null'));

  insert into t_out values ('agenda1', public.admin_agendar_solicitud(c.cita, 'cita', 'pendiente', c.cuando, 'Dra.  Prueba | Uno'));
  insert into t_out values ('agenda2', public.admin_agendar_solicitud(c.cita, 'cita', 'agendada', c.cuando + interval '1 day', 'Dr. Dos'));
  insert into t_out values ('agenda_ases', public.admin_agendar_solicitud(c.ases, 'servicio', 'pendiente', c.cuando, 'Abg. Tres'));
  insert into t_out values ('agenda_sintel', public.admin_agendar_solicitud(c.sintel, 'cita', 'pendiente', c.cuando, 'Dr. Dos'));
  insert into t_out values ('matricula', public.admin_cambiar_estado_inscripcion(c.insc, 'pendiente', 'matriculado'));
  insert into t_out values ('desmatricula', public.admin_cambiar_estado_inscripcion(c.insc, 'matriculado', 'contactado'));
  insert into t_out values ('aviso_anulado', coalesce(public.admin_aviso('inscripcion', c.insc), 'null'));
  insert into t_out values ('rematricula', public.admin_cambiar_estado_inscripcion(c.insc, 'contactado', 'matriculado'));
  insert into t_out values ('aviso_cita', public.admin_aviso('cita', c.cita));

  -- n8n toma los avisos
  reset role;
  set local role service_role;
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  insert into t_out select 'tomados', coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'cuerpo', p.cuerpo)), '[]') from public.bot_avisos_pendientes(50) p
   where p.cuerpo->>'to' in ('570000000001', '570000000002', '570000000003');
  insert into t_out select 'segunda', to_jsonb(count(*)) from public.bot_avisos_pendientes(50) p
   where p.cuerpo->>'to' in ('570000000001', '570000000002', '570000000003');
  reset role;
end $$;

create temp table t_av as
select (select id from agenda.avisos_whatsapp where destino = '570000000001' and estado = 'enviando') as cita,
       (select id from agenda.avisos_whatsapp where destino = '570000000002' and estado = 'enviando') as ases,
       (select id from agenda.avisos_whatsapp where destino = '570000000003' and estado = 'enviando') as insc;
grant select on t_av to authenticated, anon, service_role;

do $$
declare
  c record; a record; v jsonb;
begin
  select * into c from t_ids;
  select * into a from t_av;
  set local role service_role;
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  insert into t_out values
    ('res_ok', public.bot_aviso_resultado(a.cita, true, 'wamid.PRUEBA')),
    ('res_doble', public.bot_aviso_resultado(a.cita, false, null, 'tarde')),
    ('res_fallo', public.bot_aviso_resultado(a.ases, false, null, 'plantilla no aprobada'));
  reset role;

  -- la inscripción queda sin confirmación durante más de 15 minutos
  update agenda.avisos_whatsapp set tomado_en = now() - interval '20 minutes' where id = a.insc;
  set local role service_role;
  perform count(*) from public.bot_avisos_pendientes(1);
  reset role;
  insert into t_out select 'estados', jsonb_build_object(
    'cita', (select estado from agenda.avisos_whatsapp where id = a.cita),
    'ases', (select estado from agenda.avisos_whatsapp where id = a.ases),
    'insc', (select estado || '/' || error from agenda.avisos_whatsapp where id = a.insc));

  set local role authenticated;
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
  insert into t_out values
    ('reintento', public.admin_reintentar_aviso(a.ases)),
    ('reintento_enviado', public.admin_reintentar_aviso(a.cita));
  insert into t_out values ('atendida', public.admin_cambiar_estado_asesoria(c.ases, 'agendada', 'atendida'));
  insert into t_out values ('aviso_tras_atendida', public.admin_aviso('servicio', c.ases));
  insert into t_out values ('cancelada', public.admin_cambiar_estado_asesoria(c.ases, 'atendida', 'cancelada'));
  insert into t_out values ('aviso_tras_cancelar', coalesce(public.admin_aviso('servicio', c.ases), 'null'));

  v := '[]';
  begin perform public.bot_avisos_pendientes(1); exception when others then v := v || to_jsonb(sqlstate); end;
  begin perform public.bot_aviso_resultado(a.cita, true); exception when others then v := v || to_jsonb(sqlstate); end;
  begin perform public.revisar_inactividad(); exception when others then v := v || to_jsonb(sqlstate); end;
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
  begin perform public.admin_agendar_solicitud(c.cita, 'cita', 'agendada', c.cuando, 'Dr. X'); exception when others then v := v || to_jsonb(sqlerrm); end;
  begin perform public.admin_aviso('cita', c.cita); exception when others then v := v || to_jsonb(sqlerrm); end;
  begin perform public.admin_reintentar_aviso(a.ases); exception when others then v := v || to_jsonb(sqlerrm); end;
  reset role;
  set local role anon;
  begin perform public.admin_agendar_solicitud(c.cita, 'cita', 'agendada', c.cuando, 'Dr. X'); exception when others then v := v || to_jsonb(sqlstate); end;
  begin perform public.bot_avisos_pendientes(1); exception when others then v := v || to_jsonb(sqlstate); end;
  begin perform public.revisar_inactividad(); exception when others then v := v || to_jsonb(sqlstate); end;
  reset role;
  insert into t_out values ('permisos', v);
end $$;

insert into t_res
select 1, '«Agendada» sin fecha ni profesional → schedule_required',
  (select valor->>'code' from t_out where clave = 'exige_cita') = 'schedule_required'
  and (select valor->>'code' from t_out where clave = 'exige_ases') = 'schedule_required', null;
insert into t_res
select 2, 'Validaciones al agendar y nada queda encolado',
  (select valor->>'code' from t_out where clave = 'sin_prof') = 'professional_required'
  and (select valor->>'code' from t_out where clave = 'pasada') = 'invalid_date'
  and (select valor->>'code' from t_out where clave = 'urgencia') = 'request_not_found'
  and (select valor->>'code' from t_out where clave = 'tipo_malo') = 'request_not_found'
  and (select valor->>'code' from t_out where clave = 'viejo') = 'status_changed'
  and (select valor from t_out where clave = 'sin_aviso') = 'null'::jsonb, null;
insert into t_res
select 3, 'Agendar y reprogramar: solo queda vivo el último aviso, con nota',
  (select valor from t_out where clave = 'agenda1') = '{"ok":true,"aviso":true}'::jsonb
  and (select valor from t_out where clave = 'agenda2') = '{"ok":true,"aviso":true}'::jsonb
  and (select count(*) from agenda.avisos_whatsapp where origen = 'cita' and origen_id = i.cita) = 2
  and (select count(*) from agenda.avisos_whatsapp where origen = 'cita' and origen_id = i.cita and estado = 'anulado') = 1
  and s.estado = 'agendada' and s.notas like '%Admin Prueba: Agendada para %Dra. Prueba Uno%Dr. Dos', s.notas
  from t_ids i join public.bot_solicitudes s on s.id = i.cita;
insert into t_res
select 4, 'Cuerpo de plantilla: destino, nombre, idioma, 5 variables sin saltos de línea',
  x.c->>'to' = '570000000001'
  and x.c->>'messaging_product' = 'whatsapp' and x.c->>'type' = 'template'
  and x.c#>>'{template,name}' = 'atencion_confirmada'
  and x.c#>>'{template,language,code}' = 'es_CO'
  and jsonb_array_length(x.c#>'{template,components,0,parameters}') = 5
  and x.c#>>'{template,components,0,parameters,0,text}' = 'Ana'
  and x.c#>>'{template,components,0,parameters,1,text}' = 'Fonoaudiología'
  and x.c#>>'{template,components,0,parameters,3,text}' = 'Dr. Dos'
  and x.c#>>'{template,components,0,parameters,4,text}' = 'Atención a domicilio en Calle 1 # 2-3', x.c::text
  from (select e->'cuerpo' as c from t_out, jsonb_array_elements(valor) e
         where clave = 'tomados' and e#>>'{cuerpo,to}' = '570000000001') x;
insert into t_res
select 5, 'Asesoría virtual y curso encolan; teléfono inválido agenda sin aviso',
  jsonb_array_length((select valor from t_out where clave = 'tomados')) = 3
  and exists (select 1 from t_out, jsonb_array_elements(valor) e where clave = 'tomados'
                and e#>>'{cuerpo,to}' = '570000000002' and e#>>'{cuerpo,template,components,0,parameters,4,text}' = 'Atención virtual')
  and exists (select 1 from t_out, jsonb_array_elements(valor) e where clave = 'tomados'
                and e#>>'{cuerpo,to}' = '570000000003' and e#>>'{cuerpo,template,name}' = 'inscripcion_confirmada'
                and e#>>'{cuerpo,template,components,0,parameters,1,text}' = 'Curso de prueba')
  and (select valor from t_out where clave = 'agenda_sintel') = '{"ok":true,"aviso":false}'::jsonb
  and (select valor->>'aviso' from t_out where clave = 'matricula') = 'true'
  and (select valor from t_out where clave = 'aviso_anulado') = 'null'::jsonb
  and (select valor->>'aviso' from t_out where clave = 'rematricula') = 'true'
  and (select valor->>'estado' from t_out where clave = 'aviso_cita') = 'pendiente', null;
insert into t_res
select 6, 'Un aviso tomado no se entrega dos veces',
  (select valor from t_out where clave = 'segunda') = '0'::jsonb, null;
insert into t_res
select 7, 'Resultado: enviado, fallido y sin confirmación (15 min); no se sobrescribe',
  (select valor->>'ok' from t_out where clave = 'res_ok') = 'true'
  and (select valor->>'ok' from t_out where clave = 'res_doble') = 'false'
  and (select valor->>'ok' from t_out where clave = 'res_fallo') = 'true'
  and valor = '{"cita":"enviado","ases":"fallido","insc":"fallido/sin_confirmacion"}'::jsonb, valor::text
  from t_out where clave = 'estados';
insert into t_res
select 8, 'Reintentar solo los fallidos',
  (select valor->>'ok' from t_out where clave = 'reintento') = 'true'
  and (select valor->>'code' from t_out where clave = 'reintento_enviado') = 'notice_not_retryable', null;
insert into t_res
select 9, '«Atendida» conserva el aviso; «Cancelada» lo anula',
  (select valor->>'ok' from t_out where clave = 'atendida') = 'true'
  and (select valor->>'estado' from t_out where clave = 'aviso_tras_atendida') = 'pendiente'
  and (select valor->>'ok' from t_out where clave = 'cancelada') = 'true'
  and (select valor from t_out where clave = 'aviso_tras_cancelar') = 'null'::jsonb, null;
insert into t_res
select 10, 'Permisos: bandeja solo service_role; especialista y anon fuera; revisar_inactividad cerrada',
  valor = '["42501","42501","42501","forbidden","forbidden","forbidden","42501","42501","42501"]'::jsonb
  and has_function_privilege('service_role', 'public.revisar_inactividad()', 'execute')
  and has_function_privilege('service_role', 'public.bot_avisos_pendientes(int)', 'execute')
  and not has_table_privilege('authenticated', 'agenda.avisos_whatsapp', 'select'), valor::text
  from t_out where clave = 'permisos';

do $$ begin
  raise exception 'RESULTADOS %', (select json_agg(json_build_object('n', n, 'prueba', prueba,
    'resultado', case when ok then 'OK' else 'FALLO' end, 'detalle', detalle) order by n) from t_res);
end $$;
