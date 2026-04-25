-- ================================================================
-- HOSPITAL_DB: PART B – VALIDATED + CURATED + KPI QUERIES
-- Run AFTER 00A_run_setup_and_data.sql
-- ================================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;

-- ================================================================
-- ERROR LOG
-- ================================================================
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.ERROR_LOG (
    error_id    NUMBER AUTOINCREMENT PRIMARY KEY,
    domain      VARCHAR(30), record_key VARCHAR(50),
    error_type  VARCHAR(100), error_detail VARCHAR(500),
    detected_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ================================================================
-- VALIDATED TABLES DDL
-- ================================================================
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED (
    patient_id VARCHAR(20) PRIMARY KEY, name VARCHAR(100), dob DATE,
    gender VARCHAR(10), email VARCHAR(100), phone VARCHAR(20),
    address VARCHAR(200), city VARCHAR(50), state VARCHAR(50),
    insurance_id VARCHAR(30), registration_date DATE,
    _validated_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED (
    doctor_id VARCHAR(20) PRIMARY KEY, name VARCHAR(100),
    specialization VARCHAR(100), join_date DATE, phone VARCHAR(20),
    email VARCHAR(100), qualification VARCHAR(100),
    department VARCHAR(100), status VARCHAR(20),
    _validated_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED (
    admission_id VARCHAR(20) PRIMARY KEY, patient_id VARCHAR(20),
    admission_time TIMESTAMP_NTZ, discharge_time TIMESTAMP_NTZ,
    department VARCHAR(100), ward VARCHAR(50), bed_no VARCHAR(20),
    attending_doctor_id VARCHAR(20), admission_type VARCHAR(30),
    status VARCHAR(20), _validated_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED (
    procedure_id VARCHAR(20) PRIMARY KEY, admission_id VARCHAR(20),
    patient_id VARCHAR(20), procedure_name VARCHAR(200), surgeon_id VARCHAR(20),
    scheduled_time TIMESTAMP_NTZ, start_time TIMESTAMP_NTZ, end_time TIMESTAMP_NTZ,
    operating_room VARCHAR(20), anaesthesia_type VARCHAR(30), status VARCHAR(20),
    _validated_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.BILLING_VALIDATED (
    bill_id VARCHAR(20) PRIMARY KEY, admission_id VARCHAR(20), patient_id VARCHAR(20),
    total_amount FLOAT, insurance_amount FLOAT, out_of_pocket_amount FLOAT,
    billing_time TIMESTAMP_NTZ, payment_mode VARCHAR(30), is_flagged VARCHAR(5),
    _validated_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (
    anomaly_id   NUMBER AUTOINCREMENT PRIMARY KEY,
    anomaly_type VARCHAR(60), domain VARCHAR(30),
    record_key   VARCHAR(100), detail VARCHAR(1000),
    detected_at  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    is_resolved  BOOLEAN DEFAULT FALSE
);

-- ================================================================
-- POPULATE VALIDATED – PATIENTS (dedup, null-key check)
-- ================================================================
INSERT INTO HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY patient_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.PATIENTS_RAW WHERE patient_id IS NOT NULL
)
SELECT patient_id,name,dob,gender,email,phone,address,city,state,insurance_id,registration_date,CURRENT_TIMESTAMP()
FROM ranked WHERE rn = 1;

-- Log duplicates
INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY patient_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.PATIENTS_RAW WHERE patient_id IS NOT NULL
)
SELECT 'PATIENTS',patient_id,'DUPLICATE_RECORD','Duplicate patient_id; kept latest'
FROM ranked WHERE rn > 1;

-- ================================================================
-- POPULATE VALIDATED – DOCTORS (dedup)
-- ================================================================
INSERT INTO HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY doctor_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.DOCTORS_RAW WHERE doctor_id IS NOT NULL
)
SELECT doctor_id,name,specialization,join_date,phone,email,qualification,department,status,CURRENT_TIMESTAMP()
FROM ranked WHERE rn = 1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY doctor_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.DOCTORS_RAW WHERE doctor_id IS NOT NULL
)
SELECT 'DOCTORS',doctor_id,'DUPLICATE_RECORD','Duplicate doctor_id removed'
FROM ranked WHERE rn > 1;

-- ================================================================
-- POPULATE VALIDATED – ADMISSIONS (dedup + RI + temporal)
-- ================================================================
INSERT INTO HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn=1),
ri_ok AS (
    SELECT d.* FROM deduped d
    INNER JOIN HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED p ON d.patient_id=p.patient_id
    INNER JOIN HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED dr ON d.attending_doctor_id=dr.doctor_id
),
temporal_ok AS (
    SELECT * FROM ri_ok WHERE discharge_time IS NULL OR discharge_time >= admission_time
),
bed_ok AS (SELECT * FROM temporal_ok WHERE TRY_TO_NUMBER(bed_no) IS NOT NULL AND TRY_TO_NUMBER(bed_no)>0)
SELECT admission_id,patient_id,admission_time,discharge_time,department,ward,bed_no,attending_doctor_id,admission_type,status,CURRENT_TIMESTAMP()
FROM bed_ok;

-- Log admission errors
INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL)
SELECT 'ADMISSIONS',admission_id,'DUPLICATE_RECORD','Duplicate admission_id' FROM ranked WHERE rn>1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL), deduped AS (SELECT * FROM ranked WHERE rn=1)
SELECT 'ADMISSIONS',d.admission_id,'RI_VIOLATION_PATIENT','patient_id '||d.patient_id||' not found'
FROM deduped d LEFT JOIN HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED p ON d.patient_id=p.patient_id WHERE p.patient_id IS NULL;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL), deduped AS (SELECT * FROM ranked WHERE rn=1)
SELECT 'ADMISSIONS',admission_id,'TEMPORAL_VIOLATION','discharge_time < admission_time'
FROM deduped WHERE discharge_time IS NOT NULL AND discharge_time < admission_time;

-- ================================================================
-- POPULATE VALIDATED – PROCEDURES (dedup + RI + temporal)
-- ================================================================
INSERT INTO HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn=1),
ri_ok AS (SELECT d.* FROM deduped d INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON d.admission_id=a.admission_id),
temporal_ok AS (
    SELECT * FROM ri_ok
    WHERE (start_time IS NULL OR start_time >= scheduled_time)
      AND (end_time IS NULL OR start_time IS NULL OR end_time >= start_time)
)
SELECT procedure_id,admission_id,patient_id,procedure_name,surgeon_id,scheduled_time,start_time,end_time,operating_room,anaesthesia_type,status,CURRENT_TIMESTAMP()
FROM temporal_ok;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL)
SELECT 'PROCEDURES',procedure_id,'DUPLICATE_RECORD','Dup procedure_id' FROM ranked WHERE rn>1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL), deduped AS (SELECT * FROM ranked WHERE rn=1)
SELECT 'PROCEDURES',p.procedure_id,'RI_VIOLATION_ADMISSION','admission_id '||p.admission_id||' not found'
FROM deduped p LEFT JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON p.admission_id=a.admission_id WHERE a.admission_id IS NULL;

-- ================================================================
-- POPULATE VALIDATED – BILLING (dedup + RI + value + temporal)
-- ================================================================
INSERT INTO HOSPITAL_DB.VALIDATED.BILLING_VALIDATED
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn
    FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL
), deduped AS (SELECT * FROM ranked WHERE rn=1),
ri_ok AS (SELECT b.* FROM deduped b INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id=a.admission_id),
value_ok AS (SELECT * FROM ri_ok WHERE total_amount>=0 AND insurance_amount>=0 AND out_of_pocket_amount>=0),
temporal_ok AS (
    SELECT b.* FROM value_ok b
    INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id=a.admission_id
    WHERE b.billing_time >= a.admission_time
)
SELECT bill_id,admission_id,patient_id,total_amount,insurance_amount,out_of_pocket_amount,billing_time,payment_mode,is_flagged,CURRENT_TIMESTAMP()
FROM temporal_ok;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL)
SELECT 'BILLING',bill_id,'DUPLICATE_RECORD','Dup bill_id' FROM ranked WHERE rn>1;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL), deduped AS (SELECT * FROM ranked WHERE rn=1)
SELECT 'BILLING',bill_id,'NEGATIVE_AMOUNT','total_amount='||total_amount
FROM deduped WHERE total_amount<0 OR insurance_amount<0 OR out_of_pocket_amount<0;

INSERT INTO HOSPITAL_DB.VALIDATED.ERROR_LOG (domain,record_key,error_type,error_detail)
WITH ranked AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL), deduped AS (SELECT * FROM ranked WHERE rn=1)
SELECT 'BILLING',b.bill_id,'RI_VIOLATION_ADMISSION','admission_id '||b.admission_id||' not found'
FROM deduped b LEFT JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id=a.admission_id WHERE a.admission_id IS NULL;

-- ================================================================
-- ANOMALY DETECTION
-- ================================================================
-- Bed Conflicts
INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (anomaly_type,domain,record_key,detail)
SELECT DISTINCT 'BED_CONFLICT','ADMISSIONS',a1.admission_id||' vs '||a2.admission_id,
    'Bed '||a1.bed_no||' Ward '||a1.ward||': '||a1.admission_id||' overlaps '||a2.admission_id
FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a1
JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a2
  ON a1.bed_no=a2.bed_no AND a1.ward=a2.ward AND a1.admission_id < a2.admission_id
  AND a1.admission_time < COALESCE(a2.discharge_time,CURRENT_TIMESTAMP())
  AND a2.admission_time < COALESCE(a1.discharge_time,CURRENT_TIMESTAMP());

-- Surgeon Clashes
INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (anomaly_type,domain,record_key,detail)
SELECT DISTINCT 'PROCEDURE_CLASH','PROCEDURES',p1.procedure_id||' vs '||p2.procedure_id,
    'Surgeon '||p1.surgeon_id||': '||p1.procedure_id||'('||p1.start_time||'-'||p1.end_time||') overlaps '||p2.procedure_id
FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED p1
JOIN HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED p2
  ON p1.surgeon_id=p2.surgeon_id AND p1.procedure_id!=p2.procedure_id
  AND p1.start_time < p2.end_time AND p2.start_time < p1.end_time
WHERE p1.start_time IS NOT NULL AND p1.end_time IS NOT NULL AND p2.start_time IS NOT NULL AND p2.end_time IS NOT NULL;

-- Multiple Active Admissions
INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (anomaly_type,domain,record_key,detail)
SELECT 'MULTIPLE_ACTIVE_ADMISSIONS','ADMISSIONS',patient_id,
    'Patient '||patient_id||' has '||COUNT(*)||' active admissions'
FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED WHERE status='Active' GROUP BY patient_id HAVING COUNT(*)>1;

-- High Billing
INSERT INTO HOSPITAL_DB.VALIDATED.ANOMALY_TABLE (anomaly_type,domain,record_key,detail)
WITH dept_avg AS (
    SELECT a.department, AVG(b.total_amount) AS avg_amt
    FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED b
    JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id=a.admission_id
    GROUP BY a.department
)
SELECT 'HIGH_BILLING','BILLING',b.bill_id,
    'bill='||b.bill_id||' amount='||b.total_amount||' vs dept_avg='||ROUND(da.avg_amt,2)||' dept='||a.department
FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED b
JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id=a.admission_id
JOIN dept_avg da ON a.department=da.department
WHERE b.total_amount > 3*da.avg_amt;

-- ================================================================
-- CURATED LAYER – STAR SCHEMA
-- ================================================================
USE SCHEMA CURATED;

CREATE OR REPLACE SEQUENCE HOSPITAL_DB.CURATED.sk_seq START=1 INCREMENT=1;

CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.DIM_PATIENTS (
    patient_sk NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    patient_id VARCHAR(20), name VARCHAR(100), dob DATE, gender VARCHAR(10),
    email VARCHAR(100), phone VARCHAR(20), address VARCHAR(200),
    city VARCHAR(50), state VARCHAR(50), insurance_id VARCHAR(30),
    registration_date DATE,
    eff_start_date TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    eff_end_date   TIMESTAMP_NTZ DEFAULT '9999-12-31'::TIMESTAMP_NTZ,
    is_current BOOLEAN DEFAULT TRUE
);
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.DIM_DOCTORS (
    doctor_sk NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    doctor_id VARCHAR(20), name VARCHAR(100), specialization VARCHAR(100),
    join_date DATE, phone VARCHAR(20), email VARCHAR(100),
    qualification VARCHAR(100), department VARCHAR(100), status VARCHAR(20),
    eff_start_date TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    eff_end_date   TIMESTAMP_NTZ DEFAULT '9999-12-31'::TIMESTAMP_NTZ,
    is_current BOOLEAN DEFAULT TRUE
);
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.FACT_ADMISSIONS (
    admission_sk   NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    admission_id   VARCHAR(20), patient_sk NUMBER, doctor_sk NUMBER,
    admission_time TIMESTAMP_NTZ, discharge_time TIMESTAMP_NTZ,
    department VARCHAR(100), ward VARCHAR(50), bed_no VARCHAR(20),
    admission_type VARCHAR(30), status VARCHAR(20),
    los_hours FLOAT
);
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.FACT_PROCEDURES (
    procedure_sk   NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    procedure_id   VARCHAR(20), admission_id VARCHAR(20),
    patient_sk NUMBER, surgeon_sk NUMBER, procedure_name VARCHAR(200),
    scheduled_time TIMESTAMP_NTZ, start_time TIMESTAMP_NTZ, end_time TIMESTAMP_NTZ,
    operating_room VARCHAR(20), anaesthesia_type VARCHAR(30), status VARCHAR(20),
    duration_mins FLOAT, start_delay_mins FLOAT
);
CREATE OR REPLACE TABLE HOSPITAL_DB.CURATED.FACT_BILLING (
    billing_sk NUMBER DEFAULT HOSPITAL_DB.CURATED.sk_seq.NEXTVAL PRIMARY KEY,
    bill_id VARCHAR(20), admission_id VARCHAR(20), patient_sk NUMBER,
    total_amount FLOAT, insurance_amount FLOAT, out_of_pocket_amount FLOAT,
    billing_time TIMESTAMP_NTZ, payment_mode VARCHAR(30), is_flagged VARCHAR(5)
);

-- Load Dimensions
INSERT INTO HOSPITAL_DB.CURATED.DIM_PATIENTS
    (patient_id,name,dob,gender,email,phone,address,city,state,insurance_id,registration_date)
SELECT patient_id,name,dob,gender,email,phone,address,city,state,insurance_id,registration_date
FROM HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED;

INSERT INTO HOSPITAL_DB.CURATED.DIM_DOCTORS
    (doctor_id,name,specialization,join_date,phone,email,qualification,department,status)
SELECT doctor_id,name,specialization,join_date,phone,email,qualification,department,status
FROM HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED;

-- Load Facts
INSERT INTO HOSPITAL_DB.CURATED.FACT_ADMISSIONS
    (admission_id,patient_sk,doctor_sk,admission_time,discharge_time,department,ward,bed_no,admission_type,status,los_hours)
SELECT a.admission_id, p.patient_sk, d.doctor_sk, a.admission_time, a.discharge_time,
       a.department, a.ward, a.bed_no, a.admission_type, a.status,
       DATEDIFF('hour',a.admission_time,COALESCE(a.discharge_time,CURRENT_TIMESTAMP()))
FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a
LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p ON a.patient_id=p.patient_id AND p.is_current=TRUE
LEFT JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS  d ON a.attending_doctor_id=d.doctor_id AND d.is_current=TRUE;

INSERT INTO HOSPITAL_DB.CURATED.FACT_PROCEDURES
    (procedure_id,admission_id,patient_sk,surgeon_sk,procedure_name,scheduled_time,start_time,end_time,operating_room,anaesthesia_type,status,duration_mins,start_delay_mins)
SELECT pr.procedure_id,pr.admission_id,p.patient_sk,d.doctor_sk,pr.procedure_name,
       pr.scheduled_time,pr.start_time,pr.end_time,pr.operating_room,pr.anaesthesia_type,pr.status,
       DATEDIFF('minute',pr.start_time,pr.end_time),
       DATEDIFF('minute',pr.scheduled_time,pr.start_time)
FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED pr
LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p ON pr.patient_id=p.patient_id AND p.is_current=TRUE
LEFT JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS  d ON pr.surgeon_id=d.doctor_id AND d.is_current=TRUE;

INSERT INTO HOSPITAL_DB.CURATED.FACT_BILLING
    (bill_id,admission_id,patient_sk,total_amount,insurance_amount,out_of_pocket_amount,billing_time,payment_mode,is_flagged)
SELECT b.bill_id,b.admission_id,p.patient_sk,b.total_amount,b.insurance_amount,b.out_of_pocket_amount,b.billing_time,b.payment_mode,b.is_flagged
FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED b
LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p ON b.patient_id=p.patient_id AND p.is_current=TRUE;

-- ================================================================
-- VERIFICATION COUNTS
-- ================================================================
SELECT 'RAW – PATIENTS'        AS layer_table, COUNT(*) AS rows FROM HOSPITAL_DB.RAW.PATIENTS_RAW
UNION ALL SELECT 'RAW – DOCTORS',        COUNT(*) FROM HOSPITAL_DB.RAW.DOCTORS_RAW
UNION ALL SELECT 'RAW – ADMISSIONS',     COUNT(*) FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW
UNION ALL SELECT 'RAW – PROCEDURES',     COUNT(*) FROM HOSPITAL_DB.RAW.PROCEDURES_RAW
UNION ALL SELECT 'RAW – BILLING',        COUNT(*) FROM HOSPITAL_DB.RAW.BILLING_RAW
UNION ALL SELECT 'VALIDATED – PATIENTS', COUNT(*) FROM HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED
UNION ALL SELECT 'VALIDATED – DOCTORS',  COUNT(*) FROM HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED
UNION ALL SELECT 'VALIDATED – ADMISSIONS',COUNT(*) FROM HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED
UNION ALL SELECT 'VALIDATED – PROCEDURES',COUNT(*) FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED
UNION ALL SELECT 'VALIDATED – BILLING',  COUNT(*) FROM HOSPITAL_DB.VALIDATED.BILLING_VALIDATED
UNION ALL SELECT 'ERROR_LOG',            COUNT(*) FROM HOSPITAL_DB.VALIDATED.ERROR_LOG
UNION ALL SELECT 'ANOMALY_TABLE',        COUNT(*) FROM HOSPITAL_DB.VALIDATED.ANOMALY_TABLE
UNION ALL SELECT 'CURATED – DIM_PATIENTS',COUNT(*) FROM HOSPITAL_DB.CURATED.DIM_PATIENTS
UNION ALL SELECT 'CURATED – DIM_DOCTORS', COUNT(*) FROM HOSPITAL_DB.CURATED.DIM_DOCTORS
UNION ALL SELECT 'CURATED – FACT_ADMISSIONS',COUNT(*) FROM HOSPITAL_DB.CURATED.FACT_ADMISSIONS
UNION ALL SELECT 'CURATED – FACT_PROCEDURES',COUNT(*) FROM HOSPITAL_DB.CURATED.FACT_PROCEDURES
UNION ALL SELECT 'CURATED – FACT_BILLING',  COUNT(*) FROM HOSPITAL_DB.CURATED.FACT_BILLING;
