USE master;
GO

-- Логины идемпотентно
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'Dev1')
    CREATE LOGIN Dev1 WITH PASSWORD = 'DevPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'Dev2')
    CREATE LOGIN Dev2 WITH PASSWORD = 'DevPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'Dev3')
    CREATE LOGIN Dev3 WITH PASSWORD = 'DevPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'Dev4')
    CREATE LOGIN Dev4 WITH PASSWORD = 'DevPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'Dev5')
    CREATE LOGIN Dev5 WITH PASSWORD = 'DevPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'QA1')
    CREATE LOGIN QA1 WITH PASSWORD = 'QAPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'QA2')
    CREATE LOGIN QA2 WITH PASSWORD = 'QAPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'AppService')
    CREATE LOGIN AppService WITH PASSWORD = 'AppPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'MaintService')
    CREATE LOGIN MaintService WITH PASSWORD = 'MaintPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'BackupUser')
    CREATE LOGIN BackupUser WITH PASSWORD = 'BackupPass123!', CHECK_EXPIRATION = OFF, CHECK_POLICY = OFF;
GO

USE bookstore;
GO

-- DEV пользователи идемпотентно
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'Dev1')
BEGIN CREATE USER Dev1 FOR LOGIN Dev1; ALTER ROLE db_datareader ADD MEMBER Dev1; ALTER ROLE db_datawriter ADD MEMBER Dev1; END
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'Dev2')
BEGIN CREATE USER Dev2 FOR LOGIN Dev2; ALTER ROLE db_datareader ADD MEMBER Dev2; ALTER ROLE db_datawriter ADD MEMBER Dev2; END
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'Dev3')
BEGIN CREATE USER Dev3 FOR LOGIN Dev3; ALTER ROLE db_datareader ADD MEMBER Dev3; ALTER ROLE db_datawriter ADD MEMBER Dev3; END
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'Dev4')
BEGIN CREATE USER Dev4 FOR LOGIN Dev4; ALTER ROLE db_datareader ADD MEMBER Dev4; ALTER ROLE db_datawriter ADD MEMBER Dev4; END
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'Dev5')
BEGIN CREATE USER Dev5 FOR LOGIN Dev5; ALTER ROLE db_datareader ADD MEMBER Dev5; ALTER ROLE db_datawriter ADD MEMBER Dev5; END

-- QA
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'QA1')
BEGIN CREATE USER QA1 FOR LOGIN QA1; ALTER ROLE db_datareader ADD MEMBER QA1; END
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'QA2')
BEGIN CREATE USER QA2 FOR LOGIN QA2; ALTER ROLE db_datareader ADD MEMBER QA2; END

-- AppService
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'AppService')
BEGIN
    CREATE USER AppService FOR LOGIN AppService;
    ALTER ROLE db_datareader ADD MEMBER AppService;
    ALTER ROLE db_datawriter ADD MEMBER AppService;
END

-- MaintService
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'MaintService')
BEGIN
    CREATE USER MaintService FOR LOGIN MaintService;
    ALTER ROLE db_owner ADD MEMBER MaintService;
END

-- BackupUser
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'BackupUser')
BEGIN
    CREATE USER BackupUser FOR LOGIN BackupUser;
    ALTER ROLE db_backupoperator ADD MEMBER BackupUser;
    DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::dbo TO BackupUser;
END
GO

SELECT name, type_desc FROM sys.database_principals WHERE type IN ('S','U');
GO