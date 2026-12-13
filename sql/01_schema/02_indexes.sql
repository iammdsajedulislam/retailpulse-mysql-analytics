/* =============================================================================
   File    : sql/01_schema/02_indexes.sql
   Purpose : Indexing strategy (created AFTER the bulk load for faster ingest)
   Note    : InnoDB auto-creates an index for every FOREIGN KEY, so the indexes
             below are workload-driven (reporting & lookups).
   ============================================================================= */
USE retailpulse;

-- SUMMARY: Speeds up date-range reports (monthly revenue, cohorts).
CREATE INDEX ix_orders_order_date ON orders (order_date);

-- SUMMARY: Composite index → a customer's order history, newest first
--          (customer 360, RFM recency). Column order matters: equality first.
CREATE INDEX ix_orders_customer_date ON orders (customer_id, order_date DESC);

-- SUMMARY: Filter + sort on status for the operations dashboard.
CREATE INDEX ix_orders_status_date ON orders (status, order_date);

-- SUMMARY: Functional index (MySQL 8.0.13+) for case-insensitive email lookups.
CREATE UNIQUE INDEX ux_customers_email_lower ON customers ((LOWER(email)));

-- SUMMARY: Covering index → revenue aggregation can be answered from the index
--          alone without reading table rows ("Using index" in EXPLAIN).
CREATE INDEX ix_order_items_cover ON order_items (order_id, product_id, quantity, line_total, unit_cost);

-- SUMMARY: Product-level sales lookups.
CREATE INDEX ix_order_items_product ON order_items (product_id, order_id);

-- SUMMARY: Audit trail browsing by table and time.
CREATE INDEX ix_audit_table_time ON audit_log (table_name, changed_at);

-- SUMMARY: Refresh optimizer statistics after loading data.
ANALYZE TABLE customers, orders, order_items, products, inventory, payments, returns;
