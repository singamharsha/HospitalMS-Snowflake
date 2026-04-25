-- =============================================================
-- STEP 4: RAW TABLES
-- =============================================================
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA RAW;

-- -------------------------------------------------------------
-- 4.1 Patients RAW
-- -------------------------------------------------------------
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.PATIENTS_RAW (
    patient_id          VARCHAR(20),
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
    _loaded_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _source_file        VARCHAR(200)
);

-- -------------------------------------------------------------
-- 4.2 Doctors RAW
-- -------------------------------------------------------------
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.DOCTORS_RAW (
    doctor_id           VARCHAR(20),
    name                VARCHAR(100),
    specialization      VARCHAR(100),
    join_date           DATE,
    phone               VARCHAR(20),
    email               VARCHAR(100),
    qualification       VARCHAR(100),
    department          VARCHAR(100),
    status              VARCHAR(20),
    _loaded_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _source_file        VARCHAR(200)
);

-- -------------------------------------------------------------
-- 4.3 Admissions RAW
-- -------------------------------------------------------------
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.ADMISSIONS_RAW (
    admission_id        VARCHAR(20),
    patient_id          VARCHAR(20),
    admission_time      TIMESTAMP_NTZ,
    discharge_time      TIMESTAMP_NTZ,
    department          VARCHAR(100),
    ward                VARCHAR(50),
    bed_no              VARCHAR(20),
    attending_doctor_id VARCHAR(20),
    admission_type      VARCHAR(30),
    status              VARCHAR(20),
    _loaded_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _source_file        VARCHAR(200)
);

-- -------------------------------------------------------------
-- 4.4 Procedures RAW
-- -------------------------------------------------------------
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.PROCEDURES_RAW (
    procedure_id        VARCHAR(20),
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
    _loaded_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _source_file        VARCHAR(200)
);

-- -------------------------------------------------------------
-- 4.5 Billing RAW
-- -------------------------------------------------------------
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.BILLING_RAW (
    bill_id                 VARCHAR(20),
    admission_id            VARCHAR(20),
    patient_id              VARCHAR(20),
    total_amount            FLOAT,
    insurance_amount        FLOAT,
    out_of_pocket_amount    FLOAT,
    billing_time            TIMESTAMP_NTZ,
    payment_mode            VARCHAR(30),
    is_flagged              VARCHAR(5),
    _loaded_at              TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _source_file            VARCHAR(200)
);
