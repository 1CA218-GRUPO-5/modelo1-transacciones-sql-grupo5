/* =====================================================================
   PASO 04 — Preparación (ejecutar ANTES de E1, E2, E3 y E5)
   ---------------------------------------------------------------------
   Deja 1 sola unidad del producto reservado para concurrencia: dos
   clientes van a intentar comprar esa última unidad al mismo tiempo.

   CÓMO SE EJECUTA CADA ESCENARIO:
     1. Abrir el Query Editor en DOS pestañas del navegador (A y B)
     2. Ejecutar esta preparación
     3. Pestaña A: ejecutar ..._sesionA.sql
     4. Antes de 5 segundos, pestaña B: ejecutar ..._sesionB.sql
     5. Esperar a que ambas terminen (~10-15 s) y comparar las tablas
     6. Ejecutar 04_99_ver_stock.sql
   ===================================================================== */
UPDATE Proyecto.Inventario SET Stock = 1
 WHERE ProductID = (SELECT MIN(ProductID) FROM Proyecto.Inventario);

SELECT i.ProductID, p.Name AS producto, i.Stock AS stock_disponible
  FROM Proyecto.Inventario AS i
  JOIN SalesLT.Product AS p ON p.ProductID = i.ProductID
 WHERE i.ProductID = (SELECT MIN(ProductID) FROM Proyecto.Inventario);
