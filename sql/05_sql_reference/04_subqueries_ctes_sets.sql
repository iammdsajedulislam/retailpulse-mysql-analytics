/* =============================================================================
   SQL COMMAND REFERENCE — PART 4: SUBQUERIES, CTEs & SET OPERATORS
   File : sql/05_sql_reference/04_subqueries_ctes_sets.sql
   ============================================================================= */
USE retailpulse;

-- -----------------------------------------------------------------------------
-- 4.1 Scalar subquery (returns ONE value)
-- SUMMARY : A query inside a query, used like a single number.
-- BUSINESS: "Products priced above the average product price."
-- -----------------------------------------------------------------------------
SELECT product_name,
       unit_price,
       (SELECT ROUND(AVG(unit_price), 2) FROM products) AS avg_price
FROM products
WHERE unit_price > (SELECT AVG(unit_price) FROM products)
ORDER BY unit_price DESC;

-- -----------------------------------------------------------------------------
-- 4.2 Subquery with IN (returns a LIST)
-- SUMMARY : Keep rows whose value is in the list returned by the subquery.
--           ⚠ NOT IN returns no rows if the list contains a NULL —
--           use NOT EXISTS for "not in" logic.
-- BUSINESS: "Products that have been returned at least once."
-- -----------------------------------------------------------------------------
SELECT product_id, product_name
FROM products
WHERE product_id IN (
    SELECT oi.product_id
    FROM returns r
    INNER JOIN order_items oi ON oi.order_item_id = r.order_item_id
);

-- -----------------------------------------------------------------------------
-- 4.3 Correlated subquery
-- SUMMARY : The inner query uses a column from the OUTER row, so it is
--           evaluated once per outer row.
-- BUSINESS: "Products priced above the average of THEIR OWN category."
-- -----------------------------------------------------------------------------
SELECT p.product_name, p.category_id, p.unit_price
FROM products p
WHERE p.unit_price > (
    SELECT AVG(p2.unit_price)
    FROM products p2
    WHERE p2.category_id = p.category_id           -- ← link to the outer row
)
ORDER BY p.category_id, p.unit_price DESC;

-- -----------------------------------------------------------------------------
-- 4.4 EXISTS / NOT EXISTS
-- SUMMARY : TRUE if the subquery returns at least one row. Stops at the first
--           match, so it is usually the fastest "is there any …?" test.
-- BUSINESS: "How many customers have / have never ordered?"
-- -----------------------------------------------------------------------------
SELECT
    (SELECT COUNT(*) FROM customers c
      WHERE EXISTS     (SELECT 1 FROM orders o WHERE o.customer_id = c.customer_id)) AS customers_with_orders,
    (SELECT COUNT(*) FROM customers c
      WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = c.customer_id)) AS customers_without_orders;

-- -----------------------------------------------------------------------------
-- 4.5 Derived table (subquery in FROM)
-- SUMMARY : Use a query's result as a temporary table. It must have an alias.
-- BUSINESS: "Average number of orders per buying customer."
-- -----------------------------------------------------------------------------
SELECT ROUND(AVG(order_count), 2) AS avg_orders_per_buyer
FROM (
    SELECT customer_id, COUNT(*) AS order_count
    FROM orders
    GROUP BY customer_id
) AS per_customer;

-- -----------------------------------------------------------------------------
-- 4.6 ANY / ALL
-- SUMMARY : Compare against ANY (at least one) or ALL values of a list.
-- BUSINESS: "Products more expensive than EVERY item in 'Books'."
-- -----------------------------------------------------------------------------
SELECT product_name, unit_price
FROM products
WHERE unit_price > ALL (
    SELECT p.unit_price
    FROM products p
    INNER JOIN categories c ON c.category_id = p.category_id
    WHERE c.category_name = 'Books'
)
ORDER BY unit_price
LIMIT 10;

-- -----------------------------------------------------------------------------
-- 4.7 CTE — Common Table Expression (WITH …)
-- SUMMARY : A named, readable subquery written at the top. Builds logic step
--           by step and can be referenced several times.
-- BUSINESS: "Top 10 customers by spend and their share of total revenue."
-- -----------------------------------------------------------------------------
WITH customer_spend AS (                     -- step 1: spend per customer
    SELECT customer_id, SUM(net_revenue) AS spend
    FROM v_order_summary
    GROUP BY customer_id
),
total AS (                                   -- step 2: company total
    SELECT SUM(spend) AS total_spend FROM customer_spend
)
SELECT cs.customer_id,                       -- step 3: combine
       cs.spend,
       ROUND(100 * cs.spend / t.total_spend, 2) AS pct_of_revenue
FROM customer_spend cs
CROSS JOIN total t
ORDER BY cs.spend DESC
LIMIT 10;

-- -----------------------------------------------------------------------------
-- 4.8 Recursive CTE (WITH RECURSIVE)
-- SUMMARY : A CTE that references ITSELF to walk a hierarchy.
--           Anchor (starting rows) UNION ALL recursive step (next level).
-- BUSINESS: "Full org chart from the CEO down, with level and reporting path."
-- -----------------------------------------------------------------------------
WITH RECURSIVE org_chart AS (
    -- anchor: top of the tree
    SELECT employee_id,
           CONCAT(first_name, ' ', last_name)                     AS employee,
           job_title,
           1                                                      AS level,
           CAST(CONCAT(first_name, ' ', last_name) AS CHAR(500))  AS reporting_path
    FROM employees
    WHERE manager_id IS NULL
    UNION ALL
    -- recursive step: people who report to someone already found
    SELECT e.employee_id,
           CONCAT(e.first_name, ' ', e.last_name),
           e.job_title,
           oc.level + 1,
           CONCAT(oc.reporting_path, ' > ', e.first_name, ' ', e.last_name)
    FROM employees e
    INNER JOIN org_chart oc ON e.manager_id = oc.employee_id
)
SELECT CONCAT(REPEAT('    ', level - 1), employee) AS org_tree, job_title, level
FROM org_chart
ORDER BY reporting_path;

-- Recursive CTE #2 — generate a calendar (no table needed) and fill gaps
WITH RECURSIVE months AS (
    SELECT DATE('2026-01-01') AS month_start
    UNION ALL
    SELECT month_start + INTERVAL 1 MONTH FROM months WHERE month_start < DATE '2026-11-01'
)
SELECT m.month_start,
       COUNT(o.order_id) AS orders
FROM months m
LEFT JOIN orders o ON o.order_date >= m.month_start
                  AND o.order_date <  m.month_start + INTERVAL 1 MONTH
GROUP BY m.month_start
ORDER BY m.month_start;

-- -----------------------------------------------------------------------------
-- 4.9 UNION vs UNION ALL
-- SUMMARY : Stack two results vertically (same number of columns & types).
--           UNION removes duplicates; UNION ALL keeps every row (faster).
-- BUSINESS: "One contact list of West-region customers AND employees."
-- -----------------------------------------------------------------------------
SELECT 'customer' AS contact_type, first_name, last_name, email
FROM customers WHERE region_id = 5
UNION ALL
SELECT 'employee', first_name, last_name, email
FROM employees WHERE region_id = 5
ORDER BY contact_type, last_name
LIMIT 20;

SELECT city FROM customers                 -- UNION → distinct list of all cities we touch
UNION
SELECT city FROM warehouses
ORDER BY city;

-- -----------------------------------------------------------------------------
-- 4.10 INTERSECT  (MySQL 8.0.31+)
-- SUMMARY : Rows that appear in BOTH results.
-- BUSINESS: "Customers who bought on BOTH the web and the mobile app."
-- -----------------------------------------------------------------------------
SELECT customer_id FROM orders WHERE channel = 'web'
INTERSECT
SELECT customer_id FROM orders WHERE channel = 'mobile_app'
ORDER BY customer_id;

-- -----------------------------------------------------------------------------
-- 4.11 EXCEPT  (MySQL 8.0.31+; called MINUS in Oracle)
-- SUMMARY : Rows in the FIRST result that are NOT in the second.
-- BUSINESS: "Customers who bought in 2025 but NOT in 2026" (churn list).
-- -----------------------------------------------------------------------------
SELECT customer_id FROM orders WHERE order_date >= DATE '2025-01-01' AND order_date < DATE '2026-01-01'
EXCEPT
SELECT customer_id FROM orders WHERE order_date >= DATE '2026-01-01'
ORDER BY customer_id;
