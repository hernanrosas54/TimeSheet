# Control de Tiempo

Aplicación web de registro de horas. El cliente es HTML+JS estático y habla
directo con **Supabase (Postgres + PostgREST)**: cada operación es una función
RPC (`/rest/v1/rpc/api_xxx`) que devuelve el JSON que la interfaz espera. El usuario
se identifica eligiendo su código de 2 letras, registra tiempos contra proyectos y
tipos de actividad y administra las tablas maestras (Proyectos, Clientes,
Usuarios y Tipos de Actividad).

> La versión anterior vivía en Google Sheets + Apps Script (`Code.gs`, `Api.gs`,
> `Auth.gs`, `Data.gs`, `Setup.gs`, `Config.gs`, `Utils.gs`); esos archivos siguen
> en el repo solo para servir el HTML con `doGet`. Los detalles de la migración
> están en [MIGRACION-SUPABASE.md](MIGRACION-SUPABASE.md).

## Características

- **Registro de horas** por día, con vista previa de duración, totales y filtros.
  El botón **Ahora** junto a *Hora inicio* pone la fecha de hoy y rellena la hora
  de inicio con la hora actual redondeada al paso configurado; no toca la *hora
  fin*, que se escribe al terminar (si queda vacía, la vista previa toma la hora
  actual).
- **Panel de registros del día** ordenado de la hora más reciente a la más antigua.
  Cada registro tiene un botón **⧉ Copiar** que lleva al formulario su proyecto,
  tipo de actividad y actividad, para retomar un trabajo ya iniciado sin volver a
  escribirlo.
- **Corrección de registros**: el botón **✎ Editar** de cada registro del día
  carga el formulario completo (proyecto, tipo, actividad, observaciones, fecha y
  horas); al guardar se actualiza esa fila de `Tiempos` en lugar de crear otra.
  Una banda ámbar avisa de que se está editando y permite cancelar.
- **Atajos de actividades recurrentes**: el desplegable **⚡ Recurrente…** junto al
  campo Proyecto carga de una sola vez el proyecto, el tipo de actividad y la
  actividad de la fila elegida en la pestaña `Recurrentes` (columna A nombre,
  B número de proyecto, D tipo de actividad y E actividad; la columna C se
  ignora). La fecha y las horas del formulario no se tocan, y el desplegable se
  llena en cada arranque con lo que haya en la hoja.
- **Carga múltiple** para capturar de una vez varios bloques de trabajo del mismo
  día (útil cuando los registros se anotan al final de la jornada). La fecha se
  elige en el encabezado y hay seis líneas —hasta 20— con hora de inicio, hora
  de fin, proyecto, tipo de actividad, actividad y observaciones. Al completar la
  hora de fin se copia como hora de inicio de la línea siguiente (si está vacía),
  las horas se redondean al paso configurado y las líneas vacías se ignoran. Se
  validan líneas incompletas, proyectos inactivos y solapamientos antes de
  guardar, una línea por llamada a `apiSaveTimeEntry`.
- **Proyectos** con las horas dedicadas en el mes, en el mes anterior y en el año,
  calculadas desde la hoja `Tiempos` (no se almacenan). Los encabezados
  **Horas Mes**, **Horas Mes Anterior** y **Horas Año** se ordenan al hacer clic:
  primer clic de mayor a menor, segundo de menor a mayor y tercero quita el orden.
- **Tipos de actividad** con las mismas tres columnas de horas y, a la derecha de
  cada valor, el porcentaje que ese tipo representa sobre el total de la columna.
  La tabla cierra con una fila **Total** al pie con la suma y el 100 % de cada
  columna; porcentajes y totales se recalculan cuando el buscador filtra filas.
- **Detalle del proyecto (drill down)**: la flecha **▾** junto al número abre una
  vista con las horas del mes en curso, del mes anterior y del año, y los
  registros agrupados por mes (del actual hacia el pasado, del día 1 en
  adelante). Cada fila muestra fecha, hora de inicio, hora de finalización,
  tiempo, tipo de actividad, actividad y observaciones. El detalle se pagina de
  100 en 100 y avisa cuando un mes queda repartido entre dos páginas.
- **Edición de tablas** mediante el enlace del nombre; las columnas calculadas
  nunca se envían al servidor.
- **Datos en Supabase**: las tablas `clientes`, `proyectos`, `usuarios`,
  `tipos_actividad`, `tiempos` y `recurrentes` viven en Postgres con RLS activo y
  sin permisos directos para `anon`; solo se entra por las RPC. Las actividades
  frecuentes se editan a mano en la tabla `recurrentes`.
- **Identidad sin contraseña**: el código de usuario (2 letras) se recuerda en el
  navegador (`localStorage`) y viaja en la cabecera `x-codigo-usuario`; la RPC lo
  valida contra `usuarios`.
- **Sin dependencias externas** en el cliente ni en las pruebas (DOM simulado).

## Estructura

| Archivo | Contenido |
|---|---|
| `supabase/migrations/0001_schema.sql` | Tablas, RLS activo y sin permisos para `anon`/`authenticated`. |
| `supabase/migrations/0002_utilidades.sql` | Utilidades internas (fechas, horas, redondeo, `exigir`). |
| `supabase/migrations/0003_api_tiempos.sql` | Vista `tiempos_detalle` y RPC de registros de tiempo. |
| `supabase/migrations/0004_api_tablas.sql` | RPC de tablas maestras (Clientes, Proyectos, Usuarios, Tipos) y detalle de proyecto. |
| `supabase/migrations/0005_auth.sql` | Identidad por código de usuario, esquemas y `api_bootstrap`. |
| `supabase/migrations/0006_horas_tipos.sql` | Horas por tipo de actividad (mes, mes anterior y año) con su porcentaje en el listado. |
| `supabase/seed_minimo.sql` | Datos de ejemplo para la primera prueba (no es migración). |
| `supabase/datos_reales.sql` | Volcado de los datos reales de la hoja (catálogos + 1991 tiempos). Se pega en el editor SQL. |
| `supabase/datos_reales.INFORME.md` | Ajustes aplicados al migrar la hoja y comprobación de totales por proyecto. |
| `supabase/tools/gen-datos-reales.js` | Genera `datos_reales.sql` e informe a partir de `supabase/datos/Tiempos.csv`. |
| `supabase/datos/Tiempos.csv` | Copia de la pestaña Tiempos de la hoja (fuente del generador). |
| `Index.html` | Marcado principal, favicon (data URI) y `window.SUPABASE_CONFIG`. |
| `Styles.html` | Estilos (Tailwind + clases propias como `.link-cell`). |
| `ClientCore.html` | Estado, utilidades, mensajes y el puente `fetch` → RPC (`Core.rpc`). |
| `ClientApp.html` | Arranque, identificación, pestañas y catálogos. |
| `ClientTime.html` | Registro de horas del día. |
| `ClientBulk.html` | Captura múltiple: varios bloques del mismo día en una sola pantalla. |
| `ClientTables.html` | Listado y edición de las tablas maestras y detalle (drill down) de proyectos. |
| `Code.gs` | `doGet` e inclusión de parciales HTML (sin API: el cliente ya no lo usa). |
| `Config.gs`, `Utils.gs`, `Auth.gs`, `Data.gs`, `Api.gs`, `Setup.gs` | Código heredado de la versión Sheets/Apps Script; se conserva como referencia mientras se valida Supabase. |
| `tests/` | Pruebas del cliente en Node (`node tests/client.smoke.js`). |
| `assets/favicon.svg` | Fuente editable del icono (no se sube a Apps Script). |
| `DEPLOY.md` | Vinculación con clasp, despliegue y notas de favicon. |
| `MIGRACION-SUPABASE.md` | Qué hace cada migración, configuración, seguridad y limitaciones. |

## Puesta en marcha

1. Crear el proyecto de Supabase y aplicar `supabase/migrations/0001` → `0006` en
   orden (editor SQL o `supabase db push`).
2. Escribir la URL y la clave pública del proyecto (`sb_publishable_…` o la anon
   clásica `eyJ…`) en `window.SUPABASE_CONFIG` (`Index.html`).
3. Cargar al menos un usuario (código de 2 letras) y los catálogos.
4. Servir el HTML: `clasp -u hrosas push -f` y la implementación web de siempre, o
   cualquier hosting estático.

```powershell
clasp -u hrosas push -f                         # sube los 15 archivos del proyecto
node tests/client.smoke.js                      # 187 comprobaciones del cliente
```

Los detalles de la migración (mapa de RPC, seguridad, verificación con
`Invoke-RestMethod`) están en [MIGRACION-SUPABASE.md](MIGRACION-SUPABASE.md); los
del despliegue con clasp (script ID, cuenta autorizada, permisos, favicon) en
[DEPLOY.md](DEPLOY.md).

## Pruebas

```powershell
node tests/client.smoke.js
```

Ejecuta los parciales HTML en Node con un DOM simulado, un `fetch` falso que
enruta cada RPC de Supabase a un backend falso y un `localStorage` en memoria.
Comprueba también que cada `Core.call` tenga su RPC, que el nombre de cada RPC
exista en `supabase/migrations/*.sql` y que sus parámetros coincidan con la firma
en SQL. Salida esperada: `Todas las comprobaciones pasaron.` y código 0.
