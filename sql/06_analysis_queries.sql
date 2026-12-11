/* =====================================================================================
   06_analysis_queries.sql
   Analytical queries a compliance analyst would run (and an interviewer may ask about).
   Techniques: window functions (LAG, running SUM, ROWS frames), gaps-and-islands,
   PIVOT, conditional aggregation, PERCENTILE_CONT, CROSS APPLY, point-in-time logic.
   ===================================================================================== */
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
DECLARE @cutoff DATE = etl.fn_cutoff_date();

/* Q1. Board scorecard: latest month, bank-wide, with MoM change and 3-month average ---- */
SELECT kri_code, kri_name, unit,
       kri_value, rag_status, prior_month_value, mom_change, rolling_3m_avg
FROM   rpt.vw_kri_scorecard_bankwide
WHERE  snapshot_date = @cutoff
ORDER BY display_order;

/* Q2. RAG heat-map: business unit x KRI for the latest month (PIVOT) ------------------ */
SELECT bu_code, [KRI-AML-01], [KRI-AML-02], [KRI-AML-03], [KRI-POL-01],
                [KRI-POL-02], [KRI-AUD-01], [KRI-AUD-02], [KRI-TRN-01]
FROM (
    SELECT b.bu_code, k.kri_code, COALESCE(s.rag_status, '-') AS rag_status
    FROM   fact.kri_snapshot s
    JOIN   dim.kri k            ON k.kri_key = s.kri_key
    JOIN   dim.business_unit b  ON b.bu_key  = s.bu_key
    WHERE  s.snapshot_date = @cutoff
) src
PIVOT (MAX(rag_status) FOR kri_code IN ([KRI-AML-01], [KRI-AML-02], [KRI-AML-03], [KRI-POL-01],
                                        [KRI-POL-02], [KRI-AUD-01], [KRI-AUD-02], [KRI-TRN-01])) p
ORDER BY bu_code;

/* Q3. Longest run of consecutive Red months per KRI (bank-wide) - gaps and islands ---- */
WITH s AS (
    SELECT kri_code, snapshot_date, rag_status,
           ROW_NUMBER() OVER (PARTITION BY kri_code ORDER BY snapshot_date)
         - ROW_NUMBER() OVER (PARTITION BY kri_code, rag_status ORDER BY snapshot_date) AS island
    FROM   rpt.vw_kri_scorecard_bankwide
), runs AS (
    SELECT kri_code, MIN(snapshot_date) AS run_start, MAX(snapshot_date) AS run_end, COUNT(*) AS months_red
    FROM   s
    WHERE  rag_status = 'Red'
    GROUP BY kri_code, island
)
SELECT kri_code, run_start, run_end, months_red,
       RANK() OVER (PARTITION BY kri_code ORDER BY months_red DESC, run_end DESC) AS run_rank
FROM   runs
ORDER BY kri_code, run_rank;

/* Q4. Early warning: KRIs that worsened 3 months in a row, even if still Green -------- */
WITH t AS (
    SELECT kri_code, snapshot_date, kri_value, rag_status, direction,
           LAG(kri_value, 1) OVER (PARTITION BY kri_code ORDER BY snapshot_date) AS v1,
           LAG(kri_value, 2) OVER (PARTITION BY kri_code ORDER BY snapshot_date) AS v2,
           LAG(kri_value, 3) OVER (PARTITION BY kri_code ORDER BY snapshot_date) AS v3
    FROM   rpt.vw_kri_scorecard_bankwide
)
SELECT kri_code, snapshot_date, v3, v2, v1, kri_value, rag_status
FROM   t
WHERE  (direction = 'Higher is worse'  AND kri_value > v1 AND v1 > v2 AND v2 > v3)
   OR  (direction = 'Higher is better' AND kri_value < v1 AND v1 < v2 AND v2 < v3)
ORDER BY snapshot_date DESC, kri_code;

/* Q5. AML funnel by scenario: volume, false-positive rate, escalation and STR rate ---- */
SELECT sc.scenario_code, sc.scenario_name,
       COUNT(*)                                                         AS alerts,
       SUM(CASE WHEN a.closed_date IS NOT NULL THEN 1 ELSE 0 END)       AS closed,
       CAST(AVG(CASE WHEN a.disposition = 'Closed - False Positive' THEN 1.0
                     WHEN a.closed_date IS NOT NULL THEN 0.0 END) AS DECIMAL(5,3)) AS false_positive_rate,
       CAST(AVG(CASE WHEN a.closed_date IS NOT NULL THEN CAST(a.escalated_flag AS DECIMAL) END) AS DECIMAL(5,3)) AS escalation_rate,
       SUM(CAST(a.str_filed_flag AS INT))                               AS str_filed,
       CAST(SUM(CAST(a.str_filed_flag AS INT)) * 1.0 / NULLIF(SUM(CAST(a.escalated_flag AS INT)), 0) AS DECIMAL(5,3)) AS str_conversion
FROM   fact.aml_alert a
JOIN   dim.aml_scenario sc ON sc.scenario_key = a.scenario_key
WHERE  a.alert_date >= '2025-01-01'
GROUP BY sc.scenario_code, sc.scenario_name
ORDER BY alerts DESC;

/* Q6. Before/after the mule-account scenario go-live (3 months each side) ------------- */
DECLARE @golive DATE = (SELECT go_live_date FROM dim.aml_scenario WHERE scenario_code = 'S05');
SELECT CASE WHEN a.alert_date < @golive THEN '1. Feb-Apr 2026 (before)' ELSE '2. May-Jul 2026 (after)' END AS period,
       COUNT(*) / 3                                                     AS alerts_per_month,
       AVG(DATEDIFF(DAY, a.alert_date, a.closed_date) * 1.0)            AS avg_days_to_close,
       AVG(CASE WHEN DATEDIFF(DAY, a.alert_date, COALESCE(a.closed_date, @cutoff)) > 30 THEN 1.0 ELSE 0 END) AS share_over_sla
FROM   fact.aml_alert a
WHERE  a.alert_date >= DATEADD(MONTH, -3, @golive) AND a.alert_date < DATEADD(MONTH, 3, @golive)
GROUP BY CASE WHEN a.alert_date < @golive THEN '1. Feb-Apr 2026 (before)' ELSE '2. May-Jul 2026 (after)' END
ORDER BY period;

/* Q7. Open alert backlog at cut-off by BU and age bucket (conditional aggregation) ---- */
SELECT CASE WHEN GROUPING(b.bu_code) = 1 THEN 'BANK TOTAL' ELSE b.bu_code END       AS bu_code,
       COUNT(*)                                                                         AS open_alerts,
       SUM(CASE WHEN DATEDIFF(DAY, a.alert_date, @cutoff) <= 15 THEN 1 ELSE 0 END)      AS [0-15d],
       SUM(CASE WHEN DATEDIFF(DAY, a.alert_date, @cutoff) BETWEEN 16 AND 30 THEN 1 ELSE 0 END) AS [16-30d],
       SUM(CASE WHEN DATEDIFF(DAY, a.alert_date, @cutoff) BETWEEN 31 AND 60 THEN 1 ELSE 0 END) AS [31-60d],
       SUM(CASE WHEN DATEDIFF(DAY, a.alert_date, @cutoff) > 60 THEN 1 ELSE 0 END)       AS [60d+]
FROM   fact.aml_alert a
JOIN   dim.business_unit b ON b.bu_key = a.bu_key
WHERE  a.closed_date IS NULL
GROUP BY ROLLUP (b.bu_code)
ORDER BY GROUPING(b.bu_code), open_alerts DESC;

/* Q8. Analyst productivity: alerts closed per analyst-month, median and P90 ----------- */
WITH m AS (
    SELECT a.analyst_employee_key, EOMONTH(a.closed_date) AS month_end, COUNT(*) AS closed
    FROM   fact.aml_alert a
    WHERE  a.closed_date >= '2025-01-01'
    GROUP BY a.analyst_employee_key, EOMONTH(a.closed_date)
)
SELECT DISTINCT month_end,
       COUNT(*) OVER (PARTITION BY month_end)                                         AS active_analysts,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY closed) OVER (PARTITION BY month_end) AS median_closed,
       PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY closed) OVER (PARTITION BY month_end) AS p90_closed
FROM   m
ORDER BY month_end;

/* Q9. Root-cause Pareto for policy breaches (running cumulative %) -------------------- */
WITH rc AS (
    SELECT root_cause, COUNT(*) AS breaches
    FROM   fact.policy_breach
    WHERE  detected_date >= '2025-01-01'
    GROUP BY root_cause
)
SELECT root_cause, breaches,
       CAST(breaches * 1.0 / SUM(breaches) OVER () AS DECIMAL(5,3))                          AS share,
       CAST(SUM(breaches) OVER (ORDER BY breaches DESC, root_cause ROWS UNBOUNDED PRECEDING) * 1.0
            / SUM(breaches) OVER () AS DECIMAL(5,3))                                         AS cumulative_share
FROM   rc
ORDER BY breaches DESC;

/* Q10. Repeat offenders: staff with 2+ breaches within any rolling 12 months ---------- */
SELECT e.employee_code, b.bu_code, e.role_title, p1.breach_id, p1.detected_date,
       x.breaches_in_12m
FROM   fact.policy_breach p1
CROSS APPLY (SELECT COUNT(*) AS breaches_in_12m
             FROM   fact.policy_breach p2
             WHERE  p2.employee_key = p1.employee_key
               AND  p2.detected_date >  DATEADD(MONTH, -12, p1.detected_date)
               AND  p2.detected_date <= p1.detected_date) x
JOIN   dim.employee e      ON e.employee_key = p1.employee_key
JOIN   dim.business_unit b ON b.bu_key = p1.bu_key
WHERE  x.breaches_in_12m >= 2
ORDER BY x.breaches_in_12m DESC, p1.detected_date DESC;

/* Q11. Breach severity trend by quarter with regulator-reported count ---------------- */
SELECT d.quarter_label,
       SUM(CASE WHEN p.severity = 'Critical' THEN 1 ELSE 0 END) AS critical,
       SUM(CASE WHEN p.severity = 'High'     THEN 1 ELSE 0 END) AS high,
       SUM(CASE WHEN p.severity = 'Medium'   THEN 1 ELSE 0 END) AS medium,
       SUM(CASE WHEN p.severity = 'Low'      THEN 1 ELSE 0 END) AS low,
       SUM(CAST(p.regulator_reported_flag AS INT))             AS reported_to_regulator,
       SUM(p.financial_impact_thb)                             AS financial_impact_thb
FROM   fact.policy_breach p
JOIN   dim.[date] d ON d.[date] = p.detected_date
WHERE  p.detected_date >= '2025-01-01'
GROUP BY d.[year], d.[quarter], d.quarter_label
ORDER BY d.[year], d.[quarter];

/* Q12. BOT examination findings: closure progress and overdue status ----------------- */
SELECT f.engagement_name AS bot_topic, f.rating,
       COUNT(*)                                                                      AS findings,
       SUM(CASE WHEN f.closed_date IS NOT NULL THEN 1 ELSE 0 END)                    AS closed,
       SUM(CASE WHEN f.closed_date > f.original_due_date THEN 1 ELSE 0 END)          AS closed_late,
       SUM(CASE WHEN f.closed_date IS NULL AND f.current_due_date < @cutoff THEN 1 ELSE 0 END) AS open_overdue,
       AVG(f.extension_count * 1.0)                                                  AS avg_extensions
FROM   fact.audit_finding f
WHERE  f.source = 'BOT Examination'
GROUP BY f.engagement_name, f.rating
ORDER BY f.engagement_name, CASE f.rating WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END;

/* Q13. 2026 AML/CFT e-learning: completion by BU at due date and today --------------- */
SELECT b.bu_code,
       COUNT(*)                                                                         AS assigned,
       CAST(AVG(CASE WHEN t.completed_date <= t.due_date THEN 1.0 ELSE 0 END) AS DECIMAL(5,3)) AS completed_by_due_date,
       CAST(AVG(CASE WHEN t.completed_date IS NOT NULL THEN 1.0 ELSE 0 END) AS DECIMAL(5,3))   AS completed_to_date,
       SUM(CASE WHEN t.completed_date IS NULL AND t.cancelled_date IS NULL THEN 1 ELSE 0 END) AS still_outstanding
FROM   fact.training_assignment t
JOIN   dim.training_course c ON c.course_key = t.course_key
JOIN   dim.business_unit b   ON b.bu_key = t.bu_key
WHERE  c.course_code = 'TRN-AML' AND t.assigned_date = '2026-02-01'
  AND  t.cancelled_date IS NULL
GROUP BY b.bu_code
ORDER BY completed_by_due_date;
GO
