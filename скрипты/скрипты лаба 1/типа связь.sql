IF EXISTS (SELECT 1 FROM sys.servers WHERE name = N'REMOTE_NODE')
    EXEC sp_dropserver @server = N'REMOTE_NODE', @droplogins = 'droplogins';
GO

EXEC sp_addlinkedserver 
   @server = 'REMOTE_NODE', 
   @srvproduct = '', 
   @provider = 'MSOLEDBSQL', 
   @datasrc = 'sql1,1433';
GO

EXEC sp_addlinkedsrvlogin 
   @rmtsrvname = 'REMOTE_NODE', 
   @useself = 'False', 
   @locallogin = NULL, 
   @rmtuser = 'sa', 
   @rmtpassword = 'P@ssw0rd2026Str0ng!';
GO

EXEC sp_serveroption 'REMOTE_NODE', 'rpc', 'true';
EXEC sp_serveroption 'REMOTE_NODE', 'rpc out', 'true';
GO

EXEC sp_linkedservers;



SELECT * 
FROM [REMOTE_NODE].[bookstore].[dbo].[books];






















USE master;
GO

CREATE MASTER KEY 
ENCRYPTION BY PASSWORD = 'P@ssw0rd2026Str0ng!';
GO


ALTER SERVICE MASTER KEY FORCE REGENERATE;
GO

