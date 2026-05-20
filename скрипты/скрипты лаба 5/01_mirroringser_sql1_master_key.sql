-- =============================================
-- ЗАПУСКАТЬ НА: sql1
-- ФАЗА: 1 из 5 - principal: master key, certificate, endpoint
-- ЗАВИСИМОСТИ: контейнеры sql1/sql2/sql3 запущены, общий backup volume доступен
-- =============================================

USE master;
GO

IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE symmetric_key_id = 101)
BEGIN
    CREATE MASTER KEY ENCRYPTION BY PASSWORD = 'MirrorKey1!32850165';
END;
GO

IF NOT EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'sql1_cert')
BEGIN
    CREATE CERTIFICATE sql1_cert
        WITH SUBJECT = 'sql1 principal mirroring certificate',
             START_DATE = '2024-01-01',
             EXPIRY_DATE = '2030-01-01';
END;
GO

BACKUP CERTIFICATE sql1_cert
    TO FILE = '/var/opt/mssql/backup/sql1_cert.cer'
    WITH PRIVATE KEY
    (
        FILE = '/var/opt/mssql/backup/sql1_cert.pvk',
        ENCRYPTION BY PASSWORD = 'CertPass1!'
    );
GO

IF NOT EXISTS (SELECT 1 FROM sys.database_mirroring_endpoints WHERE name = N'Mirroring')
BEGIN
    CREATE ENDPOINT [Mirroring]
        AS TCP (LISTENER_PORT = 5022)
        FOR DATABASE_MIRRORING
        (
            ROLE = PARTNER,
            AUTHENTICATION = CERTIFICATE sql1_cert,
            ENCRYPTION = REQUIRED ALGORITHM AES
        );
END;
GO

ALTER ENDPOINT [Mirroring] STATE = STARTED;
GO

SELECT @@SERVERNAME AS server_name, name, state_desc, role_desc
FROM sys.database_mirroring_endpoints
WHERE name = N'Mirroring';
GO
