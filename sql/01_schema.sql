/* =====================================================================================
   01_schema.sql
   Star schema for compliance monitoring. Re-runnable: drops and recreates all tables.
   Grain of each fact table:
     fact.aml_alert            one row per transaction-monitoring alert
     fact.policy_breach        one row per logged policy breach
     fact.audit_finding        one row per audit / examination finding
     fact.training_assignment  one row per employee x mandatory course assignment
     fact.kri_snapshot         one row per month-end x KRI x business unit (periodic snapshot)
   ===================================================================================== */
USE ComplianceKRI;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- drop in FK order -------------------------------------------------------------------
DROP TABLE IF EXISTS fact.kri_snapshot;
DROP TABLE IF EXISTS fact.training_assignment;
DROP TABLE IF EXISTS fact.audit_finding;
DROP TABLE IF EXISTS fact.policy_breach;
DROP TABLE IF EXISTS fact.aml_alert;
DROP TABLE IF EXISTS dim.kri;
DROP TABLE IF EXISTS dim.training_course;
DROP TABLE IF EXISTS dim.policy;
DROP TABLE IF EXISTS dim.aml_scenario;
DROP TABLE IF EXISTS dim.customer;
DROP TABLE IF EXISTS dim.employee;
DROP TABLE IF EXISTS dim.business_unit;
DROP TABLE IF EXISTS dim.[date];
DROP TABLE IF EXISTS etl.config;
GO

/* ---------- configuration ---------------------------------------------------------- */
CREATE TABLE etl.config (
    config_key      VARCHAR(50)   NOT NULL PRIMARY KEY,
    config_value    NVARCHAR(200) NOT NULL,
    description     NVARCHAR(400) NULL
);
INSERT INTO etl.config (config_key, config_value, description) VALUES
 ('DATA_CUTOFF_DATE',     '2026-11-30', N'Last date of data in the synthetic dataset ("today")'),
 ('SNAPSHOT_START_DATE',  '2025-01-31', N'First month-end for which KRIs are calculated'),
 ('AML_ALERT_SLA_DAYS',   '30',         N'Internal SLA to disposition an AML alert'),
 ('STR_FILING_SLA_DAYS',  '7',          N'Internal SLA from escalation to STR submission'),
 ('BREACH_AGEING_DAYS',   '60',         N'Open breach is "aged" after this many days');
GO

/* ---------- dimensions ------------------------------------------------------------- */
CREATE TABLE dim.[date] (
    [date]              DATE         NOT NULL PRIMARY KEY,
    date_key            INT          NOT NULL UNIQUE,          -- yyyymmdd
    [year]              SMALLINT     NOT NULL,
    buddhist_year       SMALLINT     NOT NULL,                 -- พ.ศ.
    [quarter]           TINYINT      NOT NULL,
    quarter_label       VARCHAR(10)  NOT NULL,
    month_number        TINYINT      NOT NULL,
    month_name          VARCHAR(10)  NOT NULL,
    month_short         CHAR(3)      NOT NULL,
    month_name_th       NVARCHAR(20) NOT NULL,
    year_month          CHAR(7)      NOT NULL,
    year_month_th       NVARCHAR(12) NOT NULL,
    year_month_sort     INT          NOT NULL,
    month_start         DATE         NOT NULL,
    month_end           DATE         NOT NULL,
    is_month_end        BIT          NOT NULL,
    day_of_week         TINYINT      NOT NULL,                 -- 1 = Monday
    day_name            VARCHAR(10)  NOT NULL,
    is_business_day     BIT          NOT NULL,
    is_data_period      BIT          NOT NULL
);

CREATE TABLE dim.business_unit (
    bu_key              INT           NOT NULL PRIMARY KEY,
    bu_code             VARCHAR(10)   NOT NULL UNIQUE,
    bu_name             NVARCHAR(100) NOT NULL,
    division            NVARCHAR(60)  NOT NULL,
    region              NVARCHAR(30)  NOT NULL,
    is_front_office     BIT           NOT NULL,
    planned_headcount   INT           NOT NULL
);

CREATE TABLE dim.employee (
    employee_key        INT           NOT NULL PRIMARY KEY,
    employee_code       VARCHAR(10)   NOT NULL UNIQUE,
    bu_key              INT           NOT NULL REFERENCES dim.business_unit (bu_key),
    role_title          NVARCHAR(60)  NOT NULL,
    job_level           NVARCHAR(30)  NOT NULL,
    hire_date           DATE          NOT NULL,
    termination_date    DATE          NULL,
    employment_status   VARCHAR(10)   NOT NULL CHECK (employment_status IN ('Active', 'Left')),
    CONSTRAINT ck_employee_dates CHECK (termination_date IS NULL OR termination_date >= hire_date)
);

CREATE TABLE dim.customer (
    customer_key        INT           NOT NULL PRIMARY KEY,
    customer_code       VARCHAR(12)   NOT NULL UNIQUE,
    customer_type       VARCHAR(20)   NOT NULL CHECK (customer_type IN ('Individual', 'Juristic Person')),
    segment             VARCHAR(20)   NOT NULL,
    risk_rating         VARCHAR(10)   NOT NULL CHECK (risk_rating IN ('Low', 'Medium', 'High')),
    pep_flag            BIT           NOT NULL,
    home_bu_key         INT           NOT NULL REFERENCES dim.business_unit (bu_key),
    onboarding_date     DATE          NOT NULL
);

CREATE TABLE dim.aml_scenario (
    scenario_key        INT           NOT NULL PRIMARY KEY,
    scenario_code       VARCHAR(5)    NOT NULL UNIQUE,
    scenario_name       NVARCHAR(80)  NOT NULL,
    description         NVARCHAR(300) NOT NULL,
    typology            NVARCHAR(40)  NOT NULL,
    severity            VARCHAR(10)   NOT NULL,
    go_live_date        DATE          NOT NULL
);

CREATE TABLE dim.policy (
    policy_key          INT           NOT NULL PRIMARY KEY,
    policy_code         VARCHAR(12)   NOT NULL UNIQUE,
    policy_name         NVARCHAR(100) NOT NULL,
    policy_area         NVARCHAR(40)  NOT NULL,
    regulator           VARCHAR(10)   NOT NULL,          -- BOT, AMLO, SEC, PDPC, Internal
    policy_owner        NVARCHAR(60)  NOT NULL
);

CREATE TABLE dim.training_course (
    course_key          INT           NOT NULL PRIMARY KEY,
    course_code         VARCHAR(10)   NOT NULL UNIQUE,
    course_name         NVARCHAR(100) NOT NULL,
    course_area         NVARCHAR(40)  NOT NULL,
    duration_minutes    INT           NOT NULL,
    audience            NVARCHAR(30)  NOT NULL,
    campaign_month      TINYINT       NOT NULL,
    due_days            INT           NOT NULL
);

-- KRI catalogue: definition, ownership and risk-appetite thresholds
CREATE TABLE dim.kri (
    kri_key             INT           NOT NULL PRIMARY KEY,
    kri_code            VARCHAR(12)   NOT NULL UNIQUE,
    kri_name            NVARCHAR(100) NOT NULL,
    kri_category        NVARCHAR(30)  NOT NULL,
    definition          NVARCHAR(500) NOT NULL,
    numerator_def       NVARCHAR(200) NOT NULL,
    denominator_def     NVARCHAR(200) NOT NULL,
    unit                VARCHAR(10)   NOT NULL CHECK (unit IN ('%', 'days', 'per 100')),
    scale_factor        DECIMAL(9,2)  NOT NULL DEFAULT 1,  -- value = numerator / denominator * scale_factor
    direction           VARCHAR(20)   NOT NULL CHECK (direction IN ('Higher is worse', 'Higher is better')),
    green_threshold     DECIMAL(12,4) NOT NULL,            -- boundary of Green (inclusive)
    red_threshold       DECIMAL(12,4) NOT NULL,            -- beyond this is Red (exclusive)
    kri_owner           NVARCHAR(60)  NOT NULL,
    frequency           VARCHAR(10)   NOT NULL DEFAULT 'Monthly',
    display_order       INT           NOT NULL,
    CONSTRAINT ck_kri_threshold_order CHECK (
        (direction = 'Higher is worse'  AND green_threshold <= red_threshold) OR
        (direction = 'Higher is better' AND green_threshold >= red_threshold))
);
GO

/* ---------- facts ------------------------------------------------------------------ */
CREATE TABLE fact.aml_alert (
    alert_id                VARCHAR(20)   NOT NULL PRIMARY KEY,
    alert_date              DATE          NOT NULL REFERENCES dim.[date] ([date]),
    customer_key            INT           NOT NULL REFERENCES dim.customer (customer_key),
    bu_key                  INT           NOT NULL REFERENCES dim.business_unit (bu_key),
    scenario_key            INT           NOT NULL REFERENCES dim.aml_scenario (scenario_key),
    analyst_employee_key    INT           NOT NULL REFERENCES dim.employee (employee_key),
    alert_score             TINYINT       NOT NULL CHECK (alert_score BETWEEN 1 AND 100),
    transaction_amount_thb  DECIMAL(18,2) NOT NULL,
    closed_date             DATE          NULL REFERENCES dim.[date] ([date]),
    disposition             VARCHAR(40)   NOT NULL,
    escalated_flag          BIT           NOT NULL,
    str_filed_flag          BIT           NOT NULL,
    str_filed_date          DATE          NULL REFERENCES dim.[date] ([date]),
    CONSTRAINT ck_alert_close  CHECK (closed_date IS NULL OR closed_date >= alert_date),
    CONSTRAINT ck_alert_str    CHECK (str_filed_flag = 0 OR (str_filed_date IS NOT NULL AND escalated_flag = 1))
);
CREATE INDEX ix_alert_dates ON fact.aml_alert (alert_date, closed_date) INCLUDE (bu_key);
CREATE INDEX ix_alert_str   ON fact.aml_alert (str_filed_date) WHERE str_filed_flag = 1;

CREATE TABLE fact.policy_breach (
    breach_id               VARCHAR(20)   NOT NULL PRIMARY KEY,
    detected_date           DATE          NOT NULL REFERENCES dim.[date] ([date]),
    occurred_date           DATE          NOT NULL,
    policy_key              INT           NOT NULL REFERENCES dim.policy (policy_key),
    bu_key                  INT           NOT NULL REFERENCES dim.business_unit (bu_key),
    employee_key            INT           NULL REFERENCES dim.employee (employee_key),  -- NULL = process/system breach
    severity                VARCHAR(10)   NOT NULL CHECK (severity IN ('Low', 'Medium', 'High', 'Critical')),
    breach_category         VARCHAR(20)   NOT NULL,
    root_cause              NVARCHAR(40)  NOT NULL,
    [status]                VARCHAR(30)   NOT NULL,
    resolved_date           DATE          NULL REFERENCES dim.[date] ([date]),
    financial_impact_thb    DECIMAL(18,2) NOT NULL DEFAULT 0,
    regulator_reported_flag BIT           NOT NULL,
    CONSTRAINT ck_breach_dates CHECK (occurred_date <= detected_date AND (resolved_date IS NULL OR resolved_date >= detected_date))
);
CREATE INDEX ix_breach_dates ON fact.policy_breach (detected_date, resolved_date) INCLUDE (bu_key, severity);

CREATE TABLE fact.audit_finding (
    finding_id              VARCHAR(20)   NOT NULL PRIMARY KEY,
    engagement_code         VARCHAR(20)   NOT NULL,
    engagement_name         NVARCHAR(100) NOT NULL,
    source                  VARCHAR(30)   NOT NULL,     -- Internal Audit, Compliance Testing, External Audit, BOT Examination
    bu_key                  INT           NOT NULL REFERENCES dim.business_unit (bu_key),
    rating                  VARCHAR(10)   NOT NULL CHECK (rating IN ('High', 'Medium', 'Low')),
    issued_date             DATE          NOT NULL REFERENCES dim.[date] ([date]),
    original_due_date       DATE          NOT NULL,
    current_due_date        DATE          NOT NULL,
    extension_count         TINYINT       NOT NULL DEFAULT 0,
    closed_date             DATE          NULL REFERENCES dim.[date] ([date]),
    [status]                VARCHAR(10)   NOT NULL CHECK ([status] IN ('Open', 'Closed')),
    CONSTRAINT ck_finding_dates CHECK (original_due_date >= issued_date AND current_due_date >= original_due_date)
);
CREATE INDEX ix_finding_dates ON fact.audit_finding (issued_date, closed_date) INCLUDE (bu_key, current_due_date);

CREATE TABLE fact.training_assignment (
    assignment_id           VARCHAR(12)   NOT NULL PRIMARY KEY,
    employee_key            INT           NOT NULL REFERENCES dim.employee (employee_key),
    bu_key                  INT           NOT NULL REFERENCES dim.business_unit (bu_key),
    course_key              INT           NOT NULL REFERENCES dim.training_course (course_key),
    assigned_date           DATE          NOT NULL REFERENCES dim.[date] ([date]),
    due_date                DATE          NOT NULL REFERENCES dim.[date] ([date]),
    completed_date          DATE          NULL,
    cancelled_date          DATE          NULL,
    score                   TINYINT       NULL CHECK (score BETWEEN 0 AND 100),
    [status]                VARCHAR(30)   NOT NULL
);
CREATE INDEX ix_training_due ON fact.training_assignment (due_date) INCLUDE (bu_key, completed_date, cancelled_date);

-- Periodic snapshot: one row per month-end x KRI x BU. Thresholds are copied in so that
-- history keeps the RAG status that was reported at the time, even if appetite changes later.
CREATE TABLE fact.kri_snapshot (
    snapshot_date           DATE          NOT NULL REFERENCES dim.[date] ([date]),
    kri_key                 INT           NOT NULL REFERENCES dim.kri (kri_key),
    bu_key                  INT           NOT NULL REFERENCES dim.business_unit (bu_key),
    numerator               DECIMAL(18,4) NOT NULL,
    denominator             DECIMAL(18,4) NOT NULL,
    kri_value               DECIMAL(18,4) NULL,          -- NULL when denominator = 0
    rag_status              VARCHAR(10)   NULL,
    green_threshold         DECIMAL(12,4) NOT NULL,
    red_threshold           DECIMAL(12,4) NOT NULL,
    calculated_at           DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT pk_kri_snapshot PRIMARY KEY (snapshot_date, kri_key, bu_key)
);
GO
