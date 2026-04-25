-- =============================================================
-- STEP 9: STORED PROCEDURES – ANOMALY DETECTION
-- =============================================================
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA VALIDATED;

-- =============================================================
-- 9A: ANOMALY TABLE
-- =============================================================
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
    anomaly_id      NUMBER AUTOINCREMENT PRIMARY KEY,
    anomaly_type    VARCHAR(60)     NOT NULL,
    domain          VARCHAR(30),
    record_key      VARCHAR(100),
    detail          VARCHAR(1000),
    detected_at     TIMESTAMP_NTZ   DEFAULT CURRENT_TIMESTAMP(),
    is_resolved     BOOLEAN         DEFAULT FALSE
);

-- =============================================================
-- 9B: PROCEDURE 1 – BED CONFLICT DETECTION
-- Two patients occupying the same bed at the same time
-- =============================================================
CREATE OR REPLACE PROCEDURE HOSPITAL_DB.VALIDATED.DETECT_BED_CONFLICTS()
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    inserted_count INT DEFAULT 0;
BEGIN
    INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
        anomaly_type, domain, record_key, detail
    )
    SELECT DISTINCT
        'BED_CONFLICT',
        'ADMISSIONS',
        a1.admission_id || ' vs ' || a2.admission_id,
        'Bed ' || a1.bed_no || ' in ward ' || a1.ward ||
        ': both ' || a1.admission_id || ' and ' || a2.admission_id ||
        ' overlap between ' ||
        GREATEST(a1.admission_time, a2.admission_time)::VARCHAR || ' and ' ||
        LEAST(COALESCE(a1.discharge_time, CURRENT_TIMESTAMP()),
              COALESCE(a2.discharge_time, CURRENT_TIMESTAMP()))::VARCHAR
    FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a1
    JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a2
        ON a1.bed_no  = a2.bed_no
       AND a1.ward    = a2.ward
       AND a1.admission_id < a2.admission_id
       AND a1.admission_time < COALESCE(a2.discharge_time, CURRENT_TIMESTAMP())
       AND a2.admission_time < COALESCE(a1.discharge_time, CURRENT_TIMESTAMP());

    inserted_count := SQLROWCOUNT;
    RETURN 'BED_CONFLICT: ' || inserted_count || ' anomalies inserted.';
END;
$$;

-- =============================================================
-- 9C: PROCEDURE 2 – PROCEDURE CLASH (Surgeon overlap)
-- =============================================================
CREATE OR REPLACE PROCEDURE HOSPITAL_DB.VALIDATED.DETECT_PROCEDURE_CLASHES()
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    inserted_count INT DEFAULT 0;
BEGIN
    INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
        anomaly_type, domain, record_key, detail
    )
    SELECT DISTINCT
        'PROCEDURE_CLASH',
        'PROCEDURES',
        p1.procedure_id || ' vs ' || p2.procedure_id,
        'Surgeon ' || p1.surgeon_id ||
        ' has overlapping procedures: ' || p1.procedure_id ||
        ' (' || p1.start_time::VARCHAR || ' – ' || p1.end_time::VARCHAR || ')' ||
        ' and ' || p2.procedure_id ||
        ' (' || p2.start_time::VARCHAR || ' – ' || p2.end_time::VARCHAR || ')'
    FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED p1
    JOIN HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED p2
        ON p1.surgeon_id    = p2.surgeon_id
       AND p1.procedure_id != p2.procedure_id
       AND p1.start_time    < p2.end_time
       AND p2.start_time    < p1.end_time
    WHERE p1.start_time IS NOT NULL AND p1.end_time IS NOT NULL
      AND p2.start_time IS NOT NULL AND p2.end_time IS NOT NULL;

    inserted_count := SQLROWCOUNT;
    RETURN 'PROCEDURE_CLASH: ' || inserted_count || ' anomalies inserted.';
END;
$$;

-- =============================================================
-- 9D: PROCEDURE 3 – OT OVERRUN
-- Procedures where duration > 3 × AVG duration for that procedure name
-- =============================================================
CREATE OR REPLACE PROCEDURE HOSPITAL_DB.VALIDATED.DETECT_OT_OVERRUNS()
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    inserted_count INT DEFAULT 0;
BEGIN
    INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
        anomaly_type, domain, record_key, detail
    )
    WITH avg_dur AS (
        SELECT
            procedure_name,
            AVG(DATEDIFF('minute', start_time, end_time)) AS avg_mins,
            STDDEV(DATEDIFF('minute', start_time, end_time)) AS stddev_mins
        FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED
        WHERE start_time IS NOT NULL AND end_time IS NOT NULL
        GROUP BY procedure_name
    )
    SELECT
        'OT_OVERRUN',
        'PROCEDURES',
        p.procedure_id,
        p.procedure_name || ': actual=' ||
        DATEDIFF('minute', p.start_time, p.end_time)::VARCHAR ||
        ' mins, avg=' || ROUND(a.avg_mins, 1)::VARCHAR || ' mins (threshold: 3×avg)'
    FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED p
    JOIN avg_dur a ON p.procedure_name = a.procedure_name
    WHERE p.start_time IS NOT NULL AND p.end_time IS NOT NULL
      AND DATEDIFF('minute', p.start_time, p.end_time) > 3 * a.avg_mins;

    inserted_count := SQLROWCOUNT;
    RETURN 'OT_OVERRUN: ' || inserted_count || ' anomalies inserted.';
END;
$$;

-- =============================================================
-- 9E: PROCEDURE 4 – ADMISSION ANOMALY
-- Multiple ACTIVE admissions for the same patient
-- =============================================================
CREATE OR REPLACE PROCEDURE HOSPITAL_DB.VALIDATED.DETECT_ADMISSION_ANOMALIES()
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    inserted_count INT DEFAULT 0;
BEGIN
    INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
        anomaly_type, domain, record_key, detail
    )
    SELECT
        'MULTIPLE_ACTIVE_ADMISSIONS',
        'ADMISSIONS',
        patient_id,
        'Patient ' || patient_id || ' has ' || COUNT(*)::VARCHAR ||
        ' active admissions simultaneously'
    FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED
    WHERE status = 'Active'
    GROUP BY patient_id
    HAVING COUNT(*) > 1;

    inserted_count := SQLROWCOUNT;
    RETURN 'ADMISSION_ANOMALY: ' || inserted_count || ' anomalies inserted.';
END;
$$;

-- =============================================================
-- 9F: PROCEDURE 5 – BILLING ANOMALIES
-- (a) Total amount > 3× average for that department
-- (b) Duplicate billing_time for same admission
-- =============================================================
CREATE OR REPLACE PROCEDURE HOSPITAL_DB.VALIDATED.DETECT_BILLING_ANOMALIES()
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    high_count INT DEFAULT 0;
    dup_count  INT DEFAULT 0;
BEGIN
    -- (a) High billing amount
    INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
        anomaly_type, domain, record_key, detail
    )
    WITH dept_avg AS (
        SELECT
            a.department,
            AVG(b.total_amount)    AS avg_amt,
            3 * AVG(b.total_amount) AS threshold
        FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED b
        JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id = a.admission_id
        GROUP BY a.department
    )
    SELECT
        'HIGH_BILLING',
        'BILLING',
        b.bill_id,
        'bill ' || b.bill_id || ' total_amount=' || b.total_amount::VARCHAR ||
        ' exceeds 3× dept avg=' || ROUND(da.avg_amt, 2)::VARCHAR ||
        ' for dept=' || a.department
    FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED b
    JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id = a.admission_id
    JOIN dept_avg da ON a.department = da.department
    WHERE b.total_amount > da.threshold;

    high_count := SQLROWCOUNT;

    -- (b) Duplicate billing_time per admission
    INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
        anomaly_type, domain, record_key, detail
    )
    SELECT
        'DUPLICATE_BILLING_TIME',
        'BILLING',
        admission_id,
        'admission_id ' || admission_id || ' has ' || COUNT(*)::VARCHAR ||
        ' bills at same billing_time ' || billing_time::VARCHAR
    FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED
    GROUP BY admission_id, billing_time
    HAVING COUNT(*) > 1;

    dup_count := SQLROWCOUNT;

    RETURN 'BILLING_ANOMALY: ' || high_count || ' high_billing + ' || dup_count || ' duplicate_time anomalies inserted.';
END;
$$;

-- =============================================================
-- 9G: MASTER PROCEDURE – Run all anomaly checks
-- =============================================================
CREATE OR REPLACE PROCEDURE HOSPITAL_DB.VALIDATED.RUN_ALL_ANOMALY_CHECKS()
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    r1 VARCHAR;
    r2 VARCHAR;
    r3 VARCHAR;
    r4 VARCHAR;
    r5 VARCHAR;
BEGIN
    CALL HOSPITAL_DB.VALIDATED.DETECT_BED_CONFLICTS()        INTO r1;
    CALL HOSPITAL_DB.VALIDATED.DETECT_PROCEDURE_CLASHES()    INTO r2;
    CALL HOSPITAL_DB.VALIDATED.DETECT_OT_OVERRUNS()          INTO r3;
    CALL HOSPITAL_DB.VALIDATED.DETECT_ADMISSION_ANOMALIES()  INTO r4;
    CALL HOSPITAL_DB.VALIDATED.DETECT_BILLING_ANOMALIES()    INTO r5;
    RETURN r1 || ' | ' || r2 || ' | ' || r3 || ' | ' || r4 || ' | ' || r5;
END;
$$;

-- Test: CALL HOSPITAL_DB.VALIDATED.RUN_ALL_ANOMALY_CHECKS();
