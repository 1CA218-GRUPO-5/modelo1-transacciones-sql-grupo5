/* =====================================================================
   CP01 — Pedido válido → COMMIT
   ---------------------------------------------------------------------
   Qué hace:   pide 2 unidades del producto 1 y 1 unidad del producto 2.
   Esperado:   se crea el pedido y el stock baja en ambos productos
               (2 y 1 unidades respectivamente).
   ===================================================================== */
DECLARE @p1 int, @p2 int, @cliente int;
SELECT @p1 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @p2 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

DECLARE @pedido int, @a1 int, @a2 int, @resultado nvarchar(400), @l Proyecto.LineaPedido;
SELECT @a1 = Proyecto.ufnStock(@p1), @a2 = Proyecto.ufnStock(@p2);

INSERT @l VALUES (@p1, 2), (@p2, 1);
BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SalesOrderID = @pedido OUTPUT;
    SET @resultado = CONCAT(N'COMMIT: pedido ', @pedido, N' creado');
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'ERROR ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH;

SELECT 'CP01' AS caso, @resultado AS resultado,
       v.producto, v.cantidad, v.stock_antes, Proyecto.ufnStock(v.producto) AS stock_despues,
       (SELECT TotalDue FROM SalesLT.SalesOrderHeader WHERE SalesOrderID = @pedido) AS total_pedido
FROM (VALUES (@p1, 2, @a1), (@p2, 1, @a2)) AS v(producto, cantidad, stock_antes);
GO

/* =====================================================================
   CP02 — Stock insuficiente → ROLLBACK
   ---------------------------------------------------------------------
   Qué hace:   pide 999 unidades (más de lo que hay).
   Esperado:   error 50001 "Stock insuficiente" y el stock NO cambia.
   ===================================================================== */
DECLARE @p1 int, @p2 int, @cliente int;
SELECT @p1 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @p2 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

DECLARE @pedido int, @a1 int = Proyecto.ufnStock(@p1), @resultado nvarchar(400), @l Proyecto.LineaPedido;

INSERT @l VALUES (@p1, 999);
BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SalesOrderID = @pedido OUTPUT;
    SET @resultado = N'COMMIT (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'ROLLBACK → error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH;

SELECT 'CP02' AS caso, @resultado AS resultado, @p1 AS producto,
       @a1 AS stock_antes, Proyecto.ufnStock(@p1) AS stock_despues;
GO

/* =====================================================================
   CP03 — Cliente inexistente → falla la FK → ROLLBACK
   ---------------------------------------------------------------------
   Qué hace:   pedido para el cliente -1 (no existe).
   Lo interesante: el procedimiento YA descontó el stock (paso 1) cuando
   falla la FK del encabezado (paso 2). El ROLLBACK debe devolverlo.
   Esperado:   error 547 (FOREIGN KEY) y el stock queda igual que antes.
   ===================================================================== */
DECLARE @p1 int, @p2 int, @cliente int;
SELECT @p1 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @p2 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

DECLARE @pedido int, @a1 int = Proyecto.ufnStock(@p1), @resultado nvarchar(400), @l Proyecto.LineaPedido;

INSERT @l VALUES (@p1, 1);
BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = -1, @Lineas = @l, @SalesOrderID = @pedido OUTPUT;
    SET @resultado = N'COMMIT (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'ROLLBACK → error ', ERROR_NUMBER(), N': ', LEFT(ERROR_MESSAGE(), 110));
END CATCH;

SELECT 'CP03' AS caso, @resultado AS resultado, @p1 AS producto,
       @a1 AS stock_antes, Proyecto.ufnStock(@p1) AS stock_despues;
GO

/* =====================================================================
   CP04 — Falla a mitad de la transacción → ROLLBACK total
   ---------------------------------------------------------------------
   Qué hace:   pedido válido con @SimularFalla = 1: el error ocurre
               DESPUÉS de descontar stock, insertar encabezado y detalle.
   Esperado:   error 50002; no queda pedido "a medias" (la cantidad de
               pedidos no cambia) y el stock no cambia.
   ===================================================================== */
DECLARE @p1 int, @p2 int, @cliente int;
SELECT @p1 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @p2 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

DECLARE @pedido int, @a1 int = Proyecto.ufnStock(@p1), @resultado nvarchar(400), @l Proyecto.LineaPedido,
        @pedidosAntes int = (SELECT COUNT(*) FROM SalesLT.SalesOrderHeader);

INSERT @l VALUES (@p1, 1);
BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SimularFalla = 1,
                                  @SalesOrderID = @pedido OUTPUT;
    SET @resultado = N'COMMIT (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'ROLLBACK → error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH;

SELECT 'CP04' AS caso, @resultado AS resultado,
       @pedidosAntes AS pedidos_antes, (SELECT COUNT(*) FROM SalesLT.SalesOrderHeader) AS pedidos_despues,
       @a1 AS stock_antes, Proyecto.ufnStock(@p1) AS stock_despues;
GO

/* =====================================================================
   CP05 — Pedido sin líneas → rechazado ANTES de la transacción
   ---------------------------------------------------------------------
   Qué hace:   llama al procedimiento con la lista de líneas vacía.
   Esperado:   error 50000. La validación ocurre antes de BEGIN TRAN,
               así no se bloquea nada por una petición inválida.
   ===================================================================== */
DECLARE @p1 int, @p2 int, @cliente int;
SELECT @p1 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @p2 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

DECLARE @pedido int, @resultado nvarchar(400), @l Proyecto.LineaPedido;   -- @l queda vacía

BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SalesOrderID = @pedido OUTPUT;
    SET @resultado = N'COMMIT (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'Rechazado → error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH;

SELECT 'CP05' AS caso, @resultado AS resultado;
GO

/* =====================================================================
   CP06 — Cantidad 0 → la rechaza el tipo tabla
   ---------------------------------------------------------------------
   Qué hace:   intenta agregar una línea con cantidad 0.
   Esperado:   error 547 (CHECK del tipo Proyecto.LineaPedido). El dato
               inválido ni siquiera llega al procedimiento.
   ===================================================================== */
DECLARE @p1 int, @p2 int, @cliente int;
SELECT @p1 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @p2 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

DECLARE @resultado nvarchar(400), @l Proyecto.LineaPedido;

BEGIN TRY
    INSERT @l VALUES (@p1, 0);
    SET @resultado = N'Aceptado (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'Rechazado → error ', ERROR_NUMBER(), N': ', LEFT(ERROR_MESSAGE(), 110));
END CATCH;

SELECT 'CP06' AS caso, @resultado AS resultado;
GO

/* =====================================================================
   CP07 — Stock negativo → CHECK de la tabla
   ---------------------------------------------------------------------
   Qué hace:   UPDATE directo dejando el stock en -5.
   Esperado:   error 547 (CK_Inventario_Stock). La regla vive en la base,
               así que se cumple aunque alguien no use el procedimiento.
   ===================================================================== */
DECLARE @p1 int, @p2 int, @cliente int;
SELECT @p1 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @p2 = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;

DECLARE @resultado nvarchar(400), @a1 int = Proyecto.ufnStock(@p1);

BEGIN TRY
    UPDATE Proyecto.Inventario SET Stock = -5 WHERE ProductID = @p1;
    SET @resultado = N'Aceptado (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'Rechazado → error ', ERROR_NUMBER(), N': ', LEFT(ERROR_MESSAGE(), 110));
END CATCH;

SELECT 'CP07' AS caso, @resultado AS resultado, @p1 AS producto,
       @a1 AS stock_antes, Proyecto.ufnStock(@p1) AS stock_despues;
GO

/* =====================================================================
   CP08 — Inventario de un producto que no existe → FK
   ---------------------------------------------------------------------
   Qué hace:   inserta stock para el producto -1.
   Esperado:   error 547 (FK_Inventario_Product).
   ===================================================================== */
DECLARE @resultado nvarchar(400);

BEGIN TRY
    INSERT Proyecto.Inventario (ProductID, Stock) VALUES (-1, 10);
    SET @resultado = N'Aceptado (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'Rechazado → error ', ERROR_NUMBER(), N': ', LEFT(ERROR_MESSAGE(), 110));
END CATCH;

SELECT 'CP08' AS caso, @resultado AS resultado;
GO

/* =====================================================================
   CP09 — Cancelar el pedido de CP01 → stock devuelto
   ---------------------------------------------------------------------
   Qué hace:   cancela el último pedido creado por el sistema.
   Esperado:   estado "Cancelled" y el stock de cada producto sube en la
               cantidad del pedido.
   ===================================================================== */
DECLARE @pedido int, @resultado nvarchar(400);
DECLARE @antes TABLE (producto int, cantidad int, stock_antes int);

SELECT TOP (1) @pedido = a.Referencia
  FROM Proyecto.Auditoria AS a
 WHERE a.Operacion = 'CREAR_PEDIDO'
   AND NOT EXISTS (SELECT 1 FROM Proyecto.Auditoria AS c
                    WHERE c.Operacion = 'CANCELAR_PEDIDO' AND c.Referencia = a.Referencia)
 ORDER BY a.AuditoriaID DESC;

INSERT @antes
SELECT ProductID, OrderQty, Proyecto.ufnStock(ProductID)
  FROM SalesLT.SalesOrderDetail WHERE SalesOrderID = @pedido;

BEGIN TRY
    EXEC Proyecto.usp_CancelarPedido @SalesOrderID = @pedido;
    SET @resultado = N'COMMIT: pedido cancelado';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'ERROR ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH;

SELECT 'CP09' AS caso, @pedido AS pedido, @resultado AS resultado,
       dbo.ufnGetSalesOrderStatusText(h.Status) AS estado,
       a.producto, a.cantidad AS unidades_devueltas,
       a.stock_antes, Proyecto.ufnStock(a.producto) AS stock_despues
  FROM @antes AS a
 CROSS JOIN SalesLT.SalesOrderHeader AS h
 WHERE h.SalesOrderID = @pedido;
GO

/* =====================================================================
   CP10 — Cancelar otra vez el mismo pedido
   ---------------------------------------------------------------------
   Esperado:   error 50004 "ya fue enviado o cancelado". El stock no se
               devuelve dos veces.
   ===================================================================== */
DECLARE @pedido int, @resultado nvarchar(400);
SELECT TOP (1) @pedido = Referencia FROM Proyecto.Auditoria
 WHERE Operacion = 'CANCELAR_PEDIDO' ORDER BY AuditoriaID DESC;

BEGIN TRY
    EXEC Proyecto.usp_CancelarPedido @SalesOrderID = @pedido;
    SET @resultado = N'COMMIT (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'Rechazado → error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH;

SELECT 'CP10' AS caso, @pedido AS pedido, @resultado AS resultado;
GO

/* =====================================================================
   CP11 — Cancelar un pedido ORIGINAL de AdventureWorks
   ---------------------------------------------------------------------
   Por qué se bloquea: esos pedidos nunca descontaron stock de nuestro
   inventario; cancelarlos "devolvería" unidades que nunca salieron.
   Esperado:   error 50003.
   ===================================================================== */
-- Un pedido ORIGINAL: el de número más bajo que NO creó este sistema
-- (los pedidos de las pruebas tienen números bajos, 13, 16..., así que
--  MIN(SalesOrderID) a secas tomaba uno propio ya cancelado → error 50004).
DECLARE @pedido int = (SELECT MIN(h.SalesOrderID) FROM SalesLT.SalesOrderHeader AS h
                        WHERE NOT EXISTS (SELECT 1 FROM Proyecto.Auditoria AS a
                                           WHERE a.Operacion = 'CREAR_PEDIDO'
                                             AND a.Referencia = h.SalesOrderID)),
        @resultado nvarchar(400);

BEGIN TRY
    EXEC Proyecto.usp_CancelarPedido @SalesOrderID = @pedido;
    SET @resultado = N'COMMIT (no esperado)';
END TRY
BEGIN CATCH
    SET @resultado = CONCAT(N'Rechazado → error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH;

SELECT 'CP11' AS caso, @pedido AS pedido, @resultado AS resultado;
GO

/* =====================================================================
   CP12 — SAVEPOINT: commit parcial controlado
   ---------------------------------------------------------------------
   Qué hace:   en UNA transacción ajusta dos categorías:
                 categoría 1: +5 %   (válido)
                 categoría 2: -95 %  (dejaría precios bajo el costo)
   Esperado:   la categoría 1 sube 5 %; la categoría 2 vuelve a su
               savepoint y queda IGUAL. Ambas quedan en la auditoría.
   ===================================================================== */
DECLARE @cat1 int, @cat2 int, @a Proyecto.AjustePrecio;
DECLARE @antes TABLE (categoria int, precio_promedio decimal(10,2));

SELECT @cat1 = ProductCategoryID FROM SalesLT.Product GROUP BY ProductCategoryID
 ORDER BY ProductCategoryID OFFSET 0 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cat2 = ProductCategoryID FROM SalesLT.Product GROUP BY ProductCategoryID
 ORDER BY ProductCategoryID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;

INSERT @antes SELECT ProductCategoryID, AVG(ListPrice)
  FROM SalesLT.Product WHERE ProductCategoryID IN (@cat1, @cat2) GROUP BY ProductCategoryID;

INSERT @a VALUES (@cat1, 5.00), (@cat2, -95.00);
EXEC Proyecto.usp_AjustarPrecios @Ajustes = @a;

SELECT 'CP12' AS caso, b.categoria, c.Name AS nombre_categoria,
       b.precio_promedio AS precio_prom_antes,
       CAST(AVG(p.ListPrice) AS decimal(10,2)) AS precio_prom_despues,
       (SELECT TOP (1) CONCAT(Operacion, N': ', Detalle) FROM Proyecto.Auditoria
         WHERE Referencia = b.categoria AND Operacion IN ('AJUSTE_PRECIO', 'AJUSTE_RECHAZADO')
         ORDER BY AuditoriaID DESC) AS auditoria
  FROM @antes AS b
  JOIN SalesLT.Product         AS p ON p.ProductCategoryID = b.categoria
  JOIN SalesLT.ProductCategory AS c ON c.ProductCategoryID = b.categoria
 GROUP BY b.categoria, c.Name, b.precio_promedio;
GO

/* =====================================================================
   CP13 (parte A) — ALTERNATIVA 1: transacción SIN XACT_ABORT y sin TRY
   ---------------------------------------------------------------------
   Qué hace:   paso 1 inserta en la auditoría; paso 2 viola el CHECK.
   Qué pasa:   SQL Server cancela SOLO la sentencia que falló; la
               transacción sigue viva y el COMMIT guarda el paso 1.
   Esperado:   el editor muestra el error 547 en rojo (es intencional).
               Ejecutar luego la parte B para ver la inconsistencia.
   ===================================================================== */
SET XACT_ABORT OFF;
DECLARE @p int;
SELECT @p = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;

BEGIN TRANSACTION;
    INSERT Proyecto.Auditoria (Operacion, Detalle) VALUES ('DEMO_XACT_OFF', N'paso 1 de 2');
    UPDATE Proyecto.Inventario SET Stock = -1 WHERE ProductID = @p;   -- paso 2: falla
COMMIT TRANSACTION;
GO

/* =====================================================================
   CP13 (parte B) — ¿Quedó guardado el paso 1?
   ---------------------------------------------------------------------
   Esperado:   1 fila → INCONSISTENCIA: se guardó media operación.
   ===================================================================== */
SELECT 'CP13' AS caso, 'sin XACT_ABORT' AS alternativa,
       COUNT(*) AS filas_del_paso_1_guardadas,
       CASE WHEN COUNT(*) > 0 THEN N'Inconsistente: quedó media operación'
            ELSE N'Consistente' END AS conclusion
FROM Proyecto.Auditoria WHERE Operacion = 'DEMO_XACT_OFF';
GO

/* =====================================================================
   CP14 (parte A) — Misma transacción CON XACT_ABORT ON
   ---------------------------------------------------------------------
   Qué pasa:   el error del paso 2 revierte TODA la transacción y detiene
               el lote; el COMMIT nunca se ejecuta.
   Esperado:   error 547 en rojo (intencional). Luego ejecutar la parte B.
   ===================================================================== */
SET XACT_ABORT ON;
DECLARE @p int;
SELECT @p = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY;

BEGIN TRANSACTION;
    INSERT Proyecto.Auditoria (Operacion, Detalle) VALUES ('DEMO_XACT_ON', N'paso 1 de 2');
    UPDATE Proyecto.Inventario SET Stock = -1 WHERE ProductID = @p;   -- paso 2: falla
COMMIT TRANSACTION;
GO

/* =====================================================================
   CP14 (parte B) — ¿Quedó guardado el paso 1?
   ---------------------------------------------------------------------
   Esperado:   0 filas → CONSISTENTE: todo o nada.
   Conclusión de la comparación: por eso los procedimientos usan
   XACT_ABORT ON + TRY/CATCH (además permite registrar el error).
   ===================================================================== */
SET XACT_ABORT OFF;
SELECT 'CP14' AS caso, 'con XACT_ABORT ON' AS alternativa,
       COUNT(*) AS filas_del_paso_1_guardadas,
       CASE WHEN COUNT(*) > 0 THEN N'Inconsistente: quedó media operación'
            ELSE N'Consistente: todo o nada' END AS conclusion
FROM Proyecto.Auditoria WHERE Operacion = 'DEMO_XACT_ON';
GO

/* =====================================================================
   Errores registrados durante las pruebas
   ---------------------------------------------------------------------
   Qué muestra: cada CATCH de los procedimientos llamó a dbo.uspLogError
   (procedimiento que ya trae AdventureWorksLT), dejando rastro de cada
   transacción revertida.
   ===================================================================== */
SELECT ErrorLogID, CONVERT(varchar(19), ErrorTime, 120) AS hora_utc,
       ErrorNumber, ErrorProcedure, LEFT(ErrorMessage, 90) AS mensaje
FROM dbo.ErrorLog
ORDER BY ErrorLogID;
GO
