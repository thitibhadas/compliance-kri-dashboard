# Expected values (reconciliation)

Use these numbers to check that your Power BI measures match the SQL results.
All values are **bank-wide** (no BU filter), generated with `--seed 651`.
Source: `rpt.vw_kri_scorecard_bankwide` and direct SQL counts.

## KRI values

| KRI | Aug 2026 | RAG | Nov 2026 (cut-off) | RAG |
|---|---|---|---|---|
| KRI-AML-01 Aged AML alert backlog (> 30 days) | 17.6% | Red | 2.9% | Green |
| KRI-AML-02 Average alert closure time | 34.4 days | Red | 14.9 days | Green |
| KRI-AML-03 STR filed within 7 days of escalation | 71.0% | Red | 98.4% | Green |
| KRI-POL-01 Policy breaches per 100 staff | 1.34 | Green | 1.24 | Green |
| KRI-POL-02 Open breaches aged > 60 days | 29.4% | Amber | 12.5% | Green |
| KRI-AUD-01 Overdue audit findings | 7.8% | Green | 5.1% | Green |
| KRI-AUD-02 Findings closed after original due date | 31.3% | Amber | 18.2% | Green |
| KRI-TRN-01 Mandatory training completion | 97.7% | Green | 98.2% | Green |

In Power BI: set the Month slicer to **ส.ค. 69** (Aug 2026) or **พ.ย. 69** (Nov 2026) and compare with the
KRI scorecard table, or run the `EVALUATE` query at the bottom of `powerbi/measures.dax`.

## Point-in-time and flow measures

| Measure | Filter | Expected |
|---|---|---|
| `Alerts Generated` | Jan-Nov 2026 | 12,713 |
| `Open Alerts (As Of)` | Month = Nov 2026 | 308 |
| `Open Alerts (As Of)` | Month = Aug 2026 | 1,445 |
| `Breaches Detected` | Jan-Nov 2026 | 177 |
| `Open Findings (As Of)` | Month = Nov 2026 | 39 |
| `Overdue Findings (As Of)` | Month = Nov 2026 | 2 |
| `Headcount (As Of)` | Month = Nov 2026 | 964 |

## Red months, whole history (bank-wide)

| KRI | Red months | When |
|---|---|---|
| KRI-AML-03 | 4 | Jun-Sep 2026 |
| KRI-AML-02 | 3 | Jul-Sep 2026 |
| KRI-AUD-02 | 3 | Apr 2025, Feb 2026, Jul 2026 |
| KRI-AUD-01 | 2 | Jan-Feb 2026 |
| KRI-AML-01 | 1 | Aug 2026 |
| KRI-POL-01 | 1 | Apr 2026 |
| KRI-POL-02 | 1 | Jun 2025 |

If a number differs, the usual causes are: `DimDate` not marked as a date table, a missing inactive
relationship (`closed_date`, `str_filed_date`), or a BIT/boolean column imported as True/False.
