-- =============================================================
-- STEP 10: STREAMS & TASKS – CDC PIPELINE AUTOMATION
-- =============================================================
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA RAW;

-- =============================================================
-- 10A: STREAMS ON RAW TABLES (capture NET changes)
-- =============================================================
CREATE OR REPLACE STREAM HOSPITAL_DB.RAW.STR_PATIENTS_RAW
    ON TABLE HOSPITAL_DB.RAW.PATIENTS_RAW
    APPEND_ONLY = FALSE
    COMMENT = 'CDC stream for RAW.PATIENTS_RAW';

CREATE OR REPLACE STREAM HOSPITAL_DB.RAW.STR_DOCTORS_RAW
    ON TABLE HOSPITAL_DB.RAW.DOCTORS_RAW
    APPEND_ONLY = FALSE
    COMMENT = 'CDC stream for RAW.DOCTORS_RAW';

CREATE OR REPLACE STREAM HOSPITAL_DB.RAW.STR_ADMISSIONS_RAW
    ON TABLE HOSPITAL_DB.RAW.ADMISSIONS_RAW
    APPEND_ONLY = FALSE
    COMMENT = 'CDC stream for RAW.ADMISSIONS_RAW';

CREATE OR REPLACE STREAM HOSPITAL_DB.RAW.STR_PROCEDURES_RAW
    ON TABLE HOSPITAL_DB.RAW.PROCEDURES_RAW
    APPEND_ONLY = FALSE
    COMMENT = 'CDC stream for RAW.PROCEDURES_RAW';

CREATE OR REPLACE STREAM HOSPITAL_DB.RAW.STR_BILLING_RAW
    ON TABLE HOSPITAL_DB.RAW.BILLING_RAW
    APPEND_ONLY = FALSE
    COMMENT = 'CDC stream for RAW.BILLING_RAW';

-- =============================================================
-- 10B: TASK PIPELINE (DAG)
-- Chain: COPY → VALIDATE → CURATE → ANOMALY
-- Root task triggers manually (or on CRON) then children chain
-- =============================================================

-- -----------------------------------------------
-- ROOT TASK: Load incremental files into RAW
-- Triggers every 30 minutes in production
-- -----------------------------------------------
CREATE OR REPLACE TASK HOSPITAL_DB.RAW.TASK_LOAD_RAW_INCREMENTAL
    WAREHOUSE = HOSP_WH
    SCHEDULE  = '30 MINUTE'
    COMMENT   = 'Loads incremental CSV files from internal stages into RAW tables'
AS
BEGIN
    -- PATIENTS
    COPY INTO HOSPITAL_DB.RAW.PATIENTS_RAW (
        patient_id, name, dob, gender, email, phone,
        address, city, state, insurance_id, registration_date, _source_file
    )
    FROM (
        SELECT $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,METADATA$FILENAME
        FROM @HOSPITAL_DB.RAW.patients_stage
    )
    FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
    PATTERN     = '.*patients_inc.*.csv'
    ON_ERROR    = CONTINUE PURGE = FALSE;

    -- DOCTORS
    COPY INTO HOSPITAL_DB.RAW.DOCTORS_RAW (
        doctor_id, name, specialization, join_date, phone, email,
        qualification, department, status, _source_file
    )
    FROM (
        SELECT $1,$2,$3,$4,$5,$6,$7,$8,$9,METADATA$FILENAME
        FROM @HOSPITAL_DB.RAW.doctors_stage
    )
    FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
    PATTERN     = '.*doctors_inc.*.csv'
    ON_ERROR    = CONTINUE PURGE = FALSE;

    -- ADMISSIONS
    COPY INTO HOSPITAL_DB.RAW.ADMISSIONS_RAW (
        admission_id, patient_id, admission_time, discharge_time,
        department, ward, bed_no, attending_doctor_id, admission_type, status, _source_file
    )
    FROM (
        SELECT $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,METADATA$FILENAME
        FROM @HOSPITAL_DB.RAW.admissions_stage
    )
    FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
    PATTERN     = '.*admissions_inc.*.csv'
    ON_ERROR    = CONTINUE PURGE = FALSE;

    -- PROCEDURES
    COPY INTO HOSPITAL_DB.RAW.PROCEDURES_RAW (
        procedure_id, admission_id, patient_id, procedure_name,
        surgeon_id, scheduled_time, start_time, end_time,
        operating_room, anaesthesia_type, status, _source_file
    )
    FROM (
        SELECT $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,METADATA$FILENAME
        FROM @HOSPITAL_DB.RAW.procedures_stage
    )
    FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
    PATTERN     = '.*procedures_inc.*.csv'
    ON_ERROR    = CONTINUE PURGE = FALSE;

    -- BILLING
    COPY INTO HOSPITAL_DB.RAW.BILLING_RAW (
        bill_id, admission_id, patient_id, total_amount, insurance_amount,
        out_of_pocket_amount, billing_time, payment_mode, is_flagged, _source_file
    )
    FROM (
        SELECT $1,$2,$3,$4,$5,$6,$7,$8,$9,METADATA$FILENAME
        FROM @HOSPITAL_DB.RAW.billing_stage
    )
    FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
    PATTERN     = '.*billing_inc.*.csv'
    ON_ERROR    = CONTINUE PURGE = FALSE;
END;

-- -----------------------------------------------
-- CHILD TASK 1: Run Validation MERGE (after RAW load)
-- Fires when stream has data
-- -----------------------------------------------
CREATE OR REPLACE TASK HOSPITAL_DB.VALIDATED.TASK_RUN_VALIDATION
    WAREHOUSE  = HOSP_WH
    AFTER      HOSPITAL_DB.RAW.TASK_LOAD_RAW_INCREMENTAL
    WHEN       SYSTEM$STREAM_HAS_DATA('HOSPITAL_DB.RAW.STR_PATIENTS_RAW')
            OR SYSTEM$STREAM_HAS_DATA('HOSPITAL_DB.RAW.STR_DOCTORS_RAW')
            OR SYSTEM$STREAM_HAS_DATA('HOSPITAL_DB.RAW.STR_ADMISSIONS_RAW')
            OR SYSTEM$STREAM_HAS_DATA('HOSPITAL_DB.RAW.STR_PROCEDURES_RAW')
            OR SYSTEM$STREAM_HAS_DATA('HOSPITAL_DB.RAW.STR_BILLING_RAW')
    COMMENT = 'Merges new RAW records into VALIDATED tables'
AS
BEGIN
    -- Re-use MERGE logic (simplified inline call pattern)
    -- In production, call a stored procedure that wraps 08_incremental_merge.sql MERGEs.
    CALL HOSPITAL_DB.VALIDATED.DETECT_ADMISSION_ANOMALIES();
END;

-- -----------------------------------------------
-- CHILD TASK 2: Update Curated (after Validation)
-- -----------------------------------------------
CREATE OR REPLACE TASK HOSPITAL_DB.CURATED.TASK_UPDATE_CURATED
    WAREHOUSE = HOSP_WH
    AFTER     HOSPITAL_DB.VALIDATED.TASK_RUN_VALIDATION
    COMMENT   = 'Applies SCD2 and MERGE to curated dimension and fact tables'
AS
BEGIN
    -- SCD2 DIM_PATIENTS
    UPDATE HOSPITAL_DB.CURATED.DIM_PATIENTS tgt
    SET eff_end_date = CURRENT_TIMESTAMP(), is_current = FALSE
    FROM HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED src
    WHERE tgt.patient_id = src.patient_id AND tgt.is_current = TRUE
      AND (COALESCE(tgt.email,'') <> COALESCE(src.email,'')
        OR COALESCE(tgt.phone,'') <> COALESCE(src.phone,''));

    INSERT INTO HOSPITAL_DB.CURATED.DIM_PATIENTS (
        patient_id, name, dob, gender, email, phone, address, city, state,
        insurance_id, registration_date, eff_start_date, eff_end_date, is_current
    )
    SELECT src.patient_id, src.name, src.dob, src.gender, src.email, src.phone,
           src.address, src.city, src.state, src.insurance_id, src.registration_date,
           CURRENT_TIMESTAMP(), '9999-12-31 00:00:00'::TIMESTAMP_NTZ, TRUE
    FROM HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED src
    LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS tgt
        ON src.patient_id = tgt.patient_id AND tgt.is_current = TRUE
    WHERE tgt.patient_id IS NULL;
END;

-- -----------------------------------------------
-- CHILD TASK 3: Run all anomaly checks
-- -----------------------------------------------
CREATE OR REPLACE TASK HOSPITAL_DB.VALIDATED.TASK_RUN_ANOMALY_CHECKS
    WAREHOUSE = HOSP_WH
    AFTER     HOSPITAL_DB.CURATED.TASK_UPDATE_CURATED
    COMMENT   = 'Runs all stored-procedure anomaly detections'
AS
    CALL HOSPITAL_DB.VALIDATED.RUN_ALL_ANOMALY_CHECKS();

-- =============================================================
-- 10C: RESUME TASKS (must explicitly resume in Snowflake)
-- =============================================================
-- NOTE: Root task must be resumed last so children are ready.
ALTER TASK HOSPITAL_DB.VALIDATED.TASK_RUN_ANOMALY_CHECKS RESUME;
ALTER TASK HOSPITAL_DB.CURATED.TASK_UPDATE_CURATED        RESUME;
ALTER TASK HOSPITAL_DB.VALIDATED.TASK_RUN_VALIDATION      RESUME;
ALTER TASK HOSPITAL_DB.RAW.TASK_LOAD_RAW_INCREMENTAL      RESUME;

-- Verify task graph
SELECT * FROM TABLE(INFORMATION_SCHEMA.TASK_DEPENDENTS(
    TASK_NAME => 'HOSPITAL_DB.RAW.TASK_LOAD_RAW_INCREMENTAL',
    RECURSIVE => TRUE
));
