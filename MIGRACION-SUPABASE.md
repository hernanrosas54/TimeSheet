# Migración a Supabase (Camino B)

El cliente ya no habla con Apps Script: cada método de la API anterior
(`google.script.run.apiBootstrap()`, `apiSaveTimeEntry(payload)`, …) es ahora una
función RPC de Postgres en Supabase (`POST {url}/rest/v1/rpc/api_bootstrap`) que
devuelve **exactamente** el mismo JSON que esperaba el cliente.

```
navegador ──fetch──► https://<ref>.supabase.co/rest/v1/rpc/api_xxx
                        (PostgREST) ──► public.api_xxx()  (SECURITY DEFINER)
                                          └─► tablas public.*  (RLS activo)
```

Ventajas de este camino: el HTML sigue siendo estático (se puede servir desde
Apps Script `doGet`, GitHub Pages, Netlify…), no hay SDK que cargar y toda la
lógica de negocio sigue viviendo en SQL, igual que antes vivía en `Api.gs`.

## Estado

| Pieza | Estado |
|---|---|
| `supabase/migrations/0001_schema.sql` | Tablas + RLS + sin permisos para `anon`/`authenticated`. |
| `supabase/migrations/0002_utilidades.sql` | Utilidades (fechas, horas, redondeo, `exigir`). Uso interno. |
| `supabase/migrations/0003_api_tiempos.sql` | Vista `tiempos_detalle` y RPC de registros de tiempo. |
| `supabase/migrations/0004_api_tablas.sql` | RPC de tablas maestras y detalle de proyecto. |
| `supabase/migrations/0005_auth.sql` | Identidad por código de usuario y `api_bootstrap`. |
| `supabase/migrations/0006_horas_tipos.sql` | Horas por tipo de actividad (mes, mes anterior y año) con su porcentaje en el listado. |
| Cliente (`ClientCore.html` y parciales) | Llamadas `fetch` a las RPC; sin `google.script.run`. |
| `Index.html` | Bloque `window.SUPABASE_CONFIG` (falta rellenarlo). |
| Pruebas | `node tests/client.smoke.js` → 187 comprobaciones, incluidas las firmas de cada RPC contra el SQL. |

**Pendiente:** el proyecto de Supabase ya está creado (cuenta `hernanrosas54`,
región `us-east-1`), pero las migraciones **aún no se han ejecutado** contra la
base real y `Index.html` sigue con los valores de ejemplo. Los pasos 1 y 2 de la
puesta en marcha (clave pública y migraciones) son lo primero.

## Puesta en marcha

1. Crear un proyecto en Supabase (región cercana) y copiar dos datos: la
   **Project URL** (arriba, en la portada del proyecto, con botón *Copy*) y la
   **clave pública**. La clave está en *Project Settings* (engranaje abajo a la
   izquierda) *→ API Keys*, o en el botón verde **Connect**:

   - pestaña **Publishable key**: `sb_publishable_…` (recomendada hoy);
   - pestaña **Legacy anon, service_role API keys**: la `anon` clásica, un JWT
     que empieza por `eyJ…` (sigue valiendo hasta 2027).

   Cualquiera de las dos sirve en `window.SUPABASE_CONFIG.anonKey`; el cliente
   detecta el tipo y manda `Authorization: Bearer` solo cuando la clave es un
   JWT. **Nunca** la `service_role` / `sb_secret_…`: esa se salta las RLS.
2. Aplicar las migraciones **en orden** (0001 → 0006). Con el editor SQL de
   Supabase basta pegar cada archivo y ejecutarlo; con CLI:

   ```powershell
   supabase link --project-ref <ref>
   supabase db push
   ```

   Importante: ejecutarlas con un rol que se salte RLS (el editor SQL usa
   `postgres`). Las RPC son `SECURITY DEFINER`, así que el dueño de las funciones
   debe seguir siendo `postgres`; si se aplican con otro rol hay que revisar que
   ese rol tenga `BYPASSRLS`, o las RPC verán las tablas vacías.

   Si un archivo falla a medias, el editor SQL deshace todo lo que alcanzó a
   ejecutar de ese archivo: corrige el archivo y **vuelve a pegarlo completo**.
   Todos los archivos se pueden repetir (`create or replace`, `if not exists`),
   así que re-ejecutar no duplica nada.

3. Rellenar `Index.html`:

   ```js
   window.SUPABASE_CONFIG = {
     url: 'https://<ref>.supabase.co',
     anonKey: 'sb_publishable_…'   // o la anon clásica eyJ…
   };
   ```

   Si los valores siguen siendo los de ejemplo (`reemplaza-por-tu-ref`), el
   cliente avisa con «Falta configurar Supabase…» en lugar de fallar en silencio.
4. Cargar datos. Hay dos caminos:
   - **Datos reales de la hoja** (lo normal): pegar `supabase/datos_reales.sql`
     en el editor SQL. Trae los 11 clientes, 28 proyectos, 1 usuario, 39 tipos,
     8 recurrentes y los **1991 registros de tiempo** (144 210 minutos) en una
     transacción. Los catálogos son *upsert* (se puede repetir sin duplicar) y
     los tiempos sólo se importan si `tiempos` está vacía; si no, el archivo se
     detiene con un mensaje. `supabase/datos_reales.INFORME.md` detalla los
     ajustes hechos sobre la hoja (horas `7:00:00` → `07:00`, 5 filas con 0
     minutos que no se importan, tipos reasignados, 19 filas duplicadas que sí
     se importan…). Se regenera con `node supabase/tools/gen-datos-reales.js` a
     partir de `supabase/datos/Tiempos.csv`.
   - **Prueba con datos inventados**: `supabase/seed_minimo.sql` (un usuario, un
     cliente, un proyecto activo y dos tipos de actividad). Si ya se importó
     `datos_reales.sql`, sus valores de ejemplo se pisan con los reales, salvo
     los dos tipos `Programacion`/`Analisis`, que `datos_reales.sql` borra si
     ningún tiempo los usa.
5. Probar: identificar usuario, guardar y corregir un registro, borrar uno,
   editar una tabla maestra y abrir el detalle ▾ de un proyecto.

## Identidad (sin Supabase Auth)

- El usuario elige su código de 2 letras en la pantalla de identificación; el
  cliente lo guarda en `localStorage` (`timesheet.codigoUsuario`) y lo manda en
  la cabecera **`x-codigo-usuario`** de todas las llamadas.
- `current_codigo()` (0005) lee esa cabecera (`current_setting('request.headers')`)
  y comprueba que el código exista en `public.usuarios`; si no, lanza el mismo
  error que antes lanzaba `requireUser_`.
- `api_identify_user(codigo)` valida el código en el servidor y devuelve el JSON
  de identidad; `api_forget_identity()` devuelve la identidad vacía.
- No hay contraseña ni sesión: cualquiera que conozca la URL y la clave pública puede
  elegir un código de la lista. Es el mismo nivel de confianza que tenía la
  versión de Apps Script, donde bastaba estar dentro del dominio autorizado.

## Seguridad

- **Tablas:** RLS activo y `revoke all … from anon, authenticated` en las seis
  tablas (`clientes`, `proyectos`, `usuarios`, `tipos_actividad`, `tiempos`,
  `recurrentes`) y en la vista `tiempos_detalle`. Con la clave pública no se puede
  hacer `GET /rest/v1/tiempos`: solo se entra por las RPC.
- **RPC públicas:** las once funciones `api_*` son `SECURITY DEFINER` con
  `set search_path = public, pg_temp` y son las únicas con
  `grant execute … to anon, authenticated`.
- **Helpers internos:** `0002` cierra todas sus utilidades
  (`revoke … from public, anon, authenticated`) y `0003`–`0006` hacen lo mismo
  con `registro_json`, `buscar_proyecto`, `catalogo_*`, `guardar_*`,
  `identidad_json`, `build_client_schemas`, `codigo_cabecera`, `columna_porcentaje`, etc. Sin esto,
  Supabase concede `EXECUTE` a `anon` por omisión y PostgREST las expondría en
  `/rest/v1/rpc`.
- **Clave pública (publishable o anon):** es pública por diseño; lo que protege
  los datos son los grants y las validaciones dentro de cada RPC (`exigir(...)`).

## Mapa cliente ↔ RPC

El objeto `RPC` de `ClientCore.html` es la única fuente de verdad; los datos
viajan como parámetros **con nombre**, así que el nombre del argumento en SQL
tiene que coincidir con el del mapa (la prueba de humo lo verifica leyendo
`supabase/migrations/*.sql`).

| `Core.call(...)` | RPC | Parámetros |
|---|---|---|
| `apiBootstrap()` | `api_bootstrap` | — |
| `apiIdentifyUser(codigo)` | `api_identify_user` | `codigo` |
| `apiForgetIdentity()` | `api_forget_identity` | — |
| `apiDayEntries(fecha)` | `api_day_entries` | `fecha` |
| `apiSaveTimeEntry(payload)` | `api_save_time_entry` | `payload` |
| `apiListEntries(filtros)` | `api_list_entries` | `filtros` |
| `apiDeleteTimeEntry(row)` | `api_delete_time_entry` | `p_row` |
| `apiListTable(tabla)` | `api_list_table` | `tabla` |
| `apiSaveTableRow(tabla, fila)` | `api_save_table_row` | `p_tabla`, `p_fila` |
| `apiDeleteTableRow(tabla, clave)` | `api_delete_table_row` | `p_tabla`, `p_clave` |
| `apiProjectDetail(numero, page)` | `api_project_detail` | `numero`, `page` |

Cada llamada envía `apikey` con la clave pública, `Content-Type: application/json`
y `x-codigo-usuario`; además `Authorization: Bearer <clave>` **solo** si la clave
es la anon clásica (JWT `eyJ…`), porque las `sb_publishable_…` no son JWT y
Supabase pide mandarlas únicamente en `apikey`. Si la RPC falla, PostgREST
responde HTTP 400 con `{ "message": "…" }`; `Core.call` convierte ese mensaje en
un `Error` normal, así que los `mostrarError`/`toast` del cliente siguen mostrando
el texto de `public.exigir(...)` tal cual.

## Horas por tipo de actividad (0006)

El listado de **Tipos de actividad** muestra tres columnas calculadas, igual que
**Proyectos**: `minutosMes`, `minutosMesAnterior` y `minutosAnio`. La suma la hace
el SQL (el listado no trae todos los `tiempos` al cliente):

- `api_list_table('TiposActividad')` suma `tiempos.minutos` agrupados por
  `tipo_actividad` (mes en curso, mes anterior completo y año en curso) y añade
  esas tres claves a cada fila.
- `build_client_schemas` añade las tres columnas con el helper
  `columna_porcentaje(...)`, que es `columna_calculada` (tipo `number`,
  `computed: true`, `sortable: true`) más `"percent": true`.
- El cliente (`ClientTables.html`) lee `percent`: pinta a la derecha de cada
  valor su porcentaje sobre el total de esa columna, calcula la fila **Total**
  al pie (suma y 100 %) y recalcula ambos al filtrar con el buscador. Las tablas
  sin columnas con `percent` (Proyectos, Clientes, Usuarios, Tiempos) no llevan
  pie. Los campos calculados no se envían al guardar (`computedFields`).

## Verificar el backend sin el navegador

Con `curl` (o `Invoke-RestMethod`) contra el proyecto real, sustituyendo `<url>`,
`<clave pública>` y el código de un usuario que exista. Con la clave
`sb_publishable_…` no se manda `Authorization`; con la anon clásica (`eyJ…`) sí se
añade `Authorization = 'Bearer <clave>'`:

```powershell
$url = 'https://<ref>.supabase.co/rest/v1/rpc'
$h = @{ apikey = '<clave pública>'; 'Content-Type' = 'application/json'; 'x-codigo-usuario' = 'JP' }

Invoke-RestMethod "$url/api_bootstrap" -Method Post -Headers $h -Body '{}'
Invoke-RestMethod "$url/api_identify_user" -Method Post -Headers $h -Body '{"codigo":"JP"}'
Invoke-RestMethod "$url/api_day_entries" -Method Post -Headers $h -Body '{"fecha":"2026-12-22"}'
Invoke-RestMethod "$url/api_list_table" -Method Post -Headers $h -Body '{"tabla":"Proyectos"}'
Invoke-RestMethod "$url/api_project_detail" -Method Post -Headers $h -Body '{"numero":"15","page":1}'
```

Comprobaciones que conviene hacer una vez:

1. Sin cabecera `x-codigo-usuario` (o con un código que no está en `usuarios`),
   `api_day_entries` responde 400 con «Usuario no autorizado. Debes pertenecer a
   la tabla de Usuarios para usar la aplicación.», y `api_bootstrap` sigue
   respondiendo 200 con `identity.reason = 'IDENTIFY'` y la lista de usuarios.
2. `GET <url>/../rest/v1/tiempos` con la clave pública responde 401/403 (RLS + revoke).
3. `POST …/rpc/catalogo_proyectos` y `…/rpc/guardar_proyecto` responden 401/403
   (helpers internos cerrados). Si responden datos, faltan los `revoke` de
   `0004`.
4. `api_bootstrap` con código válido debe traer `app`, `identity`, `schemas`,
   `users`, `projects`, `clients`, `activityTypes`, `recurrentes` y `defaults`.
5. `api_list_table` con `{"tabla":"TiposActividad"}` debe devolver en cada fila
   `minutosMes`, `minutosMesAnterior` y `minutosAnio` (números, `0` si el tipo no
   tiene horas). Si faltan, no se aplicó `0006_horas_tipos.sql`.

## Limitaciones conocidas

- **`api_delete_time_entry(p_row)` no comprueba el dueño.** Solo valida que
  la fila exista y que la petición traiga un código de usuario válido; con la
  clave pública y un código cualquiera se puede borrar el registro de otra persona
  conociendo su número de fila. Se arrastra de la versión de Apps Script (donde
  `apiDeleteTimeEntry` tampoco miraba el autor) y se deja así a propósito para no
  cambiar el comportamiento durante la migración. Endurecerlo es una línea en
  `0003_api_tiempos.sql`: exigir que `tiempos.codigo_usuario` coincida con
  `current_codigo()`. Mientras no se haga, la pestaña de registros permite borrar
  cualquier fila del listado.
- **No hay autenticación real** (ver *Identidad*): el código de usuario es una
  elección, no una credencial.
- **CORS:** PostgREST de Supabase responde `Access-Control-Allow-Origin: *`, así
  que la app puede servirse desde el `doGet` de Apps Script o desde cualquier
  hosting estático. No hace falta configurar nada; si algún día se pone un
  dominio propio delante, revisar que las cabeceras `x-codigo-usuario` sigan
  pasando el *preflight* (PostgREST permite cabeceras personalizadas).
- **`spreadsheetUrl` ya no existe:** `api_bootstrap` devuelve `spreadsheetUrl: ''`
  y el cliente oculta el enlace «Abrir hoja» del encabezado.
- **El código de Apps Script (`Code.gs`, `Api.gs`, `Auth.gs`, `Data.gs`,
  `Setup.gs`, `Config.gs`, `Utils.gs`) sigue en el repo** para poder servir el
  HTML con `doGet` y como referencia mientras se valida la migración. Cuando la
  versión de Supabase esté en producción se pueden retirar; ojo: `.claspignore`
  ya excluye `supabase/**`, así que las migraciones nunca se suben a Apps Script.

## Pendientes

1. Crear el proyecto de Supabase y aplicar 0001 → 0006.
2. Copiar URL y clave pública a `window.SUPABASE_CONFIG` en `Index.html`.
3. Pasar los datos de la hoja `Control de Tiempo` a las tablas.
4. Decidir si se endurece `api_delete_time_entry` con el dueño del registro.
5. Retirar los `.gs` que ya no hagan falta y actualizar `DEPLOY.md`.
