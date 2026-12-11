/* 03c_run_load_sqlcmd.sql - used by run_all.sql only: loads the CSVs from the
   sqlcmd variable $(DataPath). Kept in its own file because the newer go-sqlcmd
   (winget install sqlcmd) mis-substitutes variables placed after a large :r include. */
EXEC ComplianceKRI.etl.usp_load_csv @path = N'$(DataPath)';
GO
