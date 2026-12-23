/* =====================================================================
   PASO 02.1 — Función auxiliar ufnStock
   ---------------------------------------------------------------------
   Qué hace:   devuelve el stock actual de un producto.
   Para qué:   las pruebas la usan para mostrar "stock antes / después".
   ===================================================================== */
CREATE OR ALTER FUNCTION Proyecto.ufnStock (@ProductID int)
RETURNS int
AS
BEGIN
    RETURN (SELECT Stock FROM Proyecto.Inventario WHERE ProductID = @ProductID);
END;
GO

/* =====================================================================
   PASO 02.2 — usp_CrearPedido (operación principal)
   ---------------------------------------------------------------------
   Qué hace, TODO dentro de UNA transacción:
     1. Descuenta el stock de cada línea
     2. Inserta el encabezado del pedido   (SalesLT.SalesOrderHeader)
     3. Inserta las líneas                 (SalesLT.SalesOrderDetail)
     4. Calcula totales (ITBMS 7 %)
     5. Registra la operación en la auditoría
   Si cualquier paso falla → ROLLBACK de todo (nada queda a medias).

   Patrón usado (recomendado por Microsoft):
     SET XACT_ABORT ON          cualquier error revierte la transacción
     BEGIN TRY ... COMMIT       camino feliz
     BEGIN CATCH                IF XACT_STATE() <> 0 ROLLBACK;
                                registrar error (dbo.uspLogError); THROW;

   Decisión clave: el stock se descuenta con UN SOLO UPDATE con la
   condición "WHERE Stock >= Cantidad". Leer y escribir en la misma
   sentencia evita que dos ventas simultáneas vendan la misma unidad
   (se demuestra en el paso 04).
   @SimularFalla = 1 provoca un error a mitad, solo para pruebas.
   ===================================================================== */
CREATE OR ALTER PROCEDURE Proyecto.usp_CrearPedido
    @CustomerID   int,
    @Lineas       Proyecto.LineaPedido READONLY,
    @SimularFalla bit = 0,                 -- 1 = provoca un error a mitad (para pruebas)
    @SalesOrderID int = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- cualquier error revierte TODA la transacción

    -- Validación barata ANTES de abrir la transacción (no bloquea nada)
    IF NOT EXISTS (SELECT 1 FROM @Lineas)
        THROW 50000, N'El pedido no tiene líneas.', 1;

    DECLARE @nuevo  TABLE (SalesOrderID int);
    DECLARE @numLineas int = (SELECT COUNT(*) FROM @Lineas);

    BEGIN TRY
        BEGIN TRANSACTION;

        /* 1. Descontar stock de forma ATÓMICA:
              el WHERE Stock >= Cantidad se evalúa y actualiza en la misma
              sentencia, con bloqueo de fila. Así dos ventas simultáneas
              no pueden vender la misma unidad (ver 04_concurrencia).      */
        UPDATE i
           SET i.Stock              = i.Stock - l.Cantidad,
               i.FechaActualizacion = SYSUTCDATETIME()
          FROM Proyecto.Inventario AS i
          JOIN @Lineas             AS l ON l.ProductID = i.ProductID
         WHERE i.Stock >= l.Cantidad;

        IF @@ROWCOUNT <> @numLineas
            THROW 50001, N'Stock insuficiente o producto sin inventario.', 1;

        /* 2. Encabezado del pedido */
        INSERT SalesLT.SalesOrderHeader
               (CustomerID, OrderDate, DueDate, Status, OnlineOrderFlag, ShipMethod)
        OUTPUT inserted.SalesOrderID INTO @nuevo
        VALUES (@CustomerID, GETDATE(), DATEADD(DAY, 7, GETDATE()), 1, 1, N'CARGO TRANSPORT 5');

        SELECT @SalesOrderID = SalesOrderID FROM @nuevo;

        /* 3. Líneas, con el precio vigente del producto */
        INSERT SalesLT.SalesOrderDetail
               (SalesOrderID, OrderQty, ProductID, UnitPrice, UnitPriceDiscount)
        SELECT @SalesOrderID, l.Cantidad, l.ProductID, p.ListPrice, 0
          FROM @Lineas AS l
          JOIN SalesLT.Product AS p ON p.ProductID = l.ProductID;

        IF @SimularFalla = 1
            THROW 50002, N'Falla simulada después de insertar el detalle.', 1;

        /* 4. Totales (ITBMS Panamá 7 %) */
        UPDATE h
           SET SubTotal = t.Total,
               TaxAmt   = ROUND(t.Total * 0.07, 2)
          FROM SalesLT.SalesOrderHeader AS h
         CROSS APPLY (SELECT SUM(d.LineTotal) AS Total
                        FROM SalesLT.SalesOrderDetail AS d
                       WHERE d.SalesOrderID = h.SalesOrderID) AS t
         WHERE h.SalesOrderID = @SalesOrderID;

        /* 5. Auditoría dentro de la MISMA transacción */
        INSERT Proyecto.Auditoria (Operacion, Referencia, Detalle)
        VALUES ('CREAR_PEDIDO', @SalesOrderID, CONCAT(@numLineas, N' línea(s), cliente ', @CustomerID));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @SalesOrderID = NULL;
        EXEC dbo.uspLogError;     -- procedimiento que ya trae AdventureWorksLT
        THROW;                    -- re-lanza el error original al que llamó
    END CATCH
END;
GO

/* =====================================================================
   PASO 02.3 — usp_CancelarPedido
   ---------------------------------------------------------------------
   Qué hace, en una transacción:
     1. Marca el pedido como cancelado (Status = 6)
     2. Devuelve al inventario las unidades de cada línea
     3. Registra la operación en la auditoría
   Reglas: solo pedidos creados por este sistema y que no estén ya
   enviados (5) o cancelados (6).
   ===================================================================== */
CREATE OR ALTER PROCEDURE Proyecto.usp_CancelarPedido
    @SalesOrderID int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- Solo pedidos creados por este sistema (los originales no descontaron stock)
    IF NOT EXISTS (SELECT 1 FROM Proyecto.Auditoria
                   WHERE Operacion = 'CREAR_PEDIDO' AND Referencia = @SalesOrderID)
        THROW 50003, N'Solo se pueden cancelar pedidos creados por este sistema.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Status: 5 = enviado, 6 = cancelado (ver dbo.ufnGetSalesOrderStatusText)
        UPDATE SalesLT.SalesOrderHeader
           SET Status = 6, ModifiedDate = GETDATE()
         WHERE SalesOrderID = @SalesOrderID
           AND Status NOT IN (5, 6);

        IF @@ROWCOUNT = 0
            THROW 50004, N'El pedido ya fue enviado o cancelado.', 1;

        UPDATE i
           SET i.Stock              = i.Stock + d.Cantidad,
               i.FechaActualizacion = SYSUTCDATETIME()
          FROM Proyecto.Inventario AS i
          JOIN (SELECT ProductID, SUM(OrderQty) AS Cantidad
                  FROM SalesLT.SalesOrderDetail
                 WHERE SalesOrderID = @SalesOrderID
                 GROUP BY ProductID) AS d
            ON d.ProductID = i.ProductID;

        INSERT Proyecto.Auditoria (Operacion, Referencia, Detalle)
        VALUES ('CANCELAR_PEDIDO', @SalesOrderID, N'Stock devuelto');

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        EXEC dbo.uspLogError;
        THROW;
    END CATCH
END;
GO

/* =====================================================================
   PASO 02.4 — usp_AjustarPrecios (SAVEPOINT)
   ---------------------------------------------------------------------
   Qué hace:   ajusta precios de varias categorías en una transacción.
   Regla:      ningún producto puede quedar por debajo de su costo.
   Cómo:       antes de cada categoría se crea un punto de guardado
               (SAVE TRANSACTION). Si la categoría viola la regla, se
               revierte SOLO esa categoría y se sigue con las demás.
               Al final, COMMIT de lo que sí era válido.
   Detalle técnico: aquí XACT_ABORT va en OFF a propósito; con ON, un
   error deja la transacción "no confirmable" y no se podría volver al
   savepoint.
   ===================================================================== */
CREATE OR ALTER PROCEDURE Proyecto.usp_AjustarPrecios
    @Ajustes Proyecto.AjustePrecio READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @cat int, @pct decimal(6,2), @filas int;

    BEGIN TRANSACTION;

    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT ProductCategoryID, Porcentaje FROM @Ajustes ORDER BY ProductCategoryID;
    OPEN c;
    FETCH NEXT FROM c INTO @cat, @pct;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SAVE TRANSACTION antes_categoria;
        BEGIN TRY
            UPDATE SalesLT.Product
               SET ListPrice    = ROUND(ListPrice * (1 + @pct / 100.0), 2),
                   ModifiedDate = GETDATE()
             WHERE ProductCategoryID = @cat;
            SET @filas = @@ROWCOUNT;

            IF EXISTS (SELECT 1 FROM SalesLT.Product
                        WHERE ProductCategoryID = @cat AND ListPrice < StandardCost)
                THROW 50010, N'Algún producto quedaría por debajo de su costo.', 1;

            INSERT Proyecto.Auditoria (Operacion, Referencia, Detalle)
            VALUES ('AJUSTE_PRECIO', @cat, CONCAT(@pct, N' % aplicado a ', @filas, N' productos'));
        END TRY
        BEGIN CATCH
            IF XACT_STATE() = -1           -- transacción dañada: no hay savepoint posible
            BEGIN
                ROLLBACK TRANSACTION;
                THROW;
            END;
            ROLLBACK TRANSACTION antes_categoria;   -- deshace SOLO esta categoría
            INSERT Proyecto.Auditoria (Operacion, Referencia, Detalle)
            VALUES ('AJUSTE_RECHAZADO', @cat, CONCAT(@pct, N' %: ', ERROR_MESSAGE()));
        END CATCH;

        FETCH NEXT FROM c INTO @cat, @pct;
    END;

    CLOSE c;
    DEALLOCATE c;
    COMMIT TRANSACTION;
END;
GO

/* =====================================================================
   PASO 02.5 — Objetos programables creados
   ===================================================================== */
SELECT SCHEMA_NAME(schema_id) + '.' + name AS objeto, type_desc AS tipo,
       CONVERT(varchar(19), create_date, 120) AS creado_utc
FROM sys.objects
WHERE schema_id = SCHEMA_ID('Proyecto') AND type IN ('P', 'FN')
ORDER BY type_desc, name;
GO
