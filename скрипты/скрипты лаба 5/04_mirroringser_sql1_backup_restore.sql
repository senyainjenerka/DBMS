-- =============================================
-- ЗАПУСКАТЬ НА: sql1
-- ФАЗА: 4 из 6 - подготовка bookstore_Mirror из bookstore и backup для mirror
-- ЗАВИСИМОСТИ: фазы 1-3 выполнены; bookstore существует на sql1
-- =============================================

USE master;
GO

IF DB_ID(N'bookstore') IS NULL
    THROW 50000, 'bookstore not found on sql1. Run lab1 first.', 1;
GO

IF DB_ID(N'bookstore_Mirror') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE bookstore_Mirror SET PARTNER OFF;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    ALTER DATABASE bookstore_Mirror SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE bookstore_Mirror;
END;
GO

BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/backup/bookstore_base.bak'
WITH INIT, FORMAT, COMPRESSION, STATS = 5;
GO

RESTORE DATABASE bookstore_Mirror
FROM DISK = '/var/opt/mssql/backup/bookstore_base.bak'
WITH MOVE N'bookstore' TO N'/var/opt/mssql/data/bookstore_Mirror.mdf',
     MOVE N'bookstore_log' TO N'/var/opt/mssql/data/bookstore_Mirror_log.ldf',
     REPLACE, RECOVERY, STATS = 5;
GO

ALTER DATABASE bookstore_Mirror MODIFY FILE (NAME = N'bookstore', NEWNAME = N'bookstore_Mirror');
ALTER DATABASE bookstore_Mirror MODIFY FILE (NAME = N'bookstore_log', NEWNAME = N'bookstore_Mirror_log');
ALTER DATABASE bookstore_Mirror SET RECOVERY FULL;
GO

BACKUP DATABASE bookstore_Mirror
TO DISK = '/var/opt/mssql/backup/bookstore_Mirror_full.bak'
WITH INIT, FORMAT, COMPRESSION, STATS = 5;
GO

BACKUP LOG bookstore_Mirror
TO DISK = '/var/opt/mssql/backup/bookstore_Mirror_log.trn'
WITH INIT, FORMAT, COMPRESSION, STATS = 5;
GO

SELECT name, state_desc, recovery_model_desc
FROM sys.databases
WHERE name = N'bookstore_Mirror';
GO
