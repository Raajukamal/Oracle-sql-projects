-- Moves money between accounts safely, logs every transfer
-- and flags transfers of 1,00,000 or more.
SET SERVEROUTPUT ON

BEGIN
  FOR t IN (SELECT table_name FROM user_tables WHERE table_name IN
    ('B_FRAUD_ALERTS','B_AUDIT_LOGS','B_TRANSACTIONS','B_ACCOUNTS','B_CUSTOMERS')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
END;
/

CREATE TABLE b_customers (
  customer_id   NUMBER PRIMARY KEY,
  customer_name VARCHAR2(80) NOT NULL
);
CREATE TABLE b_accounts (
  account_id  NUMBER PRIMARY KEY,
  customer_id NUMBER NOT NULL REFERENCES b_customers,
  balance     NUMBER(14,2) NOT NULL CHECK (balance >= 0)
);
CREATE TABLE b_transactions (
  txn_id   NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  from_acc NUMBER NOT NULL REFERENCES b_accounts,
  to_acc   NUMBER NOT NULL REFERENCES b_accounts,
  amount   NUMBER(14,2) NOT NULL CHECK (amount > 0),
  txn_time TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL
);
CREATE TABLE b_audit_logs (
  log_id    NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  txn_id    NUMBER NOT NULL REFERENCES b_transactions,
  details   VARCHAR2(200) NOT NULL,
  logged_by VARCHAR2(128) NOT NULL,
  logged_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL
);
CREATE TABLE b_fraud_alerts (
  alert_id   NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  txn_id     NUMBER NOT NULL REFERENCES b_transactions,
  reason     VARCHAR2(200) NOT NULL,
  created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL
);

CREATE OR REPLACE TRIGGER trg_b_audit
AFTER INSERT ON b_transactions FOR EACH ROW
BEGIN
  INSERT INTO b_audit_logs(txn_id, details, logged_by)
  VALUES (:NEW.txn_id,
          'Transfer of ' || :NEW.amount || ' from ' || :NEW.from_acc || ' to ' || :NEW.to_acc,
          USER);
END;
/

CREATE OR REPLACE TRIGGER trg_b_high_value
AFTER INSERT ON b_transactions FOR EACH ROW
WHEN (NEW.amount >= 100000)
BEGIN
  INSERT INTO b_fraud_alerts(txn_id, reason)
  VALUES (:NEW.txn_id, 'High-value transfer: ' || :NEW.amount);
END;
/

CREATE OR REPLACE PROCEDURE sp_b_transfer(p_from NUMBER, p_to NUMBER, p_amount NUMBER) AS
  v_balance b_accounts.balance%TYPE;
  v_found   PLS_INTEGER := 0;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE_APPLICATION_ERROR(-20010, 'Amount must be positive.');
  END IF;
  IF p_from = p_to THEN
    RAISE_APPLICATION_ERROR(-20011, 'Source and destination must differ.');
  END IF;

  -- Lock both accounts in a fixed order to avoid deadlocks
  FOR r IN (SELECT account_id, balance FROM b_accounts
            WHERE account_id IN (p_from, p_to)
            ORDER BY account_id FOR UPDATE) LOOP
    v_found := v_found + 1;
    IF r.account_id = p_from THEN v_balance := r.balance; END IF;
  END LOOP;

  IF v_found <> 2 THEN
    RAISE_APPLICATION_ERROR(-20012, 'Account not found.');
  END IF;
  IF v_balance < p_amount THEN
    RAISE_APPLICATION_ERROR(-20013, 'Insufficient balance.');
  END IF;

  UPDATE b_accounts SET balance = balance - p_amount WHERE account_id = p_from;
  UPDATE b_accounts SET balance = balance + p_amount WHERE account_id = p_to;
  INSERT INTO b_transactions(from_acc, to_acc, amount) VALUES (p_from, p_to, p_amount);
  COMMIT;
  DBMS_OUTPUT.PUT_LINE('SUCCESS: ' || p_amount || ' moved from ' || p_from || ' to ' || p_to);
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('FAILED: ' || SQLERRM);
END;
/

INSERT INTO b_customers VALUES (1, 'Suresh M');
INSERT INTO b_customers VALUES (2, 'Meena K');
INSERT INTO b_customers VALUES (3, 'Vignesh P');
INSERT INTO b_accounts VALUES (1001, 1, 500000);
INSERT INTO b_accounts VALUES (1002, 2,  80000);
INSERT INTO b_accounts VALUES (1003, 3,  25000);
COMMIT;

BEGIN
  sp_b_transfer(1001, 1002,   5000);
  sp_b_transfer(1001, 1003,   7000);
  sp_b_transfer(1001, 1002, 150000);
  sp_b_transfer(1003, 1002, 999999);
END;
/

SELECT * FROM b_accounts ORDER BY account_id;
SELECT txn_id, details, logged_by FROM b_audit_logs ORDER BY txn_id;
SELECT txn_id, reason FROM b_fraud_alerts ORDER BY txn_id;

SELECT * FROM (
  SELECT txn_id, from_acc, amount,
         ROUND(AVG(amount) OVER (PARTITION BY from_acc), 2) AS sender_avg,
         RANK() OVER (PARTITION BY from_acc ORDER BY amount DESC) AS size_rank
  FROM b_transactions)
WHERE amount > 2 * sender_avg;
