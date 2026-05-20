--2
USE master;
GO

RESTORE DATABASE bookstore
FROM DISK = '/var/opt/mssql/backup/LS_Init.bak'
WITH STANDBY = '/var/opt/mssql/backup/undo.ldf',
MOVE 'bookstore' TO '/var/opt/mssql/data/bookstore.mdf',
MOVE 'bookstore_log' TO '/var/opt/mssql/data/bookstore_log.ldf';
GO

--4

USE master;
GO
DECLARE @LS_SecondaryId AS uniqueidentifier;
DECLARE @LS_CopyJobId AS uniqueidentifier;
DECLARE @LS_RestoreJobId AS uniqueidentifier;

EXEC sp_add_log_shipping_secondary_primary
    @primary_server = N'sql1.localnet',
    @primary_database = N'bookstore',
    @backup_source_directory = N'/var/opt/mssql/backup',
    @backup_destination_directory = N'/var/opt/mssql/backup',
    @copy_job_name = N'LSCopy_sql1_bookstore',
    @restore_job_name = N'LSRestore_sql1_bookstore',
    @file_retention_period = 4320,
    @copy_job_id = @LS_CopyJobId OUTPUT,
    @restore_job_id = @LS_RestoreJobId OUTPUT,
    @secondary_id = @LS_SecondaryId OUTPUT;

EXEC sp_add_log_shipping_secondary_database
    @secondary_database = N'bookstore',
    @primary_server = N'sql1.localnet',
    @primary_database = N'bookstore',
    @restore_delay = 0,
    @restore_mode = 1,
    @disconnect_users = 1,
    @restore_threshold = 45;

EXEC msdb.dbo.sp_add_jobschedule @job_id = @LS_CopyJobId, @name = N'LSCopySchedule', @freq_type = 4, @freq_interval = 1, @freq_subday_type = 4, @freq_subday_interval = 5;
EXEC msdb.dbo.sp_add_jobschedule @job_id = @LS_RestoreJobId, @name = N'LSRestoreSchedule', @freq_type = 4, @freq_interval = 1, @freq_subday_type = 4, @freq_subday_interval = 5;
EXEC msdb.dbo.sp_update_job @job_id = @LS_CopyJobId, @enabled = 1;
EXEC msdb.dbo.sp_update_job @job_id = @LS_RestoreJobId, @enabled = 1;
GO


--6
USE bookstore;

EXEC msdb.dbo.sp_start_job N'LSCopy_sql1_bookstore';


EXEC msdb.dbo.sp_start_job N'LSRestore_sql1_bookstore';


SELECT * FROM bookstore.dbo.LSTest;


USE master;
RESTORE DATABASE bookstore WITH RECOVERY;
