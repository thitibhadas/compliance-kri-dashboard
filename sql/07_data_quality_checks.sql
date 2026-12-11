/* =====================================================================================
   07_data_quality_checks.sql
   Automated tests. Every check returns ONE row: check_name, failed_rows, result.
   A healthy load returns result = 'PASS' for every row.
   ===================================================================================== */
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
DECLARE @cutoff DATE = etl.fn_cutoff_date();
DECLARE @months INT = (SELECT COUNT(*) FROM dim.[date] WHERE is_month_end = 1
                       AND [date] BETWEEN (SELECT CAST(config_value AS DATE) FROM etl.config WHERE config_key = 'SNAPSHOT_START_DATE') AND @cutoff);

WITH checks AS (
    SELECT '01 Alerts closed before they were raised' AS check_name,
           (SELECT COUNT(*) FROM fact.aml_alert WHERE closed_date < alert_date) AS failed_rows
    UNION ALL
    SELECT '02 STR filed without escalation or before escalation',
           (SELECT COUNT(*) FROM fact.aml_alert
            WHERE str_filed_flag = 1 AND (escalated_flag = 0 OR str_filed_date < closed_date))
    UNION ALL
    SELECT '03 Open alerts with a final disposition',
           (SELECT COUNT(*) FROM fact.aml_alert WHERE closed_date IS NULL AND disposition <> 'Open')
    UNION ALL
    SELECT '04 Events dated after the data cut-off',
           (SELECT COUNT(*) FROM fact.aml_alert WHERE alert_date > @cutoff OR closed_date > @cutoff)
         + (SELECT COUNT(*) FROM fact.policy_breach WHERE detected_date > @cutoff OR resolved_date > @cutoff)
         + (SELECT COUNT(*) FROM fact.audit_finding WHERE issued_date > @cutoff OR closed_date > @cutoff)
    UNION ALL
    SELECT '05 Alerts handled by analyst not employed on that date',
           (SELECT COUNT(*) FROM fact.aml_alert a JOIN dim.employee e ON e.employee_key = a.analyst_employee_key
            WHERE a.closed_date IS NOT NULL
              AND (a.closed_date < e.hire_date OR a.closed_date > e.termination_date))
    UNION ALL
    SELECT '06 Breach status inconsistent with resolved_date',
           (SELECT COUNT(*) FROM fact.policy_breach
            WHERE (resolved_date IS NULL AND [status] = 'Closed') OR (resolved_date IS NOT NULL AND [status] <> 'Closed'))
    UNION ALL
    SELECT '07 Finding status inconsistent with closed_date',
           (SELECT COUNT(*) FROM fact.audit_finding
            WHERE (closed_date IS NULL AND [status] <> 'Open') OR (closed_date IS NOT NULL AND [status] <> 'Closed'))
    UNION ALL
    SELECT '08 Training assigned to someone not employed',
           (SELECT COUNT(*) FROM fact.training_assignment t JOIN dim.employee e ON e.employee_key = t.employee_key
            WHERE t.assigned_date < e.hire_date OR t.assigned_date >= e.termination_date)
    UNION ALL
    SELECT '09 Duplicate training assignment (employee x course x assigned date)',
           (SELECT COUNT(*) FROM (SELECT employee_key, course_key, assigned_date FROM fact.training_assignment
                                  GROUP BY employee_key, course_key, assigned_date HAVING COUNT(*) > 1) d)
    UNION ALL
    SELECT '10 KRI snapshot grid incomplete (months x KRIs x BUs)',
           ABS(@months * (SELECT COUNT(*) FROM dim.kri) * (SELECT COUNT(*) FROM dim.business_unit)
               - (SELECT COUNT(*) FROM fact.kri_snapshot))
    UNION ALL
    SELECT '11 Percentage KRI with numerator > denominator',
           (SELECT COUNT(*) FROM fact.kri_snapshot s JOIN dim.kri k ON k.kri_key = s.kri_key
            WHERE k.unit = '%' AND s.numerator > s.denominator)
    UNION ALL
    SELECT '12 RAG missing where a value exists',
           (SELECT COUNT(*) FROM fact.kri_snapshot WHERE kri_value IS NOT NULL AND rag_status IS NULL)
    UNION ALL
    SELECT '13 Reconcile KRI-AML-01 (latest month) snapshot vs. direct recount',
           (SELECT ABS(
                (SELECT SUM(s.numerator) FROM fact.kri_snapshot s JOIN dim.kri k ON k.kri_key = s.kri_key
                 WHERE k.kri_code = 'KRI-AML-01' AND s.snapshot_date = @cutoff)
              - (SELECT COUNT(*) FROM fact.aml_alert
                 WHERE alert_date <= @cutoff AND (closed_date IS NULL OR closed_date > @cutoff)
                   AND DATEDIFF(DAY, alert_date, @cutoff) > 30)))
    UNION ALL
    SELECT '14 Reconcile KRI-AUD-01 (latest month) snapshot vs. rpt view',
           (SELECT ABS(
                (SELECT SUM(s.numerator) FROM fact.kri_snapshot s JOIN dim.kri k ON k.kri_key = s.kri_key
                 WHERE k.kri_code = 'KRI-AUD-01' AND s.snapshot_date = @cutoff)
              - (SELECT SUM(is_overdue) FROM rpt.FactAuditFinding)))
)
SELECT check_name, CAST(failed_rows AS INT) AS failed_rows, CASE WHEN failed_rows = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM   checks
ORDER BY check_name;
GO
