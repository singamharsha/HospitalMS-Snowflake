# Hospital Healthcare Data Platform – Snowflake
## Complete End-to-End Project Guide

---

## 📁 Project Structure

```
Snowflakes/
├── csv_data/
│   ├── patients_master.csv        # 60 rows – patients full load
│   ├── patients_inc.csv           # 10 rows – patients incremental
│   ├── doctors_master.csv         # 35 rows – doctors full load
│   ├── doctors_inc.csv            # 7 rows  – doctors incremental
│   ├── admissions_master.csv      # 60 rows – admissions full load
│   ├── admissions_inc.csv         # 8 rows  – admissions incremental
│   ├── procedures_master.csv      # 50 rows – procedures full load
│   ├── procedures_inc.csv         # 6 rows  – procedures incremental
│   ├── billing_master.csv         # 60 rows – billing full load
│   └── billing_inc.csv            # 7 rows  – billing incremental
└── sql/
    ├── 01_setup.sql               # Database, schemas, warehouse, roles & grants
    ├── 02_file_format_stages.sql  # CSV format + 5 internal stages
    ├── 04_raw_tables.sql          # 5 RAW tables DDL
    ├── 05_copy_into.sql           # COPY INTO commands (master + inc)
    ├── 06_validated_layer.sql     # Validated tables + ERROR_LOG + DQ rules
    ├── 07_curated_layer.sql       # Star schema (SCD2 dims + 3 facts)
    ├── 08_incremental_merge.sql   # Idempotent MERGE logic + SCD2 upserts
    ├── 09_stored_procedures.sql   # 5 anomaly detection procedures
    ├── 10_streams_tasks.sql       # CDC streams + 4-node Task DAG
    ├── 11_governance.sql          # Masking policies + Row Access Policy
    ├── 12_kpi_queries.sql         # 5 production KPI queries
    └── 13_dashboard_queries.sql   # 4 dashboard analytical query sets
```

---

## ⚙️ Execution Order

> Run scripts in strict order. Step 3 (CSV upload) must happen before Step 5 (COPY INTO).

| Step | Script | Action |
|------|--------|--------|
| 1 | `01_setup.sql` | Run as **ACCOUNTADMIN** – creates DB, schemas, warehouse, roles |
| 2 | `02_file_format_stages.sql` | Creates CSV format + 5 internal stages |
| 3 | *(Upload CSVs – see below)* | PUT CSV files into Snowflake stages |
| 4 | `04_raw_tables.sql` | Creates 5 RAW tables |
| 5 | `05_copy_into.sql` | Loads master CSV files into RAW tables |
| 6 | `06_validated_layer.sql` | Creates VALIDATED tables + populates with DQ rules |
| 7 | `07_curated_layer.sql` | Creates star schema + initial load |
| 8 | `08_incremental_merge.sql` | Run after each incremental file load |
| 9 | `09_stored_procedures.sql` | Creates ANOMALY_TABLE + 5 detection procedures |
| 10 | `10_streams_tasks.sql` | Creates CDC streams + schedules Task DAG |
| 11 | `11_governance.sql` | Run as **ACCOUNTADMIN** – applies masking + RAP |
| 12 | `12_kpi_queries.sql` | Run analytic KPI queries |
| 13 | `13_dashboard_queries.sql` | Run dashboard analytical queries |

---

## 📤 Step 3: Upload CSV Files to Internal Stages

Run these PUT commands in **Snowflake CLI / SnowSQL** (replace path with your local path):

```sql
-- Patients
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/patients_master.csv @HOSPITAL_DB.RAW.patients_stage AUTO_COMPRESS=FALSE;
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/patients_inc.csv    @HOSPITAL_DB.RAW.patients_stage AUTO_COMPRESS=FALSE;

-- Doctors
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/doctors_master.csv @HOSPITAL_DB.RAW.doctors_stage AUTO_COMPRESS=FALSE;
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/doctors_inc.csv    @HOSPITAL_DB.RAW.doctors_stage AUTO_COMPRESS=FALSE;

-- Admissions
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/admissions_master.csv @HOSPITAL_DB.RAW.admissions_stage AUTO_COMPRESS=FALSE;
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/admissions_inc.csv    @HOSPITAL_DB.RAW.admissions_stage AUTO_COMPRESS=FALSE;

-- Procedures
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/procedures_master.csv @HOSPITAL_DB.RAW.procedures_stage AUTO_COMPRESS=FALSE;
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/procedures_inc.csv    @HOSPITAL_DB.RAW.procedures_stage AUTO_COMPRESS=FALSE;

-- Billing
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/billing_master.csv @HOSPITAL_DB.RAW.billing_stage AUTO_COMPRESS=FALSE;
PUT file://C:/Users/singa/Desktop/Snowflakes/csv_data/billing_inc.csv    @HOSPITAL_DB.RAW.billing_stage AUTO_COMPRESS=FALSE;
```

---

## 🏗️ Architecture Overview

```
CSV Files (Local)
      │  PUT command (SnowSQL)
      ▼
Internal Stages (@patients_stage, @doctors_stage, ...)
      │  COPY INTO
      ▼
RAW Schema (HOSPITAL_DB.RAW)
  patients_raw, doctors_raw, admissions_raw, procedures_raw, billing_raw
      │  Streams (CDC) + Validation MERGE
      ▼
VALIDATED Schema (HOSPITAL_DB.VALIDATED)
  *_validated tables + ERROR_LOG + ANOMALY_TABLE
      │  SCD2 MERGE + Fact MERGE
      ▼
CURATED Schema (HOSPITAL_DB.CURATED) – Star Schema
  dim_patients (SCD2), dim_doctors (SCD2)
  fact_admissions, fact_procedures, fact_billing
      │
      ▼
KPI & Dashboard Queries → BI Tools (Tableau / Snowsight)
```

---

## 🔐 Data Governance

| Control | Covered Fields | Applied On |
|---------|---------------|------------|
| Masking Policy (Phone) | `phone` | `PATIENTS_RAW`, `PATIENTS_VALIDATED`, `DOCTORS_RAW`, `DOCTORS_VALIDATED` |
| Masking Policy (Email) | `email` | Same tables as above |
| Masking Policy (Insurance) | `insurance_id` | `PATIENTS_RAW`, `PATIENTS_VALIDATED` |
| Row Access Policy | `department` | `ADMISSIONS_VALIDATED` + `VW_PROCEDURES_SECURED` |

---

## ✅ Data Quality Rules Summary

| Layer | Rule | Action on Failure |
|-------|------|-------------------|
| VALIDATED | Duplicate keys (ROW_NUMBER) | Log to ERROR_LOG, keep latest |
| VALIDATED | Null primary key | Log to ERROR_LOG, reject row |
| VALIDATED | RI: patient_id must exist | Log to ERROR_LOG, reject admission |
| VALIDATED | RI: doctor_id must exist | Log to ERROR_LOG, reject admission |
| VALIDATED | RI: admission_id must exist | Log to ERROR_LOG, reject procedure/billing |
| VALIDATED | discharge_time ≥ admission_time | Log to ERROR_LOG, reject row |
| VALIDATED | end_time ≥ start_time | Log to ERROR_LOG, reject procedure |
| VALIDATED | billing amounts ≥ 0 | Log to ERROR_LOG, reject bill |
| VALIDATED | bed_no numeric + positive | Log to ERROR_LOG, reject admission |

---

## 🤖 Automated Pipeline (Tasks)

```
TASK_LOAD_RAW_INCREMENTAL (every 30 min)
        └── TASK_RUN_VALIDATION (when stream has data)
                └── TASK_UPDATE_CURATED
                        └── TASK_RUN_ANOMALY_CHECKS
```

---

## 📊 Domains & Row Counts (Sample Data)

| Domain | Master Rows | Inc Rows | Key Anomalies Embedded |
|--------|-------------|----------|------------------------|
| Patients | 60 | 10 | Duplicates, null email/insurance, null phone |
| Doctors | 35 | 7 | Duplicates, null phone/email, Inactive status |
| Admissions | 62 | 8 | Orphan patient/doctor, discharge < admission, duplicate |
| Procedures | 50 | 6 | Duplicate, end < start, orphan admission, null start_time |
| Billing | 60 | 7 | Negative amounts, very high amount, orphan admission, duplicate |

---

## 🏆 Hackathon Highlights

- **Zero external dependencies** – 100% native Snowflake
- **Idempotent pipelines** – safe to re-run any script
- **SCD Type 2** – full patient/doctor history preserved
- **Generated columns** – `los_hours`, `duration_mins`, `start_delay_mins` auto-computed
- **5-procedure anomaly engine** with master orchestrator
- **Dynamic masking** – column-level + row-level governance in one place
- **Production-ready Task DAG** – 4-node with stream guards
