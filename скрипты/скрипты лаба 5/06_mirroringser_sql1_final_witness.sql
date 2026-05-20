-- =============================================
-- ЗАПУСКАТЬ НА: sql1
-- ФАЗА: 6 из 6 - финальный запуск mirroring
-- ЗАВИСИМОСТИ: шаги 1-5 выполнены, sql2 уже установил PARTNER
-- =============================================
USE master;
GO
ALTER DATABASE bookstore_Mirror
SET PARTNER = 'TCP://sql2.localnet:5022';
GO
ALTER DATABASE bookstore_Mirror
SET WITNESS = 'TCP://sql3.localnet:5022';
GO
SELECT name, mirroring_state_desc, mirroring_role_desc, mirroring_witness_state_desc
FROM sys.database_mirroring dm
JOIN sys.databases d ON dm.database_id = d.database_id
WHERE d.name = 'bookstore_Mirror';
GO
