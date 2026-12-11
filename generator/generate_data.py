"""
Synthetic data generator for the Compliance & KRI Monitoring Dashboard.

Creates a fictional Thai commercial bank ("Siam Horizon Bank") with:
  - business units, employees, customers (no names: PDPA-friendly by design)
  - AML transaction-monitoring alerts, simulated with a real work queue
  - policy breaches, audit findings, mandatory training assignments

Every number is synthetic. The data contains three deliberate "stories" so the
dashboard has something to find:
  1. May 2026: a new mule-account (บัญชีม้า) scenario goes live, alert volume jumps,
     the AML backlog ages and STR timeliness drops. Extra analysts join in Aug 2026
     and the backlog recovers by Oct/Nov 2026.
  2. Sep 2025: a Bank of Thailand examination issues a batch of findings. Many are
     closed late, so overdue findings peak in early 2026.
  3. Feb 2026: a new, longer AML/CFT e-learning launches. Completion dips in
     Mar-Apr 2026, worst in Retail Northeast and Hire Purchase.

Usage:
    python generate_data.py --out ../data/raw --seed 651
Requires: Python 3.9+, numpy, pandas
"""
from __future__ import annotations

import argparse
from collections import deque
from datetime import date, timedelta
from pathlib import Path

import numpy as np
import pandas as pd

DATA_START = date(2024, 10, 1)   # warm-up so the AML queue is not empty in Jan 2025
CUTOFF = date(2026, 11, 30)      # data cut-off / "today" of the dataset
DATE_DIM_START = date(2024, 1, 1)
DATE_DIM_END = date(2026, 12, 31)

THAI_MONTHS = ["มกราคม", "กุมภาพันธ์", "มีนาคม", "เมษายน", "พฤษภาคม", "มิถุนายน",
               "กรกฎาคม", "สิงหาคม", "กันยายน", "ตุลาคม", "พฤศจิกายน", "ธันวาคม"]
THAI_MONTHS_ABBR = ["ม.ค.", "ก.พ.", "มี.ค.", "เม.ย.", "พ.ค.", "มิ.ย.",
                    "ก.ค.", "ส.ค.", "ก.ย.", "ต.ค.", "พ.ย.", "ธ.ค."]

# Thai public holidays used to flag business days (fixed-date subset, good enough for synthetic data)
FIXED_HOLIDAYS = {(1, 1), (4, 6), (4, 13), (4, 14), (4, 15), (5, 1), (6, 3), (7, 28),
                  (8, 12), (10, 13), (10, 23), (12, 5), (12, 10), (12, 31)}

# --------------------------------------------------------------------------------------
# Reference data
# --------------------------------------------------------------------------------------
BUSINESS_UNITS = [
    # code, name, division, region, headcount, breach_mult, training_mult(completion), is_front_office
    ("RB-BKK", "Retail Banking - Bangkok Metro", "Retail Banking", "Bangkok", 180, 1.00, 1.00, 1),
    ("RB-CEN", "Retail Banking - Central & East", "Retail Banking", "Central", 70, 0.95, 1.00, 1),
    ("RB-NTH", "Retail Banking - North", "Retail Banking", "North", 70, 1.05, 0.98, 1),
    ("RB-NE", "Retail Banking - Northeast", "Retail Banking", "Northeast", 80, 1.40, 0.93, 1),
    ("RB-STH", "Retail Banking - South", "Retail Banking", "South", 60, 1.00, 0.99, 1),
    ("SME", "SME Banking", "Commercial Banking", "Bangkok", 70, 1.10, 0.99, 1),
    ("CB", "Corporate Banking", "Commercial Banking", "Bangkok", 50, 0.80, 1.01, 1),
    ("WM", "Wealth Management", "Wealth & Investment", "Bangkok", 45, 1.15, 1.00, 1),
    ("TRS", "Treasury & Markets", "Wealth & Investment", "Bangkok", 30, 1.25, 1.02, 1),
    ("HP", "Hire Purchase (Auto Loans)", "Consumer Lending", "Nationwide", 110, 1.35, 0.92, 1),
    ("OPS", "Operations", "Operations & Technology", "Bangkok", 90, 0.85, 1.04, 0),
    ("IT", "Technology", "Operations & Technology", "Bangkok", 60, 0.90, 1.02, 0),
    ("CMP", "Compliance & AML", "Risk & Compliance", "Bangkok", 35, 0.30, 1.05, 0),
]

ROLES_BY_BU = {
    "default_front": [("Branch Officer", .45), ("Relationship Manager", .25), ("Credit Officer", .15), ("Branch Manager", .15)],
    "TRS": [("Dealer", .55), ("Treasury Analyst", .30), ("Desk Head", .15)],
    "HP": [("Sales Officer", .40), ("Collection Officer", .35), ("Credit Officer", .15), ("Team Lead", .10)],
    "OPS": [("Operations Officer", .70), ("Operations Supervisor", .20), ("Operations Manager", .10)],
    "IT": [("Engineer", .60), ("IT Security Analyst", .20), ("IT Manager", .20)],
    "CMP": [("AML Analyst", .65), ("Compliance Officer", .25), ("Compliance Manager", .10)],
}
JOB_LEVELS = [("Officer", .50), ("Senior Officer", .28), ("Manager", .16), ("Senior Manager", .06)]

AML_SCENARIOS = [
    # code, name, description, typology, severity, weight, p_escalate, amount_median_thb, go_live
    ("S01", "Cash Structuring", "Multiple cash deposits just below the THB 2M cash transaction reporting threshold", "Structuring", "High", .14, .16, 1_850_000, None),
    ("S02", "Rapid Movement of Funds", "Funds received and moved out within 48 hours", "Layering", "Medium", .24, .10, 450_000, None),
    ("S03", "High-Risk Jurisdiction Transfer", "Cross-border transfer to/from a FATF high-risk or monitored jurisdiction", "Cross-border", "High", .10, .14, 900_000, None),
    ("S04", "Dormant Account Reactivation", "Large inflow to an account dormant for more than 12 months", "Account misuse", "Medium", .12, .08, 300_000, None),
    ("S05", "Mule Account Pattern", "Many small inbound PromptPay transfers from unrelated parties, swept out quickly", "Mule account", "High", 0.0, .22, 85_000, date(2026, 5, 1)),
    ("S06", "PEP Large Transaction", "Transaction above profile by a politically exposed person", "PEP", "High", .06, .12, 2_500_000, None),
    ("S07", "Cash Activity Inconsistent With Profile", "Cash turnover far above declared business profile (juristic)", "Profile mismatch", "Medium", .34, .07, 1_200_000, None),
]

POLICIES = [
    # code, name, area, regulator, owner
    ("POL-AML-01", "Customer Due Diligence (KYC/CDD) Policy", "AML/CFT", "AMLO", "Head of AML"),
    ("POL-AML-02", "Sanctions Screening Standard", "AML/CFT", "AMLO", "Head of AML"),
    ("POL-PDP-01", "Personal Data Protection Policy", "Data Privacy", "PDPC", "Data Protection Officer"),
    ("POL-MKT-01", "Market Conduct & Fair Customer Treatment", "Market Conduct", "BOT", "Head of Compliance Advisory"),
    ("POL-ITS-01", "Information Security Policy", "Information Security", "BOT", "CISO"),
    ("POL-COI-01", "Conflict of Interest & Personal Trading", "Conduct", "SEC", "Head of Compliance Advisory"),
    ("POL-ABC-01", "Anti-Bribery & Corruption Policy", "Conduct", "Internal", "Chief Compliance Officer"),
    ("POL-OUT-01", "Outsourcing & Third-Party Risk Standard", "Operational Risk", "BOT", "Head of Operational Risk"),
    ("POL-REC-01", "Record Keeping & Documentation Standard", "Operational Risk", "Internal", "Head of Operations"),
]
POLICY_AFFINITY = {  # relative probability of each policy being breached, by BU
    "retail": [5, 1, 4, 4, 1, 0.5, 0.5, 0.3, 2],
    "SME": [5, 1, 2, 2, 1, 0.5, 1, 0.3, 2],
    "CB": [5, 2, 1, 1, 1, 1, 1, 0.3, 1.5],
    "WM": [3, 1, 2, 5, 1, 3, 0.5, 0.3, 1],
    "TRS": [1, 1, 1, 2, 1, 6, 1, 0.3, 1],
    "HP": [2, 0.5, 3, 7, 1, 0.5, 1, 1, 1.5],
    "OPS": [1, 1, 2, 1, 2, 0.3, 0.5, 3, 5],
    "IT": [0.2, 0.2, 4, 0.5, 7, 0.3, 0.3, 2, 1],
    "CMP": [2, 2, 1, 0.5, 1, 1, 0.5, 0.3, 1],
}
ROOT_CAUSES = [("Human error", .34), ("Inadequate procedure", .18), ("Lack of training", .14),
               ("System limitation", .14), ("Deliberate misconduct", .08), ("Third-party failure", .07),
               ("Inadequate supervision", .05)]
BREACH_CATEGORY_BY_CAUSE = {"Human error": "People", "Lack of training": "People", "Deliberate misconduct": "People",
                            "Inadequate supervision": "People", "Inadequate procedure": "Process",
                            "System limitation": "System", "Third-party failure": "Third Party"}
SEVERITIES = [("Low", .45), ("Medium", .35), ("High", .15), ("Critical", .05)]

COURSES = [
    # code, name, area, duration_min, audience, campaign (month, day), due_days
    ("TRN-COC", "Code of Conduct & Anti-Corruption Attestation", "Conduct", 30, "All staff", (1, 15), 30),
    ("TRN-AML", "AML/CFT Annual Refresher", "AML/CFT", 60, "All staff", (2, 1), 45),
    ("TRN-MKT", "Market Conduct & Fair Treatment", "Market Conduct", 45, "Front office", (3, 1), 60),
    ("TRN-PDP", "PDPA & Data Privacy Essentials", "Data Privacy", 40, "All staff", (4, 1), 45),
    ("TRN-SEC", "Cyber Security Awareness", "Information Security", 30, "All staff", (7, 1), 30),
]

AUDIT_SOURCES = [("Internal Audit", .55), ("Compliance Testing", .27), ("External Audit", .18)]
AUDIT_TOPICS = {
    "Internal Audit": ["Branch Cash Management", "Credit Approval Process", "Customer Onboarding", "Collections Practice",
                       "User Access Management", "Vendor Management", "Complaint Handling", "Treasury Limits"],
    "Compliance Testing": ["KYC File Quality", "Sanctions Screening Effectiveness", "PDPA Consent Records",
                           "Product Suitability", "Personal Trading Declarations", "Fee Disclosure"],
    "External Audit": ["IT General Controls", "Loan Loss Provisioning Data", "Financial Reporting Controls"],
}
BOT_EXAM_TOPICS = ["AML/CFT Risk Assessment", "Transaction Monitoring Tuning", "Market Conduct - Sales Practices",
                   "IT Risk Management", "Customer Complaint Handling", "Outsourcing Oversight"]


def pick(rng, items_with_p, size=None):
    labels = [i[0] for i in items_with_p]
    p = np.array([i[1] for i in items_with_p], dtype=float)
    return rng.choice(labels, size=size, p=p / p.sum())


def month_ends(start: date, end: date):
    out, y, m = [], start.year, start.month
    while True:
        nxt = date(y + (m == 12), m % 12 + 1, 1)
        me = nxt - timedelta(days=1)
        if me > end:
            break
        out.append(me)
        y, m = nxt.year, nxt.month
    return out


def is_business_day(d: date) -> bool:
    return d.weekday() < 5 and (d.month, d.day) not in FIXED_HOLIDAYS


def bu_group(code: str) -> str:
    return "retail" if code.startswith("RB-") else code


# --------------------------------------------------------------------------------------
# Builders
# --------------------------------------------------------------------------------------
def build_dim_date():
    days = pd.date_range(DATE_DIM_START, DATE_DIM_END, freq="D")
    df = pd.DataFrame({"date": days.date})
    d = pd.to_datetime(df["date"])
    df["date_key"] = d.dt.strftime("%Y%m%d").astype(int)
    df["year"] = d.dt.year
    df["buddhist_year"] = d.dt.year + 543
    df["quarter"] = d.dt.quarter
    df["quarter_label"] = "Q" + d.dt.quarter.astype(str) + " " + d.dt.year.astype(str)
    df["month_number"] = d.dt.month
    df["month_name"] = d.dt.strftime("%B")
    df["month_short"] = d.dt.strftime("%b")
    df["month_name_th"] = [THAI_MONTHS[m - 1] for m in d.dt.month]
    df["year_month"] = d.dt.strftime("%Y-%m")
    df["year_month_th"] = [f"{THAI_MONTHS_ABBR[m - 1]} {str(y + 543)[-2:]}" for m, y in zip(d.dt.month, d.dt.year)]
    df["year_month_sort"] = d.dt.year * 100 + d.dt.month
    df["month_start"] = d.dt.to_period("M").dt.start_time.dt.date
    df["month_end"] = d.dt.to_period("M").dt.end_time.dt.date
    df["is_month_end"] = (df["date"] == df["month_end"]).astype(int)
    df["day_of_week"] = d.dt.dayofweek + 1
    df["day_name"] = d.dt.strftime("%A")
    df["is_business_day"] = [int(is_business_day(x)) for x in df["date"]]
    df["is_data_period"] = ((df["date"] >= date(2025, 1, 1)) & (df["date"] <= CUTOFF)).astype(int)
    return df


def build_business_units():
    rows = []
    for i, (code, name, div, region, hc, *_rest, front) in enumerate(BUSINESS_UNITS, start=1):
        rows.append(dict(bu_key=i, bu_code=code, bu_name=name, division=div, region=region,
                         is_front_office=front, planned_headcount=hc))
    return pd.DataFrame(rows)


def build_employees(rng, bu):
    rows, key = [], 1
    for _, b in bu.iterrows():
        n_start = b.planned_headcount
        roles = ROLES_BY_BU.get(b.bu_code, ROLES_BY_BU["default_front"])
        # existing staff + replacement hires over the period (~12% annual attrition)
        n_total = int(round(n_start * 1.24))
        for j in range(n_total):
            existing = j < n_start
            if existing:
                hire = date(2008, 1, 1) + timedelta(days=int(rng.integers(0, (date(2024, 9, 30) - date(2008, 1, 1)).days)))
            else:
                hire = DATA_START + timedelta(days=int(rng.integers(0, (CUTOFF - DATA_START).days)))
            term = None
            if existing and rng.random() < 0.22:
                term = DATA_START + timedelta(days=int(rng.integers(30, (CUTOFF - DATA_START).days)))
            elif not existing and rng.random() < 0.06:
                cand = hire + timedelta(days=int(rng.integers(90, 400)))
                term = cand if cand <= CUTOFF else None
            rows.append(dict(employee_key=key, employee_code=f"E{100000 + key}", bu_key=b.bu_key,
                             role_title=pick(rng, roles), job_level=pick(rng, JOB_LEVELS),
                             hire_date=hire, termination_date=term,
                             employment_status="Active" if term is None else "Left"))
            key += 1
    emp = pd.DataFrame(rows)
    # Story 1: 8 extra AML analysts hired in Aug 2026
    cmp_key = int(bu.loc[bu.bu_code == "CMP", "bu_key"].iloc[0])
    extra = []
    for k in range(8):
        key = int(emp.employee_key.max()) + 1 + k
        extra.append(dict(employee_key=key, employee_code=f"E{100000 + key}", bu_key=cmp_key, role_title="AML Analyst",
                          job_level="Officer", hire_date=date(2026, 8, 1) + timedelta(days=int(rng.integers(0, 10))),
                          termination_date=None, employment_status="Active"))
    return pd.concat([emp, pd.DataFrame(extra)], ignore_index=True)


def build_customers(rng, bu, n=6000):
    codes = bu.set_index("bu_code").bu_key
    home_options = [("RB-BKK", .26), ("RB-CEN", .10), ("RB-NTH", .10), ("RB-NE", .12), ("RB-STH", .08),
                    ("SME", .12), ("CB", .04), ("WM", .06), ("HP", .12)]
    home = pick(rng, home_options, size=n)
    ctype = np.where(np.isin(home, ["SME", "CB"]), "Juristic Person", "Individual")
    risk = pick(rng, [("Low", .68), ("Medium", .25), ("High", .07)], size=n)
    risk = np.where(home == "WM", pick(rng, [("Low", .45), ("Medium", .38), ("High", .17)], size=n), risk)
    pep = (rng.random(n) < np.where(home == "WM", 0.04, 0.004)).astype(int)
    risk = np.where(pep == 1, "High", risk)
    onboard = [date(2005, 1, 1) + timedelta(days=int(x)) for x in rng.integers(0, (date(2026, 10, 31) - date(2005, 1, 1)).days, size=n)]
    segment = np.select([home == "WM", home == "CB", home == "SME", home == "HP"],
                        ["Private Banking", "Corporate", "SME", "Auto Loan"], default="Mass Retail")
    return pd.DataFrame(dict(customer_key=np.arange(1, n + 1), customer_code=[f"C{2000000 + i}" for i in range(1, n + 1)],
                             customer_type=ctype, segment=segment, risk_rating=risk, pep_flag=pep,
                             home_bu_key=[int(codes[h]) for h in home], onboarding_date=onboard))


def build_aml_scenarios():
    return pd.DataFrame([dict(scenario_key=i, scenario_code=c, scenario_name=n, description=d, typology=t,
                              severity=s, go_live_date=g or date(2020, 1, 1))
                         for i, (c, n, d, t, s, _w, _p, _a, g) in enumerate(AML_SCENARIOS, start=1)])


def build_aml_alerts(rng, customers, employees, bu):
    """Daily arrivals + FIFO-ish work queue with business-day analyst capacity."""
    cust = customers.copy()
    retail_keys = bu.loc[bu.bu_code.str.startswith("RB-"), "bu_key"].tolist()
    ne_n_keys = bu.loc[bu.bu_code.isin(["RB-NE", "RB-NTH"]), "bu_key"].tolist()
    cust_w = np.select([cust.risk_rating == "High", cust.risk_rating == "Medium"], [6.0, 2.0], 1.0)
    mule_w = np.where(cust.home_bu_key.isin(retail_keys) & (cust.customer_type == "Individual"), 1.0, 0.0)
    mule_w = mule_w * np.where(cust.home_bu_key.isin(ne_n_keys), 2.6, 1.0)
    juristic_w = np.where(cust.customer_type == "Juristic Person", 3.0, 0.4) * cust_w
    pep_w = np.where(cust.pep_flag == 1, 1.0, 0.0)

    base_scen = [s for s in AML_SCENARIOS if s[0] != "S05"]
    base_p = np.array([s[5] for s in base_scen]) / sum(s[5] for s in base_scen)

    analysts = employees[(employees.role_title == "AML Analyst")]
    alerts, aid = [], 1
    day = DATA_START
    while day <= CUTOFF:
        weekday_factor = 1.15 if day.weekday() < 5 else 0.6
        seasonal = 1.0 + 0.08 * np.sin((day.timetuple().tm_yday / 365) * 2 * np.pi)
        n_base = rng.poisson(31 * weekday_factor * seasonal)
        n_mule = rng.poisson(13.5 * weekday_factor) if day >= date(2026, 5, 1) else 0
        # tuning after Sep 2026 reduces mule false positives
        if day >= date(2026, 9, 15):
            n_mule = int(n_mule * 0.65)
        for _ in range(n_base):
            s = base_scen[rng.choice(len(base_scen), p=base_p)]
            w = juristic_w if s[0] == "S07" else (pep_w if s[0] == "S06" else cust_w)
            alerts.append((aid, day, s, int(rng.choice(cust.customer_key, p=w / w.sum()))))
            aid += 1
        for _ in range(n_mule):
            s = AML_SCENARIOS[4]
            alerts.append((aid, day, s, int(rng.choice(cust.customer_key, p=mule_w / mule_w.sum()))))
            aid += 1
        day += timedelta(days=1)

    # --- queue simulation -------------------------------------------------------------
    def daily_capacity(d: date):
        if not is_business_day(d):
            return 0
        n_analysts = ((analysts.hire_date <= d) & (analysts.termination_date.isna() | (analysts.termination_date > d))).sum()
        per_analyst = 50.0 / n_baseline  # team closes ~50 alerts per business day at baseline staffing
        if d >= date(2026, 9, 1):
            per_analyst *= 1.10  # productivity gain after tuning + new case tool
        return rng.poisson(n_analysts * per_analyst)

    n_baseline = max(1, ((analysts.hire_date <= DATA_START) & (analysts.termination_date.isna() | (analysts.termination_date > DATA_START))).sum())

    queue, closed_on = deque(), {}
    by_day = {}
    for a in alerts:
        by_day.setdefault(a[1], []).append(a[0])
    d = DATA_START
    while d <= CUTOFF:
        queue.extend(by_day.get(d, []))
        cap = daily_capacity(d)
        if cap and queue:
            # work mostly oldest-first, with some random picks (priority alerts)
            take = min(cap, len(queue))
            n_old = int(take * 0.8)
            for _ in range(n_old):
                closed_on[queue.popleft()] = d
            if take - n_old > 0:
                ql = list(queue)
                idx = set(rng.choice(len(ql), size=take - n_old, replace=False).tolist())
                for i in sorted(idx):
                    closed_on[ql[i]] = d
                queue = deque(x for i, x in enumerate(ql) if i not in idx)
        d += timedelta(days=1)

    cust_idx = cust.set_index("customer_key")
    an_keys = analysts.employee_key.to_numpy()
    rows = []
    for aid, adate, s, ck in alerts:
        code, _n, _d, _t, sev, _w, p_esc, amt_med, _g = s
        c = cust_idx.loc[ck]
        p = p_esc * (1.5 if c.risk_rating == "High" else 1.0)
        closed = closed_on.get(aid)
        if closed is not None:
            # queue position decides when work starts; the investigation itself takes days
            closed = closed + timedelta(days=int(rng.lognormal(np.log(6), 0.65)) + 1)
        if closed is not None and closed > CUTOFF:
            closed = None
        escalated = int(rng.random() < p)
        str_flag, str_date = 0, None
        if escalated and closed is not None:
            if rng.random() < 0.55:
                str_flag = 1
                overloaded = date(2026, 5, 15) <= closed <= date(2026, 9, 10)
                p_late = 0.22 if overloaded else 0.035
                delay = int(rng.integers(8, 20)) if rng.random() < p_late else int(rng.integers(1, 7))
                str_date = closed + timedelta(days=delay)
                if str_date > CUTOFF:
                    str_flag, str_date = 0, None
        if closed is None:
            disposition = "Open"
        elif escalated:
            disposition = "STR Filed" if str_flag else "Escalated - No STR"
        else:
            disposition = "Closed - False Positive"
        if code == "S01":
            amount = float(rng.uniform(1_500_000, 1_999_000))
        else:
            amount = float(np.round(rng.lognormal(np.log(amt_med), 0.7), -2))
        # analyst assignment: someone employed on that day
        if closed is not None:
            ok = analysts[(analysts.hire_date <= closed) & (analysts.termination_date.isna() | (analysts.termination_date >= closed))]
            analyst = int(rng.choice(ok.employee_key.to_numpy())) if len(ok) else int(rng.choice(an_keys))
        else:
            ok = analysts[analysts.termination_date.isna()]
            analyst = int(rng.choice(ok.employee_key.to_numpy()))
        rows.append(dict(alert_id=f"AML-{adate:%y%m}-{aid:06d}", alert_date=adate, customer_key=ck,
                         bu_key=int(c.home_bu_key), scenario_key=int(code[1:]), analyst_employee_key=analyst,
                         alert_score=int(np.clip(rng.normal(68 if sev == "High" else 55, 14), 1, 100)),
                         transaction_amount_thb=round(amount, 2), closed_date=closed, disposition=disposition,
                         escalated_flag=escalated if closed is not None else 0, str_filed_flag=str_flag, str_filed_date=str_date))
    return pd.DataFrame(rows)


def active_headcount(emp, bu_key, d):
    e = emp[emp.bu_key == bu_key]
    return int(((e.hire_date <= d) & (e.termination_date.isna() | (e.termination_date > d))).sum())


def build_policy_breaches(rng, bu, emp, policies):
    rows, n = [], 1
    bu_mult = {b[0]: b[5] for b in BUSINESS_UNITS}
    for me in month_ends(DATA_START, CUTOFF):
        ms = me.replace(day=1)
        for _, b in bu.iterrows():
            hc = active_headcount(emp, b.bu_key, me)
            rate = 1.45 * bu_mult[b.bu_code]                    # breaches per 100 staff per month
            if b.bu_code == "HP" and date(2026, 1, 1) <= ms <= date(2026, 4, 30):
                rate *= 2.6                                       # collection-practice conduct issue
            if b.bu_code == "RB-NE" and ms >= date(2026, 5, 1):
                rate *= 1.3                                       # KYC lapses on mule accounts
            k = rng.poisson(rate * hc / 100)
            aff = np.array(POLICY_AFFINITY[bu_group(b.bu_code)], dtype=float)
            if b.bu_code == "HP" and date(2026, 1, 1) <= ms <= date(2026, 4, 30):
                aff[3] *= 3
            staff = emp[(emp.bu_key == b.bu_key) & (emp.hire_date <= me) & (emp.termination_date.isna() | (emp.termination_date > ms))]
            for _ in range(k):
                det = ms + timedelta(days=int(rng.integers(0, me.day)))
                occ = det - timedelta(days=int(rng.exponential(12)))
                pol_i = int(rng.choice(len(aff), p=aff / aff.sum()))
                sev = pick(rng, SEVERITIES)
                cause = pick(rng, ROOT_CAUSES)
                if cause == "Deliberate misconduct" and sev == "Low":
                    sev = "Medium"
                med_days = {"Low": 20, "Medium": 35, "High": 55, "Critical": 75}[sev]
                res_days = int(max(2, rng.lognormal(np.log(med_days), 0.7)))
                resolved = det + timedelta(days=res_days)
                status = "Closed" if resolved <= CUTOFF else ("Under Investigation" if (CUTOFF - det).days < 21 else "Remediation In Progress")
                if resolved > CUTOFF:
                    resolved = None
                impact = 0.0
                if rng.random() < {"Low": .05, "Medium": .2, "High": .5, "Critical": .85}[sev]:
                    impact = float(np.round(rng.lognormal(np.log({"Low": 5e3, "Medium": 4e4, "High": 3e5, "Critical": 2.5e6}[sev]), 0.8), -2))
                pol_code = policies.iloc[pol_i].policy_code
                reg = int(sev == "Critical" or (sev == "High" and pol_code.startswith(("POL-PDP", "POL-AML")) and rng.random() < .6))
                emp_key = int(rng.choice(staff.employee_key)) if (BREACH_CATEGORY_BY_CAUSE[cause] == "People" and len(staff)) else None
                rows.append(dict(breach_id=f"BR-{det:%Y}-{n:05d}", detected_date=det, occurred_date=occ,
                                 policy_key=pol_i + 1, bu_key=int(b.bu_key), employee_key=emp_key, severity=sev,
                                 breach_category=BREACH_CATEGORY_BY_CAUSE[cause], root_cause=cause, status=status,
                                 resolved_date=resolved, financial_impact_thb=impact, regulator_reported_flag=reg))
                n += 1
    df = pd.DataFrame(rows)
    df["employee_key"] = df["employee_key"].astype("Int64")
    return df


def build_audit_findings(rng, bu, policies):
    rows, n, eng = [], 1, {}
    bu_codes = bu.bu_code.tolist()
    due_days = {"High": 60, "Medium": 90, "Low": 120}

    def add(issued, source, topic, bu_key, rating, p_late, eng_code):
        nonlocal n
        due = issued + timedelta(days=due_days[rating])
        late = rng.random() < p_late
        if late:
            ext = int(rng.choice([0, 1, 1, 2, 2, 3]))
            closed = due + timedelta(days=int(rng.lognormal(np.log(60 if source == "BOT Examination" else 45), 0.7)))
        else:
            ext = 0
            closed = issued + timedelta(days=int(rng.uniform(0.35, 0.98) * due_days[rating]))
        cur_due = due + timedelta(days=30 * ext)
        if closed > CUTOFF:
            closed = None
        rows.append(dict(finding_id=f"AF-{issued:%Y}-{n:04d}", engagement_code=eng_code, engagement_name=topic,
                         source=source, bu_key=bu_key, rating=rating, issued_date=issued,
                         original_due_date=due, current_due_date=cur_due, extension_count=ext,
                         closed_date=closed, status="Closed" if closed else "Open"))
        n += 1

    for me in month_ends(DATA_START, CUTOFF):
        ms = me.replace(day=1)
        for _e in range(rng.poisson(3.2)):  # engagements completed this month
            source = pick(rng, AUDIT_SOURCES)
            topic = rng.choice(AUDIT_TOPICS[source])
            bcode = rng.choice(bu_codes, p=np.array([b[4] for b in BUSINESS_UNITS]) / sum(b[4] for b in BUSINESS_UNITS))
            key = (ms.year, source)
            eng[key] = eng.get(key, 0) + 1
            prefix = {"Internal Audit": "IA", "Compliance Testing": "CT", "External Audit": "EA"}[source]
            eng_code = f"{prefix}-{ms.year}-{eng[key]:02d}"
            issued = ms + timedelta(days=int(rng.integers(0, me.day)))
            bkey = int(bu.loc[bu.bu_code == bcode, "bu_key"].iloc[0])
            for _f in range(max(1, rng.poisson(5))):
                rating = pick(rng, [("High", .15), ("Medium", .50), ("Low", .35)])
                p_late = 0.22 + (0.10 if bcode in ("RB-NE", "HP") else 0)
                add(issued, source, topic, bkey, rating, p_late, eng_code)
    # Story 2: BOT examination, findings issued 2025-09-19
    issued = date(2025, 9, 19)
    targets = ["CMP", "RB-NE", "RB-BKK", "HP", "IT", "OPS", "WM"]
    for t in BOT_EXAM_TOPICS:
        for _f in range(int(rng.integers(3, 7))):
            bcode = rng.choice(targets)
            bkey = int(bu.loc[bu.bu_code == bcode, "bu_key"].iloc[0])
            rating = pick(rng, [("High", .35), ("Medium", .50), ("Low", .15)])
            add(issued, "BOT Examination", t, bkey, rating, 0.75, "BOT-2025-EXAM")
    return pd.DataFrame(rows).sort_values("issued_date").reset_index(drop=True)


def build_training(rng, emp, bu, courses):
    rows, n = [], 1
    bu_info = bu.set_index("bu_key")
    tmult = {b[0]: b[6] for b in BUSINESS_UNITS}

    def complete(assign, due, code, bcode, year):
        p_on_time = 0.90 * tmult[bcode]
        if code == "TRN-AML" and year == 2026:
            p_on_time -= 0.30 + (0.12 if bcode in ("RB-NE", "HP") else 0)   # Story 3
        r = rng.random()
        if r < p_on_time:
            return assign + timedelta(days=int(rng.integers(0, (due - assign).days + 1)))
        if r < 0.985:
            late_med = 35 if (code == "TRN-AML" and year == 2026) else 18
            return due + timedelta(days=int(rng.lognormal(np.log(late_med), 0.8)) + 1)
        return None

    seen = set()

    def add(e, c, assign, due):
        nonlocal n
        if (int(e.employee_key), c[0], assign) in seen:
            return
        seen.add((int(e.employee_key), c[0], assign))
        bcode = bu_info.loc[e.bu_key, "bu_code"]
        comp = complete(assign, due, c[0], bcode, assign.year)
        term = e.termination_date
        cancelled = None
        if comp is not None and term is not None and comp > term:
            comp = None
        if comp is None and term is not None and term <= CUTOFF:
            cancelled = term
        if comp is not None and comp > CUTOFF:
            comp = None
        score = int(np.clip(rng.normal(86, 8), 60, 100)) if comp else None
        status = ("Completed" if comp else "Cancelled - Left Bank" if cancelled else
                  "Overdue" if due < CUTOFF else "Not Yet Due")
        rows.append(dict(assignment_id=f"TA-{n:06d}", employee_key=int(e.employee_key), bu_key=int(e.bu_key),
                         course_key=courses.index[courses.course_code == c[0]][0] + 1, assigned_date=assign,
                         due_date=due, completed_date=comp, cancelled_date=cancelled, score=score, status=status))
        n += 1

    for year in (2025, 2026):
        for c in COURSES:
            code, _nm, _a, _d, audience, (mm, dd), due_days = c
            assign = date(year, mm, dd)
            if assign > CUTOFF:
                continue
            due = assign + timedelta(days=due_days)
            elig = emp[(emp.hire_date <= assign) & (emp.termination_date.isna() | (emp.termination_date > assign))]
            if audience == "Front office":
                elig = elig[elig.bu_key.map(bu_info.is_front_office) == 1]
            for _, e in elig.iterrows():
                add(e, c, assign, due)
    # new joiners: all applicable courses, due 30 days after assignment
    joiners = emp[emp.hire_date >= DATA_START]
    for _, e in joiners.iterrows():
        assign = e.hire_date + timedelta(days=7)
        if assign > CUTOFF:
            continue
        for c in COURSES:
            if c[4] == "Front office" and bu_info.loc[e.bu_key, "is_front_office"] != 1:
                continue
            add(e, c, assign, assign + timedelta(days=30))
    df = pd.DataFrame(rows)
    df["score"] = df["score"].astype("Int64")
    return df


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "data" / "raw"))
    ap.add_argument("--seed", type=int, default=651)
    args = ap.parse_args()
    rng = np.random.default_rng(args.seed)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    dim_date = build_dim_date()
    bu = build_business_units()
    emp = build_employees(rng, bu)
    cust = build_customers(rng, bu)
    scen = build_aml_scenarios()
    pol = pd.DataFrame([dict(policy_key=i, policy_code=c, policy_name=nm, policy_area=a, regulator=r, policy_owner=o)
                        for i, (c, nm, a, r, o) in enumerate(POLICIES, start=1)])
    crs = pd.DataFrame([dict(course_key=i, course_code=c, course_name=nm, course_area=a, duration_minutes=d,
                             audience=au, campaign_month=cm[0], due_days=dd)
                        for i, (c, nm, a, d, au, cm, dd) in enumerate(COURSES, start=1)])
    print("building AML alerts (queue simulation)...")
    alerts = build_aml_alerts(rng, cust, emp, bu)
    print("building breaches, findings, training...")
    breaches = build_policy_breaches(rng, bu, emp, pol)
    findings = build_audit_findings(rng, bu, pol)
    training = build_training(rng, emp, bu, crs)

    tables = {
        "dim_date": dim_date, "dim_business_unit": bu, "dim_employee": emp, "dim_customer": cust,
        "dim_aml_scenario": scen, "dim_policy": pol, "dim_training_course": crs,
        "fact_aml_alert": alerts, "fact_policy_breach": breaches, "fact_audit_finding": findings,
        "fact_training_assignment": training,
    }
    for name, df in tables.items():
        df.to_csv(out / f"{name}.csv", index=False, date_format="%Y-%m-%d", encoding="utf-8")
        print(f"  {name:28s} {len(df):>7,d} rows")


if __name__ == "__main__":
    main()
