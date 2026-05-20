USE master;
GO
-- 1. Настройка Distributor
DECLARE @serverName NVARCHAR(128) = @@SERVERNAME;
EXEC sp_adddistributor @distributor = @serverName, @password = N'P@ssw0rd2026Str0ng!';
EXEC sp_adddistributiondb @database = N'distribution';

-- Убираем предупреждение про Master Key
IF NOT EXISTS (SELECT * FROM distribution.sys.symmetric_keys WHERE name = '##MS_DatabaseMasterKey##')
BEGIN
    EXEC ('USE distribution; CREATE MASTER KEY ENCRYPTION BY PASSWORD = ''P@ssw0rd2026Str0ng!''');
END

EXEC sp_adddistpublisher @publisher = @serverName, @distribution_db = N'distribution',
     @working_directory = N'/var/opt/mssql/backup';
GO

-- 2. Включаем базу для публикации
USE bookstore;
GO
EXEC sp_replicationdboption @dbname = N'bookstore', @optname = N'publish', @value = N'true';
GO

-- 3. Создаем Публикацию
EXEC sp_addpublication
    @publication = N'bookstore_pub',
    @allow_push = N'true',
    @allow_pull = N'true',
    @independent_agent = N'true',
    @immediate_sync = N'true',
    @repl_freq = N'continuous',
    @status = N'active';

-- 4. Создаем Snapshot Agent
EXEC sp_addpublication_snapshot
    @publication = N'bookstore_pub',
    @frequency_type = 1,
    @publisher_security_mode = 1;
GO

-- 5. Добавляем таблицу (Статью)
EXEC sp_addarticle
    @publication = N'bookstore_pub',
    @article = N'books',
    @source_owner = N'dbo',
    @source_object = N'books',
    @type = N'logbased',
    @destination_table = N'books',
    @force_invalidate_snapshot = 1;
GO

-- 6. Добавляем Подписку (sql3)
EXEC sp_addsubscription
    @publication = N'bookstore_pub',
    @subscriber = N'sql3',
    @destination_db = N'bookstore',
    @subscription_type = N'push';

EXEC sp_addpushsubscription_agent
    @publication = N'bookstore_pub',
    @subscriber = N'sql3',
    @subscriber_db = N'bookstore',
    @subscriber_security_mode = 0,
    @subscriber_login = N'sa',
    @subscriber_password = N'P@ssw0rd2026Str0ng!';
GO

-- 7. Принудительно запускаем Snapshot
EXEC sp_startpublication_snapshot @publication = N'bookstore_pub';
GO


--2
USE bookstore;


INSERT INTO dbo.books (title, author, price)
VALUES (CONCAT('Replication Seed ', CONVERT(varchar, GETDATE(), 120)), 'SetupScript', 49.99)

SELECT TOP (10) * FROM dbo.books ORDER BY book_id DESC;
