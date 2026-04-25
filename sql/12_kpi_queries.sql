-- =============================================================
-- STEP 12: KPI QUERIES
-- =============================================================
USE ROLE ANALYST_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA CURATED;

-- =============================================================
-- KPI 1: BED OCCUPANCY RATE
-- Occupied bed-hours / total available bed-hours per ward per day
-- Assumes beds run 24/7; total capacity = distinct beds × 24 hrs
-- =============================================================
WITH daily_occupancy AS (
    SELECT
        department,
        ward,
        DATE_TRUNC('day', admission_time)::DATE AS occ_date,
        SUM(
            DATEDIFF('hour',
                admission_time,
                LEAST(COALESCE(discharge_time, DATEADD('day', 1, DATE_TRUNC('day', admission_time))),
                      DATEADD('day', 1, DATE_TRUNC('day', admission_time)))
            )
        ) AS occupied_hours
    FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS
    GROUP BY 1, 2, 3
),
capacity AS (
    SELECT
        department,
        ward,
        COUNT(DISTINCT bed_no) AS total_beds
    FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS
    GROUP BY 1, 2
)
SELECT
    d.department,
    d.ward,
    d.occ_date,
    d.occupied_hours,
    c.total_beds,
    c.total_beds * 24                       AS total_available_hours,
    ROUND(d.occupied_hours / NULLIF(c.total_beds * 24, 0) * 100, 2) AS bed_occupancy_rate_pct
FROM daily_occupancy d
JOIN capacity        c ON d.department = c.department AND d.ward = c.ward
ORDER BY d.occ_date DESC, bed_occupancy_rate_pct DESC;


-- =============================================================
-- KPI 2: ADMISSION TURNAROUND TIME
-- AVG length of stay in hours, by department & admission type
-- =============================================================
SELECT
    department,
    admission_type,
    COUNT(*)                                    AS total_admissions,
    ROUND(AVG(los_hours), 2)                    AS avg_los_hours,
    ROUND(MIN(los_hours), 2)                    AS min_los_hours,
    ROUND(MAX(los_hours), 2)                    AS max_los_hours,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY los_hours), 2) AS median_los_hours
FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS
WHERE discharge_time IS NOT NULL
GROUP BY 1, 2
ORDER BY avg_los_hours DESC;


-- =============================================================
-- KPI 3: SURGERY EFFICIENCY
-- % of surgeries starting within ±10 minutes of scheduled time
-- =============================================================
WITH surgery_timing AS (
    SELECT
        procedure_id,
        procedure_name,
        operating_room,
        start_delay_mins,
        CASE
            WHEN start_delay_mins BETWEEN -10 AND 10 THEN TRUE
            ELSE FALSE
        END AS on_time
    FROM HOSPITAL_DB.CURATED.FACT_PROCEDURES
    WHERE start_time IS NOT NULL AND scheduled_time IS NOT NULL
)
SELECT
    operating_room,
    COUNT(*)                                        AS total_procedures,
    SUM(IFF(on_time, 1, 0))                         AS on_time_procedures,
    ROUND(SUM(IFF(on_time, 1, 0)) / NULLIF(COUNT(*), 0) * 100, 2) AS surgery_efficiency_pct,
    ROUND(AVG(start_delay_mins), 1)                 AS avg_start_delay_mins
FROM surgery_timing
GROUP BY 1
ORDER BY surgery_efficiency_pct DESC;


-- =============================================================
-- KPI 4: DOCTOR WORKLOAD
-- Avg admissions + procedures per doctor per day
-- =============================================================
WITH admission_load AS (
    SELECT
        d.doctor_id,
        d.name              AS doctor_name,
        d.department,
        DATE(fa.admission_time) AS work_date,
        COUNT(fa.admission_id)  AS adm_count
    FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS fa
    JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS d
        ON fa.doctor_sk = d.doctor_sk AND d.is_current = TRUE
    GROUP BY 1, 2, 3, 4
),
procedure_load AS (
    SELECT
        d.doctor_id,
        DATE(fp.start_time) AS work_date,
        COUNT(fp.procedure_id) AS proc_count
    FROM HOSPITAL_DB.CURATED.FACT_PROCEDURES fp
    JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS d
        ON fp.surgeon_sk = d.doctor_sk AND d.is_current = TRUE
    WHERE fp.start_time IS NOT NULL
    GROUP BY 1, 2
)
SELECT
    COALESCE(a.doctor_id, p.doctor_id)    AS doctor_id,
    MAX(a.doctor_name)                    AS doctor_name,
    MAX(a.department)                     AS department,
    COALESCE(a.work_date, p.work_date)    AS work_date,
    COALESCE(a.adm_count, 0)              AS admissions,
    COALESCE(p.proc_count, 0)             AS procedures,
    COALESCE(a.adm_count, 0) + COALESCE(p.proc_count, 0) AS total_workload
FROM admission_load a
FULL OUTER JOIN procedure_load p
    ON a.doctor_id = p.doctor_id AND a.work_date = p.work_date
ORDER BY work_date DESC, total_workload DESC;


-- =============================================================
-- KPI 5: BILLING ACCURACY
-- 1 − (# anomalies / total bills)
-- =============================================================
WITH anomaly_counts AS (
    SELECT COUNT(DISTINCT record_key) AS flagged_bills
    FROM HOSPITAL_DB.VALIDATED.ANOMALY_TABLE
    WHERE domain = 'BILLING'
      AND anomaly_type IN ('HIGH_BILLING', 'DUPLICATE_BILLING_TIME')
      AND is_resolved = FALSE
),
total_bills AS (
    SELECT COUNT(*) AS total FROM HOSPITAL_DB.CURATED.FACT_BILLING
)
SELECT
    t.total                                                   AS total_bills,
    a.flagged_bills,
    ROUND(1 - a.flagged_bills / NULLIF(t.total, 0), 4)        AS billing_accuracy_rate,
    ROUND((1 - a.flagged_bills / NULLIF(t.total, 0)) * 100, 2) AS billing_accuracy_pct
FROM total_bills t
CROSS JOIN anomaly_counts a;
