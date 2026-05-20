-- =============================================
-- ЗАПУСКАТЬ НА: sql1
-- НАЗНАЧЕНИЕ: полная остановка и очистка mirroring
-- ЗАПУСКАТЬ ЕСЛИ: нужно сбросить mirroring и начать заново
-- =============================================

USE master;
GO

-- Остановить mirroring на principal
IF EXISTS (SELECT 1 FROM sys.database_mirroring
WHERE database_id = DB_ID('bookstore_Mirror')
AND mirroring_state IS NOT NULL)
BEGIN
ALTER DATABASE bookstore_Mirror SET PARTNER OFF;
PRINT 'Mirroring остановлен на sql1';
END
ELSE
PRINT 'Mirroring не был активен на sql1';
GO

-- Удалить endpoint если есть
IF EXISTS (SELECT 1 FROM sys.database_mirroring_endpoints WHERE name = 'Mirroring')
BEGIN
DROP ENDPOINT [Mirroring];
PRINT 'Endpoint удалён на sql1';
END
GO

-- Удалить БД если есть
IF DB_ID('bookstore_Mirror') IS NOT NULL
BEGIN
ALTER DATABASE bookstore_Mirror SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
DROP DATABASE bookstore_Mirror;
PRINT 'bookstore_Mirror удалена с sql1';
END
GO

PRINT 'sql1 очищен. Теперь запусти mirroring_stop_sql2.sql на sql2 и mirroring_stop_sql3.sql на sql3';
GO
