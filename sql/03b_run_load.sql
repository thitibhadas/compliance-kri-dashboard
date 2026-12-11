/* =====================================================================================
   03b_run_load.sql - runs the CSV load. Change the path to where you copied data/raw.
   The SQL Server service account must be able to read this folder.
   ===================================================================================== */
USE ComplianceKRI;
GO
EXEC etl.usp_load_csv @path = N'C:\ComplianceKRI\data\raw\';   -- >>> change this path <<<
GO
