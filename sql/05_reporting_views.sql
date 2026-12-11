/* =====================================================================================
   05_reporting_views.sql
   Semantic layer for Power BI. Power BI imports ONLY these rpt views, so table names in
   the model match the view names (DimDate, FactAMLAlert, ...). Derived columns that
   depend on the data cut-off date (ageing, overdue flags) are calculated here once,
   instead of in many DAX calculated columns.
   ===================================================================================== */
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* cut-off date helper ------------------------------------------------------------------ */
CREATE OR ALTER FUNCTION etl.fn_cutoff_date()
RETURNS DATE
AS
BEGIN
    RETURN (SELECT CAST(config_value AS DATE) FROM etl.config WHERE config_key = 'DATA_CUTOFF_DATE');
END
GO

/* ---------- dimensions --------------------------------------------------------------- */
CREATE OR ALTER VIEW rpt.DimDate AS
SELECT [date], date_key, [year], buddhist_year, [quarter], quarter_label, month_number, month_name,
       month_short, month_name_th, year_month, year_month_th, year_month_sort, month_start, month_end,
       CAST(is_month_end AS INT) AS is_month_end, day_of_week, day_name,
       CAST(is_business_day AS INT) AS is_business_day,
       CAST(is_data_period AS INT) AS is_data_period      -- INT, not BIT: Power BI would import BIT as True/False
FROM   dim.[date];
GO

CREATE OR ALTER VIEW rpt.DimBusinessUnit AS
SELECT bu_key, bu_code, bu_name, division, region,
       CASE is_front_office WHEN 1 THEN 'Front Office' ELSE 'Support Function' END AS office_type,
       planned_headcount
FROM   dim.business_unit;
GO

CREATE OR ALTER VIEW rpt.DimEmployee AS
SELECT employee_key, employee_code, bu_key, role_title, job_level, hire_date, termination_date, employment_status
FROM   dim.employee;
GO

CREATE OR ALTER VIEW rpt.DimCustomer AS
SELECT customer_key, customer_code, customer_type, segment, risk_rating,
       CASE pep_flag WHEN 1 THEN 'PEP' ELSE 'Non-PEP' END AS pep_status,
       home_bu_key, onboarding_date
FROM   dim.customer;
GO

CREATE OR ALTER VIEW rpt.DimScenario AS
SELECT scenario_key, scenario_code, CONCAT(scenario_code, ' ', scenario_name) AS scenario_label,
       scenario_name, description, typology, severity, go_live_date
FROM   dim.aml_scenario;
GO

CREATE OR ALTER VIEW rpt.DimPolicy AS
SELECT policy_key, policy_code, policy_name, policy_area, regulator, policy_owner
FROM   dim.policy;
GO

CREATE OR ALTER VIEW rpt.DimCourse AS
SELECT course_key, course_code, course_name, course_area, duration_minutes, audience, due_days
FROM   dim.training_course;
GO

CREATE OR ALTER VIEW rpt.DimKRI AS
SELECT kri_key, kri_code, kri_name, CONCAT(kri_code, ' ', kri_name) AS kri_label, kri_category,
       definition, numerator_def, denominator_def, unit, scale_factor, direction,
       green_threshold, red_threshold, kri_owner, frequency, display_order,
       CASE WHEN direction = 'Higher is worse'
            THEN CONCAT('Green <= ', FORMAT(green_threshold * CASE unit WHEN '%' THEN 100 ELSE 1 END, '0.##'),
                        IIF(unit = '%', '%', ''), ' | Red > ',
                        FORMAT(red_threshold * CASE unit WHEN '%' THEN 100 ELSE 1 END, '0.##'), IIF(unit = '%', '%', ''))
            ELSE CONCAT('Green >= ', FORMAT(green_threshold * CASE unit WHEN '%' THEN 100 ELSE 1 END, '0.##'),
                        IIF(unit = '%', '%', ''), ' | Red < ',
                        FORMAT(red_threshold * CASE unit WHEN '%' THEN 100 ELSE 1 END, '0.##'), IIF(unit = '%', '%', ''))
       END AS threshold_label
FROM   dim.kri;
GO

/* ---------- facts -------------------------------------------------------------------- */
CREATE OR ALTER VIEW rpt.FactAMLAlert AS
SELECT a.alert_id, a.alert_date, a.closed_date, a.str_filed_date,
       a.customer_key, a.bu_key, a.scenario_key, a.analyst_employee_key,
       a.alert_score, a.transaction_amount_thb, a.disposition,
       CAST(a.escalated_flag AS INT) AS escalated_flag,
       CAST(a.str_filed_flag AS INT) AS str_filed_flag,
       CASE WHEN a.closed_date IS NULL THEN 1 ELSE 0 END                       AS is_open,
       DATEDIFF(DAY, a.alert_date, a.closed_date)                              AS days_to_close,
       DATEDIFF(DAY, a.alert_date, COALESCE(a.closed_date, c.cutoff))          AS age_days,
       CASE WHEN DATEDIFF(DAY, a.alert_date, COALESCE(a.closed_date, c.cutoff)) > 30
            THEN 1 ELSE 0 END                                                  AS breached_sla_flag,
       CASE WHEN DATEDIFF(DAY, a.alert_date, COALESCE(a.closed_date, c.cutoff)) <= 7  THEN '0-7 days'
            WHEN DATEDIFF(DAY, a.alert_date, COALESCE(a.closed_date, c.cutoff)) <= 15 THEN '8-15 days'
            WHEN DATEDIFF(DAY, a.alert_date, COALESCE(a.closed_date, c.cutoff)) <= 30 THEN '16-30 days'
            WHEN DATEDIFF(DAY, a.alert_date, COALESCE(a.closed_date, c.cutoff)) <= 60 THEN '31-60 days'
            ELSE '60+ days' END                                                AS age_bucket,
       DATEDIFF(DAY, a.closed_date, a.str_filed_date)                          AS str_days_from_escalation,
       CASE WHEN a.str_filed_flag = 1 AND DATEDIFF(DAY, a.closed_date, a.str_filed_date) <= 7
            THEN 1 WHEN a.str_filed_flag = 1 THEN 0 END                        AS str_within_sla_flag
FROM   fact.aml_alert a
CROSS JOIN (SELECT etl.fn_cutoff_date() AS cutoff) c;
GO

CREATE OR ALTER VIEW rpt.FactPolicyBreach AS
SELECT b.breach_id, b.detected_date, b.occurred_date, b.resolved_date,
       b.policy_key, b.bu_key, b.employee_key, b.severity,
       CASE b.severity WHEN 'Critical' THEN 4 WHEN 'High' THEN 3 WHEN 'Medium' THEN 2 ELSE 1 END AS severity_rank,
       b.breach_category, b.root_cause, b.[status], b.financial_impact_thb,
       CAST(b.regulator_reported_flag AS INT) AS regulator_reported_flag,
       CASE WHEN b.resolved_date IS NULL THEN 1 ELSE 0 END                     AS is_open,
       DATEDIFF(DAY, b.occurred_date, b.detected_date)                         AS days_to_detect,
       DATEDIFF(DAY, b.detected_date, b.resolved_date)                         AS days_to_resolve,
       DATEDIFF(DAY, b.detected_date, COALESCE(b.resolved_date, c.cutoff))     AS age_days
FROM   fact.policy_breach b
CROSS JOIN (SELECT etl.fn_cutoff_date() AS cutoff) c;
GO

CREATE OR ALTER VIEW rpt.FactAuditFinding AS
SELECT f.finding_id, f.engagement_code, f.engagement_name, f.source, f.bu_key, f.rating,
       CASE f.rating WHEN 'High' THEN 3 WHEN 'Medium' THEN 2 ELSE 1 END       AS rating_rank,
       f.issued_date, f.original_due_date, f.current_due_date, f.extension_count, f.closed_date, f.[status],
       CASE WHEN f.closed_date IS NULL THEN 1 ELSE 0 END                       AS is_open,
       CASE WHEN f.closed_date IS NULL AND f.current_due_date < c.cutoff THEN 1 ELSE 0 END AS is_overdue,
       CASE WHEN f.closed_date IS NULL AND f.current_due_date < c.cutoff
            THEN DATEDIFF(DAY, f.current_due_date, c.cutoff) END               AS days_overdue,
       CASE WHEN f.closed_date IS NULL AND f.current_due_date >= c.cutoff THEN 'Not yet due'
            WHEN f.closed_date IS NULL AND DATEDIFF(DAY, f.current_due_date, c.cutoff) <= 30 THEN 'Overdue 1-30'
            WHEN f.closed_date IS NULL AND DATEDIFF(DAY, f.current_due_date, c.cutoff) <= 90 THEN 'Overdue 31-90'
            WHEN f.closed_date IS NULL THEN 'Overdue 90+'
            ELSE 'Closed' END                                                  AS overdue_bucket,
       CASE WHEN f.closed_date > f.original_due_date THEN 1
            WHEN f.closed_date IS NOT NULL THEN 0 END                          AS closed_late_flag
FROM   fact.audit_finding f
CROSS JOIN (SELECT etl.fn_cutoff_date() AS cutoff) c;
GO

CREATE OR ALTER VIEW rpt.FactTraining AS
SELECT t.assignment_id, t.employee_key, t.bu_key, t.course_key,
       t.assigned_date, t.due_date, t.completed_date, t.cancelled_date, t.score, t.[status],
       CASE WHEN t.completed_date IS NOT NULL THEN 1 ELSE 0 END                AS is_completed,
       CASE WHEN t.completed_date <= t.due_date THEN 1 ELSE 0 END              AS completed_on_time_flag,
       CASE WHEN t.completed_date > t.due_date THEN DATEDIFF(DAY, t.due_date, t.completed_date) END AS days_late
FROM   fact.training_assignment t;
GO

CREATE OR ALTER VIEW rpt.FactKRISnapshot AS
SELECT s.snapshot_date, s.kri_key, s.bu_key, s.numerator, s.denominator, s.kri_value, s.rag_status,
       CASE s.rag_status WHEN 'Red' THEN 3 WHEN 'Amber' THEN 2 WHEN 'Green' THEN 1 END AS rag_rank,
       s.green_threshold, s.red_threshold
FROM   fact.kri_snapshot s;
GO

/* ---------- SQL-side scorecard (also used to reconcile Power BI numbers) ------------- */
CREATE OR ALTER VIEW rpt.vw_kri_scorecard_bankwide AS
WITH bank AS (   -- ratio of sums across all BUs
    SELECT s.snapshot_date, k.kri_key, k.kri_code, k.kri_name, k.unit, k.direction,
           k.green_threshold, k.red_threshold, k.display_order,
           SUM(s.numerator) AS numerator, SUM(s.denominator) AS denominator,
           CAST(SUM(s.numerator) / NULLIF(SUM(s.denominator), 0) * MAX(k.scale_factor) AS DECIMAL(18,4)) AS kri_value
    FROM   fact.kri_snapshot s
    JOIN   dim.kri k ON k.kri_key = s.kri_key
    GROUP BY s.snapshot_date, k.kri_key, k.kri_code, k.kri_name, k.unit, k.direction,
             k.green_threshold, k.red_threshold, k.display_order
)
SELECT b.*,
       CASE WHEN b.kri_value IS NULL THEN NULL
            WHEN b.direction = 'Higher is worse' THEN
                 CASE WHEN b.kri_value <= b.green_threshold THEN 'Green'
                      WHEN b.kri_value >  b.red_threshold   THEN 'Red' ELSE 'Amber' END
            ELSE CASE WHEN b.kri_value >= b.green_threshold THEN 'Green'
                      WHEN b.kri_value <  b.red_threshold   THEN 'Red' ELSE 'Amber' END
       END AS rag_status,
       LAG(b.kri_value) OVER (PARTITION BY b.kri_key ORDER BY b.snapshot_date) AS prior_month_value,
       b.kri_value - LAG(b.kri_value) OVER (PARTITION BY b.kri_key ORDER BY b.snapshot_date) AS mom_change,
       AVG(b.kri_value) OVER (PARTITION BY b.kri_key ORDER BY b.snapshot_date
                              ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rolling_3m_avg
FROM   bank b;
GO
