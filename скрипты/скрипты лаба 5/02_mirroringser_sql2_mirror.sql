-- =============================================
-- ЗАПУСКАТЬ НА: sql2
-- ФАЗА: 2 из 5 - mirror: import sql1 cert, own cert, endpoint
-- ЗАВИСИМОСТИ: фаза 1 выполнена, /var/opt/mssql/backup/sql1_cert.cer существует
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
        FROM FILE = '/var/opt/mssql/backup/sql1_cert.cer';
END;
GO

IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql1_login')
BEGIN
    CREATE LOGIN sql1_login FROM CERTIFICATE sql1_cert;
END;
GO

IF NOT EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'sql2_cert')
BEGIN
    CREATE CERTIFICATE sql2_cert
        WITH SUBJECT = 'sql2 mirror mirroring certificate',
             START_DATE = '2024-01-01',
             EXPIRY_DATE = '2030-01-01';
END;
GO

BACKUP CERTIFICATE sql2_cert
    TO FILE = '/var/opt/mssql/backup/sql2_cert.cer'
    WITH PRIVATE KEY
    (
        FILE = '/var/opt/mssql/backup/sql2_cert.pvk',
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
            AUTHENTICATION = CERTIFICATE sql2_cert,
            ENCRYPTION = REQUIRED ALGORITHM AES
        );
END;
GO

ALTER ENDPOINT [Mirroring] STATE = STARTED;
GO

GRANT CONNECT ON ENDPOINT::[Mirroring] TO [sql1_login];
GO

SELECT @@SERVERNAME AS server_name, name, state_desc, role_desc
FROM sys.database_mirroring_endpoints
WHERE name = N'Mirroring';
GO
