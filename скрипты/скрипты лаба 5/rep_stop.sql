-- Остановка репликации
USE master;
GO
-- Удалить subscription
IF DB_ID('distribution') IS NOT NULL AND EXISTS 
    (SELECT 1 FROM distribution.dbo.MSsubscriptions WHERE subscriber_db = 'bookstore')
BEGIN
    EXEC sp_dropsubscription @publication = 'bookstore_pub',
         @article = 'all', @subscriber = 'all';
    PRINT 'Subscription удалена';
END
GO
-- Удалить publication
IF EXISTS (SELECT 1 FROM syspublications WHERE name = 'bookstore_pub')
BEGIN
    EXEC sp_droppublication @publication = 'bookstore_pub';
    PRINT 'Publication удалена';
END
GO
-- Удалить distributor
IF EXISTS (SELECT 1 FROM sys.servers WHERE name = @@SERVERNAME AND is_distributor = 1)
BEGIN
    EXEC sp_dropdistributor @no_checks = 1, @ignore_distributor = 1;
    PRINT 'Distributor удалён';
END
GO
