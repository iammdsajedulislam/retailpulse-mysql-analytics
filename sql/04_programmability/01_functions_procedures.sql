/* =============================================================================
   File    : sql/04_programmability/01_functions_procedures.sql
   Purpose : Business logic inside the database: stored FUNCTIONS and
             transactional stored PROCEDURES.
   Note    : DELIMITER changes the statement terminator so the ";" inside a
             procedure body doesn't end the CREATE statement early.
   ============================================================================= */
USE retailpulse;

DROP FUNCTION  IF EXISTS fn_order_total;
DROP FUNCTION  IF EXISTS fn_customer_ltv;
DROP PROCEDURE IF EXISTS sp_sales_report;
DROP PROCEDURE IF EXISTS sp_place_order;
DROP PROCEDURE IF EXISTS sp_cancel_order;
DROP PROCEDURE IF EXISTS sp_restock_low_inventory;
DROP PROCEDURE IF EXISTS sp_refresh_monthly_kpis;

DELIMITER $$

-- =============================================================================
-- fn_order_total(order_id)
-- SUMMARY : Scalar FUNCTION that returns an order's grand total (lines + shipping).
-- USAGE   : SELECT order_id, fn_order_total(order_id) FROM orders LIMIT 5;
-- =============================================================================
CREATE FUNCTION fn_order_total(p_order_id INT UNSIGNED)
RETURNS DECIMAL(12,2)
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(12,2);
    SELECT COALESCE(SUM(oi.line_total), 0) + o.shipping_fee
      INTO v_total
      FROM orders o
      LEFT JOIN order_items oi ON oi.order_id = o.order_id
     WHERE o.order_id = p_order_id
     GROUP BY o.shipping_fee;
    RETURN v_total;
END$$

-- =============================================================================
-- fn_customer_ltv(customer_id)
-- SUMMARY : Returns a customer's net lifetime revenue.
-- USAGE   : SELECT fn_customer_ltv(42);
-- =============================================================================
CREATE FUNCTION fn_customer_ltv(p_customer_id INT UNSIGNED)
RETURNS DECIMAL(12,2)
READS SQL DATA
BEGIN
    RETURN (SELECT COALESCE(SUM(net_revenue), 0)
              FROM v_order_summary
             WHERE customer_id = p_customer_id);
END$$

-- =============================================================================
-- sp_sales_report(start, end)
-- SUMMARY : PROCEDURE that returns a result set: revenue by department for
--           any date range (MySQL's equivalent of a table-valued function).
-- USAGE   : CALL sp_sales_report('2026-01-01', '2026-06-30');
-- =============================================================================
CREATE PROCEDURE sp_sales_report(IN p_start DATE, IN p_end DATE)
READS SQL DATA
BEGIN
    SELECT COALESCE(dept.category_name, cat.category_name)                          AS department,
           COUNT(DISTINCT o.order_id)                                               AS orders,
           SUM(oi.quantity)                                                         AS units,
           SUM(oi.line_total)                                                       AS revenue,
           ROUND(100 * SUM(oi.line_total - oi.quantity * oi.unit_cost) / NULLIF(SUM(oi.line_total), 0), 2) AS gross_margin_pct
      FROM orders o
      INNER JOIN order_items oi  ON oi.order_id = o.order_id
      INNER JOIN products p      ON p.product_id = oi.product_id
      INNER JOIN categories cat  ON cat.category_id = p.category_id
      LEFT JOIN  categories dept ON dept.category_id = cat.parent_category_id
     WHERE o.status <> 'cancelled'
       AND o.order_date >= p_start
       AND o.order_date <  p_end + INTERVAL 1 DAY
     GROUP BY department
     ORDER BY revenue DESC;
END$$

-- =============================================================================
-- sp_place_order : ACID order placement
-- SUMMARY : 1. Validates the customer
--           2. Reads the JSON item list with JSON_TABLE
--           3. Locks inventory rows (SELECT … FOR UPDATE) → no overselling
--           4. Freezes price/cost on each line and decrements stock
--           5. Any error → ROLLBACK the whole order (EXIT HANDLER + RESIGNAL)
-- USAGE   : CALL sp_place_order(42, 1, 'web',
--               '[{"product_id": 5, "qty": 2}, {"product_id": 17, "qty": 1}]', @new_order);
--           SELECT @new_order;
-- =============================================================================
CREATE PROCEDURE sp_place_order(
    IN  p_customer_id  INT UNSIGNED,
    IN  p_warehouse_id TINYINT UNSIGNED,
    IN  p_channel      VARCHAR(20),
    IN  p_items        JSON,
    OUT p_order_id     INT UNSIGNED
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_done     BOOLEAN DEFAULT FALSE;
    DECLARE v_pid      INT UNSIGNED;
    DECLARE v_qty      INT;
    DECLARE v_stock    INT;
    DECLARE v_price    DECIMAL(10,2);
    DECLARE v_cost     DECIMAL(10,2);
    DECLARE v_subtotal DECIMAL(12,2) DEFAULT 0;
    DECLARE v_msg      VARCHAR(255);

    -- CURSOR: loop over the JSON array as if it were a table
    DECLARE cur_items CURSOR FOR
        SELECT j.product_id, j.qty
          FROM JSON_TABLE(p_items, '$[*]' COLUMNS (
                   product_id INT UNSIGNED PATH '$.product_id',
                   qty        INT          PATH '$.qty')) AS j;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;

    -- On ANY error: undo everything, then re-throw the original error
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_order_id = NULL;
        RESIGNAL;
    END;

    IF NOT EXISTS (SELECT 1 FROM customers WHERE customer_id = p_customer_id AND is_active) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Customer does not exist or is inactive';
    END IF;
    IF p_items IS NULL OR JSON_LENGTH(p_items) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Order must contain at least one item';
    END IF;

    START TRANSACTION;

    INSERT INTO orders (customer_id, warehouse_id, order_date, status, channel, shipping_fee)
    VALUES (p_customer_id, p_warehouse_id, NOW(), 'pending', p_channel, 0);
    SET p_order_id = LAST_INSERT_ID();          -- MySQL's way to get the new AUTO_INCREMENT id

    OPEN cur_items;
    item_loop: LOOP
        FETCH cur_items INTO v_pid, v_qty;
        IF v_done THEN LEAVE item_loop; END IF;

        SET v_stock = NULL;
        SELECT i.qty_on_hand, p.unit_price, p.unit_cost
          INTO v_stock, v_price, v_cost
          FROM inventory i
          INNER JOIN products p ON p.product_id = i.product_id
         WHERE i.warehouse_id = p_warehouse_id AND i.product_id = v_pid AND p.is_active
           FOR UPDATE;                                          -- row lock
        SET v_done = FALSE;                                     -- SELECT INTO with no row fires NOT FOUND

        IF v_stock IS NULL THEN
            SET v_msg = CONCAT('Product ', v_pid, ' not stocked in warehouse ', p_warehouse_id);
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        ELSEIF v_stock < v_qty THEN
            SET v_msg = CONCAT('Insufficient stock for product ', v_pid, ': requested ', v_qty, ', available ', v_stock);
            SIGNAL SQLSTATE '45001' SET MESSAGE_TEXT = v_msg;
        END IF;

        INSERT INTO order_items (order_id, product_id, quantity, unit_price, unit_cost)
        VALUES (p_order_id, v_pid, v_qty, v_price, v_cost);

        UPDATE inventory SET qty_on_hand = qty_on_hand - v_qty
         WHERE warehouse_id = p_warehouse_id AND product_id = v_pid;

        SET v_subtotal = v_subtotal + v_qty * v_price;
    END LOOP;
    CLOSE cur_items;

    -- free shipping at $75+
    UPDATE orders SET shipping_fee = IF(v_subtotal >= 75, 0, 7.99) WHERE order_id = p_order_id;

    COMMIT;
END$$

-- =============================================================================
-- sp_cancel_order : cancel an open order and put stock back
-- SUMMARY : UPDATE … JOIN (multi-table update) restores inventory, then the
--           order status changes (validated by the status trigger).
-- USAGE   : CALL sp_cancel_order(1001);
-- =============================================================================
CREATE PROCEDURE sp_cancel_order(IN p_order_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_status VARCHAR(20);
    DECLARE v_wh     TINYINT UNSIGNED;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    SELECT status, warehouse_id INTO v_status, v_wh FROM orders WHERE order_id = p_order_id FOR UPDATE;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Order not found';
    ELSEIF v_status NOT IN ('pending', 'processing') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only pending/processing orders can be cancelled';
    END IF;

    UPDATE inventory i
    INNER JOIN order_items oi ON oi.product_id = i.product_id
       SET i.qty_on_hand = i.qty_on_hand + oi.quantity
     WHERE oi.order_id = p_order_id
       AND i.warehouse_id = v_wh;

    UPDATE orders SET status = 'cancelled' WHERE order_id = p_order_id;
    COMMIT;
END$$

-- =============================================================================
-- sp_restock_low_inventory
-- SUMMARY : Bulk UPDATE of every item at/below its reorder level.
--           ROW_COUNT() returns how many rows the last statement changed.
-- USAGE   : CALL sp_restock_low_inventory(5, @n); SELECT @n;
-- =============================================================================
CREATE PROCEDURE sp_restock_low_inventory(IN p_multiplier INT, OUT p_rows_updated INT)
MODIFIES SQL DATA
BEGIN
    UPDATE inventory
       SET qty_on_hand = reorder_level * p_multiplier,
           last_restocked = CURRENT_DATE
     WHERE qty_on_hand <= reorder_level;
    SET p_rows_updated = ROW_COUNT();
END$$

-- =============================================================================
-- sp_refresh_monthly_kpis
-- SUMMARY : Rebuilds the monthly_kpis summary table (MySQL has no materialized
--           views, so this is the standard pattern). Uses REPLACE-style reload
--           inside a transaction so dashboards never see a half-empty table.
-- USAGE   : CALL sp_refresh_monthly_kpis();
-- =============================================================================
CREATE PROCEDURE sp_refresh_monthly_kpis()
MODIFIES SQL DATA
BEGIN
    START TRANSACTION;
    DELETE FROM monthly_kpis;
    INSERT INTO monthly_kpis (order_month, orders, active_customers, net_revenue, gross_profit,
                              aov, gross_margin_pct, cancel_rate_pct)
    SELECT order_month,
           SUM(is_revenue_order)                                              AS orders,
           COUNT(DISTINCT CASE WHEN is_revenue_order THEN customer_id END)   AS active_customers,
           SUM(net_revenue),
           SUM(gross_profit),
           ROUND(SUM(net_revenue) / NULLIF(SUM(is_revenue_order), 0), 2),
           ROUND(100 * SUM(gross_profit) / NULLIF(SUM(net_revenue), 0), 2),
           ROUND(100 * SUM(status = 'cancelled') / COUNT(*), 2)
      FROM v_order_summary
     GROUP BY order_month;
    COMMIT;
END$$

DELIMITER ;

-- Build the KPI table now
CALL sp_refresh_monthly_kpis();

-- =============================================================================
-- EVENT (scheduler): refresh KPIs every night at 02:00
-- SUMMARY : MySQL's built-in cron. Requires event_scheduler=ON on the server.
-- =============================================================================
DROP EVENT IF EXISTS ev_nightly_kpi_refresh;
CREATE EVENT ev_nightly_kpi_refresh
    ON SCHEDULE EVERY 1 DAY STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 2 HOUR)
    COMMENT 'Nightly refresh of monthly_kpis'
    DO CALL sp_refresh_monthly_kpis();
