/* =====================================================================================
   04_kri_snapshot.sql
   etl.usp_build_kri_snapshot - calculates every KRI for every month-end x business unit
   and writes fact.kri_snapshot (periodic snapshot fact).

   Design choices
   - Each KRI is stored as numerator + denominator, not only as a ratio. Bank-wide or
     division-level values are then SUM(numerator) / SUM(denominator), so Power BI can
     roll up correctly ("ratio of sums", never "average of ratios").
   - "Open at month-end" uses point-in-time logic:
         created_date <= month_end AND (closed_date IS NULL OR closed_date > month_end)
     so history can be rebuilt at any time from the transactional facts.
   - Thresholds are copied into the snapshot row: reported RAG stays reproducible.
   Run:  EXEC etl.usp_build_kri_snapshot;                        -- full history
         EXEC etl.usp_build_kri_snapshot '2026-11-01', '2026-11-30';  -- one month
   ===================================================================================== */
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE etl.usp_build_kri_snapshot
    @from DATE = NULL,
    @to   DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @alert_sla  INT = (SELECT CAST(config_value AS INT) FROM etl.config WHERE config_key = 'AML_ALERT_SLA_DAYS');
    DECLARE @str_sla    INT = (SELECT CAST(config_value AS INT) FROM etl.config WHERE config_key = 'STR_FILING_SLA_DAYS');
    DECLARE @breach_age INT = (SELECT CAST(config_value AS INT) FROM etl.config WHERE config_key = 'BREACH_AGEING_DAYS');
    SET @from = COALESCE(@from, (SELECT CAST(config_value AS DATE) FROM etl.config WHERE config_key = 'SNAPSHOT_START_DATE'));
    SET @to   = COALESCE(@to,   (SELECT CAST(config_value AS DATE) FROM etl.config WHERE config_key = 'DATA_CUTOFF_DATE'));

    /* month-end x business-unit grid: guarantees a row even when a BU has no activity */
    DROP TABLE IF EXISTS #grid;
    SELECT d.[date] AS snapshot_date, d.month_start, b.bu_key
    INTO   #grid
    FROM   dim.[date] d
    CROSS JOIN dim.business_unit b
    WHERE  d.is_month_end = 1
      AND  d.[date] BETWEEN EOMONTH(@from) AND @to;

    DROP TABLE IF EXISTS #kri;
    CREATE TABLE #kri (
        snapshot_date DATE NOT NULL, kri_code VARCHAR(12) NOT NULL, bu_key INT NOT NULL,
        numerator DECIMAL(18,4) NOT NULL, denominator DECIMAL(18,4) NOT NULL);

    /* KRI-AML-01  aged backlog: open alerts older than SLA / all open alerts ----------- */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-AML-01', g.bu_key,
           COUNT(CASE WHEN DATEDIFF(DAY, a.alert_date, g.snapshot_date) > @alert_sla THEN 1 END),
           COUNT(a.alert_id)
    FROM   #grid g
    LEFT JOIN fact.aml_alert a
           ON  a.bu_key = g.bu_key
           AND a.alert_date <= g.snapshot_date
           AND (a.closed_date IS NULL OR a.closed_date > g.snapshot_date)
    GROUP BY g.snapshot_date, g.bu_key;

    /* KRI-AML-02  average days to close, alerts closed in the month ------------------- */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-AML-02', g.bu_key,
           COALESCE(SUM(DATEDIFF(DAY, a.alert_date, a.closed_date)), 0),
           COUNT(a.alert_id)
    FROM   #grid g
    LEFT JOIN fact.aml_alert a
           ON  a.bu_key = g.bu_key
           AND a.closed_date BETWEEN g.month_start AND g.snapshot_date
    GROUP BY g.snapshot_date, g.bu_key;

    /* KRI-AML-03  STR timeliness: escalation (= alert closed_date) to STR filing ------- */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-AML-03', g.bu_key,
           COUNT(CASE WHEN DATEDIFF(DAY, a.closed_date, a.str_filed_date) <= @str_sla THEN 1 END),
           COUNT(a.alert_id)
    FROM   #grid g
    LEFT JOIN fact.aml_alert a
           ON  a.bu_key = g.bu_key
           AND a.str_filed_flag = 1
           AND a.str_filed_date BETWEEN g.month_start AND g.snapshot_date
    GROUP BY g.snapshot_date, g.bu_key;

    /* KRI-POL-01  breaches detected in month per active headcount (x100 via scale_factor) */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-POL-01', g.bu_key,
           COALESCE(br.n, 0),
           hc.headcount
    FROM   #grid g
    OUTER APPLY (SELECT COUNT(*) AS n
                 FROM   fact.policy_breach p
                 WHERE  p.bu_key = g.bu_key
                   AND  p.detected_date BETWEEN g.month_start AND g.snapshot_date) br
    CROSS APPLY (SELECT COUNT(*) AS headcount
                 FROM   dim.employee e
                 WHERE  e.bu_key = g.bu_key
                   AND  e.hire_date <= g.snapshot_date
                   AND  (e.termination_date IS NULL OR e.termination_date > g.snapshot_date)) hc;

    /* KRI-POL-02  open breaches older than @breach_age days / all open breaches -------- */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-POL-02', g.bu_key,
           COUNT(CASE WHEN DATEDIFF(DAY, p.detected_date, g.snapshot_date) > @breach_age THEN 1 END),
           COUNT(p.breach_id)
    FROM   #grid g
    LEFT JOIN fact.policy_breach p
           ON  p.bu_key = g.bu_key
           AND p.detected_date <= g.snapshot_date
           AND (p.resolved_date IS NULL OR p.resolved_date > g.snapshot_date)
    GROUP BY g.snapshot_date, g.bu_key;

    /* KRI-AUD-01  open findings past current due date / all open findings ------------- */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-AUD-01', g.bu_key,
           COUNT(CASE WHEN f.current_due_date < g.snapshot_date THEN 1 END),
           COUNT(f.finding_id)
    FROM   #grid g
    LEFT JOIN fact.audit_finding f
           ON  f.bu_key = g.bu_key
           AND f.issued_date <= g.snapshot_date
           AND (f.closed_date IS NULL OR f.closed_date > g.snapshot_date)
    GROUP BY g.snapshot_date, g.bu_key;

    /* KRI-AUD-02  findings closed in month after ORIGINAL due date / closed in month --- */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-AUD-02', g.bu_key,
           COUNT(CASE WHEN f.closed_date > f.original_due_date THEN 1 END),
           COUNT(f.finding_id)
    FROM   #grid g
    LEFT JOIN fact.audit_finding f
           ON  f.bu_key = g.bu_key
           AND f.closed_date BETWEEN g.month_start AND g.snapshot_date
    GROUP BY g.snapshot_date, g.bu_key;

    /* KRI-TRN-01  completion of assignments due in trailing 12 months ----------------- */
    INSERT INTO #kri
    SELECT g.snapshot_date, 'KRI-TRN-01', g.bu_key,
           COUNT(CASE WHEN t.completed_date <= g.snapshot_date THEN 1 END),
           COUNT(t.assignment_id)
    FROM   #grid g
    LEFT JOIN fact.training_assignment t
           ON  t.bu_key = g.bu_key
           AND t.due_date >  DATEADD(YEAR, -1, g.snapshot_date)
           AND t.due_date <= g.snapshot_date
           AND (t.cancelled_date IS NULL OR t.cancelled_date > g.snapshot_date)
    GROUP BY g.snapshot_date, g.bu_key;

    /* write snapshot: value + RAG using the thresholds in force today ----------------- */
    BEGIN TRANSACTION;
    DELETE s
    FROM   fact.kri_snapshot s
    WHERE  s.snapshot_date IN (SELECT DISTINCT snapshot_date FROM #grid);

    INSERT INTO fact.kri_snapshot (snapshot_date, kri_key, bu_key, numerator, denominator,
                                   kri_value, rag_status, green_threshold, red_threshold)
    SELECT  k.snapshot_date, d.kri_key, k.bu_key, k.numerator, k.denominator,
            v.kri_value,
            CASE WHEN v.kri_value IS NULL THEN NULL
                 WHEN d.direction = 'Higher is worse' THEN
                      CASE WHEN v.kri_value <= d.green_threshold THEN 'Green'
                           WHEN v.kri_value >  d.red_threshold   THEN 'Red' ELSE 'Amber' END
                 ELSE CASE WHEN v.kri_value >= d.green_threshold THEN 'Green'
                           WHEN v.kri_value <  d.red_threshold   THEN 'Red' ELSE 'Amber' END
            END,
            d.green_threshold, d.red_threshold
    FROM    #kri k
    JOIN    dim.kri d ON d.kri_code = k.kri_code
    CROSS APPLY (SELECT CAST(CASE WHEN k.denominator > 0
                                  THEN k.numerator / k.denominator * d.scale_factor END AS DECIMAL(18,4)) AS kri_value) v;
    COMMIT TRANSACTION;

    SELECT COUNT(*) AS snapshot_rows_written,
           MIN(snapshot_date) AS first_month, MAX(snapshot_date) AS last_month
    FROM   fact.kri_snapshot
    WHERE  snapshot_date IN (SELECT DISTINCT snapshot_date FROM #grid);
END
GO

EXEC etl.usp_build_kri_snapshot;
GO
