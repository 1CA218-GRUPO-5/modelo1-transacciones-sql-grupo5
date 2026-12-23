/* =====================================================================
   E3 — Control OPTIMISTA con aislamiento SNAPSHOT          [SESIÓN A]
   ---------------------------------------------------------------------
   Nadie bloquea al leer: cada sesión trabaja con una "foto" de los datos
   tomada al inicio. Cuando B intenta modificar una fila que A ya cambió
   después de esa foto, SQL Server rechaza a B con el error 3960
   (conflicto de actualización). La aplicación debería reintentar.
   Esperado:   A vende; B es RECHAZADA con error 3960.
   Costo:      hay que programar reintentos.
   ===================================================================== */
SET NOCOUNT ON;
SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
DECLARE @log TABLE (hora time(3), sesion char(1), evento nvarchar(200));
DECLARE @p int = (SELECT MIN(ProductID) FROM Proyecto.Inventario), @s int;

BEGIN TRY
    BEGIN TRANSACTION;
        SELECT @s = Stock FROM Proyecto.Inventario WHERE ProductID = @p;
        INSERT @log VALUES (SYSDATETIME(), 'A', CONCAT(N'leí stock = ', @s, N' (foto SNAPSHOT)'));

        IF @s >= 1
        BEGIN
            WAITFOR DELAY '00:00:10';
            UPDATE Proyecto.Inventario SET Stock = @s - 1 WHERE ProductID = @p;
            INSERT @log VALUES (SYSDATETIME(), 'A', N'VENDÍ 1 unidad');
        END
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    INSERT @log VALUES (SYSDATETIME(), 'A',
        CONCAT(N'RECHAZADA, error ', ERROR_NUMBER(), N': ', LEFT(ERROR_MESSAGE(), 120)));
END CATCH;

SET TRANSACTION ISOLATION LEVEL READ COMMITTED;   -- dejar la pestaña como estaba
SELECT * FROM @log ORDER BY hora;
