USE bookstore;
GO

IF NOT EXISTS (
    SELECT 1 FROM bookstore.sys.database_files 
    WHERE name = N'ProjectDB_Data2_File2'
)
BEGIN
    ALTER DATABASE bookstore
    ADD FILE (
        NAME = ProjectDB_Data2_File2,
        FILENAME = '/var/opt/mssql/adddata/ProjectDB_Data2_File2.ndf',
        SIZE = 50MB,
        FILEGROWTH = 10MB
    ) TO FILEGROUP FG_DATA2;
    PRINT 'Файл ProjectDB_Data2_File2 создан';
END
ELSE
    PRINT 'Файл ProjectDB_Data2_File2 уже существует, пропускаем';
GO