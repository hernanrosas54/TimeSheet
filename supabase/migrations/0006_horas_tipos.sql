-- =====================================================================
-- Control de Tiempo · 0006 · Horas por tipo de actividad
-- =====================================================================
-- La pestaña «Tipos de actividad» muestra ahora las mismas horas que
-- «Proyectos»: mes en curso, mes anterior y año. El cliente pinta además el
-- porcentaje de cada tipo sobre el total de las filas listadas y una fila de
-- totales al pie (ver ClientTables.html).
--
-- Reemplaza dos funciones de migraciones anteriores con el mismo cuerpo y el
-- cálculo nuevo (no se editan 0004 ni 0005 porque ya están aplicadas):
--   * public.api_list_table(text)   (0004) -> las filas de TiposActividad
--     traen minutosMes, minutosMesAnterior y minutosAnio.
--   * public.build_client_schemas() (0005) -> tres columnas calculadas para
--     TiposActividad, con "percent": true, y su lista computedFields.
-- =====================================================================

-- Columna calculada con porcentaje: igual que columna_calculada (0005) más
-- "percent": true. El cliente muestra el porcentaje de la celda sobre el total
-- de la columna y añade el pie con los totales.
create or replace function public.columna_porcentaje(p_field text, p_label text,
                                                     p_type text, p_title text)
returns jsonb
language sql
immutable
as $f$
  select public.columna_calculada(p_field, p_label, p_type, p_title) ||
         jsonb_build_object('percent', true)
$f$;

revoke all on function public.columna_porcentaje(text, text, text, text) from public, anon, authenticated;

-- ----------------------------------------------------------- apiListTable
-- Igual que en 0004; sólo cambia la rama de TiposActividad, que ahora suma
-- los minutos de la tabla Tiempos por tipo_actividad (es la clave de
-- tipos_actividad.tipo, así que el cruce es directo).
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
    v_periodos := public.periodos_comparacion();
    v_mes      := v_periodos ->> 'monthPrefix';
    v_mes_ant  := v_periodos ->> 'previousMonthPrefix';
    v_anio     := left(v_periodos ->> 'yearPrefix', 4);

    with resumen as (
      select t.tipo_actividad as tipo,
             sum(case when to_char(t.fecha, 'YYYY-MM') = v_mes     then t.minutos else 0 end) as mes,
             sum(case when to_char(t.fecha, 'YYYY-MM') = v_mes_ant then t.minutos else 0 end) as mes_anterior,
             sum(case when to_char(t.fecha, 'YYYY')    = v_anio    then t.minutos else 0 end) as anio
        from public.tiempos t
       group by t.tipo_actividad
    )
    select coalesce(jsonb_agg(
             jsonb_build_object(
               '_row', t.id, 'tipo', t.tipo,
               'minutosMes', coalesce(r.mes, 0),
               'minutosMesAnterior', coalesce(r.mes_anterior, 0),
               'minutosAnio', coalesce(r.anio, 0))
             order by public.normalizar(t.tipo), t.id),
           '[]'::jsonb)
      into v_filas
      from public.tipos_actividad t
      left join resumen r on r.tipo = t.tipo;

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

-- ------------------------------------------------------ buildClientSchemas
-- Igual que en 0005; sólo cambia el esquema de TiposActividad, que estrena las
-- tres columnas de horas (con porcentaje) y las declara en computedFields
-- para que la búsqueda no las trate como texto de la fila.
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
    public.columna_esquema('tipo', 'Tipo de Actividad', 'text', 'text', '', true, false, ''),
    public.columna_porcentaje('minutosMes', 'Horas Mes', 'number',
      'Horas dedicadas en ' || (v_p ->> 'monthLabel')),
    public.columna_porcentaje('minutosMesAnterior', 'Horas Mes Anterior', 'number',
      'Horas dedicadas en ' || (v_p ->> 'previousMonthLabel')),
    public.columna_porcentaje('minutosAnio', 'Horas Año', 'number',
      'Horas dedicadas en el ' || (v_p ->> 'yearLabel')));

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
      'computedFields', jsonb_build_array('minutosMes', 'minutosMesAnterior', 'minutosAnio'),
      'columns', v_tipos));
end;
$$;

revoke all on function public.build_client_schemas() from public, anon, authenticated;

