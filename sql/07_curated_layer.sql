-- =============================================================
-- STEP 7: CURATED LAYER – STAR SCHEMA (SCD TYPE 2 + FACTS)
-- =============================================================
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA CURATED;

-- =============================================================
-- 7A: SEQUENCE for surrogate keys
-- =============================================================
CREATE OR REPLACE SEQUENCE HOSPITAL_DB.CURATED.sk_seq
  START = 1 INCREMENT = 1 COMMENT = 'Surrogate key generator';

-- =============================================================
-- 7B: DIMENSION TABLES (SCD Type 2)
-- =============================================================

-- dim_patients
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.DIM_PATIENTS (
    patient_sk          NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    patient_id          VARCHAR(20)     NOT NULL,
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
    -- SCD Type 2 control columns
    eff_start_date      TIMESTAMP_NTZ   DEFAULT CURRENT_TIMESTAMP(),
    eff_end_date        TIMESTAMP_NTZ   DEFAULT '9999-12-31 00:00:00'::TIMESTAMP_NTZ,
    is_current          BOOLEAN         DEFAULT TRUE,
    _created_at         TIMESTAMP_NTZ   DEFAULT CURRENT_TIMESTAMP()
);

-- dim_doctors
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.DIM_DOCTORS (
    doctor_sk           NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    doctor_id           VARCHAR(20)     NOT NULL,
    name                VARCHAR(100),
    specialization      VARCHAR(100),
    join_date           DATE,
    phone               VARCHAR(20),
    email               VARCHAR(100),
    qualification       VARCHAR(100),
    department          VARCHAR(100),
    status              VARCHAR(20),
    -- SCD Type 2 control columns
    eff_start_date      TIMESTAMP_NTZ   DEFAULT CURRENT_TIMESTAMP(),
    eff_end_date        TIMESTAMP_NTZ   DEFAULT '9999-12-31 00:00:00'::TIMESTAMP_NTZ,
    is_current          BOOLEAN         DEFAULT TRUE,
    _created_at         TIMESTAMP_NTZ   DEFAULT CURRENT_TIMESTAMP()
);

-- =============================================================
-- 7C: FACT TABLES
-- =============================================================

-- fact_admissions
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.FACT_ADMISSIONS (
    admission_sk        NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    admission_id        VARCHAR(20)     NOT NULL,
    patient_sk          NUMBER          REFERENCES HOSPITAL_DB.CURATED.DIM_PATIENTS(patient_sk),
    doctor_sk           NUMBER          REFERENCES HOSPITAL_DB.CURATED.DIM_DOCTORS(doctor_sk),
    admission_time      TIMESTAMP_NTZ,
    discharge_time      TIMESTAMP_NTZ,
    department          VARCHAR(100),
    ward                VARCHAR(50),
    bed_no              VARCHAR(20),
    admission_type      VARCHAR(30),
    status              VARCHAR(20),
    -- Derived metrics
    los_hours           FLOAT   GENERATED ALWAYS AS (
                            DATEDIFF('hour', admission_time, COALESCE(discharge_time, CURRENT_TIMESTAMP()))
                        ),
    _created_at         TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- fact_procedures
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.FACT_PROCEDURES (
    procedure_sk        NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    procedure_id        VARCHAR(20)     NOT NULL,
    admission_id        VARCHAR(20),
    patient_sk          NUMBER          REFERENCES HOSPITAL_DB.CURATED.DIM_PATIENTS(patient_sk),
    surgeon_sk          NUMBER          REFERENCES HOSPITAL_DB.CURATED.DIM_DOCTORS(doctor_sk),
    procedure_name      VARCHAR(200),
    scheduled_time      TIMESTAMP_NTZ,
    start_time          TIMESTAMP_NTZ,
    end_time            TIMESTAMP_NTZ,
    operating_room      VARCHAR(20),
    anaesthesia_type    VARCHAR(30),
    status              VARCHAR(20),
    -- Derived metrics
    duration_mins       FLOAT   GENERATED ALWAYS AS (
                            DATEDIFF('minute', start_time, end_time)
                        ),
    start_delay_mins    FLOAT   GENERATED ALWAYS AS (
                            DATEDIFF('minute', scheduled_time, start_time)
                        ),
    _created_at         TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- fact_billing
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.FACT_BILLING (
    billing_sk              NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    bill_id                 VARCHAR(20)     NOT NULL,
    admission_id            VARCHAR(20),
    patient_sk              NUMBER          REFERENCES HOSPITAL_DB.CURATED.DIM_PATIENTS(patient_sk),
    total_amount            FLOAT,
    insurance_amount        FLOAT,
    out_of_pocket_amount    FLOAT,
    billing_time            TIMESTAMP_NTZ,
    payment_mode            VARCHAR(30),
    is_flagged              VARCHAR(5),
    _created_at             TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- =============================================================
-- 7D: INITIAL LOAD INTO CURATED LAYER
-- =============================================================

-- Load DIM_PATIENTS (initial – all are current)
INSERT INTO HOSPITAL_DB.CURATED.DIM_PATIENTS (
    patient_id, name, dob, gender, email, phone,
    address, city, state, insurance_id, registration_date,
    eff_start_date, eff_end_date, is_current
)
SELECT
    patient_id, name, dob, gender, email, phone,
    address, city, state, insurance_id, registration_date,
    CURRENT_TIMESTAMP(), '9999-12-31 00:00:00'::TIMESTAMP_NTZ, TRUE
FROM HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED;

-- Load DIM_DOCTORS (initial)
INSERT INTO HOSPITAL_DB.CURATED.DIM_DOCTORS (
    doctor_id, name, specialization, join_date, phone, email,
    qualification, department, status,
    eff_start_date, eff_end_date, is_current
)
SELECT
    doctor_id, name, specialization, join_date, phone, email,
    qualification, department, status,
    CURRENT_TIMESTAMP(), '9999-12-31 00:00:00'::TIMESTAMP_NTZ, TRUE
FROM HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED;

-- Load FACT_ADMISSIONS
INSERT INTO HOSPITAL_DB.CURATED.FACT_ADMISSIONS (
    admission_id, patient_sk, doctor_sk,
    admission_time, discharge_time, department, ward,
    bed_no, admission_type, status
)
SELECT
    a.admission_id,
    p.patient_sk,
    d.doctor_sk,
    a.admission_time,
    a.discharge_time,
    a.department,
    a.ward,
    a.bed_no,
    a.admission_type,
    a.status
FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a
LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p
    ON a.patient_id = p.patient_id AND p.is_current = TRUE
LEFT JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS  d
    ON a.attending_doctor_id = d.doctor_id AND d.is_current = TRUE;

-- Load FACT_PROCEDURES
INSERT INTO HOSPITAL_DB.CURATED.FACT_PROCEDURES (
    procedure_id, admission_id, patient_sk, surgeon_sk,
    procedure_name, scheduled_time, start_time, end_time,
    operating_room, anaesthesia_type, status
)
SELECT
    pr.procedure_id,
    pr.admission_id,
    p.patient_sk,
    d.doctor_sk,
    pr.procedure_name,
    pr.scheduled_time,
    pr.start_time,
    pr.end_time,
    pr.operating_room,
    pr.anaesthesia_type,
    pr.status
FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED pr
LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p
    ON pr.patient_id = p.patient_id AND p.is_current = TRUE
LEFT JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS  d
    ON pr.surgeon_id = d.doctor_id AND d.is_current = TRUE;

-- Load FACT_BILLING
INSERT INTO HOSPITAL_DB.CURATED.FACT_BILLING (
    bill_id, admission_id, patient_sk,
    total_amount, insurance_amount, out_of_pocket_amount,
    billing_time, payment_mode, is_flagged
)
SELECT
    b.bill_id,
    b.admission_id,
    p.patient_sk,
    b.total_amount,
    b.insurance_amount,
    b.out_of_pocket_amount,
    b.billing_time,
    b.payment_mode,
    b.is_flagged
FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED b
LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p
    ON b.patient_id = p.patient_id AND p.is_current = TRUE;
