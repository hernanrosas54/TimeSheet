-- =====================================================================
-- Control de Tiempo · 0003 · API de tiempos
-- =====================================================================
-- Sustituye a: apiDayEntries, apiSaveTimeEntry, apiListEntries y
-- apiDeleteTimeEntry de Api.gs.
--
-- Convención de la capa RPC:
--   * Cada api_* devuelve jsonb con EXACTAMENTE la forma que devolvía
--     Api.gs (camelCase, incluido "_row"), para no tocar el front-end.
--   * Los errores de validación se lanzan con public.exigir(): PostgREST
--     los devuelve como HTTP 400 con { message }, y el puente del cliente
--     los convierte en el mismo error.message que se veía antes.
--   * Todas son SECURITY DEFINER: las tablas están cerradas a anon y
--     authenticated (0001), así que solo se llega a los datos por aquí.
-- =====================================================================

-- ------------------------------------------------------- Vista de detalle
-- Un registro de tiempo con el nombre del proyecto y del cliente.
create or replace view public.tiempos_detalle as
select t.id,
       t.codigo_usuario,
       t.proyecto,
       t.tipo_actividad,
       t.actividad,
       t.observaciones,
       t.fecha,
       t.hora_inicio,
       t.hora_fin,
       t.minutos,
       coalesce(p.nombre, '') as proyecto_nombre,
       coalesce(c.nombre, '') as cliente_nombre,
       p.numero_cliente
  from public.tiempos t
  left join public.proyectos p on p.numero = t.proyecto
  left join public.clientes  c on c.numero = p.numero_cliente;

revoke all on public.tiempos_detalle from anon, authenticated;

-- Fila de tiempos_detalle -> objeto JSON que consume el cliente
-- (antes decorateEntry_).
create or replace function public.registro_json(r public.tiempos_detalle)
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    '_row',            r.id,
    'codigoUsuario',   upper(r.codigo_usuario),
    'proyecto',        r.proyecto,
    'proyectoNombre',  r.proyecto_nombre,
    'cliente',         r.cliente_nombre,
    'tipoActividad',   r.tipo_actividad,
    'actividad',       r.actividad,
    'observaciones',   r.observaciones,
    'fecha',           to_char(r.fecha, 'YYYY-MM-DD'),
    'horaInicio',      r.hora_inicio,
    'horaFin',         r.hora_fin,
    'minutos',         r.minutos
  )
$$;

revoke all on function public.registro_json(public.tiempos_detalle) from public, anon, authenticated;

-- ------------------------------------------------------- buscar_proyecto
-- Porte de findProject_: por número, por "número nombre" compacto o por
-- nombre, en ese orden de prioridad. Incluye proyectos inactivos (la API
-- lo necesita para permitir corregir un registro existente).
create or replace function public.buscar_proyecto(valor text)
returns public.proyectos
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with objetivo as (
    select public.normalizar(valor) as texto,
           public.clave_compacta(valor) as compacto
  )
  select p.*
    from public.proyectos p, objetivo o
   where o.texto <> ''
     and (   public.normalizar(p.numero) = o.texto
          or public.clave_compacta(p.numero || ' ' || p.nombre) = o.compacto
          or public.normalizar(p.nombre) = o.texto)
   order by (public.normalizar(p.numero) = o.texto) desc,
            (public.clave_compacta(p.numero || ' ' || p.nombre) = o.compacto) desc,
            p.id
   limit 1
$$;

revoke all on function public.buscar_proyecto(text) from public, anon, authenticated;

-- --------------------------------------------------------- apiDayEntries
-- Registros del usuario autenticado en una fecha, ordenados por hora de
-- inicio, con el total de minutos del día.
create or replace function public.api_day_entries(fecha text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_codigo  text := upper(public.current_codigo());
  v_fecha   date;
  v_entradas jsonb;
  v_total   integer;
begin
  v_fecha := case when public.es_fecha_iso(fecha) then fecha::date else public.hoy() end;

  select coalesce(jsonb_agg(public.registro_json(d) order by d.hora_inicio, d.id), '[]'::jsonb),
         coalesce(sum(d.minutos), 0)::integer
    into v_entradas, v_total
    from public.tiempos_detalle d
   where d.codigo_usuario = v_codigo
     and d.fecha = v_fecha;

  return jsonb_build_object(
    'fecha',        to_char(v_fecha, 'YYYY-MM-DD'),
    'entries',      v_entradas,
    'totalMinutos', v_total,
    'count',        jsonb_array_length(v_entradas)
  );
end;
$$;

revoke all on function public.api_day_entries(text) from public;
grant execute on function public.api_day_entries(text) to anon, authenticated;

-- ------------------------------------------------------ apiSaveTimeEntry
-- Crea o corrige un registro del usuario autenticado. Réplica exacta de
-- las validaciones de apiSaveTimeEntry: proyecto activo (salvo que sea el
-- mismo de un registro que ya existe), tipo de actividad existente, fecha
-- válida, horas redondeadas a 10 minutos y fin > inicio.
create or replace function public.api_save_time_entry(payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_codigo        text := upper(public.current_codigo());
  v_data          jsonb := coalesce(payload, '{}'::jsonb);
  v_row           bigint := coalesce(nullif(v_data ->> '_row', '')::numeric, 0)::bigint;
  v_actual        public.tiempos%rowtype;
  v_edita         boolean := false;
  v_proyecto      public.proyectos%rowtype;
  v_mismo         boolean;
  v_tipo          text;
  v_fecha         text;
  v_hora_inicio   text;
  v_hora_fin      text;
  v_hora_fin_raw  text;
  v_minutos       integer;
  v_actividad     text;
  v_observaciones text;
  v_id            bigint;
begin
  if v_row > 0 then
    select * into v_actual from public.tiempos where id = v_row for update;
    if not found then
      raise exception 'El registro % ya no existe. Recarga los registros del día.', v_row;
    end if;
    if upper(v_actual.codigo_usuario) <> v_codigo then
      raise exception 'El registro % no pertenece a tu usuario: no puedes corregirlo.', v_row;
    end if;
    v_edita := true;
  end if;

  select * into v_proyecto from public.buscar_proyecto(v_data ->> 'proyecto');
  perform public.exigir(v_proyecto.id is not null, 'Selecciona un proyecto válido de la lista.');
  v_mismo := v_edita and v_actual.proyecto = v_proyecto.numero;
  perform public.exigir(v_proyecto.activo or v_mismo,
    'El proyecto ' || v_proyecto.numero || ' está inactivo. Selecciona un proyecto activo.');

  v_tipo := btrim(coalesce(v_data ->> 'tipoActividad', ''));
  perform public.exigir(v_tipo <> '', 'Selecciona el tipo de actividad.');
  perform public.exigir(
    exists (select 1 from public.tipos_actividad t where t.tipo = v_tipo),
    'El tipo de actividad "' || v_tipo || '" no está en la tabla de Tipos de Actividad.');

  v_fecha := btrim(coalesce(v_data ->> 'fecha', ''));
  perform public.exigir(public.es_fecha_iso(v_fecha),
    'La fecha no es válida. Usa el formato AAAA-MM-DD.');

  v_hora_inicio := public.redondear_hora(btrim(coalesce(v_data ->> 'horaInicio', '')));
  perform public.exigir(public.es_hora(v_hora_inicio), 'La hora de inicio no es válida (HH:MM).');

  v_hora_fin_raw := btrim(coalesce(v_data ->> 'horaFin', ''));
  v_hora_fin := case when v_hora_fin_raw <> '' then public.redondear_hora(v_hora_fin_raw)
                     else public.hora_actual_redondeada() end;
  perform public.exigir(public.es_hora(v_hora_fin), 'La hora de finalización no es válida (HH:MM).');

  v_minutos := public.minutos_entre(v_hora_inicio, v_hora_fin);
  perform public.exigir(v_minutos > 0,
    'La hora de finalización (' || v_hora_fin || ') debe ser mayor que la hora de inicio (' ||
    v_hora_inicio || ').');

  v_actividad := btrim(coalesce(v_data ->> 'actividad', ''));
  perform public.exigir(v_actividad <> '', 'Escribe la actividad realizada.');
  v_observaciones := btrim(coalesce(v_data ->> 'observaciones', ''));

  if v_edita then
    update public.tiempos
       set codigo_usuario = v_codigo,
           proyecto       = v_proyecto.numero,
           tipo_actividad = v_tipo,
           actividad      = v_actividad,
           observaciones  = v_observaciones,
           fecha          = v_fecha::date,
           hora_inicio    = v_hora_inicio,
           hora_fin       = v_hora_fin,
           minutos        = v_minutos
     where id = v_row;
    v_id := v_row;
  else
    insert into public.tiempos (codigo_usuario, proyecto, tipo_actividad, actividad,
                                 observaciones, fecha, hora_inicio, hora_fin, minutos)
    values (v_codigo, v_proyecto.numero, v_tipo, v_actividad,
            v_observaciones, v_fecha::date, v_hora_inicio, v_hora_fin, v_minutos)
    returning id into v_id;
  end if;

  return jsonb_build_object(
    'entry', (select public.registro_json(d) from public.tiempos_detalle d where d.id = v_id),
    'dayEntries', public.api_day_entries(v_fecha),
    'updated', v_edita
  );
end;
$$;

revoke all on function public.api_save_time_entry(jsonb) from public;
grant execute on function public.api_save_time_entry(jsonb) to anon, authenticated;

-- --------------------------------------------------------- apiListEntries
-- Listado con filtros para la pestaña "Registros". Devuelve count y
-- totalMinutos de TODOS los registros que cumplen el filtro y solo
-- "limit" (máx. 1000, por omisión 300) en entries, igual que antes.
create or replace function public.api_list_entries(filtros jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_opciones jsonb := coalesce(filtros, '{}'::jsonb);
  v_hasta    text;
  v_desde    text;
  v_codigo   text;
  v_filtro   text;
  v_limite   integer;
  v_entradas jsonb;
  v_count    integer;
  v_total    integer;
begin
  perform public.current_codigo();

  v_hasta := case when public.es_fecha_iso(v_opciones ->> 'hasta')
                  then btrim(v_opciones ->> 'hasta')
                  else to_char(public.hoy(), 'YYYY-MM-DD') end;
  v_desde := case when public.es_fecha_iso(v_opciones ->> 'desde')
                  then btrim(v_opciones ->> 'desde')
                  else v_hasta end;
  perform public.exigir(v_desde <= v_hasta,
    'La fecha "desde" no puede ser posterior a la fecha "hasta".');

  v_codigo := upper(btrim(coalesce(v_opciones ->> 'codigoUsuario', '')));
  v_filtro := public.normalizar(v_opciones ->> 'proyecto');
  v_limite := least(greatest(
    coalesce(nullif(v_opciones ->> 'limit', '')::numeric, 300)::integer, 1), 1000);

  with base as (
    select d.id,
           d.fecha,
           d.hora_inicio,
           d.minutos,
           public.registro_json(d)
             || jsonb_build_object('usuarioNombre', coalesce(u.nombre, d.codigo_usuario)) as objeto
      from public.tiempos_detalle d
      left join public.usuarios u on u.codigo = d.codigo_usuario
     where d.fecha between v_desde::date and v_hasta::date
       and (v_codigo = '' or d.codigo_usuario = v_codigo)
       and (v_filtro = ''
            or position(v_filtro in public.normalizar(
                 d.proyecto || ' ' || d.proyecto_nombre || ' ' || d.cliente_nombre)) > 0)
  ),
  ordenado as (
    select b.objeto,
           row_number() over (order by b.fecha desc, b.hora_inicio desc, b.id desc) as rn,
           count(*) over () as total_count,
           sum(b.minutos) over () as total_minutos
      from base b
  )
  select coalesce(jsonb_agg(o.objeto order by o.rn) filter (where o.rn <= v_limite), '[]'::jsonb),
         coalesce(max(o.total_count), 0)::integer,
         coalesce(max(o.total_minutos), 0)::integer
    into v_entradas, v_count, v_total
    from ordenado o;

  return jsonb_build_object(
    'desde',        v_desde,
    'hasta',        v_hasta,
    'entries',      v_entradas,
    'totalMinutos', v_total,
    'count',        v_count,
    'truncated',    v_count > v_limite
  );
end;
$$;

revoke all on function public.api_list_entries(jsonb) from public;
grant execute on function public.api_list_entries(jsonb) to anon, authenticated;

-- ------------------------------------------------------ apiDeleteTimeEntry
-- Elimina un registro por id. Se conserva el comportamiento original: no
-- valida el dueño (el botón solo se muestra en los registros del día del
-- propio usuario). Ver la nota de seguridad en MIGRACION-SUPABASE.md.
--
-- El parámetro se llama p_row y no row_number porque row_number es palabra
-- clave de Postgres (la función de ventana) y no se admite como nombre de
-- parámetro en CREATE FUNCTION. El cliente manda {"p_row": id}.
drop function if exists public.api_delete_time_entry(bigint);
create or replace function public.api_delete_time_entry(p_row bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_codigo    text := upper(public.current_codigo());
  v_target    bigint := coalesce(p_row, 0);
  v_borrados  integer;
begin
  perform public.exigir(v_target >= 2, 'Registro inválido.');

  delete from public.tiempos where id = v_target;
  get diagnostics v_borrados = row_count;
  perform public.exigir(v_borrados > 0, 'El registro ya no existe. Recarga la lista.');

  return jsonb_build_object('deleted', true, 'row', v_target, 'codigoUsuario', v_codigo);
end;
$$;

revoke all on function public.api_delete_time_entry(bigint) from public;
grant execute on function public.api_delete_time_entry(bigint) to anon, authenticated;


