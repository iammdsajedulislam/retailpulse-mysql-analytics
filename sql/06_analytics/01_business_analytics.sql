/* =============================================================================
   BUSINESS ANALYTICS — 10 STAKEHOLDER QUESTIONS ANSWERED IN SQL (MySQL 8)
   File : sql/06_analytics/01_business_analytics.sql
   Each block lists the QUESTION, WHO asks it, the TECHNIQUES used and a
   SUMMARY of how the query works.  Snapshot ("today") = 2026-12-01.
   ============================================================================= */
USE retailpulse;

-- =============================================================================
-- Q1. EXECUTIVE KPI SCORECARD — revenue, profit, AOV and YoY growth by year
-- Asked by  : CEO / CFO
-- Techniques: CTE, conditional aggregation, LAG() window function, NULLIF
-- SUMMARY   : Aggregate the canonical order view per year, then LAG compares
--             each year with the one before.  (2026 = Jan–Nov.)
-- =============================================================================
WITH yearly AS (
    SELECT YEAR(order_date)               AS yr,
           SUM(is_revenue_order)          AS orders,
           COUNT(DISTINCT customer_id)    AS customers,
           SUM(net_revenue)               AS net_revenue,
           SUM(gross_profit)              AS gross_profit
    FROM v_order_summary
    GROUP BY yr
)
SELECT yr,
       orders,
       customers,
       net_revenue,
       ROUND(net_revenue / NULLIF(orders, 0), 2)                                       AS aov,
       ROUND(100 * gross_profit / NULLIF(net_revenue, 0), 1)                           AS gross_margin_pct,
       ROUND(100 * (net_revenue / NULLIF(LAG(net_revenue) OVER (ORDER BY yr), 0) - 1), 1) AS yoy_growth_pct
FROM yearly
ORDER BY yr;

-- =============================================================================
-- Q2. MONTHLY TREND WITH SEASONALITY
-- Asked by  : Head of E-commerce
-- Techniques: Summary table, LAG(…, 12), moving-average window frame
-- SUMMARY   : Month-over-month %, year-over-year % and a 3-month moving
--             average separate the growth trend from Q4 seasonality.
-- =============================================================================
SELECT order_month,
       orders,
       net_revenue,
       ROUND(100 * (net_revenue / NULLIF(LAG(net_revenue) OVER w, 0) - 1), 1)       AS mom_pct,
       ROUND(100 * (net_revenue / NULLIF(LAG(net_revenue, 12) OVER w, 0) - 1), 1)   AS yoy_pct,
       ROUND(AVG(net_revenue) OVER (ORDER BY order_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 0) AS ma_3m
FROM monthly_kpis
WINDOW w AS (ORDER BY order_month)
ORDER BY order_month;

-- =============================================================================
-- Q3. RFM CUSTOMER SEGMENTATION
-- Asked by  : CRM / Marketing
-- Techniques: Chained CTEs, NTILE(5) scoring, CASE segmentation, SUM() OVER ()
-- SUMMARY   : Score every buyer 1–5 on Recency, Frequency and Monetary value,
--             then map score combinations to action-ready segments.
-- =============================================================================
WITH rfm_base AS (
    SELECT customer_id,
           DATEDIFF('2026-12-01', MAX(order_date))  AS recency_days,
           COUNT(*)                                 AS frequency,
           SUM(net_revenue)                         AS monetary
    FROM v_order_summary
    WHERE is_revenue_order
    GROUP BY customer_id
),
rfm_scores AS (
    SELECT rfm_base.*,
           NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,      -- most recent = 5
           NTILE(5) OVER (ORDER BY frequency)         AS f_score,
           NTILE(5) OVER (ORDER BY monetary)          AS m_score
    FROM rfm_base
),
segmented AS (
    SELECT rfm_scores.*,
           CASE
               WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
               WHEN r_score >= 3 AND f_score >= 3                  THEN 'Loyal Customers'
               WHEN r_score >= 4 AND f_score <= 2                  THEN 'New / Promising'
               WHEN r_score <= 2 AND f_score >= 3                  THEN 'At Risk'
               WHEN r_score <= 2 AND f_score <= 2 AND m_score >= 3 THEN 'Cannot Lose Them'
               WHEN r_score <= 2                                   THEN 'Hibernating'
               ELSE 'Needs Attention'
           END AS rfm_segment
    FROM rfm_scores
)
SELECT rfm_segment,
       COUNT(*)                    AS customers,
       ROUND(AVG(recency_days))    AS avg_recency_days,
       ROUND(AVG(frequency), 1)    AS avg_orders,
       ROUND(AVG(monetary), 2)     AS avg_spend,
       SUM(monetary)               AS total_revenue,
       ROUND(100 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS revenue_share_pct
FROM segmented
GROUP BY rfm_segment
ORDER BY total_revenue DESC;

-- =============================================================================
-- Q4. COHORT RETENTION (2025 monthly acquisition cohorts)
-- Asked by  : Growth team
-- Techniques: CTEs, INNER JOIN, TIMESTAMPDIFF(MONTH), conditional COUNT DISTINCT
-- SUMMARY   : Each customer joins the cohort of their FIRST order month; we
--             then measure what % ordered again in months 1–3, 4–6 and 7–12.
-- =============================================================================
WITH first_orders AS (
    SELECT customer_id,
           CAST(DATE_FORMAT(MIN(order_date), '%Y-%m-01') AS DATE) AS cohort_month
    FROM orders
    WHERE status <> 'cancelled'
    GROUP BY customer_id
),
activity AS (
    SELECT DISTINCT f.customer_id, f.cohort_month,
           TIMESTAMPDIFF(MONTH, f.cohort_month, CAST(DATE_FORMAT(o.order_date, '%Y-%m-01') AS DATE)) AS month_number
    FROM first_orders f
    INNER JOIN orders o ON o.customer_id = f.customer_id AND o.status <> 'cancelled'
)
SELECT cohort_month,
       COUNT(DISTINCT customer_id)                                                                       AS cohort_size,
       ROUND(100 * COUNT(DISTINCT CASE WHEN month_number BETWEEN 1 AND 3  THEN customer_id END) / COUNT(DISTINCT customer_id), 1) AS retained_m1_3_pct,
       ROUND(100 * COUNT(DISTINCT CASE WHEN month_number BETWEEN 4 AND 6  THEN customer_id END) / COUNT(DISTINCT customer_id), 1) AS retained_m4_6_pct,
       ROUND(100 * COUNT(DISTINCT CASE WHEN month_number BETWEEN 7 AND 12 THEN customer_id END) / COUNT(DISTINCT customer_id), 1) AS retained_m7_12_pct
FROM activity
WHERE cohort_month BETWEEN DATE '2025-01-01' AND DATE '2025-12-01'   -- typed DATE literals: safe & index-friendly
GROUP BY cohort_month
ORDER BY cohort_month;

-- =============================================================================
-- Q5. PARETO (80/20) — what share of customers drives 80% of revenue?
-- Asked by  : CFO / Key-account management
-- Techniques: Running SUM window, ROW_NUMBER, cumulative share
-- SUMMARY   : Rank buyers by lifetime value, accumulate revenue share, and find
--             the first rank where 80% is reached.
-- =============================================================================
WITH ranked AS (
    SELECT customer_id, lifetime_value,
           ROW_NUMBER() OVER (ORDER BY lifetime_value DESC)                                    AS rn,
           COUNT(*)     OVER ()                                                                AS buyers,
           SUM(lifetime_value) OVER (ORDER BY lifetime_value DESC ROWS UNBOUNDED PRECEDING)
             / SUM(lifetime_value) OVER ()                                                     AS cum_share
    FROM v_customer_360
    WHERE total_orders > 0
)
SELECT MIN(rn)                               AS customers_for_80pct_revenue,
       MAX(buyers)                           AS total_buyers,
       ROUND(100 * MIN(rn) / MAX(buyers), 1) AS pct_of_buyers
FROM ranked
WHERE cum_share >= 0.80;

-- =============================================================================
-- Q6. ABC INVENTORY CLASSIFICATION
-- Asked by  : Supply-chain manager
-- Techniques: Cumulative window SUM, CASE classification, LEFT JOIN to stock
-- SUMMARY   : A = products making the first 70% of revenue, B = next 20%,
--             C = last 10%; stock alerts show which A-items risk a stock-out.
-- =============================================================================
WITH product_rev AS (
    SELECT product_id, revenue,
           SUM(revenue) OVER (ORDER BY revenue DESC ROWS UNBOUNDED PRECEDING) / SUM(revenue) OVER () AS cum_share
    FROM v_product_sales
),
abc AS (
    SELECT product_rev.*,
           CASE WHEN cum_share <= 0.70 THEN 'A'
                WHEN cum_share <= 0.90 THEN 'B'
                ELSE 'C' END AS abc_class
    FROM product_rev
),
stock AS (
    SELECT product_id,
           SUM(qty_on_hand)                  AS total_stock,
           SUM(qty_on_hand <= reorder_level) AS warehouses_below_reorder
    FROM inventory
    GROUP BY product_id
)
SELECT a.abc_class,
       COUNT(*)                                                    AS products,
       SUM(a.revenue)                                              AS revenue,
       ROUND(100 * SUM(a.revenue) / SUM(SUM(a.revenue)) OVER (), 1) AS revenue_pct,
       SUM(s.warehouses_below_reorder)                             AS stock_alerts
FROM abc a
LEFT JOIN stock s ON s.product_id = a.product_id
GROUP BY a.abc_class
ORDER BY a.abc_class;

-- =============================================================================
-- Q7. RETURNS ANALYSIS — rate by department & most common reason
-- Asked by  : Quality / Customer-service lead
-- Techniques: LEFT JOIN (keep non-returned lines), ROW_NUMBER top-1, ratios
-- SUMMARY   : LEFT JOIN lines to returns so un-returned lines count in the
--             denominator; ROW_NUMBER picks each department's top reason.
-- =============================================================================
WITH line_returns AS (
    SELECT dept.category_name AS department, oi.order_item_id, r.reason, r.refund_amount
    FROM order_items oi
    INNER JOIN orders o        ON o.order_id = oi.order_id AND o.status <> 'cancelled'
    INNER JOIN products p      ON p.product_id = oi.product_id
    INNER JOIN categories c    ON c.category_id = p.category_id
    INNER JOIN categories dept ON dept.category_id = c.parent_category_id
    LEFT JOIN  returns r       ON r.order_item_id = oi.order_item_id
),
reason_rank AS (
    SELECT department, reason,
           ROW_NUMBER() OVER (PARTITION BY department ORDER BY COUNT(*) DESC, reason) AS rn
    FROM line_returns
    WHERE reason IS NOT NULL
    GROUP BY department, reason
)
SELECT lr.department,
       COUNT(*)                                       AS lines_sold,
       COUNT(lr.reason)                               AS lines_returned,
       ROUND(100 * COUNT(lr.reason) / COUNT(*), 2)    AS return_rate_pct,
       COALESCE(SUM(lr.refund_amount), 0)             AS refunds,
       rr.reason                                      AS top_reason
FROM line_returns lr
LEFT JOIN reason_rank rr ON rr.department = lr.department AND rr.rn = 1
GROUP BY lr.department, rr.reason
ORDER BY return_rate_pct DESC;

-- =============================================================================
-- Q8. SALES-REP PERFORMANCE vs REGIONAL PEERS
-- Asked by  : VP of Sales
-- Techniques: INNER JOIN, SELF JOIN (manager), RANK() OVER PARTITION, AVG window
-- SUMMARY   : Revenue per rep, rank within region and gap to the regional
--             average; the manager name comes from a self join on employees.
-- =============================================================================
SELECT r.region_name,
       CONCAT(e.first_name, ' ', e.last_name)                                    AS sales_rep,
       CONCAT(m.first_name, ' ', m.last_name)                                    AS manager,
       COUNT(s.order_id)                                                         AS orders,
       SUM(s.net_revenue)                                                        AS revenue,
       RANK() OVER (PARTITION BY r.region_name ORDER BY SUM(s.net_revenue) DESC) AS region_rank,
       ROUND(SUM(s.net_revenue) - AVG(SUM(s.net_revenue)) OVER (PARTITION BY r.region_name), 2) AS vs_region_avg
FROM employees e
INNER JOIN employees m       ON m.employee_id = e.manager_id
INNER JOIN regions r         ON r.region_id = e.region_id
INNER JOIN v_order_summary s ON s.employee_id = e.employee_id AND s.is_revenue_order
WHERE e.job_title = 'Sales Representative'
GROUP BY r.region_name, e.employee_id, m.employee_id
ORDER BY r.region_name, region_rank;

-- =============================================================================
-- Q9. FULFILLMENT SLA — delivery speed by warehouse
-- Asked by  : VP of Operations
-- Techniques: Median via ROW_NUMBER/COUNT windows, conditional aggregation
-- SUMMARY   : Median days-to-deliver (MySQL has no MEDIAN(), so the middle row
--             is found with window functions) plus % delivered within 5 days.
-- =============================================================================
WITH deliveries AS (
    SELECT w.warehouse_name, s.days_to_deliver,
           ROW_NUMBER() OVER (PARTITION BY w.warehouse_name ORDER BY s.days_to_deliver) AS rn,
           COUNT(*)     OVER (PARTITION BY w.warehouse_name)                            AS n
    FROM v_order_summary s
    INNER JOIN warehouses w ON w.warehouse_id = s.warehouse_id
    WHERE s.days_to_deliver IS NOT NULL
)
SELECT warehouse_name,
       MAX(n)                                                                         AS delivered_orders,
       ROUND(AVG(CASE WHEN rn IN (FLOOR((n + 1) / 2), CEIL((n + 1) / 2)) THEN days_to_deliver END), 1) AS median_days,
       ROUND(MAX(CASE WHEN rn = CEIL(0.9 * n) THEN days_to_deliver END), 1)          AS p90_days,
       ROUND(100 * SUM(days_to_deliver <= 5) / COUNT(*), 1)                           AS within_5d_sla_pct
FROM deliveries
GROUP BY warehouse_name
ORDER BY median_days;

-- =============================================================================
-- Q10. CHURN-RISK WATCHLIST
-- Asked by  : Retention team
-- Techniques: LAG() for purchase gaps, INNER JOIN to customer-360 view
-- SUMMARY   : Repeat buyers whose time since last order is over 2× their own
--             average gap between orders → likely to churn, ranked by value.
-- =============================================================================
WITH gaps AS (
    SELECT customer_id,
           DATEDIFF(order_date, LAG(order_date) OVER (PARTITION BY customer_id ORDER BY order_date)) AS gap_days
    FROM orders
    WHERE status <> 'cancelled'
),
avg_gap AS (
    SELECT customer_id, ROUND(AVG(gap_days)) AS avg_gap_days
    FROM gaps
    WHERE gap_days IS NOT NULL
    GROUP BY customer_id
)
SELECT c.customer_id, c.customer_name, c.segment, c.total_orders, c.lifetime_value,
       g.avg_gap_days, c.days_since_last_order,
       ROUND(c.days_since_last_order / NULLIF(g.avg_gap_days, 0), 1) AS overdue_ratio
FROM v_customer_360 c
INNER JOIN avg_gap g ON g.customer_id = c.customer_id
WHERE c.total_orders >= 3
  AND c.days_since_last_order > 2 * g.avg_gap_days
ORDER BY c.lifetime_value DESC
LIMIT 25;
