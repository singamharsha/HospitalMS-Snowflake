-- =============================================================
-- STEP 2: FILE FORMAT & INTERNAL STAGES
-- =============================================================
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA RAW;

-- -------------------------------------------------------------
-- 2.1 CSV File Format
-- -------------------------------------------------------------
CREATE OR REPLACE FILE FORMAT HOSPITAL_DB.RAW.CSV_FORMAT
  TYPE             = CSV
  FIELD_DELIMITER  = ','
  RECORD_DELIMITER = '\n'
  SKIP_HEADER      = 1
  NULL_IF          = ('NULL', 'null', '')
  EMPTY_FIELD_AS_NULL = TRUE
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  TRIM_SPACE       = TRUE
  DATE_FORMAT      = 'AUTO'
  TIMESTAMP_FORMAT = 'AUTO'
  COMMENT          = 'Standard CSV format for hospital domain files';

-- -------------------------------------------------------------
-- 2.2 Internal Stages (one per domain)
-- -------------------------------------------------------------
CREATE OR REPLACE STAGE HOSPITAL_DB.RAW.patients_stage
  FILE_FORMAT = HOSPITAL_DB.RAW.CSV_FORMAT
  COMMENT     = 'Internal stage for patient master and incremental files';

CREATE OR REPLACE STAGE HOSPITAL_DB.RAW.doctors_stage
  FILE_FORMAT = HOSPITAL_DB.RAW.CSV_FORMAT
  COMMENT     = 'Internal stage for doctor master and incremental files';

CREATE OR REPLACE STAGE HOSPITAL_DB.RAW.admissions_stage
  FILE_FORMAT = HOSPITAL_DB.RAW.CSV_FORMAT
  COMMENT     = 'Internal stage for admissions master and incremental files';

CREATE OR REPLACE STAGE HOSPITAL_DB.RAW.procedures_stage
  FILE_FORMAT = HOSPITAL_DB.RAW.CSV_FORMAT
  COMMENT     = 'Internal stage for procedures master and incremental files';

CREATE OR REPLACE STAGE HOSPITAL_DB.RAW.billing_stage
  FILE_FORMAT = HOSPITAL_DB.RAW.CSV_FORMAT
  COMMENT     = 'Internal stage for billing master and incremental files';

-- Verify stages
SHOW STAGES;
