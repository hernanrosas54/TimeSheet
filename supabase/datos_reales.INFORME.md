# Migración de datos reales a Supabase

Generado por `supabase/tools/gen-datos-reales.js` a partir de la hoja
[Control de Tiempo](https://docs.google.com/spreadsheets/d/1To8dopkSeQ9JawgiCO3vvdwWseMXuPo_uPLpTffsUQk) (exportada el 2026-12-22).

## Qué hace `supabase/datos_reales.sql`

1. **Catálogos**: `clientes` (11), `usuarios` (1), `tipos_actividad` (39), `proyectos` (28) y `recurrentes` (8). Son *upsert*: si se vuelve a
   ejecutar el archivo no duplica nada y corrige los valores de ejemplo de
   `seed_minimo.sql`.
2. **`tiempos`**: 1991 registros (144210 minutos) en una sola
   transacción. Si la tabla ya tiene filas, el archivo **no importa nada** y
   muestra un mensaje explicándolo.
3. Borra los tipos de ejemplo `Programacion` / `Analisis` de `seed_minimo.sql`
   si ningún tiempo los usa.
4. Termina con consultas de comprobación (conteos, total de minutos y detalle
   por proyecto).

## Ajustes aplicados (y por qué)

### Horas

La hoja guarda las horas como `7:00:00`; el esquema exige `HH:MM`. Se
normalizaron todas (`07:00`). En las 1996 filas, los minutos siempre
coinciden con `hora_fin − hora_inicio` (salvo las filas con 0 minutos que se
descartan, ver abajo).

### Tipos de actividad

| Filas de la hoja | Valor en la hoja | Se guardó como |
| --- | --- | --- |
| 448 | `Datos - Limpieza Corridas de Meta` | `Datos - Limpieza / Corridas de Meta` |
| 545, 1634, 1645 | `Asesoria` | `Asesoría` |
| 1076, 1221, 1222, 1225, 1227, 1448, 1474, 1475, 1635 | `Preparación Clase` | `Cursos - Preparación` |
| 1114 | `Datos - Limpieza RFM` | `Datos - Limpieza / RFM` |
| 1442 | `(vacío)` | `Aprendiendo` |
| 1502 | `Datos - Limpieza Creando tablas` | `Datos - Limpieza / Creando tablas` |
| 1546 | `Datos - Limpieza Carga de datos` | `Datos - Limpieza / Carga de datos` |
| 1549 | `Datos - Limpieza Migración de datos` | `Datos - Limpieza / Migración de datos` |
| 1552 | `Datos - Limpieza Carga y corrección de datos` | `Datos - Limpieza / Carga y corrección de datos del sistema viejo` |
| 1554 | `Datos - Limpieza Revisión de los datos y` | `Datos - Limpieza / Revisión de los datos y ajustes` |

Tipos que se añadieron al catálogo porque se usan en `tiempos` y no estaban
en la pestaña TiposActividad: `Edición`, `Personal`.
Se pueden borrar después desde la pestaña «Tablas» si no se quieren en el
desplegable.

### Filas que no se importan

| Fila de la hoja | Motivo | Contenido |
| --- | --- | --- |
| 257 | minutos = 0 (inicio = fin) | `HR · 1 · Administrativa · Cobrar M&M ·  · 2026-02-19 · 11:10:00 · 11:10:00 · 0` |
| 815 | minutos = 0 (inicio = fin) | `HR · 3 · Gerencia · Programa para el turismo ·  · 2026-05-20 · 10:30:00 · 10:30:00 · 0` |
| 919 | minutos = 0 (inicio = fin) | `HR · 24 · Datos - Análisis · Crecimiento de pastas ·  · 2026-06-03 · 15:30:00 · 15:30:00 · 0` |
| 1441 | minutos = 0 (inicio = fin) | `HR · 1 · Aprendiendo · Investigación sobre claude ·  · 2026-09-20 · 11:20:00 · 11:20:00 · 0` |
| 1644 | minutos = 0 (inicio = fin) | `HR · 3 · Esfuerzo ventas · Curso para Ubieta Blanco y Asociados ·  · 2026-10-22 · 10:50:00 · 10:50:00 · 0` |

Las de «minutos = 0» tienen la hora de inicio igual a la de fin: no
representan tiempo trabajado y el esquema exige `minutos > 0`. Si alguna
debe quedar, se carga a mano en la app con una hora distinta.

### Duplicados exactos en la hoja

Hay 19 combinaciones repetidas (39 filas). Se importan tal cual porque la hoja es la fuente de verdad; si
se quieren limpiar, se borran en la app o con SQL.

| Veces | Fecha | Proyecto | Tipo | Actividad | Horas | Minutos |
| --- | --- | --- | --- | --- | --- | --- |
| 2 | 2026-02-06 | 9 | Enseñando | Clase #2 con preparación | 08:00–09:00 | 60 |
| 2 | 2026-02-06 | 1 | Administrativa | Pago seguro vida | 13:00–13:30 | 30 |
| 2 | 2026-02-06 | 23 | Soporte | Compra medicina animales | 13:30–14:20 | 50 |
| 2 | 2026-02-24 | 23 | Soporte | Mirimire | 09:50–10:20 | 30 |
| 2 | 2026-03-17 | 8 | Comunicación | Reunión con Valmore | 10:20–11:00 | 40 |
| 2 | 2026-04-07 | 23 | Soporte | Cambio Aceite Terios | 15:10–16:10 | 60 |
| 2 | 2026-04-10 | 7 | Programación | Carga de boletos | 14:10–16:10 | 120 |
| 3 | 2026-04-17 | 7 | Análisis | Gem Financiero | 08:30–09:00 | 30 |
| 2 | 2026-05-27 | 7 | Programación | Cambios | 19:00–21:20 | 140 |
| 2 | 2026-07-17 | 7 | Programación | Arreglado problema de duplicación | 15:40–17:20 | 100 |
| 2 | 2026-07-21 | 2 | Documentación | Migración a la cuenta de syustembi y documentación | 04:50–05:30 | 40 |
| 2 | 2026-09-10 | 1 | Infraestructura | Compra caucho nuevo por ruptura ambulancia | 09:00–11:10 | 130 |
| 2 | 2026-09-16 | 2 | Gerencia | Yanitza - RRHH - Comité de ventas | 09:00–11:50 | 170 |
| 2 | 2026-11-17 | 2 | Soporte | apoyo a Andrea | 14:30–16:00 | 90 |
| 2 | 2026-11-18 | 1 | Email | Correo y varios | 09:40–10:10 | 30 |
| 2 | 2026-12-02 | 2 | Carga datos | RRHH actualizar funciones e informe mensual | 07:40–08:30 | 50 |
| 2 | 2026-12-07 | 23 | Soporte | Reparción cables bomba de agua cañaveral | 12:20–12:50 | 30 |
| 2 | 2026-12-07 | 23 | Soporte | LLevar a Santiago | 14:40–15:00 | 20 |
| 2 | 2026-12-09 | 21 | Análisis | Inclusión de facturas (notas de entrega) | 14:00–14:30 | 30 |

### Minutos por proyecto: hoja vs. importado

| Proyecto | Hoja | Importado | Coincide |
| --- | --- | --- | --- |
| 1 · Marca Personal | 30210 | 30210 | sí |
| 2 · IESA - Business Intelligence | 15830 | 15830 | sí |
| 3 · Cursos de IA - Inteligencia Artificial | 17720 | 17720 | sí |
| 4 · EGO - Especialización gerencia operaciones | 4080 | 4080 | sí |
| 5 · Ditech Programa con EY | 7120 | 7120 | sí |
| 6 · Diplomados Unimet | 3810 | 3810 | sí |
| 7 · Zumaque - Asesoría | 35180 | 35180 | sí |
| 8 · Helionix | 680 | 680 | sí |
| 9 · Bolpros - Curso de IA | 900 | 900 | sí |
| 10 · Bolsa Valores de El Salvador | 1000 | 1000 | sí |
| 11 · DISAL - Distribuidora Salvador | 70 | 70 | sí |
| 12 · Extraccion info licitaciones par Santiago | 350 | 350 | sí |
| 13 · PAG - La Nueva Era Digital | 1840 | 1840 | sí |
| 14 · Curso y asesoría para FC Laboratorios | 820 | 820 | sí |
| 15 · IA Diplomado Psicologia Positiva | 340 | 340 | sí |
| 16 · 2DLB Curso y asesoría | 3120 | 3120 | sí |
| 17 · Migración de VT a páginas estáticas | 3650 | 3650 | sí |
| 18 · Charatex - Asesoría | 810 | 810 | sí |
| 19 · Brimport - BI e IA | 1720 | 1720 | sí |
| 20 · Cursos Tomados | 100 | 100 | sí |
| 21 · Brimport - Renovación sistema | 3630 | 3630 | sí |
| 22 · GBSB - Escuela de negocios | 530 | 530 | sí |
| 23 · Padres y Familia | 7870 | 7870 | sí |
| 24 · Vendata | 1860 | 1860 | sí |
| 25 · Administración VT | 730 | 730 | sí |
| 26 · Grupo Taras | 190 | 190 | sí |
| 27 · GWT | 30 | 30 | sí |
| 28 · 3DMARKTEK | 20 | 20 | sí |

Todos los proyectos coinciden con la columna «Total Minutos» de la hoja.

## Cómo aplicarlo

1. Supabase → **SQL Editor** → *New query*.
2. Abrir `supabase/datos_reales.sql` en VS Code, copiar todo y pegar.
3. **Run** (Ctrl+Enter). Debe terminar sin error y mostrar las tablas de
   comprobación: `tiempos` = 1991 filas y 144210 minutos.

## Si hay que reimportar

```sql
delete from public.tiempos;
```

y volver a ejecutar `supabase/datos_reales.sql`.
