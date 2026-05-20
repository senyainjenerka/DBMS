-- =============================================
-- ЗАПУСКАТЬ НА: sql2
-- НАЗНАЧЕНИЕ: остановка и очистка mirroring mirror role
-- ЗАПУСКАТЬ ЕСЛИ: нужно сбросить mirroring и начать заново
-- =============================================

USE master;
GO

-- Остановить mirroring на mirror
IF EXISTS (SELECT 1 FROM sys.database_mirroring
WHERE database_id = DB_ID('bookstore_Mirror')
AND mirroring_state IS NOT NULL)
BEGIN
ALTER DATABASE bookstore_Mirror SET PARTNER OFF;
PRINT 'Mirroring остановлено на sql2 (mirror role)';
END
ELSE
PRINT 'Mirroring не был активен на sql2';
GO

-- Удалить endpoint если есть
IF EXISTS (SELECT 1 FROM sys.database_mirroring_endpoints WHERE name = 'Mirroring')
BEGIN
DROP ENDPOINT [Mirroring];
PRINT 'Endpoint удалён на sql2';
END
GO

-- Удалить БД если есть
IF DB_ID('bookstore_Mirror') IS NOT NULL
BEGIN
ALTER DATABASE bookstore_Mirror SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
DROP DATABASE bookstore_Mirror;
PRINT 'bookstore_Mirror удалена с sql2';
END
GO

PRINT 'sql2 очищена';
GO
