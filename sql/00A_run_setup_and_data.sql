-- ================================================================
-- HOSPITAL_DB: COMPLETE RUN SCRIPT (No file staging - Direct INSERT)
-- Execute in Snowsight as ACCOUNTADMIN
-- ================================================================

USE ROLE ACCOUNTADMIN;

-- 1. DATABASE & SCHEMAS
CREATE DATABASE IF NOT EXISTS HOSPITAL_DB;
CREATE SCHEMA IF NOT EXISTS HOSPITAL_DB.RAW;
CREATE SCHEMA IF NOT EXISTS HOSPITAL_DB.VALIDATED;
CREATE SCHEMA IF NOT EXISTS HOSPITAL_DB.CURATED;

-- 2. WAREHOUSE
CREATE WAREHOUSE IF NOT EXISTS HOSP_WH
  WAREHOUSE_SIZE='X-SMALL' AUTO_SUSPEND=120 AUTO_RESUME=TRUE;

-- 3. ROLES
CREATE ROLE IF NOT EXISTS ADMIN_ROLE;
CREATE ROLE IF NOT EXISTS DE_ROLE;
CREATE ROLE IF NOT EXISTS ANALYST_ROLE;
GRANT ROLE DE_ROLE TO ROLE ADMIN_ROLE;
GRANT ROLE ANALYST_ROLE TO ROLE ADMIN_ROLE;
GRANT ROLE ADMIN_ROLE TO ROLE SYSADMIN;
GRANT USAGE ON WAREHOUSE HOSP_WH TO ROLE DE_ROLE;
GRANT USAGE ON WAREHOUSE HOSP_WH TO ROLE ANALYST_ROLE;
GRANT USAGE ON DATABASE HOSPITAL_DB TO ROLE DE_ROLE;
GRANT USAGE ON DATABASE HOSPITAL_DB TO ROLE ANALYST_ROLE;
GRANT ALL ON SCHEMA HOSPITAL_DB.RAW       TO ROLE DE_ROLE;
GRANT ALL ON SCHEMA HOSPITAL_DB.VALIDATED TO ROLE DE_ROLE;
GRANT ALL ON SCHEMA HOSPITAL_DB.CURATED   TO ROLE DE_ROLE;
GRANT USAGE ON SCHEMA HOSPITAL_DB.CURATED   TO ROLE ANALYST_ROLE;
GRANT USAGE ON SCHEMA HOSPITAL_DB.VALIDATED TO ROLE ANALYST_ROLE;

USE WAREHOUSE HOSP_WH;
USE DATABASE HOSPITAL_DB;
USE SCHEMA RAW;

-- ================================================================
-- RAW TABLES
-- ================================================================
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.PATIENTS_RAW (
    patient_id VARCHAR(20), name VARCHAR(100), dob DATE, gender VARCHAR(10),
    email VARCHAR(100), phone VARCHAR(20), address VARCHAR(200),
    city VARCHAR(50), state VARCHAR(50), insurance_id VARCHAR(30),
    registration_date DATE, _loaded_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.DOCTORS_RAW (
    doctor_id VARCHAR(20), name VARCHAR(100), specialization VARCHAR(100),
    join_date DATE, phone VARCHAR(20), email VARCHAR(100),
    qualification VARCHAR(100), department VARCHAR(100), status VARCHAR(20),
    _loaded_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.ADMISSIONS_RAW (
    admission_id VARCHAR(20), patient_id VARCHAR(20),
    admission_time TIMESTAMP_NTZ, discharge_time TIMESTAMP_NTZ,
    department VARCHAR(100), ward VARCHAR(50), bed_no VARCHAR(20),
    attending_doctor_id VARCHAR(20), admission_type VARCHAR(30),
    status VARCHAR(20), _loaded_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.PROCEDURES_RAW (
    procedure_id VARCHAR(20), admission_id VARCHAR(20), patient_id VARCHAR(20),
    procedure_name VARCHAR(200), surgeon_id VARCHAR(20),
    scheduled_time TIMESTAMP_NTZ, start_time TIMESTAMP_NTZ, end_time TIMESTAMP_NTZ,
    operating_room VARCHAR(20), anaesthesia_type VARCHAR(30), status VARCHAR(20),
    _loaded_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
CREATE OR REPLACE TABLE HOSPITAL_DB.RAW.BILLING_RAW (
    bill_id VARCHAR(20), admission_id VARCHAR(20), patient_id VARCHAR(20),
    total_amount FLOAT, insurance_amount FLOAT, out_of_pocket_amount FLOAT,
    billing_time TIMESTAMP_NTZ, payment_mode VARCHAR(30), is_flagged VARCHAR(5),
    _loaded_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ================================================================
-- INSERT SAMPLE DATA INTO RAW TABLES
-- ================================================================

-- PATIENTS (25 rows: 2 duplicates, 2 nulls)
INSERT INTO HOSPITAL_DB.RAW.PATIENTS_RAW (patient_id,name,dob,gender,email,phone,address,city,state,insurance_id,registration_date) VALUES
('P001','Alice Johnson','1985-04-12','F','alice.johnson@email.com','555-1001','123 Maple St','Springfield','IL','INS-10001','2020-01-15'),
('P002','Bob Smith','1970-09-23','M','bob.smith@email.com','555-1002','456 Oak Ave','Chicago','IL','INS-10002','2020-02-10'),
('P003','Carol White','1992-07-05','F','carol.white@email.com','555-1003','789 Pine Rd','Peoria','IL','INS-10003','2020-03-01'),
('P004','David Brown','1965-11-30','M','david.brown@email.com','555-1004','321 Elm St','Rockford','IL','INS-10004','2020-04-20'),
('P005','Eva Green','1988-02-14','F',NULL,'555-1005','654 Birch Ln','Aurora','IL',NULL,'2020-05-05'),
('P006','Frank Black','1975-08-19','M','frank.black@email.com','555-1006','987 Cedar Blvd','Joliet','IL','INS-10006','2020-06-18'),
('P007','Grace Harris','2000-01-01','F','grace.harris@email.com',NULL,'112 Walnut Dr','Naperville','IL','INS-10007','2020-07-22'),
('P008','Henry Wilson','1953-12-25','M','henry.wilson@email.com','555-1008','345 Spruce Ct','Elgin','IL','INS-10008','2020-08-30'),
('P009','Iris Davis','1995-06-10','F','iris.davis@email.com','555-1009','678 Ash Way','Waukegan','IL','INS-10009','2020-09-14'),
('P010','Jack Miller','1980-03-18','M','jack.miller@email.com','555-1010','901 Hickory Pl','Champaign','IL','INS-10010','2020-10-07'),
('P011','Karen Moore','1990-05-27','F','karen.moore@email.com','555-1011','234 Poplar Ave','Decatur','IL','INS-10011','2020-11-11'),
('P012','Liam Taylor','2001-09-03','M',NULL,'555-1012','567 Willow Ct','Bloomington','IL','INS-10012','2020-12-25'),
('P013','Mona Anderson','1978-12-08','F','mona.anderson@email.com','555-1013','890 Hackberry Rd','Springfield','IL','INS-10013','2021-01-03'),
('P014','Nathan Thomas','1968-04-21','M','nathan.thomas@email.com','555-1014','123 Sycamore St','Rockford','IL',NULL,'2021-02-17'),
('P015','Olivia Jackson','1983-07-15','F','olivia.jackson@email.com','555-1015','456 Magnolia Dr','Chicago','IL','INS-10015','2021-03-28'),
('P016','Paul Martin','1959-10-30','M','paul.martin@email.com','555-1016','789 Redwood Ave','Peoria','IL','INS-10016','2021-04-09'),
('P017','Quinn Lee','1997-02-22','F','quinn.lee@email.com','555-1017','321 Cypress Ln','Aurora','IL','INS-10017','2021-05-14'),
('P018','Rachel Garcia','1986-08-07','F','rachel.garcia@email.com',NULL,'654 Juniper Blvd','Joliet','IL','INS-10018','2021-06-20'),
('P019','Steve Martinez','1972-11-11','M','steve.martinez@email.com','555-1019','987 Palm Ct','Naperville','IL','INS-10019','2021-07-01'),
('P020','Tina Robinson','1994-01-29','F','tina.robinson@email.com','555-1020','112 Olive Way','Elgin','IL',NULL,'2021-08-15'),
-- Duplicates (DQ test)
('P001','Alice Johnson','1985-04-12','F','alice.johnson@email.com','555-1001','123 Maple St','Springfield','IL','INS-10001','2020-01-15'),
('P002','Bob Smith','1970-09-23','M','bob.smith@email.com','555-1002','456 Oak Ave','Chicago','IL','INS-10002','2020-02-10'),
-- New incremental
('P021','Uma Clark','2003-06-16','F','uma.clark@email.com','555-1021','345 Fir Pl','Waukegan','IL','INS-10021','2021-09-23'),
('P022','Victor Rodriguez','1949-09-05','M','victor.rodriguez@email.com','555-1022','678 Spruce Ave','Champaign','IL','INS-10022','2021-10-30'),
('P023','Wendy Lewis','1991-03-12','F',NULL,'555-1023','901 Cedar St','Decatur','IL','INS-10023','2021-11-08');

-- DOCTORS (15 rows: 2 duplicates)
INSERT INTO HOSPITAL_DB.RAW.DOCTORS_RAW (doctor_id,name,specialization,join_date,phone,email,qualification,department,status) VALUES
('D001','Dr. Amelia Hart','Cardiology','2010-06-01','555-2001','amelia.hart@hospital.com','MD PhD','Cardiology','Active'),
('D002','Dr. Benjamin Fox','Orthopedics','2012-03-15','555-2002','benjamin.fox@hospital.com','MS Ortho','Orthopedics','Active'),
('D003','Dr. Clara Simmons','Neurology','2008-11-20','555-2003','clara.simmons@hospital.com','DM Neuro','Neurology','Active'),
('D004','Dr. Daniel Price','General Surgery','2015-07-01',NULL,'daniel.price@hospital.com','MS Surgery','Surgery','Active'),
('D005','Dr. Elena Grant','Pediatrics','2017-02-14','555-2005','elena.grant@hospital.com','MD DCH','Pediatrics','Active'),
('D006','Dr. Felix Stone','Oncology','2011-09-28','555-2006','felix.stone@hospital.com','MD DM','Oncology','Active'),
('D007','Dr. Gina Roman','Gynecology','2013-05-10','555-2007',NULL,'MS OBG','Gynecology','Active'),
('D008','Dr. Harry Wade','Radiology','2009-12-01','555-2008','harry.wade@hospital.com','MD Radio','Radiology','Inactive'),
('D009','Dr. Isla Cross','Anesthesiology','2014-04-22','555-2009','isla.cross@hospital.com','MD DA','Anesthesiology','Active'),
('D010','Dr. James Lane','Emergency Medicine','2016-08-05','555-2010','james.lane@hospital.com','MD','Emergency','Active'),
('D011','Dr. Karen May','Nephrology','2007-01-17','555-2011','karen.may@hospital.com','DM Nephro','Nephrology','Active'),
('D012','Dr. Leo Nash','Gastroenterology','2018-10-30','555-2012','leo.nash@hospital.com','DM Gastro','Gastroenterology','Active'),
-- Duplicates (DQ test)
('D001','Dr. Amelia Hart','Cardiology','2010-06-01','555-2001','amelia.hart@hospital.com','MD PhD','Cardiology','Active'),
('D002','Dr. Benjamin Fox','Orthopedics','2012-03-15','555-2002','benjamin.fox@hospital.com','MS Ortho','Orthopedics','Active'),
-- Incremental new
('D013','Dr. Mia Cole','Dermatology','2020-03-09',NULL,'mia.cole@hospital.com','MD DVD','Dermatology','Active');

-- ADMISSIONS (20 rows: 1 duplicate, 1 invalid discharge, 1 orphan patient, 2 active)
INSERT INTO HOSPITAL_DB.RAW.ADMISSIONS_RAW (admission_id,patient_id,admission_time,discharge_time,department,ward,bed_no,attending_doctor_id,admission_type,status) VALUES
('ADM001','P001','2024-01-10 08:00:00','2024-01-15 11:00:00','Cardiology','Ward-A','1','D001','Emergency','Discharged'),
('ADM002','P002','2024-01-11 09:30:00','2024-01-17 14:00:00','Orthopedics','Ward-B','2','D002','Elective','Discharged'),
('ADM003','P003','2024-01-12 10:15:00','2024-01-14 09:00:00','Neurology','Ward-C','3','D003','Emergency','Discharged'),
('ADM004','P004','2024-01-13 06:45:00','2024-01-20 16:30:00','Surgery','Ward-D','4','D004','Elective','Discharged'),
('ADM005','P005','2024-01-14 11:00:00',NULL,'Pediatrics','Ward-E','5','D005','Urgent','Active'),
('ADM006','P006','2024-01-15 13:30:00','2024-01-18 10:00:00','Oncology','Ward-F','6','D006','Elective','Discharged'),
-- Invalid: discharge < admission (DQ test)
('ADM007','P007','2024-01-16 08:00:00','2024-01-16 07:00:00','Gynecology','Ward-G','7','D007','Emergency','Discharged'),
('ADM008','P008','2024-01-17 14:45:00','2024-01-22 11:30:00','Cardiology','ICU','1','D001','Emergency','Discharged'),
('ADM009','P009','2024-01-18 07:20:00','2024-01-21 09:45:00','Neurology','Ward-C','8','D003','Elective','Discharged'),
('ADM010','P010','2024-01-19 09:00:00','2024-01-25 12:00:00','Nephrology','Ward-H','9','D011','Elective','Discharged'),
('ADM011','P011','2024-01-20 11:30:00','2024-01-23 08:30:00','Gastroenterology','Ward-I','10','D012','Urgent','Discharged'),
('ADM012','P012','2024-01-21 08:10:00','2024-01-26 15:00:00','Surgery','Ward-D','11','D004','Elective','Discharged'),
-- Duplicate (DQ test)
('ADM001','P001','2024-01-10 08:00:00','2024-01-15 11:00:00','Cardiology','Ward-A','1','D001','Emergency','Discharged'),
('ADM013','P013','2024-01-22 13:00:00',NULL,'Surgery','Ward-D','12','D004','Emergency','Active'),
-- Orphan patient (DQ test)
('ADM014','PXXX','2024-01-23 10:45:00','2024-01-28 10:00:00','Neurology','Ward-C','13','D003','Elective','Discharged'),
-- Bed conflict: same bed=1 Ward-A as ADM001 overlapping time
('ADM015','P015','2024-01-12 06:00:00','2024-01-14 10:00:00','Cardiology','Ward-A','1','D001','Urgent','Discharged'),
('ADM016','P016','2024-01-25 07:00:00','2024-01-29 09:30:00','Surgery','Ward-D','15','D004','Elective','Discharged'),
('ADM017','P017','2024-01-26 09:15:00','2024-01-31 12:45:00','Cardiology','Ward-A','3','D001','Urgent','Discharged'),
('ADM018','P018','2024-01-27 11:00:00','2024-02-01 14:00:00','Oncology','Ward-F','17','D006','Elective','Discharged'),
('ADM019','P019','2024-01-28 06:30:00','2024-02-02 09:00:00','Neurology','Ward-C','18','D003','Emergency','Discharged');

-- PROCEDURES (15 rows: 1 duplicate, 1 invalid end<start, 1 orphan admission)
INSERT INTO HOSPITAL_DB.RAW.PROCEDURES_RAW (procedure_id,admission_id,patient_id,procedure_name,surgeon_id,scheduled_time,start_time,end_time,operating_room,anaesthesia_type,status) VALUES
('PR001','ADM001','P001','Coronary Angiography','D001','2024-01-11 09:00:00','2024-01-11 09:10:00','2024-01-11 11:00:00','OT-1','Local','Completed'),
('PR002','ADM002','P002','Knee Replacement','D002','2024-01-12 08:00:00','2024-01-12 08:05:00','2024-01-12 12:00:00','OT-2','General','Completed'),
('PR003','ADM003','P003','MRI Brain','D003','2024-01-13 10:00:00','2024-01-13 10:15:00','2024-01-13 11:30:00','OT-3','None','Completed'),
('PR004','ADM004','P004','Appendectomy','D004','2024-01-14 07:00:00','2024-01-14 07:08:00','2024-01-14 09:00:00','OT-4','General','Completed'),
('PR005','ADM006','P006','Chemotherapy Session','D006','2024-01-16 10:00:00','2024-01-16 10:20:00','2024-01-16 14:00:00','OT-5','None','Completed'),
-- Invalid: start_time < scheduled (DQ test)
('PR006','ADM009','P009','EEG','D003','2024-01-19 09:00:00','2024-01-19 08:50:00','2024-01-19 10:00:00','OT-3','None','Completed'),
('PR007','ADM010','P010','Dialysis','D011','2024-01-20 08:00:00','2024-01-20 08:05:00','2024-01-20 12:00:00','OT-6','None','Completed'),
('PR008','ADM011','P011','Endoscopy','D012','2024-01-21 09:00:00','2024-01-21 09:10:00','2024-01-21 10:30:00','OT-7','General','Completed'),
('PR009','ADM012','P012','Hernia Repair','D004','2024-01-22 07:30:00','2024-01-22 07:35:00','2024-01-22 09:30:00','OT-4','General','Completed'),
-- Duplicate (DQ test)
('PR001','ADM001','P001','Coronary Angiography','D001','2024-01-11 09:00:00','2024-01-11 09:10:00','2024-01-11 11:00:00','OT-1','Local','Completed'),
-- Surgeon clash: D001 OT-1 PR001 is 09:10-11:00, this one overlaps:
('PR010','ADM008','P008','Echocardiogram','D001','2024-01-11 10:00:00','2024-01-11 10:15:00','2024-01-11 12:00:00','OT-1','None','Completed'),
-- Orphan admission (DQ)
('PR011','ADMXXX','P001','Unknown Proc','D001','2024-01-12 09:00:00','2024-01-12 09:00:00','2024-01-12 07:00:00','OT-99','None','Failed'),
('PR012','ADM013','P013','Appendix Removal','D004','2024-01-23 07:00:00','2024-01-23 07:10:00','2024-01-23 09:30:00','OT-4','General','Completed'),
('PR013','ADM016','P016','Prostatectomy','D004','2024-01-26 08:00:00','2024-01-26 08:05:00','2024-01-26 11:00:00','OT-4','General','Completed'),
('PR014','ADM017','P017','Cardiac Stress Test','D001','2024-01-27 09:00:00','2024-01-27 09:05:00','2024-01-27 09:50:00','OT-1','None','Completed');

-- BILLING (15 rows: 1 duplicate, 1 negative, 1 very high, 1 orphan admission)
INSERT INTO HOSPITAL_DB.RAW.BILLING_RAW (bill_id,admission_id,patient_id,total_amount,insurance_amount,out_of_pocket_amount,billing_time,payment_mode,is_flagged) VALUES
('BL001','ADM001','P001',15000.00,12000.00,3000.00,'2024-01-15 12:00:00','Insurance','N'),
('BL002','ADM002','P002',45000.00,35000.00,10000.00,'2024-01-17 15:00:00','Insurance','N'),
('BL003','ADM003','P003',8000.00,6000.00,2000.00,'2024-01-14 10:00:00','Cash','N'),
('BL004','ADM004','P004',22000.00,18000.00,4000.00,'2024-01-20 17:00:00','Insurance','N'),
('BL005','ADM006','P006',75000.00,60000.00,15000.00,'2024-01-18 11:00:00','Insurance','Y'),
('BL006','ADM008','P008',18000.00,14000.00,4000.00,'2024-01-22 12:00:00','Insurance','N'),
('BL007','ADM009','P009',9500.00,7500.00,2000.00,'2024-01-21 10:00:00','Card','N'),
('BL008','ADM010','P010',31000.00,25000.00,6000.00,'2024-01-25 13:00:00','Insurance','N'),
('BL009','ADM011','P011',12000.00,9000.00,3000.00,'2024-01-23 09:00:00','Cash','N'),
('BL010','ADM012','P012',27000.00,22000.00,5000.00,'2024-01-26 16:00:00','Insurance','N'),
-- Duplicate (DQ test)
('BL001','ADM001','P001',15000.00,12000.00,3000.00,'2024-01-15 12:00:00','Insurance','N'),
-- Negative amounts (DQ test)
('BL011','ADM013','P013',-5000.00,-3000.00,-2000.00,'2024-01-24 10:00:00','Insurance','Y'),
-- Very high: 3x avg (anomaly test)
('BL012','ADM015','P015',250000.00,200000.00,50000.00,'2024-01-14 15:00:00','Insurance','Y'),
-- Orphan admission (DQ test)
('BL013','ADMXXX','P001',5000.00,4000.00,1000.00,'2024-01-16 09:00:00','Card','N'),
('BL014','ADM016','P016',16000.00,12500.00,3500.00,'2024-01-29 11:00:00','Insurance','N');
