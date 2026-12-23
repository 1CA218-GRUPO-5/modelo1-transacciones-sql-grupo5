/* =====================================================================
   E2 — Control PESIMISTA con UPDLOCK                       [SESIÓN A]
   ---------------------------------------------------------------------
   Igual que E1, pero la lectura pide un bloqueo de actualización
   (WITH (UPDLOCK, ROWLOCK)). La sesión B queda ESPERANDO hasta que A
   confirma; cuando por fin lee, ve stock 0 y no vende.
   Esperado:   A vende; B espera ~10 s y luego dice "sin stock".
   Costo:      la segunda sesión espera (menos concurrencia).
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @log TABLE (hora time(3), sesion char(1), evento nvarchar(200));
DECLARE @p int = (SELECT MIN(ProductID) FROM Proyecto.Inventario), @s int;

BEGIN TRANSACTION;
    INSERT @log VALUES (SYSDATETIME(), 'A', N'pido bloqueo de la fila...');
    SELECT @s = Stock FROM Proyecto.Inventario WITH (UPDLOCK, ROWLOCK) WHERE ProductID = @p;
    INSERT @log VALUES (SYSDATETIME(), 'A', CONCAT(N'obtuve el bloqueo, leí stock = ', @s));

    IF @s >= 1
    BEGIN
        WAITFOR DELAY '00:00:10';
        UPDATE Proyecto.Inventario SET Stock = @s - 1 WHERE ProductID = @p;
        INSERT @log VALUES (SYSDATETIME(), 'A', N'VENDÍ 1 unidad');
    END
    ELSE INSERT @log VALUES (SYSDATETIME(), 'A', N'sin stock, no vendo');
COMMIT TRANSACTION;

SELECT * FROM @log ORDER BY hora;
