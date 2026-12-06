-- Migración 31 · bot_autorizacion_primero (26 nov 2026)
-- Aprobado por el usuario. Toca código del motor del chatbot (bot_*), escrito por otra persona.
-- Respaldo de lo anterior: supabase/backups/20261126_bot_antes_de_31.sql
--
-- 1. La autorización de tratamiento de datos se pide ANTES del número de documento (citas, inscripciones,
--    asesorías y urgencias). Ya no se reutiliza la autorización anterior: se pide en cada formulario.
-- 2. Texto nuevo: responsable, datos y finalidad, aviso de dato sensible (voluntario), derechos y cómo
--    ejercerlos, y enlace a la política si se configura en bot_config.enlace_politica_datos.
-- 3. Si en una urgencia no se autoriza, el rechazo recuerda las líneas 123 y 106.
-- «Mis citas y trámites» no cambia. El texto debe revisarlo la asesoría jurídica de la fundación.

create or replace function pg_temp.parchar(p_def text, p_ancla text, p_nuevo text)
returns text language plpgsql as $$
declare
  v_n int := (length(p_def) - length(replace(p_def, p_ancla, ''))) / greatest(length(p_ancla), 1);
begin
  if v_n <> 1 then
    raise exception 'Ancla encontrada % veces (se esperaba 1): %', v_n, p_ancla;
  end if;
  return replace(p_def, p_ancla, p_nuevo);
end $$;

create or replace function pg_temp.parchar_re(p_def text, p_patron text, p_nuevo text)
returns text language plpgsql as $$
declare
  v_n int := (select count(*) from regexp_matches(p_def, p_patron, 'g'));
begin
  if v_n <> 1 then
    raise exception 'Patrón encontrado % veces (se esperaba 1): %', v_n, p_patron;
  end if;
  return regexp_replace(p_def, p_patron, p_nuevo);
end $$;

insert into public.bot_config (clave, valor)
select 'enlace_politica_datos', ''
 where not exists (select 1 from public.bot_config where clave = 'enlace_politica_datos');

create or replace function public.bot_texto_autorizacion(p_tipo text)
returns text
language sql
stable
set search_path = public
as $$
  with c as (
    select coalesce((select valor from bot_config where clave = 'nombre_fundacion'), 'La fundación') as nombre,
           (select nullif(trim(valor), '') from bot_config where clave = 'telefono_fundacion') as telefono,
           (select nullif(trim(valor), '') from bot_config where clave = 'enlace_politica_datos') as politica
  )
  select concat_ws(E'\n\n',
    '🔒 *Autorización de datos personales* (Ley 1581 de 2012)',
    '*' || c.nombre || '* es responsable de tus datos. Te pediremos tu documento, nombre y contacto'
      || case when p_tipo in ('cita', 'urgencia') then ', y lo que nos cuentes sobre tu salud,' else '' end
      || ' y los usaremos solo para gestionar tu '
      || case p_tipo when 'cita' then 'cita' when 'inscripcion' then 'inscripción'
                     when 'urgencia' then 'atención' else 'solicitud' end || '.',
    case when p_tipo in ('cita', 'urgencia')
           then 'Los datos de salud son *sensibles*: no estás obligado(a) a autorizar su uso.'
         when p_tipo = 'servicio'
           then 'Si nos cuentas datos *sensibles* (salud u otros de tu vida privada), no estás obligado(a) a hacerlo.'
    end,
    'Puedes conocerlos, actualizarlos, corregirlos, pedir que los borremos o retirar esta autorización'
      || coalesce(' en el *' || c.telefono || '*', '') || '.',
    '📄 Política de tratamiento de datos: ' || c.politica,
    '¿Nos autorizas?')
  from c;
$$;
revoke all on function public.bot_texto_autorizacion(text) from public, anon, authenticated;
grant execute on function public.bot_texto_autorizacion(text) to service_role;

-- Orden de pasos: «consentimiento» antes que «num_doc».
create or replace function public.bot_form_siguiente(f jsonb)
returns text
language plpgsql
immutable
as $$
declare
  d     jsonb   := coalesce(f->'datos', '{}');
  v_dom boolean := coalesce(f->'datos'->>'modalidad', '') ilike '%domicilio%';
  p     text;
begin
  foreach p in array case f->>'tipo'
    when 'inscripcion' then array['consentimiento','num_doc','reconocido','tipo_doc','nombre_completo','telefono',
                                  'correo','ciudad','modalidad','direccion']
    when 'cita'        then array['consentimiento','num_doc','reconocido','tipo_doc','nombres','apellidos','telefono',
                                  'modalidad','direccion','profesional','fecha','hora','preferencia']
    when 'servicio'    then array['consentimiento','num_doc','reconocido','tipo_doc','nombre_completo','telefono',
                                  'correo','detalle','preferencia']
    when 'urgencia'    then array['consentimiento','num_doc','tipo_doc','nombre_completo','telefono',
                                  'detalle','modalidad','direccion']
    else array[]::text[] end
  loop
    -- Solo se detiene si ya está inscrito en ESTE mismo curso; sus otros trámites se ven en "Mis citas y trámites"
    continue when p = 'reconocido' and not (f ? 'duplicado');
    continue when p = 'modalidad'   and jsonb_array_length(coalesce(f->'modalidades', '[]')) <= 1;
    continue when p = 'direccion'   and not v_dom;
    continue when p in ('profesional','fecha','hora')
              and (f->>'especialidad_id' is null or v_dom or coalesce((f->>'sin_horarios')::boolean, false));
    continue when p = 'preferencia' and d ? 'inicio';
    if p = 'profesional' then
      if not d ? 'especialista_id' then return p; end if;
      continue;
    end if;
    if p = 'hora' then
      if not d ? 'inicio' then return p; end if;
      continue;
    end if;
    if not d ? p then return p; end if;
  end loop;
  return 'confirmar';
end;
$$;

do $migr$
declare
  v text := pg_get_functiondef('public.bot_form_pregunta(jsonb)'::regprocedure);
begin
  v := pg_temp.parchar_re(v, $p$v_txt := '🔒 Para continuar necesitamos tu autorización.*?¿Nos autorizas\?';$p$,
                             $n$v_txt := bot_texto_autorizacion(v_tipo);$n$);
  execute v;
end $migr$;

do $migr$
declare
  v text := pg_get_functiondef('public.bot_formulario(text, text, jsonb)'::regprocedure);
begin
  -- La autorización recién dada no se reemplaza por una anterior de la persona.
  v := pg_temp.parchar(v, $a$'consentimiento', v_per->>'consentimiento', $a$, '');
  v := pg_temp.parchar(v, $a$|| 'Si cambias de opinión, puedes intentarlo de nuevo cuando quieras.'$a$,
    $n$|| 'Si cambias de opinión, puedes intentarlo de nuevo cuando quieras.'
        || case when v_tipo = 'urgencia'
                  then E'\n\n⚠️ Si tu vida está en riesgo, llama ya al *123*. Si estás en crisis emocional, llama a la *Línea 106*.'
                else '' end$n$);
  execute v;
end $migr$;
