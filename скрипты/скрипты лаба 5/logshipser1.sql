--1
USE master;
GO

RESTORE DATABASE bookstore
FROM DISK = '/var/opt/mssql/backup/bookstore_base.bak'
WITH RECOVERY, REPLACE,
MOVE 'bookstore' TO '/var/opt/mssql/data/bookstore.mdf',
MOVE 'bookstore_log' TO '/var/opt/mssql/data/bookstore_log.ldf';
GO

ALTER DATABASE bookstore SET RECOVERY FULL;
GO

BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/backup/LS_Init.bak' WITH FORMAT, INIT;
GO

--3
USE master;
GO
DECLARE @LS_BackupJobId AS uniqueidentifier;
DECLARE @LS_PrimaryId AS uniqueidentifier;

EXEC sp_add_log_shipping_primary_database
    @database = N'bookstore',
    @backup_directory = N'/var/opt/mssql/backup',
    @backup_share = N'/var/opt/mssql/backup',
    @backup_job_name = N'LSBackup_bookstore',
    @backup_retention_period = 4320,
    @backup_job_id = @LS_BackupJobId OUTPUT,
    @primary_id = @LS_PrimaryId OUTPUT,
    @overwrite = 1;

EXEC msdb.dbo.sp_add_jobschedule @job_id = @LS_BackupJobId, @name = N'LSBackupSchedule', @freq_type = 4, @freq_interval = 1, @freq_subday_type = 4, @freq_subday_interval = 5;
EXEC msdb.dbo.sp_update_job @job_id = @LS_BackupJobId, @enabled = 1;
GO


--5
USE bookstore;

IF OBJECT_ID(N'dbo.LSTest', N'U') IS NULL
    CREATE TABLE dbo.LSTest (ID INT);

INSERT INTO dbo.LSTest(ID) VALUES (1);
SELECT * FROM LSTest;

EXEC msdb.dbo.sp_start_job N'LSBackup_bookstore';
