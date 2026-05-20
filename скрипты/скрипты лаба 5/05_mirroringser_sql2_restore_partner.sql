-- =============================================
-- ЗАПУСКАТЬ НА: sql2
-- ФАЗА: 5 из 5 - restore bookstore_Mirror и старт mirror partner
-- ЗАВИСИМОСТИ: фаза 4 выполнена, full/log backup лежат в /var/opt/mssql/backup
-- =============================================

USE master;
GO

IF DB_ID(N'bookstore_Mirror') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE bookstore_Mirror SET PARTNER OFF;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    BEGIN TRY
        RESTORE DATABASE bookstore_Mirror WITH RECOVERY;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    ALTER DATABASE bookstore_Mirror SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE bookstore_Mirror;
END;
GO

RESTORE DATABASE bookstore_Mirror
FROM DISK = '/var/opt/mssql/backup/bookstore_Mirror_full.bak'
WITH MOVE N'bookstore_Mirror' TO N'/var/opt/mssql/data/bookstore_Mirror.mdf',
     MOVE N'bookstore_Mirror_log' TO N'/var/opt/mssql/data/bookstore_Mirror_log.ldf',
     NORECOVERY, REPLACE, STATS = 5;
GO

RESTORE LOG bookstore_Mirror
FROM DISK = '/var/opt/mssql/backup/bookstore_Mirror_log.trn'
WITH NORECOVERY, STATS = 5;
GO

ALTER DATABASE bookstore_Mirror
SET PARTNER = 'TCP://sql1.localnet:5022';
GO

SELECT name, state_desc
FROM sys.databases
WHERE name = N'bookstore_Mirror';
GO
