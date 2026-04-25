-- =============================================================
-- STEP 8: INCREMENTAL LOAD – MERGE UPSERT (with SCD Type 2)
-- =============================================================
USE ROLE DE_ROLE;
USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA VALIDATED;

-- =============================================================
-- 8A: MERGE – VALIDATED layer (Patients)
-- =============================================================
MERGE INTO HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED tgt
USING (
    WITH ranked AS (
        SELECT *,
            ROW_NUMBER() OVER (
                PARTITION BY patient_id ORDER BY _loaded_at DESC
            ) AS rn
        FROM HOSPITAL_DB.RAW.PATIENTS_RAW
        WHERE patient_id IS NOT NULL
    )
    SELECT * FROM ranked WHERE rn = 1
) src
ON tgt.patient_id = src.patient_id
WHEN MATCHED AND (
    COALESCE(tgt.name, '') <> COALESCE(src.name, '') OR
    COALESCE(tgt.email,'') <> COALESCE(src.email,'') OR
    COALESCE(tgt.phone,'') <> COALESCE(src.phone,'') OR
    COALESCE(tgt.address,'') <> COALESCE(src.address,'') OR
    COALESCE(tgt.insurance_id,'') <> COALESCE(src.insurance_id,'')
) THEN UPDATE SET
    name              = src.name,
    email             = src.email,
    phone             = src.phone,
    address           = src.address,
    city              = src.city,
    state             = src.state,
    insurance_id      = src.insurance_id,
    _validated_at     = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    patient_id, name, dob, gender, email, phone,
    address, city, state, insurance_id, registration_date, _validated_at
) VALUES (
    src.patient_id, src.name, src.dob, src.gender, src.email, src.phone,
    src.address, src.city, src.state, src.insurance_id, src.registration_date, CURRENT_TIMESTAMP()
);

-- =============================================================
-- 8B: MERGE – VALIDATED layer (Doctors)
-- =============================================================
MERGE INTO HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED tgt
USING (
    WITH ranked AS (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY doctor_id ORDER BY _loaded_at DESC) AS rn
        FROM HOSPITAL_DB.RAW.DOCTORS_RAW WHERE doctor_id IS NOT NULL
    )
    SELECT * FROM ranked WHERE rn = 1
) src
ON tgt.doctor_id = src.doctor_id
WHEN MATCHED AND (
    COALESCE(tgt.phone,'') <> COALESCE(src.phone,'') OR
    COALESCE(tgt.email,'') <> COALESCE(src.email,'') OR
    COALESCE(tgt.status,'') <> COALESCE(src.status,'') OR
    COALESCE(tgt.department,'') <> COALESCE(src.department,'')
) THEN UPDATE SET
    phone         = src.phone,
    email         = src.email,
    status        = src.status,
    department    = src.department,
    _validated_at = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    doctor_id, name, specialization, join_date, phone, email,
    qualification, department, status, _validated_at
) VALUES (
    src.doctor_id, src.name, src.specialization, src.join_date, src.phone, src.email,
    src.qualification, src.department, src.status, CURRENT_TIMESTAMP()
);

-- =============================================================
-- 8C: MERGE – VALIDATED layer (Admissions)
-- =============================================================
MERGE INTO HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED tgt
USING (
    WITH ranked AS (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY admission_id ORDER BY _loaded_at DESC) AS rn
        FROM HOSPITAL_DB.RAW.ADMISSIONS_RAW WHERE admission_id IS NOT NULL
    ), deduped AS (SELECT * FROM ranked WHERE rn = 1)
    SELECT d.* FROM deduped d
    INNER JOIN HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED  p ON d.patient_id = p.patient_id
    INNER JOIN HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED   dr ON d.attending_doctor_id = dr.doctor_id
    WHERE (d.discharge_time IS NULL OR d.discharge_time >= d.admission_time)
      AND TRY_TO_NUMBER(d.bed_no) IS NOT NULL AND TRY_TO_NUMBER(d.bed_no) > 0
) src
ON tgt.admission_id = src.admission_id
WHEN MATCHED AND (
    COALESCE(tgt.status,'') <> COALESCE(src.status,'') OR
    tgt.discharge_time IS DISTINCT FROM src.discharge_time
) THEN UPDATE SET
    discharge_time  = src.discharge_time,
    status          = src.status,
    _validated_at   = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    admission_id, patient_id, admission_time, discharge_time,
    department, ward, bed_no, attending_doctor_id, admission_type, status, _validated_at
) VALUES (
    src.admission_id, src.patient_id, src.admission_time, src.discharge_time,
    src.department, src.ward, src.bed_no, src.attending_doctor_id, src.admission_type, src.status, CURRENT_TIMESTAMP()
);

-- =============================================================
-- 8D: MERGE – VALIDATED layer (Procedures)
-- =============================================================
MERGE INTO HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED tgt
USING (
    WITH ranked AS (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY procedure_id ORDER BY _loaded_at DESC) AS rn
        FROM HOSPITAL_DB.RAW.PROCEDURES_RAW WHERE procedure_id IS NOT NULL
    ), deduped AS (SELECT * FROM ranked WHERE rn = 1)
    SELECT d.* FROM deduped d
    INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON d.admission_id = a.admission_id
    WHERE (d.start_time IS NULL OR d.start_time >= d.scheduled_time)
      AND (d.end_time IS NULL OR d.start_time IS NULL OR d.end_time >= d.start_time)
) src
ON tgt.procedure_id = src.procedure_id
WHEN MATCHED AND (
    COALESCE(tgt.status,'') <> COALESCE(src.status,'') OR
    tgt.start_time IS DISTINCT FROM src.start_time OR
    tgt.end_time   IS DISTINCT FROM src.end_time
) THEN UPDATE SET
    start_time    = src.start_time,
    end_time      = src.end_time,
    status        = src.status,
    _validated_at = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    procedure_id, admission_id, patient_id, procedure_name, surgeon_id,
    scheduled_time, start_time, end_time, operating_room, anaesthesia_type, status, _validated_at
) VALUES (
    src.procedure_id, src.admission_id, src.patient_id, src.procedure_name, src.surgeon_id,
    src.scheduled_time, src.start_time, src.end_time, src.operating_room, src.anaesthesia_type, src.status, CURRENT_TIMESTAMP()
);

-- =============================================================
-- 8E: MERGE – VALIDATED layer (Billing)
-- =============================================================
MERGE INTO HOSPITAL_DB.VALIDATED.BILLING_VALIDATED tgt
USING (
    WITH ranked AS (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY bill_id ORDER BY _loaded_at DESC) AS rn
        FROM HOSPITAL_DB.RAW.BILLING_RAW WHERE bill_id IS NOT NULL
    ), deduped AS (SELECT * FROM ranked WHERE rn = 1)
    SELECT b.* FROM deduped b
    INNER JOIN HOSPITAL_DB.VALIDATED.ADMISSIONS_VALIDATED a ON b.admission_id = a.admission_id
    WHERE b.total_amount >= 0 AND b.insurance_amount >= 0 AND b.out_of_pocket_amount >= 0
      AND b.billing_time >= a.admission_time
) src
ON tgt.bill_id = src.bill_id
WHEN MATCHED AND (
    tgt.total_amount IS DISTINCT FROM src.total_amount OR
    COALESCE(tgt.is_flagged,'') <> COALESCE(src.is_flagged,'')
) THEN UPDATE SET
    total_amount         = src.total_amount,
    insurance_amount     = src.insurance_amount,
    out_of_pocket_amount = src.out_of_pocket_amount,
    is_flagged           = src.is_flagged,
    _validated_at        = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    bill_id, admission_id, patient_id, total_amount, insurance_amount,
    out_of_pocket_amount, billing_time, payment_mode, is_flagged, _validated_at
) VALUES (
    src.bill_id, src.admission_id, src.patient_id, src.total_amount, src.insurance_amount,
    src.out_of_pocket_amount, src.billing_time, src.payment_mode, src.is_flagged, CURRENT_TIMESTAMP()
);

-- =============================================================
-- 8F: SCD TYPE 2 MERGE – DIM_PATIENTS
-- =============================================================
USE SCHEMA CURATED;

-- Step 1: Expire current rows where attributes changed
UPDATE HOSPITAL_DB.CURATED.DIM_PATIENTS tgt
SET eff_end_date = CURRENT_TIMESTAMP(),
    is_current   = FALSE
FROM HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED src
WHERE tgt.patient_id = src.patient_id
  AND tgt.is_current = TRUE
  AND (
    COALESCE(tgt.email,'')      <> COALESCE(src.email,'') OR
    COALESCE(tgt.phone,'')      <> COALESCE(src.phone,'') OR
    COALESCE(tgt.address,'')    <> COALESCE(src.address,'') OR
    COALESCE(tgt.insurance_id,'') <> COALESCE(src.insurance_id,'')
  );

-- Step 2: Insert new current rows for changed + new patients
INSERT INTO HOSPITAL_DB.CURATED.DIM_PATIENTS (
    patient_id, name, dob, gender, email, phone,
    address, city, state, insurance_id, registration_date,
    eff_start_date, eff_end_date, is_current
)
SELECT
    src.patient_id, src.name, src.dob, src.gender, src.email, src.phone,
    src.address, src.city, src.state, src.insurance_id, src.registration_date,
    CURRENT_TIMESTAMP(), '9999-12-31 00:00:00'::TIMESTAMP_NTZ, TRUE
FROM HOSPITAL_DB.VALIDATED.PATIENTS_VALIDATED src
LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS tgt
    ON src.patient_id = tgt.patient_id AND tgt.is_current = TRUE
WHERE tgt.patient_id IS NULL;  -- no current row means new or just expired

-- =============================================================
-- 8G: SCD TYPE 2 MERGE – DIM_DOCTORS
-- =============================================================

-- Step 1: Expire current rows where attributes changed
UPDATE HOSPITAL_DB.CURATED.DIM_DOCTORS tgt
SET eff_end_date = CURRENT_TIMESTAMP(),
    is_current   = FALSE
FROM HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED src
WHERE tgt.doctor_id = src.doctor_id
  AND tgt.is_current = TRUE
  AND (
    COALESCE(tgt.phone,'')      <> COALESCE(src.phone,'') OR
    COALESCE(tgt.email,'')      <> COALESCE(src.email,'') OR
    COALESCE(tgt.status,'')     <> COALESCE(src.status,'') OR
    COALESCE(tgt.department,'') <> COALESCE(src.department,'')
  );

-- Step 2: Insert new current rows
INSERT INTO HOSPITAL_DB.CURATED.DIM_DOCTORS (
    doctor_id, name, specialization, join_date, phone, email,
    qualification, department, status,
    eff_start_date, eff_end_date, is_current
)
SELECT
    src.doctor_id, src.name, src.specialization, src.join_date, src.phone, src.email,
    src.qualification, src.department, src.status,
    CURRENT_TIMESTAMP(), '9999-12-31 00:00:00'::TIMESTAMP_NTZ, TRUE
FROM HOSPITAL_DB.VALIDATED.DOCTORS_VALIDATED src
LEFT JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS tgt
    ON src.doctor_id = tgt.doctor_id AND tgt.is_current = TRUE
WHERE tgt.doctor_id IS NULL;

-- =============================================================
-- 8H: UPSERT FACTS (idempotent – MERGE on natural key)
-- =============================================================

-- FACT_ADMISSIONS
MERGE INTO HOSPITAL_DB.CURATED.FACT_ADMISSIONS tgt
USING (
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
    LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p ON a.patient_id = p.patient_id AND p.is_current = TRUE
    LEFT JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS  d ON a.attending_doctor_id = d.doctor_id AND d.is_current = TRUE
) src
ON tgt.admission_id = src.admission_id
WHEN MATCHED AND (
    tgt.status IS DISTINCT FROM src.status OR
    tgt.discharge_time IS DISTINCT FROM src.discharge_time
) THEN UPDATE SET
    discharge_time = src.discharge_time,
    status         = src.status,
    doctor_sk      = src.doctor_sk,
    patient_sk     = src.patient_sk
WHEN NOT MATCHED THEN INSERT (
    admission_id, patient_sk, doctor_sk, admission_time, discharge_time,
    department, ward, bed_no, admission_type, status
) VALUES (
    src.admission_id, src.patient_sk, src.doctor_sk, src.admission_time, src.discharge_time,
    src.department, src.ward, src.bed_no, src.admission_type, src.status
);

-- FACT_PROCEDURES
MERGE INTO HOSPITAL_DB.CURATED.FACT_PROCEDURES tgt
USING (
    SELECT
        pr.procedure_id,
        pr.admission_id,
        p.patient_sk,
        d.doctor_sk  AS surgeon_sk,
        pr.procedure_name,
        pr.scheduled_time,
        pr.start_time,
        pr.end_time,
        pr.operating_room,
        pr.anaesthesia_type,
        pr.status
    FROM HOSPITAL_DB.VALIDATED.PROCEDURES_VALIDATED pr
    LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p ON pr.patient_id = pr.patient_id AND p.is_current = TRUE
    LEFT JOIN HOSPITAL_DB.CURATED.DIM_DOCTORS  d ON pr.surgeon_id = d.doctor_id AND d.is_current = TRUE
) src
ON tgt.procedure_id = src.procedure_id
WHEN MATCHED AND (
    tgt.status IS DISTINCT FROM src.status OR
    tgt.start_time IS DISTINCT FROM src.start_time OR
    tgt.end_time   IS DISTINCT FROM src.end_time
) THEN UPDATE SET
    start_time = src.start_time,
    end_time   = src.end_time,
    status     = src.status
WHEN NOT MATCHED THEN INSERT (
    procedure_id, admission_id, patient_sk, surgeon_sk,
    procedure_name, scheduled_time, start_time, end_time,
    operating_room, anaesthesia_type, status
) VALUES (
    src.procedure_id, src.admission_id, src.patient_sk, src.surgeon_sk,
    src.procedure_name, src.scheduled_time, src.start_time, src.end_time,
    src.operating_room, src.anaesthesia_type, src.status
);

-- FACT_BILLING
MERGE INTO HOSPITAL_DB.CURATED.FACT_BILLING tgt
USING (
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
    LEFT JOIN HOSPITAL_DB.CURATED.DIM_PATIENTS p ON b.patient_id = p.patient_id AND p.is_current = TRUE
) src
ON tgt.bill_id = src.bill_id
WHEN MATCHED AND (
    tgt.total_amount IS DISTINCT FROM src.total_amount OR
    COALESCE(tgt.is_flagged,'') <> COALESCE(src.is_flagged,'')
) THEN UPDATE SET
    total_amount         = src.total_amount,
    insurance_amount     = src.insurance_amount,
    out_of_pocket_amount = src.out_of_pocket_amount,
    is_flagged           = src.is_flagged
WHEN NOT MATCHED THEN INSERT (
    bill_id, admission_id, patient_sk, total_amount, insurance_amount,
    out_of_pocket_amount, billing_time, payment_mode, is_flagged
) VALUES (
    src.bill_id, src.admission_id, src.patient_sk, src.total_amount, src.insurance_amount,
    src.out_of_pocket_amount, src.billing_time, src.payment_mode, src.is_flagged
);
