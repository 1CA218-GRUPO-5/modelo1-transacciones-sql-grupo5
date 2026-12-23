/* =====================================================================
   E1 — Actualización perdida (lost update): el ANTIPATRÓN   [SESIÓN A]
   ---------------------------------------------------------------------
   Queda 1 unidad. Cada sesión: lee el stock en una variable, "procesa
   el pago" 10 s y luego escribe  Stock = valor_leído - 1.
   Como Azure SQL usa versiones de fila (RCSI), la lectura no bloquea:
   ambas leen 1, ambas venden, y el stock queda en 0.
   Esperado:   las DOS sesiones dicen "VENDÍ" → se vendió 2 veces la
               misma unidad.
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @log TABLE (hora time(3), sesion char(1), evento nvarchar(200));
DECLARE @p int = (SELECT MIN(ProductID) FROM Proyecto.Inventario), @s int;

BEGIN TRANSACTION;
    SELECT @s = Stock FROM Proyecto.Inventario WHERE ProductID = @p;
    INSERT @log VALUES (SYSDATETIME(), 'A', CONCAT(N'leí stock = ', @s));

    IF @s >= 1
    BEGIN
        WAITFOR DELAY '00:00:10';                                -- "procesando el pago"
        UPDATE Proyecto.Inventario SET Stock = @s - 1 WHERE ProductID = @p;
        INSERT @log VALUES (SYSDATETIME(), 'A', CONCAT(N'VENDÍ 1 unidad (escribí stock = ', @s - 1, N')'));
    END
    ELSE INSERT @log VALUES (SYSDATETIME(), 'A', N'sin stock, no vendo');
COMMIT TRANSACTION;

SELECT * FROM @log ORDER BY hora;
