# Report pages and layout

Canvas: 16:9, 1280 x 720. Theme: `powerbi/kri_theme.json` (View > Themes > Browse for themes).
Positions are `x, y, width, height` in pixels (Format pane > General > Properties > Size and position).

**On every page**
- Header band `0, 0, 1280, 56`: rectangle filled `#1A4D8F`. Title text box (white, 18 pt) at `16, 10`.
  Card with `[As Of Label]` (white, 10 pt, no background) at `1000, 14, 264, 28`.
- Slicer row `16, 64, 1248, 48`: **Month** (`DimDate[year_month_th]`, dropdown, single select),
  **Division** (`DimBusinessUnit[division]`), **Business unit** (`DimBusinessUnit[bu_code]`).
  Sync the three slicers across pages (View > Sync slicers).
- Page-level filter: `DimDate[is_data_period] = 1`.
- RAG colours: Green `#1E8E3E`, Amber `#F2A900`, Red `#D93025`, no data `#E0E0E0`.

**Build notes (learned while building the reference .pbix)**
- Charts with 23 months on the X axis and width under ~600 px scroll, because the minimum category width is
  20 px. Use `DimDate[month_start]` on the axis with X-axis Type = Continuous instead of `year_month_th`.
- Sort `FactAMLAlert[age_bucket]` by a calculated column built from `age_days`, not from `age_bucket` itself
  (that creates a circular dependency):
  `age_bucket_sort = SWITCH(TRUE(), [age_days] <= 7, 1, [age_days] <= 15, 2, [age_days] <= 30, 3, [age_days] <= 60, 4, 5)`
- Trend charts and full-history tables (BOT tracker, scenario matrix, workings) use Edit interactions = None
  from the Month slicer; cards, gauges and "selected month" visuals use Filter.
- In the new Card visual, display units are set per measure: Callout > Apply settings to > (measure) > Value.

---

## Page 1 - KRI Overview (executive page)

```
┌──────────────────────────────────────────────────────────────────────────────┐
│ Compliance KRI Overview                                Data as of 30 Nov 2026 │
├──────────────────────────────────────────────────────────────────────────────┤
│ [Month ▼]  [Division ▼]  [Business unit ▼]                                    │
├──────────┬──────────┬──────────┬─────────────────────────────────────────────┤
│  RED  1  │ AMBER 2  │ GREEN 5  │  KRI scorecard (table)                       │
├──────────┴──────────┴──────────┤  KRI | Value | ⬤ | ▲▼ | MoM | 3M avg | Thr.  │
│ RAG heat-map: KRI x month      │                                             │
│ (matrix, last 12 months)       │                                             │
├────────────────────────────────┴─────────────────────────────────────────────┤
│ RAG heat-map: business unit x KRI (selected month)                            │
└──────────────────────────────────────────────────────────────────────────────┘
```

| # | Visual | Position | Fields | Formatting |
|---|---|---|---|---|
| 1 | Card | `16, 120, 136, 80` | `[# KRIs Red]` | Label "Red KRIs", callout colour `#D93025` |
| 2 | Card | `160, 120, 136, 80` | `[# KRIs Amber]` | colour `#F2A900` |
| 3 | Card | `304, 120, 136, 80` | `[# KRIs Green]` | colour `#1E8E3E` |
| 4 | Table "KRI scorecard" | `456, 120, 808, 300` | `DimKRI[kri_label]`, `[KRI Value Display]`, `[KRI RAG Dot]`, `[KRI Trend Arrow]`, `[KRI MoM Change Display]`, `[KRI 3M Average]`, `DimKRI[threshold_label]`, `DimKRI[kri_owner]` | Cell elements: **font colour** of `KRI RAG Dot` = field value `[KRI RAG Colour]`; font colour of `KRI Trend Arrow` and `MoM` = field value `[KRI Trend Colour]`. Sort by `kri_label` (sorted by display_order). Rename columns: KRI, Value, RAG, Trend, MoM, 3-month avg, Appetite, Owner |
| 5 | Matrix "KRI trend heat-map" | `16, 208, 432, 212` | Rows `DimKRI[kri_code]`; Columns `DimDate[year_month_th]`; Values `[KRI Value]` | Background colour = field value `[KRI RAG Colour]`, font colour = field value `[KRI RAG Font Colour]`. Filter on visual: `DimDate[date]` *is in the last 12 calendar months* (relative date) **or** Top N 12 by `year_month_sort`. Turn off totals |
| 6 | Matrix "Business unit heat-map" | `16, 428, 1248, 280` | Rows `DimBusinessUnit[bu_code]`; Columns `DimKRI[kri_code]`; Values `[KRI Value]` | Same background / font rules as #5. Subtitle: "Red cells: " & `[# BU-KRI Cells Red]`. Turn off totals for rows; keep column total as "Bank" row |

Interactions: clicking a KRI in #4 filters #5 and #6. Right-click a KRI > **Drill through > KRI Detail**.

---

## Page 2 - AML Monitoring

| # | Visual | Position | Fields | Notes |
|---|---|---|---|---|
| 1 | 5 cards (multi-row card or new Card visual) | `16, 120, 1248, 80` | `[Alerts Generated]`, `[Open Alerts (As Of)]`, `[Aged Backlog % (As Of)]`, `[Avg Days to Close]`, `[STR Timeliness %]` | Conditional font colour on Aged Backlog % (rules: >15% red, >5% amber) |
| 2 | Line and clustered column chart "Alert flow and backlog" | `16, 208, 760, 250` | X `DimDate[year_month_th]`; Columns `[Alerts Generated]`, `[Alerts Closed]`; Line `[Open Alerts (As Of)]` | Ignore the Month slicer for this visual (Edit interactions > None) so it always shows the full trend. Add an annotation text box: "May-26: mule-account scenario S05 live" |
| 3 | Stacked column "Alerts by scenario" | `784, 208, 480, 250` | X `DimDate[year_month_th]`; Y `[Alerts Generated]`; Legend `DimScenario[scenario_label]` | Shows the S05 spike |
| 4 | Stacked bar "Open backlog at cut-off, by age" | `16, 466, 400, 242` | Y `DimBusinessUnit[bu_code]`; X `[Open Alerts (Current)]`; Legend `FactAMLAlert[age_bucket]` | `age_bucket` is measured at the data cut-off, so this visual always shows today's backlog (the measure ignores the Month slicer) |
| 5 | Table "Scenario effectiveness" | `424, 466, 440, 242` | `DimScenario[scenario_label]`, `[Alerts Closed]`, `[False Positive Rate]`, `[Escalation Rate]`, `[STR Conversion Rate]` | Data bars on False Positive Rate |
| 6 | Line chart "STR timeliness vs SLA" | `872, 466, 392, 242` | X `DimDate[year_month_th]`; Y `[STR Timeliness %]` | Constant line 95% (Analytics pane), Y axis 50%-100% |

---

## Page 3 - Policy Breaches

| # | Visual | Position | Fields | Notes |
|---|---|---|---|---|
| 1 | Cards | `16, 120, 1248, 80` | `[Breaches Detected]`, `[High/Critical Breaches]`, `[Breaches per 100 Staff]`, `[Aged Breach % (As Of)]`, `[Regulator-Reported Breaches]`, `[Financial Impact (THB)]` | |
| 2 | Stacked column "Breaches by severity" | `16, 208, 620, 250` | X `DimDate[year_month_th]`; Y `[Breaches Detected]`; Legend `FactPolicyBreach[severity]` | Legend sort by `severity_rank`; colours Low `#B0BEC5`, Medium `#8CB8DD`, High `#F2A900`, Critical `#D93025` |
| 3 | Matrix "BU x policy area" | `644, 208, 620, 250` | Rows `DimBusinessUnit[bu_code]`; Columns `DimPolicy[policy_area]`; Values `[Breaches Detected]` | Background colour scale white to `#D93025` |
| 4 | Line and clustered column "Root cause Pareto" | `16, 466, 620, 242` | X `FactPolicyBreach[root_cause]`; Column `[Breaches Detected]`; Line `[Root Cause Cumulative %]` | Sort by Breaches Detected desc; secondary axis 0-100%; constant line 80% |
| 5 | Decomposition tree | `644, 466, 620, 242` | Analyze `[Breaches Detected]`; Explain by `DimPolicy[regulator]`, `DimBusinessUnit[bu_code]`, `FactPolicyBreach[breach_category]`, `FactPolicyBreach[root_cause]` | |

---

## Page 4 - Audit & Regulatory Findings

| # | Visual | Position | Fields | Notes |
|---|---|---|---|---|
| 1 | Cards | `16, 120, 1248, 80` | `[Open Findings (As Of)]`, `[Overdue Findings (As Of)]`, `[Overdue Findings % (As Of)]`, `[High-Rated Overdue (As Of)]`, `[Closed Late %]` | |
| 2 | Line chart "Overdue % trend" | `16, 208, 620, 250` | X `DimDate[year_month_th]`; Y `[Overdue Findings % (As Of)]` | Constant lines 10% (amber) and 20% (red). Annotation: "Sep-25: BOT examination" |
| 3 | Clustered column "Open vs overdue by BU" | `644, 208, 620, 250` | X `DimBusinessUnit[bu_code]`; Y `[Open Findings (As Of)]`, `[Overdue Findings (As Of)]` | |
| 4 | Table "BOT examination tracker" | `16, 466, 760, 242` | `FactAuditFinding[finding_id]`, `engagement_name`, `DimBusinessUnit[bu_code]`, `rating`, `original_due_date`, `current_due_date`, `extension_count`, `status`, `overdue_bucket` | Visual filter `source = "BOT Examination"`; conditional icon on rating |
| 5 | Stacked bar "Findings by source and rating" | `784, 466, 480, 242` | Y `FactAuditFinding[source]`; X `[Findings Issued]`; Legend `rating` | |

---

## Page 5 - Mandatory Training

| # | Visual | Position | Fields | Notes |
|---|---|---|---|---|
| 1 | Gauge | `16, 120, 300, 200` | Value `[Training Completion % (As Of)]`; Target `[Training Target]`; min 0.8, max 1 | |
| 2 | Cards | `324, 120, 940, 80` | `[Training Due 12M (As Of)]`, `[Overdue Assignments (As Of)]`, `[Completed On Time % 12M]`, `[Avg Training Score]` | |
| 3 | Line chart "Completion trend" | `324, 208, 940, 250` | X `DimDate[year_month_th]`; Y `[Training Completion % (As Of)]`; Legend `DimBusinessUnit[division]` | Constant line 95%. Annotation "Feb-26: new AML/CFT course" |
| 4 | Matrix "Course x BU on-time completion" | `16, 466, 840, 242` | Rows `DimBusinessUnit[bu_code]`; Columns `DimCourse[course_code]`; Values `[Completed On Time % 12M]` | Background rules: <90% red, <95% amber, else green; Month slicer interaction = Filter |
| 5 | Bar "Overdue by BU" | `864, 466, 400, 242` | Y `DimBusinessUnit[bu_code]`; X `[Overdue Assignments (As Of)]` | |

---

## Page 6 - KRI Detail (drill-through, hidden from navigation)

Drill-through field: `DimKRI[kri_code]`, **Keep all filters = off**. The month reaches this page through the
synced Month slicer instead; with Keep all filters on, the month arrives as a drill filter that Edit
interactions cannot remove, and the trend chart collapses to a single month.

| # | Visual | Position | Fields | Notes |
|---|---|---|---|---|
| 1 | Card (text) | `16, 64, 1248, 40` | `[KRI Headline]` | Back button at top-left |
| 2 | Multi-row card "Definition" | `16, 112, 400, 300` | `DimKRI[definition]`, `numerator_def`, `denominator_def`, `threshold_label`, `kri_owner`, `direction` | |
| 3 | Line chart "Trend vs appetite" | `424, 112, 840, 300` | X `DimDate[year_month_th]`; Y `[KRI Value]`, `[KRI Green Threshold]`, `[KRI Red Threshold]` | Threshold lines dashed green / red; markers on KRI Value; edit interaction so the Month slicer does not filter it |
| 4 | Clustered bar "By business unit (selected month)" | `16, 420, 620, 288` | Y `DimBusinessUnit[bu_code]`; X `[KRI Value]` | Bar colour = field value `[KRI RAG Colour]` |
| 5 | Table "Workings" | `644, 420, 620, 288` | `DimDate[year_month_th]`, `[KRI Numerator]`, `[KRI Denominator]`, `[KRI Value Display]`, `[KRI RAG]` | Lets a reviewer re-perform the calculation; totals off, newest month first |

## Optional - Tooltip page "KRI mini trend"

Page size Tooltip (320 x 240), Page information > Allow use as tooltip. One line chart: `[KRI Value]` by
`DimDate[year_month_th]` plus the two threshold measures. Assign it as the report-page tooltip of the
scorecard table and heat-maps on Page 1.
