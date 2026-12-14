# Power BI semantic model

Star schema with 8 dimensions and 5 fact tables. Power BI imports the `rpt` views from SQL Server
(or the identical CSV files in `data/powerbi/`). Table names in the model = view names.

```
                        DimKRI ──────────────┐
                                             ▼
DimScenario ─┐                       FactKRISnapshot ◄── DimDate (snapshot_date)
DimCustomer ─┼─► FactAMLAlert ◄──┐           ▲
DimEmployee ─┘   (analyst)       │           │
     │                           │     DimBusinessUnit ──► every fact (bu_key)
     ├─────► FactPolicyBreach ◄── DimPolicy
     │
     └─────► FactTraining ◄────── DimCourse
                                  FactAuditFinding ◄── DimBusinessUnit, DimDate
```

## Relationships (all one-to-many, single direction, dimension filters fact)

| From (one side) | To (many side) | Active | Purpose |
|---|---|---|---|
| DimDate[date] | FactAMLAlert[alert_date] | Yes | alerts generated |
| DimDate[date] | FactAMLAlert[closed_date] | **No** | `USERELATIONSHIP` in Alerts Closed, Avg Days to Close |
| DimDate[date] | FactAMLAlert[str_filed_date] | **No** | `USERELATIONSHIP` in STRs Filed |
| DimDate[date] | FactPolicyBreach[detected_date] | Yes | breaches detected |
| DimDate[date] | FactPolicyBreach[resolved_date] | **No** | Avg Days to Resolve |
| DimDate[date] | FactAuditFinding[issued_date] | Yes | findings issued |
| DimDate[date] | FactAuditFinding[closed_date] | **No** | Findings Closed, Closed Late % |
| DimDate[date] | FactTraining[due_date] | Yes | assignments due |
| DimDate[date] | FactKRISnapshot[snapshot_date] | Yes | KRI trend |
| DimBusinessUnit[bu_key] | FactAMLAlert, FactPolicyBreach, FactAuditFinding, FactTraining, FactKRISnapshot [bu_key] | Yes | one BU slicer for every page |
| DimCustomer[customer_key] | FactAMLAlert[customer_key] | Yes | |
| DimScenario[scenario_key] | FactAMLAlert[scenario_key] | Yes | |
| DimEmployee[employee_key] | FactAMLAlert[analyst_employee_key] | Yes | analyst workload |
| DimEmployee[employee_key] | FactPolicyBreach[employee_key] | Yes | repeat breaches |
| DimEmployee[employee_key] | FactTraining[employee_key] | Yes | who is overdue |
| DimPolicy[policy_key] | FactPolicyBreach[policy_key] | Yes | |
| DimCourse[course_key] | FactTraining[course_key] | Yes | |
| DimKRI[kri_key] | FactKRISnapshot[kri_key] | Yes | |

**Do not** relate `DimEmployee[bu_key]` or `DimCustomer[home_bu_key]` to `DimBusinessUnit`. That
would create a second filter path to the facts (ambiguous model). Facts carry their own `bu_key`;
the `Headcount (As Of)` measure uses `TREATAS` to apply the BU filter to employees instead.

## Required settings

1. **Mark `DimDate` as date table** (Table tools > Mark as date table > column `date`). The time-intelligence
   measures (`DATEADD`, `DATESBETWEEN`) rely on this to clear filters on other date columns.
2. Sort `DimDate[year_month_th]` and `DimDate[month_name]` by `year_month_sort` / `month_number`
   (Column tools > Sort by column).
3. Sort `DimKRI[kri_label]` by `display_order`.
4. Hide all `*_key` columns and the fact-table date columns on the report view (users filter through `DimDate`).
5. CSV route only: check Power Query types. All `*_date` columns = Date, `year_month` and `year_month_th` = Text, flags and keys = Whole number.
6. Summarization: set `numerator`, `denominator`, `kri_value`, thresholds, `score`, `alert_score` to *Don't summarize*.
   Users should use measures, not implicit sums.

## Display folders and format strings

| Display folder | Measures | Format |
|---|---|---|
| 0 Date | As Of Date, As Of Label | `d mmm yyyy` |
| 1 KRI | KRI Value | Dynamic: `SWITCH(SELECTEDVALUE(DimKRI[unit]),"%","0.0%","days","0.0","0.00")` |
| 1 KRI | KRI Green/Red Threshold, KRI Prior Month Value, KRI MoM Change, KRI 3M Average | same dynamic format as KRI Value |
| 1 KRI | KRI RAG, KRI RAG Colour, KRI RAG Font Colour, KRI RAG Dot, KRI Value Display, KRI MoM Change Display, KRI Trend Arrow, KRI Trend Colour, KRI Headline, KRI Selected Name | Text |
| 1 KRI | # KRIs Red / Amber / Green, # BU-KRI Cells Red, KRI RAG Rank | `0` |
| 2 AML | Alerts Generated, Alerts Closed, Alerts Escalated, STRs Filed, STRs Filed Within SLA, Open Alerts (As Of), Open Alerts > 30d (As Of), Open Alerts (Current), Net Backlog Change | `#,0` |
| 2 AML | Escalation Rate, False Positive Rate, STR Timeliness %, STR Conversion Rate, Aged Backlog % (As Of) | `0.0%` |
| 2 AML | Avg Days to Close | `0.0` |
| 2 AML | Flagged Amount (THB m) | `#,0.0` |
| 3 Breaches | Breaches Detected, High/Critical Breaches, Regulator-Reported Breaches, Headcount (As Of), Open Breaches (As Of), Open Breaches > 60d (As Of) | `#,0` |
| 3 Breaches | Breaches per 100 Staff, Avg Days to Resolve | `0.00` / `0.0` |
| 3 Breaches | Aged Breach % (As Of), Root Cause Cumulative % | `0.0%` |
| 3 Breaches | Financial Impact (THB) | `#,0` |
| 4 Audit | Findings Issued, Findings Closed, Findings Closed Late, Open Findings (As Of), Overdue Findings (As Of), High-Rated Overdue (As Of) | `#,0` |
| 4 Audit | Closed Late %, Overdue Findings % (As Of) | `0.0%` |
| 4 Audit | Avg Extensions per Finding | `0.00` |
| 5 Training | Assignments Due, Training Due 12M (As Of), Training Completed 12M (As Of), Overdue Assignments (As Of) | `#,0` |
| 5 Training | Completed On Time %, Completed On Time % 12M, Training Completion % (As Of), Training Target | `0.0%` |
| 5 Training | Avg Training Score | `0.0` |

## Why the model looks like this (talking points for interviews)

- **Periodic snapshot fact for KRIs.** KRIs are calculated once in SQL (`etl.usp_build_kri_snapshot`) and stored
  with the thresholds in force. Reported history does not change if risk appetite is revised later, which is what
  auditors and the BOT expect from a KRI report.
- **Numerator / denominator, not percentages.** `KRI Value` divides sums, so a division or bank-wide total is
  correct. Averaging BU percentages would give small units the same weight as Bangkok Metro.
- **Point-in-time ("as of") measures.** Backlog, open breaches and overdue findings are states, not flows. They are
  evaluated at the last date in context using `created <= d AND (closed IS BLANK OR closed > d)`, so a month axis
  shows the backlog at each month-end.
- **Role-playing date dimension** with inactive relationships instead of duplicated date tables.
- **No personal data.** Employees and customers are codes only, which mirrors PDPA data-minimisation practice
  for a reporting layer.
