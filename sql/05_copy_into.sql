-- =============================================================
-- STEP 5: COPY INTO (INGESTION FROM INTERNAL STAGES)
-- =============================================================
-- NOTE: Before running COPY INTO, upload CSV files to stages:
--   PUT file:///path/to/patients_master.csv @HOSPITAL_DB.RAW.patients_stage;
--   PUT file:///path/to/patients_inc.csv    @HOSPITAL_DB.RAW.patients_stage;
--   (Repeat for each domain)
-- -------------------------------------------------------------
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA RAW;

-- ---------------------------------------------------------
-- 5.1 PATIENTS
-- ---------------------------------------------------------
COPY INTO HOSPITAL_DB.RAW.PATIENTS_RAW (
    patient_id, name, dob, gender, email, phone,
    address, city, state, insurance_id, registration_date,
    _source_file
)
FROM (
    SELECT
        $1, $2, $3, $4, $5, $6,
        $7, $8, $9, $10, $11,
        METADATA$FILENAME
    FROM @HOSPITAL_DB.RAW.patients_stage
)
FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
PATTERN     = '.*patients.*.csv'
ON_ERROR    = CONTINUE
PURGE       = FALSE;

-- ---------------------------------------------------------
-- 5.2 DOCTORS
-- ---------------------------------------------------------
COPY INTO HOSPITAL_DB.RAW.DOCTORS_RAW (
    doctor_id, name, specialization, join_date, phone, email,
    qualification, department, status,
    _source_file
)
FROM (
    SELECT
        $1, $2, $3, $4, $5, $6,
        $7, $8, $9,
        METADATA$FILENAME
    FROM @HOSPITAL_DB.RAW.doctors_stage
)
FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
PATTERN     = '.*doctors.*.csv'
ON_ERROR    = CONTINUE
PURGE       = FALSE;

-- ---------------------------------------------------------
-- 5.3 ADMISSIONS
-- ---------------------------------------------------------
COPY INTO HOSPITAL_DB.RAW.ADMISSIONS_RAW (
    admission_id, patient_id, admission_time, discharge_time,
    department, ward, bed_no, attending_doctor_id,
    admission_type, status,
    _source_file
)
FROM (
    SELECT
        $1, $2, $3, $4,
        $5, $6, $7, $8,
        $9, $10,
        METADATA$FILENAME
    FROM @HOSPITAL_DB.RAW.admissions_stage
)
FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
PATTERN     = '.*admissions.*.csv'
ON_ERROR    = CONTINUE
PURGE       = FALSE;

-- ---------------------------------------------------------
-- 5.4 PROCEDURES
-- ---------------------------------------------------------
COPY INTO HOSPITAL_DB.RAW.PROCEDURES_RAW (
    procedure_id, admission_id, patient_id, procedure_name,
    surgeon_id, scheduled_time, start_time, end_time,
    operating_room, anaesthesia_type, status,
    _source_file
)
FROM (
    SELECT
        $1, $2, $3, $4,
        $5, $6, $7, $8,
        $9, $10, $11,
        METADATA$FILENAME
    FROM @HOSPITAL_DB.RAW.procedures_stage
)
FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
PATTERN     = '.*procedures.*.csv'
ON_ERROR    = CONTINUE
PURGE       = FALSE;

-- ---------------------------------------------------------
-- 5.5 BILLING
-- ---------------------------------------------------------
COPY INTO HOSPITAL_DB.RAW.BILLING_RAW (
    bill_id, admission_id, patient_id,
    total_amount, insurance_amount, out_of_pocket_amount,
    billing_time, payment_mode, is_flagged,
    _source_file
)
FROM (
    SELECT
        $1, $2, $3,
        $4, $5, $6,
        $7, $8, $9,
        METADATA$FILENAME
    FROM @HOSPITAL_DB.RAW.billing_stage
)
FILE_FORMAT = (FORMAT_NAME = HOSPITAL_DB.RAW.CSV_FORMAT)
PATTERN     = '.*billing.*.csv'
ON_ERROR    = CONTINUE
PURGE       = FALSE;

-- Verify row counts
SELECT 'PATIENTS_RAW'  AS tbl, COUNT(*) AS rows FROM HOSPITAL_DB.RAW.PATIENTS_RAW
UNION ALL
SELECT 'DOCTORS_RAW',  COUNT(*) FROM HOSPITAL_DB.RAW.DOCTORS_RAW
UNION ALL
SELECT 'ADMISSIONS_RAW', COUNT(*) FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW
UNION ALL
SELECT 'PROCEDURES_RAW', COUNT(*) FROM HOSPITAL_DB.RAW.PROCEDURES_RAW
UNION ALL
SELECT 'BILLING_RAW',  COUNT(*) FROM HOSPITAL_DB.RAW.BILLING_RAW;
