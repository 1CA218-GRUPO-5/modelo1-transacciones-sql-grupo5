/* =====================================================================
   PASO 06.1 — Consulta ANTES del índice
   ---------------------------------------------------------------------
   Consulta típica: productos con precio entre 1000 y 1500.
   No hay índice sobre ListPrice → SQL Server recorre la tabla completa.
   Qué notar:  plan = "Clustered Index Scan" (recorrido completo) y la
               cantidad de páginas leídas.
   Cómo se mide: se lee el plan y las páginas desde las vistas de
   sistema sys.dm_exec_query_stats / sys.dm_exec_text_query_plan.
   ===================================================================== */
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_Proyecto_Product_ListPrice')
    DROP INDEX IX_Proyecto_Product_ListPrice ON SalesLT.Product;
DECLARE @r TABLE (ProductID int, Name nvarchar(50), ListPrice money);
INSERT @r /* MARCA_OPT */
SELECT ProductID, Name, ListPrice
  FROM SalesLT.Product
 WHERE ListPrice BETWEEN 1000 AND 1500;
WITH XMLNAMESPACES (DEFAULT 'http://schemas.microsoft.com/sqlserver/2004/07/showplan')
SELECT TOP (1)
       'ANTES del índice'                AS momento,
       qs.last_logical_reads       AS paginas_leidas,
       qs.last_rows                AS filas,
       (SELECT STRING_AGG(CONCAT(n.op.value('@PhysicalOp', 'varchar(40)'),
                                 ' ' + n.op.value('(./*/Object/@Index)[1]', 'sysname')), N'  →  ')
          FROM qp.query_plan.nodes('//RelOp') AS n(op)) AS plan_de_ejecucion
FROM sys.dm_exec_query_stats AS qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle)    AS st
CROSS APPLY (SELECT TRY_CAST(tqp.query_plan AS xml) AS query_plan   -- plan SOLO de esta sentencia
               FROM sys.dm_exec_text_query_plan(qs.plan_handle, qs.statement_start_offset,
                                                qs.statement_end_offset) AS tqp) AS qp
WHERE SUBSTRING(st.text, qs.statement_start_offset / 2 + 1, 100) LIKE N'%MARCA' + N'_OPT%'
ORDER BY qs.last_execution_time DESC;
GO

/* =====================================================================
   PASO 06.2 — Crear índice cubriente
   ---------------------------------------------------------------------
   Índice por ListPrice que además INCLUYE Name: la consulta encuentra
   todo lo que necesita en el índice y no tiene que volver a la tabla.
   ===================================================================== */
CREATE NONCLUSTERED INDEX IX_Proyecto_Product_ListPrice
    ON SalesLT.Product (ListPrice)
    INCLUDE (Name);

SELECT name AS indice, type_desc AS tipo,
       (SELECT STRING_AGG(COL_NAME(ic.object_id, ic.column_id)
                + CASE WHEN ic.is_included_column = 1 THEN ' (incluida)' ELSE ' (clave)' END, ', ')
          FROM sys.index_columns AS ic
         WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id) AS columnas
FROM sys.indexes AS i
WHERE i.object_id = OBJECT_ID('SalesLT.Product') AND i.name IS NOT NULL
ORDER BY i.index_id;
GO

/* =====================================================================
   PASO 06.3 — La MISMA consulta DESPUÉS del índice
   ---------------------------------------------------------------------
   Qué notar:  plan = "Index Seek [IX_Proyecto_Product_ListPrice]"
               (va directo al rango) y menos páginas leídas.
   Nota honesta: la tabla tiene solo 295 filas, así que la diferencia en
   páginas es pequeña; el cambio de plan (Scan → Seek) es el mismo que en
   una tabla de millones de filas, donde la diferencia es enorme.
   ===================================================================== */DECLARE @r TABLE (ProductID int, Name nvarchar(50), ListPrice money);
INSERT @r /* MARCA_OPT */
SELECT ProductID, Name, ListPrice
  FROM SalesLT.Product
 WHERE ListPrice BETWEEN 1000 AND 1500;
WITH XMLNAMESPACES (DEFAULT 'http://schemas.microsoft.com/sqlserver/2004/07/showplan')
SELECT TOP (1)
       'DESPUÉS del índice'                AS momento,
       qs.last_logical_reads       AS paginas_leidas,
       qs.last_rows                AS filas,
       (SELECT STRING_AGG(CONCAT(n.op.value('@PhysicalOp', 'varchar(40)'),
                                 ' ' + n.op.value('(./*/Object/@Index)[1]', 'sysname')), N'  →  ')
          FROM qp.query_plan.nodes('//RelOp') AS n(op)) AS plan_de_ejecucion
FROM sys.dm_exec_query_stats AS qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle)    AS st
CROSS APPLY (SELECT TRY_CAST(tqp.query_plan AS xml) AS query_plan   -- plan SOLO de esta sentencia
               FROM sys.dm_exec_text_query_plan(qs.plan_handle, qs.statement_start_offset,
                                                qs.statement_end_offset) AS tqp) AS qp
WHERE SUBSTRING(st.text, qs.statement_start_offset / 2 + 1, 100) LIKE N'%MARCA' + N'_OPT%'
ORDER BY qs.last_execution_time DESC;
GO
