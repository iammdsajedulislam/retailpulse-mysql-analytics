/* =============================================================================
   SQL COMMAND REFERENCE — PART 5: WINDOW FUNCTIONS (MySQL 8.0+)
   File : sql/05_sql_reference/05_window_functions.sql

   A window function calculates across a set of related rows (the "window")
   WITHOUT collapsing them like GROUP BY — every row stays in the result.

       function() OVER (PARTITION BY …   -- restart the calculation per group
                        ORDER BY …       -- order inside each group
                        ROWS BETWEEN …)  -- optional frame, e.g. last 3 rows
   ============================================================================= */
USE retailpulse;

-- -----------------------------------------------------------------------------
-- 5.1 ROW_NUMBER vs RANK vs DENSE_RANK
-- SUMMARY : ROW_NUMBER → 1,2,3,4  (always unique)
--           RANK       → 1,2,2,4  (ties share a rank, then a gap)
--           DENSE_RANK → 1,2,2,3  (ties share a rank, no gap)
-- BUSINESS: "Rank products by price inside each category."
-- -----------------------------------------------------------------------------
SELECT category_id, product_name, unit_price,
       ROW_NUMBER() OVER w AS row_num,
       RANK()       OVER w AS rnk,
       DENSE_RANK() OVER w AS dense_rnk
FROM products
WINDOW w AS (PARTITION BY category_id ORDER BY unit_price DESC)    -- named window
ORDER BY category_id, unit_price DESC;

-- -----------------------------------------------------------------------------
-- 5.2 Top-N per group
-- SUMMARY : Window functions can't be used in WHERE, so rank inside a CTE and
--           filter outside.
-- BUSINESS: "Top 3 best-selling products in every department."
-- -----------------------------------------------------------------------------
WITH ranked AS (
    SELECT department, product_name, revenue,
           ROW_NUMBER() OVER (PARTITION BY department ORDER BY revenue DESC) AS rn
    FROM v_product_sales
)
SELECT department, rn AS `rank`, product_name, revenue
FROM ranked
WHERE rn <= 3
ORDER BY department, rn;

-- -----------------------------------------------------------------------------
-- 5.3 Running total — SUM() OVER (ORDER BY …)
-- SUMMARY : Cumulative sum: each row = itself + every row before it.
-- BUSINESS: "Cumulative 2026 revenue by month."
-- -----------------------------------------------------------------------------
SELECT order_month,
       net_revenue,
       SUM(net_revenue) OVER (ORDER BY order_month) AS cumulative_revenue
FROM monthly_kpis
WHERE order_month >= DATE '2026-01-01'
ORDER BY order_month;

-- -----------------------------------------------------------------------------
-- 5.4 Moving average — ROWS BETWEEN n PRECEDING AND CURRENT ROW
-- SUMMARY : Average over a sliding window of rows; smooths noisy trends.
-- BUSINESS: "3-month rolling average revenue."
-- -----------------------------------------------------------------------------
SELECT order_month,
       net_revenue,
       ROUND(AVG(net_revenue) OVER (ORDER BY order_month
                                    ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS rolling_3m_avg
FROM monthly_kpis
ORDER BY order_month;

-- -----------------------------------------------------------------------------
-- 5.5 LAG / LEAD
-- SUMMARY : LAG reads a value from a PREVIOUS row; LEAD from a NEXT row.
-- BUSINESS: "Month-over-month and year-over-year growth."
-- -----------------------------------------------------------------------------
SELECT order_month,
       net_revenue,
       LAG(net_revenue)     OVER w                                                   AS prev_month,
       ROUND(100 * (net_revenue / NULLIF(LAG(net_revenue) OVER w, 0) - 1), 1)        AS mom_growth_pct,
       LAG(net_revenue, 12) OVER w                                                   AS same_month_last_year,
       LEAD(net_revenue)    OVER w                                                   AS next_month
FROM monthly_kpis
WINDOW w AS (ORDER BY order_month)
ORDER BY order_month;

-- LAG per customer: days between consecutive orders
SELECT customer_id, order_id, DATE(order_date) AS order_day,
       DATEDIFF(order_date, LAG(order_date) OVER (PARTITION BY customer_id ORDER BY order_date)) AS days_since_prev_order
FROM orders
WHERE customer_id IN (SELECT customer_id FROM (SELECT customer_id FROM orders GROUP BY customer_id HAVING COUNT(*) >= 8) AS heavy)
ORDER BY customer_id, order_date;

-- -----------------------------------------------------------------------------
-- 5.6 FIRST_VALUE / LAST_VALUE / NTH_VALUE
-- SUMMARY : Pick a specific row's value from the window.
--           ⚠ LAST_VALUE needs the full frame (… UNBOUNDED FOLLOWING).
-- BUSINESS: "Each customer's first and latest purchase channel."
-- -----------------------------------------------------------------------------
SELECT DISTINCT customer_id,
       FIRST_VALUE(channel) OVER w AS first_channel,
       LAST_VALUE(channel)  OVER w AS latest_channel,
       NTH_VALUE(channel, 2) OVER w AS second_order_channel
FROM orders
WINDOW w AS (PARTITION BY customer_id ORDER BY order_date
             ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)
ORDER BY customer_id
LIMIT 15;

-- -----------------------------------------------------------------------------
-- 5.7 NTILE / PERCENT_RANK / CUME_DIST
-- SUMMARY : NTILE(n) splits rows into n equal buckets (quartiles, deciles…).
--           PERCENT_RANK / CUME_DIST give a 0–1 relative position.
-- BUSINESS: "Put buying customers into spending quartiles."
-- -----------------------------------------------------------------------------
SELECT customer_id, customer_name, lifetime_value,
       NTILE(4)                         OVER (ORDER BY lifetime_value DESC) AS spend_quartile,
       ROUND(PERCENT_RANK() OVER (ORDER BY lifetime_value), 3)              AS pct_rank,
       ROUND(CUME_DIST()    OVER (ORDER BY lifetime_value), 3)              AS cumulative_dist
FROM v_customer_360
WHERE total_orders > 0
ORDER BY lifetime_value DESC
LIMIT 20;

-- -----------------------------------------------------------------------------
-- 5.8 Aggregate as a window — compare each row with its group total
-- SUMMARY : SUM()/AVG() OVER (PARTITION BY …) puts the group total on every row.
-- BUSINESS: "Each product's share of its department's revenue."
-- -----------------------------------------------------------------------------
SELECT department, product_name, revenue,
       SUM(revenue) OVER (PARTITION BY department)                                    AS dept_revenue,
       ROUND(100 * revenue / NULLIF(SUM(revenue) OVER (PARTITION BY department), 0), 2) AS pct_of_dept
FROM v_product_sales
ORDER BY department, revenue DESC;
