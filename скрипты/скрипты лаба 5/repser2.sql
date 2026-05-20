--1

IF DB_ID(N'bookstore') IS NULL
    CREATE DATABASE bookstore;
GO

--4
USE bookstore;

IF OBJECT_ID(N'dbo.books', N'U') IS NOT NULL
    SELECT TOP (10) * FROM dbo.books ORDER BY book_id DESC;
ELSE
    SELECT N'Waiting for snapshot to create dbo.books on subscriber.' AS status_message;
