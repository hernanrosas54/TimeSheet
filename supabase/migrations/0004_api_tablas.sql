-- =====================================================================
-- Control de Tiempo · 0004 · Catálogos, tablas y detalle de proyecto
-- =====================================================================
-- Sustituye a: getClients_, getProjects_, getActivityTypes_,
-- getRecurringEntries_, getLastEndTime_, apiListTable, apiSaveTableRow,
-- apiDeleteTableRow y apiProjectDetail.
--
-- apiBootstrap, apiIdentifyUser y apiForgetIdentity viven en 0005 porque
-- dependen del esquema de autenticación.
-- =====================================================================

-- Número contenido en un texto, o NULL si no es convertible (equivale a
-- Number(texto.replace(/[^\d.-]/g,'')) con el NaN descartado). Se usa para
-- ordenar 2 < 10 < 100 (naturalCompare_) y para la clave automática.
create or replace function public.a_numero(texto text)
returns numeric
language plpgsql
immutable
as $$
begin
  return nullif(regexp_replace(coalesce(texto, ''), '[^0-9.-]', '', 'g'), '')::numeric;
exception when others then
  return null;
end;
$$;

-- ------------------------------------------------------------- Catálogos

-- Clientes (antes getClients_): numero, nombre, rif y ciudad.
create or replace function public.catalogo_clientes()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(jsonb_agg(
           jsonb_build_object('numero', c.numero, 'nombre', c.nombre,
                              'rif', c.rif, 'ciudad', c.ciudad)
           order by public.a_numero(c.numero) nulls last, public.normalizar(c.numero), c.id),
         '[]'::jsonb)
    from public.clientes c
   where btrim(c.numero) <> ''
$$;

-- Proyectos (antes getProjects_): incluye el nombre del cliente y expone
-- numeroCliente '0' cuando el proyecto no tiene cliente.
create or replace function public.catalogo_proyectos()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'numero',        p.numero,
             'nombre',        p.nombre,
             'numeroCliente', coalesce(p.numero_cliente, '0'),
             'cliente',       case when coalesce(p.numero_cliente, '0') = '0'
                                   then '' else coalesce(c.nombre, '') end,
             'activo',        p.activo,
             'fechaCreacion', coalesce(to_char(p.fecha_creacion, 'YYYY-MM-DD'), ''))
           order by public.a_numero(p.numero) nulls last, public.normalizar(p.numero), p.id),
         '[]'::jsonb)
    from public.proyectos p
    left join public.clientes c on c.numero = p.numero_cliente
   where btrim(p.numero) <> ''
$$;

-- Tipos de actividad (antes getActivityTypes_): lista de textos.
create or replace function public.catalogo_tipos()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(jsonb_agg(t.tipo order by t.id), '[]'::jsonb)
    from public.tipos_actividad t
   where btrim(t.tipo) <> ''
$$;

-- Actividades recurrentes (antes getRecurringEntries_).
create or replace function public.catalogo_recurrentes()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'nombre',         r.nombre,
             'proyecto',       r.proyecto,
             'proyectoNombre', coalesce(p.nombre, ''),
             'tipoActividad',  r.tipo_actividad,
             'actividad',      r.actividad)
           order by public.a_numero(r.nombre) nulls last, public.normalizar(r.nombre), r.id),
         '[]'::jsonb)
    from public.recurrentes r
    left join public.proyectos p on public.normalizar(p.numero) = public.normalizar(r.proyecto)
   where btrim(r.nombre) <> ''
$$;

-- Usuarios para desplegables (antes listUsers_): solo codigo y nombre.
create or replace function public.catalogo_usuarios()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(jsonb_agg(
           jsonb_build_object('codigo', u.codigo, 'nombre', u.nombre)
           order by public.normalizar(u.codigo), u.id),
         '[]'::jsonb)
    from public.usuarios u
$$;

-- Última hora de finalización del usuario (antes getLastEndTime_); si no
-- tiene registros, la hora actual redondeada.
create or replace function public.ultima_hora_fin(codigo text)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
           (select t.hora_fin
              from public.tiempos t
             where t.codigo_usuario = upper(coalesce(codigo, ''))
               and public.es_hora(t.hora_fin)
             order by t.fecha desc, t.hora_fin desc, t.id desc
             limit 1),
           public.hora_actual_redondeada())
$$;

-- Clave siguiente para las tablas con clave automática (Clientes y
-- Proyectos): mayor número existente + 1, como texto.
create or replace function public.siguiente_clave(tabla text)
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_max numeric;
begin
  if tabla = 'Clientes' then
    select coalesce(max(public.a_numero(c.numero)), 0) into v_max from public.clientes c;
  elsif tabla = 'Proyectos' then
    select coalesce(max(public.a_numero(p.numero)), 0) into v_max from public.proyectos p;
  else
    raise exception 'La tabla "%" no usa clave automática.', tabla;
  end if;
  return (v_max + 1)::text;
end;
$$;

revoke all on function public.siguiente_clave(text) from public, anon, authenticated;
revoke all on function public.catalogo_clientes() from public, anon, authenticated;
revoke all on function public.catalogo_proyectos() from public, anon, authenticated;
revoke all on function public.catalogo_tipos() from public, anon, authenticated;
revoke all on function public.catalogo_recurrentes() from public, anon, authenticated;
revoke all on function public.catalogo_usuarios() from public, anon, authenticated;
revoke all on function public.ultima_hora_fin(text) from public, anon, authenticated;

-- ----------------------------------------------------------- apiListTable
-- Filas de una tabla lista para la pestaña "Tablas". No devuelve "schema":
-- el cliente guarda Core.state.schemas con lo que manda apiBootstrap
-- (ClientApp.html:17) y sólo lo pisa si la respuesta trae "schema"
-- (ClientTables.html:55). Los esquemas los genera build_client_schemas()
-- en 0005.
create or replace function public.api_list_table(tabla text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_tabla    text := btrim(coalesce(tabla, ''));
  v_filas    jsonb;
  v_clientes jsonb := '[]'::jsonb;
  v_periodos jsonb;
  v_mes      text;
  v_mes_ant  text;
  v_anio     text;
begin
  perform public.current_codigo();

  perform public.exigir(
    v_tabla in ('Clientes', 'Proyectos', 'Usuarios', 'TiposActividad', 'Tiempos'),
    'Tabla desconocida: ' || v_tabla);

  if v_tabla = 'Clientes' then
    select coalesce(jsonb_agg(
             jsonb_build_object(
               '_row', c.id, 'numero', c.numero, 'nombre', c.nombre, 'rif', c.rif,
               'razonSocial', c.razon_social, 'direccionFiscal', c.direccion_fiscal,
               'ciudad', c.ciudad, 'responsable', c.responsable,
               'telefonoResponsable', c.telefono_responsable,
               'administracion', c.administracion,
               'telefonoAdministrador', c.telefono_administrador)
             order by public.a_numero(c.numero) nulls last,
                      public.normalizar(c.numero), c.id),
           '[]'::jsonb)
      into v_filas
      from public.clientes c;

  elsif v_tabla = 'Proyectos' then
    v_clientes := public.catalogo_clientes();
    v_periodos := public.periodos_comparacion();
    v_mes      := v_periodos ->> 'monthPrefix';
    v_mes_ant  := v_periodos ->> 'previousMonthPrefix';
    v_anio     := left(v_periodos ->> 'yearPrefix', 4);

    with resumen as (
      select t.proyecto as numero,
             sum(case when to_char(t.fecha, 'YYYY-MM') = v_mes     then t.minutos else 0 end) as mes,
             sum(case when to_char(t.fecha, 'YYYY-MM') = v_mes_ant then t.minutos else 0 end) as mes_anterior,
             sum(case when to_char(t.fecha, 'YYYY')    = v_anio    then t.minutos else 0 end) as anio
        from public.tiempos t
       group by t.proyecto
    )
    select coalesce(jsonb_agg(
             jsonb_build_object(
               '_row', p.id, 'numero', p.numero, 'nombre', p.nombre,
               'numeroCliente', coalesce(p.numero_cliente, '0'),
               'clienteNombre', case when coalesce(p.numero_cliente, '0') = '0'
                                     then '' else coalesce(c.nombre, '') end,
               'activo', p.activo,
               'fechaCreacion', coalesce(to_char(p.fecha_creacion, 'YYYY-MM-DD'), ''),
               'minutosMes', coalesce(r.mes, 0),
               'minutosMesAnterior', coalesce(r.mes_anterior, 0),
               'minutosAnio', coalesce(r.anio, 0))
             order by public.a_numero(p.numero) nulls last,
                      public.normalizar(p.numero), p.id),
           '[]'::jsonb)
      into v_filas
      from public.proyectos p
      left join public.clientes c on c.numero = p.numero_cliente
      left join resumen r on r.numero = p.numero;

  elsif v_tabla = 'Usuarios' then
    select coalesce(jsonb_agg(
             jsonb_build_object(
               '_row', u.id, 'codigo', u.codigo, 'email1', u.email1,
               'email2', u.email2, 'email3', u.email3, 'nombre', u.nombre)
             order by public.normalizar(u.codigo), u.id),
           '[]'::jsonb)
      into v_filas
      from public.usuarios u;

  elsif v_tabla = 'TiposActividad' then
    select coalesce(jsonb_agg(
             jsonb_build_object('_row', t.id, 'tipo', t.tipo)
             order by public.normalizar(t.tipo), t.id),
           '[]'::jsonb)
      into v_filas
      from public.tipos_actividad t;

  else  -- Tiempos
    select coalesce(jsonb_agg(s.objeto order by s.fecha desc, s.hora_inicio desc, s.id desc), '[]'::jsonb)
      into v_filas
      from (select d.id, d.fecha, d.hora_inicio, public.registro_json(d) as objeto
              from public.tiempos_detalle d
             order by d.fecha desc, d.hora_inicio desc, d.id desc
             limit 300) s;
  end if;

  return jsonb_build_object('table', v_tabla, 'rows', v_filas, 'clients', v_clientes);
end;
$$;

revoke all on function public.api_list_table(text) from public;
grant execute on function public.api_list_table(text) to anon, authenticated;

-- -------------------------------------------------------- apiProjectDetail
-- Drill down de un proyecto: totales del mes, del mes anterior y del año;
-- registros agrupados por mes (mes actual primero, dentro del mes del día 1
-- en adelante) y paginados de 100 en 100.
create or replace function public.api_project_detail(numero text, page integer default 1)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_target      text := btrim(coalesce(numero, ''));
  v_proyecto    public.proyectos%rowtype;
  v_cliente     text := '';
  v_periodos    jsonb;
  v_mes         text;
  v_mes_ant     text;
  v_anio        text;
  v_min_mes     integer;
  v_min_ant     integer;
  v_min_anio    integer;
  v_total       integer;
  v_count       integer;
  v_fecha_min   text;
  v_fecha_max   text;
  v_tam_pagina  integer := 100;
  v_paginas     integer;
  v_pagina      integer;
  v_meses       jsonb;
begin
  perform public.current_codigo();
  perform public.exigir(v_target <> '', 'Proyecto inválido.');

  select * into v_proyecto from public.proyectos p where p.numero = v_target;
  if not found then
    raise exception 'El proyecto "%" no existe o fue eliminado.', v_target;
  end if;

  select coalesce(c.nombre, '') into v_cliente
    from public.clientes c
   where c.numero = v_proyecto.numero_cliente;
  v_cliente := coalesce(v_cliente, '');

  v_periodos := public.periodos_comparacion();
  v_mes     := v_periodos ->> 'monthPrefix';
  v_mes_ant := v_periodos ->> 'previousMonthPrefix';
  v_anio    := left(v_periodos ->> 'yearPrefix', 4);

  select coalesce(sum(case when to_char(t.fecha, 'YYYY-MM') = v_mes     then t.minutos else 0 end), 0)::integer,
         coalesce(sum(case when to_char(t.fecha, 'YYYY-MM') = v_mes_ant then t.minutos else 0 end), 0)::integer,
         coalesce(sum(case when to_char(t.fecha, 'YYYY')    = v_anio    then t.minutos else 0 end), 0)::integer,
         coalesce(sum(t.minutos), 0)::integer,
         count(*)::integer,
         min(to_char(t.fecha, 'YYYY-MM-DD')),
         max(to_char(t.fecha, 'YYYY-MM-DD'))
    into v_min_mes, v_min_ant, v_min_anio, v_total, v_count, v_fecha_min, v_fecha_max
    from public.tiempos t
   where t.proyecto = v_target;

  v_paginas := greatest(1, ceil(v_count::numeric / v_tam_pagina)::integer);
  v_pagina  := least(greatest(coalesce(page, 1), 1), v_paginas);

  with ordenado as (
    select d as registro,
           to_char(d.fecha, 'YYYY-MM') as mes,
           row_number() over (order by to_char(d.fecha, 'YYYY-MM') desc,
                                       d.fecha asc, d.hora_inicio asc, d.id asc) as rn
      from public.tiempos_detalle d
     where d.proyecto = v_target
  ),
  pagina as (
    select o.registro, o.mes, o.rn
      from ordenado o
     where o.rn > (v_pagina - 1) * v_tam_pagina
       and o.rn <= v_pagina * v_tam_pagina
  ),
  totales_mes as (
    select to_char(t.fecha, 'YYYY-MM') as mes,
           count(*)::integer as cantidad,
           coalesce(sum(t.minutos), 0)::integer as minutos
      from public.tiempos t
     where t.proyecto = v_target
     group by 1
  ),
  agrupado as (
    select p.mes,
           jsonb_agg(public.registro_json(p.registro) order by p.rn) as entradas,
           count(*)::integer as cantidad,
           coalesce(sum((p.registro).minutos), 0)::integer as minutos,
           min(p.rn) as primer_rn
      from pagina p
     group by p.mes
  )
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'monthKey',      g.mes,
             'label',         public.etiqueta_mes(g.mes),
             'entries',       g.entradas,
             'count',         g.cantidad,
             'totalMinutos',  g.minutos,
             'monthCount',    coalesce(tm.cantidad, 0),
             'monthMinutos',  coalesce(tm.minutos, 0))
           order by g.primer_rn), '[]'::jsonb)
    into v_meses
    from agrupado g
    left join totales_mes tm on tm.mes = g.mes;

  return jsonb_build_object(
    'proyecto', jsonb_build_object(
      'numero',        v_proyecto.numero,
      'nombre',        v_proyecto.nombre,
      'cliente',       coalesce(v_cliente, ''),
      'activo',        v_proyecto.activo,
      'fechaCreacion', coalesce(to_char(v_proyecto.fecha_creacion, 'YYYY-MM-DD'), '')),
    'periods', jsonb_build_object(
      'monthLabel',         v_periodos ->> 'monthLabel',
      'previousMonthLabel', v_periodos ->> 'previousMonthLabel',
      'yearLabel',          v_periodos ->> 'yearLabel'),
    'totals', jsonb_build_object(
      'minutosMes',         v_min_mes,
      'minutosMesAnterior', v_min_ant,
      'minutosAnio',        v_min_anio,
      'totalMinutos',       v_total,
      'count',              v_count),
    'rango', jsonb_build_object(
      'desde', coalesce(v_fecha_min, ''),
      'hasta', coalesce(v_fecha_max, '')),
    'page',      v_pagina,
    'pageSize',  v_tam_pagina,
    'pageCount', v_paginas,
    'months',    v_meses
  );
end;
$$;

revoke all on function public.api_project_detail(text, integer) from public;
grant execute on function public.api_project_detail(text, integer) to anon, authenticated;

-- -------------------------------------------------------- apiSaveTableRow
-- Un helper por tabla con las mismas reglas de sanitizeTableRow_ y
-- validateSpecificRow_. Igual que updateRow_ en la hoja, al editar sólo se
-- tocan los campos presentes en el payload: el resto conserva su valor.

-- Valor de un campo de texto: el del payload (recortado) si viene, si no el
-- valor actual de la fila.
create or replace function public.campo_texto(p_data jsonb, p_actual text, p_campo text)
returns text
language sql
immutable
as $$
  select case when p_data ? p_campo then btrim(coalesce(p_data ->> p_campo, ''))
              else coalesce(p_actual, '') end
$$;

-- Igual que el anterior pero para correos: valida el formato y devuelve el
-- texto en minúsculas (sanitizeTableRow_ / EMAIL_REGEX).
create or replace function public.campo_email(p_data jsonb, p_actual text, p_campo text)
returns text
language plpgsql
immutable
as $$
declare
  v_txt text := public.campo_texto(p_data, p_actual, p_campo);
begin
  perform public.exigir(v_txt = '' or v_txt ~* '^[^\s@]+@[^\s@]+\.[^\s@]+$',
    'El correo "' || v_txt || '" no es válido.');
  return lower(v_txt);
end;
$$;

revoke all on function public.campo_texto(jsonb, text, text) from public, anon, authenticated;
revoke all on function public.campo_email(jsonb, text, text) from public, anon, authenticated;

-- ------------------------------------------------ apiSaveTableRow (RPC)
create or replace function public.api_save_table_row(p_tabla text, p_fila jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tabla text := btrim(coalesce(p_tabla, ''));
  v_row   bigint;
begin
  perform public.current_codigo();
  perform public.exigir(
    v_tabla in ('Clientes', 'Proyectos', 'Usuarios', 'TiposActividad'),
    'La tabla "' || v_tabla || '" no se puede modificar desde la aplicación.');
  perform public.exigir(p_fila is not null and jsonb_typeof(p_fila) = 'object',
    'Datos inválidos.');

  -- Igual que apiSaveTableRow: _row 0/1 (o ausente) significa fila nueva.
  v_row := trunc(coalesce(public.a_numero(p_fila ->> '_row'), 0))::bigint;

  if v_tabla = 'Clientes' then
    return public.guardar_cliente(p_fila, v_row);
  elsif v_tabla = 'Proyectos' then
    return public.guardar_proyecto(p_fila, v_row);
  elsif v_tabla = 'Usuarios' then
    return public.guardar_usuario(p_fila, v_row);
  end if;
  return public.guardar_tipo(p_fila, v_row);
end;
$$;

revoke all on function public.api_save_table_row(text, jsonb) from public;
grant execute on function public.api_save_table_row(text, jsonb) to anon, authenticated;

-- ---------------------------------------------- apiDeleteTableRow (RPC)
-- Borra un registro de un catálogo manteniendo las comprobaciones que hacía
-- la versión de Apps Script: no se puede borrar algo que esté en uso.
create or replace function public.api_delete_table_row(p_tabla text, p_clave text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tabla text := btrim(coalesce(p_tabla, ''));
  v_clave text := btrim(coalesce(p_clave, ''));
  v_id    bigint;
  v_ref   text;
begin
  perform public.current_codigo();
  perform public.exigir(
    v_tabla in ('Clientes', 'Proyectos', 'Usuarios', 'TiposActividad'),
    'La tabla "' || v_tabla || '" no se puede modificar desde la aplicación.');
  perform public.exigir(v_clave <> '', 'Indica el registro a eliminar.');

  if v_tabla = 'Clientes' then
    select c.id into v_id
      from public.clientes c
     where public.normalizar(c.numero) = public.normalizar(v_clave)
     limit 1;
    perform public.exigir(v_id is not null,
      'No se encontró el registro con clave "' || v_clave || '".');
    select p.numero into v_ref
      from public.proyectos p
      join public.clientes c on c.numero = p.numero_cliente
     where c.id = v_id
     limit 1;
    if v_ref is not null then
      raise exception 'No se puede eliminar el cliente: está asociado al proyecto %.', v_ref;
    end if;
    delete from public.clientes where id = v_id;

  elsif v_tabla = 'Proyectos' then
    select p.id, p.numero into v_id, v_ref
      from public.proyectos p
     where public.normalizar(p.numero) = public.normalizar(v_clave)
     limit 1;
    perform public.exigir(v_id is not null,
      'No se encontró el registro con clave "' || v_clave || '".');
    if exists (select 1 from public.tiempos t where t.proyecto = v_ref) then
      raise exception 'No se puede eliminar el proyecto: tiene tiempos registrados. Márcalo como inactivo.';
    end if;
    delete from public.proyectos where id = v_id;

  elsif v_tabla = 'Usuarios' then
    select u.id, u.codigo into v_id, v_ref
      from public.usuarios u
     where public.normalizar(u.codigo) = public.normalizar(v_clave)
     limit 1;
    perform public.exigir(v_id is not null,
      'No se encontró el registro con clave "' || v_clave || '".');
    if exists (select 1 from public.tiempos t where t.codigo_usuario = v_ref) then
      raise exception 'No se puede eliminar el usuario: tiene tiempos registrados.';
    end if;
    delete from public.usuarios where id = v_id;

  else
    select t.id, t.tipo into v_id, v_ref
      from public.tipos_actividad t
     where public.normalizar(t.tipo) = public.normalizar(v_clave)
     limit 1;
    perform public.exigir(v_id is not null,
      'No se encontró el registro con clave "' || v_clave || '".');
    if exists (select 1 from public.tiempos t where t.tipo_actividad = v_ref) then
      raise exception 'No se puede eliminar el tipo de actividad: tiene tiempos registrados.';
    end if;
    delete from public.tipos_actividad where id = v_id;
  end if;

  return jsonb_build_object('deleted', true, 'row', v_id);
end;
$$;

revoke all on function public.api_delete_table_row(text, text) from public;
grant execute on function public.api_delete_table_row(text, text) to anon, authenticated;



-- ------------------------------------------------------------ Clientes
create or replace function public.guardar_cliente(p_data jsonb, p_row bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_crear  boolean := p_row < 2;
  v_actual public.clientes%rowtype;
  v_numero text;
  v_nombre text;
  v_rif    text;
  v_razon  text;
  v_dir    text;
  v_ciudad text;
  v_resp   text;
  v_tel_r  text;
  v_admin  text;
  v_tel_a  text;
  v_id     bigint;
  v_dup    bigint;
begin
  if not v_crear then
    select * into v_actual from public.clientes where id = p_row;
    if not found then
      raise exception 'El registro que intentas editar ya no existe. Recarga la lista.';
    end if;
  end if;

  v_numero := public.campo_texto(p_data, v_actual.numero, 'numero');
  if v_crear and v_numero = '' then
    v_numero := public.siguiente_clave('Clientes');
  end if;
  perform public.exigir(v_numero <> '', 'El campo "Número" es obligatorio.');

  v_nombre := public.campo_texto(p_data, v_actual.nombre, 'nombre');
  perform public.exigir(v_nombre <> '',
    case when v_crear then 'El campo "Nombre" es obligatorio.'
         else 'El campo "Nombre" no puede quedar vacío.' end);

  v_rif    := public.campo_texto(p_data, v_actual.rif, 'rif');
  v_razon  := public.campo_texto(p_data, v_actual.razon_social, 'razonSocial');
  v_dir    := public.campo_texto(p_data, v_actual.direccion_fiscal, 'direccionFiscal');
  v_ciudad := public.campo_texto(p_data, v_actual.ciudad, 'ciudad');
  v_resp   := public.campo_texto(p_data, v_actual.responsable, 'responsable');
  v_tel_r  := public.campo_texto(p_data, v_actual.telefono_responsable, 'telefonoResponsable');
  v_admin  := public.campo_texto(p_data, v_actual.administracion, 'administracion');
  v_tel_a  := public.campo_texto(p_data, v_actual.telefono_administrador, 'telefonoAdministrador');

  select d.id into v_dup
    from public.clientes d
   where public.normalizar(d.numero) = public.normalizar(v_numero)
     and d.id <> coalesce(v_actual.id, 0)
   limit 1;
  perform public.exigir(v_dup is null,
    'Ya existe ' || case when v_crear then 'un registro' else 'otro registro' end ||
    ' con Número = ' || v_numero || '.');

  if v_crear then
    insert into public.clientes (numero, nombre, rif, razon_social, direccion_fiscal,
                                 ciudad, responsable, telefono_responsable,
                                 administracion, telefono_administrador)
    values (v_numero, v_nombre, v_rif, v_razon, v_dir,
            v_ciudad, v_resp, v_tel_r, v_admin, v_tel_a)
    returning id into v_id;
  else
    update public.clientes
       set numero = v_numero, nombre = v_nombre, rif = v_rif,
           razon_social = v_razon, direccion_fiscal = v_dir, ciudad = v_ciudad,
           responsable = v_resp, telefono_responsable = v_tel_r,
           administracion = v_admin, telefono_administrador = v_tel_a
     where id = p_row;
    v_id := p_row;
  end if;

  return jsonb_build_object(
    'row', v_id,
    'created', v_crear,
    'saved', (select jsonb_build_object(
                '_row', c.id, 'numero', c.numero, 'nombre', c.nombre, 'rif', c.rif,
                'razonSocial', c.razon_social, 'direccionFiscal', c.direccion_fiscal,
                'ciudad', c.ciudad, 'responsable', c.responsable,
                'telefonoResponsable', c.telefono_responsable,
                'administracion', c.administracion,
                'telefonoAdministrador', c.telefono_administrador)
              from public.clientes c where c.id = v_id)
  );
end;
$$;

revoke all on function public.guardar_cliente(jsonb, bigint) from public, anon, authenticated;

-- ----------------------------------------------------------- Proyectos
create or replace function public.guardar_proyecto(p_data jsonb, p_row bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_crear    boolean := p_row < 2;
  v_actual   public.proyectos%rowtype;
  v_numero   text;
  v_nombre   text;
  v_cli_txt  text;
  v_cli_num  text;
  v_cliente  text;
  v_activo   boolean;
  v_fecha    text;
  v_id       bigint;
  v_dup      bigint;
begin
  if not v_crear then
    select * into v_actual from public.proyectos where id = p_row;
    if not found then
      raise exception 'El registro que intentas editar ya no existe. Recarga la lista.';
    end if;
  end if;

  v_numero := public.campo_texto(p_data, v_actual.numero, 'numero');
  if v_crear and v_numero = '' then
    v_numero := public.siguiente_clave('Proyectos');
  end if;
  perform public.exigir(v_numero <> '', 'El campo "Número" es obligatorio.');

  v_nombre := public.campo_texto(p_data, v_actual.nombre, 'nombre');
  perform public.exigir(v_nombre <> '',
    case when v_crear then 'El campo "Nombre" es obligatorio.'
         else 'El campo "Nombre" no puede quedar vacío.' end);

  -- numeroCliente: vacío o '0' = sin cliente; si trae valor debe existir en
  -- Clientes. Se guarda el número canónico del cliente para que la clave
  -- foránea no falle por mayúsculas o espacios.
  v_cli_txt := public.campo_texto(p_data, v_actual.numero_cliente, 'numeroCliente');
  if v_cli_txt = '' then
    v_cli_txt := '0';
  end if;
  v_cli_num := null;
  if v_cli_txt <> '0' then
    select c.numero into v_cli_num
      from public.clientes c
     where public.normalizar(c.numero) = public.normalizar(v_cli_txt)
     limit 1;
    perform public.exigir(v_cli_num is not null,
      'El cliente ' || v_cli_txt || ' no existe en la tabla de Clientes.');
  end if;

  if p_data ? 'activo' then
    v_activo := case when jsonb_typeof(p_data -> 'activo') = 'boolean'
                     then (p_data ->> 'activo')::boolean
                     else public.normalizar(p_data ->> 'activo') = 'true' end;
  elsif v_crear then
    v_activo := false;
  else
    v_activo := v_actual.activo;
  end if;

  v_fecha := public.campo_texto(p_data, to_char(v_actual.fecha_creacion, 'YYYY-MM-DD'), 'fechaCreacion');
  perform public.exigir(v_fecha = '' or public.es_fecha_iso(v_fecha),
    'La fecha "' || v_fecha || '" no es válida (formato AAAA-MM-DD).');
  if v_crear and v_fecha = '' then
    v_fecha := to_char(public.hoy(), 'YYYY-MM-DD');
  end if;

  select d.id into v_dup
    from public.proyectos d
   where public.normalizar(d.numero) = public.normalizar(v_numero)
     and d.id <> coalesce(v_actual.id, 0)
   limit 1;
  perform public.exigir(v_dup is null,
    'Ya existe ' || case when v_crear then 'un registro' else 'otro registro' end ||
    ' con Número = ' || v_numero || '.');

  if v_crear then
    insert into public.proyectos (numero, nombre, numero_cliente, activo, fecha_creacion)
    values (v_numero, v_nombre, v_cli_num, v_activo,
            nullif(v_fecha, '')::date)
    returning id into v_id;
  else
    update public.proyectos
       set numero = v_numero, nombre = v_nombre, numero_cliente = v_cli_num,
           activo = v_activo, fecha_creacion = nullif(v_fecha, '')::date
     where id = p_row;
    v_id := p_row;
  end if;

  select coalesce(c.nombre, '') into v_cliente
    from public.proyectos p
    left join public.clientes c on c.numero = p.numero_cliente
   where p.id = v_id;
  v_cliente := coalesce(v_cliente, '');

  return jsonb_build_object(
    'row', v_id,
    'created', v_crear,
    'saved', (select jsonb_build_object(
                '_row', p.id, 'numero', p.numero, 'nombre', p.nombre,
                'numeroCliente', coalesce(p.numero_cliente, '0'),
                'clienteNombre', v_cliente,
                'activo', p.activo,
                'fechaCreacion', coalesce(to_char(p.fecha_creacion, 'YYYY-MM-DD'), ''))
              from public.proyectos p where p.id = v_id)
  );
end;
$$;

revoke all on function public.guardar_proyecto(jsonb, bigint) from public, anon, authenticated;

-- ------------------------------------------------------------ Usuarios
create or replace function public.guardar_usuario(p_data jsonb, p_row bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_crear  boolean := p_row < 2;
  v_actual public.usuarios%rowtype;
  v_codigo text;
  v_email1 text;
  v_email2 text;
  v_email3 text;
  v_nombre text;
  v_id     bigint;
  v_dup    bigint;
  v_otro   text;
  v_choque text;
begin
  if not v_crear then
    select * into v_actual from public.usuarios where id = p_row;
    if not found then
      raise exception 'El registro que intentas editar ya no existe. Recarga la lista.';
    end if;
  end if;

  v_codigo := upper(public.campo_texto(p_data, v_actual.codigo, 'codigo'));
  if not v_crear and v_codigo = '' then
    v_codigo := v_actual.codigo;   -- la clave no se edita: se recupera
  end if;
  perform public.exigir(v_codigo <> '', 'El campo "Código" es obligatorio.');
  perform public.exigir(v_codigo ~ '^[A-Z]{2}$',
    'El código de usuario debe tener exactamente 2 letras (por ejemplo: JP).');

  v_email1 := public.campo_email(p_data, v_actual.email1, 'email1');
  v_email2 := public.campo_email(p_data, v_actual.email2, 'email2');
  v_email3 := public.campo_email(p_data, v_actual.email3, 'email3');

  v_nombre := public.campo_texto(p_data, v_actual.nombre, 'nombre');
  perform public.exigir(v_nombre <> '',
    case when v_crear then 'El campo "Nombre Usuario" es obligatorio.'
         else 'El campo "Nombre Usuario" no puede quedar vacío.' end);
  perform public.exigir(v_email1 <> '',
    case when v_crear then 'El campo "Email 1" es obligatorio.'
         else 'El campo "Email 1" no puede quedar vacío.' end);

  perform public.exigir(v_email1 <> '' or v_email2 <> '' or v_email3 <> '',
    'Registra al menos un correo para el usuario.');

  select d.id into v_dup
    from public.usuarios d
   where public.normalizar(d.codigo) = public.normalizar(v_codigo)
     and d.id <> coalesce(v_actual.id, 0)
   limit 1;
  perform public.exigir(v_dup is null,
    'Ya existe ' || case when v_crear then 'un registro' else 'otro registro' end ||
    ' con Código = ' || v_codigo || '.');

  -- Un correo sólo puede pertenecer a un usuario (índices únicos de 0001).
  -- Los correos vacíos no cuentan: email2/email3 son '' por omisión y si se
  -- compararan, el '' de un usuario chocaría con el '' de cualquier otro.
  select u.codigo,
         case when lower(u.email1) in (nullif(v_email1, ''), nullif(v_email2, ''), nullif(v_email3, '')) then u.email1
              when lower(u.email2) in (nullif(v_email1, ''), nullif(v_email2, ''), nullif(v_email3, '')) then u.email2
              else u.email3 end
    into v_otro, v_choque
    from public.usuarios u
   where u.id <> coalesce(v_actual.id, 0)
     and (   lower(u.email1) in (nullif(v_email1, ''), nullif(v_email2, ''), nullif(v_email3, ''))
          or lower(u.email2) in (nullif(v_email1, ''), nullif(v_email2, ''), nullif(v_email3, ''))
          or lower(u.email3) in (nullif(v_email1, ''), nullif(v_email2, ''), nullif(v_email3, '')))
   limit 1;
  perform public.exigir(v_otro is null,
    'El correo "' || coalesce(v_choque, '') || '" ya está registrado para el usuario ' ||
    coalesce(v_otro, '') || '.');

  if v_crear then
    insert into public.usuarios (codigo, email1, email2, email3, nombre)
    values (v_codigo, v_email1, v_email2, v_email3, v_nombre)
    returning id into v_id;
  else
    update public.usuarios
       set codigo = v_codigo, email1 = v_email1, email2 = v_email2,
           email3 = v_email3, nombre = v_nombre
     where id = p_row;
    v_id := p_row;
  end if;

  return jsonb_build_object(
    'row', v_id,
    'created', v_crear,
    'saved', (select jsonb_build_object(
                '_row', u.id, 'codigo', u.codigo, 'email1', u.email1,
                'email2', u.email2, 'email3', u.email3, 'nombre', u.nombre)
              from public.usuarios u where u.id = v_id)
  );
end;
$$;

revoke all on function public.guardar_usuario(jsonb, bigint) from public, anon, authenticated;

-- ------------------------------------------------------- TiposActividad
create or replace function public.guardar_tipo(p_data jsonb, p_row bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_crear  boolean := p_row < 2;
  v_actual public.tipos_actividad%rowtype;
  v_tipo   text;
  v_id     bigint;
  v_dup    bigint;
begin
  if not v_crear then
    select * into v_actual from public.tipos_actividad where id = p_row;
    if not found then
      raise exception 'El registro que intentas editar ya no existe. Recarga la lista.';
    end if;
  end if;

  v_tipo := public.campo_texto(p_data, v_actual.tipo, 'tipo');
  if not v_crear and v_tipo = '' then
    v_tipo := v_actual.tipo;       -- la clave no se edita: se recupera
  end if;
  perform public.exigir(v_tipo <> '',
    case when v_crear then 'El campo "Tipo de Actividad" es obligatorio.'
         else 'El campo "Tipo de Actividad" no puede quedar vacío.' end);
  perform public.exigir(char_length(v_tipo) >= 2,
    'El tipo de actividad debe tener al menos 2 caracteres.');

  select d.id into v_dup
    from public.tipos_actividad d
   where public.normalizar(d.tipo) = public.normalizar(v_tipo)
     and d.id <> coalesce(v_actual.id, 0)
   limit 1;
  perform public.exigir(v_dup is null,
    'Ya existe ' || case when v_crear then 'un registro' else 'otro registro' end ||
    ' con Tipo de Actividad = ' || v_tipo || '.');

  if v_crear then
    insert into public.tipos_actividad (tipo) values (v_tipo) returning id into v_id;
  else
    update public.tipos_actividad set tipo = v_tipo where id = p_row;
    v_id := p_row;
  end if;

  return jsonb_build_object(
    'row', v_id,
    'created', v_crear,
    'saved', (select jsonb_build_object('_row', t.id, 'tipo', t.tipo)
              from public.tipos_actividad t where t.id = v_id)
  );
end;
$$;

revoke all on function public.guardar_tipo(jsonb, bigint) from public, anon, authenticated;






