-- =====================================================================
-- Control de Tiempo · 0002 · Utilidades (porte de Utils.gs y Api.gs)
-- =====================================================================
-- Reglas que se mantienen tal cual:
--   * Las fechas viajan como texto 'AAAA-MM-DD' y las horas como 'HH:MM'.
--   * Todo el cálculo de "hoy", mes en curso, mes anterior y año usa la
--     zona horaria indicada en zona_horaria() (antes: ScriptTimeZone).
--   * redondear_hora() imita a roundTime_: si el redondeo cae en 24:00 se
--     queda en 23:5x para no cambiar de día.
-- =====================================================================

-- Zona horaria de la aplicación (antes CONFIG.TIME_ZONE). Cámbiala aquí si
-- algún día hace falta; todas las funciones la consultan.
create or replace function public.zona_horaria()
returns text
language sql
immutable
as $$ select 'America/Caracas'::text $$;

-- Fecha de hoy en la zona de la aplicación.
create or replace function public.hoy()
returns date
language sql
stable
as $$ select ((now() at time zone public.zona_horaria())::date) $$;

-- Hora actual 'HH:MM' en la zona de la aplicación.
create or replace function public.hora_actual()
returns text
language sql
stable
as $$ select to_char(now() at time zone public.zona_horaria(), 'HH24:MI') $$;

-- Modulo siempre positivo (equivalente al truco ((x % n) + n) % n de JS).
create or replace function public.mod_(a integer, b integer)
returns integer
language sql
immutable
as $$ select (((a % b) + b) % b) $$;

-- Texto normalizado para búsquedas: minúsculas, mismo criterio que
-- normalizeText_ (sin acentos, espacios simples, sin extremos). Se usa
-- translate() en lugar de unaccent() para que la función sea immutable y
-- sirva en índices.
create or replace function public.normalizar(texto text)
returns text
language sql
immutable
as $$
  select btrim(regexp_replace(
    translate(lower(coalesce(texto, '')),
      'áàäâãåéèëêíìïîóòöôõúùüûñç',
      'aaaaaaeeeeiiiiooooouuuunc'),
    '\s+', ' ', 'g'))
$$;

-- Clave compacta (solo letras y números) para "15 Sitio web" ~ "15SitioWeb".
create or replace function public.clave_compacta(texto text)
returns text
language sql
immutable
as $$ select regexp_replace(public.normalizar(texto), '[^a-z0-9]', '', 'g') $$;

-- Parte numérica de una clave, para ordenar 2 < 10 < 100 como naturalCompare_.
create or replace function public.parte_numerica(texto text)
returns numeric
language sql
immutable
as $$
  select coalesce(
    nullif(regexp_replace(coalesce(texto, ''), '[^0-9]', '', 'g'), '')::numeric,
    999999999999::numeric)
$$;

-- ¿Hora 'HH:MM' válida? (mismo patrón que isValidTime_).
create or replace function public.es_hora(texto text)
returns boolean
language sql
immutable
as $$ select coalesce(texto, '') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' $$;

-- 'HH:MM' -> minutos desde medianoche.
create or replace function public.hora_a_minutos(hora text)
returns integer
language sql
immutable
as $$
  select (split_part(hora, ':', 1)::integer * 60) + split_part(hora, ':', 2)::integer
$$;

-- Minutos desde medianoche -> 'HH:MM' (ajustado dentro del día).
create or replace function public.minutos_a_hora(minutos integer)
returns text
language sql
immutable
as $$
  select lpad((public.mod_(coalesce(minutos, 0), 1440) / 60)::text, 2, '0')
      || ':'
      || lpad((public.mod_(coalesce(minutos, 0), 1440) % 60)::text, 2, '0')
$$;

-- Redondea 'HH:MM' al múltiplo de "paso" minutos más cercano (10 por
-- omisión). Devuelve NULL si la hora no es válida, igual que roundTime_
-- devuelve ''.
create or replace function public.redondear_hora(hora text, paso integer default 10)
returns text
language plpgsql
immutable
as $$
declare
  v_paso integer := coalesce(nullif(paso, 0), 10);
  v_redondeado integer;
begin
  if not public.es_hora(hora) then
    return null;
  end if;
  v_redondeado := (round(public.hora_a_minutos(hora)::numeric / v_paso) * v_paso)::integer;
  if v_redondeado >= 1440 then
    v_redondeado := 1440 - v_paso;
  end if;
  return public.minutos_a_hora(v_redondeado);
end;
$$;

-- Hora actual redondeada (antes currentRoundedTime_).
create or replace function public.hora_actual_redondeada(paso integer default 10)
returns text
language sql
stable
as $$ select public.redondear_hora(public.hora_actual(), paso) $$;

-- minutos entre dos horas 'HH:MM' (puede ser negativo, como minutesBetween_).
create or replace function public.minutos_entre(inicio text, fin text)
returns integer
language sql
immutable
as $$ select public.hora_a_minutos(fin) - public.hora_a_minutos(inicio) $$;

-- ¿Fecha 'AAAA-MM-DD' válida y existente? (mismo criterio que isValidIsoDate_).
create or replace function public.es_fecha_iso(texto text)
returns boolean
language plpgsql
immutable
as $$
begin
  if coalesce(texto, '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    return false;
  end if;
  begin
    perform make_date(substr(texto, 1, 4)::integer,
                      substr(texto, 6, 2)::integer,
                      substr(texto, 9, 2)::integer);
  exception when others then
    return false;
  end;
  return true;
end;
$$;

-- Nombres de los meses en español (MONTH_NAMES_ES_).
create or replace function public.meses_es()
returns text[]
language sql
immutable
as $$
  select array['enero','febrero','marzo','abril','mayo','junio',
               'julio','agosto','septiembre','octubre','noviembre','diciembre']::text[]
$$;

-- Etiqueta legible de un mes 'AAAA-MM' (antes monthLabel_): "Noviembre 2026".
create or replace function public.etiqueta_mes(month_key text)
returns text
language plpgsql
immutable
as $$
declare
  v_year integer := nullif(split_part(coalesce(month_key, ''), '-', 1), '')::integer;
  v_month integer := nullif(split_part(coalesce(month_key, ''), '-', 2), '')::integer;
  v_nombres text[];
  v_nombre text;
begin
  if v_year is null or v_month is null or v_month < 1 or v_month > 12 then
    return coalesce(month_key, '');
  end if;
  -- Postgres no permite indexar el resultado de una función (f()[i]): se
  -- guarda antes en una variable y se indexa la variable.
  v_nombres := public.meses_es();
  v_nombre := v_nombres[v_month];
  return upper(left(v_nombre, 1)) || substr(v_nombre, 2) || ' ' || v_year;
end;
$$;

-- Periodos de comparación (antes comparisonPeriods_): mes en curso, mes
-- anterior y año en curso, como etiquetas y como prefijos 'AAAA-MM'/'AAAA-'.
create or replace function public.periodos_comparacion()
returns jsonb
language plpgsql
stable
as $$
declare
  v_hoy date := public.hoy();
  v_year integer;
  v_month integer;
  v_prev_year integer;
  v_prev_month integer;
  v_nombres text[];
begin
  v_year := extract(year from v_hoy)::integer;
  v_month := extract(month from v_hoy)::integer;
  v_prev_year := case when v_month = 1 then v_year - 1 else v_year end;
  v_prev_month := case when v_month = 1 then 12 else v_month - 1 end;
  v_nombres := public.meses_es();

  return jsonb_build_object(
    'monthLabel', v_nombres[v_month] || ' ' || v_year,
    'previousMonthLabel', v_nombres[v_prev_month] || ' ' || v_prev_year,
    'yearLabel', 'año ' || v_year,
    'monthPrefix', to_char(v_hoy, 'YYYY-MM'),
    'previousMonthPrefix', to_char(make_date(v_prev_year, v_prev_month, 1), 'YYYY-MM'),
    'yearPrefix', v_year || '-'
  );
end;
$$;

-- Equivalente a assert_: si la condición no es cierta lanza el mensaje.
-- PostgREST devuelve ese texto en "message" y el cliente lo muestra igual
-- que antes mostraba error.message.
create or replace function public.exigir(condicion boolean, mensaje text)
returns void
language plpgsql
immutable
as $$
begin
  if condicion is not true then
    raise exception '%', mensaje;
  end if;
end;
$$;

-- Código del usuario activo. 0005 lo sustituye por la resolución real (código
-- de usuario en la cabecera x-codigo-usuario); mientras no exista sesión,
-- cualquier llamada a la API falla con este mensaje (igual que requireUser_).
create or replace function public.current_codigo()
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  raise exception 'No hay una sesión activa. Vuelve a iniciar sesión.';
end;
$$;

-- =====================================================================
-- Permisos: estas utilidades son de uso interno (las usan las RPC
-- SECURITY DEFINER). Se cierran a PUBLIC, anon y authenticated para que
-- PostgREST no las exponga en /rest/v1/rpc: Supabase concede EXECUTE a
-- anon/authenticated por omisión en toda función nueva del esquema public.
-- =====================================================================
revoke all on function public.zona_horaria() from public, anon, authenticated;
revoke all on function public.hoy() from public, anon, authenticated;
revoke all on function public.hora_actual() from public, anon, authenticated;
revoke all on function public.mod_(integer, integer) from public, anon, authenticated;
revoke all on function public.normalizar(text) from public, anon, authenticated;
revoke all on function public.clave_compacta(text) from public, anon, authenticated;
revoke all on function public.parte_numerica(text) from public, anon, authenticated;
revoke all on function public.es_hora(text) from public, anon, authenticated;
revoke all on function public.hora_a_minutos(text) from public, anon, authenticated;
revoke all on function public.minutos_a_hora(integer) from public, anon, authenticated;
revoke all on function public.redondear_hora(text, integer) from public, anon, authenticated;
revoke all on function public.hora_actual_redondeada(integer) from public, anon, authenticated;
revoke all on function public.minutos_entre(text, text) from public, anon, authenticated;
revoke all on function public.es_fecha_iso(text) from public, anon, authenticated;
revoke all on function public.meses_es() from public, anon, authenticated;
revoke all on function public.etiqueta_mes(text) from public, anon, authenticated;
revoke all on function public.periodos_comparacion() from public, anon, authenticated;
revoke all on function public.exigir(boolean, text) from public, anon, authenticated;
revoke all on function public.current_codigo() from public, anon, authenticated;


