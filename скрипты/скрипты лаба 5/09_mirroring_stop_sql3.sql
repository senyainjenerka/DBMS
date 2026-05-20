-- =============================================
-- ЗАПУСКАТЬ НА: sql3
-- НАЗНАЧЕНИЕ: остановка и очистка mirroring witness role
-- ЗАПУСКАТЬ ЕСЛИ: нужно сбросить mirroring и начать заново
-- =============================================

USE master;
GO

-- Удалить endpoint если есть
IF EXISTS (SELECT 1 FROM sys.database_mirroring_endpoints WHERE name = 'Mirroring')
BEGIN
DROP ENDPOINT [Mirroring];
PRINT 'Endpoint удалён на sql3 (witness role)';
END
GO

PRINT 'sql3 очищена (witness не имеет БД)';
GO
