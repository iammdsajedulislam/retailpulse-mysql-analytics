/* =============================================================================
   SQL COMMAND REFERENCE — PART 3: JOINS
   File : sql/05_sql_reference/03_joins.sql

   A JOIN combines rows from two tables through a related column, usually
   primary key ↔ foreign key  (customers.customer_id = orders.customer_id).

     INNER JOIN       → only rows that match in BOTH tables      (A ∩ B)
     LEFT  JOIN       → ALL rows of the left table + matches     (A + matches)
     RIGHT JOIN       → ALL rows of the right table + matches    (B + matches)
     FULL OUTER JOIN  → ALL rows of both (MySQL: LEFT UNION RIGHT)
     CROSS JOIN       → every row of A × every row of B
     SELF  JOIN       → a table joined to itself
   ============================================================================= */
USE retailpulse;

-- -----------------------------------------------------------------------------
-- 3.1 INNER JOIN   (writing just "JOIN" means the same thing)
-- SUMMARY : Returns ONLY rows with a match in BOTH tables.
-- BUSINESS: "Each order with the customer's name."
-- -----------------------------------------------------------------------------
SELECT o.order_id,
       DATE(o.order_date)                        AS order_day,
       CONCAT(c.first_name, ' ', c.last_name)    AS customer_name,
       o.status
FROM orders o
INNER JOIN customers c ON c.customer_id = o.customer_id
ORDER BY o.order_date DESC
LIMIT 10;

-- "JOIN" without a keyword = INNER JOIN
SELECT COUNT(*) AS inner_join_rows
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id;

-- -----------------------------------------------------------------------------
-- 3.2 Multi-table INNER JOIN
-- SUMMARY : Chain joins to walk across related tables:
--           orders → order_items → products → categories
-- BUSINESS: "Revenue by product category."
-- -----------------------------------------------------------------------------
SELECT cat.category_name,
       COUNT(DISTINCT o.order_id)  AS orders,
       SUM(oi.line_total)          AS revenue
FROM orders o
INNER JOIN order_items oi  ON oi.order_id    = o.order_id
INNER JOIN products p      ON p.product_id   = oi.product_id
INNER JOIN categories cat  ON cat.category_id = p.category_id
WHERE o.status <> 'cancelled'
GROUP BY cat.category_name
ORDER BY revenue DESC;

-- -----------------------------------------------------------------------------
-- 3.3 LEFT JOIN   (LEFT OUTER JOIN)
-- SUMMARY : Returns ALL rows from the LEFT table plus matches from the right.
--           No match → right-side columns are NULL.
-- BUSINESS: "Every customer and their order count — including zero."
-- -----------------------------------------------------------------------------
SELECT c.customer_id,
       CONCAT(c.first_name, ' ', c.last_name)  AS customer_name,
       COUNT(o.order_id)                       AS order_count    -- COUNT(col) skips NULL → 0
FROM customers c
LEFT JOIN orders o ON o.customer_id = c.customer_id
GROUP BY c.customer_id
ORDER BY order_count DESC
LIMIT 15;

-- -----------------------------------------------------------------------------
-- 3.4 LEFT JOIN … WHERE right.key IS NULL   ("anti-join")
-- SUMMARY : Finds rows in A that have NO match in B.
-- BUSINESS: "Customers who signed up but never ordered" (marketing list).
-- -----------------------------------------------------------------------------
SELECT c.customer_id, c.email, c.signup_date
FROM customers c
LEFT JOIN orders o ON o.customer_id = c.customer_id
WHERE o.order_id IS NULL
ORDER BY c.signup_date
LIMIT 20;

-- -----------------------------------------------------------------------------
-- 3.5 LEFT JOIN pitfall — where you put the filter matters
-- SUMMARY : A filter on the RIGHT table inside WHERE removes the NULL rows and
--           silently turns the LEFT JOIN into an INNER JOIN.
--           Put the filter in the ON clause to keep every left row.
-- BUSINESS: "Every product with its 2026 units sold (0 if none)."
-- -----------------------------------------------------------------------------
SELECT p.product_name,
       COALESCE(SUM(oi.quantity), 0) AS units_2026
FROM products p
LEFT JOIN (order_items oi
           INNER JOIN orders o ON o.order_id = oi.order_id
                              AND o.order_date >= DATE '2026-01-01')   -- ✔ filter inside ON
       ON oi.product_id = p.product_id
GROUP BY p.product_id, p.product_name
ORDER BY units_2026
LIMIT 10;

-- -----------------------------------------------------------------------------
-- 3.6 RIGHT JOIN   (RIGHT OUTER JOIN)
-- SUMMARY : Mirror of LEFT JOIN — keeps ALL rows of the RIGHT table.
-- BUSINESS: "Every supplier and how many of our products they supply."
-- -----------------------------------------------------------------------------
SELECT s.supplier_name,
       COUNT(p.product_id) AS products_supplied
FROM products p
RIGHT JOIN suppliers s ON s.supplier_id = p.supplier_id
GROUP BY s.supplier_id, s.supplier_name
ORDER BY products_supplied DESC;

-- -----------------------------------------------------------------------------
-- 3.7 FULL OUTER JOIN  (MySQL: LEFT JOIN  UNION  RIGHT JOIN)
-- SUMMARY : ALL rows from BOTH sides. MySQL has no FULL OUTER JOIN keyword,
--           so combine a LEFT JOIN and a RIGHT JOIN with UNION (dedupes).
-- BUSINESS: "Reconcile order totals vs captured payments — list any gaps."
-- -----------------------------------------------------------------------------
WITH order_totals AS (
    SELECT order_id, fn_order_total(order_id) AS order_total
    FROM orders WHERE status NOT IN ('cancelled', 'pending')
),
captured AS (
    SELECT order_id, SUM(amount) AS captured_amount
    FROM payments WHERE status = 'captured'
    GROUP BY order_id
),
full_outer AS (
    SELECT ot.order_id, ot.order_total, cp.captured_amount
    FROM order_totals ot LEFT JOIN captured cp ON cp.order_id = ot.order_id
    UNION
    SELECT cp.order_id, ot.order_total, cp.captured_amount
    FROM order_totals ot RIGHT JOIN captured cp ON cp.order_id = ot.order_id
)
SELECT COUNT(*)                                                         AS orders_checked,
       SUM(order_total IS NULL)                                          AS payment_without_order,
       SUM(captured_amount IS NULL)                                      AS order_without_payment,
       SUM(order_total <> captured_amount)                               AS amount_mismatch
FROM full_outer;
-- Expected on this clean dataset: 0 / 0 / 0 — that is what reconciliation proves.

-- -----------------------------------------------------------------------------
-- 3.8 CROSS JOIN  (Cartesian product)
-- SUMMARY : Every row of A paired with every row of B — no ON clause.
--           5 regions × 6 departments = 30 rows. Used as a "scaffold" so
--           combinations with zero sales still appear.
-- BUSINESS: "Sales matrix: every region × every department (zeros included)."
-- -----------------------------------------------------------------------------
WITH sales AS (                                  -- actual sales (existing combos only)
    SELECT c.region_id, cat.parent_category_id AS department_id, SUM(oi.line_total) AS revenue
    FROM orders o
    INNER JOIN customers c    ON c.customer_id   = o.customer_id
    INNER JOIN order_items oi ON oi.order_id     = o.order_id
    INNER JOIN products p     ON p.product_id    = oi.product_id
    INNER JOIN categories cat ON cat.category_id = p.category_id
    WHERE o.status <> 'cancelled'
    GROUP BY c.region_id, cat.parent_category_id
)
SELECT r.region_name,
       d.category_name           AS department,
       COALESCE(s.revenue, 0)    AS revenue
FROM regions r
CROSS JOIN categories d                          -- scaffold: every region × department
LEFT JOIN sales s ON s.region_id = r.region_id AND s.department_id = d.category_id
WHERE d.parent_category_id IS NULL               -- top-level departments only
ORDER BY r.region_name, revenue DESC;

-- -----------------------------------------------------------------------------
-- 3.9 SELF JOIN
-- SUMMARY : A table joined to ITSELF with two different aliases.
--           Used for hierarchies (employee → manager) or comparing rows.
-- BUSINESS: "Each employee with their manager."
-- -----------------------------------------------------------------------------
SELECT e.employee_id,
       CONCAT(e.first_name, ' ', e.last_name)  AS employee,
       e.job_title,
       CONCAT(m.first_name, ' ', m.last_name)  AS manager          -- same table, alias m
FROM employees e
LEFT JOIN employees m ON m.employee_id = e.manager_id
ORDER BY e.employee_id;

-- SELF JOIN #2 — "frequently bought together" (market-basket analysis)
SELECT p1.product_name AS product_a,
       p2.product_name AS product_b,
       COUNT(*)        AS times_bought_together
FROM order_items a
INNER JOIN order_items b ON b.order_id = a.order_id
                        AND b.product_id > a.product_id      -- no duplicates / self-pairs
INNER JOIN products p1 ON p1.product_id = a.product_id
INNER JOIN products p2 ON p2.product_id = b.product_id
GROUP BY p1.product_name, p2.product_name
HAVING COUNT(*) >= 3
ORDER BY times_bought_together DESC
LIMIT 10;

-- -----------------------------------------------------------------------------
-- 3.10 JOIN … USING  and  NATURAL JOIN
-- SUMMARY : USING(col) = shortcut when both tables have the same column name.
--           NATURAL JOIN joins on ALL same-named columns automatically —
--           avoid it in production (a new column can silently change results).
-- -----------------------------------------------------------------------------
SELECT order_id, product_id, quantity, status
FROM orders
INNER JOIN order_items USING (order_id)
LIMIT 5;

-- -----------------------------------------------------------------------------
-- 3.11 Non-equi JOIN (join on a range)
-- SUMMARY : The ON condition can use <, >, BETWEEN — not only "=".
-- BUSINESS: "Bucket each order into a value band from a lookup table."
-- -----------------------------------------------------------------------------
WITH value_bands AS (
    SELECT 'Small' AS band, 0 AS min_value, 50 AS max_value
    UNION ALL SELECT 'Medium', 50, 200
    UNION ALL SELECT 'Large', 200, 1000
    UNION ALL SELECT 'XL', 1000, 1000000
)
SELECT vb.band,
       COUNT(*)                     AS orders,
       ROUND(AVG(s.net_revenue), 2) AS avg_value
FROM v_order_summary s
INNER JOIN value_bands vb ON s.gross_revenue >= vb.min_value
                         AND s.gross_revenue <  vb.max_value
GROUP BY vb.band, vb.min_value
ORDER BY vb.min_value;

-- -----------------------------------------------------------------------------
-- 3.12 LATERAL derived table (MySQL 8.0.14+)  — "for each row, run this query"
-- SUMMARY : The subquery can reference columns of tables to its left.
--           Classic use: top-N per group.
-- BUSINESS: "Each customer's 3 most recent orders."
-- -----------------------------------------------------------------------------
SELECT c.customer_id, c.first_name, recent.order_id, DATE(recent.order_date) AS order_day
FROM customers c
CROSS JOIN LATERAL (
    SELECT o.order_id, o.order_date
    FROM orders o
    WHERE o.customer_id = c.customer_id
    ORDER BY o.order_date DESC
    LIMIT 3
) AS recent
WHERE c.customer_id <= 20
ORDER BY c.customer_id, recent.order_date DESC;

-- -----------------------------------------------------------------------------
-- 3.13 Multi-table UPDATE / DELETE with JOIN (MySQL syntax)
-- SUMMARY : JOIN also works in UPDATE and DELETE statements.
--           Wrapped in a transaction + ROLLBACK so the demo data is unchanged.
-- -----------------------------------------------------------------------------
START TRANSACTION;
UPDATE inventory i
INNER JOIN products p ON p.product_id = i.product_id
   SET i.reorder_level = i.reorder_level + 10
 WHERE p.unit_price < 20;                               -- cheap fast-movers
SELECT ROW_COUNT() AS rows_updated;
ROLLBACK;
