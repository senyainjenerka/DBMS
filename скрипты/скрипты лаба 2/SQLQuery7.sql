USE bookstore;
GO

IF NOT EXISTS (
    SELECT 1 FROM bookstore.sys.database_files 
    WHERE name = N'ProjectDB_Data2_File1'
)
BEGIN
    ALTER DATABASE bookstore
    ADD FILE (
        NAME = ProjectDB_Data2_File1,
        FILENAME = '/var/opt/mssql/adddata/ProjectDB_Data2_File1.ndf',
        SIZE = 50MB,
        FILEGROWTH = 10MB
    ) TO FILEGROUP FG_DATA2;
    PRINT 'Файл ProjectDB_Data2_File1 создан';
END
ELSE
    PRINT 'Файл ProjectDB_Data2_File1 уже существует, пропускаем';
GO