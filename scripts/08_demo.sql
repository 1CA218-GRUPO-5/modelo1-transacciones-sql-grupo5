/* =====================================================================
   PASO 08.1 — DEMOSTRACIÓN: el ciclo completo en una sola ejecución
   ---------------------------------------------------------------------
     1. Pedido válido de 3 unidades   → COMMIT   (stock baja 3)
     2. Pedido de 500 unidades        → ROLLBACK (stock no cambia)
     3. Falla a mitad del pedido      → ROLLBACK (no queda pedido a medias)
     4. Cancelación del pedido 1      → COMMIT   (stock vuelve)
   Cada fila de la tabla es un paso, con el stock después de ese paso.
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @pasos TABLE (paso int, operacion nvarchar(60), resultado nvarchar(200),
                      stock_despues int, pedidos_totales int);
DECLARE @p int, @cliente int, @pedido int, @demo int, @l Proyecto.LineaPedido;
SELECT @p = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 3 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

INSERT @pasos SELECT 0, CONCAT(N'Estado inicial (producto ', @p, N')'), N'—',
                     Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;

-- 1
INSERT @l VALUES (@p, 3);
BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SalesOrderID = @demo OUTPUT;
    INSERT @pasos SELECT 1, N'Pedido válido de 3 unidades', CONCAT(N'COMMIT → pedido ', @demo),
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END TRY
BEGIN CATCH
    INSERT @pasos SELECT 1, N'Pedido válido de 3 unidades', CONCAT(N'ERROR: ', ERROR_MESSAGE()),
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END CATCH;

-- 2
DELETE @l; INSERT @l VALUES (@p, 500);
BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SalesOrderID = @pedido OUTPUT;
    INSERT @pasos SELECT 2, N'Pedido de 500 unidades', N'COMMIT (no esperado)',
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END TRY
BEGIN CATCH
    INSERT @pasos SELECT 2, N'Pedido de 500 unidades', CONCAT(N'ROLLBACK → ', ERROR_MESSAGE()),
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END CATCH;

-- 3
DELETE @l; INSERT @l VALUES (@p, 1);
BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SimularFalla = 1,
                                  @SalesOrderID = @pedido OUTPUT;
    INSERT @pasos SELECT 3, N'Pedido con falla a mitad', N'COMMIT (no esperado)',
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END TRY
BEGIN CATCH
    INSERT @pasos SELECT 3, N'Pedido con falla a mitad', CONCAT(N'ROLLBACK → ', ERROR_MESSAGE()),
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END CATCH;

-- 4
BEGIN TRY
    EXEC Proyecto.usp_CancelarPedido @SalesOrderID = @demo;
    INSERT @pasos SELECT 4, CONCAT(N'Cancelar pedido ', @demo), N'COMMIT → stock devuelto',
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END TRY
BEGIN CATCH
    INSERT @pasos SELECT 4, CONCAT(N'Cancelar pedido ', @demo), CONCAT(N'ERROR: ', ERROR_MESSAGE()),
                         Proyecto.ufnStock(@p), COUNT(*) FROM SalesLT.SalesOrderHeader;
END CATCH;

SELECT * FROM @pasos ORDER BY paso;
GO

/* =====================================================================
   PASO 08.2 — DEMOSTRACIÓN: lo que quedó registrado
   ---------------------------------------------------------------------
   Solo las operaciones confirmadas (COMMIT) aparecen en la auditoría:
   los pedidos revertidos no dejaron rastro, porque la auditoría se
   escribe DENTRO de la misma transacción.
   ===================================================================== */
SELECT TOP (6)
       CONVERT(varchar(19), Fecha AT TIME ZONE 'UTC' AT TIME ZONE 'SA Pacific Standard Time', 120) AS fecha_panama,
       Usuario, Operacion, Referencia, Detalle
FROM Proyecto.Auditoria
ORDER BY AuditoriaID DESC;
GO
