-- Respaldo previo a la migración 31 (bot_autorizacion_primero), 26 nov 2026.
-- Para revertir: deshacer los reemplazos de abajo (cada texto original está tal como estaba desplegado,
-- con saltos de línea CRLF), borrar la función nueva y la clave de configuración.

-- bot_form_siguiente(jsonb): el orden de pasos empezaba por el documento. Es la versión de la migración 22
-- (ver ../migrations/20261125000022_bot_elegir_profesional.sql):
--   inscripcion: num_doc, reconocido, tipo_doc, consentimiento, nombre_completo, telefono, correo, ciudad, modalidad, direccion
--   cita:        num_doc, reconocido, tipo_doc, consentimiento, nombres, apellidos, telefono, modalidad, direccion,
--                profesional, fecha, hora, preferencia
--   servicio:    num_doc, reconocido, tipo_doc, consentimiento, nombre_completo, telefono, correo, detalle, preferencia
--   urgencia:    num_doc, tipo_doc, consentimiento, nombre_completo, telefono, detalle, modalidad, direccion

-- bot_formulario(text, text, jsonb), paso num_doc: tomaba la autorización anterior de la persona.
--         d := d || jsonb_strip_nulls(jsonb_build_object(
--                'tipo_doc', v_per->>'tipo_doc', 'consentimiento', v_per->>'consentimiento', 'telefono', v_per->>'telefono'));
-- bot_formulario, rechazo de la autorización: terminaba en
--         || 'Si cambias de opinión, puedes intentarlo de nuevo cuando quieras.', '[]', null, true));

-- bot_form_pregunta(jsonb), paso consentimiento:
--     v_txt := '🔒 Para continuar necesitamos tu autorización para el tratamiento de tus datos personales '
--              || '(Ley 1581 de 2012). Los usaremos solo para gestionar tu '
--              || case v_tipo when 'cita' then 'cita' when 'inscripcion' then 'inscripción'
--                             when 'urgencia' then 'atención' else 'solicitud' end || '. ¿Nos autorizas?';

-- Objetos nuevos de la 31:
--   drop function public.bot_texto_autorizacion(text);
--   delete from public.bot_config where clave = 'enlace_politica_datos';
