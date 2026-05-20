BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/data/bookstore_full.bak'
WITH INIT, FORMAT, NAME = 'Full Backup';


BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/data/bookstore_diff.bak'
WITH DIFFERENTIAL, NAME = 'Diff Backup';


BACKUP LOG bookstore
TO DISK = '/var/opt/mssql/data/bookstore_log.trn'
WITH NAME = 'Log Backup';

USE msdb;
GO

IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'Full_Backup_Job')
    EXEC dbo.sp_delete_job @job_name = N'Full_Backup_Job';
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'Diff_Backup_Job')
    EXEC dbo.sp_delete_job @job_name = N'Diff_Backup_Job';
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'Log_Backup_Job')
    EXEC dbo.sp_delete_job @job_name = N'Log_Backup_Job';
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'CheckDB_Job')
    EXEC dbo.sp_delete_job @job_name = N'CheckDB_Job';
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'Index_Maintenance_Job')
    EXEC dbo.sp_delete_job @job_name = N'Index_Maintenance_Job';
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'Statistics_Job')
    EXEC dbo.sp_delete_job @job_name = N'Statistics_Job';

IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'Daily_Full_Backup')
    EXEC dbo.sp_delete_schedule @schedule_name = N'Daily_Full_Backup', @force_delete = 1;
IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'Diff_Backup_Schedule')
    EXEC dbo.sp_delete_schedule @schedule_name = N'Diff_Backup_Schedule', @force_delete = 1;
IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'Log_Backup_Schedule')
    EXEC dbo.sp_delete_schedule @schedule_name = N'Log_Backup_Schedule', @force_delete = 1;
IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'CheckDB_Schedule')
    EXEC dbo.sp_delete_schedule @schedule_name = N'CheckDB_Schedule', @force_delete = 1;
IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'Index_Schedule')
    EXEC dbo.sp_delete_schedule @schedule_name = N'Index_Schedule', @force_delete = 1;
IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'Stats_Schedule')
    EXEC dbo.sp_delete_schedule @schedule_name = N'Stats_Schedule', @force_delete = 1;
GO

USE bookstore;
DBCC CHECKDB('bookstore');



ALTER INDEX ALL ON books REORGANIZE;

ALTER INDEX ALL ON books REBUILD;

UPDATE STATISTICS books;



BACKUP DATABASE master
TO DISK = '/var/opt/mssql/data/master.bak';

BACKUP DATABASE msdb
TO DISK = '/var/opt/mssql/data/msdb.bak';

BACKUP DATABASE model
TO DISK = '/var/opt/mssql/data/model.bak';



--full
EXEC msdb.dbo.sp_add_job
    @job_name = 'Full_Backup_Job';


EXEC msdb.dbo.sp_add_jobstep
    @job_name = 'Full_Backup_Job',
    @step_name = 'Backup Step',
    @subsystem = 'TSQL',
    @command = '
    BACKUP DATABASE bookstore
    TO DISK = ''/var/opt/mssql/data/bookstore_full.bak''
    WITH INIT;
    ';

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = 'Daily_Full_Backup',
    @freq_type = 4,
    @freq_interval = 1;

EXEC msdb.dbo.sp_attach_schedule
    @job_name = 'Full_Backup_Job',
    @schedule_name = 'Daily_Full_Backup';

EXEC msdb.dbo.sp_add_jobserver
    @job_name = 'Full_Backup_Job';


--diff
EXEC msdb.dbo.sp_add_job @job_name = 'Diff_Backup_Job';

EXEC msdb.dbo.sp_add_jobstep
    @job_name = 'Diff_Backup_Job',
    @step_name = 'Diff Backup Step',
    @subsystem = 'TSQL',
    @command = '
    BACKUP DATABASE bookstore
    TO DISK = ''/var/opt/mssql/data/bookstore_diff.bak''
    WITH DIFFERENTIAL;
    ';

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = 'Diff_Backup_Schedule',
    @freq_type = 4,
    @freq_interval = 1;

EXEC msdb.dbo.sp_attach_schedule
    @job_name = 'Diff_Backup_Job',
    @schedule_name = 'Diff_Backup_Schedule';

EXEC msdb.dbo.sp_add_jobserver
    @job_name = 'Diff_Backup_Job';




--log
EXEC msdb.dbo.sp_add_job @job_name = 'Log_Backup_Job';

EXEC msdb.dbo.sp_add_jobstep
    @job_name = 'Log_Backup_Job',
    @step_name = 'Log Backup Step',
    @subsystem = 'TSQL',
    @command = '
    BACKUP LOG bookstore
    TO DISK = ''/var/opt/mssql/data/bookstore_log.trn'';
    ';

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = 'Log_Backup_Schedule',
    @freq_type = 4,
    @freq_interval = 1;

EXEC msdb.dbo.sp_attach_schedule
    @job_name = 'Log_Backup_Job',
    @schedule_name = 'Log_Backup_Schedule';

EXEC msdb.dbo.sp_add_jobserver
    @job_name = 'Log_Backup_Job';



--checkdb
EXEC msdb.dbo.sp_add_job @job_name = 'CheckDB_Job';

EXEC msdb.dbo.sp_add_jobstep
    @job_name = 'CheckDB_Job',
    @step_name = 'CheckDB Step',
    @subsystem = 'TSQL',
    @command = '
    DBCC CHECKDB (''bookstore'');
    ';

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = 'CheckDB_Schedule',
    @freq_type = 4,
    @freq_interval = 1;

EXEC msdb.dbo.sp_attach_schedule
    @job_name = 'CheckDB_Job',
    @schedule_name = 'CheckDB_Schedule';

EXEC msdb.dbo.sp_add_jobserver
    @job_name = 'CheckDB_Job';



--index
EXEC msdb.dbo.sp_add_job @job_name = 'Index_Maintenance_Job';

EXEC msdb.dbo.sp_add_jobstep
    @job_name = 'Index_Maintenance_Job',
    @step_name = 'Index Step',
    @subsystem = 'TSQL',
    @command = '
    ALTER INDEX ALL ON books REBUILD;
    ';

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = 'Index_Schedule',
    @freq_type = 4,
    @freq_interval = 1;

EXEC msdb.dbo.sp_attach_schedule
    @job_name = 'Index_Maintenance_Job',
    @schedule_name = 'Index_Schedule';

EXEC msdb.dbo.sp_add_jobserver
    @job_name = 'Index_Maintenance_Job';



--statistics
EXEC msdb.dbo.sp_add_job @job_name = 'Statistics_Job';

EXEC msdb.dbo.sp_add_jobstep
    @job_name = 'Statistics_Job',
    @step_name = 'Update Stats Step',
    @subsystem = 'TSQL',
    @command = '
    EXEC sp_updatestats;
    ';

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = 'Stats_Schedule',
    @freq_type = 4,
    @freq_interval = 1;

EXEC msdb.dbo.sp_attach_schedule
    @job_name = 'Statistics_Job',
    @schedule_name = 'Stats_Schedule';

EXEC msdb.dbo.sp_add_jobserver
    @job_name = 'Statistics_Job';



--проверочки
SELECT * FROM msdb.dbo.sysjobhistory;


SELECT
    j.name AS JobName,
    h.run_status,
    h.run_date,
    h.run_time
FROM msdb.dbo.sysjobhistory h
JOIN msdb.dbo.sysjobs j ON h.job_id = j.job_id
ORDER BY h.run_date DESC;

--старт вручную
EXEC msdb.dbo.sp_start_job @job_name = 'Full_Backup_Job';


EXEC xp_servicecontrol 'QUERYSTATE', 'SQLServerAgent';
