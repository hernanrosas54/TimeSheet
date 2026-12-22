/*
 * Genera supabase/datos_reales.sql (y su informe) a partir de los datos reales
 * de la hoja "Control de Tiempo".
 *
 * Uso:  node supabase/tools/gen-datos-reales.js
 *
 * Entradas:
 *   - supabase/datos/Tiempos.csv   (pestaña Tiempos exportada de la hoja)
 *   - catálogos copiados más abajo (Clientes, Proyectos, Usuarios,
 *     TiposActividad y Recurrentes: son pequeñas y cambian poco; se copiaron
 *     de la hoja el 2026-12-22)
 *
 * Salidas:
 *   - supabase/datos_reales.sql            → se pega en el editor SQL
 *   - supabase/datos_reales.INFORME.md     → qué se ajustó y qué revisar
 *
 * Si algún día se vuelve a exportar Tiempos.csv, basta reemplazar el archivo y
 * volver a ejecutar este script. Las reglas de normalización están en
 * "Reglas" y los catálogos en "Catálogos".
 */
'use strict';

const fs = require('fs');
const path = require('path');

const RAIZ = path.join(__dirname, '..', '..');
const CSV_TIEMPOS = path.join(RAIZ, 'supabase', 'datos', 'Tiempos.csv');
const SALIDA_SQL = path.join(RAIZ, 'supabase', 'datos_reales.sql');
const SALIDA_INFORME = path.join(RAIZ, 'supabase', 'datos_reales.INFORME.md');
const HOJA = 'https://docs.google.com/spreadsheets/d/1To8dopkSeQ9JawgiCO3vvdwWseMXuPo_uPLpTffsUQk';

/* ------------------------------------------------------------ Catálogos */
// Todo lo que no sea numero/nombre estaba vacío en la hoja.
const CLIENTES = [
  ['1', 'IESA'], ['2', 'Brimport'], ['3', 'Zumaque'], ['4', '2DLB'], ['5', 'Charatex'],
  ['6', 'GBSB'], ['7', 'Venezuelatuya'], ['8', 'Helionix'], ['9', 'Unimet'],
  ['10', 'Taras'], ['11', 'GWT']
];

// [numero, nombre, numeroCliente ('0' = sin cliente), activo, fechaCreacion]
const PROYECTOS = [
  ['1', 'Marca Personal', '0', true, ''],
  ['2', 'IESA - Business Intelligence', '1', true, ''],
  ['3', 'Cursos de IA - Inteligencia Artificial', '1', true, ''],
  ['4', 'EGO - Especialización gerencia operaciones', '1', true, ''],
  ['5', 'Ditech Programa con EY', '1', true, ''],
  ['6', 'Diplomados Unimet', '9', true, ''],
  ['7', 'Zumaque - Asesoría', '3', true, ''],
  ['8', 'Helionix', '8', true, ''],
  ['9', 'Bolpros - Curso de IA', '0', false, ''],
  ['10', 'Bolsa Valores de El Salvador', '0', false, ''],
  ['11', 'DISAL - Distribuidora Salvador', '0', false, ''],
  ['12', 'Extraccion info licitaciones par Santiago', '0', false, ''],
  ['13', 'PAG - La Nueva Era Digital', '1', true, ''],
  ['14', 'Curso y asesoría para FC Laboratorios', '0', false, ''],
  ['15', 'IA Diplomado Psicologia Positiva', '9', false, ''],
  ['16', '2DLB Curso y asesoría', '4', true, ''],
  ['17', 'Migración de VT a páginas estáticas', '7', true, ''],
  ['18', 'Charatex - Asesoría', '5', true, ''],
  ['19', 'Brimport - BI e IA', '2', true, ''],
  ['20', 'Cursos Tomados', '0', true, ''],
  ['21', 'Brimport - Renovación sistema', '2', true, ''],
  ['22', 'GBSB - Escuela de negocios', '6', true, ''],
  ['23', 'Padres y Familia', '0', true, ''],
  ['24', 'Vendata', '0', true, ''],
  ['25', 'Administración VT', '7', true, ''],
  ['26', 'Grupo Taras', '10', true, ''],
  ['27', 'GWT', '11', true, ''],
  ['28', '3DMARKTEK', '0', true, '2026-11-09']
];

// [codigo, email1, email2, email3, nombre]
const USUARIOS = [['HR', 'hrosas@gmail.com', '', '', 'Administrador']];

const TIPOS = [
  'Administrativa', 'Análisis', 'Aprendiendo', 'Asesoría', 'Carga datos', 'Comunicación',
  'Contenido Web', 'Configuración', 'Cursos - Preparación', 'Datos - Análisis',
  'Datos - Limpieza', 'Diseño', 'Documentación', 'Email', 'Enseñando', 'Escribir',
  'Esfuerzo ventas', 'Fallas', 'Gerencia', 'Implementación', 'Infraestructura',
  'Investigación', 'Mantenimiento', 'Mercadeo', 'Migración', 'Operación', 'Otros',
  'Planificación', 'Programación', 'Pruebas', 'Recursos Humanos', 'Salud', 'Seguimiento',
  'Soporte', 'Supervisión', 'Tutoría', 'Compras'
];

// [nombre, proyecto(numero), tipoActividad, actividad]  (la hoja traía además
// el nombre del proyecto en la columna C, que es sólo una ayuda visual).
const RECURRENTES = [
  ['Email', '1', 'Email', 'Correo y varios'],
  ['Cursos preparar', '3', 'Cursos - Preparación', ''],
  ['Aprender', '1', 'Aprendiendo', ''],
  ['Mirimire', '23', 'Soporte', 'Mirimire'],
  ['Cuentas', '1', 'Administrativa', 'Cuentas y pagos'],
  ['Parque', '1', 'Salud', 'Parque del Este'],
  ['Clases', '3', 'Enseñando', ''],
  ['Automercado', '23', 'Soporte', 'Automercado']
];

/* -------------------------------------------------------------- Reglas */
// La hoja tiene tres cosas que el esquema (0001) no acepta tal cual:
//   * horas como "7:00:00" (7 u 8 caracteres) en vez de "HH:MM";
//   * 5 filas con hora inicio = hora fin y Minutos = 0 (check minutos > 0);
//   * tipos de actividad que no están en la pestaña TiposActividad (FK).
// MAPA_TIPOS las resuelve; lo que no esté aquí se añade al catálogo tal cual.
const MAPA_TIPOS = {
  '': 'Aprendiendo',              // fila 1442: proyecto 20 "Cursos Tomados"
  'Asesoria': 'Asesoría',         // sin tilde
  'Preparación Clase': 'Cursos - Preparación'
};
// "Datos - Limpieza <x>" venía con el tipo y la actividad pegados en la
// columna Tipo: se separa en tipo "Datos - Limpieza" + actividad "<x>".
const PREFIJO_LIMPIEZA = 'Datos - Limpieza ';
const TIPO_LIMPIEZA = 'Datos - Limpieza';

/* ---------------------------------------------------------------- CSV */
function parseCSV(texto) {
  const filas = [];
  let fila = [], campo = '', enComillas = false;
  for (let i = 0; i < texto.length; i++) {
    const c = texto[i];
    if (enComillas) {
      if (c === '"') {
        if (texto[i + 1] === '"') { campo += '"'; i++; } else { enComillas = false; }
      } else campo += c;
    } else if (c === '"') enComillas = true;
    else if (c === ',') { fila.push(campo); campo = ''; }
    else if (c === '\n') { fila.push(campo); campo = ''; filas.push(fila); fila = []; }
    else if (c !== '\r') campo += c;
  }
  if (campo !== '' || fila.length) { fila.push(campo); filas.push(fila); }
  return filas;
}

/* ------------------------------------------------------------ Utilidades */
function sqlTexto(valor) {
  return "'" + String(valor).replace(/'/g, "''") + "'";
}

// "7:00:00" / "07:00" → "07:00"; null si no es una hora válida.
function normHora(valor) {
  const m = /^(\d{1,2}):(\d{2})(?::\d{2})?$/.exec(String(valor).trim());
  if (!m) return null;
  const h = Number(m[1]), min = Number(m[2]);
  if (h > 23 || min > 59) return null;
  return String(h).padStart(2, '0') + ':' + String(min).padStart(2, '0');
}

function minutosDeHoras(hi, hf) {
  const a = Number(hi.slice(0, 2)) * 60 + Number(hi.slice(3, 5));
  const b = Number(hf.slice(0, 2)) * 60 + Number(hf.slice(3, 5));
  return b >= a ? b - a : b + 24 * 60 - a;
}

/* ---------------------------------------------------------- Transformar */
const avisos = [];   // cambios aplicados a filas concretas
const omitidas = []; // filas que no se importan

function transformarFila(cruda, numeroLinea) {
  const [codigo, proyecto, tipoCrudo, actividadCruda, observaciones, fecha, hiCrudo, hfCrudo, minCrudo] =
    cruda.map((c) => String(c == null ? '' : c).trim());

  let tipo = tipoCrudo;
  let actividad = actividadCruda;

  if (tipo.startsWith(PREFIJO_LIMPIEZA)) {
    const resto = tipo.slice(PREFIJO_LIMPIEZA.length).trim();
    tipo = TIPO_LIMPIEZA;
    // La hoja partía la frase entre las dos columnas ("...Revisión de los
    // datos y" + "ajustes"), así que se vuelven a unir con un espacio.
    actividad = (resto + ' ' + actividad).trim();
    avisos.push({ linea: numeroLinea, campo: 'tipo_actividad', antes: tipoCrudo, despues: tipo + ' / ' + actividad });
  } else if (Object.prototype.hasOwnProperty.call(MAPA_TIPOS, tipo)) {
    const nuevo = MAPA_TIPOS[tipo];
    avisos.push({ linea: numeroLinea, campo: 'tipo_actividad', antes: tipo, despues: nuevo });
    tipo = nuevo;
  }

  const hi = normHora(hiCrudo);
  const hf = normHora(hfCrudo);
  const minutos = Number(minCrudo);

  if (!/^\d{4}-\d{2}-\d{2}$/.test(fecha)) {
    omitidas.push({ linea: numeroLinea, motivo: 'fecha inválida: ' + fecha, fila: cruda });
    return null;
  }
  if (!hi || !hf) {
    omitidas.push({ linea: numeroLinea, motivo: 'hora inválida: ' + hiCrudo + ' / ' + hfCrudo, fila: cruda });
    return null;
  }
  if (!(minutos > 0)) {
    omitidas.push({ linea: numeroLinea, motivo: 'minutos = ' + (minCrudo || '0') + ' (inicio = fin)', fila: cruda });
    return null;
  }
  if (minutos !== minutosDeHoras(hi, hf)) {
    omitidas.push({ linea: numeroLinea, motivo: 'minutos (' + minutos + ') != fin - inicio (' + minutosDeHoras(hi, hf) + ')', fila: cruda });
    return null;
  }
  if (!actividad) {
    omitidas.push({ linea: numeroLinea, motivo: 'actividad vacía', fila: cruda });
    return null;
  }
  if (!codigo) { omitidas.push({ linea: numeroLinea, motivo: 'código de usuario vacío', fila: cruda }); return null; }
  if (!proyecto) { omitidas.push({ linea: numeroLinea, motivo: 'proyecto vacío', fila: cruda }); return null; }
  if (!tipo) { omitidas.push({ linea: numeroLinea, motivo: 'tipo de actividad vacío', fila: cruda }); return null; }

  return { codigo, proyecto, tipo, actividad, observaciones, fecha, hi, hf, minutos, linea: numeroLinea };
}

// Columna "Total Minutos" de la pestaña Proyectos, para comprobar que no se
// pierde nada en la importación.
const TOTALES_HOJA = {
  '1': 30210, '2': 15830, '3': 17720, '4': 4080, '5': 7120, '6': 3810, '7': 35180,
  '8': 680, '9': 900, '10': 1000, '11': 70, '12': 350, '13': 1840, '14': 820,
  '15': 340, '16': 3120, '17': 3650, '18': 810, '19': 1720, '20': 100, '21': 3630,
  '22': 530, '23': 7870, '24': 1860, '25': 730, '26': 190, '27': 30, '28': 20
};

const CABECERA_ESPERADA = ['Código Usuario', 'Proyecto', 'Tipo de Actividad', 'Actividad',
  'Observaciones', 'Fecha', 'Hora Inicio', 'Hora Fin', 'Minutos'];

function main() {
  const crudas = parseCSV(fs.readFileSync(CSV_TIEMPOS, 'utf8'));
  const cabecera = crudas[0].map((c) => c.trim());
  if (cabecera.join('|') !== CABECERA_ESPERADA.join('|')) {
    throw new Error('Cabecera inesperada en Tiempos.csv: ' + cabecera.join(' | '));
  }
  const datos = crudas.slice(1).filter((r) => r.some((c) => String(c).trim() !== ''));

  const tiempos = [];
  datos.forEach((r, i) => {
    const f = transformarFila(r, i + 2);   // +2: fila 1 = cabecera
    if (f) tiempos.push(f);
  });

  /* --------------------------- Validación de claves foráneas */
  const setUsuarios = new Set(USUARIOS.map((u) => u[0]));
  const setProyectos = new Set(PROYECTOS.map((p) => p[0]));
  const faltantes = { usuario: [], proyecto: [] };
  tiempos.forEach((t) => {
    if (!setUsuarios.has(t.codigo)) faltantes.usuario.push(t.linea + ':' + t.codigo);
    if (!setProyectos.has(t.proyecto)) faltantes.proyecto.push(t.linea + ':' + t.proyecto);
  });
  if (faltantes.usuario.length || faltantes.proyecto.length) {
    throw new Error('Tiempos con claves inexistentes: ' + JSON.stringify(faltantes));
  }

  const tiposUsados = Array.from(new Set(tiempos.map((t) => t.tipo)));
  const tiposExtra = tiposUsados.filter((t) => TIPOS.indexOf(t) === -1).sort();
  const catalogoTipos = TIPOS.concat(tiposExtra);

  // Totales por proyecto (para el informe y la comprobación).
  const totalProyecto = {};
  tiempos.forEach((t) => { totalProyecto[t.proyecto] = (totalProyecto[t.proyecto] || 0) + t.minutos; });
  const totalMinutos = tiempos.reduce((s, t) => s + t.minutos, 0);
  const comparacion = PROYECTOS.map((p) => {
    const importado = totalProyecto[p[0]] || 0;
    const hoja = TOTALES_HOJA[p[0]] || 0;
    return { numero: p[0], nombre: p[1], hoja, importado, igual: hoja === importado };
  });
  const difieren = comparacion.filter((c) => !c.igual);

  /* ------------------------------------------------------------ SQL */
  const sql = [];
  const p = (s) => sql.push(s);

  p('-- =====================================================================');
  p('-- Control de Tiempo · datos reales migrados desde la hoja de cálculo');
  p('-- =====================================================================');
  p('-- Generado por supabase/tools/gen-datos-reales.js. No editar a mano:');
  p('-- si hay que cambiar algo, se cambia en el generador y se vuelve a correr.');
  p('--');
  p('-- Origen: ' + HOJA);
  p('-- Fecha de exportación de la hoja: 2026-12-22');
  p('--');
  p('-- Contenido:');
  p('--   1) Catálogos (clientes, usuarios, tipos de actividad, proyectos y');
  p('--      recurrentes): upsert idempotente, se puede repetir sin duplicar.');
  p('--   2) Tiempos: ' + tiempos.length + ' registros. Sólo se importan si la tabla');
  p('--      está vacía; si ya tiene filas, el script se detiene con un mensaje');
  p('--      claro y no modifica nada.');
  p('--   3) Limpieza de los tipos de ejemplo de seed_minimo.sql.');
  p('--   4) Comprobación: conteos y minutos por proyecto.');
  p('--');
  p('-- Requiere haber aplicado 0001 → 0005. Se ejecuta con "Run" (Ctrl+Enter).');
  p('-- =====================================================================');
  p('');
  p('begin;');
  p('');
  p('-- ------------------------------------------------ 1) Catálogos');
  p('');
  p('insert into public.clientes (numero, nombre) values');
  p(CLIENTES.map((c) => '  (' + sqlTexto(c[0]) + ', ' + sqlTexto(c[1]) + ')').join(',\n'));
  p('on conflict (numero) do update set nombre = excluded.nombre;');
  p('');
  p('-- El nombre y el correo son los de la hoja (Usuarios).');
  p('insert into public.usuarios (codigo, email1, email2, email3, nombre) values');
  p(USUARIOS.map((u) => '  (' + u.map(sqlTexto).join(', ') + ')').join(',\n'));
  p('on conflict (codigo) do update');
  p('  set email1 = excluded.email1, email2 = excluded.email2,');
  p('      email3 = excluded.email3, nombre = excluded.nombre;');
  p('');
  if (tiposExtra.length) {
    p('-- Los ' + TIPOS.length + ' tipos de la pestaña TiposActividad más los que se usan en');
    p('-- Tiempos pero no estaban en el catálogo (' + tiposExtra.map(sqlTexto).join(', ') + ').');
  } else {
    p('-- Los tipos de la pestaña TiposActividad.');
  }
  p('insert into public.tipos_actividad (tipo) values');
  p(catalogoTipos.map((t) => '  (' + sqlTexto(t) + ')').join(',\n'));
  p('on conflict do nothing;');
  p('');
  p('-- "0" en la hoja significa "sin cliente" y aquí es NULL.');
  p('insert into public.proyectos (numero, nombre, numero_cliente, activo, fecha_creacion) values');
  p(PROYECTOS.map((x) => '  (' + [sqlTexto(x[0]), sqlTexto(x[1]),
    x[2] && x[2] !== '0' ? sqlTexto(x[2]) : 'null',
    x[3] ? 'true' : 'false',
    x[4] ? sqlTexto(x[4]) : 'null'].join(', ') + ')').join(',\n'));
  p('on conflict (numero) do update');
  p('  set nombre = excluded.nombre, numero_cliente = excluded.numero_cliente,');
  p('      activo = excluded.activo, fecha_creacion = excluded.fecha_creacion;');
  p('');
  p('-- Recurrentes: la hoja traía el nombre del proyecto en la columna C, que');
  p('-- aquí no se guarda (el cliente lo busca por número de proyecto).');
  p('insert into public.recurrentes (nombre, proyecto, tipo_actividad, actividad)');
  p('select v.nombre, v.proyecto, v.tipo_actividad, v.actividad');
  p('  from (values');
  p(RECURRENTES.map((r) => '    (' + r.map(sqlTexto).join(', ') + ')').join(',\n'));
  p('  ) as v (nombre, proyecto, tipo_actividad, actividad)');
  p(' where not exists (');
  p('   select 1 from public.recurrentes r');
  p('    where lower(btrim(r.nombre)) = lower(btrim(v.nombre))');
  p(' );');
  p('');
  p('-- -------------------------------------------------- 2) Tiempos');
  p('');
  p('-- Guarda: si tiempos ya tiene filas no se importa nada (evita duplicar si');
  p('-- el archivo se ejecuta dos veces).');
  p('do $$');
  p('declare');
  p('  n integer;');
  p('begin');
  p('  select count(*) into n from public.tiempos;');
  p('  if n > 0 then');
  p('    raise exception \'La tabla tiempos ya tiene % filas: no se importó nada. Para '
    + 'reimportar, vacíala con: delete from public.tiempos; y ejecuta de nuevo.\', n;');
  p('  end if;');
  p('end $$;');
  p('');
  p('insert into public.tiempos');
  p('  (codigo_usuario, proyecto, tipo_actividad, actividad, observaciones,');
  p('   fecha, hora_inicio, hora_fin, minutos)');
  p('select v.codigo_usuario, v.proyecto, v.tipo_actividad, v.actividad, v.observaciones,');
  p('       v.fecha::date, v.hora_inicio, v.hora_fin, v.minutos');
  p('  from (values');
  p(tiempos.map((t) => '  (' + [sqlTexto(t.codigo), sqlTexto(t.proyecto), sqlTexto(t.tipo),
    sqlTexto(t.actividad), sqlTexto(t.observaciones), sqlTexto(t.fecha),
    sqlTexto(t.hi), sqlTexto(t.hf), String(t.minutos)].join(', ') + ')').join(',\n'));
  p('  ) as v (codigo_usuario, proyecto, tipo_actividad, actividad, observaciones,');
  p('          fecha, hora_inicio, hora_fin, minutos);');
  p('');
  p('-- ------------------------------- 3) Limpieza de seed_minimo.sql');
  p('');
  p('-- Si se aplicó seed_minimo.sql quedaron dos tipos de ejemplo. Se borran');
  p('-- sólo si ningún tiempo los usa.');
  p('delete from public.tipos_actividad x');
  p(' where x.tipo in (\'Programacion\', \'Analisis\')');
  p('   and not exists (select 1 from public.tiempos t where t.tipo_actividad = x.tipo);');
  p('');
  p('commit;');
  p('');
  p('-- ------------------------------------------------- 4) Comprobación');
  p('');
  p('select \'clientes\' as tabla, count(*) as filas from public.clientes');
  p('union all select \'proyectos\', count(*) from public.proyectos');
  p('union all select \'usuarios\', count(*) from public.usuarios');
  p('union all select \'tipos_actividad\', count(*) from public.tipos_actividad');
  p('union all select \'recurrentes\', count(*) from public.recurrentes');
  p('union all select \'tiempos\', count(*) from public.tiempos;');
  p('');
  p('-- Debe dar ' + tiempos.length + ' registros y ' + totalMinutos + ' minutos.');
  p('select count(*) as registros, coalesce(sum(minutos), 0) as minutos,');
  p('       min(fecha) as desde, max(fecha) as hasta');
  p('  from public.tiempos;');
  p('');
  p('select p.numero, p.nombre, count(t.id) as registros,');
  p('       coalesce(sum(t.minutos), 0) as minutos');
  p('  from public.proyectos p');
  p('  left join public.tiempos t on t.proyecto = p.numero');
  p(' group by p.numero, p.nombre');
  p(' order by public.a_numero(p.numero) nulls last, p.numero;');
  p('');

  fs.writeFileSync(SALIDA_SQL, sql.join('\n'), 'utf8');

  /* ---------------------------------------------------------- Informe */
  const informe = [];
  const w = (s) => informe.push(s);

  const grupos = new Map();
  avisos.forEach((a) => {
    const k = a.campo + '|' + a.antes + '|' + a.despues;
    if (!grupos.has(k)) grupos.set(k, { antes: a.antes, despues: a.despues, lineas: [] });
    grupos.get(k).lineas.push(a.linea);
  });

  const clave = (t) => [t.codigo, t.proyecto, t.tipo, t.actividad, t.observaciones, t.fecha, t.hi, t.hf, t.minutos].join('|');
  const cuenta = new Map();
  tiempos.forEach((t) => {
    const k = clave(t);
    if (!cuenta.has(k)) cuenta.set(k, { n: 0, t });
    cuenta.get(k).n++;
  });
  const duplicadas = Array.from(cuenta.values()).filter((x) => x.n > 1);

  w('# Migración de datos reales a Supabase');
  w('');
  w('Generado por `supabase/tools/gen-datos-reales.js` a partir de la hoja');
  w('[Control de Tiempo](' + HOJA + ') (exportada el 2026-12-22).');
  w('');
  w('## Qué hace `supabase/datos_reales.sql`');
  w('');
  w('1. **Catálogos**: `clientes` (' + CLIENTES.length + '), `usuarios` (' + USUARIOS.length
    + '), `tipos_actividad` (' + catalogoTipos.length + '), `proyectos` (' + PROYECTOS.length
    + ') y `recurrentes` (' + RECURRENTES.length + '). Son *upsert*: si se vuelve a');
  w('   ejecutar el archivo no duplica nada y corrige los valores de ejemplo de');
  w('   `seed_minimo.sql`.');
  w('2. **`tiempos`**: ' + tiempos.length + ' registros (' + totalMinutos + ' minutos) en una sola');
  w('   transacción. Si la tabla ya tiene filas, el archivo **no importa nada** y');
  w('   muestra un mensaje explicándolo.');
  w('3. Borra los tipos de ejemplo `Programacion` / `Analisis` de `seed_minimo.sql`');
  w('   si ningún tiempo los usa.');
  w('4. Termina con consultas de comprobación (conteos, total de minutos y detalle');
  w('   por proyecto).');
  w('');
  w('## Ajustes aplicados (y por qué)');
  w('');
  w('### Horas');
  w('');
  w('La hoja guarda las horas como `7:00:00`; el esquema exige `HH:MM`. Se');
  w('normalizaron todas (`07:00`). En las ' + datos.length + ' filas, los minutos siempre');
  w('coinciden con `hora_fin − hora_inicio` (salvo las filas con 0 minutos que se');
  w('descartan, ver abajo).');
  w('');
  w('### Tipos de actividad');
  w('');
  if (grupos.size) {
    w('| Filas de la hoja | Valor en la hoja | Se guardó como |');
    w('| --- | --- | --- |');
    grupos.forEach((g) => {
      w('| ' + g.lineas.join(', ') + ' | `' + (g.antes || '(vacío)') + '` | `' + g.despues + '` |');
    });
    w('');
  } else {
    w('No hubo que reasignar ningún tipo.');
  }
  w('Tipos que se añadieron al catálogo porque se usan en `tiempos` y no estaban');
  w('en la pestaña TiposActividad: ' + (tiposExtra.length ? tiposExtra.map((t) => '`' + t + '`').join(', ') : 'ninguno') + '.');
  w('Se pueden borrar después desde la pestaña «Tablas» si no se quieren en el');
  w('desplegable.');
  w('');
  w('### Filas que no se importan');
  w('');
  if (!omitidas.length) {
    w('Ninguna.');
  } else {
    w('| Fila de la hoja | Motivo | Contenido |');
    w('| --- | --- | --- |');
    omitidas.forEach((o) => {
      w('| ' + o.linea + ' | ' + o.motivo + ' | `' + o.fila.join(' · ') + '` |');
    });
    w('');
    w('Las de «minutos = 0» tienen la hora de inicio igual a la de fin: no');
    w('representan tiempo trabajado y el esquema exige `minutos > 0`. Si alguna');
    w('debe quedar, se carga a mano en la app con una hora distinta.');
  }
  w('');
  w('### Duplicados exactos en la hoja');
  w('');
  if (!duplicadas.length) {
    w('Ninguno.');
  } else {
    w('Hay ' + duplicadas.length + ' combinaciones repetidas (' + duplicadas.reduce((s, x) => s + x.n, 0)
      + ' filas). Se importan tal cual porque la hoja es la fuente de verdad; si');
    w('se quieren limpiar, se borran en la app o con SQL.');
    w('');
    w('| Veces | Fecha | Proyecto | Tipo | Actividad | Horas | Minutos |');
    w('| --- | --- | --- | --- | --- | --- | --- |');
    duplicadas.forEach((d) => {
      w('| ' + d.n + ' | ' + d.t.fecha + ' | ' + d.t.proyecto + ' | ' + d.t.tipo + ' | '
        + d.t.actividad.replace(/\|/g, '\\|') + ' | ' + d.t.hi + '–' + d.t.hf + ' | ' + d.t.minutos + ' |');
    });
  }
  w('');
  w('### Minutos por proyecto: hoja vs. importado');
  w('');
  w('| Proyecto | Hoja | Importado | Coincide |');
  w('| --- | --- | --- | --- |');
  comparacion.forEach((c) => {
    w('| ' + c.numero + ' · ' + c.nombre.replace(/\|/g, '\\|') + ' | ' + c.hoja + ' | ' + c.importado
      + ' | ' + (c.igual ? 'sí' : '**no**') + ' |');
  });
  w('');
  if (difieren.length) {
    w('> Diferencias: ' + difieren.map((d) => d.numero + ' (hoja ' + d.hoja + ' vs. importado ' + d.importado + ')').join(', ') + '.');
    w('> La columna «Total Minutos» de la hoja es una fórmula y puede haber quedado');
    w('> desfasada respecto a los registros de la pestaña Tiempos. El total importado');
    w('> sale de los registros reales.');
  } else {
    w('Todos los proyectos coinciden con la columna «Total Minutos» de la hoja.');
  }
  w('');
  w('## Cómo aplicarlo');
  w('');
  w('1. Supabase → **SQL Editor** → *New query*.');
  w('2. Abrir `supabase/datos_reales.sql` en VS Code, copiar todo y pegar.');
  w('3. **Run** (Ctrl+Enter). Debe terminar sin error y mostrar las tablas de');
  w('   comprobación: `tiempos` = ' + tiempos.length + ' filas y ' + totalMinutos + ' minutos.');
  w('');
  w('## Si hay que reimportar');
  w('');
  w('```sql');
  w('delete from public.tiempos;');
  w('```');
  w('');
  w('y volver a ejecutar `supabase/datos_reales.sql`.');
  w('');

  fs.writeFileSync(SALIDA_INFORME, informe.join('\n'), 'utf8');

  /* ---------------------------------------------------------- Resumen */
  console.log('Filas en la hoja:', datos.length);
  console.log('Tiempos a importar:', tiempos.length, '·', totalMinutos, 'minutos');
  console.log('Omitidas:', omitidas.length ? omitidas.map((o) => o.linea + ' (' + o.motivo + ')').join('; ') : 'ninguna');
  console.log('Tipos reasignados:', grupos.size, '· añadidos al catálogo:', JSON.stringify(tiposExtra));
  console.log('Duplicados exactos:', duplicadas.length);
  console.log('Minutos que no cuadran con la hoja:', difieren.map((d) => d.numero + ':' + d.hoja + '!=' + d.importado).join(', ') || 'ninguno');
  console.log('Escrito:', path.relative(RAIZ, SALIDA_SQL), '(' + fs.statSync(SALIDA_SQL).size + ' bytes)');
  console.log('Escrito:', path.relative(RAIZ, SALIDA_INFORME));
}

main();
