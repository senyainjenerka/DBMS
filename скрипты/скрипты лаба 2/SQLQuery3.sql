USE master;
GO

-- Переносим файл данных (.mdf)
ALTER DATABASE tempdb 
MODIFY FILE (NAME = tempdev, FILENAME = '/var/opt/mssql/tempdb/tempdb.mdf', SIZE = 10MB, FILEGROWTH = 5MB);

-- Переносим лог файл (.ldf)
ALTER DATABASE tempdb 
MODIFY FILE (NAME = templog, FILENAME = '/var/opt/mssql/tempdb/templog.ldf', SIZE = 10MB, FILEGROWTH = 1MB);
GO