-- Revenue, delivery time, promo usage and peak-hour analysis
-- for a small food delivery dataset.

BEGIN
  FOR t IN (SELECT table_name FROM user_tables WHERE table_name IN
    ('F_ORDERS','F_PROMOS','F_PARTNERS','F_CUSTOMERS','F_RESTAURANTS')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
END;
/

CREATE TABLE f_restaurants (
  restaurant_id   NUMBER PRIMARY KEY,
  restaurant_name VARCHAR2(80) NOT NULL,
  city            VARCHAR2(50) NOT NULL
);
CREATE TABLE f_customers (
  customer_id   NUMBER PRIMARY KEY,
  customer_name VARCHAR2(80) NOT NULL
);
CREATE TABLE f_partners (
  partner_id   NUMBER PRIMARY KEY,
  partner_name VARCHAR2(80) NOT NULL
);
CREATE TABLE f_promos (
  promo_code VARCHAR2(20) PRIMARY KEY,
  discount   NUMBER(8,2) NOT NULL
);
CREATE TABLE f_orders (
  order_id      NUMBER PRIMARY KEY,
  customer_id   NUMBER NOT NULL REFERENCES f_customers,
  restaurant_id NUMBER NOT NULL REFERENCES f_restaurants,
  partner_id    NUMBER REFERENCES f_partners,
  promo_code    VARCHAR2(20) REFERENCES f_promos,
  amount        NUMBER(10,2) NOT NULL,
  ordered_at    DATE NOT NULL,
  delivered_at  DATE
);

CREATE INDEX idx_f_orders_rest    ON f_orders(restaurant_id);
CREATE INDEX idx_f_orders_partner ON f_orders(partner_id);
CREATE INDEX idx_f_orders_time    ON f_orders(ordered_at);

INSERT INTO f_restaurants VALUES (1, 'Kovai Biryani House', 'Coimbatore');
INSERT INTO f_restaurants VALUES (2, 'Annapoorna',          'Coimbatore');
INSERT INTO f_restaurants VALUES (3, 'Udumalai Dosa Corner','Udumalpet');
INSERT INTO f_customers VALUES (1, 'Harish');
INSERT INTO f_customers VALUES (2, 'Anitha');
INSERT INTO f_customers VALUES (3, 'Ramesh');
INSERT INTO f_partners VALUES (1, 'Mani');
INSERT INTO f_partners VALUES (2, 'Selvam');
INSERT INTO f_promos VALUES ('WELCOME50', 50);
INSERT INTO f_promos VALUES ('FEST100', 100);

INSERT INTO f_orders VALUES (1,1,1,1,'WELCOME50',450, DATE '2026-12-01'+13/24, DATE '2026-12-01'+13/24+28/1440);
INSERT INTO f_orders VALUES (2,2,1,2,NULL,       620, DATE '2026-12-01'+20/24, DATE '2026-12-01'+20/24+41/1440);
INSERT INTO f_orders VALUES (3,3,2,1,'FEST100',  780, DATE '2026-12-02'+20/24, DATE '2026-12-02'+20/24+33/1440);
INSERT INTO f_orders VALUES (4,1,3,2,NULL,       210, DATE '2026-12-03'+9/24,  DATE '2026-12-03'+9/24+19/1440);
INSERT INTO f_orders VALUES (5,2,2,1,'WELCOME50',390, DATE '2026-12-03'+13/24, DATE '2026-12-03'+13/24+25/1440);
INSERT INTO f_orders VALUES (6,3,1,2,'FEST100',  940, DATE '2026-12-04'+20/24, DATE '2026-12-04'+20/24+37/1440);
INSERT INTO f_orders VALUES (7,1,2,NULL,NULL,    330, DATE '2026-12-04'+21/24, NULL);
COMMIT;

SELECT r.restaurant_name,
       COUNT(o.order_id)     AS orders,
       SUM(o.amount)         AS revenue,
       ROUND(AVG(o.amount),2) AS avg_order,
       DENSE_RANK() OVER (ORDER BY SUM(o.amount) DESC) AS revenue_rank
FROM f_restaurants r
JOIN f_orders o ON o.restaurant_id = r.restaurant_id
GROUP BY r.restaurant_name
ORDER BY revenue_rank;

SELECT p.partner_name,
       COUNT(o.order_id) AS deliveries,
       ROUND(AVG((o.delivered_at - o.ordered_at) * 1440), 1) AS avg_minutes
FROM f_partners p
LEFT JOIN f_orders o
  ON o.partner_id = p.partner_id AND o.delivered_at IS NOT NULL
GROUP BY p.partner_name
ORDER BY avg_minutes NULLS LAST;

SELECT NVL(o.promo_code, 'NO PROMO') AS promo,
       COUNT(*)                 AS orders,
       SUM(o.amount)            AS gross,
       SUM(NVL(pr.discount, 0)) AS total_discount
FROM f_orders o
LEFT JOIN f_promos pr ON pr.promo_code = o.promo_code
GROUP BY NVL(o.promo_code, 'NO PROMO')
ORDER BY orders DESC;

SELECT TO_CHAR(ordered_at, 'HH24') || ':00' AS order_hour,
       COUNT(*) AS orders,
       RANK() OVER (ORDER BY COUNT(*) DESC) AS peak_rank
FROM f_orders
GROUP BY TO_CHAR(ordered_at, 'HH24')
ORDER BY peak_rank, order_hour;

SELECT c.customer_name, SUM(o.amount) AS total_spent
FROM f_customers c
JOIN f_orders o ON o.customer_id = c.customer_id
GROUP BY c.customer_name
HAVING SUM(o.amount) > (
  SELECT AVG(total) FROM (SELECT SUM(amount) AS total FROM f_orders GROUP BY customer_id))
ORDER BY total_spent DESC;
