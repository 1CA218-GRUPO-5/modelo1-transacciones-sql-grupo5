/* =====================================================================
   E5 — La solución implementada: usp_CrearPedido           [SESIÓN B]
   ---------------------------------------------------------------------
   Dos clientes compran la última unidad usando el procedimiento.
   El descuento es UNA sentencia atómica (UPDATE ... WHERE Stock >= n):
   leer y escribir ocurre junto, con bloqueo de fila.
   Esperado:   una sesión COMPRA; la otra recibe "Stock insuficiente".
               Sin esperas de 10 s, sin reintentos, sin unidades
               vendidas de más.
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @log TABLE (hora time(3), sesion char(1), evento nvarchar(200));
DECLARE @p int = (SELECT MIN(ProductID) FROM Proyecto.Inventario),
        @cliente int = (SELECT MIN(CustomerID) FROM SalesLT.SalesOrderHeader),
        @pedido int, @l Proyecto.LineaPedido;
INSERT @l VALUES (@p, 1);

BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SalesOrderID = @pedido OUTPUT;
    INSERT @log VALUES (SYSDATETIME(), 'B', CONCAT(N'COMPRÓ: pedido ', @pedido));
END TRY
BEGIN CATCH
    INSERT @log VALUES (SYSDATETIME(), 'B',
        CONCAT(N'Rechazada, error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()));
END CATCH;

SELECT * FROM @log ORDER BY hora;
