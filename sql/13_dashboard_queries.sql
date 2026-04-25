-- =============================================================
-- STEP 13: DASHBOARD QUERIES
-- =============================================================
USE ROLE ANALYST_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA CURATED;

-- =============================================================
-- DASHBOARD 1: PATIENT FLOW
-- Daily admissions, discharges, and active inpatient count
-- =============================================================
SELECT
    DATE_TRUNC('day', admission_time)::DATE  AS report_date,
    department,
    COUNT(*)                                  AS total_admissions,
    SUM(IFF(status = 'Discharged', 1, 0))     AS discharges,
    SUM(IFF(status = 'Active',     1, 0))     AS active_inpatients,
    SUM(IFF(admission_type = 'Emergency', 1, 0)) AS emergency_admits,
    SUM(IFF(admission_type = 'Elective',  1, 0)) AS elective_admits,
    SUM(IFF(admission_type = 'Urgent',    1, 0)) AS urgent_admits
FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS
GROUP BY 1, 2
ORDER BY 1 DESC, 3 DESC;

-- Monthly trend
SELECT
    DATE_TRUNC('month', admission_time)::DATE AS month,
    COUNT(*)                                   AS total_admissions,
    ROUND(AVG(los_hours), 1)                   AS avg_los_hours
FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS
GROUP BY 1
ORDER BY 1;


-- =============================================================
-- DASHBOARD 2: DOCTOR WORKLOAD DISTRIBUTION
-- Admissions + procedures per doctor, rolling 30-day window
-- =============================================================
WITH adm AS (
    SELECT fa.doctor_sk, COUNT(*) AS admit_cnt
    FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS fa
    WHERE fa.admission_time >= DATEADD('day', -30, CURRENT_TIMESTAMP())
    GROUP BY 1
),
proc AS (
    SELECT fp.surgeon_sk, COUNT(*) AS proc_cnt
    FROM HOSPITAL_DB.CURATED.FACT_PROCEDURES fp
    WHERE fp.start_time >= DATEADD('day', -30, CURRENT_TIMESTAMP())
    GROUP BY 1
)
SELECT
    d.doctor_id,
    d.name                                      AS doctor_name,
    d.specialization,
    d.department,
    COALESCE(a.admit_cnt, 0)                    AS admissions_30d,
    COALESCE(p.proc_cnt, 0)                     AS procedures_30d,
    COALESCE(a.admit_cnt, 0) + COALESCE(p.proc_cnt, 0) AS total_workload_30d,
    NTILE(4) OVER (ORDER BY COALESCE(a.admit_cnt,0)+COALESCE(p.proc_cnt,0) DESC)
                                                AS workload_quartile
FROM HOSPITAL_DB.CURATED.DIM_DOCTORS d
LEFT JOIN adm  a ON d.doctor_sk = a.doctor_sk
LEFT JOIN proc p ON d.doctor_sk = p.surgeon_sk
WHERE d.is_current = TRUE
ORDER BY total_workload_30d DESC;


-- =============================================================
-- DASHBOARD 3: OT (OPERATING THEATRE) UTILIZATION
-- Room-level utilization: used time vs. available time per day
-- Operating hours assumption: 8 AM – 6 PM = 10 hrs = 600 mins/day
-- =============================================================
WITH daily_ot AS (
    SELECT
        operating_room,
        DATE(start_time)                          AS ot_date,
        SUM(duration_mins)                        AS total_used_mins,
        COUNT(*)                                  AS procedures_count,
        SUM(IFF(start_delay_mins > 10, 1, 0))     AS late_starts,
        SUM(IFF(duration_mins > 240, 1, 0))       AS long_procedures
    FROM HOSPITAL_DB.CURATED.FACT_PROCEDURES
    WHERE start_time IS NOT NULL AND end_time IS NOT NULL
    GROUP BY 1, 2
)
SELECT
    operating_room,
    ot_date,
    procedures_count,
    total_used_mins,
    600                                                 AS available_mins,
    ROUND(total_used_mins / 600 * 100, 2)               AS ot_utilization_pct,
    late_starts,
    long_procedures,
    ROUND(total_used_mins / NULLIF(procedures_count,0), 1) AS avg_procedure_mins
FROM daily_ot
ORDER BY ot_date DESC, ot_utilization_pct DESC;

-- OT Room efficiency summary
SELECT
    operating_room,
    COUNT(DISTINCT ot_date)                             AS active_days,
    ROUND(AVG(total_used_mins / 600 * 100), 2)          AS avg_utilization_pct,
    SUM(procedures_count)                               AS total_procedures
FROM (
    SELECT
        operating_room,
        DATE(start_time) AS ot_date,
        SUM(duration_mins) AS total_used_mins,
        COUNT(*) AS procedures_count
    FROM HOSPITAL_DB.CURATED.FACT_PROCEDURES
    WHERE start_time IS NOT NULL AND end_time IS NOT NULL
    GROUP BY 1, 2
)
GROUP BY 1
ORDER BY avg_utilization_pct DESC;


-- =============================================================
-- DASHBOARD 4: BILLING ANOMALIES
-- Flagged bills, high-amount outliers, department breakdown
-- =============================================================

-- 4A: Open anomalies by type
SELECT
    anomaly_type,
    domain,
    COUNT(*)                AS total_anomalies,
    MIN(detected_at)        AS first_detected,
    MAX(detected_at)        AS last_detected
FROM HOSPITAL_DB.VALIDATED.ANOMALY_TABLE
WHERE is_resolved = FALSE
GROUP BY 1, 2
ORDER BY total_anomalies DESC;

-- 4B: High-billing bills with department context
SELECT
    b.bill_id,
    b.admission_id,
    a.department,
    b.total_amount,
    b.insurance_amount,
    b.out_of_pocket_amount,
    b.payment_mode,
    b.is_flagged,
    AVG(b2.total_amount) OVER (PARTITION BY a.department) AS dept_avg_amount,
    ROUND(b.total_amount / NULLIF(AVG(b2.total_amount) OVER (PARTITION BY a.department), 0), 2)
                                                          AS ratio_to_dept_avg
FROM HOSPITAL_DB.CURATED.FACT_BILLING b
JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id = a.admission_id
JOIN HOSPITAL_DB.CURATED.FACT_BILLING b2 ON b2.admission_id IN (
    SELECT admission_id FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED
    WHERE department = a.department
)
WHERE b.is_flagged = 'Y'
   OR b.total_amount > 50000
GROUP BY b.bill_id, b.admission_id, a.department,
         b.total_amount, b.insurance_amount, b.out_of_pocket_amount,
         b.payment_mode, b.is_flagged
ORDER BY ratio_to_dept_avg DESC;

-- 4C: Monthly billing summary
SELECT
    DATE_TRUNC('month', billing_time)::DATE AS month,
    COUNT(*)                                AS bill_count,
    ROUND(SUM(total_amount), 2)             AS total_revenue,
    ROUND(SUM(insurance_amount), 2)         AS insurance_revenue,
    ROUND(SUM(out_of_pocket_amount), 2)     AS oop_revenue,
    SUM(IFF(is_flagged = 'Y', 1, 0))        AS flagged_bills,
    ROUND(AVG(total_amount), 2)             AS avg_bill_amount
FROM HOSPITAL_DB.CURATED.FACT_BILLING
GROUP BY 1
ORDER BY 1;
