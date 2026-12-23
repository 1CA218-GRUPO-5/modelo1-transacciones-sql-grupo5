/* =====================================================================
   PASO 05.1 — Búsqueda de clientes INSEGURA (SQL dinámico concatenado)
   ---------------------------------------------------------------------
   El texto que escribe el usuario se PEGA dentro del SQL. Si el texto
   contiene comillas y código, ese código se ejecuta (inyección SQL).
   Se crea solo para compararla con la versión segura.
   ===================================================================== */
CREATE OR ALTER PROCEDURE Proyecto.usp_BuscarCliente_Inseguro
    @Apellido nvarchar(100)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sql nvarchar(max) =
        N'SELECT CustomerID, FirstName, LastName FROM SalesLT.Customer WHERE LastName = '''
        + @Apellido + N'''';
    EXEC (@sql);
END;
GO

/* =====================================================================
   PASO 05.2 — Búsqueda de clientes SEGURA (parámetro)
   ---------------------------------------------------------------------
   El valor viaja como PARÁMETRO: SQL Server lo trata siempre como dato,
   nunca como código, aunque contenga comillas.
   ===================================================================== */
CREATE OR ALTER PROCEDURE Proyecto.usp_BuscarCliente_Seguro
    @Apellido nvarchar(100)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CustomerID, FirstName, LastName
      FROM SalesLT.Customer
     WHERE LastName = @Apellido;
END;
GO

/* =====================================================================
   PASO 05.3 — Mínimo privilegio: rol "rol_vendedor"
   ---------------------------------------------------------------------
   Qué hace:   crea un rol que SOLO puede ejecutar procedimientos (no
               tiene permisos sobre ninguna tabla) y un usuario de prueba
               sin login (no puede conectarse; solo sirve para probar
               permisos con EXECUTE AS).
   Qué notar:  la tabla muestra que el rol solo tiene EXECUTE. Para usar
               el tipo tabla del pedido también necesita EXECUTE sobre él.
   ===================================================================== */
IF DATABASE_PRINCIPAL_ID('rol_vendedor') IS NULL
    CREATE ROLE rol_vendedor;
IF DATABASE_PRINCIPAL_ID('usr_vendedor_demo') IS NULL
    CREATE USER usr_vendedor_demo WITHOUT LOGIN;
IF IS_ROLEMEMBER('rol_vendedor', 'usr_vendedor_demo') = 0
    ALTER ROLE rol_vendedor ADD MEMBER usr_vendedor_demo;

GRANT EXECUTE ON OBJECT::Proyecto.usp_CrearPedido            TO rol_vendedor;
GRANT EXECUTE ON OBJECT::Proyecto.usp_BuscarCliente_Seguro   TO rol_vendedor;
GRANT EXECUTE ON OBJECT::Proyecto.usp_BuscarCliente_Inseguro TO rol_vendedor;
GRANT EXECUTE ON TYPE::Proyecto.LineaPedido                  TO rol_vendedor;

SELECT USER_NAME(pe.grantee_principal_id) AS rol,
       pe.permission_name                 AS permiso,
       pe.state_desc                      AS estado,
       CASE pe.class
            WHEN 1 THEN OBJECT_SCHEMA_NAME(pe.major_id) + '.' + OBJECT_NAME(pe.major_id)
            WHEN 6 THEN (SELECT SCHEMA_NAME(t.schema_id) + '.' + t.name + ' (tipo)'
                           FROM sys.types AS t WHERE t.user_type_id = pe.major_id)
       END AS sobre,
       (SELECT STRING_AGG(USER_NAME(m.member_principal_id), ', ')
          FROM sys.database_role_members AS m
         WHERE m.role_principal_id = pe.grantee_principal_id) AS miembros
FROM sys.database_permissions AS pe
WHERE pe.grantee_principal_id = DATABASE_PRINCIPAL_ID('rol_vendedor')
ORDER BY sobre;
GO

/* =====================================================================
   CP20 / CP21 — ALTERNATIVA 3: inyección SQL
   ---------------------------------------------------------------------
   Se envía como "apellido" el texto:   x' OR 1=1 --
   Ningún cliente se apellida así, así que lo correcto es 0 resultados.
   Esperado:   versión INSEGURA → devuelve TODOS los clientes (847);
               versión SEGURA   → 0 clientes.
   ===================================================================== */
DECLARE @ataque nvarchar(100) = N'x'' OR 1=1 --';
DECLARE @r TABLE (CustomerID int, FirstName nvarchar(50), LastName nvarchar(50));
DECLARE @res TABLE (caso char(4), version_procedimiento varchar(30), texto_enviado nvarchar(100),
                    clientes_devueltos int, conclusion nvarchar(100));

INSERT @r EXEC Proyecto.usp_BuscarCliente_Inseguro @Apellido = @ataque;
INSERT @res SELECT 'CP20', 'INSEGURA (concatenada)', @ataque, COUNT(*),
                   CASE WHEN COUNT(*) > 0 THEN N'Inyección exitosa: expuso toda la tabla' ELSE N'Sin efecto' END
              FROM @r;

DELETE @r;
INSERT @r EXEC Proyecto.usp_BuscarCliente_Seguro @Apellido = @ataque;
INSERT @res SELECT 'CP21', 'SEGURA (parámetro)', @ataque, COUNT(*),
                   CASE WHEN COUNT(*) > 0 THEN N'Inyección exitosa' ELSE N'El ataque se trató como texto' END
              FROM @r;

SELECT * FROM @res;
GO

/* =====================================================================
   CP22 a CP26 — Probando los permisos del vendedor
   ---------------------------------------------------------------------
   EXECUTE AS: durante el bloque, la base nos trata como usr_vendedor_demo.
   Esperado:
     CP22 leer tabla de clientes            → DENEGADO (229)
     CP23 modificar el inventario           → DENEGADO (229)
     CP24 crear pedido con el procedimiento → PERMITIDO
     CP25 búsqueda INSEGURA (SQL dinámico)  → DENEGADO: el SQL dinámico no
          hereda los permisos del procedimiento (se rompe la "cadena de
          propiedad"); otra razón para no usarlo
     CP26 búsqueda SEGURA                   → PERMITIDO
   ===================================================================== */
DECLARE @res TABLE (caso char(4), accion nvarchar(80), resultado nvarchar(200));
DECLARE @r TABLE (CustomerID int, FirstName nvarchar(50), LastName nvarchar(50));
DECLARE @p int, @cliente int, @pedido int, @n int, @l Proyecto.LineaPedido;
-- se calculan ANTES de cambiar de usuario (el vendedor no puede leer tablas)
SELECT @p = ProductID FROM Proyecto.Inventario ORDER BY ProductID OFFSET 2 ROWS FETCH NEXT 1 ROWS ONLY;
SELECT @cliente = MIN(CustomerID) FROM SalesLT.SalesOrderHeader;
INSERT @l VALUES (@p, 1);

EXECUTE AS USER = 'usr_vendedor_demo';

BEGIN TRY
    SET @n = (SELECT COUNT(*) FROM SalesLT.Customer);
    INSERT @res VALUES ('CP22', N'SELECT directo a SalesLT.Customer', N'PERMITIDO (no esperado)');
END TRY
BEGIN CATCH
    INSERT @res VALUES ('CP22', N'SELECT directo a SalesLT.Customer', CONCAT(N'DENEGADO, error ', ERROR_NUMBER()));
END CATCH;

BEGIN TRY
    UPDATE Proyecto.Inventario SET Stock = 9999 WHERE ProductID = @p;
    INSERT @res VALUES ('CP23', N'UPDATE directo a Proyecto.Inventario', N'PERMITIDO (no esperado)');
END TRY
BEGIN CATCH
    INSERT @res VALUES ('CP23', N'UPDATE directo a Proyecto.Inventario', CONCAT(N'DENEGADO, error ', ERROR_NUMBER()));
END CATCH;

BEGIN TRY
    EXEC Proyecto.usp_CrearPedido @CustomerID = @cliente, @Lineas = @l, @SalesOrderID = @pedido OUTPUT;
    INSERT @res VALUES ('CP24', N'EXEC usp_CrearPedido', CONCAT(N'PERMITIDO: pedido ', @pedido));
END TRY
BEGIN CATCH
    INSERT @res VALUES ('CP24', N'EXEC usp_CrearPedido', CONCAT(N'error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()));
END CATCH;

BEGIN TRY
    INSERT @r EXEC Proyecto.usp_BuscarCliente_Inseguro @Apellido = N'Smith';
    INSERT @res VALUES ('CP25', N'EXEC usp_BuscarCliente_Inseguro (SQL dinámico)', N'PERMITIDO');
END TRY
BEGIN CATCH
    INSERT @res VALUES ('CP25', N'EXEC usp_BuscarCliente_Inseguro (SQL dinámico)',
                        CONCAT(N'DENEGADO, error ', ERROR_NUMBER(), N': el SQL dinámico no hereda permisos'));
END CATCH;

BEGIN TRY
    DELETE @r;
    INSERT @r EXEC Proyecto.usp_BuscarCliente_Seguro @Apellido = N'Smith';
    INSERT @res VALUES ('CP26', N'EXEC usp_BuscarCliente_Seguro', CONCAT(N'PERMITIDO: ', (SELECT COUNT(*) FROM @r), N' cliente(s) Smith'));
END TRY
BEGIN CATCH
    INSERT @res VALUES ('CP26', N'EXEC usp_BuscarCliente_Seguro', CONCAT(N'error ', ERROR_NUMBER()));
END CATCH;

REVERT;

SELECT caso, 'usr_vendedor_demo' AS ejecutado_como, accion, resultado FROM @res;
GO
