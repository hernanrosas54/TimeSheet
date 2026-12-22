# Pruebas del cliente

`client.smoke.js` ejecuta los parciales `ClientCore.html`, `ClientTime.html`,
`ClientBulk.html`, `ClientTables.html` y `ClientApp.html` en Node con un DOM
simulado, un `fetch` falso que enruta las RPC de Supabase a un backend falso y un
`localStorage` en memoria (sin dependencias externas). El servidor falso imita a
PostgREST: cuando el backend devuelve `{ ok: false }` responde HTTP 400 con
`{ message }`, igual que hace `public.exigir(...)`.

```powershell
node tests/client.smoke.js
```

Comprueba, entre otras cosas:

- Coherencia entre los `id` que usa el JavaScript y el marcado de `Index.html`.
- Puente con Supabase: el cliente no contiene `google.script.run`, cada
  `Core.call(...)` tiene su RPC declarada en `Core.rpc`, cada RPC existe en
  `supabase/migrations/*.sql` y sus parámetros con nombre coinciden con la firma
  SQL.
- Peticiones HTTP: todas van a `/rest/v1/rpc/<fn>`, llevan `apikey`, el cuerpo
  con los nombres de parámetro que espera Postgres y la cabecera
  `x-codigo-usuario` con el código recordado; `Authorization: Bearer` solo con
  la anon clásica (JWT), nunca con una `sb_publishable_…`.
- Arranque, identificación por código recordado en `localStorage`, badge de
  usuario, pestañas y que el enlace a la hoja de cálculo quede oculto.
- Carga del día, totales, vista previa de duración y guardado de registros
  (incluidos los payloads enviados al servidor y las validaciones).
- Panel de registros del día ordenado por hora de inicio descendente y botón
  **Copiar** que rellena proyecto, tipo de actividad y actividad en el formulario
  sin modificar la fecha ni las horas.
- Botón **Editar** de cada registro: carga el registro completo en el formulario
  (fecha, horas y observaciones incluidas), envía `_row` al guardar para
  actualizar esa fila y permite cancelar la edición sin guardar nada.
- Atajo de actividades recurrentes: el desplegable junto al proyecto se llena con
  la tabla `recurrentes` y rellena proyecto, tipo de actividad y actividad sin
  tocar la fecha ni las horas; se reinicia al guardar.
- Botón **Ahora** junto a la hora de inicio (único botón de hora actual): pone la
  fecha de hoy, rellena la hora de inicio con la hora actual redondeada al paso
  configurado, recarga el panel del día cuando la fecha cambia y deja intacta la
  hora de finalización.
- Carga múltiple: seis líneas (hasta 20), fecha común, encadenado de la hora fin
  a la hora inicio siguiente, redondeo, resumen de líneas completas y guardado
  secuencial con `apiSaveTimeEntry`; se validan líneas incompletas, proyectos
  inactivos y solapamientos, y se ignoran las líneas vacías.
- Listado de tablas con el nombre como enlace de edición (sin botones de alta
  baja), columnas calculadas de horas por proyecto y alta de registros desde el
  diálogo con validación de campos obligatorios.
- Orden de las columnas calculadas de Proyectos: primer clic descendente, segundo
  ascendente y tercero quita el orden.
- Listado de Tipos de actividad: las horas del mes, del mes anterior y del año
  llevan a la derecha el porcentaje del tipo sobre el total de la columna, los
  tres encabezados son botones de orden y la tabla cierra con una fila **Total**
  al pie (suma y 100 % por columna); porcentajes y totales se recalculan al
  filtrar con el buscador, las tablas sin columnas de porcentaje (Proyectos) no
  llevan ese pie y al guardar un tipo no se envían las horas calculadas.
- Drill down de Proyectos: la flecha ▾ junto al número abre el detalle con las
  horas del mes, del mes anterior y del año, los registros agrupados por mes
  (del actual hacia el pasado, con el día 1 primero) y la paginación de 100 en
  100, incluido el aviso cuando un proyecto no tiene registros.
- Listado de registros de tiempo con filtros y cambio de usuario: al cambiar de
  usuario se borra el código recordado y al identificarse otra vez vuelve a
  guardarse y a viajar en la cabecera.
- Errores del servidor: un HTTP 400 con `{ message }` llega como `Error` con el
  texto tal cual, y un método sin RPC avisa «sin migrar a Supabase».
- Arranque con un código recordado que ya no está en `usuarios`: el cliente
  descarta el código, lo borra de `localStorage` y muestra la identificación.

Salida esperada: `Todas las comprobaciones pasaron.` (187 comprobaciones) y código
de salida 0.
