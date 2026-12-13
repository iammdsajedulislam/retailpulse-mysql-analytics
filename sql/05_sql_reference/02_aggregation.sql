/* =============================================================================
   SQL COMMAND REFERENCE — PART 2: AGGREGATION & GROUPING
   File : sql/05_sql_reference/02_aggregation.sql
   ============================================================================= */
USE retailpulse;

-- -----------------------------------------------------------------------------
-- 2.1 Aggregate functions: COUNT, SUM, AVG, MIN, MAX
-- SUMMARY : Turn many rows into ONE summary value.
--           COUNT(*) counts rows; COUNT(col) skips NULLs;
--           COUNT(DISTINCT col) counts unique values.
-- BUSINESS: "Headline numbers for all order lines."
-- -----------------------------------------------------------------------------
SELECT COUNT(*)                   AS total_order_lines,
       COUNT(DISTINCT order_id)   AS total_orders,
       SUM(quantity)              AS units_sold,
       ROUND(AVG(line_total), 2)  AS avg_line_value,
       MIN(unit_price)            AS cheapest_price,
       MAX(unit_price)            AS highest_price
FROM order_items;

-- -----------------------------------------------------------------------------
-- 2.2 GROUP BY
-- SUMMARY : Splits rows into groups; the aggregate runs once PER GROUP.
--           Non-aggregated columns in SELECT must be in GROUP BY.
-- BUSINESS: "Customers per segment."
-- -----------------------------------------------------------------------------
SELECT segment, COUNT(*) AS customers
FROM customers
GROUP BY segment
ORDER BY customers DESC;

-- -----------------------------------------------------------------------------
-- 2.3 GROUP BY several columns
-- SUMMARY : One group per unique COMBINATION of the columns.
-- BUSINESS: "Orders by year and channel."
-- -----------------------------------------------------------------------------
SELECT YEAR(order_date) AS order_year,
       channel,
       COUNT(*)         AS orders
FROM orders
GROUP BY order_year, channel
ORDER BY order_year, orders DESC;

-- -----------------------------------------------------------------------------
-- 2.4 HAVING
-- SUMMARY : HAVING filters GROUPS after aggregation; WHERE filters ROWS before.
--           Run order: FROM → WHERE → GROUP BY → HAVING → SELECT → ORDER BY → LIMIT
-- BUSINESS: "Customers with 5+ non-cancelled orders."
-- -----------------------------------------------------------------------------
SELECT customer_id, COUNT(*) AS orders
FROM orders
WHERE status <> 'cancelled'        -- row filter
GROUP BY customer_id
HAVING COUNT(*) >= 5               -- group filter
ORDER BY orders DESC;

-- -----------------------------------------------------------------------------
-- 2.5 Conditional aggregation — SUM(CASE …)  (a "pivot")
-- SUMMARY : Count/sum only rows matching a condition, side by side in columns.
--           MySQL shortcut: SUM(condition) works because TRUE = 1, FALSE = 0.
-- BUSINESS: "Per channel: delivered vs cancelled vs returned."
-- -----------------------------------------------------------------------------
SELECT channel,
       COUNT(*)                                               AS total,
       SUM(CASE WHEN status = 'delivered' THEN 1 ELSE 0 END)  AS delivered,
       SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END)  AS cancelled,
       SUM(status = 'returned')                               AS returned   -- MySQL shortcut
FROM orders
GROUP BY channel;

-- -----------------------------------------------------------------------------
-- 2.6 WITH ROLLUP — subtotals + grand total
-- SUMMARY : Adds a subtotal row per group level and a grand total.
--           GROUPING(col) = 1 on the subtotal rows, so we can label them.
-- BUSINESS: "Revenue by year and channel, with year subtotals and a total."
-- -----------------------------------------------------------------------------
SELECT IF(GROUPING(order_year), 'ALL YEARS', order_year)      AS order_year,
       IF(GROUPING(channel),    'ALL CHANNELS', channel)      AS channel,
       SUM(net_revenue)                                       AS net_revenue
FROM (SELECT YEAR(order_date) AS order_year, channel, net_revenue FROM v_order_summary) AS t
GROUP BY order_year, channel WITH ROLLUP;

-- -----------------------------------------------------------------------------
-- 2.7 CUBE / GROUPING SETS → emulated with UNION ALL
-- SUMMARY : MySQL has no CUBE / GROUPING SETS; combine several GROUP BYs with
--           UNION ALL instead (same result as GROUPING SETS ((region),(status),())).
-- BUSINESS: "Orders by region AND, separately, by status — one result."
-- -----------------------------------------------------------------------------
SELECT 'by region' AS grouping_set, CAST(region_id AS CHAR) AS grp, COUNT(*) AS orders
FROM v_order_summary GROUP BY region_id
UNION ALL
SELECT 'by status', status, COUNT(*)
FROM v_order_summary GROUP BY status
UNION ALL
SELECT 'grand total', 'ALL', COUNT(*)
FROM v_order_summary;

-- -----------------------------------------------------------------------------
-- 2.8 GROUP_CONCAT
-- SUMMARY : Joins text values of a group into one comma-separated string.
-- BUSINESS: "Products in each order on a single line."
-- -----------------------------------------------------------------------------
SELECT oi.order_id,
       GROUP_CONCAT(p.product_name ORDER BY p.product_name SEPARATOR ', ') AS products
FROM order_items oi
INNER JOIN products p ON p.product_id = oi.product_id
GROUP BY oi.order_id
ORDER BY oi.order_id
LIMIT 10;

-- -----------------------------------------------------------------------------
-- 2.9 Statistics: STDDEV, VARIANCE and MEDIAN (via window functions)
-- SUMMARY : MySQL has no MEDIAN()/PERCENTILE_CONT, so rank the rows with
--           ROW_NUMBER() and average the middle one or two values.
-- BUSINESS: "Typical (median) order value vs the average."
-- -----------------------------------------------------------------------------
WITH ranked AS (
    SELECT net_revenue,
           ROW_NUMBER() OVER (ORDER BY net_revenue) AS rn,
           COUNT(*)     OVER ()                     AS n
    FROM v_order_summary
    WHERE is_revenue_order
)
SELECT ROUND(AVG(net_revenue), 2)                                       AS median_order,
       (SELECT ROUND(AVG(net_revenue), 2)    FROM v_order_summary WHERE is_revenue_order) AS mean_order,
       (SELECT ROUND(STDDEV(net_revenue), 2) FROM v_order_summary WHERE is_revenue_order) AS std_dev
FROM ranked
WHERE rn IN (FLOOR((n + 1) / 2), CEIL((n + 1) / 2));
