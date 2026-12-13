/* =============================================================================
   SQL COMMAND REFERENCE — PART 6: DDL, DML, TCL, DCL & BUILT-IN FUNCTIONS
   File : sql/05_sql_reference/06_ddl_dml_tcl_dcl.sql

   ┌──────┬──────────────────────────────┬──────────────────────────────────────┐
   │ DDL  │ Data Definition Language     │ CREATE, ALTER, DROP, TRUNCATE, RENAME│
   │ DML  │ Data Manipulation Language   │ INSERT, UPDATE, DELETE, REPLACE      │
   │ DQL  │ Data Query Language          │ SELECT  (parts 1–5)                  │
   │ TCL  │ Transaction Control Language │ START TRANSACTION, COMMIT, ROLLBACK, │
   │      │                              │ SAVEPOINT                            │
   │ DCL  │ Data Control Language        │ GRANT, REVOKE                        │
   └──────┴──────────────────────────────┴──────────────────────────────────────┘

   SAFE TO RUN: examples work on a demo table that is dropped at the end, and
   changes to real tables are wrapped in START TRANSACTION … ROLLBACK.
   ⚠ In MySQL, DDL statements (CREATE/ALTER/DROP/TRUNCATE) auto-COMMIT and
     cannot be rolled back.
   ============================================================================= */
USE retailpulse;

/* ================================ DDL ===================================== */

-- -----------------------------------------------------------------------------
-- 6.1 CREATE TABLE with constraints
-- SUMMARY : Defines a table and the rules its data must follow:
--           PRIMARY KEY, FOREIGN KEY, NOT NULL, UNIQUE, CHECK, DEFAULT.
-- BUSINESS: "Store product reviews."
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS demo_product_reviews;
CREATE TABLE demo_product_reviews (
    review_id    INT UNSIGNED NOT NULL AUTO_INCREMENT,                 -- auto-numbered
    product_id   INT UNSIGNED NOT NULL,
    customer_id  INT UNSIGNED NOT NULL,
    rating       TINYINT NOT NULL,
    review_text  TEXT,
    created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,          -- DEFAULT
    PRIMARY KEY (review_id),                                           -- PRIMARY KEY
    UNIQUE KEY uq_review (product_id, customer_id),                    -- one review per product per customer
    CONSTRAINT fk_review_product  FOREIGN KEY (product_id)  REFERENCES products (product_id),
    CONSTRAINT fk_review_customer FOREIGN KEY (customer_id) REFERENCES customers (customer_id),
    CONSTRAINT chk_review_rating  CHECK (rating BETWEEN 1 AND 5)       -- CHECK
) ENGINE = InnoDB;

-- -----------------------------------------------------------------------------
-- 6.2 ALTER TABLE
-- SUMMARY : Change an existing table: add / rename / modify columns & constraints.
-- -----------------------------------------------------------------------------
ALTER TABLE demo_product_reviews ADD COLUMN is_verified BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE demo_product_reviews RENAME COLUMN review_text TO comment;
ALTER TABLE demo_product_reviews MODIFY COLUMN comment VARCHAR(2000) NULL;
ALTER TABLE demo_product_reviews ADD CONSTRAINT chk_comment_len CHECK (CHAR_LENGTH(comment) >= 3);

-- -----------------------------------------------------------------------------
-- 6.3 CREATE INDEX / DROP INDEX
-- SUMMARY : An index works like a book index — faster lookups/joins on its
--           columns, slightly slower writes.
-- -----------------------------------------------------------------------------
CREATE INDEX ix_reviews_rating ON demo_product_reviews (rating);
DROP INDEX ix_reviews_rating ON demo_product_reviews;

-- -----------------------------------------------------------------------------
-- 6.4 CREATE VIEW
-- SUMMARY : A saved query that behaves like a table (no data copied).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW demo_v_high_value_customers AS
SELECT customer_id, customer_name, lifetime_value
FROM v_customer_360
WHERE lifetime_value > 2000;

SELECT COUNT(*) AS high_value_customers FROM demo_v_high_value_customers;

/* ================================ DML ===================================== */

-- -----------------------------------------------------------------------------
-- 6.5 INSERT (one row, many rows, INSERT … SELECT) + LAST_INSERT_ID()
-- SUMMARY : Adds rows. LAST_INSERT_ID() returns the new AUTO_INCREMENT id.
-- -----------------------------------------------------------------------------
INSERT INTO demo_product_reviews (product_id, customer_id, rating, comment)
VALUES (1, 10, 5, 'Excellent quality!');
SELECT LAST_INSERT_ID() AS new_review_id;

INSERT INTO demo_product_reviews (product_id, customer_id, rating, comment) VALUES
    (2, 10, 4, 'Good value'),
    (3, 11, 2, 'Arrived late'),
    (4, 12, 5, 'Would buy again');

-- INSERT … SELECT: create reviews from real delivered purchases
INSERT IGNORE INTO demo_product_reviews (product_id, customer_id, rating, comment, is_verified)
SELECT DISTINCT oi.product_id, o.customer_id, 4, 'Verified purchase review', TRUE
FROM orders o
INNER JOIN order_items oi ON oi.order_id = o.order_id
WHERE o.status = 'delivered' AND o.customer_id BETWEEN 100 AND 120;

-- -----------------------------------------------------------------------------
-- 6.6 UPSERT — INSERT … ON DUPLICATE KEY UPDATE
-- SUMMARY : Insert a row, or UPDATE it if the unique key already exists.
--           (MySQL's equivalent of MERGE / ON CONFLICT.)
-- BUSINESS: "Customer edits an existing review."
-- -----------------------------------------------------------------------------
INSERT INTO demo_product_reviews (product_id, customer_id, rating, comment)
VALUES (1, 10, 3, 'Changed my mind - average') AS new_row
ON DUPLICATE KEY UPDATE rating  = new_row.rating,
                        comment = new_row.comment;

SELECT product_id, customer_id, rating, comment FROM demo_product_reviews WHERE customer_id = 10;

-- REPLACE: delete-then-insert when the key exists (use with care: new id, cascades)
REPLACE INTO demo_product_reviews (product_id, customer_id, rating, comment)
VALUES (2, 10, 5, 'Upgraded to five stars');

-- -----------------------------------------------------------------------------
-- 6.7 UPDATE
-- SUMMARY : Changes existing rows. ALWAYS use WHERE: without it, every row
--           changes. (MySQL Workbench "safe updates" mode enforces this.)
-- -----------------------------------------------------------------------------
UPDATE demo_product_reviews
SET is_verified = TRUE
WHERE rating >= 4;

-- -----------------------------------------------------------------------------
-- 6.8 DELETE
-- SUMMARY : Removes rows. ALWAYS use WHERE, or the table is emptied.
-- -----------------------------------------------------------------------------
DELETE FROM demo_product_reviews
WHERE rating <= 2;

SELECT rating, COUNT(*) AS reviews FROM demo_product_reviews GROUP BY rating ORDER BY rating;

-- -----------------------------------------------------------------------------
-- 6.9 TRUNCATE vs DELETE vs DROP
-- SUMMARY : DELETE   → removes chosen rows (WHERE allowed, fires triggers, can roll back)
--           TRUNCATE → instantly empties the whole table, resets AUTO_INCREMENT
--           DROP     → deletes the table itself (structure + data)
-- -----------------------------------------------------------------------------
TRUNCATE TABLE demo_product_reviews;
DROP VIEW  demo_v_high_value_customers;
DROP TABLE demo_product_reviews;

/* ================================ TCL ===================================== */

-- -----------------------------------------------------------------------------
-- 6.10 START TRANSACTION / COMMIT / ROLLBACK / SAVEPOINT
-- SUMMARY : A transaction is ONE all-or-nothing unit (ACID).
--           COMMIT = save permanently, ROLLBACK = undo,
--           SAVEPOINT = a checkpoint you can roll back to.
-- BUSINESS: "Move 10 units between warehouses — both sides or neither."
-- -----------------------------------------------------------------------------
START TRANSACTION;
    UPDATE inventory SET qty_on_hand = qty_on_hand - 10
     WHERE warehouse_id = 1 AND product_id = 2 AND qty_on_hand >= 10;
    UPDATE inventory SET qty_on_hand = qty_on_hand + 10
     WHERE warehouse_id = 2 AND product_id = 2;

    SAVEPOINT before_price_change;
    UPDATE products SET unit_price = unit_price * 2 WHERE product_id = 2;   -- mistake!
    ROLLBACK TO SAVEPOINT before_price_change;                            -- undo only the mistake

    SELECT warehouse_id, qty_on_hand FROM inventory WHERE product_id = 2 AND warehouse_id IN (1, 2);
ROLLBACK;   -- real life: COMMIT;  (rolled back to keep the demo data stable)

/* ================================ DCL ===================================== */

-- -----------------------------------------------------------------------------
-- 6.11 GRANT / REVOKE
-- SUMMARY : Control WHO can do WHAT. Full role model in
--           sql/07_security/01_roles_and_users.sql
-- -----------------------------------------------------------------------------
--   GRANT  SELECT ON retailpulse.* TO 'retail_readonly';
--   REVOKE DELETE ON retailpulse.customers FROM 'retail_app';
--   SHOW GRANTS FOR 'retail_readonly';

/* ======================== BUILT-IN FUNCTIONS ============================== */

-- -----------------------------------------------------------------------------
-- 6.12 String functions
-- SUMMARY : UPPER/LOWER, LENGTH/CHAR_LENGTH, SUBSTRING_INDEX, CONCAT/CONCAT_WS,
--           LEFT/RIGHT, REPLACE, TRIM, LPAD.
-- -----------------------------------------------------------------------------
SELECT email,
       UPPER(last_name)                              AS upper_last,
       CHAR_LENGTH(email)                            AS email_length,
       SUBSTRING_INDEX(email, '@', -1)               AS email_domain,
       CONCAT(LEFT(first_name, 1), '. ', last_name)  AS short_name,
       REPLACE(phone, '-', '')                       AS phone_digits,
       CONCAT_WS(', ', city, 'USA')                  AS location,
       LPAD(customer_id, 6, '0')                     AS customer_code
FROM customers
LIMIT 5;

-- -----------------------------------------------------------------------------
-- 6.13 Date & time functions
-- SUMMARY : YEAR/MONTH, DATE_FORMAT, DAYNAME, QUARTER, DATEDIFF,
--           TIMESTAMPDIFF, DATE_ADD / INTERVAL, LAST_DAY.
-- -----------------------------------------------------------------------------
SELECT order_id,
       order_date,
       YEAR(order_date)                                   AS yr,
       DATE_FORMAT(order_date, '%b %Y')                   AS month_label,
       DAYNAME(order_date)                                AS weekday,
       QUARTER(order_date)                                AS qtr,
       TIMESTAMPDIFF(HOUR, order_date, delivered_date)    AS hours_to_deliver,
       DATE_ADD(order_date, INTERVAL 30 DAY)              AS return_window_ends,
       LAST_DAY(order_date)                               AS month_end
FROM orders
WHERE delivered_date IS NOT NULL
LIMIT 5;

-- -----------------------------------------------------------------------------
-- 6.14 Numeric functions
-- SUMMARY : ROUND, CEIL, FLOOR, TRUNCATE, ABS, MOD, POWER, GREATEST/LEAST.
-- -----------------------------------------------------------------------------
SELECT unit_price,
       ROUND(unit_price)                       AS rounded,
       CEIL(unit_price)                        AS ceiling,
       FLOOR(unit_price)                       AS floor_value,
       TRUNCATE(unit_price, 0)                 AS truncated,
       MOD(product_id, 2)                      AS is_odd_id,
       GREATEST(unit_price * 0.8, unit_cost)   AS floor_sale_price    -- never sell below cost
FROM products
LIMIT 5;

-- -----------------------------------------------------------------------------
-- 6.15 JSON functions (MySQL 5.7+)
-- SUMMARY : JSON_OBJECT builds JSON; JSON_EXTRACT pulls a value out;
--           JSON_UNQUOTE removes the quotes. On a JSON column, col->>'$.key'
--           is the shortcut for JSON_UNQUOTE(JSON_EXTRACT(col, '$.key')).
-- -----------------------------------------------------------------------------
SELECT JSON_OBJECT('order_id', order_id, 'status', status, 'channel', channel)       AS order_json,
       JSON_UNQUOTE(JSON_EXTRACT(JSON_OBJECT('status', status), '$.status'))          AS extracted_status
FROM orders
LIMIT 3;

-- -----------------------------------------------------------------------------
-- 6.16 EXPLAIN / EXPLAIN ANALYZE (performance tuning)
-- SUMMARY : EXPLAIN shows HOW MySQL will run a query (which index, how many
--           rows). EXPLAIN ANALYZE (8.0.18+) actually runs it and adds timings.
-- -----------------------------------------------------------------------------
EXPLAIN
SELECT order_id, order_date
FROM orders
WHERE customer_id = 42
ORDER BY order_date DESC;

EXPLAIN ANALYZE
SELECT o.order_id, SUM(oi.line_total) AS total
FROM orders o
INNER JOIN order_items oi ON oi.order_id = o.order_id
WHERE o.customer_id = 42
GROUP BY o.order_id;
