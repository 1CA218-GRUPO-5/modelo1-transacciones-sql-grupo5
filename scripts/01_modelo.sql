/* =====================================================================
   PASO 01.1 — Entorno de trabajo
   ---------------------------------------------------------------------
   Qué hace:   muestra la base, el usuario y los niveles de aislamiento.
   Qué notar:  Azure SQL trae RCSI activado (las lecturas usan versiones
               de fila y no bloquean) y permite SNAPSHOT. Ambos se usan
               en el paso 04 (concurrencia).
   ===================================================================== */
SELECT  DB_NAME()                                       AS base,
        SUSER_SNAME()                                   AS usuario,
        CAST(SERVERPROPERTY('Edition') AS nvarchar(60)) AS edicion,
        d.is_read_committed_snapshot_on                 AS rcsi_activo,
        d.snapshot_isolation_state_desc                 AS snapshot_permitido
FROM sys.databases AS d
WHERE d.name = DB_NAME();
GO

/* =====================================================================
   PASO 01.2 — Esquema propio "Proyecto"
   ---------------------------------------------------------------------
   Qué hace:   crea un esquema separado para todo lo nuevo.
   Por qué:    no se modifican las tablas originales de AdventureWorksLT
               y al final se puede borrar todo limpiamente.
   ===================================================================== */
IF SCHEMA_ID('Proyecto') IS NULL
    EXEC ('CREATE SCHEMA Proyecto AUTHORIZATION dbo');

SELECT name AS esquema, USER_NAME(principal_id) AS propietario
FROM sys.schemas
WHERE name IN ('Proyecto', 'SalesLT');
GO

/* =====================================================================
   PASO 01.3 — Tablas del modelo derivado
   ---------------------------------------------------------------------
   Qué hace:
     Inventario      stock por producto. AdventureWorksLT no tiene
                     inventario; lo agregamos para tener operaciones que
                     SÍ necesitan transacciones (vender = bajar stock).
     Auditoria       bitácora de cada operación.
     PrecioOriginal  respaldo de precios para poder restaurarlos.
   Qué notar:  la tabla resultado lista las reglas de integridad:
               PK, FK hacia SalesLT.Product y CHECK (Stock >= 0).
   ===================================================================== */
IF OBJECT_ID('Proyecto.Inventario') IS NULL
CREATE TABLE Proyecto.Inventario
(
    ProductID           int          NOT NULL CONSTRAINT PK_Inventario PRIMARY KEY,
    Stock               int          NOT NULL CONSTRAINT CK_Inventario_Stock CHECK (Stock >= 0),
    StockMinimo         int          NOT NULL CONSTRAINT DF_Inventario_StockMinimo DEFAULT (5),
    FechaActualizacion  datetime2(0) NOT NULL CONSTRAINT DF_Inventario_Fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT FK_Inventario_Product FOREIGN KEY (ProductID) REFERENCES SalesLT.Product (ProductID)
);

IF OBJECT_ID('Proyecto.Auditoria') IS NULL
CREATE TABLE Proyecto.Auditoria
(
    AuditoriaID  int IDENTITY(1,1) NOT NULL CONSTRAINT PK_Auditoria PRIMARY KEY,
    Fecha        datetime2(3)  NOT NULL CONSTRAINT DF_Auditoria_Fecha   DEFAULT (SYSUTCDATETIME()),
    Usuario      sysname       NOT NULL CONSTRAINT DF_Auditoria_Usuario DEFAULT (USER_NAME()),
    Operacion    varchar(40)   NOT NULL,
    Referencia   int           NULL,
    Detalle      nvarchar(400) NULL
);

IF OBJECT_ID('Proyecto.PrecioOriginal') IS NULL
    SELECT ProductID, ListPrice INTO Proyecto.PrecioOriginal FROM SalesLT.Product;

SELECT t.name AS tabla, r.restriccion, r.tipo, r.regla
FROM (
        SELECT parent_object_id, name AS restriccion, 'CHECK' AS tipo, definition AS regla
          FROM sys.check_constraints
  UNION ALL
        SELECT parent_object_id, name, 'FOREIGN KEY',
               N'referencia a ' + OBJECT_SCHEMA_NAME(referenced_object_id) + N'.' + OBJECT_NAME(referenced_object_id)
          FROM sys.foreign_keys
  UNION ALL
        SELECT parent_object_id, name, 'PRIMARY KEY', NULL
          FROM sys.key_constraints WHERE type = 'PK'
  UNION ALL
        SELECT parent_object_id, name, 'DEFAULT', definition
          FROM sys.default_constraints
     ) AS r
JOIN sys.tables AS t ON t.object_id = r.parent_object_id
WHERE t.schema_id = SCHEMA_ID('Proyecto')
ORDER BY t.name, r.tipo;
GO

/* =====================================================================
   PASO 01.4 — Tipos tabla (Table-Valued Parameters)
   ---------------------------------------------------------------------
   Qué hace:   define tipos para enviar VARIAS líneas a un procedimiento
               en una sola llamada (un pedido = varias líneas).
   Qué notar:  el tipo ya valida: un producto por línea (PRIMARY KEY) y
               cantidad mayor que cero (CHECK). Se prueba en CP06.
   ===================================================================== */
IF TYPE_ID('Proyecto.LineaPedido') IS NULL
CREATE TYPE Proyecto.LineaPedido AS TABLE
(
    ProductID int      NOT NULL PRIMARY KEY,
    Cantidad  smallint NOT NULL CHECK (Cantidad > 0)
);

IF TYPE_ID('Proyecto.AjustePrecio') IS NULL
CREATE TYPE Proyecto.AjustePrecio AS TABLE
(
    ProductCategoryID int          NOT NULL PRIMARY KEY,
    Porcentaje        decimal(6,2) NOT NULL      -- 5.00 = +5 %
);

SELECT SCHEMA_NAME(tt.schema_id) + '.' + tt.name AS tipo_tabla,
       c.name AS columna, TYPE_NAME(c.user_type_id) AS tipo_dato
FROM sys.table_types AS tt
JOIN sys.columns AS c ON c.object_id = tt.type_table_object_id
WHERE tt.schema_id = SCHEMA_ID('Proyecto')
ORDER BY tipo_tabla, c.column_id;
GO

/* =====================================================================
   PASO 01.5 — Carga del inventario con MERGE
   ---------------------------------------------------------------------
   Qué hace:   sincroniza el inventario con los productos que se siguen
               vendiendo, en UNA sola sentencia:
                 producto nuevo         → INSERT
                 producto ya cargado    → UPDATE
                 producto descontinuado → DELETE
   Qué notar:  la primera vez todo sale como INSERT; si se vuelve a
               ejecutar, sale como UPDATE (el script es repetible).
               Stock fijo entre 10 y 50 para que las pruebas se repitan.
   ===================================================================== */
DECLARE @acciones TABLE (accion nvarchar(10));

MERGE Proyecto.Inventario AS destino
USING (SELECT ProductID, Stock = 10 + ProductID % 41
         FROM SalesLT.Product
        WHERE SellEndDate IS NULL AND DiscontinuedDate IS NULL) AS origen
   ON destino.ProductID = origen.ProductID
WHEN NOT MATCHED BY TARGET THEN INSERT (ProductID, Stock) VALUES (origen.ProductID, origen.Stock)
WHEN MATCHED               THEN UPDATE SET Stock = origen.Stock, FechaActualizacion = SYSUTCDATETIME()
WHEN NOT MATCHED BY SOURCE THEN DELETE
OUTPUT $action INTO @acciones;

INSERT Proyecto.Auditoria (Operacion, Detalle)
SELECT 'CARGA_INVENTARIO', CONCAT(COUNT(*), N' filas procesadas con MERGE') FROM @acciones;

SELECT accion, COUNT(*) AS filas FROM @acciones GROUP BY accion;
GO

/* =====================================================================
   PASO 01.6 — Inventario cargado
   ---------------------------------------------------------------------
   Qué notar:  los primeros productos se reservan para las pruebas:
               1º → concurrencia (paso 04), 2º y 3º → pruebas (paso 03),
               4º → demostración final.
   ===================================================================== */
SELECT TOP (8)
       i.ProductID, p.Name AS producto, i.Stock, i.StockMinimo,
       CASE ROW_NUMBER() OVER (ORDER BY i.ProductID)
            WHEN 1 THEN 'concurrencia (04)'
            WHEN 2 THEN 'pruebas (03)'
            WHEN 3 THEN 'pruebas (03)'
            WHEN 4 THEN 'demostración'
            ELSE '' END AS uso_en_el_proyecto
FROM Proyecto.Inventario AS i
JOIN SalesLT.Product     AS p ON p.ProductID = i.ProductID
ORDER BY i.ProductID;
GO
