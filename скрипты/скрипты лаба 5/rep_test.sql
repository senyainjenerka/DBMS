-- Тест репликации: вставить строку на publisher, проверить на subscriber
USE bookstore;
GO
-- Вставляем тестовую запись
INSERT INTO books (title, author, price)
VALUES (CONCAT('Replication Test ', CONVERT(varchar, GETDATE(), 120)), 'AutoTest', 99.99);
GO
-- Показываем последние 5 записей (проверить что появилось на sql3 вручную)
SELECT TOP 5 * FROM books ORDER BY book_id DESC;
GO
