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
RESTORE DATABASE ProjectDB_Lab2
FROM DISK = '/var/opt/mssql/backup/bookstore_base.bak'
WITH MOVE N'bookstore' TO N'/var/opt/mssql/data/ProjectDB_Lab2.mdf',
MOVE N'bookstore_log' TO N'/var/opt/mssql/data/ProjectDB_Lab2_log.ldf',
REPLACE, RECOVERY, STATS = 5;
GO
