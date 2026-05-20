USE bookstore;
GO

IF NOT EXISTS (
    SELECT 1 FROM sys.filegroups 
    WHERE name = N'FG_DATA2'
)
BEGIN
    ALTER DATABASE bookstore ADD FILEGROUP FG_DATA2;
    PRINT 'FG_DATA2 создана';
END
ELSE
    PRINT 'FG_DATA2 уже существует, пропускаем';
GO