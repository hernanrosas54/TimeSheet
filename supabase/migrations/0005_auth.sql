-- =====================================================================
-- Control de Tiempo · 0005 · Identificación, arranque y esquemas
-- =====================================================================
-- Sustituye a: Auth.gs (getIdentity_, claimIdentity_, forgetIdentity_,
-- requireUser_), apiBootstrap, apiIdentifyUser, apiForgetIdentity y
-- buildClientSchemas_.
--
-- Esquema de identificación elegido (Camino B, sin Supabase Auth):
--   * El navegador manda el código de usuario en la cabecera HTTP
--     "x-codigo-usuario" (2 letras) en cada llamada, usando la anon key.
--   * current_codigo() lo valida contra la tabla Usuarios: un código que no
--     exista no entra (mismo efecto que requireUser_).
--   * El navegador guarda el código en localStorage; api_identify_user lo
--     valida antes de guardarlo y api_forget_identity sólo devuelve un
--     arranque sin identidad.
--
-- Si más adelante se pasa a Supabase Auth (magic link/OTP) sólo hay que
-- reescribir current_codigo() para leer auth.jwt() ->> 'email' y buscarlo en
-- usuarios.email1/email2/email3: las demás funciones no cambian.
-- =====================================================================

-- Código del usuario autenticado. Reemplaza al stub de 0002.
create or replace function public.current_codigo()
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_code text := public.codigo_cabecera();
begin
  if not exists (select 1 from public.usuarios u) then
    raise exception 'No hay usuarios registrados. Agrega al menos un usuario en la tabla Usuarios.';
  end if;

  if v_code <> '' and exists (select 1 from public.usuarios u where u.codigo = v_code) then
    return v_code;
  end if;

  raise exception 'Usuario no autorizado. Debes pertenecer a la tabla de Usuarios para usar la aplicación.';
end;
$$;

revoke all on function public.current_codigo() from public, anon, authenticated;

-- Objeto "identity" que espera el cliente (App.renderIdentity). Igual que
-- getIdentity_ pero sin correo: en este esquema nunca hay email visible.
create or replace function public.identidad_json(p_codigo text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_code    text := upper(btrim(coalesce(p_codigo, '')));
  v_usuario public.usuarios%rowtype;
  v_total   integer;
  v_lista   jsonb;
begin
  select count(*)::integer into v_total from public.usuarios u;

  if v_total = 0 then
    return jsonb_build_object(
      'email', '', 'emailVisible', false, 'user', null,
      'source', '', 'reason', 'NO_USERS',
      'availableUsers', '[]'::jsonb, 'hasUsers', false);
  end if;

  if v_code <> '' then
    select * into v_usuario from public.usuarios u where u.codigo = v_code;
  end if;

  if v_usuario.id is not null then
    return jsonb_build_object(
      'email', '', 'emailVisible', false,
      'user', jsonb_build_object('codigo', v_usuario.codigo, 'nombre', v_usuario.nombre),
      'source', 'claim', 'reason', '',
      'availableUsers', '[]'::jsonb, 'hasUsers', true);
  end if;

  select coalesce(jsonb_agg(
           jsonb_build_object('codigo', u.codigo, 'nombre', u.nombre)
           order by public.normalizar(u.codigo), u.id), '[]'::jsonb)
    into v_lista
    from public.usuarios u;

  return jsonb_build_object(
    'email', '', 'emailVisible', false, 'user', null,
    'source', '', 'reason', 'IDENTIFY',
    'availableUsers', v_lista, 'hasUsers', true);
end;
$$;

revoke all on function public.identidad_json(text) from public, anon, authenticated;

-- ------------------------------------------------------ buildClientSchemas
-- Columna normal del esquema que consume ClientTables.html.
create or replace function public.columna_esquema(p_field text, p_label text, p_type text,
                                                   p_input text, p_options text,
                                                   p_required boolean, p_readonly boolean,
                                                   p_hint text)
returns jsonb
language sql
immutable
as $f$
  select jsonb_build_object(
    'field',          p_field,
    'label',          p_label,
    'type',           p_type,
    'input',          p_input,
    'options',        coalesce(p_options, ''),
    'required',       coalesce(p_required, false),
    'readOnlyOnEdit', coalesce(p_readonly, false),
    'computed',       false,
    'sortable',       false,
    'title',          p_label,
    'hint',           coalesce(p_hint, ''))
$f$;

-- Columna calculada (sólo lectura y ordenable).
create or replace function public.columna_calculada(p_field text, p_label text,
                                                     p_type text, p_title text)
returns jsonb
language sql
immutable
as $f$
  select jsonb_build_object(
    'field',          p_field,
    'label',          p_label,
    'type',           p_type,
    'input',          'none',
    'options',        '',
    'required',       false,
    'readOnlyOnEdit', true,
    'computed',       true,
    'sortable',       true,
    'title',          coalesce(p_title, ''),
    'hint',           '')
$f$;

revoke all on function public.columna_esquema(text, text, text, text, text, boolean, boolean, text) from public, anon, authenticated;
revoke all on function public.columna_calculada(text, text, text, text) from public, anon, authenticated;

-- Esquemas de las tablas, idénticos a los de buildClientSchemas_ (hasta el
-- orden de las columnas). Los títulos de las columnas calculadas dependen de
-- la fecha de hoy, igual que en la versión de Apps Script.
create or replace function public.build_client_schemas()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_p         jsonb := public.periodos_comparacion();
  v_clientes  jsonb;
  v_proyectos jsonb;
  v_tiempos   jsonb;
  v_usuarios  jsonb;
  v_tipos     jsonb;
begin
  v_clientes := jsonb_build_array(
    public.columna_esquema('numero', 'Número', 'text', 'text', '', true, true, ''),
    public.columna_esquema('nombre', 'Nombre', 'text', 'text', '', true, false, ''),
    public.columna_esquema('rif', 'RIF', 'text', 'text', '', false, false, ''),
    public.columna_esquema('razonSocial', 'Razón Social', 'text', 'text', '', false, false, ''),
    public.columna_esquema('direccionFiscal', 'Dirección Fiscal', 'text', 'textarea', '', false, false, ''),
    public.columna_esquema('ciudad', 'Ciudad', 'text', 'text', '', false, false, ''),
    public.columna_esquema('responsable', 'Responsable', 'text', 'text', '', false, false, ''),
    public.columna_esquema('telefonoResponsable', 'Teléfono Responsable', 'text', 'text', '', false, false, ''),
    public.columna_esquema('administracion', 'Administración', 'text', 'text', '', false, false, ''),
    public.columna_esquema('telefonoAdministrador', 'Teléfono Administrador', 'text', 'text', '', false, false, ''));

  v_proyectos := jsonb_build_array(
    public.columna_esquema('numero', 'Número', 'text', 'text', '', true, true, ''),
    public.columna_esquema('nombre', 'Nombre', 'text', 'text', '', true, false, ''),
    public.columna_esquema('numeroCliente', 'Número Cliente', 'text', 'select', 'clients', false, false, ''),
    public.columna_esquema('activo', 'Activo', 'boolean', 'checkbox', '', false, false, ''),
    public.columna_esquema('fechaCreacion', 'Fecha Creación', 'text', 'date', '', false, false, ''),
    public.columna_calculada('minutosMes', 'Horas Mes', 'number',
      'Horas dedicadas en ' || (v_p ->> 'monthLabel')),
    public.columna_calculada('minutosMesAnterior', 'Horas Mes Anterior', 'number',
      'Horas dedicadas en ' || (v_p ->> 'previousMonthLabel')),
    public.columna_calculada('minutosAnio', 'Horas Año', 'number',
      'Horas dedicadas en el ' || (v_p ->> 'yearLabel')));

  v_tiempos := jsonb_build_array(
    public.columna_esquema('codigoUsuario', 'Código Usuario', 'text', 'text', '', false, false, ''),
    public.columna_esquema('proyecto', 'Proyecto', 'text', 'text', '', false, false, ''),
    public.columna_esquema('tipoActividad', 'Tipo de Actividad', 'text', 'text', '', false, false, ''),
    public.columna_esquema('actividad', 'Actividad', 'text', 'text', '', false, false, ''),
    public.columna_esquema('observaciones', 'Observaciones', 'text', 'text', '', false, false, ''),
    public.columna_esquema('fecha', 'Fecha', 'text', 'text', '', false, false, ''),
    public.columna_esquema('horaInicio', 'Hora Inicio', 'text', 'text', '', false, false, ''),
    public.columna_esquema('horaFin', 'Hora Fin', 'text', 'text', '', false, false, ''),
    public.columna_esquema('minutos', 'Minutos', 'number', 'text', '', false, false, ''));

  v_usuarios := jsonb_build_array(
    public.columna_esquema('codigo', 'Código', 'text', 'text', '', true, true, '2 letras'),
    public.columna_esquema('email1', 'Email 1', 'text', 'email', '', true, false, ''),
    public.columna_esquema('email2', 'Email 2', 'text', 'email', '', false, false, ''),
    public.columna_esquema('email3', 'Email 3', 'text', 'email', '', false, false, ''),
    public.columna_esquema('nombre', 'Nombre Usuario', 'text', 'text', '', true, false, ''));

  v_tipos := jsonb_build_array(
    public.columna_esquema('tipo', 'Tipo de Actividad', 'text', 'text', '', true, false, ''));

  return jsonb_build_object(
    'Clientes', jsonb_build_object(
      'name', 'Clientes', 'key', 'numero', 'autoKey', true, 'labelField', 'nombre',
      'computedFields', '[]'::jsonb, 'columns', v_clientes),
    'Proyectos', jsonb_build_object(
      'name', 'Proyectos', 'key', 'numero', 'autoKey', true, 'labelField', 'nombre',
      'computedFields', jsonb_build_array('minutosMes', 'minutosMesAnterior', 'minutosAnio'),
      'columns', v_proyectos),
    'Tiempos', jsonb_build_object(
      'name', 'Tiempos', 'key', null::text, 'autoKey', false, 'labelField', '',
      'computedFields', '[]'::jsonb, 'columns', v_tiempos),
    'Usuarios', jsonb_build_object(
      'name', 'Usuarios', 'key', 'codigo', 'autoKey', false, 'labelField', 'nombre',
      'computedFields', '[]'::jsonb, 'columns', v_usuarios),
    'TiposActividad', jsonb_build_object(
      'name', 'TiposActividad', 'key', 'tipo', 'autoKey', false, 'labelField', 'tipo',
      'computedFields', '[]'::jsonb, 'columns', v_tipos));
end;
$$;

revoke all on function public.build_client_schemas() from public, anon, authenticated;

-- ------------------------------------------------------ arranque (bootstrap)
-- Código de usuario que viene en la cabecera HTTP, en mayúsculas y recortado
-- (vacío si la petición no trae cabecera o no es JSON válido).
create or replace function public.codigo_cabecera()
returns text
language plpgsql
stable
as $$
declare
  v_headers jsonb;
begin
  begin
    v_headers := nullif(current_setting('request.headers', true), '')::jsonb;
  exception when others then
    v_headers := null;
  end;
  return upper(btrim(coalesce(v_headers ->> 'x-codigo-usuario', '')));
end;
$$;

revoke all on function public.codigo_cabecera() from public, anon, authenticated;

-- Cuerpo de apiBootstrap: identidad, app, esquemas y, si hay usuario, los
-- catálogos y los valores por omisión (fecha de hoy y última hora de fin).
create or replace function public.bootstrap_json(p_codigo text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_identidad jsonb := public.identidad_json(p_codigo);
  v_usuario   jsonb := v_identidad -> 'user';
  v_hoy       text  := to_char(public.hoy(), 'YYYY-MM-DD');
  v_payload   jsonb;
begin
  v_payload := jsonb_build_object(
    'app', jsonb_build_object(
      'title', 'Control de Tiempo',
      'today', v_hoy,
      -- Igual que CONFIG.ROUND_MINUTES y CONFIG.TIME_ZONE; spreadsheetUrl va
      -- vacío para que el cliente oculte el enlace a la hoja de cálculo.
      'roundMinutes', 10,
      'timeZone', public.zona_horaria(),
      'spreadsheetUrl', ''),
    'identity', v_identidad,
    'schemas', public.build_client_schemas());

  if v_usuario is not null and jsonb_typeof(v_usuario) = 'object' then
    v_payload := v_payload || jsonb_build_object(
      'clients', public.catalogo_clientes(),
      'projects', public.catalogo_proyectos(),
      'activityTypes', public.catalogo_tipos(),
      'recurrentes', public.catalogo_recurrentes(),
      'users', public.catalogo_usuarios(),
      'defaults', jsonb_build_object(
        'fecha', v_hoy,
        'horaInicio', public.ultima_hora_fin(v_usuario ->> 'codigo')));
  end if;

  return v_payload;
end;
$$;

revoke all on function public.bootstrap_json(text) from public, anon, authenticated;

-- ------------------------------------------------------------- RPC públicas
-- Arranque de la aplicación. No exige identidad: devuelve el estado de la
-- identificación (igual que getIdentity_) para que el cliente muestre el
-- selector de usuario cuando haga falta.
create or replace function public.api_bootstrap()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  return public.bootstrap_json(public.codigo_cabecera());
end;
$$;

revoke all on function public.api_bootstrap() from public;
grant execute on function public.api_bootstrap() to anon, authenticated;

-- Identifica al visitante con su código de usuario (claimIdentity_). El
-- cliente guarda el código y lo manda en la cabecera x-codigo-usuario.
create or replace function public.api_identify_user(codigo text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_code text := upper(btrim(coalesce(codigo, '')));
begin
  perform public.exigir(v_code <> '', 'Selecciona un usuario.');
  perform public.exigir(
    exists (select 1 from public.usuarios u where u.codigo = v_code),
    'El código de usuario "' || v_code || '" no existe en la tabla Usuarios.');
  return public.bootstrap_json(v_code);
end;
$$;

revoke all on function public.api_identify_user(text) from public;
grant execute on function public.api_identify_user(text) to anon, authenticated;

-- Olvida la identificación (forgetIdentity_). En este esquema el vínculo vive
-- en el localStorage del navegador: aquí sólo se responde un arranque sin
-- usuario, con la lista de usuarios disponibles.
create or replace function public.api_forget_identity()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  return public.bootstrap_json(null);
end;
$$;

revoke all on function public.api_forget_identity() from public;
grant execute on function public.api_forget_identity() to anon, authenticated;



