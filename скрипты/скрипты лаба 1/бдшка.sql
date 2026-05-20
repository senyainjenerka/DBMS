USE master;
GO

IF DB_ID(N'bookstore') IS NOT NULL
BEGIN
    ALTER DATABASE bookstore SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE bookstore;
END
GO

CREATE DATABASE bookstore;
GO

USE bookstore;
GO

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE TABLE users (
    user_id INT IDENTITY(1,1) PRIMARY KEY,
    email NVARCHAR(255) NOT NULL UNIQUE,
    password_hash NVARCHAR(500) NOT NULL,
    user_type NVARCHAR(20) NOT NULL 
        CHECK (user_type IN ('user','author','moderator','admin')) 
        DEFAULT 'user',
    first_name NVARCHAR(100) NOT NULL,
    last_name NVARCHAR(100) NOT NULL,
    created_at DATETIME2 NOT NULL DEFAULT GETDATE(),
    is_email_verified BIT NOT NULL DEFAULT 0,
    email_verified_at DATETIME2 NULL
);

CREATE INDEX idx_users_email ON users(email);
CREATE INDEX idx_users_user_type ON users(user_type);



CREATE TABLE authors (
    author_id INT IDENTITY(1,1) PRIMARY KEY,
    user_id INT NULL UNIQUE,
    first_name NVARCHAR(100) NOT NULL,
    last_name NVARCHAR(100) NOT NULL,
    created_at DATETIME2 NOT NULL DEFAULT GETDATE(),

    CONSTRAINT FK_authors_users 
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE SET NULL
);

CREATE INDEX idx_authors_user_id ON authors(user_id);



CREATE TABLE genres (
    genre_id INT IDENTITY(1,1) PRIMARY KEY,
    genre_name NVARCHAR(100) NOT NULL UNIQUE
);

CREATE INDEX idx_genres_name ON genres(genre_name);




CREATE TABLE books (
    book_id INT IDENTITY(1,1) PRIMARY KEY,
    author_id INT NOT NULL,
    title NVARCHAR(255) NOT NULL,
    description NVARCHAR(MAX),
    price DECIMAL(10,2) NOT NULL CHECK (price >= 0),
    release_date DATE,
    cover_image_url NVARCHAR(500),
    created_at DATETIME2 NOT NULL DEFAULT GETDATE(),

    CONSTRAINT FK_books_authors
        FOREIGN KEY (author_id) REFERENCES authors(author_id)
        ON DELETE CASCADE
);

CREATE INDEX idx_books_author_id ON books(author_id);
CREATE INDEX idx_books_title ON books(title);
CREATE INDEX idx_books_release_date ON books(release_date);



CREATE TABLE book_genres (
    book_id INT NOT NULL,
    genre_id INT NOT NULL,
    PRIMARY KEY (book_id, genre_id),

    CONSTRAINT FK_bookgenres_books
        FOREIGN KEY (book_id) REFERENCES books(book_id)
        ON DELETE CASCADE,

    CONSTRAINT FK_bookgenres_genres
        FOREIGN KEY (genre_id) REFERENCES genres(genre_id)
        ON DELETE CASCADE
);

CREATE INDEX idx_book_genres_book_id ON book_genres(book_id);
CREATE INDEX idx_book_genres_genre_id ON book_genres(genre_id);




CREATE TABLE publishers (
    publisher_id INT IDENTITY(1,1) PRIMARY KEY,
    publisher_name NVARCHAR(255) NOT NULL,
    description NVARCHAR(MAX) DEFAULT '',
    website NVARCHAR(255) DEFAULT '',
    owner_id INT NOT NULL,
    is_active BIT NOT NULL DEFAULT 1,
    created_at DATETIME2 NOT NULL DEFAULT GETDATE(),

    CONSTRAINT FK_publishers_users
        FOREIGN KEY (owner_id) REFERENCES users(user_id)
        ON DELETE CASCADE
);

CREATE INDEX idx_publishers_owner_id ON publishers(owner_id);
CREATE INDEX idx_publishers_is_active ON publishers(is_active);



CREATE TABLE publisher_members (
    id INT IDENTITY(1,1) PRIMARY KEY,
    publisher_id INT NOT NULL,
    user_id INT NOT NULL,
    role NVARCHAR(50) NOT NULL,
    joined_at DATETIME2 NOT NULL DEFAULT GETDATE(),
    is_active BIT NOT NULL DEFAULT 1,
    CONSTRAINT UQ_publisher_user UNIQUE (publisher_id, user_id),

    CONSTRAINT FK_pubmembers_publishers
        FOREIGN KEY (publisher_id) REFERENCES publishers(publisher_id)
        ON DELETE CASCADE,

    CONSTRAINT FK_pubmembers_users
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE NO ACTION
);

CREATE INDEX idx_publisher_members_publisher_id ON publisher_members(publisher_id);
CREATE INDEX idx_publisher_members_user_id ON publisher_members(user_id);



CREATE TABLE publisher_invitations (
    id INT IDENTITY(1,1) PRIMARY KEY,
    publisher_id INT NOT NULL,
    email NVARCHAR(255) NOT NULL,
    role NVARCHAR(50) NOT NULL,
    status NVARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','accepted','rejected')),
    created_at DATETIME2 NOT NULL DEFAULT GETDATE(),
    responded_at DATETIME2 NULL,
    invited_by INT NOT NULL,

    CONSTRAINT FK_pubinv_publishers
        FOREIGN KEY (publisher_id) REFERENCES publishers(publisher_id)
        ON DELETE CASCADE,

    CONSTRAINT FK_pubinv_users
        FOREIGN KEY (invited_by) REFERENCES users(user_id)
        ON DELETE NO ACTION
);

CREATE INDEX idx_publisher_invitations_email ON publisher_invitations(email);
CREATE INDEX idx_publisher_invitations_status ON publisher_invitations(status);



CREATE TABLE purchases (
    purchase_id INT IDENTITY(1,1) PRIMARY KEY,
    user_id INT NOT NULL,
    book_id INT NOT NULL,
    purchase_date DATETIME2 NOT NULL DEFAULT GETDATE(),

    CONSTRAINT UQ_user_book UNIQUE (user_id, book_id),

    CONSTRAINT FK_purchases_users
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE CASCADE,

    CONSTRAINT FK_purchases_books
        FOREIGN KEY (book_id) REFERENCES books(book_id)
        ON DELETE NO ACTION
);

CREATE INDEX idx_purchases_user_id ON purchases(user_id);
CREATE INDEX idx_purchases_book_id ON purchases(book_id);


CREATE TABLE wishlists (
    user_id INT NOT NULL,
    book_id INT NOT NULL,
    PRIMARY KEY (user_id, book_id),

    CONSTRAINT FK_wishlist_users
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE CASCADE,

    CONSTRAINT FK_wishlist_books
        FOREIGN KEY (book_id) REFERENCES books(book_id)
        ON DELETE CASCADE
);

CREATE INDEX idx_wishlists_user_id ON wishlists(user_id);
CREATE INDEX idx_wishlists_book_id ON wishlists(book_id);



CREATE TABLE email_verification_codes (
    verification_id INT IDENTITY(1,1) PRIMARY KEY,
    user_id INT NOT NULL UNIQUE,
    code_hash NVARCHAR(500) NOT NULL,
    expires_at DATETIME2 NOT NULL,
    attempts_left INT NOT NULL DEFAULT 5 CHECK (attempts_left >= 0),
    created_at DATETIME2 NOT NULL DEFAULT GETDATE(),

    CONSTRAINT FK_emailcodes_users
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE CASCADE
);

CREATE INDEX idx_email_verification_codes_expires_at 
ON email_verification_codes(expires_at);


















-- 1. users (10 пользователей разных типов)
INSERT INTO users (email, password_hash, user_type, first_name, last_name, is_email_verified, email_verified_at)
VALUES 
    ('john.doe@gmail.com',    'hashedpass123!', 'user',     'John',   'Doe',     1, GETDATE()),
    ('anna.smith@yahoo.com',  'secure456#',     'user',     'Anna',   'Smith',   1, GETDATE()),
    ('maria.writer@bk.ru',    'authorpass789',  'author',   'Maria',  'Ivanova', 1, GETDATE()),
    ('alex.author@gmail.com', 'writer2025!',    'author',   'Alex',   'Petrov',  0, NULL),
    ('moder@book.ru',         'modpass321',     'moderator','Elena',  'Koval',   1, GETDATE()),
    ('admin@bookstore.com',   'admin!2026',     'admin',    'Admin',  'Super',   1, GETDATE()),
    ('kate.reader@mail.ru',   'readerpass',     'user',     'Kate',   'Brown',   0, NULL),
    ('victor.writer@ya.ru',   'victorhash',     'author',   'Victor', 'Lee',     1, GETDATE()),
    ('sarah.moder@gmail.com', 'modhash999',     'moderator','Sarah',  'Connor',  1, GETDATE()),
    ('bob.user@hotmail.com',  'bob123456',      'user',     'Bob',    'Johnson', 0, NULL);
GO

SELECT * FROM users ;
GO

DECLARE @AuthorsUniqueConstraint sysname;

SELECT @AuthorsUniqueConstraint = kc.name
FROM sys.key_constraints kc
WHERE kc.parent_object_id = OBJECT_ID(N'dbo.authors')
  AND kc.[type] = 'UQ';

IF @AuthorsUniqueConstraint IS NOT NULL
BEGIN
    DECLARE @DropAuthorsUqSql nvarchar(max) =
        N'ALTER TABLE dbo.authors DROP CONSTRAINT ' + QUOTENAME(@AuthorsUniqueConstraint) + N';';
    EXEC sys.sp_executesql @DropAuthorsUqSql;
END
GO

CREATE UNIQUE NONCLUSTERED INDEX UIX_authors_user_id_notnull
ON authors (user_id)
WHERE user_id IS NOT NULL;
GO


-- Современные авторы (привязка к users)
INSERT INTO authors (user_id, first_name, last_name)
VALUES
    (3, 'Maria',  'Ivanova'),   -- user_id 3
    (4, 'Alex',   'Petrov'),    -- user_id 4
    (8, 'Victor', 'Lee');       -- user_id 8

-- Вставляем классических авторов на английском (user_id = NULL)
INSERT INTO authors (user_id, first_name, last_name)
VALUES
    (NULL, 'Fyodor',    'Dostoevsky'),
    (NULL, 'Leo',       'Tolstoy'),
    (NULL, 'Jane',      'Austen'),
    (NULL, 'Charles',   'Dickens'),
    (NULL, 'Alexander', 'Pushkin'),
    (NULL, 'Erich Maria','Remarque'),
    (NULL, 'Franz',     'Kafka');
GO


SELECT * FROM authors ;
GO



-- Вставка жанров на английском
INSERT INTO genres (genre_name)
VALUES
    ('Fantasy'),
    ('Detective'),
    ('Romance'),
    ('Science Fiction'),
    ('High Fantasy'),
    ('Classic'),
    ('Poetry'),
    ('Biography'),
    ('Psychology'),
    ('Business');
GO

-- Проверка (genre_id должен начинаться с 1 и идти до 10)
SELECT genre_id, genre_name FROM genres ORDER BY genre_id;
GO


-- Если нужно — очистить книги и связи перед повторной вставкой
DELETE FROM book_genres;
DELETE FROM books;
GO

INSERT INTO books (author_id, title, description, price, release_date, cover_image_url)
VALUES
    -- Modern (Maria Ivanova — author_id 28)
    (1, 'Shadows of the Forgotten Kingdom', 'Epic fantasy saga about a lost world', 12.99, '2023-05-15', NULL),

    -- Classics
    (4, 'Crime and Punishment', 'Psychological novel about guilt, morality and redemption', 8.50, '1866-01-01', NULL),
    (5, 'War and Peace', 'Epic historical novel set during Napoleonic wars', 14.99, '1865-01-01', NULL),
    (6, 'Pride and Prejudice', 'Romantic novel about love and social prejudice', 9.20, '1813-01-01', NULL),
    (7, 'Great Expectations', 'Coming-of-age story of ambition and identity', 10.50, '1861-01-01', NULL),
    (8, 'Eugene Onegin', 'Novel in verse about love, society and missed opportunities', 7.80, '1833-01-01', NULL),
    (9, 'All Quiet on the Western Front', 'Anti-war novel about the lost generation of WWI', 11.00, '1929-01-01', NULL),
    (10, 'The Trial', 'Surreal novel about bureaucracy and injustice', 9.90, '1925-01-01', NULL),
    (4, 'The Idiot', 'Story of a kind but naive prince in a corrupt society', 9.30, '1869-01-01', NULL),
    (5, 'Anna Karenina', 'Tragic tale of love, infidelity and society', 12.50, '1877-01-01', NULL);
GO

-- Проверка вставленных книг и их реальных book_id
SELECT book_id, title, author_id 
FROM books 
ORDER BY book_id;
GO



-- Сначала очистим старые связи (на всякий случай)
DELETE FROM book_genres;
GO

INSERT INTO book_genres (book_id, genre_id)
VALUES
    (1, 1), (1, 5),          -- Shadows of the Forgotten Kingdom: Fantasy + High Fantasy
    (2, 6), (2, 9),          -- Crime and Punishment: Classic + Psychology
    (3, 6), (3, 3),          -- War and Peace: Classic + Romance
    (4, 6), (4, 3),          -- Pride and Prejudice: Classic + Romance
    (5, 6), (5, 3),          -- Great Expectations: Classic + Romance
    (6, 6), (6, 7),          -- Eugene Onegin: Classic + Poetry
    (7, 6),                  -- All Quiet on the Western Front: Classic
    (8, 6), (8, 9),          -- The Trial: Classic + Psychology
    (9, 6), (9, 9),          -- The Idiot: Classic + Psychology
    (10, 6), (10, 3);        -- Anna Karenina: Classic + Romance
GO

-- -----------------------------
-- 6. publishers (2 publishers, owners: admin and moderator)
-- -----------------------------
INSERT INTO publishers (publisher_name, description, website, owner_id, is_active)
VALUES 
    ('Star World', 'Publisher of science fiction and fantasy books', 'https://starworld.com', 6, 1),
    ('TechBooks Press', 'Books on IT, business and self-development', 'https://techbooks.press', 5, 1);
GO


SELECT * FROM publishers ;
GO


-- -----------------------------
-- 7. publisher_members (members of publishers)
-- -----------------------------
INSERT INTO publisher_members (publisher_id, user_id, role, is_active)
VALUES 
    (1, 3, 'Chief Editor', 1),    -- Maria Ivanova
    (1, 9, 'Proofreader', 1),     -- Sarah Connor
    (2, 4, 'Author & Editor', 1), -- Alex Petrov
    (2, 6, 'Owner', 1);           -- Admin
GO

-- -----------------------------
-- 8. publisher_invitations (invitations)
-- -----------------------------
INSERT INTO publisher_invitations (publisher_id, email, role, status, invited_by)
VALUES 
    (1, 'new.editor@gmail.com', 'Editor', 'pending', 6),
    (2, 'julia.designer@ya.ru', 'Cover Designer', 'accepted', 5),
    (1, 'test@rejected.com', 'Illustrator', 'rejected', 6);
GO

-- -----------------------------
-- 9. purchases (book purchases)
-- -----------------------------
INSERT INTO purchases (user_id, book_id)
VALUES 
    (1, 1), (1, 3),      -- John bought two books
    (2, 2), (2, 5),      -- Anna bought two books
    (7, 4), (7, 6), (7, 8),  -- Kate bought three books
    (10, 7);             -- Bob bought one book
GO

-- -----------------------------
-- 10. wishlists (wishlists)
-- -----------------------------
INSERT INTO wishlists (user_id, book_id)
VALUES 
    (1, 10), (1, 1),      -- John's wishlist
    (2, 2), (2, 7),      -- Anna's wishlist
    (7, 4),              -- Kate's wishlist
    (10, 8), (10, 3);    -- Bob's wishlist
GO

-- -----------------------------
-- 11. email_verification_codes (for unverified or partially verified users)
-- -----------------------------
INSERT INTO email_verification_codes (user_id, code_hash, expires_at, attempts_left)
VALUES 
    (4, 'hashcode456', DATEADD(HOUR, 24, GETDATE()), 5),   -- Alex (author)
    (7, 'verify789hash', DATEADD(HOUR, 6, GETDATE()), 3),  -- Kate (user)
    (10, 'bobcode321', DATEADD(DAY, 1, GETDATE()), 5);     -- Bob (user)
GO




