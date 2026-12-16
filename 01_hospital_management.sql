-- Books hospital appointments and creates the bill in one transaction.
-- A trigger stops two patients from taking the same doctor and slot.
SET SERVEROUTPUT ON

BEGIN
  FOR t IN (SELECT table_name FROM user_tables WHERE table_name IN
    ('H_BILLING','H_PRESCRIPTIONS','H_APPOINTMENTS','H_DOCTORS','H_SPECIALIZATIONS','H_PATIENTS')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
END;
/

CREATE TABLE h_specializations (
  spec_id   NUMBER PRIMARY KEY,
  spec_name VARCHAR2(60) NOT NULL UNIQUE
);
CREATE TABLE h_doctors (
  doctor_id   NUMBER PRIMARY KEY,
  doctor_name VARCHAR2(80) NOT NULL,
  spec_id     NUMBER NOT NULL REFERENCES h_specializations,
  fee         NUMBER(8,2) NOT NULL CHECK (fee > 0)
);
CREATE TABLE h_patients (
  patient_id   NUMBER PRIMARY KEY,
  patient_name VARCHAR2(80) NOT NULL,
  phone        VARCHAR2(15) NOT NULL UNIQUE
);
CREATE TABLE h_appointments (
  appt_id    NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  patient_id NUMBER NOT NULL REFERENCES h_patients,
  doctor_id  NUMBER NOT NULL REFERENCES h_doctors,
  slot_time  DATE   NOT NULL,
  status     VARCHAR2(12) DEFAULT 'BOOKED' NOT NULL
             CHECK (status IN ('BOOKED','COMPLETED','CANCELLED'))
);
CREATE TABLE h_prescriptions (
  presc_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  appt_id  NUMBER NOT NULL REFERENCES h_appointments,
  medicine VARCHAR2(100) NOT NULL,
  dosage   VARCHAR2(60)  NOT NULL
);
CREATE TABLE h_billing (
  bill_id     NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  appt_id     NUMBER NOT NULL UNIQUE REFERENCES h_appointments,
  amount      NUMBER(10,2) NOT NULL,
  paid_status VARCHAR2(10) DEFAULT 'PENDING' NOT NULL CHECK (paid_status IN ('PENDING','PAID'))
);

CREATE OR REPLACE TRIGGER trg_h_no_double_booking
-- Statement-level: a row trigger cannot query its own table (ORA-04091)
AFTER INSERT OR UPDATE OF doctor_id, slot_time, status ON h_appointments
DECLARE
  v_count NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_count FROM (
    SELECT doctor_id, slot_time FROM h_appointments
    WHERE status = 'BOOKED'
    GROUP BY doctor_id, slot_time HAVING COUNT(*) > 1);
  IF v_count > 0 THEN
    RAISE_APPLICATION_ERROR(-20001, 'This doctor is already booked for that slot.');
  END IF;
END;
/

CREATE OR REPLACE PROCEDURE sp_h_book(p_patient NUMBER, p_doctor NUMBER, p_slot DATE) AS
  v_fee  h_doctors.fee%TYPE;
  v_appt h_appointments.appt_id%TYPE;
BEGIN
  -- Lock the doctor row so two bookings for this doctor cannot run at once
  SELECT fee INTO v_fee FROM h_doctors WHERE doctor_id = p_doctor FOR UPDATE;
  INSERT INTO h_appointments(patient_id, doctor_id, slot_time)
    VALUES (p_patient, p_doctor, p_slot) RETURNING appt_id INTO v_appt;
  INSERT INTO h_billing(appt_id, amount) VALUES (v_appt, v_fee);
  COMMIT;
  DBMS_OUTPUT.PUT_LINE('SUCCESS: appointment ' || v_appt || ' booked.');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('FAILED: ' || SQLERRM);
END;
/

INSERT INTO h_specializations VALUES (1, 'Cardiology');
INSERT INTO h_specializations VALUES (2, 'Orthopedics');
INSERT INTO h_doctors VALUES (101, 'Dr. Priya Nair', 1, 800);
INSERT INTO h_doctors VALUES (102, 'Dr. Arun Kumar', 2, 600);
INSERT INTO h_patients VALUES (1, 'Karthik S', '9000000001');
INSERT INTO h_patients VALUES (2, 'Divya R',   '9000000002');
COMMIT;

BEGIN
  sp_h_book(1, 101, DATE '2027-01-10' + 10/24);
  sp_h_book(2, 101, DATE '2027-01-10' + 10/24);
  sp_h_book(2, 102, DATE '2027-01-10' + 11/24);
END;
/

SELECT p.patient_name, d.doctor_name, s.spec_name,
       TO_CHAR(a.slot_time, 'DD-MON-YYYY HH24:MI') AS slot,
       b.amount, b.paid_status
FROM h_appointments a
JOIN h_patients        p ON p.patient_id = a.patient_id
JOIN h_doctors         d ON d.doctor_id  = a.doctor_id
JOIN h_specializations s ON s.spec_id    = d.spec_id
JOIN h_billing         b ON b.appt_id    = a.appt_id
ORDER BY a.slot_time;

-- Needs a DBA account
-- CREATE ROLE reception_role;
-- GRANT SELECT, INSERT, UPDATE ON h_appointments TO reception_role;
-- GRANT SELECT ON h_doctors TO reception_role;
-- REVOKE UPDATE ON h_appointments FROM reception_role;
