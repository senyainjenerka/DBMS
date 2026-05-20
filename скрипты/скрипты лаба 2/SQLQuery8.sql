SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

USE bookstore;
GO

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

-- Шаг 1: дропаем FK
IF EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_books_authors')
BEGIN
    ALTER TABLE dbo.books DROP CONSTRAINT FK_books_authors;
    PRINT 'FK_books_authors удалён';
END
GO

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

-- Шаг 2: дропаем PK и индекс если есть
DECLARE @PkName sysname;
DECLARE @sql nvarchar(500);

SELECT @PkName = kc.name
FROM sys.key_constraints kc
WHERE kc.type = 'PK'
  AND kc.parent_object_id = OBJECT_ID(N'dbo.authors');

IF @PkName IS NOT NULL
BEGIN
    SET @sql = N'ALTER TABLE dbo.authors DROP CONSTRAINT [' + @PkName + N'];';
    EXEC(@sql);
    PRINT 'PK удалён';
END

-- Дропаем индекс если остался
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'PK_authors_author_id' AND object_id = OBJECT_ID(N'dbo.authors'))
BEGIN
    DROP INDEX PK_authors_author_id ON dbo.authors;
    PRINT 'Индекс PK_authors_author_id удалён';
END
GO

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

-- Шаг 3: создаём кластерный индекс на FG_DATA2
CREATE UNIQUE CLUSTERED INDEX PK_authors_author_id
ON dbo.authors(author_id)
ON [FG_DATA2];
GO

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

-- Шаг 4: возвращаем FK
IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_books_authors')
BEGIN
    ALTER TABLE dbo.books
    ADD CONSTRAINT FK_books_authors
    FOREIGN KEY (author_id) REFERENCES dbo.authors(author_id);
    PRINT 'FK_books_authors восстановлен';
END
GO

EXEC sp_helpindex 'dbo.authors';
GO