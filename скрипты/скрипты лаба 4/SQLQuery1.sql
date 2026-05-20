USE master;
GO

-- сначала делаем backup bookstore если его ещё нет
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.backupset
WHERE database_name = 'bookstore'
AND type = 'D'
AND backup_finish_date > DATEADD(day, -1, GETDATE()))
BEGIN
BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/backup/bookstore_base.bak'
WITH INIT, FORMAT, COMPRESSION;
END
GO

-- затем restore из этого backup
RESTORE DATABASE ProjectDB_Lab4
FROM DISK = '/var/opt/mssql/backup/bookstore_base.bak'
WITH MOVE N'bookstore' TO N'/var/opt/mssql/data/ProjectDB_Lab4.mdf',
MOVE N'bookstore_log' TO N'/var/opt/mssql/data/ProjectDB_Lab4_log.ldf',
REPLACE, RECOVERY, STATS = 5;
GO

ALTER DATABASE ProjectDB_Lab4 SET RECOVERY FULL;
GO

BACKUP DATABASE ProjectDB_Lab4
TO DISK = '/var/opt/mssql/backup/ProjectDB_Lab4_FULL.bak'
WITH FORMAT, INIT, COMPRESSION, STATS = 10;
GO

BACKUP LOG ProjectDB_Lab4
TO DISK = '/var/opt/mssql/backup/ProjectDB_Lab4_LOG_Init.trn'
WITH FORMAT, INIT, COMPRESSION, STATS = 10;
GO

SELECT
name, recovery_model_desc
FROM sys.databases
WHERE name = 'ProjectDB_Lab4';
