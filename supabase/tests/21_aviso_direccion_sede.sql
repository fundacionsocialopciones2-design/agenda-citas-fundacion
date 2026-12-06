-- Prueba de la migración 33 (aviso_direccion_sede): el «lugar» del WhatsApp según la solicitud. No deja datos:
-- el bloque final lanza un error con los resultados, que revierte todo. Documentos 99900002xx.
begin;
insert into auth.users (id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin.prueba@example.com');
insert into public.profiles (id, full_name, role) values ('00000000-0000-0000-0000-0000000000a1', 'Admin Prueba', 'admin');
insert into public.bot_solicitudes (tipo, telefono, servicio_id, servicio, nombre_completo, numero_documento, modalidad, direccion, estado, autoriza_datos_at)
select t.tipo, '570000000009', t.sid, t.sid, 'Prueba ' || t.n, '999000020' || t.n, t.modo, t.dir, 'pendiente', now()
from (values (1,'cita','sal_fono','En sede',null), (2,'servicio','jur_peticion','Presencial',null), (3,'servicio','emp_estres',null,null),
             (4,'cita','sal_fono','A domicilio','Calle 1 # 2-3'), (5,'servicio','jur_peticion','Virtual',null)) t(n,tipo,sid,modo,dir);
create temp table t_ids as select id, tipo, numero_documento from public.bot_solicitudes where numero_documento like '999000020%';
grant select on t_ids to authenticated;
do $$
declare r record;
begin
  set local role authenticated;
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
  for r in select * from t_ids loop
    perform public.admin_agendar_solicitud(r.id, r.tipo, 'pendiente', now() + interval '5 days', 'Dra. Prueba');
  end loop;
  reset role;
  -- Esperado: 1 y 2 la dirección de la sede; 3 además «o en las instalaciones de tu empresa»; 4 domicilio; 5 virtual.
  raise exception 'RESULTADOS %', (select json_agg(json_build_object('caso', i.numero_documento, 'lugar', a.variables[5]) order by i.numero_documento)
    from t_ids i join agenda.avisos_whatsapp a on a.origen_id = i.id and a.origen = i.tipo and a.estado = 'pendiente');
end $$;
