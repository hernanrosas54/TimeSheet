-- =====================================================================
-- Control de Tiempo · datos mínimos para probar la app en Supabase
-- =====================================================================
-- No es una migración: es un archivo de apoyo para la primera prueba.
-- Pégalo en el editor SQL de Supabase *después* de aplicar 0001 → 0005 y
-- cambia los valores de ejemplo por los tuyos. Se puede repetir sin
-- duplicar nada (todo usa "on conflict do nothing").
--
-- Nota: los correos de usuarios son obligatorios por el esquema (CHECK),
-- aunque la app ya no los use para identificarse; el código de 2 letras es
-- lo que se escribe en la pantalla de identificación.
-- =====================================================================

-- 1) Tu usuario (codigo: 2 letras A-Z, en mayúsculas).
insert into public.usuarios (codigo, email1, nombre)
values ('HR', 'hernan@ejemplo.com', 'Hernan Rosas')
on conflict (codigo) do nothing;

-- 2) Un cliente y un proyecto activo para poder registrar tiempo.
insert into public.clientes (numero, nombre)
values ('1', 'Cliente de prueba')
on conflict (numero) do nothing;

insert into public.proyectos (numero, nombre, numero_cliente, activo, fecha_creacion)
values ('15', 'Proyecto de prueba', '1', true, current_date)
on conflict (numero) do nothing;

-- 3) Tipos de actividad (la app los ofrece en el desplegable).
insert into public.tipos_actividad (tipo)
values ('Programacion'), ('Analisis')
on conflict (tipo) do nothing;

-- 4) Comprobación rápida de lo insertado.
select codigo, nombre from public.usuarios;
select numero, nombre, activo from public.proyectos;
select tipo from public.tipos_actividad;
