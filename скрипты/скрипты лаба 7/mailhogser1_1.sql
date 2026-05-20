

USE [master];
GO

-- 1. ВКЛЮЧЕНИЕ КОМПОНЕНТОВ
EXEC sp_configure 'show advanced options', 1; RECONFIGURE;
EXEC sp_configure 'Database Mail XPs', 1; RECONFIGURE;
EXEC sp_configure 'Agent XPs', 1; RECONFIGURE;
GO

-- 2. НАСТРОЙКИ MAILHOG ДЛЯ DOCKER
DECLARE @SenderEmail    NVARCHAR(100) = 'sql-lab7@local.test';
DECLARE @RecipientEmail NVARCHAR(100) = 'student@local.test';

-- Очистка старых настроек (чтобы скрипт можно было запускать много раз)
IF EXISTS (SELECT * FROM msdb.dbo.sysmail_profile WHERE name = 'Lab7Profile')
    EXECUTE msdb.dbo.sysmail_delete_profileaccount_sp @profile_name = 'Lab7Profile';
IF EXISTS (SELECT * FROM msdb.dbo.sysmail_account WHERE name = 'MailHogAccount')
    EXECUTE msdb.dbo.sysmail_delete_account_sp @account_name = 'MailHogAccount';
IF EXISTS (SELECT * FROM msdb.dbo.sysmail_profile WHERE name = 'Lab7Profile')
    EXECUTE msdb.dbo.sysmail_delete_profile_sp @profile_name = 'Lab7Profile';

-- Создание аккаунта MailHog
EXECUTE msdb.dbo.sysmail_add_account_sp
    @account_name = 'MailHogAccount',
    @email_address = @SenderEmail,
    @display_name = 'SQL Server Deadlock Monitor',
    @mailserver_name = 'mailhog',
    @port = 1025,
    @enable_ssl = 0;

-- Создание профиля и привязка
EXECUTE msdb.dbo.sysmail_add_profile_sp @profile_name = 'Lab7Profile';
EXECUTE msdb.dbo.sysmail_add_profileaccount_sp
    @profile_name = 'Lab7Profile',
    @account_name = 'MailHogAccount',
    @sequence_number = 1;
GO

-- 3. МОНИТОРИНГ ДЕДЛОКОВ (Extended Events)
-- Создаем сессию, которая пишет дедлоки в файл
IF EXISTS (SELECT * FROM sys.server_event_sessions WHERE name = 'Deadlock_Monitor')
    DROP EVENT SESSION [Deadlock_Monitor] ON SERVER;
GO

CREATE EVENT SESSION [Deadlock_Monitor] ON SERVER 
ADD EVENT sqlserver.xml_deadlock_report
ADD TARGET package0.event_file(SET filename=N'/var/opt/mssql/backup/deadlock_report.xel')
WITH (STARTUP_STATE=ON);
GO
ALTER EVENT SESSION [Deadlock_Monitor] ON SERVER STATE = START;
GO


---табличка чтобы только одно сообщение приходило
USE [msdb];
GO

-- 1. Создаем таблицу для "памяти", если её еще нет
IF OBJECT_ID('dbo.AlertCheckLog') IS NULL
BEGIN
    CREATE TABLE dbo.AlertCheckLog (LastSentTime DATETIME2);
    INSERT INTO dbo.AlertCheckLog VALUES ('2000-01-01'); -- Начальное значение
END
GO



-- 4. СОЗДАНИЕ АВТОМАТИЧЕСКОГО ЗАДАНИЯ (WATCHDOG)
-- Это заменяет неработающие в Docker алерты
USE [msdb];
GO

-- 1. Сначала удаляем Job, чтобы отвязать его от всех расписаний
IF EXISTS (SELECT job_id FROM sysjobs WHERE name = N'Deadlock_Watchdog_Monitor')
    EXEC sp_delete_job @job_name = N'Deadlock_Watchdog_Monitor';
GO

-- 2. Удаляем ВСЕ расписания с именем 'Every30Seconds' через курсор
DECLARE @sch_id INT;
DECLARE sch_cursor CURSOR FOR 
    SELECT schedule_id FROM sysschedules WHERE name = N'Every30Seconds';

OPEN sch_cursor;
FETCH NEXT FROM sch_cursor INTO @sch_id;

WHILE @@FETCH_STATUS = 0
BEGIN
    EXEC sp_delete_schedule @schedule_id = @sch_id, @force_delete = 1;
    FETCH NEXT FROM sch_cursor INTO @sch_id;
END

CLOSE sch_cursor;
DEALLOCATE sch_cursor;
GO

EXEC sp_add_job @job_name = N'Deadlock_Watchdog_Monitor', @enabled = 1;

EXEC sp_add_jobstep @job_name = N'Deadlock_Watchdog_Monitor', @step_name = N'Check_XE_And_Notify',
    @subsystem = N'TSQL',
    @command = N'
    SET QUOTED_IDENTIFIER ON;

   SET NOCOUNT ON;

    DECLARE @LastDeadlockInFile DATETIME2;
    DECLARE @LastSentTime DATETIME2;
    DECLARE @EmailBody NVARCHAR(MAX);

    -- 1. Получаем время последнего дедлока из XE
    SELECT TOP 1 
        @LastDeadlockInFile = CAST(event_data AS XML).value(''(/event/@timestamp)[1]'', ''datetime2'')
    FROM sys.fn_xe_file_target_read_file(''/var/opt/mssql/backup/deadlock_report*.xel'', NULL, NULL, NULL)
    ORDER BY CAST(event_data AS XML).value(''(/event/@timestamp)[1]'', ''datetime2'') DESC;

    -- 2. Получаем время последней отправки из таблицы лога
    SELECT TOP 1 @LastSentTime = LastSentTime FROM msdb.dbo.AlertCheckLog;

    -- 3. Проверка условий и отправка
    IF (@LastDeadlockInFile IS NOT NULL)
    BEGIN
        IF (@LastDeadlockInFile > ISNULL(@LastSentTime, ''2000-01-01'')) AND (@LastDeadlockInFile > DATEADD(MINUTE, -10, GETUTCDATE()))
        BEGIN
            -- Сначала обновляем лог, чтобы предотвратить дубли
            UPDATE msdb.dbo.AlertCheckLog SET LastSentTime = @LastDeadlockInFile;

            SET @EmailBody = 
                N''🔴 [CRITICAL ALERT] SQL SERVER INCIDENT'' + CHAR(13) + CHAR(10) +
                N''=========================================='' + CHAR(13) + CHAR(10) +
                N''Тип события: Database Deadlock'' + CHAR(13) + CHAR(10) +
                N''Сервер: SQL1-32850165 (Docker Container)'' + CHAR(13) + CHAR(10) +
                N''Время инцидента (UTC): '' + CAST(@LastDeadlockInFile AS NVARCHAR(30)) + CHAR(13) + CHAR(10) +
                N''=========================================='' + CHAR(13) + CHAR(10) +
                N''Статус: Система мониторинга зафиксировала и подавила конфликт ресурсов.'' + CHAR(13) + CHAR(10) +
                N''---'' + CHAR(13) + CHAR(10) +
                N''SQL Watchdog Service'';

            EXEC msdb.dbo.sp_send_dbmail
                @profile_name = ''Lab7Profile'',
                @recipients = ''student@local.test'',
                @subject = ''[P1 INCIDENT] Deadlock Detected on SQL1'',
                @body = @EmailBody;
        END
    END';



EXEC sp_add_jobserver @job_name = N'Deadlock_Watchdog_Monitor', @server_name = N'(LOCAL)';

-- Расписание: запускать каждые 30 секунд
EXEC sp_add_schedule @schedule_name = N'Every30Seconds', @freq_type = 4, @freq_interval = 1, 
                     @freq_subday_type = 2, @freq_subday_interval = 30;
EXEC sp_attach_schedule @job_name = N'Deadlock_Watchdog_Monitor', @schedule_name = N'Every30Seconds';
GO





EXEC msdb.dbo.sp_start_job @job_name = 'Deadlock_Watchdog_Monitor';







USE [msdb];
GO

-- 1. Делаем профиль публичным
IF NOT EXISTS (SELECT * FROM sysmail_principalprofile 
               WHERE profile_id = (SELECT profile_id FROM sysmail_profile WHERE name = 'Lab7Profile') 
               AND is_default = 1)
BEGIN
    EXECUTE msdb.dbo.sysmail_add_principalprofile_sp
        @profile_name = 'Lab7Profile',
        @principal_name = 'public',
        @is_default = 1;
END
GO

-- 2. Даем права на выполнение процедур почты роли public
GRANT EXECUTE ON msdb.dbo.sp_send_dbmail TO [public];
GO




---проверочки всякие

SELECT 
    jh.step_id,
    jh.step_name,
    jh.message -- Вот тут будет написано, например: "Profile name is not valid"
FROM msdb.dbo.sysjobhistory jh
JOIN msdb.dbo.sysjobs j ON jh.job_id = j.job_id
WHERE j.name = 'Deadlock_Watchdog_Monitor'
ORDER BY jh.run_date DESC, jh.run_time DESC;



SELECT servicename, status_desc 
FROM sys.dm_server_services;



SELECT 
    j.name, 
    jh.run_date, 
    jh.run_time, 
    jh.run_status, -- 0 = Failed, 1 = Succeeded
    jh.message
FROM msdb.dbo.sysjobhistory jh
JOIN msdb.dbo.sysjobs j ON jh.job_id = j.job_id
WHERE j.name = 'Deadlock_Watchdog_Monitor'
ORDER BY jh.run_date DESC, jh.run_time DESC;




IF DB_ID(N'Lab7') IS NOT NULL
BEGIN
    ALTER DATABASE Lab7 SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Lab7;
END
IF DB_ID(N'Lab7') IS NULL CREATE DATABASE Lab7; 
GO
USE Lab7;
CREATE TABLE T1 (Col1 INT); CREATE TABLE T2 (Col1 INT); 
INSERT INTO T1 VALUES (1); INSERT INTO T2 VALUES (1);
GO


--проверочка
EXEC msdb.dbo.sp_send_dbmail
    @profile_name = 'Lab7Profile',
    @recipients = 'student@local.test',
    @body = N'Настройка уведомлений завершена успешно!',
    @subject = N'Тест системы уведомлений SQL Server';





SELECT * FROM msdb.dbo.sysmail_event_log ORDER BY log_date DESC;

SELECT 
    mailitem_id, 
    recipients, 
    subject, 
    sent_status, -- 0 (unsent), 1 (sent), 2 (failed), 3 (retrying)
    last_mod_date
FROM msdb.dbo.sysmail_allitems
ORDER BY last_mod_date DESC;
















USE [msdb];
GO

-- 1. Удаляем старые алерты, которые шлют лишние письма
IF EXISTS (SELECT name FROM sysalerts WHERE name = N'Deadlock_ID_1205')
    EXEC sp_delete_alert @name = N'Deadlock_ID_1205';

IF EXISTS (SELECT name FROM sysalerts WHERE name = N'Deadlock_Severity_13')
    EXEC sp_delete_alert @name = N'Deadlock_Severity_13';

-- 2. Отключаем лишнюю запись в лог (оставляем только 1222 для диагностики)
DBCC TRACEOFF (3605, -1); 
-- Флаг 1222 лучше оставить, он полезен для логов, но письма сам не шлет.
GO
