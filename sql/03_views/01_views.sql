/* =============================================================================
   File    : sql/03_views/01_views.sql
   Purpose : Semantic layer: reusable VIEWS for BI tools and analysts.
             Everyone reads "revenue" from the same definition.
   Snapshot: "today" for the dataset = 2026-12-01
   ============================================================================= */
USE retailpulse;

-- =============================================================================
-- v_order_summary : one row per order with derived financials
-- SUMMARY : INNER JOIN orders → customers, plus a derived table that
--           aggregates the order lines. LEFT JOIN to returns keeps lines that
--           were NOT returned (refund = 0 for them).
--   gross_revenue = SUM(line_total)        (after discounts, excl. shipping)
--   net_revenue   = gross_revenue - refunds (0 for cancelled orders)
-- =============================================================================
CREATE OR REPLACE VIEW v_order_summary AS
SELECT o.order_id,
       o.customer_id,
       o.employee_id,
       o.warehouse_id,
       c.region_id,
       o.order_date,
       CAST(DATE_FORMAT(o.order_date, '%Y-%m-01') AS DATE)               AS order_month,
       o.status,
       o.channel,
       l.line_count,
       l.units,
       ROUND(l.list_value - l.gross_revenue, 2)                          AS discount_amount,
       l.gross_revenue,
       o.shipping_fee,
       l.refunds,
       CASE WHEN o.status = 'cancelled' THEN 0 ELSE l.gross_revenue - l.refunds END          AS net_revenue,
       CASE WHEN o.status = 'cancelled' THEN 0 ELSE l.cogs END                               AS cogs,
       CASE WHEN o.status = 'cancelled' THEN 0 ELSE l.gross_revenue - l.refunds - l.cogs END AS gross_profit,
       (o.status <> 'cancelled')                                         AS is_revenue_order,
       ROUND(TIMESTAMPDIFF(HOUR, o.order_date, o.delivered_date) / 24, 2) AS days_to_deliver
FROM orders o
INNER JOIN customers c ON c.customer_id = o.customer_id
INNER JOIN (
    SELECT oi.order_id,
           COUNT(*)                            AS line_count,
           SUM(oi.quantity)                    AS units,
           SUM(oi.quantity * oi.unit_price)    AS list_value,
           SUM(oi.line_total)                  AS gross_revenue,
           SUM(oi.quantity * oi.unit_cost)     AS cogs,
           COALESCE(SUM(r.refund_amount), 0)   AS refunds
    FROM order_items oi
    LEFT JOIN returns r ON r.order_item_id = oi.order_item_id
    GROUP BY oi.order_id
) AS l ON l.order_id = o.order_id;

-- =============================================================================
-- v_customer_360 : one row per customer, profile + lifetime behaviour
-- SUMMARY : LEFT JOIN customers → orders so customers with ZERO orders are
--           kept (shown as 'never_purchased'). CASE assigns a lifecycle stage.
-- =============================================================================
CREATE OR REPLACE VIEW v_customer_360 AS
SELECT c.customer_id,
       CONCAT(c.first_name, ' ', c.last_name)                            AS customer_name,
       c.email,
       c.segment,
       r.region_name,
       c.city,
       c.signup_date,
       TIMESTAMPDIFF(YEAR, c.birth_date, '2026-12-01')                   AS age,
       SUM(CASE WHEN s.is_revenue_order THEN 1 ELSE 0 END)               AS total_orders,
       COALESCE(SUM(s.net_revenue), 0)                                   AS lifetime_value,
       COALESCE(SUM(s.gross_profit), 0)                                  AS lifetime_profit,
       ROUND(SUM(s.net_revenue) / NULLIF(SUM(CASE WHEN s.is_revenue_order THEN 1 ELSE 0 END), 0), 2) AS avg_order_value,
       DATE(MIN(s.order_date))                                           AS first_order_date,
       DATE(MAX(s.order_date))                                           AS last_order_date,
       DATEDIFF('2026-12-01', MAX(s.order_date))                         AS days_since_last_order,
       CASE
           WHEN COUNT(s.order_id) = 0                              THEN 'never_purchased'
           WHEN DATEDIFF('2026-12-01', MAX(s.order_date)) <= 90    THEN 'active'
           WHEN DATEDIFF('2026-12-01', MAX(s.order_date)) <= 180   THEN 'at_risk'
           ELSE 'churned'
       END                                                               AS lifecycle_stage
FROM customers c
INNER JOIN regions r          ON r.region_id = c.region_id
LEFT JOIN  v_order_summary s  ON s.customer_id = c.customer_id
GROUP BY c.customer_id, r.region_name;

-- =============================================================================
-- v_product_sales : one row per product with sales & return metrics
-- SUMMARY : LEFT JOINs keep products that never sold (0 revenue). The second
--           categories join is a SELF JOIN to fetch the parent department.
-- =============================================================================
CREATE OR REPLACE VIEW v_product_sales AS
SELECT p.product_id,
       p.sku,
       p.product_name,
       cat.category_name,
       dept.category_name                                                 AS department,
       s.supplier_name,
       p.unit_price                                                       AS current_price,
       COUNT(DISTINCT oi.order_id)                                        AS orders,
       COALESCE(SUM(oi.quantity), 0)                                      AS units_sold,
       COALESCE(SUM(oi.line_total), 0)                                    AS revenue,
       COALESCE(SUM(oi.line_total - oi.quantity * oi.unit_cost), 0)       AS gross_profit,
       COUNT(rt.return_id)                                                AS return_lines,
       ROUND(100 * COUNT(rt.return_id) / NULLIF(COUNT(oi.order_item_id), 0), 2) AS return_rate_pct
FROM products p
INNER JOIN categories cat  ON cat.category_id  = p.category_id
LEFT JOIN  categories dept ON dept.category_id = cat.parent_category_id
INNER JOIN suppliers s     ON s.supplier_id    = p.supplier_id
LEFT JOIN (order_items oi
           INNER JOIN orders o ON o.order_id = oi.order_id AND o.status <> 'cancelled')
       ON oi.product_id = p.product_id
LEFT JOIN  returns rt      ON rt.order_item_id = oi.order_item_id
GROUP BY p.product_id, cat.category_name, dept.category_name, s.supplier_name;

-- =============================================================================
-- v_inventory_status : stock position with reorder flag & value
-- SUMMARY : INNER JOIN 4 tables + CASE to label stock status.
-- =============================================================================
CREATE OR REPLACE VIEW v_inventory_status AS
SELECT w.warehouse_name,
       p.sku,
       p.product_name,
       i.qty_on_hand,
       i.reorder_level,
       ROUND(i.qty_on_hand * p.unit_cost, 2)                              AS stock_value_at_cost,
       CASE WHEN i.qty_on_hand = 0                THEN 'OUT_OF_STOCK'
            WHEN i.qty_on_hand <= i.reorder_level THEN 'REORDER'
            ELSE 'OK' END                                                 AS stock_status,
       sup.supplier_name,
       sup.lead_time_days
FROM inventory i
INNER JOIN warehouses w  ON w.warehouse_id = i.warehouse_id
INNER JOIN products p    ON p.product_id   = i.product_id
INNER JOIN suppliers sup ON sup.supplier_id = p.supplier_id;
