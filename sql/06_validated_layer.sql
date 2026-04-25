-- =============================================================
-- STEP 6: VALIDATED LAYER – TABLES + POPULATION LOGIC
-- =============================================================
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA VALIDATED;

-- =============================================================
-- 6A: CREATE ERROR TABLE (collects all failed records)
-- =============================================================
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.ERROR_LOG (
    error_id            NUMBER AUTOINCREMENT PRIMARY KEY,
    domain              VARCHAR(30),
    record_key          VARCHAR(50),
    error_type          VARCHAR(100),
    error_detail        VARCHAR(500),
    raw_data            VARIANT,
    detected_at         TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- =============================================================
-- 6B: VALIDATED TABLES DDL
-- =============================================================

-- Patients Validated
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED (
    patient_id          VARCHAR(20) PRIMARY KEY,
    name                VARCHAR(100),
    dob                 DATE,
    gender              VARCHAR(10),
    email               VARCHAR(100),
    phone               VARCHAR(20),
    address             VARCHAR(200),
    city                VARCHAR(50),
    state               VARCHAR(50),
    insurance_id        VARCHAR(30),
    registration_date   DATE,
    _validated_at       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Doctors Validated
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED (
    doctor_id           VARCHAR(20) PRIMARY KEY,
    name                VARCHAR(100),
    specialization      VARCHAR(100),
    join_date           DATE,
    phone               VARCHAR(20),
    email               VARCHAR(100),
    qualification       VARCHAR(100),
    department          VARCHAR(100),
    status              VARCHAR(20),
    _validated_at       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Admissions Validated
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED (
    admission_id        VARCHAR(20) PRIMARY KEY,
    patient_id          VARCHAR(20),
    admission_time      TIMESTAMP_NTZ,
    discharge_time      TIMESTAMP_NTZ,
    department          VARCHAR(100),
    ward                VARCHAR(50),
    bed_no              VARCHAR(20),
    attending_doctor_id VARCHAR(20),
    admission_type      VARCHAR(30),
    status              VARCHAR(20),
    _validated_at       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Procedures Validated
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED (
    procedure_id        VARCHAR(20) PRIMARY KEY,
    admission_id        VARCHAR(20),
    patient_id          VARCHAR(20),
    procedure_name      VARCHAR(200),
    surgeon_id          VARCHAR(20),
    scheduled_time      TIMESTAMP_NTZ,
    start_time          TIMESTAMP_NTZ,
    end_time            TIMESTAMP_NTZ,
    operating_room      VARCHAR(20),
    anaesthesia_type    VARCHAR(30),
    status              VARCHAR(20),
    _validated_at       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Billing Validated
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.BILLING_VALIDATED (
    bill_id                 VARCHAR(20) PRIMARY KEY,
    admission_id            VARCHAR(20),
    patient_id              VARCHAR(20),
    total_amount            FLOAT,
    insurance_amount        FLOAT,
    out_of_pocket_amount    FLOAT,
    billing_time            TIMESTAMP_NTZ,
    payment_mode            VARCHAR(30),
    is_flagged              VARCHAR(5),
    _validated_at           TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- =============================================================
-- 6C: POPULATE VALIDATED TABLES
-- =============================================================

-- -----------------------------------------------
-- 6C.1 PATIENTS – Dedup + Null key check
-- -----------------------------------------------
INSERT INTO HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED
WITH ranked AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY patient_id
            ORDER BY _loaded_at DESC
        ) AS rn
    FROM HOSPITAL_DB.RAW.PATIENTS_RAW
    WHERE patient_id IS NOT NULL
),
valid_rows AS (
    SELECT * FROM ranked WHERE rn = 1
)
SELECT
    patient_id, name, dob, gender, email, phone,
    address, city, state, insurance_id, registration_date,
    CURRENT_TIMESTAMP()
FROM valid_rows;

-- Log duplicate patients
INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY patient_id ORDER BY _loaded_at DESC
        ) AS rn
    FROM HOSPITAL_DB.RAW.PATIENTS_RAW WHERE patient_id IS NOT NULL
)
SELECT
    'PATIENTS', patient_id, 'DUPLICATE_RECORD',
    'Duplicate patient_id removed; kept latest',
    OBJECT_CONSTRUCT(*) AS raw_data
FROM ranked WHERE rn > 1;

-- Log null patient_id
INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
SELECT 'PATIENTS', 'NULL', 'NULL_PRIMARY_KEY', 'patient_id is NULL', OBJECT_CONSTRUCT(*)
FROM HOSPITAL_DB.RAW.PATIENTS_RAW WHERE patient_id IS NULL;

-- -----------------------------------------------
-- 6C.2 DOCTORS – Dedup + Null key check
-- -----------------------------------------------
INSERT INTO HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED
WITH ranked AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY doctor_id ORDER BY _loaded_at DESC
        ) AS rn
    FROM HOSPITAL_DB.RAW.DOCTORS_RAW WHERE doctor_id IS NOT NULL
)
SELECT doctor_id, name, specialization, join_date, phone, email,
       qualification, department, status, CURRENT_TIMESTAMP()
FROM ranked WHERE rn = 1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY doctor_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.DOCTORS_RAW WHERE doctor_id IS NOT NULL
)
SELECT 'DOCTORS', doctor_id, 'DUPLICATE_RECORD', 'Duplicate doctor_id removed', OBJECT_CONSTRUCT(*)
FROM ranked WHERE rn > 1;

-- -----------------------------------------------
-- 6C.3 ADMISSIONS – Dedup + RI + Temporal checks
-- -----------------------------------------------
INSERT INTO HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED
WITH ranked AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY admission_id ORDER BY _loaded_at DESC
        ) AS rn
    FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL
),
deduped AS (
    SELECT * FROM ranked WHERE rn = 1
),
ri_checked AS (
    SELECT d.*
    FROM deduped d
    INNER JOIN HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED p ON d.patient_id = p.patient_id
    INNER JOIN HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED  dr ON d.attending_doctor_id = dr.doctor_id
),
temporal_valid AS (
    SELECT * FROM ri_checked
    WHERE discharge_time IS NULL                          -- active admission (no discharge yet)
       OR discharge_time >= admission_time                -- valid range
),
bed_no_valid AS (
    SELECT * FROM temporal_valid
    WHERE TRY_TO_NUMBER(bed_no) IS NOT NULL AND TRY_TO_NUMBER(bed_no) > 0
)
SELECT admission_id, patient_id, admission_time, discharge_time,
       department, ward, bed_no, attending_doctor_id,
       admission_type, status, CURRENT_TIMESTAMP()
FROM bed_no_valid;

-- Log admission errors
INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
-- Duplicates
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL
)
SELECT 'ADMISSIONS', admission_id, 'DUPLICATE_RECORD', 'Duplicate admission_id removed', OBJECT_CONSTRUCT(*)
FROM ranked WHERE rn > 1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
-- RI violations: patient not in validated
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1)
SELECT 'ADMISSIONS', d.admission_id, 'RI_VIOLATION_PATIENT',
       'patient_id ' || d.patient_id || ' not found in PATIENTS_VALIDATED', OBJECT_CONSTRUCT(d.*)
FROM deduped d
LEFT JOIN HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED p ON d.patient_id = p.patient_id
WHERE p.patient_id IS NULL;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
-- RI violations: doctor not in validated
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1)
SELECT 'ADMISSIONS', d.admission_id, 'RI_VIOLATION_DOCTOR',
       'attending_doctor_id ' || d.attending_doctor_id || ' not found in DOCTORS_VALIDATED', OBJECT_CONSTRUCT(d.*)
FROM deduped d
LEFT JOIN HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED dr ON d.attending_doctor_id = dr.doctor_id
WHERE dr.doctor_id IS NULL;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
-- Temporal violation: discharge before admission
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1)
SELECT 'ADMISSIONS', admission_id, 'TEMPORAL_VIOLATION',
       'discharge_time < admission_time', OBJECT_CONSTRUCT(*)
FROM deduped
WHERE discharge_time IS NOT NULL AND discharge_time < admission_time;

-- -----------------------------------------------
-- 6C.4 PROCEDURES – Dedup + RI + Temporal checks
-- -----------------------------------------------
INSERT INTO HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1),
ri_ok AS (
    SELECT d.* FROM deduped d
    INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON d.admission_id = a.admission_id
),
temporal_ok AS (
    SELECT * FROM ri_ok
    WHERE (start_time IS NULL OR start_time >= scheduled_time)
      AND (end_time IS NULL OR start_time IS NULL OR end_time >= start_time)
)
SELECT procedure_id, admission_id, patient_id, procedure_name,
       surgeon_id, scheduled_time, start_time, end_time,
       operating_room, anaesthesia_type, status, CURRENT_TIMESTAMP()
FROM temporal_ok;

-- Log procedure errors
INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL
)
SELECT 'PROCEDURES', procedure_id, 'DUPLICATE_RECORD', 'Duplicate procedure_id removed', OBJECT_CONSTRUCT(*)
FROM ranked WHERE rn > 1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1)
SELECT 'PROCEDURES', p.procedure_id, 'RI_VIOLATION_ADMISSION',
       'admission_id ' || p.admission_id || ' not found in ADMISSIONS_VALIDATED', OBJECT_CONSTRUCT(p.*)
FROM deduped p
LEFT JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON p.admission_id = a.admission_id
WHERE a.admission_id IS NULL;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1)
SELECT 'PROCEDURES', procedure_id, 'TEMPORAL_VIOLATION',
       'end_time < start_time or start_time < scheduled_time', OBJECT_CONSTRUCT(*)
FROM deduped
WHERE (end_time IS NOT NULL AND start_time IS NOT NULL AND end_time < start_time)
   OR (start_time IS NOT NULL AND start_time < scheduled_time);

-- -----------------------------------------------
-- 6C.5 BILLING – Dedup + RI + Temporal + Value checks
-- -----------------------------------------------
INSERT INTO HOSPITAL_DB.VALIDATED.BILLING_VALIDATED
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1),
ri_ok AS (
    SELECT b.* FROM deduped b
    INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id = a.admission_id
),
value_ok AS (
    SELECT * FROM ri_ok
    WHERE total_amount >= 0
      AND insurance_amount >= 0
      AND out_of_pocket_amount >= 0
),
temporal_ok AS (
    SELECT b.* FROM value_ok b
    INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id = a.admission_id
    WHERE b.billing_time >= a.admission_time
)
SELECT bill_id, admission_id, patient_id, total_amount, insurance_amount,
       out_of_pocket_amount, billing_time, payment_mode, is_flagged, CURRENT_TIMESTAMP()
FROM temporal_ok;

-- Log billing errors
INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL
)
SELECT 'BILLING', bill_id, 'DUPLICATE_RECORD', 'Duplicate bill_id removed', OBJECT_CONSTRUCT(*)
FROM ranked WHERE rn > 1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1)
SELECT 'BILLING', bill_id, 'NEGATIVE_AMOUNT',
       'total_amount=' || total_amount || '; amounts must be >= 0', OBJECT_CONSTRUCT(*)
FROM deduped
WHERE total_amount < 0 OR insurance_amount < 0 OR out_of_pocket_amount < 0;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain, record_key, error_type, error_detail, raw_data)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn = 1)
SELECT 'BILLING', b.bill_id, 'RI_VIOLATION_ADMISSION',
       'admission_id ' || b.admission_id || ' not found in ADMISSIONS_VALIDATED', OBJECT_CONSTRUCT(b.*)
FROM deduped b
LEFT JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id = a.admission_id
WHERE a.admission_id IS NULL;
