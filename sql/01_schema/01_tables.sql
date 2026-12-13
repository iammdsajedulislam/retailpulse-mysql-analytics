/* =============================================================================
   RetailPulse — E-Commerce Order Management & Analytics Database
   File    : sql/01_schema/01_tables.sql
   Purpose : Core normalized (3NF) schema
   Engine  : MySQL 8.0.31+  (InnoDB, utf8mb4)
   ============================================================================= */

-- SUMMARY: DROP DATABASE / CREATE DATABASE — start from a clean database.
DROP DATABASE IF EXISTS retailpulse;
CREATE DATABASE retailpulse
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_0900_ai_ci;
USE retailpulse;

-- =============================================================================
-- REFERENCE TABLES
-- =============================================================================

-- SUMMARY: Sales regions (lookup table). AUTO_INCREMENT generates the PK.
CREATE TABLE regions (
    region_id    TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
    region_name  VARCHAR(50)  NOT NULL,
    country      VARCHAR(60)  NOT NULL DEFAULT 'United States',
    PRIMARY KEY (region_id),
    UNIQUE KEY uq_regions_name (region_name)
) ENGINE = InnoDB COMMENT = 'US sales regions';

-- SUMMARY: Product categories. parent_category_id points to the same table
--          (self-referencing FK) → 2-level hierarchy: Department → Sub-category.
CREATE TABLE categories (
    category_id         SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    category_name       VARCHAR(80) NOT NULL,
    parent_category_id  SMALLINT UNSIGNED NULL,
    PRIMARY KEY (category_id),
    UNIQUE KEY uq_categories_name (category_name),
    CONSTRAINT fk_categories_parent FOREIGN KEY (parent_category_id) REFERENCES categories (category_id)
) ENGINE = InnoDB COMMENT = 'Department / sub-category hierarchy';

-- SUMMARY: Vendors that supply products. CHECK constraints validate ranges.
CREATE TABLE suppliers (
    supplier_id    INT UNSIGNED NOT NULL AUTO_INCREMENT,
    supplier_name  VARCHAR(120) NOT NULL,
    country        VARCHAR(60)  NOT NULL,
    contact_email  VARCHAR(150) NOT NULL,
    lead_time_days SMALLINT     NOT NULL,
    rating         DECIMAL(2,1) NOT NULL,
    PRIMARY KEY (supplier_id),
    UNIQUE KEY uq_suppliers_name (supplier_name),
    CONSTRAINT chk_suppliers_lead   CHECK (lead_time_days BETWEEN 1 AND 120),
    CONSTRAINT chk_suppliers_rating CHECK (rating BETWEEN 1.0 AND 5.0)
) ENGINE = InnoDB;

-- SUMMARY: Fulfilment centers (one per region).
CREATE TABLE warehouses (
    warehouse_id   TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
    warehouse_name VARCHAR(80) NOT NULL,
    city           VARCHAR(80) NOT NULL,
    region_id      TINYINT UNSIGNED NOT NULL,
    capacity_units INT NOT NULL,
    PRIMARY KEY (warehouse_id),
    UNIQUE KEY uq_warehouses_name (warehouse_name),
    CONSTRAINT fk_warehouses_region FOREIGN KEY (region_id) REFERENCES regions (region_id),
    CONSTRAINT chk_warehouses_capacity CHECK (capacity_units > 0)
) ENGINE = InnoDB;

-- =============================================================================
-- PEOPLE
-- =============================================================================

-- SUMMARY: Staff with a self-referencing manager_id (org chart → SELF JOIN /
--          recursive CTE examples).
CREATE TABLE employees (
    employee_id  INT UNSIGNED NOT NULL AUTO_INCREMENT,
    first_name   VARCHAR(60)  NOT NULL,
    last_name    VARCHAR(60)  NOT NULL,
    email        VARCHAR(150) NOT NULL,
    job_title    VARCHAR(80)  NOT NULL,
    manager_id   INT UNSIGNED NULL,
    region_id    TINYINT UNSIGNED NULL,
    hire_date    DATE         NOT NULL,
    salary       DECIMAL(10,2) NOT NULL,
    is_active    BOOLEAN      NOT NULL DEFAULT TRUE,
    PRIMARY KEY (employee_id),
    UNIQUE KEY uq_employees_email (email),
    CONSTRAINT fk_employees_manager FOREIGN KEY (manager_id) REFERENCES employees (employee_id),
    CONSTRAINT fk_employees_region  FOREIGN KEY (region_id)  REFERENCES regions (region_id),
    CONSTRAINT chk_employees_salary CHECK (salary > 0)
    -- NOTE: "manager_id <> employee_id" can't be a CHECK in MySQL (auto-increment
    --       column) → enforced by trigger trg_employees_bu_manager instead.
) ENGINE = InnoDB;

-- SUMMARY: Customer accounts (1,000 rows). ENUM restricts segment values,
--          REGEXP_LIKE validates email format, updated_at auto-maintains itself.
CREATE TABLE customers (
    customer_id  INT UNSIGNED NOT NULL AUTO_INCREMENT,
    first_name   VARCHAR(60)  NOT NULL,
    last_name    VARCHAR(60)  NOT NULL,
    email        VARCHAR(150) NOT NULL,
    phone        VARCHAR(30)  NULL,
    gender       CHAR(1)      NULL,
    birth_date   DATE         NULL,
    city         VARCHAR(80)  NOT NULL,
    region_id    TINYINT UNSIGNED NOT NULL,
    segment      ENUM('consumer','small_business','corporate') NOT NULL DEFAULT 'consumer',
    signup_date  DATE         NOT NULL,
    is_active    BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (customer_id),
    UNIQUE KEY uq_customers_email (email),
    CONSTRAINT fk_customers_region FOREIGN KEY (region_id) REFERENCES regions (region_id),
    CONSTRAINT chk_customers_gender CHECK (gender IN ('M','F','O')),
    CONSTRAINT chk_customers_email  CHECK (REGEXP_LIKE(email, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$')),
    CONSTRAINT chk_customers_adult  CHECK (birth_date IS NULL OR birth_date <= signup_date - INTERVAL 16 YEAR)
) ENGINE = InnoDB COMMENT = 'Registered customers (1 row per account)';

-- =============================================================================
-- CATALOG & INVENTORY
-- =============================================================================

-- SUMMARY: Product catalog. CHECK guarantees price is never below cost.
CREATE TABLE products (
    product_id    INT UNSIGNED NOT NULL AUTO_INCREMENT,
    sku           VARCHAR(20)   NOT NULL,
    product_name  VARCHAR(150)  NOT NULL,
    category_id   SMALLINT UNSIGNED NOT NULL,
    supplier_id   INT UNSIGNED  NOT NULL,
    unit_price    DECIMAL(10,2) NOT NULL,
    unit_cost     DECIMAL(10,2) NOT NULL,
    weight_kg     DECIMAL(6,2)  NULL,
    is_active     BOOLEAN       NOT NULL DEFAULT TRUE,
    launched_on   DATE          NOT NULL,
    PRIMARY KEY (product_id),
    UNIQUE KEY uq_products_sku (sku),
    CONSTRAINT fk_products_category FOREIGN KEY (category_id) REFERENCES categories (category_id),
    CONSTRAINT fk_products_supplier FOREIGN KEY (supplier_id) REFERENCES suppliers (supplier_id),
    CONSTRAINT chk_products_price  CHECK (unit_price > 0 AND unit_cost > 0),
    CONSTRAINT chk_products_margin CHECK (unit_price >= unit_cost)
) ENGINE = InnoDB;

-- SUMMARY: Stock per warehouse × product. Composite PRIMARY KEY (2 columns).
CREATE TABLE inventory (
    warehouse_id    TINYINT UNSIGNED NOT NULL,
    product_id      INT UNSIGNED     NOT NULL,
    qty_on_hand     INT NOT NULL DEFAULT 0,
    reorder_level   INT NOT NULL DEFAULT 20,
    last_restocked  DATE NULL,
    PRIMARY KEY (warehouse_id, product_id),
    CONSTRAINT fk_inventory_warehouse FOREIGN KEY (warehouse_id) REFERENCES warehouses (warehouse_id) ON DELETE CASCADE,
    CONSTRAINT fk_inventory_product   FOREIGN KEY (product_id)   REFERENCES products (product_id)     ON DELETE CASCADE,
    CONSTRAINT chk_inventory_qty      CHECK (qty_on_hand >= 0),
    CONSTRAINT chk_inventory_reorder  CHECK (reorder_level >= 0)
) ENGINE = InnoDB COMMENT = 'Stock on hand per warehouse/product';

-- =============================================================================
-- TRANSACTIONS
-- =============================================================================

-- SUMMARY: Order header (1,000 rows). Totals are NOT stored here — they are
--          derived from order_items (avoids data that can disagree).
CREATE TABLE orders (
    order_id        INT UNSIGNED NOT NULL AUTO_INCREMENT,
    customer_id     INT UNSIGNED NOT NULL,
    employee_id     INT UNSIGNED NULL,
    warehouse_id    TINYINT UNSIGNED NOT NULL,
    order_date      DATETIME NOT NULL,
    status          ENUM('pending','processing','shipped','delivered','cancelled','returned') NOT NULL DEFAULT 'pending',
    channel         ENUM('web','mobile_app','marketplace','store') NOT NULL,
    shipping_fee    DECIMAL(8,2) NOT NULL DEFAULT 0,
    shipped_date    DATETIME NULL,
    delivered_date  DATETIME NULL,
    created_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (order_id),
    CONSTRAINT fk_orders_customer  FOREIGN KEY (customer_id)  REFERENCES customers (customer_id),
    CONSTRAINT fk_orders_employee  FOREIGN KEY (employee_id)  REFERENCES employees (employee_id),
    CONSTRAINT fk_orders_warehouse FOREIGN KEY (warehouse_id) REFERENCES warehouses (warehouse_id),
    CONSTRAINT chk_orders_shipping       CHECK (shipping_fee >= 0),
    CONSTRAINT chk_orders_ship_after     CHECK (shipped_date   IS NULL OR shipped_date   >= order_date),
    CONSTRAINT chk_orders_deliver_after  CHECK (delivered_date IS NULL OR (shipped_date IS NOT NULL AND delivered_date >= shipped_date))
) ENGINE = InnoDB COMMENT = 'Order header; money derived from order_items';

-- SUMMARY: Order lines. Price & cost are FROZEN at time of sale (history stays
--          correct when catalog prices change). line_total is a GENERATED column.
CREATE TABLE order_items (
    order_item_id  INT UNSIGNED NOT NULL AUTO_INCREMENT,
    order_id       INT UNSIGNED NOT NULL,
    product_id     INT UNSIGNED NOT NULL,
    quantity       SMALLINT     NOT NULL,
    unit_price     DECIMAL(10,2) NOT NULL,
    unit_cost      DECIMAL(10,2) NOT NULL,
    discount_pct   DECIMAL(4,2)  NOT NULL DEFAULT 0,
    line_total     DECIMAL(12,2) AS (ROUND(quantity * unit_price * (1 - discount_pct), 2)) STORED,
    PRIMARY KEY (order_item_id),
    UNIQUE KEY uq_order_items_order_product (order_id, product_id),
    CONSTRAINT fk_order_items_order   FOREIGN KEY (order_id)   REFERENCES orders (order_id) ON DELETE CASCADE,
    CONSTRAINT fk_order_items_product FOREIGN KEY (product_id) REFERENCES products (product_id),
    CONSTRAINT chk_order_items_qty      CHECK (quantity BETWEEN 1 AND 100),
    CONSTRAINT chk_order_items_price    CHECK (unit_price > 0 AND unit_cost > 0),
    CONSTRAINT chk_order_items_discount CHECK (discount_pct BETWEEN 0 AND 0.60)
) ENGINE = InnoDB COMMENT = 'Order lines; price & cost frozen at sale';

-- SUMMARY: Payment events (authorized / captured / refunded / failed).
CREATE TABLE payments (
    payment_id   INT UNSIGNED NOT NULL AUTO_INCREMENT,
    order_id     INT UNSIGNED NOT NULL,
    method       ENUM('credit_card','debit_card','paypal','bank_transfer','cash_on_delivery','wallet') NOT NULL,
    status       ENUM('authorized','captured','refunded','failed') NOT NULL,
    amount       DECIMAL(12,2) NOT NULL,
    paid_at      DATETIME NOT NULL,
    PRIMARY KEY (payment_id),
    CONSTRAINT fk_payments_order FOREIGN KEY (order_id) REFERENCES orders (order_id) ON DELETE CASCADE,
    CONSTRAINT chk_payments_amount CHECK (amount >= 0)
) ENGINE = InnoDB;

-- SUMMARY: Returned order lines. UNIQUE order_item_id → a line is returned once.
CREATE TABLE returns (
    return_id      INT UNSIGNED NOT NULL AUTO_INCREMENT,
    order_item_id  INT UNSIGNED NOT NULL,
    return_date    DATE NOT NULL,
    reason         ENUM('damaged','wrong_item','not_as_described','changed_mind','late_delivery','defective') NOT NULL,
    refund_amount  DECIMAL(12,2) NOT NULL,
    PRIMARY KEY (return_id),
    UNIQUE KEY uq_returns_item (order_item_id),
    CONSTRAINT fk_returns_item FOREIGN KEY (order_item_id) REFERENCES order_items (order_item_id) ON DELETE CASCADE,
    CONSTRAINT chk_returns_refund CHECK (refund_amount >= 0)
) ENGINE = InnoDB;

-- SUMMARY: Audit trail written by triggers (old/new row images stored as JSON).
CREATE TABLE audit_log (
    audit_id     BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    table_name   VARCHAR(64) NOT NULL,
    record_id    VARCHAR(64) NOT NULL,
    action       ENUM('INSERT','UPDATE','DELETE') NOT NULL,
    old_data     JSON NULL,
    new_data     JSON NULL,
    changed_by   VARCHAR(128) NOT NULL DEFAULT (CURRENT_USER()),
    changed_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (audit_id)
) ENGINE = InnoDB COMMENT = 'Change-data audit trail written by triggers';

-- SUMMARY: Summary table (MySQL has no materialized views).
--          Refreshed by CALL sp_refresh_monthly_kpis() (see programmability).
CREATE TABLE monthly_kpis (
    order_month       DATE NOT NULL,
    orders            INT NOT NULL,
    active_customers  INT NOT NULL,
    net_revenue       DECIMAL(14,2) NOT NULL,
    gross_profit      DECIMAL(14,2) NOT NULL,
    aov               DECIMAL(10,2) NULL,
    gross_margin_pct  DECIMAL(5,2)  NULL,
    cancel_rate_pct   DECIMAL(5,2)  NULL,
    refreshed_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (order_month)
) ENGINE = InnoDB COMMENT = 'Pre-aggregated monthly KPIs (dashboard table)';
