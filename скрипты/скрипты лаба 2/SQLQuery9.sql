USE bookstore;
GO
SELECT
    t.name AS [Таблица],
    i.name AS [Индекс],
    ds.name AS [Файловая Группа],
    df.name AS [Имя Файла],
    df.physical_name AS [Путь к файлу]
FROM sys.tables t
JOIN sys.indexes i ON t.object_id = i.object_id AND i.index_id <= 1 -- Только кучи или кластерные
JOIN sys.data_spaces ds ON i.data_space_id = ds.data_space_id
JOIN sys.database_files df ON df.data_space_id = ds.data_space_id
WHERE t.name = 'authors';
