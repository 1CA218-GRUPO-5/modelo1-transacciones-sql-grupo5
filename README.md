README
 · MD
# Ingeniería de Transacciones SQL Avanzadas en Azure SQL Database
 
Proyecto del curso **Sistemas de Bases de Datos Avanzadas (1CA218)**, Maestría en Analítica de Datos, Facultad de Ingeniería de Sistemas Computacionales, Universidad Tecnológica de Panamá (UTP), 2026.
 
**Modelo 1 de la propuesta de trabajo:** diseño, programación y validación de transacciones SQL avanzadas en un entorno cloud.
 
## Integrantes (Grupo 5)
 
- Javier Martinez
- Ricardo Hernandez
- Ricardo Vargas
- Félix Otero
 
Facilitador: Boris Landero
 
## Descripción
 
Solución transaccional de pedidos e inventario construida sobre la base de muestra **AdventureWorksLT** **Azure SQL Database**. Se agrega un esquema propio, `ops`, que aplica:
 
- **Integridad:** restricciones `CHECK`, claves primarias y foráneas, columna calculada.
- **Consistencia y atomicidad:** transacciones con `BEGIN TRANSACTION`, `COMMIT`, `ROLLBACK`, `TRY...CATCH`, `SET XACT_ABORT ON` y `THROW`.
- **Concurrencia:** lectura sucia, lectura no repetible, lectura fantasma, actualización perdida e interbloqueo, con cuatro variantes comparadas (ingenua, pesimista, optimista y atómica).
- **Seguridad:** mínimo privilegio con un rol y un usuario que solo pueden ejecutar procedimientos.
- **Optimización:** medición del efecto de un índice con `SET STATISTICS IO/TIME`.
