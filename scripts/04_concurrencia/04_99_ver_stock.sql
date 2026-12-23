/* =====================================================================
   PASO 04 — Resultado (ejecutar DESPUÉS de cada escenario)
   ---------------------------------------------------------------------
   Compara: ¿cuántas sesiones dijeron "VENDÍ"? vs ¿cuántas unidades
   había (1)? Si vendieron 2 y el stock quedó en 0 → se perdió una
   actualización (se vendió una unidad que no existía).
   ===================================================================== */
SELECT i.ProductID, p.Name AS producto, i.Stock AS stock_final,
       CONVERT(varchar(19), i.FechaActualizacion, 120) AS ultima_actualizacion_utc
  FROM Proyecto.Inventario AS i
  JOIN SalesLT.Product AS p ON p.ProductID = i.ProductID
 WHERE i.ProductID = (SELECT MIN(ProductID) FROM Proyecto.Inventario);
