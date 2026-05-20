USE master;
GO

SELECT 
    name AS KeyName,
    create_date,
    algorithm_desc,
    key_length
FROM sys.symmetric_keys
WHERE symmetric_key_id = 101;   
GO

-- Master key идемпотентно
IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE symmetric_key_id = 101)
BEGIN
    CREATE MASTER KEY ENCRYPTION BY PASSWORD = 'MasterKeySuperStrong123!';
    PRINT 'Master key создан';
END
ELSE
    PRINT 'Master key уже существует, пропускаем';
GO

ALTER MASTER KEY 
    ADD ENCRYPTION BY SERVICE MASTER KEY;
GO

-- Сертификат идемпотентно
IF NOT EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'ProjectTDE_Cert')
BEGIN
    CREATE CERTIFICATE ProjectTDE_Cert
    FROM FILE = '/var/opt/mssql/backup/ProjectTDE_Cert.cer'
    WITH PRIVATE KEY (
        FILE = '/var/opt/mssql/backup/ProjectTDE_Cert.pvk',
        DECRYPTION BY PASSWORD = 'CertPrivatePass123!'   
    );
    PRINT 'Сертификат ProjectTDE_Cert создан';
END
ELSE
    PRINT 'Сертификат ProjectTDE_Cert уже существует, пропускаем';
GO

SELECT 
    name, 
    subject,  
    pvt_key_encryption_type_desc 
FROM sys.certificates
WHERE name = 'ProjectTDE_Cert';
GO

RESTORE FILELISTONLY FROM DISK = '/var/opt/mssql/backup/bookstore_TDE.bak';
GO

-- Restore идемпотентно
IF DB_ID(N'bookstore') IS NOT NULL
BEGIN
    ALTER DATABASE bookstore SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
END
GO

RESTORE DATABASE bookstore 
FROM DISK = '/var/opt/mssql/backup/bookstore_TDE.bak'
WITH 
    MOVE 'bookstore' TO '/var/opt/mssql/data/bookstore.mdf',
    MOVE 'bookstore_log' TO '/var/opt/mssql/data/bookstore_log.ldf',
    REPLACE, STATS = 10;
GO

USE bookstore;
GO
SELECT name, physical_name FROM sys.database_files;
GO
SELECT * FROM sys.dm_database_encryption_keys;
GO
SELECT TOP 5 * FROM authors;
GO
SELECT @@SERVERNAME;
GO