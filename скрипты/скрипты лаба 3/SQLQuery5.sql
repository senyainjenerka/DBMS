USE master;
GO


ALTER SERVICE MASTER KEY FORCE REGENERATE;
GO


IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE symmetric_key_id = 101)
BEGIN
    CREATE MASTER KEY 
        ENCRYPTION BY PASSWORD = 'MasterKeySuperStrong123!';
END
GO


ALTER MASTER KEY 
    ADD ENCRYPTION BY SERVICE MASTER KEY;
GO

CREATE CERTIFICATE ProjectTDE_Cert
    WITH SUBJECT = 'TDE Certificate for bookstore';
GO





USE bookstore;
GO

CREATE DATABASE ENCRYPTION KEY
    WITH ALGORITHM = AES_256
    ENCRYPTION BY SERVER CERTIFICATE ProjectTDE_Cert;

ALTER DATABASE bookstore SET ENCRYPTION ON;
GO


SELECT 
    DB_NAME(database_id) AS DatabaseName,
    encryption_state,           
    percent_complete,
    key_algorithm,
    key_length
FROM sys.dm_database_encryption_keys;