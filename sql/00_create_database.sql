/* =====================================================================================
   00_create_database.sql
   Compliance & KRI Monitoring - creates the database and schemas.
   Target: Microsoft SQL Server 2019+ (Developer / Express editions are free).
   Schemas:
     dim  - conformed dimensions (who / what / where / when)
     fact - transactional facts + monthly KRI snapshot
     etl  - configuration, load and KRI calculation procedures
     rpt  - reporting views; Power BI connects to this schema only
   ===================================================================================== */
IF DB_ID(N'ComplianceKRI') IS NULL
    CREATE DATABASE ComplianceKRI;
GO
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF SCHEMA_ID(N'dim')  IS NULL EXEC (N'CREATE SCHEMA dim');
IF SCHEMA_ID(N'fact') IS NULL EXEC (N'CREATE SCHEMA fact');
IF SCHEMA_ID(N'etl')  IS NULL EXEC (N'CREATE SCHEMA etl');
IF SCHEMA_ID(N'rpt')  IS NULL EXEC (N'CREATE SCHEMA rpt');
GO
