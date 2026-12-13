/* =============================================================================
   SQL COMMAND REFERENCE — PART 1: BASIC QUERIES (DQL)
   File : sql/05_sql_reference/01_basic_queries.sql
   How  : Every example runs on the RetailPulse data. Read the SUMMARY, run the
          query, look at the result.
   ============================================================================= */
USE retailpulse;

-- -----------------------------------------------------------------------------
-- 1.1 SELECT … FROM
-- SUMMARY : SELECT chooses WHICH COLUMNS to return; FROM says WHICH TABLE.
-- BUSINESS: "Show me customer names and emails."
-- -----------------------------------------------------------------------------
SELECT first_name, last_name, email
FROM customers
LIMIT 10;

-- -----------------------------------------------------------------------------
-- 1.2 Column aliases (AS) and calculated columns
-- SUMMARY : AS renames an output column. Columns can be calculated with
--           + - * / and functions such as CONCAT() and ROUND().
-- BUSINESS: "Profit and margin for each product."
-- -----------------------------------------------------------------------------
SELECT product_name,
       unit_price,
       unit_cost,
       unit_price - unit_cost                                   AS profit_per_unit,
       ROUND(100 * (unit_price - unit_cost) / unit_price, 1)    AS margin_pct
FROM products
LIMIT 10;

-- -----------------------------------------------------------------------------
-- 1.3 WHERE (filter rows)
-- SUMMARY : WHERE keeps only the rows that match a condition.
-- BUSINESS: "Corporate customers in the West region (region_id = 5)."
-- -----------------------------------------------------------------------------
SELECT customer_id, first_name, last_name, segment, region_id
FROM customers
WHERE segment = 'corporate'
  AND region_id = 5;

-- -----------------------------------------------------------------------------
-- 1.4 Comparison & logical operators: =  <>  >  <  >=  <=  AND  OR  NOT
-- SUMMARY : Combine conditions. AND is evaluated before OR — use brackets.
-- BUSINESS: "Expensive electronics OR any product with under $3 profit."
-- -----------------------------------------------------------------------------
SELECT product_name, unit_price, unit_cost
FROM products
WHERE (unit_price > 500 AND category_id IN (7, 8, 9))
   OR (unit_price - unit_cost) < 3;

-- -----------------------------------------------------------------------------
-- 1.5 IN / NOT IN
-- SUMMARY : Short way to write many OR conditions on one column.
-- BUSINESS: "Orders that are still open."
-- -----------------------------------------------------------------------------
SELECT order_id, status, order_date
FROM orders
WHERE status IN ('pending', 'processing', 'shipped');

-- -----------------------------------------------------------------------------
-- 1.6 BETWEEN
-- SUMMARY : Range filter. Both ends are INCLUDED.
-- BUSINESS: "Products priced between $20 and $50."
-- -----------------------------------------------------------------------------
SELECT product_name, unit_price
FROM products
WHERE unit_price BETWEEN 20 AND 50
ORDER BY unit_price;

-- -----------------------------------------------------------------------------
-- 1.7 LIKE (pattern matching) and REGEXP
-- SUMMARY : %  = any number of characters,  _ = exactly one character.
--           REGEXP / REGEXP_LIKE() for full regular expressions.
-- BUSINESS: "Gmail customers" / "products with 'pro' in the name".
-- -----------------------------------------------------------------------------
SELECT email FROM customers WHERE email LIKE '%@gmail.com' LIMIT 10;
SELECT product_name FROM products WHERE product_name LIKE '%pro%';      -- case-insensitive collation
SELECT sku FROM products WHERE sku REGEXP '^RP-0[7-9]-' LIMIT 5;         -- electronics SKUs

-- -----------------------------------------------------------------------------
-- 1.8 IS NULL / IS NOT NULL
-- SUMMARY : NULL = unknown / missing. "= NULL" never works — use IS NULL.
-- BUSINESS: "Customers with no phone number."
-- -----------------------------------------------------------------------------
SELECT customer_id, first_name, last_name
FROM customers
WHERE phone IS NULL;

-- -----------------------------------------------------------------------------
-- 1.9 ORDER BY (ASC / DESC, several columns)
-- SUMMARY : Sorts the result. ASC (default) = smallest first, DESC = largest first.
-- BUSINESS: "Most expensive products first; ties sorted by name."
-- -----------------------------------------------------------------------------
SELECT product_name, unit_price
FROM products
ORDER BY unit_price DESC, product_name ASC;

-- -----------------------------------------------------------------------------
-- 1.10 LIMIT / OFFSET (pagination)
-- SUMMARY : LIMIT = how many rows; OFFSET = how many rows to skip first.
-- BUSINESS: "Page 2 of the customer list, 10 per page."
-- -----------------------------------------------------------------------------
SELECT customer_id, first_name, last_name
FROM customers
ORDER BY customer_id
LIMIT 10 OFFSET 10;

-- -----------------------------------------------------------------------------
-- 1.11 DISTINCT
-- SUMMARY : Removes duplicate rows from the result.
-- BUSINESS: "Which cities do we have customers in?"
-- -----------------------------------------------------------------------------
SELECT DISTINCT city
FROM customers
ORDER BY city;

-- -----------------------------------------------------------------------------
-- 1.12 CASE WHEN (if / else)
-- SUMMARY : Returns a value based on conditions. First true WHEN wins;
--           ELSE is the fallback.
-- BUSINESS: "Put products into price tiers."
-- -----------------------------------------------------------------------------
SELECT product_name,
       unit_price,
       CASE
           WHEN unit_price >= 500 THEN 'Premium'
           WHEN unit_price >= 100 THEN 'Mid-range'
           WHEN unit_price >= 25  THEN 'Value'
           ELSE 'Budget'
       END AS price_tier
FROM products
ORDER BY unit_price DESC;

-- IF() is MySQL's short form for a two-way CASE
SELECT order_id, IF(shipping_fee = 0, 'Free shipping', 'Paid shipping') AS shipping_type
FROM orders
LIMIT 5;

-- -----------------------------------------------------------------------------
-- 1.13 COALESCE / IFNULL / NULLIF
-- SUMMARY : COALESCE(a, b, …) → first non-NULL value. IFNULL(a, b) = 2-arg version.
--           NULLIF(a, b) → NULL when a = b (prevents divide-by-zero).
-- -----------------------------------------------------------------------------
SELECT customer_id, COALESCE(phone, 'not provided') AS phone
FROM customers
LIMIT 10;

SELECT warehouse_id,
       SUM(qty_on_hand)                                                          AS units,
       ROUND(100 * SUM(qty_on_hand = 0) / NULLIF(COUNT(*), 0), 2)               AS pct_out_of_stock
FROM inventory
GROUP BY warehouse_id;

-- -----------------------------------------------------------------------------
-- 1.14 CAST / CONVERT (type conversion)
-- SUMMARY : Change a value's data type.
-- -----------------------------------------------------------------------------
SELECT order_id,
       CAST(order_date AS DATE)        AS order_day,
       CAST(order_date AS TIME)        AS order_time,
       CAST(shipping_fee AS SIGNED)    AS shipping_rounded,
       CONVERT(order_id, CHAR)         AS order_id_text
FROM orders
LIMIT 5;
