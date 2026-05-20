USE master;
GO

BACKUP DATABASE bookstore 
TO DISK = '/var/opt/mssql/backup/bookstore_TDE.bak'
WITH COMPRESSION, INIT, STATS = 10;

BACKUP CERTIFICATE ProjectTDE_Cert 
TO FILE = '/var/opt/mssql/backup/ProjectTDE_Cert.cer'
WITH PRIVATE KEY (
    FILE = '/var/opt/mssql/backup/ProjectTDE_Cert.pvk',
    ENCRYPTION BY PASSWORD = 'CertPrivatePass123!'
);
