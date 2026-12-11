/* =====================================================================================
   run_all.sql - builds everything in one go with sqlcmd (or SSMS in SQLCMD mode:
   Query > SQLCMD Mode). Run from the sql/ folder:

     sqlcmd -S localhost -E -I -i run_all.sql -v DataPath="C:\ComplianceKRI\data\raw"

   -E = Windows authentication (use -U sa -P <password> for SQL authentication)
   -I = QUOTED_IDENTIFIER ON (needed for the filtered index)
   ===================================================================================== */
:on error exit
:r 00_create_database.sql
:r 01_schema.sql
:r 02_reference_data.sql
:r 03_load_csv.sql
EXEC ComplianceKRI.etl.usp_load_csv @path = N'$(DataPath)';
GO
:r 04_kri_snapshot.sql
:r 05_reporting_views.sql
:r 07_data_quality_checks.sql
