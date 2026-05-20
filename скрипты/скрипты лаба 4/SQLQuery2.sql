USE bookstore;
GO



SELECT user_id, email, first_name, last_name, user_type
FROM users


UPDATE users
SET first_name = 'Johnny',
    last_name = 'Doe-Updated'
WHERE user_id = 1;

SELECT user_id, email, first_name, last_name, user_type
FROM users


BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/backup/lab4_diff1.bak'
WITH DIFFERENTIAL;




SELECT book_id, title, price
FROM books


UPDATE books
SET price = price + 5
WHERE book_id = 1;


SELECT book_id, title, price
FROM books


BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/backup/lab4_diff2.bak'
WITH DIFFERENTIAL;




SELECT publisher_id, publisher_name, website
FROM publishers
WHERE publisher_id = 1;

UPDATE publishers
SET website = 'https://techbooks.press-updated'
WHERE publisher_id = 1;

SELECT publisher_id, publisher_name, website
FROM publishers
WHERE publisher_id = 1;

BACKUP DATABASE bookstore
TO DISK = '/var/opt/mssql/backup/lab4_diff3.bak'
WITH DIFFERENTIAL;



BACKUP LOG bookstore
TO DISK = '/var/opt/mssql/backup/bookstore_LOG_Final.trn'
WITH COMPRESSION, STATS = 10;
GO


SELECT * FROM publishers
