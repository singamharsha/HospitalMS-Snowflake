-- =============================================================
-- STEP 11: GOVERNANCE – MASKING POLICIES + ROW ACCESS POLICY
-- =============================================================
USE ROLE ACCOUNTADMIN;
USE DATABASE HOSPITAL_DB;
USE SCHEMA RAW;

-- =============================================================
-- 11A: DYNAMIC DATA MASKING POLICIES
-- =============================================================

-- 11A.1 Phone masking  →  ANALYST_ROLE sees XXX-XXXX, DE_ROLE+ sees full
CREATE OR REPLACE MASKING POLICY HOSPITAL_DB.RAW.MP_PHONE_MASK
    AS (val VARCHAR) RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('DE_ROLE', 'ADMIN_ROLE', 'SYSADMIN', 'ACCOUNTADMIN')
            THEN val
        ELSE REGEXP_REPLACE(val, '[0-9]', 'X')
    END
    COMMENT = 'Masks phone numbers for ANALYST_ROLE';

-- 11A.2 Email masking  →  partial mask: a******@domain.com
CREATE OR REPLACE MASKING POLICY HOSPITAL_DB.RAW.MP_EMAIL_MASK
    AS (val VARCHAR) RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('DE_ROLE', 'ADMIN_ROLE', 'SYSADMIN', 'ACCOUNTADMIN')
            THEN val
        ELSE
            CASE
                WHEN val IS NULL THEN NULL
                ELSE SUBSTR(val, 1, 1)
                     || REPEAT('*', CHARINDEX('@', val) - 2)
                     || SUBSTR(val, CHARINDEX('@', val))
            END
    END
    COMMENT = 'Partially masks email addresses for ANALYST_ROLE';

-- 11A.3 Insurance ID masking  →  show last 4 chars only
CREATE OR REPLACE MASKING POLICY HOSPITAL_DB.RAW.MP_INSURANCE_MASK
    AS (val VARCHAR) RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('DE_ROLE', 'ADMIN_ROLE', 'SYSADMIN', 'ACCOUNTADMIN')
            THEN val
        ELSE
            CASE
                WHEN val IS NULL THEN NULL
                ELSE REPEAT('*', GREATEST(LENGTH(val) - 4, 0))
                     || RIGHT(val, 4)
            END
    END
    COMMENT = 'Masks insurance_id showing only last 4 chars for ANALYST_ROLE';

-- Apply masking policies to PATIENTS_RAW
ALTER TABLE HOSPITAL_DB.RAW.PATIENTS_RAW
    MODIFY COLUMN phone        SET MASKING POLICY HOSPITAL_DB.RAW.MP_PHONE_MASK;

ALTER TABLE HOSPITAL_DB.RAW.PATIENTS_RAW
    MODIFY COLUMN email        SET MASKING POLICY HOSPITAL_DB.RAW.MP_EMAIL_MASK;

ALTER TABLE HOSPITAL_DB.RAW.PATIENTS_RAW
    MODIFY COLUMN insurance_id SET MASKING POLICY HOSPITAL_DB.RAW.MP_INSURANCE_MASK;

-- Apply masking policies to PATIENTS_VALIDATED (VALIDATED schema)
ALTER TABLE HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED
    MODIFY COLUMN phone        SET MASKING POLICY HOSPITAL_DB.RAW.MP_PHONE_MASK;

ALTER TABLE HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED
    MODIFY COLUMN email        SET MASKING POLICY HOSPITAL_DB.RAW.MP_EMAIL_MASK;

ALTER TABLE HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED
    MODIFY COLUMN insurance_id SET MASKING POLICY HOSPITAL_DB.RAW.MP_INSURANCE_MASK;

-- Apply masking to DOCTORS_RAW and DOCTORS_VALIDATED
ALTER TABLE HOSPITAL_DB.RAW.DOCTORS_RAW
    MODIFY COLUMN phone SET MASKING POLICY HOSPITAL_DB.RAW.MP_PHONE_MASK;

ALTER TABLE HOSPITAL_DB.RAW.DOCTORS_RAW
    MODIFY COLUMN email SET MASKING POLICY HOSPITAL_DB.RAW.MP_EMAIL_MASK;

ALTER TABLE HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED
    MODIFY COLUMN phone SET MASKING POLICY HOSPITAL_DB.RAW.MP_PHONE_MASK;

ALTER TABLE HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED
    MODIFY COLUMN email SET MASKING POLICY HOSPITAL_DB.RAW.MP_EMAIL_MASK;

-- =============================================================
-- 11B: ROW ACCESS POLICY – Department-Based Security
-- Users (via a mapping table) can only see rows in their department
-- =============================================================

-- 11B.1 Mapping table: role → allowed departments
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.DEPT_ACCESS_MAP (
    role_name   VARCHAR(100),
    department  VARCHAR(100)
);

INSERT INTO HOSPITAL_DB.RAW.DEPT_ACCESS_MAP VALUES
    ('CARDIOLOGY_ROLE',     'Cardiology'),
    ('ORTHO_ROLE',          'Orthopedics'),
    ('NEUROLOGY_ROLE',      'Neurology'),
    ('SURGERY_ROLE',        'Surgery'),
    ('PEDIATRICS_ROLE',     'Pediatrics'),
    ('ONCOLOGY_ROLE',       'Oncology'),
    ('DE_ROLE',             NULL),       -- NULL = all departments
    ('ADMIN_ROLE',          NULL),
    ('ANALYST_ROLE',        NULL);

-- 11B.2 Row Access Policy on ADMISSIONS_VALIDATED
CREATE OR REPLACE ROW ACCESS POLICY HOSPITAL_DB.RAW.RAP_DEPARTMENT_ACCESS
    AS (department VARCHAR) RETURNS BOOLEAN ->
    CURRENT_ROLE() IN ('ADMIN_ROLE', 'DE_ROLE', 'SYSADMIN', 'ACCOUNTADMIN')
    OR EXISTS (
        SELECT 1
        FROM HOSPITAL_DB.RAW.DEPT_ACCESS_MAP
        WHERE role_name  = CURRENT_ROLE()
          AND (dept_access_map.department = department OR dept_access_map.department IS NULL)
    )
    COMMENT = 'Restricts admission/procedure rows to department-associated roles';

-- Apply Row Access Policy to ADMISSIONS_VALIDATED
ALTER TABLE HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED
    ADD ROW ACCESS POLICY HOSPITAL_DB.RAW.RAP_DEPARTMENT_ACCESS ON (department);

-- Apply Row Access Policy to PROCEDURES_VALIDATED (through admission department join via view)
-- For procedures, create a secured view that enforces department RAP
CREATE OR REPLACE SECURE VIEW HOSPITAL_DB.VALIDATED.VW_PROCEDURES_SECURED AS
SELECT p.*
FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED p
JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON p.admission_id = a.admission_id;
-- (ADMISSIONS_VALIDATED already has RAP applied, so this join inherits it)

-- Verify policies
SHOW MASKING POLICIES IN DATABASE HOSPITAL_DB;
SHOW ROW ACCESS POLICIES IN DATABASE HOSPITAL_DB;
