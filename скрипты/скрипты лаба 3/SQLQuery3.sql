SELECT TOP 10 * FROM bookstore.dbo.authors


USE master;
GO

CREATE SERVER AUDIT [Lab3_Security_Audit]
TO FILE (
    FILEPATH = N'/var/opt/mssql/data/',
    MAXSIZE = 50 MB,
    MAX_ROLLOVER_FILES = 10,
    RESERVE_DISK_SPACE = OFF
)
WITH (
    QUEUE_DELAY = 1000,
    ON_FAILURE = CONTINUE
);
GO

ALTER SERVER AUDIT [Lab3_Security_Audit] WITH (STATE = ON);
GO


USE bookstore;
GO

CREATE DATABASE AUDIT SPECIFICATION [Lab3_ProjectDB_Audit]
FOR SERVER AUDIT [Lab3_Security_Audit]
    ADD (SELECT, INSERT, UPDATE, DELETE ON DATABASE::[bookstore] BY public),
    ADD (SCHEMA_OBJECT_ACCESS_GROUP),               
    ADD (DATABASE_OBJECT_ACCESS_GROUP);            
GO

ALTER DATABASE AUDIT SPECIFICATION [Lab3_ProjectDB_Audit] WITH (STATE = ON);
GO


--просмотр последних событий аудита
SELECT 
    event_time, 
    action_id, 
    succeeded, 
    server_principal_name, 
    database_name, 
    object_name, 
    statement
FROM sys.fn_get_audit_file('/var/opt/mssql/data/*.sqlaudit', DEFAULT, DEFAULT)
ORDER BY event_time DESC;

