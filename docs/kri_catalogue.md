# KRI catalogue

Eight monthly Key Risk Indicators for a fictional Thai commercial bank. Thresholds express risk appetite:
**Green** = within appetite, **Amber** = within tolerance (action plan needed), **Red** = outside tolerance
(escalate to the Risk Oversight / Audit Committee).

Every KRI is stored as numerator / denominator so it can be rolled up from business unit to bank level.

| Code | KRI | Numerator | Denominator | Unit | Green | Red | Owner |
|---|---|---|---|---|---|---|---|
| KRI-AML-01 | Aged AML alert backlog (> 30 days) | Open alerts at month-end older than 30 days | All open alerts at month-end | % | ≤ 5% | > 15% | Head of AML |
| KRI-AML-02 | Average alert closure time | Sum of days-to-close, alerts closed in month | Alerts closed in month | days | ≤ 15 | > 25 | Head of AML |
| KRI-AML-03 | STR filed within 7 days of escalation | STRs filed in month within 7 days | STRs filed in month | % | ≥ 95% | < 90% | MLRO |
| KRI-POL-01 | Policy breaches per 100 staff | Breaches detected in month | Active headcount at month-end | per 100 | ≤ 1.75 | > 2.25 | Chief Compliance Officer |
| KRI-POL-02 | Open breaches aged > 60 days | Open breaches detected > 60 days ago | All open breaches at month-end | % | ≤ 15% | > 30% | Chief Compliance Officer |
| KRI-AUD-01 | Overdue audit findings | Open findings past current due date | All open findings | % | ≤ 10% | > 20% | Chief Risk Officer |
| KRI-AUD-02 | Findings closed after original due date | Findings closed in month after original due date | Findings closed in month | % | ≤ 25% | > 40% | Chief Risk Officer |
| KRI-TRN-01 | Mandatory training completion | Assignments due in trailing 12 months, completed by month-end | Same, excluding leavers | % | ≥ 95% | < 90% | Head of Compliance Training |

## Why these KRIs

- **AML-01 / AML-02 / AML-03** follow the alert lifecycle: is the team keeping up (backlog), how fast
  (cycle time), and is the regulatory output on time (STR to AMLO). A backlog can look fine on volume
  while the oldest alerts quietly age, which is why ageing is measured separately from cycle time.
- **POL-01** is normalised per 100 staff so large and small units can be compared.
- **POL-02 / AUD-01** measure remediation discipline: problems that are known but not fixed.
- **AUD-02** uses the *original* due date, so repeated extensions cannot hide slow remediation.
- **TRN-01** is a lagging people indicator; a trailing 12-month window avoids a meaningless 0% in months
  where no course is due.

## Configurable parameters (`etl.config`)

| Key | Default | Used by |
|---|---|---|
| `AML_ALERT_SLA_DAYS` | 30 | KRI-AML-01 |
| `STR_FILING_SLA_DAYS` | 7 | KRI-AML-03 |
| `BREACH_AGEING_DAYS` | 60 | KRI-POL-02 |
| `DATA_CUTOFF_DATE` | 2026-11-30 | snapshot range, ageing in `rpt` views |
| `SNAPSHOT_START_DATE` | 2025-01-31 | first month calculated |

The SLAs and thresholds are illustrative internal standards for a fictional bank, not regulatory limits.

## Built-in data stories (what the dashboard should reveal)

1. **AML capacity crunch, May-Sep 2026.** A new mule-account scenario (S05, บัญชีม้า) adds ~35% more
   alerts. Backlog ageing, closure time and STR timeliness all turn Red. Eight analysts join in Aug 2026 and
   scenario tuning in Sep 2026 bring the KRIs back to Green by Nov 2026.
2. **BOT examination, Sep 2025.** A batch of findings with tight due dates. Many are closed late, so
   KRI-AUD-01 turns Red in Jan-Feb 2026 and KRI-AUD-02 stays elevated.
3. **New AML/CFT e-learning, Feb 2026.** A longer course lowers on-time completion, worst in Retail
   Northeast and Hire Purchase (KRI-TRN-01 Amber in Mar-Apr 2026).
4. **Hire Purchase conduct issue, Jan-Apr 2026.** Collection-practice breaches push KRI-POL-01 Red in Apr 2026.
