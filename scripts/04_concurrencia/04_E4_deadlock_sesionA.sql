/* =====================================================================
   E4 — Interbloqueo (deadlock)                             [SESIÓN A]
   ---------------------------------------------------------------------
   Sesión A bloquea el producto 1 y luego pide el 2.
   Sesión B bloquea el producto 2 y luego pide el 1.
   Cada una espera a la otra para siempre → SQL Server detecta el ciclo,
   elige una VÍCTIMA (error 1205) y la revierte para que la otra termine.
   Esperado:   una sesión "terminé OK", la otra "VÍCTIMA, error 1205".
   Prevención: acceder a las filas siempre en el MISMO orden. Por eso
   usp_CrearPedido descuenta todo el inventario en una sola sentencia.
   (No necesita 04_00_preparar_stock_1.)
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @log TABLE (hora time(3), sesion char(1), evento nvarchar(200));
DECLARE @p1 int, @p2 int, @primero int, @segundo int;
SELECT @p1 = MIN(ProductID) FROM Proyecto.Inventario;
SELECT @p2 = MIN(ProductID) FROM Proyecto.Inventario WHERE ProductID > @p1;
SELECT @primero = @p1, @segundo = @p2;

BEGIN TRY
    BEGIN TRANSACTION;
        UPDATE Proyecto.Inventario SET Stock = Stock + 0 WHERE ProductID = @primero;
        INSERT @log VALUES (SYSDATETIME(), 'A', CONCAT(N'bloqueé el producto ', @primero));
        WAITFOR DELAY '00:00:10';
        INSERT @log VALUES (SYSDATETIME(), 'A', CONCAT(N'pido el producto ', @segundo, N'...'));
        UPDATE Proyecto.Inventario SET Stock = Stock + 0 WHERE ProductID = @segundo;
    COMMIT TRANSACTION;
    INSERT @log VALUES (SYSDATETIME(), 'A', N'terminé OK');
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    INSERT @log VALUES (SYSDATETIME(), 'A',
        CONCAT(N'VÍCTIMA, error ', ERROR_NUMBER(), N': ', LEFT(ERROR_MESSAGE(), 100)));
END CATCH;

SELECT * FROM @log ORDER BY hora;
