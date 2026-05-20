USE master;
GO



IF DATABASEPROPERTYEX('bookstore', 'Status') = 'ONLINE'
    ALTER DATABASE bookstore SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
DROP DATABASE IF EXISTS bookstore;
GO


RESTORE DATABASE bookstore
FROM DISK = '/var/opt/mssql/backup/ProjectDB_Lab4_FULL.bak'
WITH NORECOVERY, STATS = 10;
GO


RESTORE DATABASE bookstore
FROM DISK = '/var/opt/mssql/backup/lab4_diff1.bak'
WITH NORECOVERY, STATS = 10;
GO


RESTORE DATABASE bookstore
FROM DISK = '/var/opt/mssql/backup/lab4_diff2.bak'
WITH NORECOVERY, STATS = 10;
GO


RESTORE DATABASE bookstore
FROM DISK = '/var/opt/mssql/backup/lab4_diff3.bak'
WITH RECOVERY, STATS = 10;
GO


USE bookstore;
GO

SELECT * FROM Users
SELECT * FROM books
SELECT * FROM publishers
