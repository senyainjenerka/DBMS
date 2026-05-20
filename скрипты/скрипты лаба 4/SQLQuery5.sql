USE master;
GO
BACKUP DATABASE master 
TO DISK = '/var/opt/mssql/backup/master_backup.bak' 
WITH FORMAT, INIT, STATS = 10;
GO