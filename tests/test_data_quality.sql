/* =============================================================================
   File    : tests/test_data_quality.sql
   Purpose : Automated data-quality & business-logic test suite (20 tests)
   How     : Every check writes PASS/FAIL into a results table. If anything
             fails, the script raises an error → non-zero exit code → CI fails.
   Run     : mysql -u root < tests/test_data_quality.sql
   ============================================================================= */
USE retailpulse;

DROP PROCEDURE IF EXISTS test_run_all;
DELIMITER $$

CREATE PROCEDURE test_run_all()
BEGIN
    DECLARE v_order       INT UNSIGNED;
    DECLARE v_dummy       INT UNSIGNED;
    DECLARE v_cust        INT UNSIGNED;
    DECLARE v_pid         INT UNSIGNED;
    DECLARE v_orig_stock  INT;
    DECLARE v_after       INT;
    DECLARE v_raised      BOOLEAN DEFAULT FALSE;
    DECLARE v_failures    INT;

    DROP TEMPORARY TABLE IF EXISTS test_results;
    CREATE TEMPORARY TABLE test_results (
        test_id    VARCHAR(5),
        test_name  VARCHAR(80),
        violations INT,
        result     VARCHAR(4) AS (IF(violations = 0, 'PASS', 'FAIL'))
    );

    -- ---------------- Volume ------------------------------------------------
    INSERT INTO test_results (test_id, test_name, violations) VALUES
    ('T01', 'customers table has exactly 1,000 rows',      ABS((SELECT COUNT(*) FROM customers) - 1000)),
    ('T02', 'orders table has exactly 1,000 rows',         ABS((SELECT COUNT(*) FROM orders) - 1000)),
    ('T03', 'every order has at least one line',
            (SELECT COUNT(*) FROM orders o WHERE NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id))),

    -- ---------------- Validity / consistency --------------------------------
    ('T04', 'no duplicate emails (case-insensitive)',
            (SELECT COUNT(*) FROM (SELECT LOWER(email) FROM customers GROUP BY LOWER(email) HAVING COUNT(*) > 1) d)),
    ('T05', 'no order placed before customer signup',
            (SELECT COUNT(*) FROM orders o INNER JOIN customers c ON c.customer_id = o.customer_id WHERE DATE(o.order_date) < c.signup_date)),
    ('T06', 'no future-dated orders',
            (SELECT COUNT(*) FROM orders WHERE order_date > DATE '2026-12-01')),
    ('T07', 'delivered/returned orders have a delivery date',
            (SELECT COUNT(*) FROM orders WHERE status IN ('delivered','returned') AND delivered_date IS NULL)),
    ('T08', 'open/cancelled orders have no delivery date',
            (SELECT COUNT(*) FROM orders WHERE status IN ('pending','processing','cancelled') AND delivered_date IS NOT NULL)),

    -- ---------------- Financial integrity -----------------------------------
    ('T09', 'captured payment equals order total',
            (SELECT COUNT(*) FROM payments p WHERE p.status = 'captured' AND p.amount <> fn_order_total(p.order_id))),
    ('T10', 'no captured payment on cancelled orders',
            (SELECT COUNT(*) FROM payments p INNER JOIN orders o ON o.order_id = p.order_id WHERE o.status = 'cancelled' AND p.status = 'captured')),
    ('T11', 'refund never exceeds line value',
            (SELECT COUNT(*) FROM returns r INNER JOIN order_items i ON i.order_item_id = r.order_item_id WHERE r.refund_amount > i.line_total)),
    ('T12', 'returns only on delivered/returned orders',
            (SELECT COUNT(*) FROM returns r INNER JOIN order_items i ON i.order_item_id = r.order_item_id
                                            INNER JOIN orders o ON o.order_id = i.order_id
              WHERE o.status NOT IN ('delivered','returned'))),
    ('T13', 'fully-returned orders have every line returned',
            (SELECT COUNT(*) FROM order_items i INNER JOIN orders o ON o.order_id = i.order_id
                                                LEFT JOIN returns r ON r.order_item_id = i.order_item_id
              WHERE o.status = 'returned' AND r.return_id IS NULL)),
    ('T14', 'view revenue reconciles with base table',
            (SELECT (SELECT SUM(gross_revenue) FROM v_order_summary) <> (SELECT SUM(line_total) FROM order_items))),
    ('T15', 'KPI summary table matches live view',
            (SELECT (SELECT SUM(net_revenue) FROM monthly_kpis) <> (SELECT SUM(net_revenue) FROM v_order_summary)));

    -- ---------------- Procedures & triggers ---------------------------------
    SELECT MIN(customer_id) INTO v_cust FROM customers WHERE is_active;
    SELECT MIN(product_id)  INTO v_pid  FROM products  WHERE is_active;
    SELECT qty_on_hand INTO v_orig_stock FROM inventory WHERE warehouse_id = 1 AND product_id = v_pid;
    UPDATE inventory SET qty_on_hand = 50 WHERE warehouse_id = 1 AND product_id = v_pid;   -- known stock

    -- T16: placing an order creates it and decrements stock
    CALL sp_place_order(v_cust, 1, 'web', JSON_ARRAY(JSON_OBJECT('product_id', v_pid, 'qty', 2)), v_order);
    SELECT qty_on_hand INTO v_after FROM inventory WHERE warehouse_id = 1 AND product_id = v_pid;
    INSERT INTO test_results (test_id, test_name, violations)
    VALUES ('T16', 'sp_place_order creates order & decrements stock', (v_order IS NULL) + (v_after <> 48));

    -- T17: overselling is blocked (SQLSTATE 45001)
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45001' SET v_raised = TRUE;
        CALL sp_place_order(v_cust, 1, 'web', JSON_ARRAY(JSON_OBJECT('product_id', v_pid, 'qty', 99)), v_dummy);
    END;
    INSERT INTO test_results (test_id, test_name, violations)
    VALUES ('T17', 'insufficient stock is rejected', NOT v_raised);

    -- T18: invalid status jump (pending → delivered) is blocked by trigger
    SET v_raised = FALSE;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45002' SET v_raised = TRUE;
        UPDATE orders SET status = 'delivered' WHERE order_id = v_order;
    END;
    INSERT INTO test_results (test_id, test_name, violations)
    VALUES ('T18', 'order status state machine enforced', NOT v_raised);

    -- T19: cancelling restores stock and is written to the audit log
    CALL sp_cancel_order(v_order);
    SELECT qty_on_hand INTO v_after FROM inventory WHERE warehouse_id = 1 AND product_id = v_pid;
    INSERT INTO test_results (test_id, test_name, violations)
    VALUES ('T19', 'cancel restores stock & is audited',
            (v_after <> 50) + (NOT EXISTS (SELECT 1 FROM audit_log WHERE table_name = 'orders'
                                             AND record_id = v_order AND action = 'UPDATE')));

    -- ---------------- Clean-up: leave the dataset exactly as it was ---------
    DELETE FROM orders WHERE order_id = v_order;                     -- cascades to lines
    DELETE FROM audit_log WHERE table_name = 'orders' AND record_id = v_order;
    UPDATE inventory SET qty_on_hand = v_orig_stock WHERE warehouse_id = 1 AND product_id = v_pid;
    ALTER TABLE orders      AUTO_INCREMENT = 1;                       -- resets to MAX(id) + 1
    ALTER TABLE order_items AUTO_INCREMENT = 1;

    INSERT INTO test_results (test_id, test_name, violations)
    VALUES ('T20', 'test side effects cleaned up (1,000 orders)', ABS((SELECT COUNT(*) FROM orders) - 1000));

    -- ---------------- Report ------------------------------------------------
    SELECT test_id, result, test_name, violations FROM test_results ORDER BY test_id;

    SELECT COUNT(*) INTO v_failures FROM test_results WHERE result = 'FAIL';
    IF v_failures > 0 THEN
        SIGNAL SQLSTATE '45999' SET MESSAGE_TEXT = 'DATA QUALITY TESTS FAILED';
    END IF;
    SELECT CONCAT('All ', COUNT(*), ' tests passed') AS summary FROM test_results;
END$$

DELIMITER ;

CALL test_run_all();
DROP PROCEDURE IF EXISTS test_run_all;
