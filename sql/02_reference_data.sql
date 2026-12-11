/* =====================================================================================
   02_reference_data.sql
   1) Builds dim.date in pure T-SQL (2024-01-01 .. 2026-12-31) with Thai month names
      and Buddhist-era year (พ.ศ.).
   2) Loads the KRI catalogue with risk-appetite thresholds (dim.kri).
   ===================================================================================== */
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;

/* ---------- 1) date dimension ------------------------------------------------------ */
DECLARE @start DATE = '2024-01-01', @end DATE = '2026-12-31';
DECLARE @data_start DATE = '2025-01-01';
DECLARE @cutoff DATE = (SELECT CAST(config_value AS DATE) FROM etl.config WHERE config_key = 'DATA_CUTOFF_DATE');

DELETE FROM dim.[date];

WITH n AS (                                  -- tally table: 0 .. 1,199
    SELECT TOP (DATEDIFF(DAY, @start, @end) + 1)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
), d AS (
    SELECT DATEADD(DAY, i, @start) AS dt FROM n
)
INSERT INTO dim.[date]
SELECT  dt,
        CONVERT(INT, CONVERT(CHAR(8), dt, 112)),
        YEAR(dt),
        YEAR(dt) + 543,
        DATEPART(QUARTER, dt),
        CONCAT('Q', DATEPART(QUARTER, dt), ' ', YEAR(dt)),
        MONTH(dt),
        DATENAME(MONTH, dt),
        LEFT(DATENAME(MONTH, dt), 3),
        CHOOSE(MONTH(dt), N'มกราคม', N'กุมภาพันธ์', N'มีนาคม', N'เมษายน', N'พฤษภาคม', N'มิถุนายน',
                          N'กรกฎาคม', N'สิงหาคม', N'กันยายน', N'ตุลาคม', N'พฤศจิกายน', N'ธันวาคม'),
        FORMAT(dt, 'yyyy-MM'),
        CONCAT(CHOOSE(MONTH(dt), N'ม.ค.', N'ก.พ.', N'มี.ค.', N'เม.ย.', N'พ.ค.', N'มิ.ย.',
                                 N'ก.ค.', N'ส.ค.', N'ก.ย.', N'ต.ค.', N'พ.ย.', N'ธ.ค.'),
               N' ', RIGHT(CAST(YEAR(dt) + 543 AS CHAR(4)), 2)),
        YEAR(dt) * 100 + MONTH(dt),
        DATEFROMPARTS(YEAR(dt), MONTH(dt), 1),
        EOMONTH(dt),
        CASE WHEN dt = EOMONTH(dt) THEN 1 ELSE 0 END,
        (DATEDIFF(DAY, '1900-01-01', dt) % 7) + 1,                 -- 1900-01-01 was a Monday
        DATENAME(WEEKDAY, dt),
        CASE WHEN (DATEDIFF(DAY, '1900-01-01', dt) % 7) >= 5 THEN 0
             WHEN FORMAT(dt, 'MMdd') IN ('0101','0406','0413','0414','0415','0501','0603','0728',
                                         '0812','1013','1023','1205','1210','1231') THEN 0
             ELSE 1 END,
        CASE WHEN dt BETWEEN @data_start AND @cutoff THEN 1 ELSE 0 END
FROM d;

PRINT CONCAT('dim.date rows: ', @@ROWCOUNT);
GO

/* ---------- 2) KRI catalogue ------------------------------------------------------- */
DELETE FROM dim.kri;
INSERT INTO dim.kri (kri_key, kri_code, kri_name, kri_category, definition, numerator_def, denominator_def,
                     unit, scale_factor, direction, green_threshold, red_threshold, kri_owner, display_order)
VALUES
 (1, 'KRI-AML-01', N'Aged AML alert backlog (> 30 days)', N'AML/CFT',
     N'Share of open transaction-monitoring alerts at month-end that are older than the 30-day internal SLA.',
     N'Open alerts at month-end with age > 30 days', N'All open alerts at month-end',
     '%', 1, 'Higher is worse', 0.05, 0.15, N'Head of AML', 1),
 (2, 'KRI-AML-02', N'Average alert closure time', N'AML/CFT',
     N'Average calendar days from alert generation to disposition, for alerts closed during the month.',
     N'Sum of days-to-close for alerts closed in the month', N'Number of alerts closed in the month',
     'days', 1, 'Higher is worse', 15, 25, N'Head of AML', 2),
 (3, 'KRI-AML-03', N'STR filed within 7 days of escalation', N'AML/CFT',
     N'Share of suspicious transaction reports (STR) submitted to AMLO within 7 days of the alert being escalated.',
     N'STRs filed in the month within 7 days of escalation', N'All STRs filed in the month',
     '%', 1, 'Higher is better', 0.95, 0.90, N'MLRO', 3),
 (4, 'KRI-POL-01', N'Policy breaches per 100 staff', N'Policy Compliance',
     N'Number of policy breaches detected in the month per 100 active employees at month-end.',
     N'Breaches detected in the month', N'Active headcount at month-end',
     'per 100', 100, 'Higher is worse', 1.75, 2.25, N'Chief Compliance Officer', 4),
 (5, 'KRI-POL-02', N'Open breaches aged > 60 days', N'Policy Compliance',
     N'Share of breaches still open at month-end that were detected more than 60 days earlier.',
     N'Open breaches at month-end with age > 60 days', N'All open breaches at month-end',
     '%', 1, 'Higher is worse', 0.15, 0.30, N'Chief Compliance Officer', 5),
 (6, 'KRI-AUD-01', N'Overdue audit findings', N'Audit & Assurance',
     N'Share of open audit, compliance-testing and regulatory findings that are past their current due date at month-end.',
     N'Open findings past current due date', N'All open findings at month-end',
     '%', 1, 'Higher is worse', 0.10, 0.20, N'Chief Risk Officer', 6),
 (7, 'KRI-AUD-02', N'Findings closed after original due date', N'Audit & Assurance',
     N'Share of findings closed in the month whose closure was later than the originally agreed due date.',
     N'Findings closed in the month after original due date', N'Findings closed in the month',
     '%', 1, 'Higher is worse', 0.25, 0.40, N'Chief Risk Officer', 7),
 (8, 'KRI-TRN-01', N'Mandatory training completion', N'People & Culture',
     N'Share of mandatory training assignments due in the trailing 12 months that are completed by month-end (leavers excluded).',
     N'Assignments due in trailing 12 months and completed by month-end', N'Assignments due in trailing 12 months, excluding cancelled',
     '%', 1, 'Higher is better', 0.95, 0.90, N'Head of Compliance Training', 8);
PRINT CONCAT('dim.kri rows: ', @@ROWCOUNT);
GO
