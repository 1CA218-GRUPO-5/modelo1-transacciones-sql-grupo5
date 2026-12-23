/* =====================================================================
   PASO 07.1 — C1 — Jerarquía de categorías (CTE recursiva)
   ---------------------------------------------------------------------
   Recorre la jerarquía categoría → subcategoría con una CTE que se llama a sí misma.
   ===================================================================== */
WITH arbol AS (
    SELECT ProductCategoryID, Name, ParentProductCategoryID,
           0 AS nivel, CAST(Name AS nvarchar(200)) AS ruta
      FROM SalesLT.ProductCategory
     WHERE ParentProductCategoryID IS NULL
    UNION ALL
    SELECT c.ProductCategoryID, c.Name, c.ParentProductCategoryID,
           a.nivel + 1, CAST(a.ruta + N' > ' + c.Name AS nvarchar(200))
      FROM SalesLT.ProductCategory AS c
      JOIN arbol AS a ON c.ParentProductCategoryID = a.ProductCategoryID
)
SELECT TOP (12) nivel, ruta FROM arbol ORDER BY ruta;
GO

/* =====================================================================
   PASO 07.2 — C2 — Top 3 productos por categoría padre según ingresos
   ---------------------------------------------------------------------
   ROW_NUMBER() numera los productos dentro de cada categoría; SUM() OVER calcula el % de la categoría sin GROUP BY extra.
   ===================================================================== */
WITH ventas AS (
    SELECT cp.Name AS categoria, p.Name AS producto,
           SUM(d.LineTotal) AS ingresos
      FROM SalesLT.SalesOrderDetail AS d
      JOIN SalesLT.Product          AS p  ON p.ProductID = d.ProductID
      JOIN SalesLT.ProductCategory  AS c  ON c.ProductCategoryID = p.ProductCategoryID
      JOIN SalesLT.ProductCategory  AS cp ON cp.ProductCategoryID = c.ParentProductCategoryID
     GROUP BY cp.Name, p.Name
), ranking AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY categoria ORDER BY ingresos DESC) AS puesto,
           CAST(100.0 * ingresos / SUM(ingresos) OVER (PARTITION BY categoria) AS decimal(5,1)) AS pct_categoria
      FROM ventas
)
SELECT categoria, puesto, producto, CAST(ingresos AS decimal(12,2)) AS ingresos, pct_categoria
  FROM ranking
 WHERE puesto <= 3
 ORDER BY categoria, puesto;
GO

/* =====================================================================
   PASO 07.3 — C3 — Pedidos por cliente con acumulado y diferencia vs. pedido anterior
   ---------------------------------------------------------------------
   SUM() OVER (ORDER BY ...) da el acumulado por cliente; LAG() compara cada pedido con el anterior del mismo cliente.
   ===================================================================== */
SELECT TOP (10)
       h.CustomerID,
       h.SalesOrderID,
       CAST(h.OrderDate AS date)                                        AS fecha,
       CAST(h.TotalDue AS decimal(12,2))                                AS total,
       CAST(SUM(h.TotalDue) OVER (PARTITION BY h.CustomerID ORDER BY h.OrderDate, h.SalesOrderID
                                  ROWS UNBOUNDED PRECEDING) AS decimal(12,2)) AS acumulado,
       CAST(h.TotalDue - LAG(h.TotalDue) OVER (PARTITION BY h.CustomerID ORDER BY h.OrderDate, h.SalesOrderID)
            AS decimal(12,2))                                           AS vs_anterior
  FROM SalesLT.SalesOrderHeader AS h
 WHERE h.CustomerID IN (SELECT CustomerID FROM SalesLT.SalesOrderHeader
                         GROUP BY CustomerID HAVING COUNT(*) > 1)
 ORDER BY h.CustomerID, h.OrderDate, h.SalesOrderID;
GO

/* =====================================================================
   PASO 07.4 — C4 — Productos por reabastecer, priorizados por cuánto se venden
   ---------------------------------------------------------------------
   Cruza inventario con demanda histórica y prioriza con DENSE_RANK() qué reabastecer primero.
   ===================================================================== */
WITH demanda AS (
    SELECT ProductID, SUM(OrderQty) AS unidades_vendidas
      FROM SalesLT.SalesOrderDetail GROUP BY ProductID
)
SELECT TOP (10)
       i.ProductID, p.Name AS producto, i.Stock, i.StockMinimo,
       ISNULL(d.unidades_vendidas, 0) AS unidades_vendidas,
       DENSE_RANK() OVER (ORDER BY ISNULL(d.unidades_vendidas, 0) DESC) AS prioridad
  FROM Proyecto.Inventario AS i
  JOIN SalesLT.Product     AS p ON p.ProductID = i.ProductID
  LEFT JOIN demanda        AS d ON d.ProductID = i.ProductID
 WHERE i.Stock <= i.StockMinimo + 10
 ORDER BY prioridad, i.Stock;
GO

/* =====================================================================
   PASO 07.5 — C5 — Bitácora del proyecto (UTC → hora de Panamá)
   ---------------------------------------------------------------------
   Bitácora de todo lo hecho por el proyecto, convertida de UTC a hora de Panamá con AT TIME ZONE.
   ===================================================================== */
SELECT TOP (15)
       CONVERT(varchar(19), Fecha AT TIME ZONE 'UTC' AT TIME ZONE 'SA Pacific Standard Time', 120) AS fecha_panama,
       Usuario, Operacion, Referencia, Detalle
  FROM Proyecto.Auditoria
 ORDER BY AuditoriaID DESC;
GO
