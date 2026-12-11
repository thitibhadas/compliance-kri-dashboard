/* =====================================================================================
   03_load_csv.sql
   Loads the generator CSV files (data/raw) into dim / fact tables.
   1) Copy the data/raw folder to a path the SQL Server service can read,
      e.g. C:\ComplianceKRI\data\raw\  (Windows)  or  /var/opt/mssql/data/kri/  (Linux/Docker)
   2) Run this script (creates the procedure), then run 03b_run_load.sql with your path.
   dim.date and dim.kri are NOT loaded here: 02_reference_data.sql builds them in T-SQL.
   ===================================================================================== */
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE etl.usp_load_csv
    @path NVARCHAR(400)       -- folder that holds the CSV files, ending with \ or /
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF RIGHT(@path, 1) NOT IN (NCHAR(92), N'/')          -- NCHAR(92) = backslash
        SET @path += CASE WHEN CHARINDEX(N'/', @path) > 0 THEN N'/' ELSE NCHAR(92) END;

    DECLARE @tables TABLE (load_order INT, table_name SYSNAME, file_name NVARCHAR(100));
    INSERT INTO @tables VALUES
        (1, 'dim.business_unit',          'dim_business_unit.csv'),
        (2, 'dim.employee',               'dim_employee.csv'),
        (3, 'dim.customer',               'dim_customer.csv'),
        (4, 'dim.aml_scenario',           'dim_aml_scenario.csv'),
        (5, 'dim.policy',                 'dim_policy.csv'),
        (6, 'dim.training_course',        'dim_training_course.csv'),
        (7, 'fact.aml_alert',             'fact_aml_alert.csv'),
        (8, 'fact.policy_breach',         'fact_policy_breach.csv'),
        (9, 'fact.audit_finding',         'fact_audit_finding.csv'),
        (10,'fact.training_assignment',   'fact_training_assignment.csv');

    BEGIN TRANSACTION;

    -- clear facts first (FK order), then dimensions
    DELETE FROM fact.kri_snapshot;
    DELETE FROM fact.training_assignment;
    DELETE FROM fact.audit_finding;
    DELETE FROM fact.policy_breach;
    DELETE FROM fact.aml_alert;
    DELETE FROM dim.training_course;
    DELETE FROM dim.policy;
    DELETE FROM dim.aml_scenario;
    DELETE FROM dim.customer;
    DELETE FROM dim.employee;
    DELETE FROM dim.business_unit;

    DECLARE @t SYSNAME, @f NVARCHAR(100), @sql NVARCHAR(MAX), @rows INT;
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT table_name, file_name FROM @tables ORDER BY load_order;
    OPEN c;
    FETCH NEXT FROM c INTO @t, @f;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @sql = N'BULK INSERT ' + @t + N' FROM ''' + REPLACE(@path + @f, '''', '''''') + N'''
                     WITH (FORMAT = ''CSV'', FIRSTROW = 2,
                           FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', KEEPNULLS, TABLOCK);';
        EXEC sys.sp_executesql @sql;
        SET @sql = N'SELECT @n = COUNT(*) FROM ' + @t + N';';
        EXEC sys.sp_executesql @sql, N'@n INT OUTPUT', @n = @rows OUTPUT;
        PRINT CONCAT(LEFT(@t + SPACE(30), 30), FORMAT(@rows, 'N0'), ' rows');
        FETCH NEXT FROM c INTO @t, @f;
    END
    CLOSE c; DEALLOCATE c;

    COMMIT TRANSACTION;
END
GO

