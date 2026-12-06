-- Pruebas de la migración 31 (bot_autorizacion_primero). No deja datos: el bloque final lanza un error con los
-- resultados, que revierte todo. Usa el menú real del bot; documentos y teléfonos ficticios.
begin;

create temp table t_res (n int, prueba text, ok boolean, detalle text);
create temp table t_out (clave text, valor text);
grant all on t_out to service_role;

-- Una persona ya conocida, con autorización antigua
insert into public.patients (document_type, document_number, first_names, last_names, phone, data_consent_at)
values ((public.bot_tipos_documento())[1]::public.document_type, '9990003333', 'Conocida', 'Ficticia', '+570000000097', now() - interval '90 days');

do $$
declare
  v_msg text; v_t text; v_r jsonb; v_err text;
  v_textos text[];
  v_form jsonb;
  tipo text;
begin
  set local role service_role;
  begin
    -- Urgencia: rechaza primero; luego autoriza
    v_textos := '{}';
    foreach v_msg in array array['hola', '3', '1', '2'] loop
      v_textos := v_textos || coalesce(public.bot_responder('570000000091', v_msg, 'Prueba')->>'texto', '');
    end loop;
    insert into t_out values ('urg_pide', v_textos[3]), ('urg_rechazo', v_textos[4]);
    foreach v_msg in array array['hola', '3', '1', '1'] loop
      v_r := public.bot_responder('570000000091', v_msg, 'Prueba');
    end loop;
    insert into t_out values ('urg_acepta', v_r->>'texto');

    -- Inscripción (Cursos de idiomas) y asesoría jurídica: el primer paso es la autorización
    v_textos := '{}';
    foreach v_msg in array array['hola', '7', '1', '1'] loop
      v_textos := v_textos || coalesce(public.bot_responder('570000000092', v_msg, 'Prueba')->>'texto', '');
    end loop;
    insert into t_out values ('insc', v_textos[4]);
    v_textos := '{}';
    foreach v_msg in array array['hola', '9', '1', '1'] loop
      v_textos := v_textos || coalesce(public.bot_responder('570000000093', v_msg, 'Prueba')->>'texto', '');
    end loop;
    insert into t_out values ('ases', v_textos[4]);

    -- Persona conocida: autoriza ahora y no se reemplaza por la autorización antigua
    v_form := public.bot_formulario('570000000097', '9990003333', jsonb_build_object(
      'tipo', 'cita', 'paso', 'num_doc', 'modalidades', '["En sede"]'::jsonb,
      'datos', jsonb_build_object('consentimiento', '2030-01-01T00:00:00+00:00')));
    insert into t_out values ('conocida', coalesce(v_form->'form'->'datos'->>'consentimiento', 'sin form') || ' | ' || coalesce(v_form->'form'->'datos'->>'nombres', ''));

    -- Texto: botones de WhatsApp (máximo 1024) en los cuatro tipos
    foreach tipo in array array['cita', 'inscripcion', 'servicio', 'urgencia'] loop
      v_r := public.bot_form_pregunta(jsonb_build_object('tipo', tipo, 'servicio', 'Servicio de prueba'));
      insert into t_out values ('render_' || tipo, (v_r->'form'->>'paso') || ' ' ||
        (public.bot_render(v_r->'r')->'whatsapp'->'interactive'->>'type') || ' ' ||
        length(public.bot_texto_autorizacion(tipo))::text);
    end loop;
  exception when others then
    v_err := sqlstate || ' ' || sqlerrm;
  end;
  reset role;
  insert into t_res values (1, 'service_role ejecuta todo sin error', v_err is null, v_err);
end $$;

insert into t_res select 2, 'Urgencia: pide autorización antes del documento, con aviso de dato sensible y responsable',
  valor like '%Autorización de datos personales%' and valor like '%sensibles%' and valor like '%responsable de tus datos%'
    and valor like '%314 585 0104%' and valor not like '%número de documento%', valor from t_out where clave = 'urg_pide';
insert into t_res select 3, 'Urgencia rechazada: no guarda nada y recuerda el 123 y la línea 106',
  valor like '%123%' and valor like '%106%'
    and not exists (select 1 from public.bot_solicitudes where telefono = '570000000091'), valor from t_out where clave = 'urg_rechazo';
insert into t_res select 4, 'Al autorizar, ahora sí pide el documento', valor like '%número de documento%', valor from t_out where clave = 'urg_acepta';
insert into t_res select 5, 'Inscripción: autorización primero, sin mencionar salud',
  valor like '%Autorización de datos%' and valor like '%inscripción%' and valor not like '%salud%' and valor not like '%número de documento%', valor
  from t_out where clave = 'insc';
insert into t_res select 6, 'Asesoría: autorización primero, con aviso sobre datos sensibles',
  valor like '%Autorización de datos%' and valor like '%no estás obligado(a) a hacerlo%' and valor not like '%número de documento%', valor
  from t_out where clave = 'ases';
insert into t_res select 7, 'Persona conocida conserva la autorización recién dada y se completan sus datos',
  valor = '2030-01-01T00:00:00+00:00 | Conocida', valor from t_out where clave = 'conocida';
insert into t_res select 8, 'Los cuatro tipos empiezan por la autorización y caben como botones',
  count(*) = 4 and bool_and(valor like 'consentimiento button %' and split_part(valor, ' ', 3)::int <= 1024), string_agg(clave || '=' || valor, '; ')
  from t_out where clave like 'render\_%';

-- Enlace a la política cuando se configura
update public.bot_config set valor = 'https://ejemplo.org/politica' where clave = 'enlace_politica_datos';
insert into t_res select 9, 'Muestra la política solo si está configurada',
  public.bot_texto_autorizacion('cita') like '%Política de tratamiento de datos: https://ejemplo.org/politica%'
    and (select valor from t_out where clave = 'urg_pide') not like '%Política de tratamiento%', null;
insert into t_res select 10, 'anon/authenticated no ejecutan la función del texto',
  not has_function_privilege('anon', 'public.bot_texto_autorizacion(text)', 'execute')
    and not has_function_privilege('authenticated', 'public.bot_texto_autorizacion(text)', 'execute'), null;

do $$ begin
  raise exception 'RESULTADOS %', (select json_agg(json_build_object('n', n, 'prueba', prueba,
    'resultado', case when ok then 'OK' else 'FALLO' end, 'detalle', left(detalle, 700)) order by n) from t_res);
end $$;
