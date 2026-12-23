/* =====================================================================
   PASO 99.1 — LIMPIEZA (solo al terminar el curso)
   ---------------------------------------------------------------------
   Borra los pedidos de prueba, restaura los precios originales y borra
   los errores registrados durante las pruebas. Todo o nada.
   ===================================================================== */
SET XACT_ABORT ON;
DECLARE @inicio datetime2 = (SELECT MIN(Fecha) FROM Proyecto.Auditoria);
DECLARE @pedidos TABLE (SalesOrderID int PRIMARY KEY);
DECLARE @res TABLE (accion nvarchar(60), filas int);

BEGIN TRANSACTION;
    INSERT @pedidos SELECT DISTINCT Referencia FROM Proyecto.Auditoria WHERE Operacion = 'CREAR_PEDIDO';

    DELETE d FROM SalesLT.SalesOrderDetail d JOIN @pedidos p ON p.SalesOrderID = d.SalesOrderID;
    INSERT @res VALUES (N'Líneas de pedido de prueba borradas', @@ROWCOUNT);
    DELETE h FROM SalesLT.SalesOrderHeader h JOIN @pedidos p ON p.SalesOrderID = h.SalesOrderID;
    INSERT @res VALUES (N'Pedidos de prueba borrados', @@ROWCOUNT);

    UPDATE p SET ListPrice = o.ListPrice
      FROM SalesLT.Product p JOIN Proyecto.PrecioOriginal o ON o.ProductID = p.ProductID
     WHERE p.ListPrice <> o.ListPrice;
    INSERT @res VALUES (N'Precios restaurados', @@ROWCOUNT);

    DELETE FROM dbo.ErrorLog WHERE ErrorTime >= @inicio;
    INSERT @res VALUES (N'Errores de prueba borrados', @@ROWCOUNT);
COMMIT TRANSACTION;

SELECT * FROM @res;
GO

/* =====================================================================
   PASO 99.2 — LIMPIEZA: índice, usuario y rol
   ===================================================================== */
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_Proyecto_Product_ListPrice')
    DROP INDEX IX_Proyecto_Product_ListPrice ON SalesLT.Product;
IF DATABASE_PRINCIPAL_ID('usr_vendedor_demo') IS NOT NULL
BEGIN
    ALTER ROLE rol_vendedor DROP MEMBER usr_vendedor_demo;
    DROP USER usr_vendedor_demo;
END;
IF DATABASE_PRINCIPAL_ID('rol_vendedor') IS NOT NULL
    DROP ROLE rol_vendedor;

SELECT N'Índice, usuario y rol eliminados' AS resultado;
GO

/* =====================================================================
   PASO 99.3 — LIMPIEZA: objetos y esquema Proyecto
   ===================================================================== */
DROP PROCEDURE IF EXISTS Proyecto.usp_CrearPedido, Proyecto.usp_CancelarPedido,
                         Proyecto.usp_AjustarPrecios, Proyecto.usp_BuscarCliente_Inseguro,
                         Proyecto.usp_BuscarCliente_Seguro;
DROP FUNCTION IF EXISTS Proyecto.ufnStock;
DROP TABLE    IF EXISTS Proyecto.Inventario, Proyecto.Auditoria, Proyecto.PrecioOriginal;
DROP TYPE     IF EXISTS Proyecto.LineaPedido;
DROP TYPE     IF EXISTS Proyecto.AjustePrecio;
DROP SCHEMA   IF EXISTS Proyecto;

SELECT CASE WHEN SCHEMA_ID('Proyecto') IS NULL THEN N'Base restaurada: el esquema Proyecto ya no existe'
            ELSE N'Quedó algo pendiente' END AS resultado;
GO
